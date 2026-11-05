import type { SupabaseClient } from "@supabase/supabase-js";
import { MODELS, type ModelId } from "./pricing.js";

export const DEFAULT_MONTHLY_LIMIT_USD = 30;
export const DEFAULT_WARN_RATIO = 0.8;

export type BudgetLevel = "ok" | "warning" | "over";

export interface BudgetStatus {
  spentUsd: number;
  limitUsd: number;
  warnRatio: number;
  level: BudgetLevel;
}

export function budgetLevel(spentUsd: number, limitUsd: number, warnRatio: number): BudgetLevel {
  if (limitUsd <= 0) return "over";
  const ratio = spentUsd / limitUsd;
  if (ratio >= 1) return "over";
  if (ratio >= warnRatio) return "warning";
  return "ok";
}

export interface ModelDecision {
  model: ModelId;
  downgraded: boolean; // the requested model was replaced by Haiku
  warning: boolean; // spend is at or above the warning threshold
}

// The budget rule: at 100% of the monthly limit only Haiku runs. Chat drops
// to Haiku with a plain message; extraction and routing (already Haiku) keep working.
export function decideModel(status: BudgetStatus, requested: ModelId): ModelDecision {
  if (status.level === "over" && requested !== MODELS.haiku) {
    return { model: MODELS.haiku, downgraded: true, warning: true };
  }
  return { model: requested, downgraded: false, warning: status.level !== "ok" };
}

export function monthStartUtc(now = new Date()): string {
  return new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), 1)).toISOString();
}

export function budgetNotice(decision: ModelDecision): string | null {
  if (decision.downgraded) {
    return "You've reached this month's AI limit, so I'm using the quick model until next month. You can raise the limit in Settings.";
  }
  if (decision.warning) {
    return "You've used over 80% of this month's AI budget.";
  }
  return null;
}

// Loads this month's spend and the household limit. Runs as the user (RLS
// lets parents read their household's usage and budget).
export async function loadBudget(db: SupabaseClient, householdId: string, now = new Date()): Promise<BudgetStatus> {
  const [{ data: budgetRow, error: budgetError }, { data: usageRows, error: usageError }] = await Promise.all([
    db.from("ai_budget").select("monthly_limit_usd, warn_ratio").eq("household_id", householdId).maybeSingle(),
    db.from("ai_usage").select("cost_usd").eq("household_id", householdId).gte("created_at", monthStartUtc(now)),
  ]);
  if (budgetError || usageError) throw new Error("budget_load_failed");

  const limitUsd = budgetRow ? Number(budgetRow.monthly_limit_usd) : DEFAULT_MONTHLY_LIMIT_USD;
  const warnRatio = budgetRow ? Number(budgetRow.warn_ratio) : DEFAULT_WARN_RATIO;
  const spentUsd = (usageRows ?? []).reduce((sum, row) => sum + Number(row.cost_usd), 0);
  return { spentUsd, limitUsd, warnRatio, level: budgetLevel(spentUsd, limitUsd, warnRatio) };
}
