# Security and compliance model

Current state as of 2026-12-11, described as it is. This page does not propose changes; the gaps
it notes are collected for the gap analysis in [capabilities-and-gaps.md](capabilities-and-gaps.md).
Data custody (what is stored, who reads it, what leaves) is in
[data-and-custody.md](data-and-custody.md).

## 1. Architecture facts that shape security

- No application server. The browser talks straight to Supabase's API; Postgres row-level
  security (RLS) is the access control layer.
- One Supabase project, one tenant (BL Calls). Three edge functions, eight pg_cron jobs, five
  GitHub Actions workflows, one static page on Netlify.
- The repository is **public** on GitHub. It contains code, migrations and docs; it contains no
  secrets and no call data.

## 2. People: sign-in and roles

- **Sign-in:** Supabase Auth, email and password. **Invite-only**: public sign-up is turned off, and
  admins invite users from Settings (through the `admin` edge function). 16 accounts today.
- **Session:** held in the browser's local storage, renewed with a refresh token.
- **Roles:**
  - *Signed out:* sees the login screen only. The anonymous role has no database access at all
    (migration `063`); `scripts/check_anon_access.js` proves this after any change.
  - *Signed-in user:* reads registry data; writes only reviews, corrections, verdicts, saved
    reports and the "compliance reviewed" mark on a call.
  - *Admin:* a signed-in user whose email is marked admin in `account_managers`. Decided inside the
    database by `public.is_admin()`. Admins edit agents, prompts, weights, managers, assignments and
    alert settings, manage users and start model comparison runs.
- **Every table has RLS on.** Write policies on config tables require `is_admin()`.

## 3. Machines: keys and service access

| Caller | Credential | Where the credential lives |
|---|---|---|
| Dashboard (browser) | Supabase **publishable** key + the user's session | In `index.html` (client-safe by design; RLS does the gating) |
| Node jobs (GitHub Actions) | Supabase service role | GitHub Actions secrets; local runs use `scripts/.env` (gitignored) |
| `hl-call-webhook` | Supabase service role (set by Supabase) | Supabase function environment |
| `admin` edge function | Service role + a GitHub token for dispatching one workflow | Supabase function environment |
| `mcp` edge function | No service role; uses the calling user's OAuth token | n/a |
| pg_cron jobs | Database owner | Inside Postgres |
| `reports_ro` | Postgres login, read-only on two tables | Database |

**Secrets, by name only:** `CANOE_API_URL`, `CANOE_API_KEY`, `SUPABASE_URL`, `SUPABASE_SERVICE_KEY`,
`GEMINI_API_KEY`, `OPENROUTER_API_KEY`, `ANTHROPIC_API_KEY`, `ASCND_ALERT_WEBHOOK_URL` (GitHub
Actions secrets and local `scripts/.env`); `GITHUB_DISPATCH_TOKEN` (Supabase function secret);
`DASHBOARD_URL` (GitHub Actions variable, not secret). The service-role key is never sent to the
browser; the `admin` function exists so admin actions need no secret in the page.

## 4. Edge functions

| Function | Who may call it | How it checks |
|---|---|---|
| `hl-call-webhook` | ASCND's GoHighLevel workflow | Accepts a well-formed POST (required fields present). There is no shared secret or signature check; Supabase's JWT check is off for this function. |
| `admin` | Signed-in admins | Calls `is_admin()` with the caller's own token: no or bad token is 401, non-admin is 403. Dispatches only `process.yml` on `main`, with its declared inputs. |
| `mcp` | Signed-in users through Claude | OAuth 2.1 token validated per request; 401 without one. Runs every query as that user. |

## 5. The Claude connector's safety model

- OAuth 2.1 through Supabase Auth's OAuth server; each person signs in as themselves on a consent
  card served by the dashboard. The consent card only approves Claude's own callback addresses
  (claude.ai, claude.com, or a local callback for Claude Code).
- One read path, `mcp_run_sql`: a single SELECT (or WITH ... SELECT) only, run as a no-login role
  `mcp_reader` inside a read-only sub-transaction that is always rolled back.
- `mcp_reader` sees only the `mcp` views. Migration `066` aborts itself if that role can reach
  anything else.
- 1,000-row cap, 8-second timeout, and every query logged to `mcp_query_log` with user and client.

## 6. Change control

- Code changes go through pull requests on GitHub; a push to `main` deploys the page on Netlify.
- Database changes are numbered migration files in `supabase/migrations/`, applied to production by
  hand. Recent migrations ship with a rollback script (`supabase/rollbacks/`) and a SQL test
  (`supabase/tests/`).
- Automated tests: Node tests for the page and scripts (`tests/`), Deno tests for the edge
  functions, SQL assertion files. There is no separate staging database.
- Every job run is visible in GitHub Actions; logs print counts and field names, never call values.

## 7. Compliance checks the system performs

These are business compliance checks on **traffic** (publishers and callers) and on **our AI
agents**, not a certification of the system itself.

**On each scored call (buyer side):**

| Flag | Meaning | Decided by |
|---|---|---|
| `outbound_dial` | Caller says they did not place the call; someone called them first (outbound dialing on an inbound campaign) | Model (dropped by code on transfer verticals) |
| `facebook_marketplace` | Caller mentions Facebook, Facebook Marketplace or a Facebook ad as the reason for calling | Model |
| `angry_caller` | Caller was hostile or upset | Model |
| `wrong_business` | Caller says they were trying to reach a different, named business | Model |
| `coached_call` | Concrete sign the caller was coached or incentivized to call rather than calling with a real need | Model (prompt v4) |
| `duplicate_caller` | Same number called another vertical or publisher within 48 hours | Code (database function) |
| `geo_mismatch` | ZIP the caller said differs from Canoe's ZIP | Code |
| `quoted_abandoned` | Caller was quoted and walked away | Code, from the outcome |
| `suspicious_call` | Caller does not appear to be a genuine lead (testing, probing, other motive) | Model |

Flags do not change scores; they drive review. Account managers get them in the twice-weekly
digest and decide what to do.

**On each ASCND agent call (agent side):** whether the agent's transfer or reject decision was
right, pass/fail on each of that agent's screening rules, and agent compliance flags, rolled into a
verdict of good, minor or major.

**Coached-caller investigation (Suspicious tab):** repeat callers across all calls on record,
transcript keyword and phone search, human verdicts with the reason saved, a record of callers
blocked in Canoe (blocking itself is done in Canoe by hand), and CSV export.

**Accuracy:** model output is checked against a human-labelled gold set when models or prompts
change. There is no automatic drift monitoring.

## 8. Known security-relevant facts (for the gap analysis)

Stated as facts, without proposals:

- The ASCND inbound webhook has no caller authentication beyond knowing its URL.
- There is no audit log of reads made through the dashboard; Claude connector queries are logged.
- No data retention or purge policy is implemented.
- Production migrations are applied by hand, with no staging database.
- Scheduling depends on GitHub Actions cron, which often starts jobs hours late.
- `reports_ro` is a long-lived database login whose consumer is not documented in the repo.
