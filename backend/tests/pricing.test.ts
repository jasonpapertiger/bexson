import { describe, expect, it } from "vitest";
import { computeCost, MODELS, priceFor } from "../lib/pricing.js";

describe("computeCost", () => {
  it("prices Haiku input and output", () => {
    // 100K in at $0.10/M + 100K out at $0.50/M
    expect(computeCost(MODELS.haiku, { input_tokens: 100_000, output_tokens: 100_000 })).toBeCloseTo(0.06, 6);
  });

  it("prices Sonnet with cache reads and writes", () => {
    const cost = computeCost(MODELS.sonnet, {
      input_tokens: 10_000, // 10k * $2/M = 0.02
      output_tokens: 1_000, // 1k * $10/M = 0.01
      cache_read_input_tokens: 100_000, // 100k * $0.20/M = 0.02
      cache_creation_input_tokens: 4_000, // 4k * $2 * 1.25 /M = 0.01
    });
    expect(cost).toBeCloseTo(0.06, 6);
  });

  it("prices Opus with cache reads at $0.20/MTok and writes at 1.25x input", () => {
    const cost = computeCost(MODELS.opus, {
      input_tokens: 0,
      output_tokens: 0,
      cache_read_input_tokens: 1_000_000,
      cache_creation_input_tokens: 1_000_000,
    });
    expect(cost).toBeCloseTo(0.2 + 4 * 1.25, 6);
  });

  it("treats null cache fields as zero", () => {
    expect(
      computeCost(MODELS.opus, {
        input_tokens: 1000,
        output_tokens: 500,
        cache_read_input_tokens: null,
        cache_creation_input_tokens: null,
      }),
    ).toBeCloseTo((1000 * 4 + 500 * 20) / 1e6, 6);
  });

  it("uses the higher Haiku rate card for prompts over 100K tokens", () => {
    expect(priceFor(MODELS.haiku, 150_000).input).toBe(0.5);
    expect(priceFor(MODELS.haiku, 50_000).input).toBe(0.1);
  });

  it("bills unknown models at a safe high rate", () => {
    expect(priceFor("claude-unknown").output).toBeGreaterThanOrEqual(20);
  });

  it("rounds to 6 decimals", () => {
    const cost = computeCost(MODELS.haiku, { input_tokens: 1, output_tokens: 1 });
    expect(cost).toBe(0.000001);
  });
});
