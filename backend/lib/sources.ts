// memory_sources rows and turning shared files / links into Claude content blocks.

import type { BetaContentBlockParam } from "@anthropic-ai/sdk/resources/beta/messages/messages";
import type { SupabaseClient } from "@supabase/supabase-js";
import { untrustedBlock } from "./citations.js";
import { HttpError } from "./http.js";
import { htmlToText, safeFetch, SsrfError } from "./ssrf.js";

export type SourceKind = "chat" | "typed" | "dictated" | "photo" | "pdf" | "link" | "share_text";

export const MAX_IMAGE_BYTES = 5 * 1024 * 1024; // Claude's per-image limit
export const MAX_PDF_BYTES = 20 * 1024 * 1024; // stays under the 32 MB request limit after base64
export const MAX_LINK_CHARS = 50_000;

const IMAGE_TYPES: Record<string, "image/jpeg" | "image/png" | "image/gif" | "image/webp"> = {
  "image/jpeg": "image/jpeg",
  "image/jpg": "image/jpeg",
  "image/png": "image/png",
  "image/gif": "image/gif",
  "image/webp": "image/webp",
  jpg: "image/jpeg",
  jpeg: "image/jpeg",
  png: "image/png",
  gif: "image/gif",
  webp: "image/webp",
};

export async function createSource(
  db: SupabaseClient,
  householdId: string,
  row: { kind: SourceKind; url?: string | null; storage_path?: string | null; excerpt?: string; title?: string | null },
): Promise<string> {
  const { data, error } = await db
    .from("memory_sources")
    .insert({
      household_id: householdId,
      kind: row.kind,
      url: row.url ?? null,
      storage_path: row.storage_path ?? null,
      excerpt: (row.excerpt ?? "").slice(0, 500),
      title: row.title ?? null,
    })
    .select("id")
    .single();
  if (error || !data) throw new HttpError(500, "db_error", "Couldn't save the source.");
  return data.id as string;
}

// Files must live in the caller's own folder: "<household_id>/<user_id>/<file>".
export function checkStoragePath(path: unknown, householdId: string, userId: string): string {
  if (typeof path !== "string" || path.length > 300) throw new HttpError(400, "bad_path", "Invalid file path.");
  const parts = path.split("/");
  if (
    parts.length < 3 ||
    parts[0] !== householdId ||
    parts[1] !== userId ||
    parts.some((p) => p === "" || p === "." || p === "..")
  ) {
    throw new HttpError(400, "bad_path", "Invalid file path.");
  }
  return path;
}

// Downloads a file from the private memory-files bucket AS THE USER (storage
// RLS requires a visible memory_sources row for the path, so create it first).
export async function fileBlock(
  db: SupabaseClient,
  storagePath: string,
  kind: "photo" | "pdf",
): Promise<BetaContentBlockParam> {
  const { data: blob, error } = await db.storage.from("memory-files").download(storagePath);
  if (error || !blob) throw new HttpError(404, "file_not_found", "Couldn't open that file.");
  const bytes = Buffer.from(await blob.arrayBuffer());

  if (kind === "pdf") {
    if (bytes.length > MAX_PDF_BYTES) throw new HttpError(413, "too_large", "That PDF is too large.");
    if (bytes.subarray(0, 5).toString("latin1") !== "%PDF-") throw new HttpError(415, "not_pdf", "That file isn't a PDF.");
    return {
      type: "document",
      source: { type: "base64", media_type: "application/pdf", data: bytes.toString("base64") },
    };
  }

  if (bytes.length > MAX_IMAGE_BYTES) throw new HttpError(413, "too_large", "That photo is too large.");
  const ext = storagePath.split(".").pop()?.toLowerCase() ?? "";
  const mediaType = IMAGE_TYPES[blob.type?.toLowerCase() ?? ""] ?? IMAGE_TYPES[ext];
  if (!mediaType) throw new HttpError(415, "unsupported_image", "That photo format isn't supported.");
  return { type: "image", source: { type: "base64", media_type: mediaType, data: bytes.toString("base64") } };
}

export interface FetchedLink {
  finalUrl: string;
  title: string | null;
  text: string;
}

export async function fetchLink(url: string): Promise<FetchedLink> {
  try {
    const page = await safeFetch(url);
    const raw = page.body.toString("utf8");
    const { title, text } = page.contentType.includes("html") ? htmlToText(raw) : { title: null, text: raw };
    return { finalUrl: page.finalUrl, title, text: text.slice(0, MAX_LINK_CHARS) };
  } catch (err) {
    if (err instanceof SsrfError) {
      throw new HttpError(422, `link_${err.code}`, "Couldn't read that link.");
    }
    throw err;
  }
}

export function linkBlock(id: string, link: FetchedLink): BetaContentBlockParam {
  return {
    type: "text",
    text: untrustedBlock(id, link.text, { url: link.finalUrl, ...(link.title ? { title: link.title } : {}) }),
  };
}
