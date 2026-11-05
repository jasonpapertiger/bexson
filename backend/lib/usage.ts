// GET /api/usage aggregation. Pure except for the loader.

import type { SupabaseClient } from "@supabase/supabase-js";
import { budgetLevel, DEFAULT_MONTHLY_LIMIT_USD, DEFAULT_WARN_RATIO, monthStartUtc, type BudgetLevel } from "./budget.js";

export interface UsageRow {
  route: string;
  model: string;
  input_tokens: number;
  output_tokens: number;
  cache_read_tokens: number;
  cache_write_tokens: number;
  cost_usd: number | string;
}

export interface UsageBucket {
  key: string;
  calls: number;
  costUsd: number;
  inputTokens: number;
  outputTokens: number;
  cacheReadTokens: number;
  cacheWriteTokens: number;
}

export interface UsageSummary {
  month: string; // YYYY-MM (UTC)
  totalUsd: number;
  limitUsd: number;
  warnRatio: number;
  level: BudgetLevel;
  byModel: UsageBucket[];
  byRoute: UsageBucket[];
}

const round6 = (n: number) => Math.round(n * 1_000_000) / 1_000_000;

export function bucketBy(rows: UsageRow[], keyOf: (r: UsageRow) => string): UsageBucket[] {
  const map = new Map<string, UsageBucket>();
  for (const r of rows) {
    const key = keyOf(r);
    const b = map.get(key) ?? {
      key,
      calls: 0,
      costUsd: 0,
      inputTokens: 0,
      outputTokens: 0,
      cacheReadTokens: 0,
      cacheWriteTokens: 0,
    };
    b.calls += 1;
    b.costUsd += Number(r.cost_usd);
    b.inputTokens += r.input_tokens;
    b.outputTokens += r.output_tokens;
    b.cacheReadTokens += r.cache_read_tokens;
    b.cacheWriteTokens += r.cache_write_tokens;
    map.set(key, b);
  }
  return [...map.values()].map((b) => ({ ...b, costUsd: round6(b.costUsd) })).sort((a, b) => b.costUsd - a.costUsd);
}

export function summarize(rows: UsageRow[], limitUsd: number, warnRatio: number, now: Date): UsageSummary {
  const totalUsd = round6(rows.reduce((s, r) => s + Number(r.cost_usd), 0));
  return {
    month: monthStartUtc(now).slice(0, 7),
    totalUsd,
    limitUsd,
    warnRatio,
    level: budgetLevel(totalUsd, limitUsd, warnRatio),
    byModel: bucketBy(rows, (r) => r.model),
    // "chat.answer" and "chat.router" both roll up into "chat", etc.
    byRoute: bucketBy(rows, (r) => r.route.split(".")[0] ?? r.route),
  };
}

export async function loadUsage(db: SupabaseClient, householdId: string, now = new Date()): Promise<UsageSummary> {
  const [{ data: budget, error: e1 }, { data: rows, error: e2 }] = await Promise.all([
    db.from("ai_budget").select("monthly_limit_usd, warn_ratio").eq("household_id", householdId).maybeSingle(),
    db
      .from("ai_usage")
      .select("route, model, input_tokens, output_tokens, cache_read_tokens, cache_write_tokens, cost_usd")
      .eq("household_id", householdId)
      .gte("created_at", monthStartUtc(now)),
  ]);
  if (e1 || e2) throw new Error("usage_load_failed");
  const limitUsd = budget ? Number(budget.monthly_limit_usd) : DEFAULT_MONTHLY_LIMIT_USD;
  const warnRatio = budget ? Number(budget.warn_ratio) : DEFAULT_WARN_RATIO;
  return summarize((rows ?? []) as UsageRow[], limitUsd, warnRatio, now);
}
