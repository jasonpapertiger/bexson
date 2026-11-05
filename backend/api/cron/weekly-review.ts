import { env } from "../../lib/env.js";
import { handler, HttpError, json } from "../../lib/http.js";
import { serviceClient } from "../../lib/supabase.js";
import { runWeeklyReview, secretMatches } from "../../lib/weeklyReview.js";

// POST /api/cron/weekly-review — called by Supabase pg_cron with header x-cron-secret.
export const POST = handler("cron.weekly_review", async (request: Request) => {
  if (!secretMatches(request.headers.get("x-cron-secret"), env("CRON_SHARED_SECRET"))) {
    throw new HttpError(401, "unauthorized", "Bad cron secret.");
  }
  const result = await runWeeklyReview(serviceClient());
  return json(result);
});
