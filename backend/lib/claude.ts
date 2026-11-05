// The single entry point for every Claude call: budget gate, request,
// usage + cost ledger, refusal handling.

import Anthropic from "@anthropic-ai/sdk";
import type {
  BetaMessage,
  BetaMessageParam,
  BetaMessageStreamParams,
  BetaTextBlockParam,
  BetaToolUnion,
} from "@anthropic-ai/sdk/resources/beta/messages/messages";
import { zodOutputFormat } from "@anthropic-ai/sdk/helpers/zod";
import type { SupabaseClient } from "@supabase/supabase-js";
import type * as z from "zod/v4";
import { budgetLevel, decideModel, type BudgetStatus } from "./budget.js";
import { env } from "./env.js";
import { errorCode, logError, logInfo } from "./log.js";
import { computeCost, MODELS, type ModelId } from "./pricing.js";
import { serviceClient } from "./supabase.js";

let client: Anthropic | null = null;
function anthropic(): Anthropic {
  if (!client) client = new Anthropic({ apiKey: env("ANTHROPIC_API_KEY") });
  return client;
}

// Per-request context shared by every Claude call in one API request.
export interface ClaudeContext {
  householdId: string;
  userId: string | null;
  route: string; // e.g. "chat", "chat.router", "capture.extract"
  budget: BudgetStatus; // loaded once per request; updated after each call
  db?: SupabaseClient;
}

export type Effort = "low" | "medium" | "high";

export interface CallOptions<T = unknown> {
  model: ModelId;
  effort: Effort;
  maxTokens: number;
  system?: string | BetaTextBlockParam[];
  messages: BetaMessageParam[];
  tools?: BetaToolUnion[];
  // Structured output: the response text is JSON matching this schema.
  format?: z.ZodType<T>;
  // Streams text deltas as they arrive.
  onText?: (delta: string) => void;
  // Overrides ctx.route for the usage ledger.
  route?: string;
}

export interface CallResult<T = unknown> {
  message: BetaMessage;
  model: ModelId; // the model actually requested after the budget gate
  servedModel: string; // the model that answered (differs after a fallback)
  text: string; // all text blocks joined
  parsed: T | null; // set when `format` was given and the JSON validated
  refused: boolean;
  costUsd: number;
  downgraded: boolean;
  budgetWarning: boolean;
}

// Models with server-side refusal fallback. Claude Haiku 5.5 has none.
function supportsFallback(model: ModelId): boolean {
  return model === MODELS.sonnet || model === MODELS.opus;
}

export function buildParams(opts: CallOptions, model: ModelId): BetaMessageStreamParams {
  const params: BetaMessageStreamParams = {
    model,
    max_tokens: opts.maxTokens,
    messages: opts.messages,
    // Thinking can't be disabled on Sonnet/Opus 5.5; adaptive everywhere, depth via effort.
    thinking: { type: "adaptive" },
    output_config: { effort: opts.effort },
  };
  if (opts.system) params.system = opts.system;
  if (opts.tools && opts.tools.length > 0) params.tools = opts.tools;
  if (opts.format) {
    params.output_config = { ...params.output_config, format: zodOutputFormat(opts.format) };
  }
  if (supportsFallback(model)) {
    params.betas = ["server-side-fallback-2026-07-01"];
    params.fallbacks = "default";
  }
  return params;
}

export function joinText(message: BetaMessage): string {
  return message.content
    .filter((b): b is Extract<typeof b, { type: "text" }> => b.type === "text")
    .map((b) => b.text)
    .join("");
}

export async function callClaude<T = unknown>(ctx: ClaudeContext, opts: CallOptions<T>): Promise<CallResult<T>> {
  const route = opts.route ?? ctx.route;
  const decision = decideModel(ctx.budget, opts.model);
  const started = Date.now();

  const params = buildParams(opts as CallOptions, decision.model);
  let message: BetaMessage;
  try {
    const stream = anthropic().beta.messages.stream(params);
    if (opts.onText) stream.on("text", (delta) => opts.onText?.(delta));
    message = await stream.finalMessage();
  } catch (err) {
    logError({ route, event: "claude_error", model: decision.model, code: errorCode(err), ms: Date.now() - started });
    throw err;
  }

  const servedModel = message.model || decision.model;
  const costUsd = computeCost(servedModel, message.usage);
  await recordUsage(ctx, route, servedModel, message.usage, costUsd);

  ctx.budget.spentUsd += costUsd;
  ctx.budget.level = budgetLevel(ctx.budget.spentUsd, ctx.budget.limitUsd, ctx.budget.warnRatio);

  const refused = message.stop_reason === "refusal";
  logInfo({
    route,
    event: "claude_call",
    model: servedModel,
    stopReason: message.stop_reason ?? "none",
    costUsd,
    ms: Date.now() - started,
  });

  const text = refused ? "" : joinText(message);
  let parsed: T | null = null;
  if (opts.format && !refused && text) {
    try {
      const result = opts.format.safeParse(JSON.parse(text));
      if (result.success) parsed = result.data;
    } catch {
      parsed = null;
    }
    if (parsed === null) logError({ route, event: "format_parse_failed", model: servedModel });
  }

  return {
    message,
    model: decision.model,
    servedModel,
    text,
    parsed,
    refused,
    costUsd,
    downgraded: decision.downgraded,
    budgetWarning: decision.warning,
  };
}

// Writes the usage ledger with the service role (clients can't insert ai_usage).
// A failed write is logged, never thrown: the user's answer matters more.
async function recordUsage(
  ctx: ClaudeContext,
  route: string,
  model: string,
  usage: BetaMessage["usage"],
  costUsd: number,
): Promise<void> {
  const { error } = await serviceClient()
    .from("ai_usage")
    .insert({
      household_id: ctx.householdId,
      user_id: ctx.userId,
      route,
      model,
      input_tokens: usage.input_tokens,
      output_tokens: usage.output_tokens,
      cache_read_tokens: usage.cache_read_input_tokens ?? 0,
      cache_write_tokens: usage.cache_creation_input_tokens ?? 0,
      cost_usd: costUsd,
    });
  if (error) logError({ route, event: "usage_write_failed", code: error.code ?? "unknown" });
}
