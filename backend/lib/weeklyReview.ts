// Weekly review: one question listing new and pending facts. Runs with the
// service role from cron, so it sets owner_id explicitly and keeps private
// facts in a question only their owner can see.

import { timingSafeEqual } from "node:crypto";
import type { SupabaseClient } from "@supabase/supabase-js";
import { WEEKLY_REVIEW_OPTIONS } from "./memory/resolve.js";

export function secretMatches(provided: string | null, expected: string): boolean {
  if (!provided) return false;
  const a = Buffer.from(provided);
  const b = Buffer.from(expected);
  return a.length === b.length && timingSafeEqual(a, b);
}

export interface ReviewFact {
  id: string;
  visibility: string;
  owner_id: string;
}

export interface PlannedReview {
  ownerId: string;
  visibility: "shared" | "private";
  factIds: string[];
}

// Pure: splits facts into one shared review plus one private review per owner.
export function planReviews(facts: ReviewFact[], parentUserIds: string[]): PlannedReview[] {
  if (parentUserIds.length === 0) return [];
  const plans: PlannedReview[] = [];
  const shared = facts.filter((f) => f.visibility === "shared").map((f) => f.id);
  if (shared.length > 0) plans.push({ ownerId: parentUserIds[0]!, visibility: "shared", factIds: shared });
  for (const parent of parentUserIds) {
    const mine = facts.filter((f) => f.visibility === "private" && f.owner_id === parent).map((f) => f.id);
    if (mine.length > 0) plans.push({ ownerId: parent, visibility: "private", factIds: mine });
  }
  return plans;
}

export function reviewPrompt(count: number): string {
  return count === 1 ? "1 new thing to review" : `${count} new things to review`;
}

export async function runWeeklyReview(db: SupabaseClient, now = new Date()): Promise<{ households: number; questions: number }> {
  const weekAgo = new Date(now.getTime() - 7 * 24 * 3600 * 1000).toISOString();
  const sixDaysAgo = new Date(now.getTime() - 6 * 24 * 3600 * 1000).toISOString();

  const { data: households, error } = await db.from("households").select("id");
  if (error) throw new Error("households_load_failed");

  let created = 0;
  for (const { id: householdId } of households ?? []) {
    // Don't double up if the job runs twice.
    const { count } = await db
      .from("memory_questions")
      .select("id", { count: "exact", head: true })
      .eq("household_id", householdId)
      .eq("kind", "weekly_review")
      .gte("created_at", sixDaysAgo);
    if ((count ?? 0) > 0) continue;

    const { data: parents } = await db
      .from("people")
      .select("auth_user_id")
      .eq("household_id", householdId)
      .eq("kind", "parent")
      .not("auth_user_id", "is", null)
      .order("sort");
    const parentIds = (parents ?? []).map((p) => p.auth_user_id as string);

    const { data: facts, error: factsError } = await db
      .from("memory_facts")
      .select("id, visibility, owner_id")
      .eq("household_id", householdId)
      // Pending facts that supersede another one belong to an open conflict
      // question, so they're left out here.
      .or(`and(status.eq.pending,supersedes_id.is.null),and(status.eq.current,created_at.gte.${weekAgo})`)
      .order("created_at");
    if (factsError) throw new Error("facts_load_failed");

    for (const plan of planReviews((facts ?? []) as ReviewFact[], parentIds)) {
      const { error: insertError } = await db.from("memory_questions").insert({
        household_id: householdId,
        kind: "weekly_review",
        prompt: reviewPrompt(plan.factIds.length),
        options: WEEKLY_REVIEW_OPTIONS,
        fact_ids: plan.factIds,
        payload: { since: weekAgo },
        visibility: plan.visibility,
        owner_id: plan.ownerId,
      });
      if (insertError) throw new Error("question_insert_failed");
      created += 1;
    }
  }
  return { households: (households ?? []).length, questions: created };
}
