import { requireUser } from "../lib/auth.js";
import { handler, json } from "../lib/http.js";
import { loadUsage } from "../lib/usage.js";

// GET /api/usage — this month's spend by model and by feature, plus the limit.
export const GET = handler("usage", async (request: Request) => {
  const auth = await requireUser(request);
  return json(await loadUsage(auth.db, auth.householdId));
});
