# Bexson backend

TypeScript Vercel Functions (Node runtime, Web-standard `Request`/`Response` handlers in `api/`).
Every Claude call happens here. The iOS app never holds an Anthropic key or a Supabase service key.

```
npm install
npm run typecheck   # tsc --noEmit
npm test            # vitest (pure logic: cost, budget, SSRF, citations, memory rules)
```

## Environment variables

Set these in Vercel (Project → Settings → Environment Variables). Never commit values.

| Name | Used for |
|---|---|
| `SUPABASE_URL` | `https://<ref>.supabase.co` |
| `SUPABASE_PUBLISHABLE_KEY` | Creating a Supabase client **as the signed-in user** (publishable key + the user's JWT, so RLS applies), and calling the `embed` Edge Function |
| `SUPABASE_SERVICE_ROLE_KEY` | **Only** writing `ai_usage` rows and the cron endpoint |
| `ANTHROPIC_API_KEY` | Claude API |
| `CRON_SHARED_SECRET` | Long random string; `pg_cron` sends it as `x-cron-secret` |

## Layout

```
api/chat.ts                       POST /api/chat (SSE)
api/capture.ts                    POST /api/capture
api/questions/[id]/resolve.ts     POST /api/questions/:id/resolve
api/usage.ts                      GET  /api/usage
api/cron/weekly-review.ts         POST /api/cron/weekly-review
lib/claude.ts      callClaude(): budget gate, request, cost + ai_usage ledger, refusal handling
lib/pricing.ts     model ids + price table + computeCost()
lib/budget.ts      monthly budget levels and the Haiku-only rule
lib/chat.ts        chat orchestration (route → retrieve → answer with tools → persist)
lib/router.ts      Haiku intent/complexity router
lib/retrieve.ts    match_facts hybrid search + relevant profile fields
lib/citations.ts   [F12] ids, <untrusted_source> wrapping, citation mapping
lib/prompts.ts     cached system prompt + tool definitions
lib/tools.ts       create_todo / remember_fact / search_memory
lib/memory/        extraction, rules, conflict check, question resolution
lib/ssrf.ts        safe link fetching
lib/log.ts         allowlisted logger (ids, route, latency, error codes only)
../supabase/functions/embed/index.ts   gte-small embeddings Edge Function
```

## Models

| Job | Model | Effort |
|---|---|---|
| Routing, extraction, conflict checks | `claude-haiku-5-5` | low |
| Chat answers | `claude-sonnet-5-5` | low (simple) / medium (normal) |
| Deep requests (router says `deep`, or client sends `deep: true`) | `claude-opus-5-5` | medium |

Adaptive thinking on every call (it can't be disabled on Sonnet/Opus 5.5). Tool choice is always `auto`
(forced tool choice is rejected by these models). Sonnet and Opus calls opt into server-side refusal
fallback (`fallbacks: "default"`, beta `server-side-fallback-2026-07-01`); Haiku 5.5 has none.

**Budget:** before every call, this month's `ai_usage` total is compared with `ai_budget.monthly_limit_usd`
(default $30). At ≥80% the chat stream sends a `notice`. At ≥100% chat runs on Haiku only and says so;
routing and extraction keep working.

**Prompt caching:** tools → system prompt (breakpoint) → family roster (breakpoint) are byte-stable;
the date, retrieved facts and profile fields go in the final user message after them. Note Claude's
minimum cacheable prefix: if the prompt + roster + tools are below it, caching silently does nothing
(check `cache_read_tokens` in `/api/usage`).

---

## API contract

All endpoints require `Authorization: Bearer <Supabase access token>` (the signed-in parent's JWT).
The caller must be a parent linked to a `people` row.

Non-streaming errors are JSON with an HTTP status:

```json
{ "error": { "code": "unauthorized", "message": "Sign in again." } }
```

| Status | `code` examples |
|---|---|
| 400 | `bad_json`, `bad_request`, `bad_id`, `bad_choice`, `bad_path` |
| 401 | `unauthorized` |
| 403 | `not_a_parent` |
| 404 | `not_found`, `thread_not_found`, `file_not_found` |
| 409 | `already_resolved` |
| 413 / 415 | `too_large`, `not_pdf`, `unsupported_image` |
| 422 | `link_https_only`, `link_blocked_ip`, `link_too_large`, `link_timeout`, `link_unsupported_content_type`, ... |
| 500 | `internal`, `db_error` |

`message` is always safe to show the user.

### Shared shapes

**Citation**
```json
{
  "n": 1,
  "id": "F3",
  "fact_id": "uuid",
  "source_id": "uuid | null",
  "label": "Note by Jason",
  "date": "2026-03-03"
}
```
The answer text contains the marker verbatim (`"...size 4 [F3]."`, or grouped `[F3, F7]`). Render each
marker as footnote `n`. `n` is assigned in order of first appearance. Markers whose id has no citation
event are model mistakes; hide them. `label` is `"<Source kind> by <Name>"` where kind is one of
Chat, Note, Voice note, Photo, PDF, Link, Shared text, Calendar. `date` is `YYYY-MM-DD`.

**MemoryUpdate**
```json
{ "fact_id": "uuid", "statement": "Theo wears size 4 cleats." }
```
Show "Memory updated · <statement> · Undo". **Undo** is a direct Supabase update (RLS allows it):
`update memory_facts set status = 'deleted' where id = <fact_id>`.

**Question** (a `memory_questions` row)
```json
{
  "id": "uuid",
  "kind": "sensitive_confirm | conflict | weekly_review | uncertain",
  "status": "open | resolved | dismissed",
  "prompt": "This sounds personal. Save it? \"...\"",
  "options": [ { "id": "private", "label": "Save for me only" } ],
  "fact_ids": ["uuid"],
  "payload": {},
  "visibility": "shared | private",
  "created_at": "2026-11-04T19:00:00Z"
}
```
Options by kind:
- `sensitive_confirm`: `private` "Save for me only", `shared` "Share", `skip` "Don't save". `fact_ids` is empty (nothing is saved until answered); `payload.fact` holds the proposed fact.
- `conflict`: two options whose `id`s are fact ids and whose `label`s are the two statements (new first). `payload = {new_fact_id, existing_fact_id}`.
- `weekly_review`: `looks_right` "Looks right", `dismiss` "Not now". The app can load `fact_ids` from `memory_facts` directly.

Open questions can also be listed directly from Supabase: `select * from memory_questions where status = 'open'`.

**Todo card**
```json
{
  "type": "todo",
  "id": "uuid",
  "list_id": "uuid",
  "list_name": "Family",
  "title": "Buy Theo new cleats",
  "due_date": "2026-11-20 | null",
  "remind_at": "2026-11-20T13:00:00.000Z | null",
  "assignee_id": "uuid | null",
  "about_ids": ["uuid"]
}
```
Editing is a direct Supabase update on `todos`. **Undo** is `delete from todos where id = <id>`.

---

### `POST /api/chat`

Request:
```json
{
  "threadId": "uuid (optional; omit to continue your one chat, created on first use)",
  "text": "string, 1-8000 chars (required)",
  "attachments": [
    { "kind": "photo", "storagePath": "<household_id>/<user_id>/<file>.jpg" },
    { "kind": "pdf",   "storagePath": "<household_id>/<user_id>/<file>.pdf" },
    { "kind": "link",  "url": "https://..." }
  ],
  "deep": false
}
```
- `attachments`: optional, max 5. Upload files first to the private `memory-files` bucket at
  `<household_id>/<your auth user id>/<filename>`. Photos: jpeg/png/gif/webp ≤ 5 MB. PDFs ≤ 20 MB.
- One continuous chat per parent. Claude sees only the last 6 hours of it (up to 12 messages) as conversation; older context comes from memory.
- `deep`: optional; `true` = "Think it through" (uses Opus).
- `replyToQuestionId`: optional; the user tapped a question card and is answering it in their own words. Bexson saves what the reply settles, then closes the question (`status: "resolved"`, `resolution.choice: "reply"`) and sends `question_resolved`.

Auth and body errors return JSON errors (above). Otherwise the response is `200` with
`Content-Type: text/event-stream`. Each event is:

```
event: <name>
data: <one line of JSON>

```

(The stream starts with a `: ok` comment line; ignore lines starting with `:`.)

| Event | `data` | Notes |
|---|---|---|
| `notice` | `{ "kind": "budget_warning" \| "budget_limit" \| "attachment_failed" \| "question_closed", "message": string }` | Show as a quiet line. Can arrive before any text. |
| `delta` | `{ "text": string }` | Append to the reply. Contains `[F12]` markers. |
| `citation` | Citation | Sent the first time a marker appears. |
| `card` | Todo card | A created to-do. |
| `memory_update` | MemoryUpdate | A fact was saved. |
| `question` | Question | Bexson needs an answer (sensitive / conflict). |
| `question_resolved` | `{ "id": "uuid" }` | The question in `replyToQuestionId` was closed by this reply. Remove its card. |
| `refusal` | `{ "message": "I can't help with that one." }` | **Discard all `delta` text received so far** and show `message` instead. |
| `error` | `{ "code": string, "message": string }` | Something failed mid-stream. The stream then ends without `done`. |
| `done` | `{ "messageId": "uuid", "threadId": "uuid", "model": "claude-sonnet-5-5" }` | Last event. `messageId` is the saved assistant `chat_messages` row. |

Both the user message and the assistant reply are saved to `chat_messages` (the reply with
`citations`, `cards`, `memory_updates` and `model`). Thread titles are set on the first message.

### `POST /api/capture`

Share-sheet input into memory.

Request:
```json
{ "kind": "text",  "text": "Theo's new teacher is Ms. Park." }
{ "kind": "link",  "url": "https://...", "text": "optional note" }
{ "kind": "photo", "storagePath": "<household_id>/<user_id>/<file>.jpg", "text": "optional note" }
{ "kind": "pdf",   "storagePath": "<household_id>/<user_id>/<file>.pdf", "text": "optional note" }
```
`text` ≤ 20,000 chars. Links: https only, public IPs only (checked after DNS), 2 MB, 10 s, ≤ 3 redirects,
HTML/plain text/JSON only.

Response `200`:
```json
{
  "sourceId": "uuid",
  "refused": false,
  "memoryUpdates": [ MemoryUpdate ],
  "questions": [ Question ],
  "skipped": [ { "statement": "Maybe Ada likes chess.", "reason": "speculative | not_lasting | empty | duplicate" } ]
}
```

### `GET /api/now-playing`

"Now on WQXR" for Today. Signed-in only. Source: WQXR's whats-on feed (`api.wnyc.org/api/v1/whats_on/wqxr/`), fetched at most once a minute per instance.

```json
{ "nowPlaying": { "station": "WQXR", "title": "Symphony No. 41 …", "composer": "Wolfgang Amadeus Mozart",
  "performer": "Bavarian Radio Symphony Orchestra", "startedAt": "…", "endsAt": "…",
  "playlistUrl": "https://www.wqxr.org/playlists/…" } }
```

`nowPlaying` is `null` when the data is missing, stale (the piece should have ended), or not clearly music (no composer). Hide the pill then.

### `POST /api/questions/:id/resolve`

Request: `{ "choice": "<one of the question's option ids, or \"dismiss\">" }`. `dismiss` works on any question: nothing new is saved and current facts stay as they are.

Response `200`:
```json
{
  "question": Question,          // now status "resolved" (or "dismissed" for skip / dismiss)
  "memoryUpdates": [ MemoryUpdate ],
  "questions": [ Question ],     // e.g. confirming a sensitive fact can surface a conflict
  "skipped": []
}
```
Effects:
- `sensitive_confirm`: `private` saves it visible only to you; `shared` saves it for both parents; `skip` saves nothing.
  Saved facts go through the normal conflict check.
- `conflict`: the chosen fact becomes `current`, the other `superseded` (history kept via `root_id` / `supersedes_id`).
- `weekly_review`: `looks_right` turns its pending facts `current`.

409 `already_resolved` if it was answered already (e.g. by the other parent).

### `GET /api/usage`

Response `200`:
```json
{
  "month": "2026-11",
  "totalUsd": 3.412,
  "limitUsd": 30,
  "warnRatio": 0.8,
  "level": "ok | warning | over",
  "byModel": [ { "key": "claude-sonnet-5-5", "calls": 120, "costUsd": 2.9, "inputTokens": 0, "outputTokens": 0, "cacheReadTokens": 0, "cacheWriteTokens": 0 } ],
  "byRoute": [ { "key": "chat", "calls": 300, "costUsd": 3.1, "inputTokens": 0, "outputTokens": 0, "cacheReadTokens": 0, "cacheWriteTokens": 0 } ]
}
```
`byRoute` keys: `chat` (router + answers), `capture` (extraction), `memory` (conflict checks). Months are UTC.

### `POST /api/cron/weekly-review`

Header `x-cron-secret: <CRON_SHARED_SECRET>` (no user JWT). Creates, per household, one shared
`weekly_review` question for new (last 7 days) and pending shared facts, plus one private question per
parent for their own private facts. Skips a household that already got one in the last 6 days.
Response: `{ "households": 1, "questions": 2 }`.

Example `pg_cron` job (Sunday 6 pm Eastern = 23:00 UTC; uses `pg_net`):
```sql
select cron.schedule('weekly-review', '0 23 * * 0', $$
  select net.http_post(
    url := 'https://<your-app>.vercel.app/api/cron/weekly-review',
    headers := jsonb_build_object('x-cron-secret', '<secret from Vault>', 'content-type', 'application/json'),
    body := '{}'::jsonb
  );
$$);
```

## Embeddings Edge Function

`supabase/functions/embed/index.ts` — `POST {input: string[]}` (1-32 strings) →
`{embeddings: number[][]}` (384 dims, mean-pooled, normalized, `gte-small`). Deploy with JWT verification
on (the default): `supabase functions deploy embed`. The backend calls it with the parent's JWT.

## Logging

`lib/log.ts` writes JSON lines with an allowlist of keys (route, event, ms, status, code, model, ids,
costUsd, stopReason). Message text, facts, prompts, URLs and tokens are never logged; unknown keys are dropped.
