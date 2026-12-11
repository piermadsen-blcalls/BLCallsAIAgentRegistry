# Data boundaries and custody

Current state as of 2026-12-11. What data the registry holds, where it sits, who can read it, how
long it is kept, and what leaves. Row counts are approximate, from production on 2026-12-11.

## 1. Whose data this is

The registry holds **Buyerlink Calls (BL Calls) call data only**: calls routed through BL Calls'
Canoe / RingPartner account and the BL Calls ASCND AI agents that handle some of those calls.

- There are exactly two inbound data sources: Canoe (pulled) and ASCND / GoHighLevel (pushed).
  See [integrations.md](integrations.md).
- No other business unit's data enters this system. In particular there is no AutoWeb dealer data,
  no consumer-cloud data from other products, and no CRM or lead database feed.
- Everything sits in one Supabase project. There is no per-customer or per-business-unit
  separation inside it, because there is only one tenant: BL Calls.

## 2. What is held, and where

All data lives in one Supabase Postgres database (project region `us-west-2`). Nothing is stored in
the browser beyond the user's sign-in session, and nothing is stored on Netlify or GitHub.

| Data | Table(s) | Contains personal data? | Approx. size |
|---|---|---|---|
| Every Canoe call since 2026-05-31: call facts, money, Canoe transcript, recording link, AI outcome, flags, scores | `canoe_calls` | **Yes**: caller phone number, ZIP, city, state, transcript (callers may say names, addresses, other details), recording link | ~587k rows |
| ASCND agent-side calls since 2025-12-31 | `hl_call_data` | **Yes**: caller phone, agent transcript, recording URL | ~154k rows |
| Agent grades | `agent_call_evals` | Short evidence quotes from transcripts | ~13k rows |
| Daily summaries for the dashboard | `*_daily` rollup tables | `caller_daily` is keyed by caller (for the Suspicious tab); the rest are aggregates | up to ~490k rows each |
| Agent registry and config | `agents`, `agent_ivr_aliases`, `agent_targets`, `ai_prompts`, `outcome_weights` | No | small |
| Account managers, assignments, alert settings, alert log | `account_managers`, `account_manager_assignments`, `manager_alert_settings`, `alert_log` | Staff names and work emails | small |
| Human reviews, corrections, gold set, Suspicious verdicts | `call_reviews`, `agent_reviews`, `call_corrections`, `training_examples`, `coached_verdicts`, `canoe_blocks` | Gold set keeps a snapshot of the transcript; Suspicious records are keyed by caller | ~1k rows total |
| Model comparison runs | `model_tests`, `model_test_results` | Model output for sampled calls | ~1.5k rows |
| Batch job tracking | `gemini_batch_jobs`, `agent_eval_jobs` | No (job ids, counts, token usage) | small |
| Claude connector logs and saved reports | `mcp_query_log`, `mcp_saved_reports` | The SQL text users ran, and who ran it | small |
| Sign-in accounts | Supabase Auth (`auth.users`) | Staff emails | 16 accounts |
| Older import and staging tables | `agent_calls_raw`, `ascnd_transcript_import`, `voiceai_import`, `ascnd_pairing_backfill_058` | Yes (older call data) | ~140k rows total |

Audio recordings are **not** stored. The registry keeps links; the audio stays with Canoe and
GoHighLevel.

## 3. Who can read it

| Who | How they connect | What they can do |
|---|---|---|
| Anyone without a login | Publishable key only | Nothing. Since migration `063` the anonymous role has no table, sequence or function access. |
| Signed-in registry user | Dashboard, with their own session | Read the tables and RPCs the page uses (row-level security on every table). Write only their own reviews, corrections, verdicts and saved reports, and mark a call's compliance as reviewed. |
| Admin (signed-in user marked admin in `account_managers`) | Same | Also edit agents, prompts, outcome weights, account managers, assignments and alert settings; invite and remove users; start model comparison runs. Decided in the database by `public.is_admin()`. |
| Claude, for a signed-in user | Claude connector (OAuth) | Read-only, as that user, through the `mcp` views only. 1,000-row cap, every query logged. |
| Scheduled jobs | GitHub Actions with the service role | Full access (the service role bypasses row-level security). |
| ASCND webhook | `hl-call-webhook` edge function | Inserts rows into `hl_call_data` only. |
| `reports_ro` | Direct Postgres login | Read `canoe_calls` and `outcome_weights`. |
| Supabase project admins | Supabase dashboard | Everything. |

Accounts are invite-only (public sign-up is off). There are 16 sign-in accounts; 7 account-manager
rows are marked admin.

## 4. Retention

- **Nothing is deleted on a schedule.** There is no retention or purge job in the code or in
  pg_cron. Call data is kept from the first sync onward.
- Rollup days older than yesterday are frozen; they are rebuilt only if a backfill reaches them.
- Backups follow the Supabase plan's defaults; the repo does not configure them.
- GitHub Actions logs hold field names and counts only, never call values (the repo is public, so
  its Actions logs are too).

## 5. What leaves the system, and where it goes

| Destination | What leaves | What never leaves |
|---|---|---|
| Google Gemini (production scoring) | Prompt, vertical, duration, Canoe ZIP, Canoe outcome label, and the call transcript; for agent grading, the agent's rules, call facts and the agent transcript | Caller phone numbers, money fields, account and publisher identities (except the agent name and vertical for agent grading) |
| OpenRouter / Anthropic (model comparisons) | Same fields as Gemini, for a fixed sample of calls | Same as above |
| GoHighLevel (email relay) | Recipient email, subject, digest body: account names, flag names, counts, performance changes, dashboard links | Caller numbers, transcripts, recordings, any consumer data |
| Claude (connector) | Query results the signed-in user asks for, which can include call rows | Anything outside the `mcp` views; anything that user could not already read |
| `reports_ro` reader | `canoe_calls`, `outcome_weights` rows | Other tables |
| The browser | What the signed-in user's page requests | Service-role key, AI keys, webhook secrets |

Data returns to its source nowhere: no scores, flags or verdicts are sent back to Canoe or ASCND.
Each output goes to one destination by design: digests go to the account manager assigned to the
account, and Claude results go to the person who asked.

## 6. Open questions on custody

These are not answerable from the repo; see [vision-and-use-cases.md](vision-and-use-cases.md):

- Required retention period for call transcripts and caller numbers, if any.
- Whether Google AI Studio's data-use terms on the account in use meet BL Calls' requirements for
  transcripts (paid API tier vs free tier terms).
- Who owns the `reports_ro` external report.
- Whether the older import and staging tables still need to be kept.
