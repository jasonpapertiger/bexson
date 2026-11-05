import { requireUser } from "../../../lib/auth.js";
import { loadBudget } from "../../../lib/budget.js";
import { handler, HttpError, isUuid, json, readJson } from "../../../lib/http.js";
import { resolveQuestion } from "../../../lib/memory/resolve.js";
import { createMemoryStore } from "../../../lib/memory/store.js";
import { loadPeople } from "../../../lib/people.js";

// Pulls the id out of /api/questions/<id>/resolve.
export function questionIdFromUrl(url: string): string {
  const match = /\/api\/questions\/([^/]+)\/resolve\/?$/.exec(new URL(url).pathname);
  const id = match?.[1] ? decodeURIComponent(match[1]) : "";
  if (!isUuid(id)) throw new HttpError(400, "bad_id", "Invalid question id.");
  return id;
}

// POST /api/questions/:id/resolve — body {choice}
export const POST = handler("questions.resolve", async (request: Request) => {
  const questionId = questionIdFromUrl(request.url);
  const auth = await requireUser(request);
  const body = (await readJson(request)) as { choice?: unknown };
  if (typeof body.choice !== "string" || !body.choice) {
    throw new HttpError(400, "bad_request", "Send {choice}.");
  }

  const [budget, people] = await Promise.all([loadBudget(auth.db, auth.householdId), loadPeople(auth.db, auth.householdId)]);
  const deps = createMemoryStore({
    db: auth.db,
    jwt: auth.jwt,
    householdId: auth.householdId,
    people,
    claude: { householdId: auth.householdId, userId: auth.userId, route: "questions.resolve", budget, db: auth.db },
  });

  const result = await resolveQuestion(auth.db, deps, auth.userId, questionId, body.choice);
  return json(result);
});
