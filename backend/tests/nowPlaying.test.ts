import { beforeEach, describe, expect, it, vi } from "vitest";
import { loadNowPlaying, parseWhatsOn, resetNowPlayingCache } from "../lib/nowPlaying.js";

const START = 1793888241; // 14:17:21Z
const feed = (over: Record<string, unknown> = {}, entry: Record<string, unknown> = {}) => ({
  current_playlist_item: {
    start_time_ts: START,
    playlist_page_url: "http://www.wqxr.org/playlists/show/morning-paul/2026/nov/05/",
    catalog_entry: {
      title: 'Symphony No. 41 in C,  K. 551, "Jupiter"',
      composer: { name: "Wolfgang Amadeus Mozart" },
      soloists: [],
      ensemble: { name: "Bavarian Radio Symphony Orchestra" },
      conductor: { name: "Herbert Blomstedt" },
      length: 2299,
      ...entry,
    },
    ...over,
  },
});
const during = (START + 600) * 1000;

describe("parseWhatsOn", () => {
  it("reads the current piece", () => {
    const np = parseWhatsOn(feed(), during)!;
    expect(np.title).toBe('Symphony No. 41 in C, K. 551, "Jupiter"');
    expect(np.composer).toBe("Wolfgang Amadeus Mozart");
    expect(np.performer).toBe("Bavarian Radio Symphony Orchestra");
    expect(np.playlistUrl).toBe("https://www.wqxr.org/playlists/show/morning-paul/2026/nov/05/");
    expect(np.endsAt).toBe(new Date((START + 2299) * 1000).toISOString());
  });
  it("prefers a soloist as the performer", () => {
    const np = parseWhatsOn(feed({}, { soloists: [{ musician: { name: "Seong-Jin Cho" } }] }), during)!;
    expect(np.performer).toBe("Seong-Jin Cho");
  });
  it("hides when missing, stale, or not music", () => {
    expect(parseWhatsOn(null, during)).toBeNull();
    expect(parseWhatsOn({ current_playlist_item: null }, during)).toBeNull();
    expect(parseWhatsOn(feed({ catalog_entry: null }), during)).toBeNull();
    expect(parseWhatsOn(feed({}, { composer: null }), during)).toBeNull();
    expect(parseWhatsOn(feed(), (START + 2299 + 300) * 1000)).toBeNull();
  });
  it("never links outside wqxr.org", () => {
    const np = parseWhatsOn(feed({ playlist_page_url: "https://evil.example/x" }), during)!;
    expect(np.playlistUrl).toBe("https://www.wqxr.org/playlist-daily/");
  });
});

describe("loadNowPlaying", () => {
  beforeEach(() => resetNowPlayingCache());
  it("fetches at most once a minute", async () => {
    const fetcher = vi.fn(async () => new Response(JSON.stringify(feed())));
    await loadNowPlaying(during, fetcher as unknown as typeof fetch);
    await loadNowPlaying(during + 30_000, fetcher as unknown as typeof fetch);
    expect(fetcher).toHaveBeenCalledTimes(1);
    await loadNowPlaying(during + 61_000, fetcher as unknown as typeof fetch);
    expect(fetcher).toHaveBeenCalledTimes(2);
  });
  it("returns null when the feed fails", async () => {
    const fetcher = vi.fn(async () => { throw new Error("down"); });
    expect(await loadNowPlaying(during, fetcher as unknown as typeof fetch)).toBeNull();
  });
});
