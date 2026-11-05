import { describe, expect, it } from "vitest";
import { budgetLevel, budgetNotice, decideModel, monthStartUtc, type BudgetStatus } from "../lib/budget.js";
import { buildParams } from "../lib/claude.js";
import { chooseAnswerModel } from "../lib/chat.js";
import { defaultRoute } from "../lib/router.js";
import { MODELS } from "../lib/pricing.js";
import { summarize } from "../lib/usage.js";

const status = (spentUsd: number, limitUsd = 30): BudgetStatus => ({
  spentUsd,
  limitUsd,
  warnRatio: 0.8,
  level: budgetLevel(spentUsd, limitUsd, 0.8),
});

describe("budgetLevel", () => {
  it("is ok below 80%", () => expect(budgetLevel(23.99, 30, 0.8)).toBe("ok"));
  it("warns at exactly 80%", () => expect(budgetLevel(24, 30, 0.8)).toBe("warning"));
  it("is over at exactly 100%", () => expect(budgetLevel(30, 30, 0.8)).toBe("over"));
  it("is over when the limit is zero", () => expect(budgetLevel(0, 0, 0.8)).toBe("over"));
});

describe("decideModel", () => {
  it("allows any model under budget", () => {
    expect(decideModel(status(5), MODELS.opus)).toEqual({ model: MODELS.opus, downgraded: false, warning: false });
  });

  it("flags a warning at 80% but keeps the model", () => {
    expect(decideModel(status(25), MODELS.sonnet)).toEqual({ model: MODELS.sonnet, downgraded: false, warning: true });
  });

  it("drops Sonnet and Opus to Haiku at 100%", () => {
    expect(decideModel(status(30), MODELS.sonnet)).toMatchObject({ model: MODELS.haiku, downgraded: true });
    expect(decideModel(status(31), MODELS.opus)).toMatchObject({ model: MODELS.haiku, downgraded: true });
  });

  it("keeps Haiku (extraction, routing) working at 100%", () => {
    expect(decideModel(status(40), MODELS.haiku)).toMatchObject({ model: MODELS.haiku, downgraded: false });
  });

  it("produces a plain notice only when needed", () => {
    expect(budgetNotice(decideModel(status(1), MODELS.sonnet))).toBeNull();
    expect(budgetNotice(decideModel(status(25), MODELS.sonnet))).toMatch(/80%/);
    expect(budgetNotice(decideModel(status(30), MODELS.sonnet))).toMatch(/limit/);
  });
});

describe("monthStartUtc", () => {
  it("returns the first of the month", () => {
    expect(monthStartUtc(new Date("2026-11-04T18:00:00Z"))).toBe("2026-11-01T00:00:00.000Z");
  });
});

describe("chooseAnswerModel", () => {
  const route = defaultRoute("hi");
  it("uses Sonnet at low effort for simple requests", () => {
    expect(chooseAnswerModel({ ...route, complexity: "simple" }, false)).toEqual({ model: MODELS.sonnet, effort: "low" });
  });
  it("escalates to Opus when the router says deep", () => {
    expect(chooseAnswerModel({ ...route, complexity: "deep" }, false).model).toBe(MODELS.opus);
  });
  it("escalates to Opus when the client sends deep: true", () => {
    expect(chooseAnswerModel({ ...route, complexity: "simple" }, true).model).toBe(MODELS.opus);
  });
});

describe("buildParams", () => {
  const base = { model: MODELS.sonnet, effort: "low" as const, maxTokens: 100, messages: [] };
  it("never disables thinking and sets effort", () => {
    const p = buildParams(base, MODELS.sonnet);
    expect(p.thinking).toEqual({ type: "adaptive" });
    expect(p.output_config?.effort).toBe("low");
    expect(p).not.toHaveProperty("tool_choice");
  });
  it("turns on server-side fallback for Sonnet and Opus only", () => {
    expect(buildParams(base, MODELS.sonnet).fallbacks).toBe("default");
    expect(buildParams(base, MODELS.opus).betas).toEqual(["server-side-fallback-2026-07-01"]);
    expect(buildParams(base, MODELS.haiku).fallbacks).toBeUndefined();
  });
});

describe("usage summary", () => {
  it("groups by model and by top-level route", () => {
    const rows = [
      { route: "chat.answer", model: MODELS.sonnet, input_tokens: 10, output_tokens: 5, cache_read_tokens: 0, cache_write_tokens: 0, cost_usd: "0.5" },
      { route: "chat.router", model: MODELS.haiku, input_tokens: 10, output_tokens: 5, cache_read_tokens: 0, cache_write_tokens: 0, cost_usd: "0.01" },
      { route: "capture.extract", model: MODELS.haiku, input_tokens: 10, output_tokens: 5, cache_read_tokens: 3, cache_write_tokens: 0, cost_usd: 0.02 },
    ];
    const s = summarize(rows, 30, 0.8, new Date("2026-11-04T00:00:00Z"));
    expect(s.month).toBe("2026-11");
    expect(s.totalUsd).toBeCloseTo(0.53, 6);
    expect(s.byRoute.find((b) => b.key === "chat")).toMatchObject({ calls: 2, costUsd: 0.51 });
    expect(s.byModel.find((b) => b.key === MODELS.haiku)).toMatchObject({ calls: 2, cacheReadTokens: 3 });
    expect(s.level).toBe("ok");
  });
});
