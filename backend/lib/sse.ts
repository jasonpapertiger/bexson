// Minimal Server-Sent Events writer over a web ReadableStream.

export type SseEventName =
  | "delta"
  | "citation"
  | "card"
  | "memory_update"
  | "question_resolved"
  | "question"
  | "notice"
  | "refusal"
  | "error"
  | "done";

export function formatSse(event: SseEventName, data: unknown): string {
  return `event: ${event}\ndata: ${JSON.stringify(data)}\n\n`;
}

export interface SseWriter {
  send(event: SseEventName, data: unknown): void;
  close(): void;
}

// Runs `work` while streaming whatever it sends. The response is returned
// immediately; `work` keeps running until it resolves.
export function sseResponse(work: (writer: SseWriter) => Promise<void>): Response {
  const encoder = new TextEncoder();
  let closed = false;

  const body = new ReadableStream<Uint8Array>({
    start(controller) {
      const writer: SseWriter = {
        send(event, data) {
          if (closed) return;
          try {
            controller.enqueue(encoder.encode(formatSse(event, data)));
          } catch {
            closed = true; // client went away
          }
        },
        close() {
          if (closed) return;
          closed = true;
          try {
            controller.close();
          } catch {
            // already closed
          }
        },
      };
      // Comment line flushes headers through proxies right away.
      controller.enqueue(encoder.encode(": ok\n\n"));
      work(writer).finally(() => writer.close());
    },
    cancel() {
      closed = true;
    },
  });

  return new Response(body, {
    status: 200,
    headers: {
      "content-type": "text/event-stream; charset=utf-8",
      "cache-control": "no-cache, no-transform",
      connection: "keep-alive",
      "x-accel-buffering": "no",
    },
  });
}
