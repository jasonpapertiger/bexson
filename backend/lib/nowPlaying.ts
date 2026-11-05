// "Now on WQXR": what's playing, from WQXR's own whats-on feed.
// Source choice (tested Nov 5, 2026): the whats-on feed reports the current piece with a start
// time and length that line up with the clock. The stream's ICY metadata only carries ad markers,
// so it can't be used. Online Radio Box was not needed.

export const WHATS_ON_URL = "https://api.wnyc.org/api/v1/whats_on/wqxr/";
const CACHE_MS = 60_000;
const STALE_GRACE_S = 120;

export interface NowPlaying {
  station: "WQXR";
  title: string;
  composer: string;
  performer: string | null;
  startedAt: string;
  endsAt: string | null;
  playlistUrl: string;
}

interface Named { name?: unknown }
interface CatalogEntry {
  title?: unknown;
  composer?: Named | null;
  soloists?: { musician?: Named | null }[] | null;
  ensemble?: Named | null;
  conductor?: Named | null;
  length?: unknown;
}
interface PlaylistItem {
  start_time_ts?: unknown;
  playlist_page_url?: unknown;
  catalog_entry?: CatalogEntry | null;
}

function name(value: Named | null | undefined): string | null {
  return typeof value?.name === "string" && value.name.trim() ? value.name.trim() : null;
}

function clean(text: string): string {
  return text.replace(/\s+/g, " ").trim();
}

/** Turns the feed into a NowPlaying, or null when it's missing, stale, or not a piece of music. */
export function parseWhatsOn(raw: unknown, nowMs: number): NowPlaying | null {
  const item = (raw as { current_playlist_item?: PlaylistItem | null } | null)?.current_playlist_item;
  const entry = item?.catalog_entry;
  if (!item || !entry) return null; // talk, news, or between pieces

  const title = typeof entry.title === "string" ? clean(entry.title) : "";
  const composer = name(entry.composer);
  if (!title || !composer) return null; // not clearly a piece of music

  const start = typeof item.start_time_ts === "number" ? item.start_time_ts : NaN;
  if (!Number.isFinite(start)) return null;
  const length = typeof entry.length === "number" && entry.length > 0 ? entry.length : null;
  const nowS = nowMs / 1000;
  if (start > nowS + 60) return null; // clock skew or future entry
  if (length !== null && nowS > start + length + STALE_GRACE_S) return null; // already over
  if (length === null && nowS > start + 3 * 3600) return null; // no length and very old

  const soloist = (entry.soloists ?? []).map((s) => name(s?.musician)).find(Boolean) ?? null;
  const performer = soloist ?? name(entry.ensemble) ?? name(entry.conductor);

  const page = typeof item.playlist_page_url === "string" ? item.playlist_page_url : "";
  const playlistUrl = /^https?:\/\/(www\.)?wqxr\.org\//.test(page)
    ? page.replace(/^http:/, "https:")
    : "https://www.wqxr.org/playlist-daily/";

  return {
    station: "WQXR",
    title,
    composer,
    performer,
    startedAt: new Date(start * 1000).toISOString(),
    endsAt: length !== null ? new Date((start + length) * 1000).toISOString() : null,
    playlistUrl,
  };
}

let cache: { at: number; raw: unknown } | null = null;

/** Fetches the feed at most once a minute per server instance. */
export async function loadNowPlaying(
  nowMs = Date.now(),
  fetcher: typeof fetch = fetch,
): Promise<NowPlaying | null> {
  if (!cache || nowMs - cache.at > CACHE_MS) {
    try {
      const res = await fetcher(WHATS_ON_URL, {
        headers: { "user-agent": "Bexson/0.1 (private family app)" },
        signal: AbortSignal.timeout(5000),
      });
      cache = { at: nowMs, raw: res.ok ? await res.json() : null };
    } catch {
      cache = { at: nowMs, raw: null };
    }
  }
  return parseWhatsOn(cache.raw, nowMs);
}

export function resetNowPlayingCache(): void {
  cache = null;
}
