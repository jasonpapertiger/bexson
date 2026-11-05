import { requireUser } from "../lib/auth.js";
import { parseChatBody, runChat } from "../lib/chat.js";
import { handler, HttpError, readJson } from "../lib/http.js";
import { errorCode, logError, logInfo } from "../lib/log.js";
import { sseResponse } from "../lib/sse.js";

// POST /api/chat — streams Server-Sent Events. See README for the event contract.
export const POST = handler("chat", async (request: Request) => {
  const auth = await requireUser(request);
  const body = parseChatBody(await readJson(request));
  const started = Date.now();

  return sseResponse(async (out) => {
    try {
      await runChat(auth, body, out);
      logInfo({ route: "chat", event: "stream_done", userId: auth.userId, ms: Date.now() - started });
    } catch (err) {
      const code = err instanceof HttpError ? err.code : errorCode(err);
      logError({ route: "chat", event: "stream_failed", userId: auth.userId, code, ms: Date.now() - started });
      out.send("error", {
        code: err instanceof HttpError ? err.code : "internal",
        message: err instanceof HttpError ? err.message : "Something went wrong. Try again.",
      });
    }
  });
});
