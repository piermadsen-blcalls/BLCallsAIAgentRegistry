# AI Agent Registry — Buyerlink Calls

Internal dashboard + data pipeline for BL Calls' AI phone agents: syncs call data
from Canoe (RingPartner Exchange), AI-analyzes transcripts for outcome +
compliance, and surfaces it in a single-page registry. Live on Netlify.

## Stack (keep it this way)
- **Front end:** one static `index.html`, plain HTML/CSS/JS. No framework, no build step, no bundler.
- **Back end + data:** Supabase only - Postgres (numbered migrations, RLS, RPCs, pg_cron rollups) and
  Deno edge functions. No other server or database.
- **Jobs:** Node 24 scripts (CommonJS), **zero npm packages** (Node built-ins + `fetch` only), run on
  GitHub Actions cron. No `package.json`.
- **AI:** Gemini native Batch API for production scoring; OpenRouter for model comparisons/calibration.
- **Hosting:** Netlify is the only host. GitHub Pages was turned off on 2026-11-20 (the captain's call);
  don't turn it back on.
- **Tests:** `node --test tests/`, `deno test` for edge functions, SQL assert files in `supabase/tests/`.

## Related systems and projects
- **Canoe / RingPartner Exchange** - the call source; `sync.js` pulls from `exchange-gateway.ringpartner.com`.
- **ASCND** (AI voice agents, on GHL) - posts calls to `hl-call-webhook` → `hl_call_data`, paired onto
  `canoe_calls` (the agent transcripts `agent_eval.js` grades); its webhook also sends the alert emails.
- **Supabase** project `wvnfcxhbztnefhzjhfgg`. **Netlify** site: https://blcallsaiagentregistry.netlify.app
- **Jira:** project MK at replydev.atlassian.net (tickets cited as `MK-nnn` in commits and `HISTORY.md`).
- No sibling repo is a code dependency; this repo is self-contained.

## Architecture (map)
- **`index.html`** — the ENTIRE frontend. One file, vanilla HTML/CSS/JS, **no
  framework, no build step.** Tabs: Agents, Insights, Calls (MK-176 overview on top of the call list; MK-208 paid call admission flags: three Flag type options, two badges, a counts line and the "Paid call question" box in the drawer, read off `agent_call_evals.paid_*`), Review, Scores, Suspicious (MK-195/196/199/201 coached-caller queue: repeat callers over every call on record with a 30-day margin, transcript keyword search, phone number search, coached caller stats, Decided lists with the reason saved at verdict time, a Blocked in Canoe tick and a CSV export), Claude (connector setup + saved reports), Settings.
  Talks directly to Supabase REST via the `sbFetch()` helper; the Settings →
  model-calibration UI can dispatch the `process.yml` GitHub Action.
- **`scripts/`** — Node jobs, run by GitHub Actions on a schedule (see `.github/workflows/`):
  - `sync.js` — two-pass Canoe → Supabase `canoe_calls`
    (pass 1 upsert calls; pass 2 patch transcription/duration/outcome).
  - `process.js` — AI analysis of unprocessed calls; writes outcome + compliance
    flags back to the row. Production scoring runs on **Gemini via Google's
    native Batch API** (cheaper, async). Batch is **two-phase** (env `BATCH_ACTION`):
    `submit` records jobs in `gemini_batch_jobs` and exits; `ingest` polls them and
    writes results in a later run (survives the 6h GH Actions cap vs Gemini's ≤24h SLO).
    Bare `gemini-*` ids hit the native Gemini API; namespaced ids (`anthropic/…`,
    `google/…`) still route via OpenRouter for the calibration/test UI. Knobs:
    `BATCH_SIZE`, `BACKFILL_DAYS`, `GEMINI_CHUNK`, `MIN_TRANSCRIPT_WORDS`, `DRY_RUN`.
  - `alert.js` — compliance/perf alerts to account
    managers via the ASCND webhook. `ALERT_OVERRIDE_EMAIL` previews all output to one
    address; `ALERT_ALL_MANAGERS=true` (preview-only) includes every manager with
    accounts, ignoring the enabled flag.
  - `agent_eval.js` — grades the AI agent's own side of ASCND calls into `agent_call_evals`
    (same two-phase Gemini batch; run by the process-submit/ingest workflows; never writes `canoe_calls`).
    Prompt `agent-v1.2` also reads the "are you being paid to call" question (MK-208, `074`); a yes
    becomes `paid_admission_ended` / `paid_admission_not_ended` in `canoe_calls.flags` through `075`'s
    triggers (the one place the eval row moves a flag). `PAID_BACKFILL_DAYS=N` reads the question on
    already-graded calls with the short `paid-v1` prompt, updating the five `paid_*` columns only.
- **`supabase/`** — `migrations/`, `rollbacks/` + `tests/` (down scripts and SQL asserts for recent
  migrations), and edge fns `functions/hl-call-webhook` (ASCND/GHL webhook → `hl_call_data`) and
  `functions/mcp` (Claude connector: remote MCP server, reads via 066's `mcp_run_sql` as the signed-in user).
  Project ref: `wvnfcxhbztnefhzjhfgg`. Notables: `002` RLS, `004` ai_prompts,
  `022` agent_metrics/agent_breakdown RPCs, `027` gemini_batch_jobs (batch tracking),
  `028` partial + `029` GIN (`jsonb_path_ops`) index on `flags` (Calls-tab jsonb
  filters — fix 57014 timeouts), `030` `agent_metrics_daily` rollup that `agent_metrics`
  reads instead of scanning raw (fixes slow Agents load), refreshed daily by **pg_cron**
  (`refresh-agent-rollup`). `041` `outcome_score_daily` rollup that
  `outcome_score_vectors` sums instead of scanning raw (same fix for the slow Scores tab),
  refreshed daily by pg_cron (`refresh-outcome-score-rollup`).
- **`.github/workflows/`** — `sync.yml`, `alert.yml`,
  `process.yml` (manual/test dispatch only), and the Gemini batch crons
  `process-submit.yml` + `process-ingest.yml`. Schedules live in the workflow files.
  For a bulk backfill, dispatch process-submit with `backfill_days`.

## Conventions & gotchas (do not break)
- **It's one static file.** Edit `index.html` directly. Don't add a build tool,
  framework, or bundler without a real reason — Netlify serves the repo root as-is.
- **Frontend uses the Supabase *publishable* key** (client-safe, RLS-gated — see
  `migrations/063_security_lockdown.sql`). The **service-role key is never in the client** (the
  Settings admin actions go through the `admin` edge function; scripts read it from env). Never commit
  a service key.
- **Secrets live in `scripts/.env` (gitignored) + GitHub Actions secrets** — never
  commit: `CANOE_API_KEY`, `SUPABASE_SERVICE_KEY`, `OPENROUTER_API_KEY`,
  `ANTHROPIC_API_KEY`, `GEMINI_API_KEY` (AI Studio, for the native batch),
  `ASCND_ALERT_WEBHOOK_URL`. Add new ones in both places.
- **DB changes = a new numbered migration** in `supabase/migrations/`, numbered after
  the highest existing one. Don't edit existing migrations. Migrations are applied to prod by hand
  (Supabase SQL editor or `supabase db query --linked`); the files are the record.
- **Agents are keyed by IVR name** with an alias→canonical map (`agent_ivr_aliases`);
  resolve to the canonical name before grouping.
- **The design system is deliberate** — white page (`#FFFFFF`), DM Sans 600
  (headings, agent names) / DM Sans (body) / DM Mono (data/numbers), navy `#1A2E4A` +
  mint `#00C896`. Match the `:root` variables; don't reskin.

## Commands
- **Preview:** serve the repo root (a `.claude/launch.json` exists) — it hits live
  Supabase.
- **Run a job locally:** `cp scripts/.env.example scripts/.env`, fill it, then
  `node scripts/sync.js` | `scripts/process.js` | `scripts/alert.js`
  (`DRY_RUN=true` to skip alert webhooks; `BATCH_SIZE` to limit processing).
- **Deploy:** push to `main` → Netlify auto-publishes (static, no build).

## Verify
- `node --test tests/` (page + script tests); edge functions:
  `deno test --allow-env --allow-read supabase/functions/mcp/test/` and
  `deno test --allow-env --import-map=supabase/functions/hl-call-webhook/test/import_map.json supabase/functions/hl-call-webhook/test/`.
- SQL tests in `supabase/tests/` raise on failure and roll back; run them off prod (PGlite or a branch)
  when they write fixtures.
- Load `index.html`; confirm tabs render and Supabase reads succeed (watch console).
- For scripts: run with `DRY_RUN` / small `BATCH_SIZE`. Note there is **no separate
  test DB** — script writes hit the live `canoe_calls`, so tread carefully.

## Session hygiene
- End each session: append a dated line to `HISTORY.md` (what changed, why, next).
