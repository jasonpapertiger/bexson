// The memory rules as pure decisions. No I/O; easy to test.

import type { CandidateFact, ConflictVerdict, QuestionOption } from "./types.js";

export type FirstDecision =
  | { action: "skip"; reason: "speculative" | "not_lasting" | "empty" }
  | { action: "confirm_sensitive" }
  | { action: "check_conflict"; status: "current" | "pending" };

export interface DecideOptions {
  // Set when the user already answered a sensitive_confirm question.
  confirmed?: boolean;
}

export function decideCandidate(fact: CandidateFact, opts: DecideOptions = {}): FirstDecision {
  if (!fact.statement.trim()) return { action: "skip", reason: "empty" };
  // Guesses and hearsay are never saved.
  if (fact.is_speculative) return { action: "skip", reason: "speculative" };
  if (!fact.is_lasting) return { action: "skip", reason: "not_lasting" };
  // Sensitive or personal facts need a yes first (unless this IS the yes).
  if (!opts.confirmed && (fact.sensitivity === "sensitive" || fact.personal_vs_family === "personal")) {
    return { action: "confirm_sensitive" };
  }
  // Low-confidence facts are saved as pending and come up in the weekly review.
  return { action: "check_conflict", status: fact.confidence === "low" ? "pending" : "current" };
}

export type SecondDecision =
  | { action: "save"; status: "current" | "pending" }
  | { action: "skip"; reason: "duplicate" }
  | { action: "ask_conflict"; existingFactId: string };

export function decideAfterConflictCheck(verdict: ConflictVerdict, status: "current" | "pending"): SecondDecision {
  if (verdict.relation === "duplicate") return { action: "skip", reason: "duplicate" };
  if (verdict.relation === "conflict") return { action: "ask_conflict", existingFactId: verdict.existingFactId };
  return { action: "save", status };
}

export const SENSITIVE_OPTIONS: QuestionOption[] = [
  { id: "private", label: "Save for me only" },
  { id: "shared", label: "Share" },
  { id: "skip", label: "Don't save" },
];

export function sensitivePrompt(statement: string): string {
  return `This sounds personal. Save it? "${statement}"`;
}

export function conflictPrompt(): string {
  return "These don't match. Which is right?";
}

// Option ids for a conflict question are the two fact ids; labels are the statements.
export function conflictOptions(
  newFact: { id: string; statement: string },
  existing: { id: string; statement: string },
): QuestionOption[] {
  return [
    { id: newFact.id, label: newFact.statement },
    { id: existing.id, label: existing.statement },
  ];
}

// For a conflict, the question is only as visible as its most private fact.
export function questionVisibility(...visibilities: string[]): "shared" | "private" {
  return visibilities.includes("private") ? "private" : "shared";
}

// Resolving a conflict: the chosen fact becomes current, the other superseded.
export function conflictResolution(
  choice: string,
  newFactId: string,
  existingFactId: string,
): { current: string; superseded: string } | null {
  if (choice === newFactId) return { current: newFactId, superseded: existingFactId };
  if (choice === existingFactId) return { current: existingFactId, superseded: newFactId };
  return null;
}

// Strict YYYY-MM-DD check (also rejects impossible dates like 2026-02-31).
export function validDate(value: string | null | undefined): string | null {
  if (!value || !/^\d{4}-\d{2}-\d{2}$/.test(value)) return null;
  const d = new Date(`${value}T00:00:00Z`);
  return !Number.isNaN(d.getTime()) && d.toISOString().slice(0, 10) === value ? value : null;
}

export function cleanTopics(topics: string[]): string[] {
  return [
    ...new Set(
      topics
        .map((t) => t.trim().toLowerCase().replace(/\s+/g, " "))
        .filter((t) => t.length > 0 && t.length <= 40),
    ),
  ].slice(0, 5);
}
