import type { SupabaseClient } from "@supabase/supabase-js";
import { HttpError } from "./http.js";
import { userClient } from "./supabase.js";

export interface AuthContext {
  jwt: string;
  userId: string;
  householdId: string;
  personId: string; // the caller's row in `people`
  db: SupabaseClient; // acts as the user; RLS applies
}

export function bearerToken(request: Request): string {
  const header = request.headers.get("authorization") ?? "";
  const match = /^Bearer\s+(\S+)$/i.exec(header);
  if (!match || !match[1]) {
    throw new HttpError(401, "unauthorized", "Sign in again.");
  }
  return match[1];
}

// Verifies the user's Supabase JWT and finds their household. Only parents
// linked to a `people` row get through.
export async function requireUser(request: Request): Promise<AuthContext> {
  const jwt = bearerToken(request);
  const db = userClient(jwt);

  const { data: userData, error: userError } = await db.auth.getUser(jwt);
  if (userError || !userData?.user) {
    throw new HttpError(401, "unauthorized", "Sign in again.");
  }
  const userId = userData.user.id;

  const { data: person, error: personError } = await db
    .from("people")
    .select("id, household_id")
    .eq("auth_user_id", userId)
    .eq("kind", "parent")
    .maybeSingle();
  if (personError) throw new HttpError(500, "db_error", "Couldn't load your account.");
  if (!person) throw new HttpError(403, "not_a_parent", "This account isn't part of the family.");

  return { jwt, userId, householdId: person.household_id as string, personId: person.id as string, db };
}
