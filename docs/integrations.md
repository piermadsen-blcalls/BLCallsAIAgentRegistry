# Integrations

Current state as of 2026-12-11. Every external system the registry talks to, which way data moves,
what starts it, and what moves. **Push** means the sender starts the transfer; **pull** means the
receiver fetches. Secrets are named, never shown. The picture is in [architecture.md](architecture.md).

## Summary

| # | System | Direction (from the registry's view) | Trigger / schedule | Auth | Code |
|---|---|---|---|---|---|
| 1 | Canoe / RingPartner Exchange API | **Pull** (inbound) | Daily, `sync.yml` cron 00:23 UTC; manual backfills | API key header (`CANOE_API_KEY`) over HTTPS | `scripts/sync.js` |
| 2 | ASCND / GoHighLevel, call data | **Push to us** (inbound) | Real time, one POST per finished agent call | None beyond the function URL (see [security](security-and-compliance.md)) | `supabase/functions/hl-call-webhook` |
| 3 | ASCND / GoHighLevel, email relay | **Push from us** (outbound) | Digest Mon + Thu 16:00 UTC; new-IVR emails after each sync | Secret webhook URL (`ASCND_ALERT_WEBHOOK_URL`) | `scripts/alert.js` |
| 4 | Google Gemini Batch API (production) | **Push** jobs, then **pull** results | Submit after each sync + 09:41 + 17:41 UTC; ingest every 2 h at :17 | Google AI Studio key (`GEMINI_API_KEY`) | `scripts/process.js`, `scripts/agent_eval.js` |
| 5 | OpenRouter and Anthropic APIs | **Push** (request/response) | Manual model comparison runs only | `OPENROUTER_API_KEY`, `ANTHROPIC_API_KEY` | `scripts/process.js` (`TEST_MODE`), `process.yml` |
| 6 | Supabase (Postgres, Auth, edge functions) | Hub: everything reads and writes here | Always on | Publishable key + user session (browser); service role (jobs) | `supabase/` |
| 7 | GitHub Actions | Runs the jobs; receives one push from us | Cron schedules in `.github/workflows/`; `admin` function dispatches `process.yml` | Repo secrets; `GITHUB_DISPATCH_TOKEN` held by the `admin` function | `.github/workflows/`, `supabase/functions/admin` |
| 8 | Claude connector (remote MCP server) | **Pull** by Claude (outbound data, read-only) | On demand, when a user asks Claude | OAuth 2.1 per user through Supabase Auth | `supabase/functions/mcp`, migrations `066`-`068` |
| 9 | Netlify | Serves the page; no data passes through it | Push to `main` deploys | n/a (static files) | `index.html`, `netlify.toml` |
| 10 | Direct Postgres login `reports_ro` | **Pull** (outbound, read-only) | Unknown external report | Database login | Granted in the database, noted in migration `063` |

Nothing is written back into Canoe or into ASCND's call handling. The Suspicious tab's "Blocked in
Canoe" tick is a record that someone blocked the caller in Canoe by hand; it does not call Canoe.

## 1. Canoe / RingPartner Exchange

- **Direction:** pull. The registry calls Canoe's API; Canoe never calls the registry.
- **When:** once a day (scheduled 00:23 UTC, in practice often hours later), with catch-up back to
  the last full sync (up to 30 days). Manual runs accept a start/end window and a patch limit for
  backfills.
- **What moves in:**
  - Call facts per call: ids, publisher, promo number, IVR, API campaign, vertical, advertiser,
    campaign, calling and called numbers, ZIP, city, state, line type, keypresses, IVR and connect
    durations, routing result, advertiser payin and bid, publisher payout and bid, recording id,
    test marker, call time.
  - From Canoe's recordings: transcript, Canoe's outcome label and summary, duration, recording
    type, playable recording link.
- **Failure handling:** retries on Canoe 5xx bursts; idempotent upserts so a late or repeated run
  is safe. Recording links exist only from 2026-09-10.

## 2. ASCND / GoHighLevel, inbound call data

- **Direction:** push to us. ASCND's GoHighLevel workflow POSTs to the `hl-call-webhook` edge
  function when an agent call ends.
- **What moves in:** contact id, caller phone, call time (Pacific, converted to UTC), disposition
  and description, intent, the agent's phone number, recording URL, agent-side transcript.
- **Stored in:** `hl_call_data`, then paired onto `canoe_calls` by caller phone + time during sync
  (no shared call id exists).
- **Known behaviour:** GoHighLevel sometimes posts before the transcript is ready, so some ASCND
  calls arrive without a transcript or with a partial one. The registry has no API access into
  GoHighLevel to re-fetch.

## 3. ASCND / GoHighLevel, outbound email relay

- **Direction:** push from us. `scripts/alert.js` posts a message to a GoHighLevel webhook, and
  GoHighLevel sends the email.
- **What moves out:** recipient email, subject and body. Digest bodies hold account names, flag
  names, counts, performance changes and links back to the dashboard. No caller data.
- **When:** compliance digest Mon + Thu 16:00 UTC to account managers with alerts enabled; one
  "new IVR needs setup" email per new AI IVR after each sync, to a fixed list of registry owners.
  Sends are logged in `alert_log` and `new_ivr_detections`.

## 4. Google Gemini Batch API (production AI)

- **Direction:** push jobs, then pull results. Model `gemini-3.6-flash`, Google AI Studio native
  Batch API (not Vertex AI, not OpenRouter).
- **What moves out (call scorer):** the active prompt, vertical, duration, Canoe ZIP, Canoe's
  outcome label, and the Canoe call transcript. No phone number, money or account fields are sent.
- **What moves out (agent scorer):** agent name, vertical, screening rules, objective, call result,
  disposition, intent, IVR duration, and the ASCND agent transcript.
- **What comes back:** structured JSON (outcome, flags, summary, notes; or the agent grade), which
  code validates before writing.
- **Limits:** batch quota caps how much can be queued at once, which is why submit runs three times
  a day with about 1,000 calls each.

## 5. OpenRouter and Anthropic (model comparison only)

- **Direction:** push, request and response. Used only when an admin starts a model comparison from
  Settings > Training. Results go to test tables (`model_tests`, `model_test_results`), never to
  production call rows.
- **What moves out:** the same prompt and transcript fields as the call scorer, for a fixed sample.

## 6. Supabase

The hub. Region `us-west-2`. Holds all data (Postgres 17), signs users in (Supabase Auth), runs
scheduled database jobs (pg_cron) and three edge functions (`hl-call-webhook`, `admin`, `mcp`).
The browser reads it directly with the publishable key and the user's session; the Node jobs use
the service role. See [data-and-custody.md](data-and-custody.md).

## 7. GitHub Actions

Runs every Node job on a schedule:

| Workflow | Job | Schedule (UTC) |
|---|---|---|
| `sync.yml` | Canoe sync, then new-IVR emails | 00:23 daily |
| `process-submit.yml` | Submit call scorer + agent scorer batches | after each sync, 09:41, 17:41 |
| `process-ingest.yml` | Ingest finished batches | every 2 h at :17 |
| `alert.yml` | Compliance digest | Mon + Thu 16:00 |
| `process.yml` | Model comparison / test runs | manual only (or from the `admin` function) |

Job secrets live in GitHub Actions secrets. The `admin` edge function can start `process.yml` on
`main` with its declared inputs only.

## 8. Claude connector (MCP)

- **Direction:** pull, on demand. A registry user adds the connector to their own Claude (claude.ai
  or Claude Code), signs in with their registry account, and Claude queries the registry.
- **How:** remote MCP server in the `mcp` edge function (stateless, Streamable HTTP). OAuth 2.1 via
  Supabase Auth's OAuth server with dynamic client registration; a consent card is served at
  `/oauth/consent` on the Netlify site; only Claude's own callback addresses are accepted.
- **Tools (11):** `describe_data`, `list_values`, `aggregate_calls`, `search_calls`, `get_call`,
  `run_sql`, and saved reports (`create_report`, `list_reports`, `run_report`, `update_report`,
  `delete_report`).
- **Limits:** read-only, as the signed-in user, against a fixed set of views in the `mcp` schema
  (`calls`, `agents`, `agent_aliases`, `outcome_weights`, `account_assignments`). SELECT only,
  1,000-row cap, 8-second timeout. Every query is logged in `mcp_query_log`.

## 9. Netlify

Static hosting of the repo root. A push to `main` publishes; there is no build step. One rewrite:
`/oauth/consent` serves `index.html` for the connector's sign-in. GitHub Pages is switched off.

## 10. Direct database reader `reports_ro`

A Postgres login with read access to `canoe_calls` and `outcome_weights`, kept for an external
report (noted in migration `063`). Which report and who owns it is not recorded in the repo (see
open questions in [vision-and-use-cases.md](vision-and-use-cases.md)).

## Not integrated today

- No n8n workflow or other service calls the Supabase project (inventoried in migration `063`).
- No Jira, CRM or BI tool integration in code.
- No data from other business units (for example AutoWeb dealer data) enters this system.
