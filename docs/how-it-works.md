# How it works

Current state as of 2026-12-11, checked against `main` and read-only queries on production.
Diagrams for everything below are in [architecture.md](architecture.md).

The AI Agent Registry turns every call Buyerlink Calls routes through Canoe into a scored,
compliance-checked record, and grades BL Calls' own AI phone agents (ASCND) on how they handled
their side of the call. It has three stages: **a call comes in**, **it is set up and matched to an
agent**, **it is processed into scores and flags**. Results are read on a dashboard, in a
twice-weekly email to account managers, and from Claude.

## 1. How a call comes in

There are two sources, and they describe the same call from two sides.

**Canoe / RingPartner Exchange (every call, buyer side).** A caller dials a publisher's tracking
number. Canoe routes the call, records it, transcribes it and logs the business facts: publisher,
advertiser, campaign, vertical, IVR, caller ZIP, durations, routing result, payin and payout.
The registry **pulls** this once a day:

- `scripts/sync.js`, run by `.github/workflows/sync.yml` (scheduled 00:23 UTC, plus manual runs with
  a custom window for backfills).
- Pass 1: every call in the window (last 2 days, or back to the last full sync, at most 30 days)
  into `canoe_calls`. Unchanged rows are skipped.
- Pass 2: for calls with a recording but no transcript yet, Canoe's transcript, Canoe's own outcome
  label and the talk duration. Pass 2b: Canoe's playable recording link (the audio stays at Canoe).
- `canoe_calls` holds every call since 2026-05-31 (about 587k rows on 2026-12-11).

**ASCND AI agents on GoHighLevel (AI calls only, agent side).** When Canoe routes a call to an AI
IVR (IVR names starting with `ASCND`), BL Calls' AI agent answers, screens the caller, then
transfers to a buyer or rejects. ASCND's GoHighLevel workflow **pushes** each finished call to the
edge function `supabase/functions/hl-call-webhook` in real time: caller phone, call time (sent in
Pacific time, stored as UTC), disposition and description, intent, the agent's phone number, a
recording URL and the agent-side transcript. Rows land in `hl_call_data` (data since 2025-12-31).

**Pairing the two.** Canoe and ASCND share no call id. During each sync, the database function
`sync_hl_to_canoe_calls` matches each ASCND row to one Canoe call by **caller phone and time**
(exact first, then ASCND up to 120 s behind, tolerant of a one-hour daylight-saving skew; one ASCND
row pairs at most one call). It copies the ASCND transcript, disposition and intent onto the
`canoe_calls` row. It fills blanks only and never overwrites.

## 2. How an agent is set up (registered)

An "agent" in the registry is one AI IVR in Canoe. Building the voice agent itself happens in
GoHighLevel, outside this repo. The registry's part is recognising it and recording what it is
supposed to do.

1. **Automatic detection.** Right after each sync, `check_new_ivrs()` (migration `060`) looks for
   any `ASCND%` IVR name it has not seen. Renamed IVRs (same Canoe IVR id, new name) become aliases
   in `agent_ivr_aliases`. Genuinely new ones are added to `agents` with status `needs_setup`, their
   first-seen time and call count. A pg_cron safety net runs the same check at 07:15 UTC.
2. **Email.** The sync workflow then runs `scripts/alert.js` in `ALERT_MODE=new_ivrs`: one email
   per new IVR to a fixed list of registry owners (the `NEW_IVR_RECIPIENTS` setting), linking to
   its setup form. Each address gets each IVR once.
3. **Setup form (admins only).** On the Agents tab a "New IVRs" banner lists agents needing setup.
   The form records: display name, vertical (Home Services, Insurance, Legal, Financial, Other),
   routing type (publisher-led, advertiser-led, both, internal/test, unknown), **screening rules**
   (what the agent must confirm before it transfers, one per line), disqualify keywords, notes,
   and whether it is a live agent or internal/test. Saving sets status to `live` or `test`.
4. **After setup.** Calls count under the agent from its very first call (rollups group by IVR
   name and the page maps names to agents at read time, resolving aliases first). The screening
   rules become the yardstick the agent scorer grades against. The agent's objective is edited
   from the Review tab. `refresh_agent_targets()` (pg_cron, daily) keeps each agent's publisher
   and buyer targets current from its calls.

On 2026-12-11 there were 55 agents: 49 live, 1 test, 3 inactive, 2 waiting for setup.

## 3. How a call is processed into scores and compliance flags

Two AI jobs run on **Google Gemini (`gemini-3.6-flash`) through Google's native Batch API**. Batch
is asynchronous and about half the normal price. A batch can take up to 24 hours but a GitHub job
is capped at 6, so each job runs in two phases (`BATCH_ACTION`):

- **Submit** (`.github/workflows/process-submit.yml`): starts when the sync finishes, plus catch-up
  runs at 09:41 and 17:41 UTC. Picks unscored calls, sends them as batch jobs, records the job ids
  (`gemini_batch_jobs`, `agent_eval_jobs`) and exits.
- **Ingest** (`.github/workflows/process-ingest.yml`, every 2 hours at :17): polls open jobs,
  validates finished results and writes them. Failed or expired jobs leave calls unscored for the
  next submit; a call already in an open job is never sent twice.

### 3a. Call scorer (buyer side): `scripts/process.js`

- **Which calls:** calls from the last 30 days that have a Canoe transcript and no score yet (up
  to about 1,000 per run, in jobs of up to 500).
- **What is sent:** the active prompt from `ai_prompts` (currently "v4, coached_call flag") as the
  system instruction, then vertical, duration, Canoe ZIP, Canoe's own outcome and the transcript.
- **What the model returns (JSON):** one **outcome** from a fixed list of 28 (for example `sale`,
  `appointment`, `quoted_interested`, `caller_hangup`, `voicemail`, `soliciting`,
  `publisher_wrong_category`), a summary, **compliance flags** it may raise (`outbound_dial`,
  `facebook_marketplace`, `angry_caller`, `wrong_business`, `coached_call`), notes, a
  `suspicious_call` marker and the ZIP the caller stated.
- **What code decides, not the model:** labels outside the fixed list fall back to `other`;
  `duplicate_caller` (same number in another vertical or publisher within 48 hours),
  `geo_mismatch` (spoken ZIP vs Canoe ZIP) and `quoted_abandoned` are added by code;
  `outbound_dial` is dropped on transfer verticals; the per-call publisher and advertiser scores.
- **Written to `canoe_calls`:** `our_outcome`, `our_summary`, `flags`, `suspicious_call`,
  `publisher_score`, `advertiser_score`, `ai_model`, `prompt_id`, `ai_processed_at`. Write once per
  call.

### 3b. Agent scorer (AI agent side): `scripts/agent_eval.js`

- **Which calls:** ASCND calls with an agent transcript in the last 30 days (up to 500 per run).
  Calls where the caller never spoke are recorded as `no_conversation` without a model call.
- **What is sent:** the agent's name, vertical, screening rules, disqualify keywords and objective
  from `agents`, the call facts (result, disposition, intent, routed vertical, IVR duration) and the
  agent transcript. Prompt `agent-v1.1` lives in the script.
- **What comes back:** caller need, the agent's decision (transferred, rejected, caller left,
  stalled), whether that decision was right, pass/fail per screening rule, drop-off point, script
  and understanding issues, agent compliance flags, a top fix and evidence quotes.
- **Verdict decided in code:** good, minor, major, unclear or no_conversation, written to
  `agent_call_evals`. This never writes `canoe_calls`.

### 3c. From outcomes to scores

- **Weights:** `outcome_weights` (admin-editable in Settings) gives each outcome a publisher score
  and an advertiser score on a -5 to +10 scale (sale and appointment +10, soliciting -5 for the
  publisher, voicemail -3 for the advertiser, and so on).
- **Unit:** scores are per **publisher x vertical** and **advertiser x vertical**.
- **Read time, not write time:** score = sum of (outcome count x weight) / count, computed when the
  page reads it. Changing a weight re-scores all history immediately.
- **Canoe vs Ours:** Canoe's own outcome label is scored the same way side by side, over calls that
  have both labels.
- **Tiers** come from average score, defect rate (share of calls below zero) and
  conversion-adjacent rate per publisher x vertical.

### 3d. Rollups

Heavy tabs read daily rollup tables (`agent_metrics_daily`, `outcome_score_daily`,
`insights_daily`, `caller_daily`, `outcome_daily`, `flag_daily` and others), not raw calls.
Sync and Ingest queue the days they touched; a pg_cron job rebuilds queued days every 10 minutes,
and nightly jobs between 06:45 and 07:45 UTC act as a safety net. Dashboard days are Mountain Time.

## 4. Where results go

- **Dashboard** (`index.html` on Netlify, sign-in required). Tabs: **Agents** (registry, new-IVR
  setup, per-agent pages), **Insights**, **Calls** (overview plus a filterable call list with the
  transcript, outcome and flags), **Review** (agent review board), **Scores** (publisher and
  advertiser scores, Canoe vs Ours, what-if), **Suspicious** (repeat and coached callers, keyword
  and phone search, verdicts, a "Blocked in Canoe" marker, CSV export), **Claude** (connector setup
  and saved reports), **Settings** (account managers, alert settings, prompts, weights, users,
  model calibration).
- **Compliance digest email** (`scripts/alert.js`, Mon and Thu 16:00 UTC): per account manager,
  each assigned account with the flags its calls received since that manager's last digest, plus
  volume, revenue and conversion moves both ways, with links back into the Calls tab. Sent through
  the ASCND GoHighLevel webhook. Account names, flag names, counts and links only.
- **Claude connector** (`supabase/functions/mcp`): any registry user can add the registry to their
  own Claude and ask questions in plain language. Read-only, as that user. See
  [integrations.md](integrations.md).
- **Human feedback loops:** reviewers correct outcomes and flags (`call_corrections`,
  `training_examples`), review agents (`agent_reviews`, `call_reviews`) and record Suspicious-caller
  verdicts (`coached_verdicts`). The labelled examples are the gold set used to compare models.

## 5. How the model was chosen (calibration)

Settings > Training can run any model and prompt on a fixed sample of calls through
`.github/workflows/process.yml` (dispatched by the `admin` edge function). Results go to
`model_tests` / `model_test_results`, never to production rows, and are compared with the human
gold set (`training_examples`, 120 labelled calls from July 2026). In the deciding July run on 100
gold calls, Gemini 3.5 Flash matched the human outcome on 78, ahead of larger, costlier models.
Production moved to Gemini 3.6 Flash with the switch to the Batch API on 2026-08-11.

## Glossary

| Term | Meaning |
|---|---|
| Canoe / RingPartner Exchange | The call exchange that routes, records and transcribes calls; the system of record for call facts and money. |
| ASCND | BL Calls' AI voice agents, built on GoHighLevel (GHL) Voice AI. |
| AI IVR / agent | One ASCND agent as Canoe sees it: an IVR whose name starts with `ASCND`. Keyed by IVR name, with aliases for renames. |
| Publisher | The traffic source that sends the call. |
| Advertiser / buyer | The business the call is sold to. |
| Vertical | The product category (for example roofing, auto insurance). |
| Outcome | What happened on the call, one of 28 fixed labels (taxonomy v3). |
| Compliance flag | A marker that the call breaks a traffic rule or looks wrong (for example outbound dial, coached caller, duplicate caller). Flags do not change scores. |
| Publisher / advertiser score | Weighted average of outcomes, -5 to +10, per entity x vertical. |
| Agent verdict | The AI agent's grade on one call: good, minor, major, unclear, no_conversation. |
| Gold set | Calls a human labelled with the correct outcome and flags, used to measure model accuracy. |
| Rollup | A pre-computed daily summary table the dashboard reads instead of raw calls. |
| RLS | Postgres row-level security: the database decides what each signed-in user can read or write. |
| Batch API | Google's asynchronous, half-price way to run many Gemini requests. |
