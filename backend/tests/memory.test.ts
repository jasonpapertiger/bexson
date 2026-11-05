import { describe, expect, it } from "vitest";
import { processCandidate, processCandidates, type MemoryDeps, type NewQuestion, type SaveFactInput } from "../lib/memory/process.js";
import {
  cleanTopics,
  conflictResolution,
  decideAfterConflictCheck,
  decideCandidate,
  questionVisibility,
  validDate,
} from "../lib/memory/rules.js";
import type { CandidateFact, ConflictVerdict, ExistingFact, QuestionRow } from "../lib/memory/types.js";

const candidate = (over: Partial<CandidateFact> = {}): CandidateFact => ({
  statement: "Theo wears size 4 cleats.",
  person_ids: ["p-theo"],
  topics: ["sports"],
  fact_date: null,
  valid_from: null,
  valid_until: null,
  is_lasting: true,
  is_speculative: false,
  sensitivity: "none",
  personal_vs_family: "family",
  confidence: "high",
  ...over,
});

// In-memory fake for Supabase + the Haiku conflict judge.
function fakeDeps(opts: { similar?: ExistingFact[]; verdict?: ConflictVerdict } = {}) {
  const saved: SaveFactInput[] = [];
  const questions: NewQuestion[] = [];
  const judgeCalls: string[] = [];
  const deps: MemoryDeps = {
    async findSimilar() {
      return opts.similar ?? [];
    },
    async judgeConflict(statement) {
      judgeCalls.push(statement);
      return opts.verdict ?? { relation: "none" };
    },
    async saveFact(input) {
      saved.push(input);
      return { id: `new-${saved.length}` };
    },
    async createQuestion(input) {
      questions.push(input);
      return {
        id: `q-${questions.length}`,
        status: "open",
        created_at: "2026-11-04T00:00:00Z",
        ...input,
      } as QuestionRow;
    },
  };
  return { deps, saved, questions, judgeCalls };
}

describe("decideCandidate", () => {
  it("never saves speculative facts", () => {
    expect(decideCandidate(candidate({ is_speculative: true }))).toEqual({ action: "skip", reason: "speculative" });
  });
  it("skips one-off chatter", () => {
    expect(decideCandidate(candidate({ is_lasting: false }))).toEqual({ action: "skip", reason: "not_lasting" });
  });
  it("asks before saving sensitive facts", () => {
    expect(decideCandidate(candidate({ sensitivity: "sensitive" }))).toEqual({ action: "confirm_sensitive" });
  });
  it("asks before saving personal facts", () => {
    expect(decideCandidate(candidate({ personal_vs_family: "personal" }))).toEqual({ action: "confirm_sensitive" });
  });
  it("doesn't ask again once confirmed", () => {
    expect(decideCandidate(candidate({ sensitivity: "sensitive" }), { confirmed: true })).toEqual({
      action: "check_conflict",
      status: "current",
    });
  });
  it("saves low-confidence facts as pending", () => {
    expect(decideCandidate(candidate({ confidence: "low" }))).toEqual({ action: "check_conflict", status: "pending" });
  });
});

describe("decideAfterConflictCheck", () => {
  it("saves when there is no conflict", () => {
    expect(decideAfterConflictCheck({ relation: "none" }, "current")).toEqual({ action: "save", status: "current" });
  });
  it("skips duplicates", () => {
    expect(decideAfterConflictCheck({ relation: "duplicate", existingFactId: "f1" }, "current")).toEqual({
      action: "skip",
      reason: "duplicate",
    });
  });
  it("asks on conflicts", () => {
    expect(decideAfterConflictCheck({ relation: "conflict", existingFactId: "f1" }, "current")).toEqual({
      action: "ask_conflict",
      existingFactId: "f1",
    });
  });
});

describe("processCandidate", () => {
  it("saves a plain family fact as shared and current", async () => {
    const { deps, saved } = fakeDeps();
    const out = await processCandidate(deps, candidate(), { sourceId: "s1" });
    expect(saved).toHaveLength(1);
    expect(saved[0]).toMatchObject({ status: "current", visibility: "shared", sensitive: false, sourceId: "s1" });
    expect(out.memoryUpdates).toEqual([{ fact_id: "new-1", statement: "Theo wears size 4 cleats." }]);
    expect(out.questions).toEqual([]);
  });

  it("skips the conflict judge when nothing similar exists", async () => {
    const { deps, judgeCalls } = fakeDeps({ similar: [] });
    await processCandidate(deps, candidate(), { sourceId: null });
    expect(judgeCalls).toEqual([]);
  });

  it("does not save speculative facts", async () => {
    const { deps, saved, questions } = fakeDeps();
    const out = await processCandidate(deps, candidate({ is_speculative: true }), { sourceId: null });
    expect(saved).toEqual([]);
    expect(questions).toEqual([]);
    expect(out.skipped).toEqual([{ statement: "Theo wears size 4 cleats.", reason: "speculative" }]);
  });

  it("creates a private sensitive_confirm question instead of saving", async () => {
    const { deps, saved, questions } = fakeDeps();
    const fact = candidate({ statement: "Jason has a dentist appointment about a cracked tooth.", sensitivity: "sensitive" });
    const out = await processCandidate(deps, fact, { sourceId: "s1" });
    expect(saved).toEqual([]);
    expect(questions).toHaveLength(1);
    expect(questions[0]).toMatchObject({ kind: "sensitive_confirm", visibility: "private", fact_ids: [] });
    expect(questions[0]!.options.map((o) => o.label)).toEqual(["Save for me only", "Share", "Don't save"]);
    expect(questions[0]!.payload).toEqual({ fact, source_id: "s1" });
    expect(out.questions[0]!.id).toBe("q-1");
  });

  it("saves privately after 'Save for me only'", async () => {
    const { deps, saved } = fakeDeps();
    await processCandidate(deps, candidate({ sensitivity: "sensitive" }), { sourceId: null, confirmedVisibility: "private" });
    expect(saved[0]).toMatchObject({ visibility: "private", sensitive: true, status: "current" });
  });

  it("skips a duplicate of an existing fact", async () => {
    const { deps, saved } = fakeDeps({
      similar: [{ fact_id: "old", statement: "Theo's cleats are size 4.", visibility: "shared" }],
      verdict: { relation: "duplicate", existingFactId: "old" },
    });
    const out = await processCandidate(deps, candidate(), { sourceId: null });
    expect(saved).toEqual([]);
    expect(out.skipped[0]?.reason).toBe("duplicate");
  });

  it("on conflict saves the new version as pending and asks which is right", async () => {
    const { deps, saved, questions } = fakeDeps({
      similar: [{ fact_id: "old", statement: "Theo wears size 3 cleats.", visibility: "shared" }],
      verdict: { relation: "conflict", existingFactId: "old" },
    });
    const out = await processCandidate(deps, candidate(), { sourceId: null });
    expect(saved).toHaveLength(1);
    expect(saved[0]).toMatchObject({ status: "pending", supersedes: { id: "old" } });
    expect(questions[0]).toMatchObject({
      kind: "conflict",
      fact_ids: ["old", "new-1"],
      payload: { new_fact_id: "new-1", existing_fact_id: "old" },
      visibility: "shared",
    });
    expect(questions[0]!.options).toEqual([
      { id: "new-1", label: "Theo wears size 4 cleats." },
      { id: "old", label: "Theo wears size 3 cleats." },
    ]);
    expect(out.memoryUpdates).toEqual([]);
  });

  it("makes a conflict question private when the existing fact is private", async () => {
    const { deps, questions } = fakeDeps({
      similar: [{ fact_id: "old", statement: "x", visibility: "private" }],
      verdict: { relation: "conflict", existingFactId: "old" },
    });
    await processCandidate(deps, candidate(), { sourceId: null });
    expect(questions[0]!.visibility).toBe("private");
  });

  it("ignores a judge verdict that names a fact it wasn't shown", async () => {
    const { deps, saved, questions } = fakeDeps({
      similar: [{ fact_id: "old", statement: "x", visibility: "shared" }],
      verdict: { relation: "conflict", existingFactId: "someone-else" },
    });
    await processCandidate(deps, candidate(), { sourceId: null });
    expect(questions).toEqual([]);
    expect(saved[0]?.status).toBe("current");
  });

  it("processes several candidates in order", async () => {
    const { deps } = fakeDeps();
    const out = await processCandidates(
      deps,
      [candidate(), candidate({ statement: "Maybe Ada likes chess.", is_speculative: true }), candidate({ sensitivity: "sensitive" })],
      { sourceId: null },
    );
    expect(out.memoryUpdates).toHaveLength(1);
    expect(out.skipped).toHaveLength(1);
    expect(out.questions).toHaveLength(1);
  });
});

describe("conflictResolution", () => {
  it("makes the chosen fact current and supersedes the other", () => {
    expect(conflictResolution("new", "new", "old")).toEqual({ current: "new", superseded: "old" });
    expect(conflictResolution("old", "new", "old")).toEqual({ current: "old", superseded: "new" });
  });
  it("rejects an unknown choice", () => {
    expect(conflictResolution("other", "new", "old")).toBeNull();
  });
});

describe("helpers", () => {
  it("questionVisibility follows the most private fact", () => {
    expect(questionVisibility("shared", "shared")).toBe("shared");
    expect(questionVisibility("shared", "private")).toBe("private");
  });
  it("validDate accepts real dates only", () => {
    expect(validDate("2026-11-20")).toBe("2026-11-20");
    expect(validDate("2026-02-31")).toBeNull();
    expect(validDate("Nov 20")).toBeNull();
    expect(validDate(null)).toBeNull();
  });
  it("cleanTopics lowercases, dedupes and caps", () => {
    expect(cleanTopics([" School ", "school", "", "Food", "a", "b", "c", "d"])).toEqual(["school", "food", "a", "b", "c"]);
  });
});
