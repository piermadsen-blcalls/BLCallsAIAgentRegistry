# AI Agent Registry (Buyerlink Calls)

Internal dashboard and data pipeline for Buyerlink Calls' call traffic and AI phone agents. It pulls
every call from Canoe (RingPartner Exchange), captures the AI agent's side of each ASCND call, uses
Google Gemini to classify each call's outcome and compliance flags and to grade the AI agent, and
shows the results on a single-page dashboard, in a twice-weekly email to account managers, and in
Claude through a read-only connector.

Live at https://blcallsaiagentregistry.netlify.app (sign-in required, invite-only).

**How it fits together:** see the diagram in [docs/architecture.md](docs/architecture.md).
**All documentation:** [docs/README.md](docs/README.md).

## Repo map

| Path | What it is |
|---|---|
| `index.html` | The entire front end: one static page, plain HTML/CSS/JS, no build step. Tabs: Agents, Insights, Calls, Review, Scores, Suspicious, Claude, Settings. |
| `netlify.toml` | Netlify config: serve the repo root as-is, plus the `/oauth/consent` rewrite for the Claude connector. |
| `scripts/` | Node jobs (no npm packages), run by GitHub Actions. |
| `scripts/sync.js` | Pulls calls, transcripts and recording links from Canoe into `canoe_calls`; pairs ASCND data; registers new AI IVRs. |
| `scripts/process.js` | Call scorer: outcome, summary and compliance flags via the Gemini Batch API (submit / ingest). Also runs model comparisons (`TEST_MODE`). |
| `scripts/agent_eval.js` | Agent scorer: grades the AI agent's side of each ASCND call into `agent_call_evals`. |
| `scripts/alert.js` | Compliance digest to account managers, and new-IVR setup emails, sent through the ASCND / GoHighLevel webhook. |
| `scripts/check_anon_access.js` | Read-only check that the public key without a login can reach nothing. |
| `scripts/backfill_duplicate_caller.js`, `scripts/load_ascnd_transcripts.js` | One-off backfill helpers kept for reference. |
| `scripts/.env.example` | Names of the variables a local run needs. Copy to `scripts/.env` (gitignored). |
| `.github/workflows/` | Schedules: `sync.yml` (daily Canoe sync), `process-submit.yml` and `process-ingest.yml` (Gemini batch), `alert.yml` (digest), `process.yml` (manual model tests). |
| `supabase/migrations/` | Every database change, numbered `001`-`073`, applied to production by hand. Each file's header explains it. |
| `supabase/rollbacks/` | Down scripts for recent migrations. |
| `supabase/tests/` | SQL assertion tests for recent migrations (raise on failure, roll back). |
| `supabase/functions/hl-call-webhook/` | Edge function: receives ASCND / GoHighLevel call posts into `hl_call_data`. |
| `supabase/functions/admin/` | Edge function: admin-only actions (users, start a model test run) so no secret is in the page. |
| `supabase/functions/mcp/` | Edge function: the Claude connector (remote MCP server, read-only, per-user OAuth). |
| `tests/` | Node tests for the page and the scripts (`node --test tests/`). |
| `docs/` | How it works, integrations, data custody, security, capabilities and gaps, vision. Start at [docs/README.md](docs/README.md). |
| `legacy/` | Retired UI kept for reference only; nothing links to it or uses it. See [legacy/README.md](legacy/README.md). |
| `CLAUDE.md` | Working rules and conventions for AI coding agents in this repo. |
| `HISTORY.md` | Week-by-week log of changes and decisions. |
| `.claude/launch.json` | Local preview server config. |

## Stack

- Front end: one static `index.html` on Netlify. No framework, no build.
- Back end and data: Supabase only (Postgres with row-level security, RPCs and pg_cron rollups;
  Deno edge functions).
- Jobs: Node 24 scripts using only built-ins and `fetch`, scheduled by GitHub Actions.
- AI: Gemini 3.6 Flash through Google's native Batch API in production; OpenRouter and Anthropic
  only for model comparisons.

## Run, test, deploy

- **Preview the page:** serve the repo root (for example `npx serve -p 3000 .`, as in
  `.claude/launch.json`). It talks to the live Supabase project, so sign in with a registry account.
- **Run a job locally:** `cp scripts/.env.example scripts/.env`, fill in the values (see the
  secret names in [docs/security-and-compliance.md](docs/security-and-compliance.md)), then for
  example `DRY_RUN=true node scripts/alert.js` or `BATCH_SIZE=5 node scripts/process.js`. There is
  no test database: job writes go to production.
- **Tests:** `node --test tests/`; edge functions:
  `deno test --allow-env --allow-read supabase/functions/mcp/test/` and
  `deno test --allow-env --import-map=supabase/functions/hl-call-webhook/test/import_map.json supabase/functions/hl-call-webhook/test/`.
- **Database change:** add the next numbered file in `supabase/migrations/` (never edit an old
  one), apply it by hand in the Supabase SQL editor or with `supabase db query --linked`.
- **Deploy the page:** merge to `main`; Netlify publishes the repo root automatically.
- **Deploy an edge function:** `supabase functions deploy <name>` (see the function's header for
  flags).
