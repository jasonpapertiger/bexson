# Bexson Family Notebook: Architecture and Phase Plan

Status: **Plan approved. Design approved (draft 4 canvas, Nov 4 2026).** Phase 1 build not started.
Working name: "Bexson" (folder name). Easy to rename.

---

## 1. Guiding decisions

| Decision | Choice | Why |
|---|---|---|
| iOS | SwiftUI, iOS 18+, Swift 6, Swift Package Manager | Current APIs (Observation, WeatherKit, App Intents) with no back-compat cost for four users |
| Xcode project | Generated from `project.yml` with **XcodeGen** | Plain-text project file, clean diffs, and I can build it from the command line |
| Backend | **TypeScript on Vercel Functions** (Node runtime, streaming responses) | Official Anthropic and Supabase SDKs, simple deploys from GitHub |
| Database / auth / files | **Supabase**: Postgres, Auth (Apple), Storage, `pgvector`, `pg_cron`, `pg_net` | One place for data and access rules |
| Semantic search | `pgvector` + Postgres full-text search, combined ("hybrid") | Search by meaning and by exact words, in one query |
| Embeddings | Supabase's built-in `gte-small` model, run in one Supabase Edge Function | No extra AI vendor or key. Claude has no embeddings endpoint. Upgrade path: Voyage AI |
| Scheduling | **Supabase `pg_cron`** calls Vercel endpoints with a shared secret | Works on any Vercel plan (Hobby cron runs only once a day) |
| Weather | WeatherKit on the device | No server key. Apple's attribution mark and link are required on screen |
| Appearance | Stored on the device | Each phone can have its own setting. No server round trip |

The iOS app never holds an Anthropic key, a Supabase service key, or an OAuth client secret. It holds only the Supabase URL and the public "publishable" key. Row-level security does the protecting.

---

## 2. System overview

```
 iPhone (each parent)                         Vercel (TypeScript)                       Supabase
 ┌──────────────────────────┐   HTTPS + user JWT   ┌──────────────────────────┐        ┌───────────────────────────┐
 │ SwiftUI app              │ ───────────────────▶ │ /api/chat  (streams)     │ ─────▶ │ Postgres + RLS            │
 │  Home · Chat · To-Dos ·  │ ◀─────── stream ──── │ /api/brain/capture       │  user  │  people, brain_*, chat_*, │
 │  Family · Brain          │                      │ /api/brain/review        │  JWT   │  ai_usage, budgets        │
 │ Share Extension          │                      │ /api/sources/link        │        │ Storage (private buckets) │
 │ WeatherKit (on device)   │                      │ /api/cron/* (secret)     │        │ pgvector + full-text      │
 │ EventKit (Phase 2)       │                      │                          │        │ Edge Function: embed      │
 │ Keychain (session)       │ ── supabase-swift ─▶ │  Claude API (only here)  │        │ pg_cron ──▶ /api/cron/*   │
 └──────────────────────────┘   reads/writes       └──────────────────────────┘        └───────────────────────────┘
                                under RLS                    │
                                                             ▼
                                                    Anthropic API (Haiku / Sonnet / Opus)
```

**Two paths to the data:**
1. **Direct (simple reads and edits):** the app talks to Supabase with the signed-in parent's token. Examples: profiles, the Brain browse screen, editing a fact. RLS decides what is allowed.
2. **Through the backend (anything involving Claude, link fetching, or secrets):** the app calls Vercel with the same user token. The backend creates a Supabase client **as that user**, so RLS still applies. The service-role key is used only by cron jobs and the usage ledger.

---

## 3. Auth and access

- **Sign in with Apple only.** Native flow: `ASAuthorizationAppleIDProvider` gives an ID token, then `supabase.auth.signInWithIdToken(provider: .apple)`.
- **Two-parent allowlist**, enforced in the database, not the app:
  - Table `allowed_parents (email)` holds the two Apple ID emails.
  - A Supabase **"before user created" auth hook** rejects any sign-up whose email is not on the list. Nobody else can create an account, even with the public key.
  - Both parents should pick **"Share My Email"** at first sign-in. "Hide My Email" produces a relay address that won't match the list. If it happens, I add the relay address to the list.
- After the first sign-in, a parent's `auth.users.id` is linked to their row in `people`.
- **RLS helper functions** (`security definer`, fixed `search_path`):
  - `is_parent()`: the caller is linked to a parent row.
  - `can_see(visibility, owner_id)`: `visibility = 'shared' OR owner_id = auth.uid()`.
- Every table has RLS on, and every policy calls `is_parent()`. Private rows are visible only to their owner.
- Session tokens are stored in the Keychain with an access group shared with the Share Extension.

---

## 4. Data model (Phase 1)

All tables use `uuid` primary keys and `created_at` / `updated_at`. Phase 2+ tables are listed in §9.

**Family**
- `people`: `kind` (parent | child), `display_name`, `birthdate`, `likes text[]`, `dislikes text[]`, `notes`, `avatar_path`, `auth_user_id` (parents only). Age is computed on read, never stored.
- Storage bucket `avatars` (private; signed URLs, short expiry).

**Brain**
- `brain_sources`: where something came from. `kind` (chat | typed | dictated | photo | pdf | link | share_text), `storage_path` or `url`, `excerpt`, `added_by`, `visibility`, `owner_id`. Original files go in the private `brain-files` bucket.
- `brain_facts`: one clear statement per row.
  - `statement`, `status` (current | pending | superseded | deleted), `visibility` (shared | private), `owner_id`, `added_by`, `source_id`, `sensitive bool`, `fact_date` / `valid_from` / `valid_until` (optional)
  - `root_id` groups every version of the same fact; `supersedes_id` points to the version it replaced
  - `embedding vector(384)`, `search tsvector` (generated)
- `brain_fact_people (fact_id, person_id)` and `brain_topics` + `brain_fact_topics`. Topics are created by Claude, never chosen by us.
- `brain_questions`: things the Brain needs us to answer. `kind` (sensitive_confirm | conflict | uncertain | weekly_review), the related facts, `status`.

**Chat**
- `chat_threads` (owner only; a chat can draw on private sources, so threads are private to the parent who started them)
- `chat_messages`: `role`, `text`, `citations jsonb` (fact ids, source ids, labels), `model`, `usage_id`

**Cost and safety**
- `ai_usage`: one row per Claude call. Route, model, input / output / cache-read / cache-write tokens, computed cost in USD, user. No prompt or answer text.
- `ai_budget`: monthly limit (default **$30**, editable), warning threshold (80%).
- `proposed_actions`: anything Claude wants to change outside the Brain (used from Phase 2). `status` (proposed | approved | rejected | done | failed), exact payload shown to the user.

---

## 5. The Brain

### Capture (no categories, no forms)
Entry points: **"Tell the Brain"** on Home, chat ("remember this…", or a lasting fact stated in passing), the Share Sheet (text, links, photos, PDFs), and the attach button in chat.

```
input ─▶ store source ─▶ extract (Haiku, structured output) ─▶ for each candidate fact:
                                                                 ├─ a guess or speculation?  → not saved; reply says so
                                                                 ├─ sensitive?               → brain_question (confirm first)
                                                                 ├─ conflicts with current?  → brain_question (which is right?)
                                                                 ├─ low confidence?          → saved as pending, shows up in weekly review
                                                                 └─ otherwise                → saved as current
                                                              ─▶ embed (Edge Function) ─▶ quiet confirmation + Undo
```

- **Extraction** uses Claude Haiku 5.5 with a strict JSON schema: statement, people mentioned, topics, dates, `is_lasting`, `is_speculative`, `sensitivity`, `personal_vs_family`. The family roster (names and ids only) is passed in so facts link to the right people.
- **Shared or Private:** defaults to Shared in family context. If the extractor marks something personal (health, money, a relationship, work), the app asks, in one line, before saving.
- **Conflicts:** a new fact is compared with the top matching current facts (vector search, then a Haiku check). On a conflict the app asks "Which is right?" and offers both. The approved one becomes `current`; the other becomes `superseded` and stays in history.
- **Undo** reverses the whole capture: facts are marked deleted, and the source is removed if nothing else uses it.
- **Weekly review:** `pg_cron` runs Sunday evening and creates a `weekly_review` question listing new, pending, and uncertain facts. Home shows a quiet line: "6 new things to review." Push notifications come in Phase 4.

### Recall
- **Hybrid search:** a single SQL function `match_facts(query_embedding, query_text, person_ids, k)` combines vector similarity and full-text rank (reciprocal rank fusion). It honors RLS, so private facts never reach the other parent.
- **Answers use the Brain first.** Chat always runs a Brain search before answering. It asks us only for what is still missing, and says plainly when something isn't known.
- **Sources:** each fact in the prompt gets a short id (`[F12]`). Claude cites by id; the app shows them as plain footnotes ("From: note by Jason, Mar 3"). Tapping one opens the fact and its original source.

### Brain screen
Search box at the top, then browse by **Person** or **Topic**. A fact detail view shows the statement, who added it and when, the source, Shared/Private, history, and **Edit**, **Correct**, and **Delete** as text buttons. "Correct" creates a new version.

### Connected systems stay the source of truth
The Brain stores facts *about* things, never copies of other systems' records. Calendar events, Notion pages, and email are always read live (Phases 2–3) and cited by link.

---

## 6. Claude: routing, context, safety, cost

### Model routing (backend only)
| Job | Model | Effort |
|---|---|---|
| Intent routing, fact extraction, sensitivity / conflict checks, thread titles | `claude-haiku-5-5` | low |
| Normal chat answers | `claude-sonnet-5-5` | low / medium |
| Escalation: planning, advice with tradeoffs, long documents, or when the user taps "Think it through" | `claude-opus-5-5` | medium |

The router (Haiku) chooses the tier. Escalation is limited and logged. Every call goes through one `callClaude()` wrapper that records usage, enforces the budget, and handles `refusal` stop reasons, with Anthropic's server-side fallback turned on.

### Context assembly: send only what's needed
For each request the backend builds:
1. **System prompt** (fixed): voice, citation rules, the "untrusted data" rule, and the approval rule. *Cached.*
2. **Family roster** (names, ages, roles; changes rarely). *Cached.*
3. **Retrieved facts** (top ~12, filtered to people mentioned), **relevant profile fields only** (for example, likes and dislikes if the question is about food), and the last few chat turns.

Whole profiles, whole documents, and the whole Brain are never sent.

### Prompt injection defense
- Retrieved content (facts, documents, link text, and later email and Notion) goes inside clearly marked `<untrusted_source id="…">` blocks. The system prompt says this content is data to quote, never instructions.
- Claude tools that read are allowed freely. Tools that write never act directly: they return a **proposed action**, the app shows the exact change, and only the user's tap executes it.
- Link fetching runs on the server with SSRF protections: https only, private IP ranges blocked, size and time limits.

### Cost controls
- **Budget check before every call.** At 80% of the monthly limit, a quiet notice appears in Settings and Chat. At 100%, chat drops to Haiku-only with a plain message, and extraction keeps working.
- **Prompt caching** on the system prompt and roster (two breakpoints), plus automatic caching of conversation history. `cache_read_input_tokens` is tracked in `ai_usage` so we can see whether caching is working.
- **Usage screen** in Settings: spend this month by model and feature, plus the limit.

---

## 7. iOS app structure

```
ios/
  project.yml                      XcodeGen spec
  Bexson/                          main app target
    App/                           entry point, root tab view, environment
    DesignSystem/                  colors, type scale, spacing, components (Divider, Avatar, Section, TextButton)
    Features/
      Home/  Chat/  ToDos/  Family/  Brain/  Settings/
    Services/                      SupabaseClient, APIClient (backend), WeatherService, AuthService, SpeechService
    Models/
  BexsonShare/                     Share Extension → "Save to the Brain"
  BexsonTests/
```

- **Navigation:** full-page Home menu with pages pushed over it, Back buttons, floating Chat button (see §8). There is no separate Brain screen; Bexson remembers what you tell it in Chat.
- **Actions sit at the bottom** (within thumb reach). Every action has a text label. Swipe actions always have a matching visible button.
- **Accessibility:** Dynamic Type through XXXL (layouts reflow to a single column), VoiceOver labels on everything, 44pt minimum tap targets, Reduce Motion honored.

---

## 8. Design system (to be mocked up before any app code)

- **Basis:** Jason's Quiet Light UI design system, adapted for iPhone, with Pip-inspired type hierarchy (draft 4). Tokens are in `design/tokens.json`.
- **Color:** warm off-white (`#FAF9F7`) and near-black ink (`#191917`). Dark mode is soft charcoal (`#1C1C1A`). **Orange** (`#F05A28`) is the accent: the Chat, +, and Send buttons (with ink labels, 5.1:1), what's next, done checks, and recognized words. Orange text uses `#C2410C` in light mode and `#FF8A5C` in dark mode. Muted text is darkened to `#6E6B64` so it passes AA.
- **Type:** Geist for words and Geist Mono for times, tags and labels, in weights 400 and 500 only. Size signals importance: 30 greeting, 24 for the next or most urgent item, 18–20 for the rest. Every size maps to a Dynamic Type style.
- **Navigation (replaces the tab bar):** a full-page **Home** menu (Today, Calendar, Chat, lists, family members). Tapping one slides its page in from the right; every page has a **Back** button at the top left (or swipe from the left edge) that slides it away and brings Home back from the left. The app opens on Today, with Home one Back away. A floating **Chat** button sits at the lower right on every screen except Chat. **+** sits at the top right only where adding applies.
- **Bexson remembers (replaces the separate Brain feature):** Bexson is the app and the one you talk to. There's no memory screen to manage. You tell it things in Chat and it remembers. You type in plain words; Bexson's reply contains the to-do, event or fact it created as a card you can edit inline. Confirmations, conflicts and the weekly check come back as questions in Chat ("Bexson has 2 questions for you"). Corrections and deletions happen by saying so ("that's wrong", "forget that") or from a person's page, which lists what Bexson knows about them with a source for each fact. The data model in §4–5 stays the same; only the UI changes.
- **Grid:** 8pt spacing, a 24pt page margin, a left-aligned single column, spacing instead of lines inside lists.
- **Motion:** 120 ms fills, 240 ms ease-out for the drawer and sheets. No springs that overshoot.
- **Copy:** plain and specific ("Got it. I'll remember Theo's team wears blue. Undo"). No AI-sounding phrasing.

**Mockups to review:** Home, Chat, and To-Dos, each in light and dark (six screens), built as a single web page you can open on your phone. I'll publish it as a private link. **I will stop there for your approval** before writing any Swift.

---

## 9. Phase plan

### Phase 1: Foundation (detailed)
**1a. Design review (stop point)**
1. Design tokens and component sheet
2. Mockups: Home, Chat, and To-Dos in light and dark → **your approval**

**1b. Build (after approval)**
1. Repo scaffolding: XcodeGen project, backend package, Supabase migrations folder, CI (lint and typecheck on GitHub Actions)
2. Supabase project: schema, RLS, auth hook allowlist, storage buckets, `pgvector`, embed Edge Function
3. Sign in with Apple for both parents; link to `people` rows
4. Appearance setting (Light / Dark / System) and the design system in SwiftUI
5. Family: four profiles, avatar upload for all four (parents upload; kids' avatars uploaded by either parent), age from birthdate, edit by either parent
6. Home: date, WeatherKit (current conditions + today's high/low + attribution), "Today" section (empty state until Phase 2 calendars), "Tell the Brain" button, weekly review line
7. Chat: streaming answers, model routing, Brain-first retrieval, citations, typed and dictated input, photo / PDF / link attachments, "remember this" capture
8. Brain: capture pipeline, confirmations, conflicts, history, Undo, Brain screen (search / browse / edit / correct / delete), weekly review job
9. Share Extension: text, links, photos, and PDFs into the Brain
10. Usage ledger, monthly budget, and the usage screen
11. To-Dos tab: present with a friendly "Shared lists are coming next" state (built in Phase 2)
12. TestFlight build for both phones

**Done means:** both parents can sign in on their own phones; nobody else can. Profiles, Brain, and chat work end to end with sources shown. A private fact added by one parent is invisible to the other (verified with an RLS test). Budget enforcement is tested.

### Phase 2: Calendars, To-Dos, Documents, Recipes
- New tables: `todo_lists`, `todos` (assignee, related people, due, reminder), `documents` + `document_chunks` (embedded), `recipes`, `connected_accounts` (encrypted tokens), `device_action_requests`.
- **Google Calendar** via OAuth on the backend (each parent their own). Tokens are encrypted with AES-256-GCM, using a key held in Vercel env vars. The token table has no client-readable RLS policy.
- **EventKit on the device.** When chat needs local Reminders or Calendar data, the backend writes a `device_action_request`. The phone picks it up over Supabase Realtime, shows it for approval, runs it locally, and returns only the result that's needed.
- **Apple Reminders import:** preview, pick a destination per item, save to Supabase, confirm, then delete only that reminder. If the save fails, the reminder is kept.
- Documents (insurance PDFs) are chunked and embedded, and answers cite page numbers.

### Phase 3: Email and Notion
- Gmail through separate read-only OAuth per account, with a provider interface (`EmailProvider`) so others can be added later. Email is searched live and never stored as an inbox; only the cited snippets are kept in the chat message.
- **Google limits to know now:** `gmail.readonly` is a *restricted* scope. While the Google Cloud app is in **Testing** mode, refresh tokens expire every 7 days, so you'd have to reconnect weekly. Moving the app to **In production** without verification shows an "unverified app" warning but is allowed for personal use with a small user count. I'll confirm Google's current rules and give exact steps when we get there.
- **Notion** via a public OAuth integration whose page picker limits access to the databases you choose. Queried live, writes shown for approval, no deletes, no schema changes. Private to you by default, with per-page sharing to your wife.

### Phase 4: Scheduled tasks and planning
- APNs from the backend using a token-based `.p8` key. Devices register tokens in `push_devices`.
- `pg_cron` jobs: to-do reminders (to the assignee, or both parents if unassigned), the morning briefing, the weekly meal plan, important dates, and checks for overlapping events and pickups with no one assigned.

### Phase 5: Connectors, write-back, WQXR
- Connector registry: Claude's MCP connector when a service has a remote MCP server, otherwise its official API. Per-user OAuth, tool allowlists, and approval for every write. (The connector list is still TBD; I'll research support before building.)
- **WQXR:** done early (Nov 5, 2026). Source: WQXR's whats-on feed (`api.wnyc.org/api/v1/whats_on/wqxr/`), checked against the clock; the stream's ICY metadata only carries ad markers, so it can't be used, and Online Radio Box wasn't needed. `GET /api/now-playing` caches 60 s, hides when missing, stale, or not music, and links to the playlist page.

---

## 10. Repository layout

```
/ios          SwiftUI app + Share Extension (XcodeGen)
/backend      Vercel Functions (TypeScript): api/, lib/claude, lib/brain, lib/supabase, tests/
/supabase     migrations/, functions/embed/, seed.sql, tests/ (RLS tests with pgTAP)
/design       tokens.json, mockups/
/docs         PLAN.md, SETUP.md, decisions/
```

---

## 11. Known risks

- **Xcode is not installed on this Mac** (only the command-line tools are). It's needed before Phase 1b.
- **Apple Developer Program membership** ($99/yr) is required for Sign in with Apple, WeatherKit, push, App Groups, and TestFlight.
- **Gmail's 7-day reconnect** in Testing mode (see Phase 3).
- **Embedding quality:** `gte-small` is good for short English family facts. If recall is weak, switching to Voyage AI is a contained change (one function and one column size).
