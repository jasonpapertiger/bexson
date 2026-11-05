// Server-side link fetching with SSRF protection:
// - https only, port 443, no credentials in the URL
// - every resolved IP must be public; the check runs inside the socket's DNS
//   lookup, so the address we vet is the address we connect to (no DNS rebinding)
// - redirects are re-validated hop by hop (max 3)
// - 2 MB body limit, 10 s overall timeout

import dns from "node:dns";
import https from "node:https";
import net from "node:net";
import type { LookupFunction } from "node:net";

export class SsrfError extends Error {
  constructor(public code: string) {
    super(code);
    this.name = "SsrfError";
  }
}

const blockedV4 = new net.BlockList();
for (const [addr, prefix] of [
  ["0.0.0.0", 8], // "this" network
  ["10.0.0.0", 8], // private
  ["100.64.0.0", 10], // carrier-grade NAT
  ["127.0.0.0", 8], // loopback
  ["169.254.0.0", 16], // link-local (cloud metadata lives here)
  ["172.16.0.0", 12], // private
  ["192.0.0.0", 24], // IETF protocol assignments
  ["192.0.2.0", 24], // TEST-NET-1
  ["192.88.99.0", 24], // 6to4 relay anycast
  ["192.168.0.0", 16], // private
  ["198.18.0.0", 15], // benchmarking
  ["198.51.100.0", 24], // TEST-NET-2
  ["203.0.113.0", 24], // TEST-NET-3
  ["224.0.0.0", 4], // multicast
  ["240.0.0.0", 4], // reserved + broadcast
] as const) {
  blockedV4.addSubnet(addr, prefix, "ipv4");
}

const blockedV6 = new net.BlockList();
for (const [addr, prefix] of [
  ["::", 128], // unspecified
  ["::1", 128], // loopback
  ["::ffff:0:0", 96], // IPv4-mapped (handled separately, blocked here as a backstop)
  ["64:ff9b::", 96], // NAT64
  ["64:ff9b:1::", 48], // local-use NAT64
  ["100::", 64], // discard
  ["2001::", 32], // Teredo
  ["2001:db8::", 32], // documentation
  ["2002::", 16], // 6to4 (embeds IPv4)
  ["fc00::", 7], // unique local
  ["fe80::", 10], // link-local
  ["fec0::", 10], // old site-local
  ["ff00::", 8], // multicast
] as const) {
  blockedV6.addSubnet(addr, prefix, "ipv6");
}

// True when the address is private, loopback, link-local, reserved or not an IP at all.
export function isBlockedIp(address: string): boolean {
  const ip = address.replace(/^\[|\]$/g, "").split("%")[0] ?? "";
  const version = net.isIP(ip);
  if (version === 4) return blockedV4.check(ip, "ipv4");
  if (version === 6) {
    // Any IPv6 address with an embedded dotted IPv4 part (::ffff:127.0.0.1,
    // ::127.0.0.1, 64:ff9b::10.0.0.1, ...) is refused outright; public sites
    // don't publish those in DNS.
    if (ip.includes(".")) return true;
    return blockedV6.check(ip, "ipv6");
  }
  return true;
}

// Validates the shape of a URL before any network access.
export function checkUrl(raw: string): URL {
  let url: URL;
  try {
    url = new URL(raw);
  } catch {
    throw new SsrfError("invalid_url");
  }
  if (url.protocol !== "https:") throw new SsrfError("https_only");
  if (url.username || url.password) throw new SsrfError("credentials_in_url");
  if (url.port && url.port !== "443") throw new SsrfError("port_not_allowed");
  const host = url.hostname.toLowerCase().replace(/^\[|\]$/g, "");
  if (!host) throw new SsrfError("invalid_url");
  if (host === "localhost" || host.endsWith(".localhost") || host.endsWith(".local") || host.endsWith(".internal")) {
    throw new SsrfError("blocked_host");
  }
  if (net.isIP(host) && isBlockedIp(host)) throw new SsrfError("blocked_ip");
  return url;
}

type Resolver = (hostname: string) => Promise<{ address: string; family: number }[]>;

const defaultResolver: Resolver = (hostname) => dns.promises.lookup(hostname, { all: true, verbatim: true });

// A socket `lookup` that resolves the host and refuses if ANY address is blocked.
export function makeSafeLookup(resolve: Resolver = defaultResolver): LookupFunction {
  return ((hostname: string, options: dns.LookupOptions, callback: (...args: unknown[]) => void) => {
    resolve(hostname)
      .then((addresses) => {
        if (addresses.length === 0) return callback(new SsrfError("dns_no_answer"));
        if (addresses.some((a) => isBlockedIp(a.address))) return callback(new SsrfError("blocked_ip"));
        if (options?.all) return callback(null, addresses);
        const first = addresses[0]!;
        callback(null, first.address, first.family);
      })
      .catch(() => callback(new SsrfError("dns_failed")));
  }) as unknown as LookupFunction;
}

export interface FetchedPage {
  finalUrl: string;
  contentType: string;
  body: Buffer;
}

export interface SafeFetchOptions {
  maxBytes?: number;
  timeoutMs?: number;
  maxRedirects?: number;
  resolver?: Resolver;
}

const ALLOWED_TYPES = ["text/html", "text/plain", "application/xhtml+xml", "application/json", "text/markdown"];

export async function safeFetch(raw: string, opts: SafeFetchOptions = {}): Promise<FetchedPage> {
  const maxBytes = opts.maxBytes ?? 2 * 1024 * 1024;
  const timeoutMs = opts.timeoutMs ?? 10_000;
  const maxRedirects = opts.maxRedirects ?? 3;
  const deadline = Date.now() + timeoutMs;
  const lookup = makeSafeLookup(opts.resolver);

  let url = checkUrl(raw);
  for (let hop = 0; hop <= maxRedirects; hop++) {
    const result = await requestOnce(url, lookup, maxBytes, deadline);
    if ("redirect" in result) {
      url = checkUrl(new URL(result.redirect, url).toString());
      continue;
    }
    return result;
  }
  throw new SsrfError("too_many_redirects");
}

function requestOnce(
  url: URL,
  lookup: LookupFunction,
  maxBytes: number,
  deadline: number,
): Promise<FetchedPage | { redirect: string }> {
  return new Promise((resolve, reject) => {
    const remaining = deadline - Date.now();
    if (remaining <= 0) return reject(new SsrfError("timeout"));

    const req = https.request(
      url,
      {
        method: "GET",
        lookup,
        agent: false, // fresh socket per request so our lookup always runs
        headers: {
          "user-agent": "BexsonBot/1.0 (private family app)",
          accept: "text/html,text/plain;q=0.9,*/*;q=0.1",
          "accept-encoding": "identity",
        },
      },
      (res) => {
        const status = res.statusCode ?? 0;
        if (status >= 300 && status < 400 && res.headers.location) {
          res.resume();
          return resolve({ redirect: res.headers.location });
        }
        if (status < 200 || status >= 300) {
          res.resume();
          return reject(new SsrfError(`http_${status}`));
        }
        const contentType = (res.headers["content-type"] ?? "").split(";")[0]!.trim().toLowerCase();
        if (!ALLOWED_TYPES.includes(contentType)) {
          res.resume();
          return reject(new SsrfError("unsupported_content_type"));
        }
        const declared = Number(res.headers["content-length"] ?? 0);
        if (declared > maxBytes) {
          res.destroy();
          return reject(new SsrfError("too_large"));
        }
        const chunks: Buffer[] = [];
        let size = 0;
        res.on("data", (chunk: Buffer) => {
          size += chunk.length;
          if (size > maxBytes) {
            res.destroy();
            reject(new SsrfError("too_large"));
            return;
          }
          chunks.push(chunk);
        });
        res.on("end", () => resolve({ finalUrl: url.toString(), contentType, body: Buffer.concat(chunks) }));
        res.on("error", () => reject(new SsrfError("read_failed")));
      },
    );
    req.setTimeout(remaining, () => req.destroy(new SsrfError("timeout")));
    const timer = setTimeout(() => req.destroy(new SsrfError("timeout")), remaining);
    req.on("close", () => clearTimeout(timer));
    req.on("error", (err) => reject(err instanceof SsrfError ? err : new SsrfError("connect_failed")));
    req.end();
  });
}

// Very small HTML-to-text conversion for extraction. Not a renderer.
export function htmlToText(html: string): { title: string | null; text: string } {
  const titleMatch = /<title[^>]*>([\s\S]*?)<\/title>/i.exec(html);
  const text = html
    .replace(/<(script|style|noscript|svg|template)[^>]*>[\s\S]*?<\/\1>/gi, " ")
    .replace(/<!--[\s\S]*?-->/g, " ")
    .replace(/<(br|\/p|\/div|\/li|\/h[1-6]|\/tr)[^>]*>/gi, "\n")
    .replace(/<[^>]+>/g, " ");
  return { title: titleMatch?.[1] ? decodeEntities(titleMatch[1]).trim() : null, text: tidy(decodeEntities(text)) };
}

function decodeEntities(s: string): string {
  return s
    .replace(/&nbsp;/g, " ")
    .replace(/&amp;/g, "&")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&quot;/g, '"')
    .replace(/&#39;|&apos;/g, "'")
    .replace(/&#(\d{1,7});/g, (_, n: string) => {
      const code = Number(n);
      return code > 0 && code <= 0x10ffff ? String.fromCodePoint(code) : " ";
    });
}

function tidy(s: string): string {
  return s
    .replace(/[ \t\f\v]+/g, " ")
    .replace(/\s*\n\s*/g, "\n")
    .replace(/\n{3,}/g, "\n\n")
    .trim();
}
