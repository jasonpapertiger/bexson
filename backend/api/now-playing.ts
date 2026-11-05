import { requireUser } from "../lib/auth.js";
import { handler, json } from "../lib/http.js";
import { loadNowPlaying } from "../lib/nowPlaying.js";

// GET /api/now-playing — {nowPlaying: NowPlaying | null}. Null means hide the pill.
export const GET = handler("now-playing", async (request: Request) => {
  await requireUser(request);
  return json({ nowPlaying: await loadNowPlaying() });
});
