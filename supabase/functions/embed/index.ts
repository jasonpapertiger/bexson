// Supabase Edge Function: embed
// POST {input: string[]} -> {embeddings: number[][]}  (384-dim, normalized, gte-small)
//
// Deploy with JWT verification ON (the default): only signed-in users can call it.
//   supabase functions deploy embed
// The Bexson backend calls it with the parent's own JWT.

import "jsr:@supabase/functions-js/edge-runtime.d.ts";

const MAX_INPUTS = 32;
const MAX_CHARS = 8_000; // gte-small truncates at 512 tokens anyway

const model = new Supabase.ai.Session("gte-small");

function error(status: number, code: string): Response {
  return Response.json({ error: { code } }, { status });
}

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return error(405, "method_not_allowed");

  let body: unknown;
  try {
    body = await req.json();
  } catch {
    return error(400, "bad_json");
  }

  const input = (body as { input?: unknown })?.input;
  if (
    !Array.isArray(input) ||
    input.length === 0 ||
    input.length > MAX_INPUTS ||
    !input.every((s) => typeof s === "string" && s.trim().length > 0)
  ) {
    return error(400, "bad_input");
  }

  const embeddings: number[][] = [];
  for (const text of input as string[]) {
    const vector = await model.run(text.slice(0, MAX_CHARS), { mean_pool: true, normalize: true });
    embeddings.push(Array.from(vector as ArrayLike<number>));
  }

  return Response.json({ embeddings });
});
