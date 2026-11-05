// Model ids and prices. Pure, no I/O.

export const MODELS = {
  haiku: "claude-haiku-5-5",
  sonnet: "claude-sonnet-5-5",
  opus: "claude-opus-5-5",
} as const;

export type ModelId = (typeof MODELS)[keyof typeof MODELS];

// USD per million tokens. Cache writes are billed at 1.25x the input rate
// (5-minute TTL). Cache reads have their own rate.
export interface Price {
  input: number;
  output: number;
  cacheRead: number;
}

export const PRICES: Record<string, Price> = {
  "claude-haiku-5-5": { input: 0.1, output: 0.5, cacheRead: 0.01 },
  "claude-sonnet-5-5": { input: 2, output: 10, cacheRead: 0.2 },
  "claude-opus-5-5": { input: 4, output: 20, cacheRead: 0.2 },
  // Models that server-side fallback can route to after a refusal.
  "claude-sonnet-5": { input: 2, output: 10, cacheRead: 0.2 },
  "claude-opus-5": { input: 5, output: 25, cacheRead: 0.5 },
  "claude-opus-4-8": { input: 5, output: 25, cacheRead: 0.5 },
};

// Claude Haiku 5.5 bills prompts over 100K tokens at a higher rate card.
const HAIKU_LONG_PROMPT = { threshold: 100_000, price: { input: 0.5, output: 2.5, cacheRead: 0.05 } };

export const CACHE_WRITE_MULTIPLIER = 1.25;

export interface TokenUsage {
  input_tokens: number; // uncached input
  output_tokens: number;
  cache_read_input_tokens?: number | null;
  cache_creation_input_tokens?: number | null;
}

export function priceFor(model: string, promptTokens = 0): Price {
  if (model === MODELS.haiku && promptTokens > HAIKU_LONG_PROMPT.threshold) {
    return HAIKU_LONG_PROMPT.price;
  }
  const price = PRICES[model];
  if (!price) {
    // Unknown model: bill at the most expensive known rate so the budget errs safe.
    return { input: 5, output: 25, cacheRead: 0.5 };
  }
  return price;
}

// Cost in USD, rounded to 6 decimals (matches ai_usage.cost_usd numeric(10,6)).
export function computeCost(model: string, usage: TokenUsage): number {
  const cacheRead = usage.cache_read_input_tokens ?? 0;
  const cacheWrite = usage.cache_creation_input_tokens ?? 0;
  const promptTokens = usage.input_tokens + cacheRead + cacheWrite;
  const p = priceFor(model, promptTokens);
  const dollars =
    (usage.input_tokens * p.input +
      usage.output_tokens * p.output +
      cacheRead * p.cacheRead +
      cacheWrite * p.input * CACHE_WRITE_MULTIPLIER) /
    1_000_000;
  return Math.round(dollars * 1_000_000) / 1_000_000;
}
