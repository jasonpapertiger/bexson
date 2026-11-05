import { requireUser } from "../lib/auth.js";
import { parseCaptureBody, runCapture } from "../lib/capture.js";
import { handler, json, readJson } from "../lib/http.js";

// POST /api/capture — share sheet: text, link, photo or PDF into memory.
export const POST = handler("capture", async (request: Request) => {
  const auth = await requireUser(request);
  const body = parseCaptureBody(await readJson(request));
  const result = await runCapture(auth, body);
  return json(result);
});
