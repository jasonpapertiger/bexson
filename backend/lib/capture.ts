// POST /api/capture: share-sheet input -> memory_source -> extraction -> memory rules.

import type { BetaContentBlockParam } from "@anthropic-ai/sdk/resources/beta/messages/messages";
import * as z from "zod/v4";
import type { AuthContext } from "./auth.js";
import { loadBudget } from "./budget.js";
import { untrustedBlock } from "./citations.js";
import type { ClaudeContext } from "./claude.js";
import { HttpError } from "./http.js";
import { extractFacts } from "./memory/extract.js";
import { processCandidates } from "./memory/process.js";
import { createMemoryStore } from "./memory/store.js";
import type { MemoryOutcome } from "./memory/types.js";
import { loadPeople } from "./people.js";
import { checkStoragePath, createSource, fetchLink, fileBlock, linkBlock } from "./sources.js";

export const CaptureBodySchema = z.object({
  kind: z.enum(["text", "link", "photo", "pdf"]),
  text: z.string().max(20_000).optional(),
  url: z.string().max(2000).optional(),
  storagePath: z.string().optional(),
});
export type CaptureBody = z.infer<typeof CaptureBodySchema>;

export interface CaptureResult extends MemoryOutcome {
  sourceId: string;
  refused: boolean;
}

export function parseCaptureBody(raw: unknown): CaptureBody {
  const parsed = CaptureBodySchema.safeParse(raw);
  if (!parsed.success) throw new HttpError(400, "bad_request", "Send {kind, text?, url?, storagePath?}.");
  const body = parsed.data;
  if (body.kind === "text" && !body.text?.trim()) throw new HttpError(400, "bad_request", "Text is empty.");
  if (body.kind === "link" && !body.url) throw new HttpError(400, "bad_request", "Missing url.");
  if ((body.kind === "photo" || body.kind === "pdf") && !body.storagePath) {
    throw new HttpError(400, "bad_request", "Missing storagePath.");
  }
  return body;
}

export async function runCapture(auth: AuthContext, body: CaptureBody): Promise<CaptureResult> {
  const { db, householdId, userId } = auth;
  const now = new Date();
  const [budget, people] = await Promise.all([loadBudget(db, householdId, now), loadPeople(db, householdId)]);
  const claude: ClaudeContext = { householdId, userId, route: "capture", budget, db };

  const note = body.text?.trim() ?? "";
  const content: BetaContentBlockParam[] = [];
  let sourceId: string;

  switch (body.kind) {
    case "text": {
      sourceId = await createSource(db, householdId, { kind: "share_text", excerpt: note });
      content.push({ type: "text", text: untrustedBlock("S1", note) });
      break;
    }
    case "link": {
      const link = await fetchLink(body.url!);
      sourceId = await createSource(db, householdId, {
        kind: "link",
        url: link.finalUrl,
        title: link.title,
        excerpt: link.text,
      });
      content.push(linkBlock("S1", link));
      if (note) content.push({ type: "text", text: untrustedBlock("S2", note, { role: "parent's note" }) });
      break;
    }
    case "photo":
    case "pdf": {
      const path = checkStoragePath(body.storagePath, householdId, userId);
      // The source row must exist before the download: storage RLS checks it.
      sourceId = await createSource(db, householdId, { kind: body.kind, storage_path: path, excerpt: note });
      content.push(await fileBlock(db, path, body.kind));
      if (note) content.push({ type: "text", text: untrustedBlock("S2", note, { role: "parent's note" }) });
      break;
    }
  }

  const { facts, refused } = await extractFacts(claude, people, content, now);
  const deps = createMemoryStore({ db, jwt: auth.jwt, householdId, people, claude });
  const outcome = await processCandidates(deps, facts, { sourceId });
  return { sourceId, refused, ...outcome };
}
