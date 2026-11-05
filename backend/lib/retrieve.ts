// Memory retrieval for chat: hybrid search (vector + full text) via the
// match_facts RPC, which runs as the user so RLS hides the other parent's
// private facts. Also picks only the profile fields a question needs.

import type { SupabaseClient } from "@supabase/supabase-js";
import { untrustedBlock, type RetrievedFact } from "./citations.js";
import { embed, toVectorLiteral } from "./embed.js";
import { displayNameForUser, type Person } from "./people.js";

export interface RetrieveContext {
  db: SupabaseClient;
  jwt: string;
  people: Person[];
}

interface MatchRow {
  id: string;
  statement: string;
  visibility: string;
  added_by: string | null;
  source_id: string | null;
  created_at: string;
  fact_date: string | null;
  score: number;
}

export async function retrieveFacts(
  ctx: RetrieveContext,
  query: string,
  personIds: string[],
  limit = 12,
): Promise<RetrievedFact[]> {
  const [vector] = await embed(ctx.jwt, [query]);
  if (!vector) return [];
  const literal = toVectorLiteral(vector);

  const searches = [
    ctx.db.rpc("match_facts", { query_embedding: literal, query_text: query, match_count: limit, person_filter: null }),
  ];
  if (personIds.length > 0) {
    // A second pass focused on the people mentioned, so their facts aren't crowded out.
    searches.push(
      ctx.db.rpc("match_facts", {
        query_embedding: literal,
        query_text: query,
        match_count: Math.ceil(limit / 2),
        person_filter: personIds,
      }),
    );
  }
  const results = await Promise.all(searches);
  if (results.some((r) => r.error)) throw new Error("match_facts_failed");

  const merged = mergeMatches(results.map((r) => (r.data ?? []) as MatchRow[]), limit);
  return attachSources(ctx, merged);
}

// Interleaves result lists (focused list first), dropping duplicates.
export function mergeMatches(lists: MatchRow[][], limit: number): MatchRow[] {
  const ordered = lists.length > 1 ? [lists[1]!, lists[0]!] : lists;
  const seen = new Set<string>();
  const out: MatchRow[] = [];
  const maxLen = Math.max(0, ...ordered.map((l) => l.length));
  for (let i = 0; i < maxLen && out.length < limit; i++) {
    for (const list of ordered) {
      const row = list[i];
      if (row && !seen.has(row.id) && out.length < limit) {
        seen.add(row.id);
        out.push(row);
      }
    }
  }
  return out;
}

async function attachSources(ctx: RetrieveContext, rows: MatchRow[]): Promise<RetrievedFact[]> {
  const sourceIds = [...new Set(rows.map((r) => r.source_id).filter((id): id is string => !!id))];
  const kinds = new Map<string, string>();
  if (sourceIds.length > 0) {
    const { data } = await ctx.db.from("memory_sources").select("id, kind").in("id", sourceIds);
    for (const s of data ?? []) kinds.set(s.id as string, s.kind as string);
  }
  return rows.map((r) => ({
    fact_id: r.id,
    statement: r.statement,
    source_id: r.source_id,
    source_kind: r.source_id ? (kinds.get(r.source_id) ?? null) : null,
    added_by_name: displayNameForUser(ctx.people, r.added_by),
    created_at: r.created_at,
    fact_date: r.fact_date,
  }));
}

export type ProfileField = "likes" | "dislikes" | "notes";

// Only the requested fields, only for the relevant people. Names and ages
// are always in the cached roster, so they're not repeated here.
export function profileContext(people: Person[], personIds: string[], fields: ProfileField[]): string {
  if (fields.length === 0) return "";
  const targets = personIds.length > 0 ? people.filter((p) => personIds.includes(p.id)) : people;
  const blocks: string[] = [];
  for (const person of targets) {
    const lines: string[] = [];
    if (fields.includes("likes") && person.likes.length > 0) lines.push(`Likes: ${person.likes.join(", ")}`);
    if (fields.includes("dislikes") && person.dislikes.length > 0) lines.push(`Dislikes: ${person.dislikes.join(", ")}`);
    if (fields.includes("notes") && person.notes.trim()) lines.push(`Notes: ${person.notes.trim()}`);
    if (lines.length > 0) {
      blocks.push(untrustedBlock(`profile:${person.id}`, lines.join("\n"), { person: person.display_name }));
    }
  }
  return blocks.length > 0 ? `<profiles>\n${blocks.join("\n")}\n</profiles>` : "";
}
