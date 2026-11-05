import type { SupabaseClient } from "@supabase/supabase-js";

export interface Person {
  id: string;
  kind: "parent" | "child";
  display_name: string;
  birthdate: string | null;
  likes: string[];
  dislikes: string[];
  notes: string;
  auth_user_id: string | null;
  sort: number;
}

export async function loadPeople(db: SupabaseClient, householdId: string): Promise<Person[]> {
  const { data, error } = await db
    .from("people")
    .select("id, kind, display_name, birthdate, likes, dislikes, notes, auth_user_id, sort")
    .eq("household_id", householdId)
    .order("sort")
    .order("display_name");
  if (error) throw new Error("people_load_failed");
  return (data ?? []) as Person[];
}

// Age in whole years from a YYYY-MM-DD birthdate. Never stored.
export function ageOn(birthdate: string | null, today: Date): number | null {
  if (!birthdate) return null;
  const [y, m, d] = birthdate.split("-").map(Number);
  if (!y || !m || !d) return null;
  let age = today.getUTCFullYear() - y;
  const beforeBirthday =
    today.getUTCMonth() + 1 < m || (today.getUTCMonth() + 1 === m && today.getUTCDate() < d);
  if (beforeBirthday) age -= 1;
  return age;
}

// The cached roster block: names, roles, ages and ids only. Sorted so the
// text is byte-identical between requests (a prompt-cache requirement).
// Ages change at most once a year per person, so the cache stays warm.
export function rosterText(people: Person[], today: Date): string {
  const lines = [...people]
    .sort((a, b) => a.sort - b.sort || a.display_name.localeCompare(b.display_name) || a.id.localeCompare(b.id))
    .map((p) => {
      const age = ageOn(p.birthdate, today);
      const ageText = age === null ? "" : `, age ${age}`;
      return `- ${p.display_name} (${p.kind}${ageText}) id=${p.id}`;
    });
  return `<family_roster>\n${lines.join("\n")}\n</family_roster>`;
}

export function displayNameForUser(people: Person[], authUserId: string | null): string | null {
  if (!authUserId) return null;
  return people.find((p) => p.auth_user_id === authUserId)?.display_name ?? null;
}

// Keeps only ids that belong to this household's roster.
export function knownPersonIds(people: Person[], ids: unknown): string[] {
  if (!Array.isArray(ids)) return [];
  const known = new Set(people.map((p) => p.id));
  return [...new Set(ids.filter((id): id is string => typeof id === "string" && known.has(id)))];
}
