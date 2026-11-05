// Applies the user's answer to a memory question.

import type { SupabaseClient } from "@supabase/supabase-js";
import { HttpError } from "../http.js";
import { processCandidate, type MemoryDeps } from "./process.js";
import { conflictResolution } from "./rules.js";
import { QUESTION_COLUMNS } from "./store.js";
import { CandidateFactSchema, emptyOutcome, type MemoryOutcome, type QuestionRow } from "./types.js";

export const WEEKLY_REVIEW_OPTIONS = [
  { id: "looks_right", label: "Looks right" },
  { id: "dismiss", label: "Not now" },
];

/** Any open question can be dismissed: nothing new is saved and current facts stay as they are. */
export const DISMISS_CHOICE = "dismiss";

export interface ResolveResult extends MemoryOutcome {
  question: QuestionRow;
}

export async function resolveQuestion(
  db: SupabaseClient,
  deps: MemoryDeps,
  userId: string,
  questionId: string,
  choice: string,
): Promise<ResolveResult> {
  const { data: found, error } = await db.from("memory_questions").select(QUESTION_COLUMNS).eq("id", questionId).maybeSingle();
  if (error) throw new HttpError(500, "db_error", "Couldn't load that question.");
  if (!found) throw new HttpError(404, "not_found", "That question is gone.");
  const question = found as QuestionRow;
  if (question.status !== "open") throw new HttpError(409, "already_resolved", "That question was already answered.");
  if (choice !== DISMISS_CHOICE && !question.options.some((o) => o.id === choice)) {
    throw new HttpError(400, "bad_choice", "Pick one of the options.");
  }

  const dismissed = choice === "skip" || choice === "dismiss";
  // Claim the question first so a double tap can't apply it twice.
  const { data: claimed, error: claimError } = await db
    .from("memory_questions")
    .update({
      status: dismissed ? "dismissed" : "resolved",
      resolution: { choice, by: userId, at: new Date().toISOString() },
      resolved_at: new Date().toISOString(),
    })
    .eq("id", questionId)
    .eq("status", "open")
    .select(QUESTION_COLUMNS)
    .maybeSingle();
  if (claimError) throw new HttpError(500, "db_error", "Couldn't save your answer.");
  if (!claimed) throw new HttpError(409, "already_resolved", "That question was already answered.");

  try {
    const outcome = await applyChoice(db, deps, question, choice);
    return { question: claimed as QuestionRow, ...outcome };
  } catch (err) {
    // Best effort: reopen so the user can try again.
    await db
      .from("memory_questions")
      .update({ status: "open", resolution: null, resolved_at: null })
      .eq("id", questionId);
    throw err;
  }
}

async function applyChoice(
  db: SupabaseClient,
  deps: MemoryDeps,
  question: QuestionRow,
  choice: string,
): Promise<MemoryOutcome> {
  // Dismissed: keep what was already current; a pending new version stays pending (unused).
  if (choice === DISMISS_CHOICE) return emptyOutcome();
  switch (question.kind) {
    case "sensitive_confirm": {
      if (choice === "skip") return emptyOutcome();
      const parsed = CandidateFactSchema.safeParse(question.payload.fact);
      if (!parsed.success) throw new HttpError(422, "bad_payload", "That question can't be applied.");
      const sourceId = typeof question.payload.source_id === "string" ? question.payload.source_id : null;
      return processCandidate(deps, parsed.data, {
        sourceId,
        confirmedVisibility: choice === "private" ? "private" : "shared",
      });
    }

    case "conflict": {
      const newId = String(question.payload.new_fact_id ?? "");
      const existingId = String(question.payload.existing_fact_id ?? "");
      const plan = conflictResolution(choice, newId, existingId);
      if (!plan) throw new HttpError(400, "bad_choice", "Pick one of the options.");
      const { error: e1 } = await db.from("memory_facts").update({ status: "superseded" }).eq("id", plan.superseded);
      const { data: current, error: e2 } = await db
        .from("memory_facts")
        .update({ status: "current" })
        .eq("id", plan.current)
        .select("id, statement")
        .maybeSingle();
      if (e1 || e2 || !current) throw new HttpError(500, "db_error", "Couldn't update the facts.");
      return {
        ...emptyOutcome(),
        memoryUpdates: [{ fact_id: current.id as string, statement: current.statement as string }],
      };
    }

    case "weekly_review":
    case "uncertain": {
      if (choice !== "looks_right" || question.fact_ids.length === 0) return emptyOutcome();
      // Pending facts the user just looked at become current.
      const { data: confirmed, error } = await db
        .from("memory_facts")
        .update({ status: "current" })
        .in("id", question.fact_ids)
        .eq("status", "pending")
        .is("supersedes_id", null) // conflict versions are settled by their own question
        .select("id, statement");
      if (error) throw new HttpError(500, "db_error", "Couldn't update the facts.");
      return {
        ...emptyOutcome(),
        memoryUpdates: (confirmed ?? []).map((f) => ({ fact_id: f.id as string, statement: f.statement as string })),
      };
    }
  }
}
