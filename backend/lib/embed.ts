import { env } from "./env.js";

export const EMBEDDING_DIMS = 384;

// Calls the Supabase `embed` Edge Function with the user's JWT and returns
// one 384-dim normalized vector per input string.
export async function embed(jwt: string, input: string[]): Promise<number[][]> {
  if (input.length === 0) return [];
  const response = await fetch(`${env("SUPABASE_URL")}/functions/v1/embed`, {
    method: "POST",
    headers: {
      authorization: `Bearer ${jwt}`,
      apikey: env("SUPABASE_PUBLISHABLE_KEY"),
      "content-type": "application/json",
    },
    body: JSON.stringify({ input }),
    signal: AbortSignal.timeout(15_000),
  });
  if (!response.ok) throw Object.assign(new Error("embed_failed"), { status: response.status });
  const body = (await response.json()) as { embeddings?: unknown };
  const embeddings = body.embeddings;
  if (
    !Array.isArray(embeddings) ||
    embeddings.length !== input.length ||
    !embeddings.every((e) => Array.isArray(e) && e.length === EMBEDDING_DIMS)
  ) {
    throw Object.assign(new Error("embed_bad_response"), { code: "embed_bad_response" });
  }
  return embeddings as number[][];
}

// pgvector's text input format. PostgREST casts it to vector(384).
export function toVectorLiteral(vector: number[]): string {
  return JSON.stringify(vector);
}
