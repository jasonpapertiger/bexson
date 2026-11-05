import { describe, expect, it } from "vitest";
import { checkUrl, htmlToText, isBlockedIp, makeSafeLookup, safeFetch, SsrfError } from "../lib/ssrf.js";

describe("isBlockedIp", () => {
  it.each([
    "127.0.0.1",
    "10.1.2.3",
    "172.16.0.1",
    "172.31.255.255",
    "192.168.1.1",
    "169.254.169.254", // cloud metadata
    "100.64.0.1",
    "0.0.0.0",
    "224.0.0.1",
    "255.255.255.255",
    "::1",
    "::",
    "fe80::1",
    "fc00::1",
    "fd12:3456::1",
    "::ffff:127.0.0.1",
    "::ffff:7f00:1",
    "64:ff9b::a00:1",
    "[::1]",
    "not-an-ip",
  ])("blocks %s", (ip) => {
    expect(isBlockedIp(ip)).toBe(true);
  });

  it.each(["8.8.8.8", "1.1.1.1", "172.32.0.1", "2606:4700:4700::1111", "2a00:1450:4001:80b::200e"])(
    "allows public %s",
    (ip) => {
      expect(isBlockedIp(ip)).toBe(false);
    },
  );
});

describe("checkUrl", () => {
  const code = (raw: string) => {
    try {
      checkUrl(raw);
      return "ok";
    } catch (e) {
      return (e as SsrfError).code;
    }
  };

  it("accepts a normal https URL", () => expect(code("https://example.com/page?x=1")).toBe("ok"));
  it("rejects http", () => expect(code("http://example.com")).toBe("https_only"));
  it("rejects other schemes", () => expect(code("file:///etc/passwd")).toBe("https_only"));
  it("rejects credentials", () => expect(code("https://user:pw@example.com")).toBe("credentials_in_url"));
  it("rejects non-443 ports", () => expect(code("https://example.com:8443")).toBe("port_not_allowed"));
  it("rejects localhost names", () => expect(code("https://localhost/")).toBe("blocked_host"));
  it("rejects .internal names", () => expect(code("https://metadata.google.internal/")).toBe("blocked_host"));
  it("rejects private IP literals", () => expect(code("https://192.168.0.1/")).toBe("blocked_ip"));
  it("rejects IPv6 loopback literals", () => expect(code("https://[::1]/")).toBe("blocked_ip"));
  it("rejects decimal-encoded loopback", () => expect(code("https://2130706433/")).toBe("blocked_ip"));
  it("rejects garbage", () => expect(code("not a url")).toBe("invalid_url"));
});

describe("makeSafeLookup (checked after DNS resolution)", () => {
  const run = (addresses: { address: string; family: number }[], all = false) =>
    new Promise<{ err: unknown; result: unknown }>((resolve) => {
      const lookup = makeSafeLookup(async () => addresses);
      (lookup as unknown as (h: string, o: object, cb: (...a: unknown[]) => void) => void)(
        "example.com",
        { all },
        (err: unknown, result: unknown) => resolve({ err, result }),
      );
    });

  it("passes public addresses through", async () => {
    const { err, result } = await run([{ address: "93.184.216.34", family: 4 }]);
    expect(err).toBeNull();
    expect(result).toBe("93.184.216.34");
  });

  it("returns all addresses when asked", async () => {
    const list = [
      { address: "93.184.216.34", family: 4 },
      { address: "2606:2800:220:1::1", family: 6 },
    ];
    const { err, result } = await run(list, true);
    expect(err).toBeNull();
    expect(result).toEqual(list);
  });

  it("refuses when any resolved address is private (DNS rebinding)", async () => {
    const { err } = await run([
      { address: "93.184.216.34", family: 4 },
      { address: "10.0.0.5", family: 4 },
    ]);
    expect((err as SsrfError).code).toBe("blocked_ip");
  });

  it("refuses a hostname that resolves to metadata", async () => {
    const { err } = await run([{ address: "169.254.169.254", family: 4 }]);
    expect((err as SsrfError).code).toBe("blocked_ip");
  });
});

describe("safeFetch", () => {
  it("never connects when DNS points at a private address", async () => {
    await expect(
      safeFetch("https://evil.example/", { resolver: async () => [{ address: "127.0.0.1", family: 4 }] }),
    ).rejects.toMatchObject({ code: "blocked_ip" });
  });

  it("rejects http before any network access", async () => {
    await expect(safeFetch("http://example.com/")).rejects.toMatchObject({ code: "https_only" });
  });
});

describe("htmlToText", () => {
  it("drops scripts and tags and keeps the title", () => {
    const { title, text } = htmlToText(
      "<html><head><title>Team &amp; Times</title><script>alert(1)</script></head><body><p>Practice is <b>Tuesday</b>.</p></body></html>",
    );
    expect(title).toBe("Team & Times");
    expect(text).toContain("Practice is Tuesday");
    expect(text).not.toContain("alert");
  });
});
