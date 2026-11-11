# Handoff: where the build stands

Last updated: Nov 11, 2026

## Done
- Plan approved: `docs/PLAN.md`. Setup list: `docs/SETUP.md`.
- Design approved (draft 4). Canvas: https://claude.ai/artifact/GeKm4c36iAeS9zZGj1foRh (private). Copies of every screen are in `design/mockups/`; tokens in `design/tokens.json`.
- GitHub: https://github.com/jasonpapertiger/bexson (private), branch `main`.
- Supabase project created: **bexson**, ref `jhmujakhycxnbdqhxnub`, org "Paper Tiger huh" (free), region us-east-1. Empty so far.
- XcodeGen installed (`brew`). Xcode 27.2 is installed at /Applications/Xcode.app.

## Key design decisions (beyond PLAN.md)
- Navigation (changed Nov 5): the menu is a full-page **Home** (Today, Calendar, Chat, lists, family). Pages push over it, sliding in from the right; every page has a **Back** button (and left-edge swipe) that slides back. The app opens on Today with Home underneath. Floating orange **Chat** button (pointed top-left corner). **+** at top right where adding applies. No tab bar. One continuous chat per parent.
- Bexson is the app and the voice. No "Brain"/"Memory" screen. Saving shows a muted "Memory updated · <fact> · Undo" line under the reply. Questions (conflicts, sensitive confirms, weekly review) appear as cards in Chat.
- Chat requests create real items (e.g. a to-do) shown as editable inline cards in the reply.
- To-dos open in place (Things-style card), "When?" sheet with calendar and built-in reminder, floating Move / Duplicate / Delete pill, show/hide completed.
- Today: greeting card (weather icon + temp + WQXR pill in top bar), compact one-line events (past hidden, all-day first, "View more"), to-dos section.
- Type: Geist + Geist Mono; 400/500, 600 only for next/urgent. US 12-hour times, relative dates (Yesterday / Today / Tomorrow / Nov 20), sentence case.
- Colors: Quiet Light UI tokens; orange accent #F05A28 (ink labels), yellow #E3C042 for "Today" (star icon).

## Backend deploy (Nov 5)
- Live at **https://bexson.vercel.app** (Vercel project `bexson`, team papertiger-agency). Not linked to GitHub: deploy from `backend/` with `npx vercel deploy --prod --yes --scope papertiger-agency`.
- Env: SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY (prod+preview); ANTHROPIC_API_KEY, SUPABASE_SERVICE_ROLE_KEY, CRON_SHARED_SECRET (prod, sensitive). Jason entered the two secrets himself.
- Deployment Protection: Standard (production domain open; every route requires a Supabase JWT; per-deploy URLs behind Vercel login).
- Embed Edge Function deployed (JWT required). Unused duplicate project `bexson-backend` can be deleted.
- Not yet checked: an authenticated chat call (needs a real sign-in).

## Device + sign-in (Nov 11)
- Apple Developer team RZ4936MGU9 (in ios/Config/Local.xcconfig, git-ignored). App IDs com.jasondebiak.bexson (+ .share) registered by Xcode; WeatherKit enabled in the portal.
- Installed on Jason's iPhone 18 Pro Max (UDID 00008160-000A61290821400A): `xcodebuild ... -destination id=<UDID> -derivedDataPath build-device -allowProvisioningUpdates` then `xcrun devicectl device install app`.
- Supabase: Apple provider on (client ID com.jasondebiak.bexson); Before User Created hook on. Jason signed in and is linked to his profile.
- Still needed: Bex's profile (name, birthdate; Apple ID bexcalider@icloud.com is already allowlisted), the kids' profiles.

## Blocked on Jason
1. Accept the Xcode license: `sudo xcodebuild -license accept` (then `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer`).
2. Apple Developer Team ID.
3. The second parent's Apple ID email (Jason's is on the allowlist; household "Debiak" and his profile are in Supabase, not in the repo).
4. Names and birthdates for the second parent and both kids.
5. Anthropic API key (paste into Vercel env, not chat).
6. Open question: move Apple Weather credit into a forecast sheet?

## Next steps
1. Apply the Phase 1 schema to Supabase (households, allowed_parents, people, memory_* tables with pgvector + full-text, memory_questions, chat_threads/messages, todo_lists/todos, ai_usage/ai_budget), RLS, the before-user-created auth hook, storage buckets.
2. Backend on Vercel (TypeScript): /api/chat (streaming, model routing, memory retrieval, citations, inline cards), memory capture, usage + budget.
3. iOS app via XcodeGen: design system, Sign in with Apple, sidebar, Today, Chat, To-Dos, Family, appearance setting, Share Extension.
4. Build in Simulator and verify.
