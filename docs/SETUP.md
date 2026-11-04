# Setup: Accounts, Keys, and Steps

Only Phase 1 items are needed now. Later phases are listed so there are no surprises.

## Needed for Phase 1

| # | What | Who does it | Notes |
|---|---|---|---|
| 1 | **Xcode** (latest, from the Mac App Store), then `sudo xcode-select -s /Applications/Xcode.app` | You (needs your password) | Currently only the command-line tools are installed |
| 2 | **Apple Developer Program** membership ($99/yr), personal or family team | You | Required for Sign in with Apple, WeatherKit, App Groups, TestFlight. Tell me the Team ID |
| 3 | In the Apple Developer portal: App ID with **Sign in with Apple**, **WeatherKit**, **App Groups**, and **Push Notifications** turned on, plus the Share Extension App ID | Me, with your OK, or you following my steps | WeatherKit also needs to be enabled under the App ID's "App Services" tab |
| 4 | **Supabase project** (new, in your personal org) | Me, using the connected Supabase account, with your OK | Free tier is fine to start. Pro ($25/mo) adds daily backups and no auto-pause, which I recommend once you rely on it |
| 5 | Supabase Auth → Apple provider: add the app's bundle ID as an authorized client ID | Me | The native flow doesn't need a Services ID or secret key |
| 6 | **Vercel project** linked to the GitHub repo | Me, using the connected Vercel account, with your OK | Hobby plan is fine because scheduling runs in Supabase |
| 7 | **Anthropic API key** in a dedicated workspace, with a workspace spend limit set in the Console as a backstop | You create it at console.anthropic.com and paste it into Vercel env vars (not into chat) | The app enforces its own monthly limit as well |
| 8 | The two **Apple ID emails** for the allowlist | You | Both parents should pick "Share My Email" at first sign-in |
| 9 | **XcodeGen** (`brew install xcodegen`) | Me | Generates the Xcode project from a text file |
| 10 | GitHub repo (private) | Me | See the open question below |

### Vercel environment variables (set in Vercel, never in the app)
`ANTHROPIC_API_KEY`, `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY` (cron and ledger only), `SUPABASE_PUBLISHABLE_KEY`, `CRON_SHARED_SECRET`, `TOKEN_ENCRYPTION_KEY` (Phase 2)

### In the iOS app (public by design)
`SUPABASE_URL` and the publishable key only.

## Later phases

| Phase | What |
|---|---|
| 2 | Google Cloud project, OAuth consent screen, Calendar API, iOS + web OAuth clients |
| 3 | Gmail API on the same Google project (restricted scope, see the 7-day note in PLAN.md §9); Notion public integration (client ID and secret) |
| 4 | APNs auth key (`.p8`), Key ID, Team ID |
| 5 | Per-connector OAuth apps (TBD); WQXR data-source check |

## Open question
- **GitHub account:** `gh` is signed in as **jasonpapertiger**. Is that your personal account, or should the repo go somewhere else?
