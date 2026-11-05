// Tiny structured logger. It only ever writes an allowlisted set of fields:
// ids, route, latency, model, counts and error codes. Message text, facts,
// prompts, URLs and tokens must never be passed here, and anything not on
// the allowlist is dropped.

const ALLOWED_KEYS = new Set([
  "route",
  "event",
  "ms",
  "status",
  "code",
  "model",
  "userId",
  "householdId",
  "threadId",
  "messageId",
  "questionId",
  "sourceId",
  "factId",
  "todoId",
  "count",
  "costUsd",
  "stopReason",
]);

export type LogFields = Record<string, string | number | boolean | null | undefined>;

export function sanitize(fields: LogFields): Record<string, string | number | boolean> {
  const out: Record<string, string | number | boolean> = {};
  for (const [key, value] of Object.entries(fields)) {
    if (!ALLOWED_KEYS.has(key) || value === undefined || value === null) continue;
    // Strings are capped so a mistake can't dump a whole document into the logs.
    out[key] = typeof value === "string" ? value.slice(0, 80) : value;
  }
  return out;
}

export function logInfo(fields: LogFields): void {
  console.log(JSON.stringify({ level: "info", ...sanitize(fields) }));
}

export function logError(fields: LogFields): void {
  console.error(JSON.stringify({ level: "error", ...sanitize(fields) }));
}

// Turns any thrown value into a short, safe error code (never the message,
// which can contain user content echoed back by an API).
export function errorCode(err: unknown): string {
  if (err && typeof err === "object") {
    const e = err as { code?: unknown; status?: unknown; name?: unknown };
    if (typeof e.code === "string" && /^[A-Za-z0-9_.-]{1,40}$/.test(e.code)) return e.code;
    if (typeof e.status === "number") return `http_${e.status}`;
    if (typeof e.name === "string") return e.name.slice(0, 40);
  }
  return "unknown";
}
