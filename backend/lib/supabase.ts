import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { env } from "./env.js";

// A Supabase client that acts AS the signed-in user (publishable key + the
// user's JWT), so row-level security applies to every query.
export function userClient(jwt: string): SupabaseClient {
  return createClient(env("SUPABASE_URL"), env("SUPABASE_PUBLISHABLE_KEY"), {
    global: { headers: { Authorization: `Bearer ${jwt}` } },
    auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
  });
}

// Service-role client. Bypasses RLS. Use ONLY for writing ai_usage rows and
// inside cron endpoints.
let service: SupabaseClient | null = null;
export function serviceClient(): SupabaseClient {
  if (!service) {
    service = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"), {
      auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
    });
  }
  return service;
}
