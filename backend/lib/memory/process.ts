// Applies the memory rules to one candidate fact. All I/O goes through
// `MemoryDeps`, so tests can swap in fakes (including a fake Claude judge).

import {
  conflictOptions,
  conflictPrompt,
  decideAfterConflictCheck,
  decideCandidate,
  questionVisibility,
  SENSITIVE_OPTIONS,
  sensitivePrompt,
} from "./rules.js";
import {
  emptyOutcome,
  type CandidateFact,
  type ConflictVerdict,
  type ExistingFact,
  type MemoryOutcome,
  type QuestionOption,
  type QuestionRow,
  type Visibility,
} from "./types.js";

export interface SaveFactInput {
  fact: CandidateFact;
  status: "current" | "pending";
  visibility: Visibility;
  sensitive: boolean;
  sourceId: string | null;
  supersedes?: { id: string }; // new version of an existing fact (shares its root)
}

export interface NewQuestion {
  kind: QuestionRow["kind"];
  prompt: string;
  options: QuestionOption[];
  fact_ids: string[];
  payload: Record<string, unknown>;
  visibility: Visibility;
}

export interface MemoryDeps {
  findSimilar(statement: string): Promise<ExistingFact[]>;
  judgeConflict(statement: string, similar: ExistingFact[]): Promise<ConflictVerdict>;
  saveFact(input: SaveFactInput): Promise<{ id: string }>;
  createQuestion(input: NewQuestion): Promise<QuestionRow>;
}

export interface ProcessContext {
  sourceId: string | null;
  // Set when the user answered a sensitive_confirm question with "private" or "shared".
  confirmedVisibility?: Visibility;
}

export async function processCandidate(
  deps: MemoryDeps,
  fact: CandidateFact,
  ctx: ProcessContext,
): Promise<MemoryOutcome> {
  const outcome = emptyOutcome();
  const confirmed = ctx.confirmedVisibility !== undefined;
  const first = decideCandidate(fact, { confirmed });

  if (first.action === "skip") {
    outcome.skipped.push({ statement: fact.statement, reason: first.reason });
    return outcome;
  }

  if (first.action === "confirm_sensitive") {
    const question = await deps.createQuestion({
      kind: "sensitive_confirm",
      prompt: sensitivePrompt(fact.statement),
      options: SENSITIVE_OPTIONS,
      fact_ids: [],
      payload: { fact, source_id: ctx.sourceId },
      // Only the person who said it sees the question until they decide.
      visibility: "private",
    });
    outcome.questions.push(question);
    return outcome;
  }

  const visibility: Visibility = ctx.confirmedVisibility ?? "shared";
  const sensitive = confirmed || fact.sensitivity === "sensitive";

  const similar = await deps.findSimilar(fact.statement);
  const verdict: ConflictVerdict = similar.length > 0 ? await deps.judgeConflict(fact.statement, similar) : { relation: "none" };
  // Ignore a verdict that points at a fact we didn't show the judge.
  const existing =
    verdict.relation === "none" ? undefined : similar.find((s) => s.fact_id === verdict.existingFactId);
  const second = decideAfterConflictCheck(existing ? verdict : { relation: "none" }, first.status);

  if (second.action === "skip") {
    outcome.skipped.push({ statement: fact.statement, reason: "duplicate" });
    return outcome;
  }

  if (second.action === "ask_conflict" && existing) {
    // Keep the new version as pending until someone picks.
    const saved = await deps.saveFact({
      fact,
      status: "pending",
      visibility,
      sensitive,
      sourceId: ctx.sourceId,
      supersedes: { id: existing.fact_id },
    });
    const question = await deps.createQuestion({
      kind: "conflict",
      prompt: conflictPrompt(),
      options: conflictOptions(
        { id: saved.id, statement: fact.statement },
        { id: existing.fact_id, statement: existing.statement },
      ),
      fact_ids: [existing.fact_id, saved.id],
      payload: { new_fact_id: saved.id, existing_fact_id: existing.fact_id },
      visibility: questionVisibility(visibility, existing.visibility),
    });
    outcome.questions.push(question);
    return outcome;
  }

  const status = second.action === "save" ? second.status : first.status;
  const saved = await deps.saveFact({ fact, status, visibility, sensitive, sourceId: ctx.sourceId });
  outcome.memoryUpdates.push({ fact_id: saved.id, statement: fact.statement });
  return outcome;
}

export async function processCandidates(
  deps: MemoryDeps,
  facts: CandidateFact[],
  ctx: ProcessContext,
): Promise<MemoryOutcome> {
  const all = emptyOutcome();
  // Sequential on purpose: a later fact may conflict with one saved just before it.
  for (const fact of facts) {
    const one = await processCandidate(deps, fact, ctx);
    all.memoryUpdates.push(...one.memoryUpdates);
    all.questions.push(...one.questions);
    all.skipped.push(...one.skipped);
  }
  return all;
}
