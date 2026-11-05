import * as z from "zod/v4";

// One fact proposed by extraction (or by Claude's remember_fact tool).
export const CandidateFactSchema = z.object({
  statement: z.string().describe("One clear, self-contained sentence. Use names, not pronouns."),
  person_ids: z.array(z.string()).describe("Roster ids of the people this fact is about."),
  topics: z.array(z.string()).describe("1-3 short lowercase topic words, e.g. 'school', 'food'."),
  fact_date: z.string().nullable().describe("YYYY-MM-DD the fact refers to, if any."),
  valid_from: z.string().nullable().describe("YYYY-MM-DD when it starts being true, if stated."),
  valid_until: z.string().nullable().describe("YYYY-MM-DD when it stops being true, if stated."),
  is_lasting: z.boolean().describe("True if worth remembering beyond this conversation."),
  is_speculative: z.boolean().describe("True for guesses, maybes, plans not decided, or hearsay."),
  sensitivity: z.enum(["none", "sensitive"]).describe("sensitive = health, money, relationships, legal, intimate."),
  personal_vs_family: z.enum(["personal", "family"]).describe("personal = about the speaker's own private life or work."),
  confidence: z.enum(["high", "low"]).describe("low if the source is unclear or the fact may be misread."),
});
export type CandidateFact = z.infer<typeof CandidateFactSchema>;

export const ExtractionSchema = z.object({ facts: z.array(CandidateFactSchema) });

export type Visibility = "shared" | "private";

export interface ExistingFact {
  fact_id: string;
  statement: string;
  visibility: string;
}

export type ConflictVerdict =
  | { relation: "none" }
  | { relation: "duplicate"; existingFactId: string }
  | { relation: "conflict"; existingFactId: string };

export interface QuestionOption {
  id: string;
  label: string;
}

// A memory_questions row as returned to the app.
export interface QuestionRow {
  id: string;
  kind: "conflict" | "sensitive_confirm" | "uncertain" | "weekly_review";
  status: "open" | "resolved" | "dismissed";
  prompt: string;
  options: QuestionOption[];
  fact_ids: string[];
  payload: Record<string, unknown>;
  visibility: Visibility;
  created_at: string;
}

export interface MemoryUpdate {
  fact_id: string;
  statement: string;
}

export interface SkippedFact {
  statement: string;
  reason: "speculative" | "not_lasting" | "empty" | "duplicate" | "declined";
}

export interface MemoryOutcome {
  memoryUpdates: MemoryUpdate[];
  questions: QuestionRow[];
  skipped: SkippedFact[];
}

export function emptyOutcome(): MemoryOutcome {
  return { memoryUpdates: [], questions: [], skipped: [] };
}

export function mergeOutcomes(a: MemoryOutcome, b: MemoryOutcome): MemoryOutcome {
  return {
    memoryUpdates: [...a.memoryUpdates, ...b.memoryUpdates],
    questions: [...a.questions, ...b.questions],
    skipped: [...a.skipped, ...b.skipped],
  };
}
