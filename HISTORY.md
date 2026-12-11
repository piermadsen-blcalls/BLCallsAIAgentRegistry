# History

<!-- Append a dated entry at the end of each session: what changed, why, next. Keep it short. -->

## Week of Jul 13, 2026

### 2026-07-15 (Pier)
- Added `CLAUDE.md` (grounded in the real repo) and this `HISTORY.md`. No app changes.
- Scoped the current build push and created Jira epic MK-150 with tasks: MK-151 (AI outcomes accuracy + correction loop), MK-152 (compliance accuracy + correction loop), MK-153 (publisher scoring tied to publisher+vertical), MK-154 (finish LLM training as the team's call-analysis / accuracy tooling).
- Note: LLM training tab is incomplete; publisher scoring formula not finalized and needs to be keyed per publisher+vertical.

### 2026-07-17 (Pier)
- Reconciled from Granola + Jira. Compliance dashboard is live; the registry now covers all Canoe-transcribed calls (not just AI calls).
- Active build focus: **ship the compliance AI dispositions**, and **add publisher scoring** keyed to publisher + vertical (formula still to be finalized) - MK-152 / MK-153.
- Accuracy work continues on both AI outcomes and compliance (correction loop), plus making LLM training the team's easy call-analysis / accuracy tooling.
- No exec ask open right now.
- Same summary fed into the Executive Reporting dashboard.

## Week of Jul 27, 2026

### 2026-07-28 (Pier)
- Shipped Vicky's AI Outcomes **Taxonomy v3** end-to-end. Root cause found: the live
  active prompt was still "v1 — Initial" (old taxonomy), even though the code had v3 -
  so the AI was classifying on the old set. Published v3 as the active `ai_prompts` row
  (migration `016`): `publisher_wrong_category` vs `advertiser_service_mismatch` split +
  `quoted_abandoned`. Also backfilled the missing `advertiser_service_mismatch` row in
  `outcome_weights`.
- Brought every frontend outcome/flag list to v3: disposition dropdown, compliance
  filter (was also missing `caller_callback`/`agent_callback`), `REVIEW_OUTCOMES`/
  `REVIEW_FLAGS`. Dropped the orphan `incentivized_caller` flag.
- Model-test harness: `MODEL_CATALOG` switched to OpenRouter slugs (Opus 4.8, Sonnet 4.6,
  added Gemini 3.5 Flash); added length-stratified **pinned** sampling so all models score
  the identical 100 calls (new `test_call_ids` input on `process.yml`).
- Design decision: compliance = clean-rate metric on the compliance dashboard (per
  publisher/vertical, MK-152), NOT a model-test accuracy score. Model-test scorecard
  stays outcome-only, intentionally.
- Flagged for later: scheduled default `AI_MODEL` `anthropic/claude-sonnet-4-6` is
  hyphenated; OpenRouter uses dotted slugs - verify prod process runs resolve.
- Next: run 3-model / 100-call outcome comparison; Vicky hand-checks + approves the model.
- External sources (Granola/Jira) not pulled this session.

## Week of Aug 3, 2026

### 2026-08-07 (Pier)
- Grill/scoping session that turned into a build. Winning model confirmed as
  `google/gemini-3.5-flash` (via OpenRouter).
- Shipped the Publisher/Advertiser **Scores** tab (MK-153): (publisher|advertiser)
  × vertical, two scores from the *same* comparable set (calls that have both
  `canoe_outcome` and `our_outcome`) — Canoe vs Ours — computed read-time from
  `outcome_weights`. Master (trailing 90d) + selected-window toggle; sortable
  ranked table; WHY drill-down with a what-if (deselect an outcome → both scores
  recompute) and a "view these calls" hand-off.
- Migration `017_scoring_vectors.sql`: `outcome_score_vectors` RPC (per
  entity×vertical outcome-count vectors over the comparable set) + `wrong_category`
  weight (pub -3) for Canoe's pre-v3 label. Also reconciled the CLI migration
  history (001-016 were all applied by hand, so remote history was empty → marked
  applied) so `supabase db push` works cleanly from here; pushed 017.
- Wrote `SCORING_AND_DIGEST_SPEC.md` — full decision log + build order.
- Parked: enrichment go-live / backfill. Full backfill of ~84.4k transcript calls
  ≈ $910 on gemini-3.5-flash vs the ~$100 OpenRouter balance; waiting on a new card
  / direct-Google or Gemini Batch API. So Ours-score + the compliance digest are
  live but sparse until enrichment scales (building for the steady state).
- Shipped the compliance digest + deep-links (same session): the Compliance tab
  now reads URL params (`#view=compliance&account&type&from&to&flagged`) as the
  deep-link target — avoids migrating Call Reporting, which is still on
  `agent_calls_raw` with no flags. `alert.js` rewritten: all AI compliance flags,
  grouped AM→account→flags; window is since-last-digest (+7d bootstrap on first
  send); perf now bidirectional (±30% vol, ±20% rev, ±10pp conv); dropped the
  broken `<40` score filter; per-account deep links via `DASHBOARD_URL` (set as a
  repo variable = the Netlify URL). `alert.yml` cron `1,3,5` → `1,4` (Mon + Thu).
  Migrations `017` (scoring RPC + `wrong_category` weight) and `018` (partial
  index) applied via CLI; migration history reconciled (001-016 marked applied).
  Dry-run of the digest runs clean (skips managers w/ no assignments; 0 sent).
- Next: enrichment go-live (parked on OpenRouter budget / new card). Cleanup:
  duplicate `crBuildQuery` in `index.html` (~lines 2009/2028).
- External sources (Granola/Jira) not pulled (Granola MCP disconnected).

## Week of Aug 10, 2026

### 2026-08-10 (Pier)
Continued from the 8/7 Scores work; large session. What moved:
- **Persistent login**: auth moved to localStorage + refresh-token auto-renewal
  (45-min timer + on-401), so managers sign in once, not per tab/visit.
- **Per-tab URLs**: query-string router (`?tab=…&sub=…`) for all tabs + the
  Compliance sub-tabs; back/forward + bookmarking; digest deep links and the
  Scores "view these calls" hand-off route through it.
- **Compliance digest reworked to compliance-only** (dropped volume/revenue/
  conversion): lists all AI flags, grouped AM→account→flags; window is
  since-last-digest (+7d bootstrap); `alert.yml` cron `1,3,5`→`1,4` (Mon+Thu);
  per-account deep links via `DASHBOARD_URL` repo var. Deep links use `?query`
  (email clients strip `#` fragments). Added preview env hooks (target one
  manager / override recipient / force window). Verified end-to-end by previewing
  a manager's digest to a test inbox.
- **Account manager assignments loaded** from a client list (advertisers +
  publishers → owner), ~94% matched `canoe_calls` names; AM emails set; alerts
  enabled per manager.
- **Agents tab, top stats, and Call Reporting now read `canoe_calls`** (the daily
  auto-synced table), not the manual-upload `agent_calls_raw`.
- **Load-time fix** (~10s+/timeout → ~1-2s): Agents tab loads per-agent totals via
  the `agent_metrics` RPC on boot (GROUP BY ivr_name — a few dozen rows) and
  lazy-loads each agent's publisher/advertiser breakdown via `agent_breakdown`
  only when its drawer opens; compliance's ~15k rows also load lazily on tab open.
  Unregistered-agent check → `get_distinct_ivrs` RPC. (Earlier passes used a
  heavier `agent_rollup` that still timed out — 022 split it into totals + lazy
  breakdown, 023 added a `(ivr_name, created_at)` index so the drawer seeks one
  agent instead of scanning the window.)
- **Removed the manual CSV-upload UI** (markup stored in `legacy/manual-upload.html`;
  JS left defined). New-agent auto-detection paused with it (offered to restore as
  a light banner). Kept "sync ASCND data".
- Migrations `017`–`023` applied via the Supabase CLI; reconciled the CLI migration
  history (001–016 had been applied by hand).
- Parked: enrichment go-live / backfill (OpenRouter budget / new card).
- More still to do (session ongoing).
- External sources (Granola/Jira) not pulled this session.

### 2026-08-10 (Pier) — context reconciliation
- Compiled a `context.md` for this folder from a cross-project pull (Granola last 3 weeks + Outlook + Exec Reporting board). No app/code changes beyond adding that file.

### 2026-08-11 (Pier) — merged Call Reporting + Compliance; Calls/Settings redesign
- **Fixed Call Reporting (was showing zero calls).** Root cause: `crLoad` sent the
  anon publishable key as its bearer token, so RLS (canoe_calls SELECT is
  authenticated-only) silently returned an empty set. Now sends the user JWT like
  `sbFetch`. Also dropped `is_test=eq.false` (excluded NULL-`is_test` rows) and moved
  the verticals dropdown to a `get_distinct_verticals()` loose-index-scan RPC
  (migration `026`) — the old `select distinct` over ~264k rows was timing out (57014).
- **Merged the two call logs into one `Calls` tab** (chosen shape: "everything folded
  in"). Calls keeps CR's server-paginated engine and gains the compliance lens: a
  summary strip (AI-processed / flagged / flag rate / pending), a Flagged-only toggle +
  flag-type filter (server-side jsonb `flags` filters so pagination survives),
  Outcome (Registry + Canoe) / Flags / Reviewed columns, and row-click opens the shared
  review drawer (transcript + mark-reviewed).
- **New `Settings` tab** (repurposed the old Compliance pane) with subtabs Team / Admin /
  Training; **removed the Compliance tab and the standalone LLM-training tab** (its model
  calibration section now lives under Settings → Training).
- **Routing:** `?tab=calls` canonical; legacy `?tab=reporting` and `?tab=compliance…`
  redirect to Calls (digest deep-links land on Calls, pre-filtered). `alert.js`
  deep-link updated to `?tab=calls`. Settings subtabs route at `?tab=settings&sub=`.
- Scores: added a name/vertical search box; drawer got transcript link + copy-id +
  header alignment (earlier in the session).
- Stripped the ~10 dead compliance call-log functions (post-merge cleanup) plus their
  orphaned state vars. Verified the two Calls jsonb flag filters against prod
  (`supabase db query --linked`): `flags <> '[]'` = 101 flagged = `jsonb_array_length>0`
  (exact match); `flags @> '["<flag>"]'` returns correct per-flag counts. Both correct.
- Chose the merge shape ("everything folded in") via a Lavish visual mockup comparison
  of three options rendered in the dashboard's own design system.
- **CSV export on the Calls tab** (toolbar button): exports every row matching the
  active filters, now including the Outcome (Registry + Canoe), Flags, and Reviewed
  columns alongside the operational fields.
- **Self-service password change**: header account menu (email → Change password /
  Sign out). Change password updates via Supabase auth (`PUT /auth/v1/user`) using the
  user's own session — no admin/service key — mirroring the invite/recovery flow.
- External sources (Granola/Jira) not pulled this session.
- Reconciled state: day-to-day registry ownership handed to **James Teasdale** (Aug 3); Pier retains complex/strategic pieces. Winning dispo model = `google/gemini-3.5-flash`. Compliance flags stay separate from scoring; 2-day digest cadence.
- New adjacent workstream noted: **Ring Partner caller-ID / buyer-acceptance strategy** (with David) — "intercept and re-ping" to capture caller ID and re-ping higher-value buyers (BCI pre-ping vs caller-ID-requiring network buyers).
- Jira note: MK-150/MK-153 tracking tickets were **deleted** — no live tickets for this project now.
- _Sources summarized only in `context.md`; nothing sensitive/personal logged._

### 2026-08-11 (Pier) — Gemini 3.6 Flash Batch API for nightly scoring
- **Moved production scoring to Google's native Gemini Batch API** (`gemini-3.6-flash`,
  ~50% cheaper than sync). Batch is async (SLO ≤24h, all-or-nothing), and a GH Actions
  job caps at 6h, so the pipeline is **two-phase**: a nightly `submit` records batch
  jobs and exits; a separate `ingest` polls them and writes results in a later run.
- **`scripts/process.js`:** added native Gemini routing (bare `gemini-*` id → new
  `callGemini`, was wrongly falling through to Anthropic), `runGeminiSubmit` /
  `runGeminiIngest`, gemini_batch_jobs tracking helpers, and env `BATCH_ACTION`
  (submit|ingest), `BACKFILL_DAYS`, `GEMINI_CHUNK` (default 500), `DRY_RUN`. Factored the
  shared result-write (outcome/flag validation + code-decided duplicate_caller &
  geo_mismatch + scores) out of `runBatch` into `buildResultPatch`, reused by both
  batch paths.
- **Correctness hardening beyond the plan:** submit stamps nothing on `canoe_calls`, so
  added an **in-flight guard** (`fetchInFlightCallIds`) to never re-submit calls already
  in an open job (double-cost on overlapping nightly runs / re-dispatched backfill), and
  **paginated `fetchUnprocessed`** so a big backfill isn't silently capped by the server
  row limit.
- **Migration `027_gemini_batch_jobs.sql`:** tracks each job (job_name, model, prompt_id,
  status, call_ids jsonb, timestamps) across runs; RLS = service-role writes / auth
  reads, modeled on `008_alert_log`.
- **Workflows:** new `process-submit.yml` (nightly 03:00 UTC) + `process-ingest.yml`
  (every 6h); removed the Mon/Wed/Fri `schedule` from `process.yml` (kept its
  `workflow_dispatch` — the calibration/A-B UI still dispatches it).
- **Deliberately skipped** the optional frontend model-catalog/pricing entry — the
  calibration catalog uses OpenRouter ids and `process.yml` has no `GEMINI_API_KEY`, so a
  bare native id there would be half-wired. Left as a clean follow-up.
- **Shipped + verified live (2026-08-11).** `GEMINI_API_KEY` set as a repo Actions
  secret (AI Studio key); migration `027` applied to prod; pushed to `main`. Verified
  end-to-end via `workflow_dispatch`: dry-run → real 3-call submit
  (`batches/l6vhz…`, key/billing/model access all good) → ingest wrote 3/3 to
  `canoe_calls`, 0 errors, job marked `completed`. Note: the live API returns
  `BATCH_STATE_*` (not the docs' `JOB_STATE_*`); our substring state checks handle both.
- **Still to add manually:** `GEMINI_API_KEY` line in `scripts/.env` (local runs) and
  `scripts/.env.example` (permission-blocked for me).
- **30-day backfill (~32k calls) in progress.** Quota reality: Tier 1 batch cap for
  3.6 Flash is **3M enqueued tokens** (~2k calls in flight); firing all 63 jobs at once
  429'd. Hardened submit to stop gracefully at the quota + resume (in-flight dedup), 1s
  gap between job creations. Added `MIN_TRANSCRIPT_WORDS` filter — backfill only scores
  calls with a real transcript (≥10 words; drops ~641 fragments, keeps ~32,097). Scope
  matters: 90k calls are unprocessed all-time vs ~33k in the last 30 days, so the backfill
  is pinned to 30 days. Running via a **temporary `backfill-drip.yml`** (hourly:
  ingest→submit, self-throttles under the 3M cap); DELETE that file once the 30-day set
  drains. Steady-state stays on process-submit (nightly) + process-ingest (6h).
- **Bug found during backfill: ingest silently dropped large jobs.** `fetchCallZips`
  built a single `id=in.(…500 ids…)` URL (~10KB) that the server dropped ("fetch
  failed"), so succeeded jobs never wrote results (jobs safely stayed `processing`, no
  data loss). Fixed by chunking the zip lookup ~100 ids at a time. Re-verified: 4×500
  jobs ingested 0 errors; `by_gemini` 3 → 2,003.
- **Backfill cadence fix.** GitHub scheduled crons fire late/unreliably (6h ingest ran
  ~2h late; hourly drip skipped), stalling the backfill. Reworked `backfill-drip.yml` to
  **loop internally** (~5.5h/run, ingest→submit every ~4 min), restarted by a 6h cron —
  keeps the pipeline continuously full instead of depending on cron. Drained ~3k → ~25k.

### 2026-08-12 (Pier) — Calls & Agents dashboard: metrics, timeout fixes, perf rollup
- **Calls-tab compliance metrics fixed.** `callsLoadStats` fetched ≤5,000 rows and
  counted client-side, so the "processed by AI" total capped at 5k and never reflected
  new Gemini calls; also a once-guard blocked refresh. Now uses `Prefer:count=exact`
  (uncapped, refreshes each tab open). Removed the "pending review" metric (irrelevant
  here); strip is now 3-up. Then scoped the strip to the SAME time period + filters as
  the table — extracted a shared `crBuildFilters()` (also collapsed an accidental
  duplicate `crBuildQuery`) and refresh the metrics on every `crLoad`, so the numbers
  describe the filtered view, not all-time. The strip respects date + vertical /
  disposition / publisher / etc., but IGNORES the two flag drill-downs (Flagged-only,
  flag-type) via `crBuildFilters(false)` so flag rate stays a real ratio instead of
  collapsing to 100% when you drill in. All counts are `count=exact` — nothing estimated.
- **Moved the 4 header KPIs (total agents / calls / revenue / margin) into the Agents
  tab** (under the nav, `.agents-stats`), so they only show on Agents instead of the
  global header. **Added a hover breakdown on the Calls "flagged" metric** — count of
  calls per flag type, scoped to the same date + business filters, lazy per-scope, each
  a GIN-indexed containment count.
- **Agents tab initial load: ~5-9s → 44ms** via a per-agent-per-day rollup (migration
  `030`, `agent_metrics_daily`). The tab re-aggregated ~90k raw rows on every load
  (worse under the backfill's stale-visibility-map heap fetches). Rollup is built from
  RAW call fields only (payin/duration/result) — independent of AI processing — so it
  was safe to build + cut over mid-backfill. `agent_metrics()` now sums ~5.8k pre-agg
  daily rows instead of scanning raw; verified byte-identical totals vs the raw query
  before cutover (no frontend change — same RPC signature). Refreshed daily at 01:00 UTC
  via **pg_cron** (`refresh_agent_metrics_daily(45)` re-aggregates a trailing window to
  catch late sync patches). VACUUM turned out unnecessary here — the rollup never scans
  raw, and autovacuum tidies canoe_calls post-backfill.
- **Fixed a 57014 statement timeout on the Calls table** (surfaced when testing a
  month range + Flagged-only). The table query counts ALL calls in range; over ~100k
  rows the jsonb `flags<>'[]'` filter took ~12s vs the authenticated role's 8s timeout.
  Added migration `028` — a **partial index** `canoe_calls (created_at desc) where
  flags <> '[]'` — so flagged queries touch only the few-hundred flagged rows. Count
  dropped 11,761ms → 79ms; counts stay exact. (Applied to prod via linked CLI.) The
  metric strip itself was never the problem — it filters by `ai_processed_at` (indexed,
  ~260ms). No-filter wide-range counts are ~5.7s (under 8s for now) — noted, not fixed.
- **Second 57014, second index.** The flag-TYPE dropdown filters with jsonb containment
  (`flags @> '["outbound_dial"]'`), which 028's partial index can't serve (planner won't
  use a `flags<>'[]'` predicate for `@>`). Migration `029` — GIN index on `flags`
  (`jsonb_path_ops`) → that count went ~12s → 0.4ms. Both jsonb filter paths are now
  indexed (partial for Flagged-only, GIN for flag-type). Applied to prod via linked CLI.
- **Backfill COMPLETE (2026-08-13 ~01:00 UTC).** Full 30-day ≥10-word set scored by
  gemini-3.6-flash (`remaining_30d` = 0, ~33.6k total). Late-stage stall (~5.5h, 16:00→21:50):
  `fetchUnprocessed` started timing out (57014) as unprocessed rows went sparse in the
  window (created_at scan filtered ~100k processed rows). Fixed with migration `031` — a
  partial index on unprocessed+transcribed rows (8s→78ms); the running drip loop then
  drained the rest. **Deleted the temporary `backfill-drip.yml`**; steady state = process-submit
  (nightly) + process-ingest (6h). Migrations applied through `031`.
- **Remaining follow-up:** add `GEMINI_API_KEY` to `scripts/.env` + `scripts/.env.example`
  (env.example was permission-blocked for me).
- External sources (Granola/Jira) not pulled this session.

### 2026-08-13 (Pier) — Vicky's Calls-tab asks
- **Outcome filter on the Calls tab** (Vicky). Added a `cr-outcome-filter` dropdown beside
  flag-type, options populated from the canonical `REVIEW_OUTCOMES` list; adds
  `our_outcome=eq.<x>` via the shared `crBuildFilters()`, so both the table and the top
  metric strip scope to it (e.g. isolate `quoted_abandoned`).
- **Suppress `outbound_dial` on transfer verticals** (Vicky — it was noise in the summary
  emails). Model still emits it; code strips it, same pattern as `geo_mismatch`.
  `isTransferVertical = /transfer/i` (catches all 14 transfer verticals incl. the singular
  "Final Expense Enriched Transfer"). Applied in `buildResultPatch` (+ the sequential
  path); wired vertical through the write paths (`fetchCallZips`→`fetchCallMeta` now also
  fetches `vertical_name`; runBatch `verticalById` map). One-time migration `032` stripped
  it from **99** already-scored transfer calls (now 0). `alert.js` unchanged — it reads
  `flags` straight from the row, so cleaned data drops it from emails automatically.
- **Removed the Verticals + Dispositions filters from the Calls toolbar** (deemed
  useless). Surgical: kept the shared vertical helpers (`loadVerticals`/`buildVerticalOptions`/
  `populateVerticalDropdowns` — Insights still uses them); dropped only the Calls-specific
  dropdowns, the `crVertical*` fns, `crVerticalFilter`, `cr-dispo-filter`, and their
  `crBuildFilters` lines. Table columns unchanged.
- **Minimum-volume gate on the Scores tab.** Publisher/advertiser pairings with fewer
  than **20 scored calls** (`SCORES_MIN_CALLS`) now withhold their score — the row still
  shows with its call count + a muted "low volume" tag (and the expand-detail gets a
  matching note), so you see it accumulating instead of trusting a score off a handful of
  calls. Gate is purely presentational (in `scoresRenderTable`/`scoresRenderDetail`); the
  underlying `n` already came from `outcome_score_vectors`.
- **Alert digest rescheduled to Mon + Thu 16:00 UTC** (was 14:00; CLAUDE.md was also mislabeled Mon/Wed/Fri, fixed). Added `ALERT_ALL_MANAGERS` (preview-only, requires `override_email`) to preview EVERY manager with accounts regardless of the enabled flag. Sent Pier 8 per-AM previews. Note: only Matt Fu currently has alerts enabled; today's real 14:00 digest fired ~55min late at 14:55.
- External sources (Granola/Jira) not pulled this session.

### 2026-08-14 (Pier) — keep Gemini scoring current
- **Diagnosed "lots of yesterday's calls have no outcome."** The nightly pipeline itself
  is healthy (Submit 03:00 → Ingest every 6h, 0 errors), but submit is `created_at.asc`
  (oldest-first) capped at 1000/run. With ~44k June + ~12k July unprocessed rows (history
  synced but never scored) sitting at the front of the queue, each run spent its whole
  budget on **June** and starved the current day — Aug 13 had 1,607 transcribed calls but
  only 11 scored. Recent window was otherwise fine (last-30-days = ~2.3k unprocessed, and
  Aug 6–12 all cleared to <65). Transcript-less calls are already excluded; ~36% of the
  pool is sub-20-word fragments (`MIN_TRANSCRIPT_WORDS` guard exists but is off).
- **Fix (PR #2, merged `a40e94c`):** `process-submit.yml` now defaults `BACKFILL_DAYS=30`
  so `fetchUnprocessed` queries `created_at >= now-30d` and never grabs older-than-window
  history; and runs **3× spaced/day** (03:00 / 11:00 / 19:00 UTC) for up to 3000 calls/day,
  with the every-6h ingest draining each batch before the next submit so only ~1000 is
  ever enqueued at Gemini at once (stays under the current AI Studio batch ceiling).
- **Kicked one manual Submit** (`backfill_days=30`) to start clearing Aug 13 immediately —
  submitted 1000 recent calls (2×500), confirmed it targeted the window not June.
- **Next / follow-ups:** collapse back to one run + larger `BATCH_SIZE` once AI Studio
  expands the batch quota (~2 days out); optionally set `MIN_TRANSCRIPT_WORDS=12` to skip
  fragment calls. External sources (Granola/Jira) not pulled this session.

## Week of Aug 17, 2026

### 2026-08-21 (Pier) — filtered revenue total on the Calls tab
- **Added a 4th summary card "revenue"** to the Calls tab strip (grid 3→4),
  showing `SUM(advertiser_payin)` over exactly the rows matching the current filters.
- **How:** extended `callsLoadStats()` with a third parallel request alongside the two
  existing count queries — scoped via `crBuildFilters(true)` so it matches the TABLE
  (flag drill-downs included), not the AI-processed strip scope. One aggregate request
  returning a single number → no added page latency (piggybacks the existing fast
  count-only pattern). Falls back to "—" (caught) if the request fails, so the strip
  never breaks.
- **Constraint hit:** PostgREST built-in aggregates are **disabled** on the project
  (`PGRST123` confirmed live). Chose to enable aggregates over an RPC (least code, no
  filter-logic duplication, self-correcting as filters evolve; RLS already lets clients
  read+sum these rows so exposure delta is ~nil).
- **Manual step still pending on Pier:** Supabase Dashboard → Project Settings → API →
  enable aggregate functions. Until then the card shows "—".
- Walked the options via a Lavish review artifact (`.lavish/revenue-sum.html`); Pier
  picked the recommended combo (enable aggregates → 4th card).
- **Pushed live to `main`** (Netlify auto-publish). External sources (Granola/Jira) not
  pulled this session.

## Week of Aug 24, 2026

### 2026-08-24 (Pier) — Agent Review workspace (AI IVR optimization loop)
- **New "Review" tab** (`index.html`, between Calls and Scores) — a per-agent review
  surface. Pick an agent → read the calls that ran through it (route, disposition +
  description, single `our_outcome` badge, flags, transcript, recording) → answer four
  required questions (handling / recurring glitches / redundant questions / CVR wording) +
  free notes → save a dated review. Reuses `agent_metrics` (perf strip), `aliasesForAgent`
  (calls gathered across canonical + aliases), `outcomeBadge`/`flagBadges`, and the
  `sync_hl_to_calls` RPC (the "Sync ASCND data" control, now also in the Review header).
- **Repeatable-loop design.** Each review is windowed to "calls since the last logged
  change" so you only grade the current version of the agent. Anchor = latest
  `agent_changes.applied_at` → else last review's `period_end` → else 30d. There is **no
  automatic change signal** (agent script lives in ASCND), so changes are logged manually:
  one-click **＋ Log change**, or the "Changes I'm applying" box on save. Window start is
  always shown + overridable via a date input. Added a **Reviewed** KPI (distinct calls a
  human marked reviewed in-window) + per-call ☑ Mark reviewed / ✎ Note.
- **Migration `033_agent_reviews.sql`** (applied to prod): three small tables —
  `agent_reviews` (append-only history), `call_reviews` (`(call_id, reviewed_by)` PK;
  powers the KPI + per-call note), `agent_changes` (the window anchor). RLS mirrors
  `call_corrections` (authenticated read/insert; call_reviews also update+delete).
- **Deliberately kept lean** after review: cut a health rating, call-tagging taxonomy +
  auto-fill, Registry-vs-Canoe comparison, and per-call "re-run AI" from an earlier draft.
- **`intent` + `ai_agent_phone_number` (migration `034`).** Pier updated ASCND's webhook to
  also send `intent` and `ai_agent_phone_number`. Confirmed via live schema query that
  `hl_call_data` is the ASCND landing table and had neither column. `034` adds both to
  `hl_call_data` (receiving) and `canoe_calls` (master), and extends
  `sync_hl_to_canoe_calls` to carry both through the existing caller-phone + time pairing.
  **Pairing key intentionally unchanged** — `ai_agent_phone_number` is carried through, not
  yet a join key (historical rows lack it; validate vs `called_to` on real data first, then
  optionally harden + auto-learn an `ai_agent_phone_number → ivr_name` map for unpaired
  ASCND calls). Review tab now selects both and shows an `intent` chip on each call.
- **Fixed the Review "Sync ASCND data" button** to call `sync_hl_to_canoe_calls(from_ts,to_ts)`
  (the master-table function `sync.js` uses) instead of the legacy no-arg `sync_hl_to_calls`
  the footer button calls — the legacy one doesn't touch `canoe_calls`. Footer button left
  as-is; discrepancy still worth reconciling separately.
- **Agent attribution note:** agents are identified by Canoe's `ivr_name` (alias-resolved);
  the `agents` registry has no phone/DID column. The agent phone number isn't *needed* for
  attribution — it's a robustness upgrade (tighter pairing + rescuing unpaired ASCND rows).
- Design reviewed with Pier via a Lavish artifact (`.lavish/agent-review.html`) over two
  rounds before build. Migrations `033` + `034` applied to prod; committed + pushed to
  `main` (Netlify auto-publish). `intent` backfill is blocked upstream — `hl_call_data`
  has 0 rows with `intent` (ASCND hasn't populated it yet), so there's nothing to pull.
- **Shipped the Review base to `main`** (rebased onto remote's Calls-tab revenue work;
  `9e602e1`). `intent` backfill blocked upstream — `hl_call_data` has 0 rows with `intent`
  (ASCND hasn't populated it), so nothing to pull until ASCND backfills the landing table.
- **Review status board + AM assignment (migration `035`).** The Review landing view is now
  a status board: Agent | Vertical | Assigned reviewer | Status, with All / Needs review /
  My agents filters (My agents keys off the current user's email in `account_managers`).
  Needs-review = never reviewed OR a change logged after the last review OR not reviewed in
  30 days. One reviewer per agent → new `agent_review_assignments` table (ivr_name PK →
  `account_managers`), inline assign dropdown, RLS mirrors `account_manager_assignments`.
  Board degrades gracefully if `035` isn't applied yet (everything reads Unassigned).
- **Review is now ASCND-only.** Transcript reads `ascnd_transcript` only (was falling back to
  Canoe's `transcription`); the call list filters `ascnd_transcript=not.is.null` so only calls
  with an AI-agent transcript show.
- **Ingestion diagnosis (from the real GHL webhook payload).** `hl_call_data` is fed by a
  GoHighLevel workflow ("Update Supabase with Call Data") writing its `customData` envelope.
  Live: `ai_agent_phone_number` is in the payload+populated but **not mapped** to the column
  (DB has 0); `transcript` isn't in customData at all (the AI transcript is the top-level
  "Voice AI Transcript" — only 257/93k rows have any transcript, 3/3348 recently); `intent`
  is in customData but **empty at source** (ASCND only fills it when the call is passed back
  to Canoe). Fix is in the GHL workflow's Supabase step: map `ai_agent_phone_number`,
  `transcript`←"Voice AI Transcript", `intent`. Backfill of transcript+agent-phone is possible
  from a 30-day CSV/replay; intent can't be backfilled (never stored).
- **Transcript backfill DONE (036 + `scripts/load_ascnd_transcripts.js`).** Found the real
  source: a newer GHL contacts export with a `Voice AI Transcript` column populated on 100%
  of 36,111 rows (the earlier file only had the sparse `Call Transcript`). Loaded to a
  staging table → `hl_call_data.transcript` (join on `contact_id`) → `canoe_calls.ascnd_transcript`
  (nearest phone+time, last 30d). Result: 21,909 of 30,406 AI calls (72%) now have a
  transcript, 16,632 distinct; per-agent distribution matches the export. Caveat: one
  transcript per contact (most recent call), so ~24% of rows repeat a caller's transcript.
- **Webhook transcript fix is LIVE.** Isolating post-export rows (pure webhook): 981/1,157
  (85%) now have a transcript — the GHL `Voice AI Transcript → transcript` mapping was added.
  Still 0 for `intent` (blank at source until passed back to Canoe) and `ai_agent_phone_number`
  (still not mapped in GHL) — those two mappings remain.
- **Review board reviewed/unreviewed signal (037).** New `review_counts(since_ts)` RPC →
  per-agent reviewable (has ASCND transcript) vs reviewed (`call_reviews`) over 30d; board
  shows `reviewed / total · N to go` per agent. Footer "sync ASCND data" button confirmed
  vestigial (calls legacy `sync_hl_to_calls` → old table); Review-header button uses the
  correct `sync_hl_to_canoe_calls`.
- **AM updates + Canoe link (038).** Added `agents.canoe_url` (a per-agent link to the IVR
  in Canoe, to be populated from a CSV Pier provides) and an `agent_updates` append-log. The
  agent drawer now shows an "Open IVR in Canoe ↗" link + an "Account manager updates" box
  where AMs log change requests manually (link is just to fetch the info; they still enter
  updates by hand). RLS mirrors the authenticated read/insert pattern.
- **Next:** apply `037` + `038`; Pier sends the `ivr_name → canoe_url` CSV (I'll load it);
  map `intent`+`ai_agent_phone_number` in GHL; optionally remove the vestigial footer sync
  button. External sources (Granola/Jira) not pulled.
  External sources (Granola/Jira) not pulled.

### 2026-08-25 (Pier) — Scores tab perf: rollup for outcome_score_vectors
- **Scores tab was seconds-slow to load.** Root cause: `outcome_score_vectors()` (017) scanned
  the wide `canoe_calls` table for the comparable set (both `canoe_outcome` + `our_outcome`
  set) over a 90d window and grouped at read time on every load; the 018 partial index was
  keyed on `created_at` but didn't include the projected columns, so Postgres still did a heap
  fetch per matching row (worse under write load). Same problem/fix as the Agents tab (030).
- **Migration `041_scoring_vectors_rollup.sql`** (NOT yet applied to prod): new
  `outcome_score_daily` rollup keyed by (entity_type, entity_name, vertical, source, outcome,
  day) covering both entity types + both sources; `refresh_outcome_score_daily(days_back=120)`
  recompute fn; one-time full populate; `outcome_score_vectors` rewritten to sum the rollup
  (same signature + return shape → no `index.html` change). pg_cron `refresh-outcome-score-rollup`
  daily 01:30 UTC. 120d refresh window covers the 90d master + backfill margin.
- **Next:** apply `041` in the Supabase SQL editor, then reload the Scores tab to confirm
  the speedup. External sources (Granola/Jira) not pulled.

### 2026-08-26 (Pier) — Calls-tab CSV export: add AI summaries + publisher's AM
- Extended `crExportAll()` in `index.html` to add three columns: `publisher_account_manager`,
  `our_summary` (registry summary), and `canoe_summary` (Canoe summary). Summaries were already
  in the Calls query, just not written to the CSV. AM resolved from the live
  `account_manager_assignments` table (publisher-side), with a guard that loads `compAssignments`
  if Settings hasn't already (export works on a fresh reload without opening Settings).
- Also brainstormed (plan only, not built) a "forward to publisher" copy/paste block for the
  supply-manager alert digest (FB Marketplace + Outbound dial calls, per publisher), plus a
  future `mailto:` "Draft in Outlook" button. Plan saved in
  `.claude/plans/misty-chasing-dijkstra.md`. Est. ~1 day for phases 1+2.
- **Next:** verify the CSV export live post-deploy; decide whether to build the alert-digest
  forward block. External sources (Granola/Jira) not pulled.

### 2026-09-08 (Pier) — Review board counter ignored reviews on alias-named agents
- **Symptom:** agents in the Review pane showed calls being ticked off, but the board's
  "Calls to review (30d)" column didn't move (Pest Control, water damage cited).
- **Root cause was a read/write key asymmetry in `index.html`, not the RPC.**
  `loadReviewBoardData()` buckets `review_counts` / assignments / lastReview under
  `resolveIvrName(raw)` (canonical), but `renderReviewBoard()` looked them up under the raw
  `agents.ivr_name`. Any `agents` row whose own `ivr_name` is itself an alias therefore missed
  its own bucket and read "—" / "Never reviewed" permanently. `openReview()` had the mirror
  problem: it built its call query from the unresolved name, so the pane happily listed calls
  the board was counting elsewhere. Ruled out first (both wrong): `review_counts` missing the
  `is_test is not true` filter every other RPC has, and the board's hard-coded 30d window vs
  the pane's adjustable one.
- **Trigger in the data:** Canoe emits the Pest Control IVR with a **double space** after
  "ASCND". `agent_ivr_aliases` folds the single-space variant into the double-space canonical,
  but an `agents` row also existed against the variant, mis-named "Pest Control Compliance"
  (the real compliance agent is a different IVR). That row's 242 calls / 12 reviews were
  counted under "Pest Control" while the board rendered them nowhere.
- **Fixed:** board lookups + `openReview()` now resolve through the alias map.
  **Migration `042_dedupe_pest_control_agent.sql`** (NOT yet applied to prod) drops the
  duplicate `agents` row and folds its reviewer assignment onto the canonical — Pier's call
  that it's one agent, per the alias.
- **Known-unfixed:** water damage was never broken (its name isn't an alias; it read 1/2 all
  along) — only 2 water-damage calls with an ASCND transcript exist in the last 30d, so older
  reviews can't show in a 30d-windowed counter. Making that window follow the pane's date
  picker is still open. `ASCND AI Agent - Pest Control BH Direct - Outgoing` (1 call) has no
  `agents` row and no alias, so it stays invisible.
- **`042` DELIBERATELY DEFERRED (Pier's call, 2026-09-08)** — shipped the frontend fix without
  it. Consequence while it stays unapplied: the board shows TWO "Pest Control Compliance" rows,
  the phantom one duplicating Pest Control's 37 / 475, so eyeballed pest-control totals read
  ~2x. Both rows open the same 475-call pane, and because `assignAgent` writes (and now reads)
  by canonical name, their reviewer dropdowns and review-status cells are wired to the same DB
  row — assigning or reviewing one silently changes the other. Note the frontend fix only ever
  affected this one row: query B found exactly one `agents` row whose own `ivr_name` is an
  alias, so the code change is really hardening and `042` is the actual fix for the symptom.
- **Next:** apply `042` when convenient, then confirm Pest Control reads 37 / 475 with a single
  "Pest Control Compliance" row. External sources (Granola/Jira) not pulled.

### 2026-09-08 (Pier) — Calls tab: per-call outcome score columns (Pub + Adv)
- Added `Pub Score` / `Adv Score` to the Calls tab so scores appear in the table AND ride along
  in the CSV export. No migration needed: the scores were already stamped per call on
  `canoe_calls.publisher_score` / `.advertiser_score` (schema `001`, weights `005`) by
  `process.js` at analysis time — the Calls tab just never selected them.
- Four touch points in `index.html`: `CR_COLUMNS` (both `def:true`, both `sortable:true` since
  they're real column names so the existing `&order=` path works unchanged), the `crBuildQuery`
  select, a `renderCell` case, and the `crExportAll` cols array. Column-picker toggles and
  saved prefs need no change — the picker iterates `CR_COLUMNS`, and `crLoadColPrefs` only
  overrides keys present in the saved blob, so existing users get the new columns visible
  without their prefs being wiped.
- Kept BOTH scores rather than collapsing to one "Score": the weights genuinely differ per side
  (`soliciting` -5/0, `outside_geo` 0/-3), so a single number would have been invented. Renderer
  distinguishes a real `0` (e.g. `other`, `not_interested`) from `null` (not yet AI-processed) —
  0 renders as 0, null as "—", export leaves null empty.
- **Mobile fix required by the wider table:** `.cr-table-wrap` was `overflow:hidden` with
  `width:100%` + `white-space:nowrap` headers and no media query, so on narrow viewports the
  nowrap headers push the table past 100% and the right-hand columns were CLIPPED, not
  scrollable — exactly where the two new columns land. Added `overflow-x:auto` after the
  existing `overflow:hidden` (keeps the border-radius clipped on y, scrolls on x), matching
  the `.rv-board-wrap` pattern already used for the Review board's wide table.
- **Caveat worth a decision:** `process.js` stamps from its OWN hardcoded `OUTCOME_SCORES`
  table (lines 67-96) and never reads `outcome_weights` — the "fallback when the table is
  unavailable" comment is misleading, it's the only path. The Scores tab, by contrast, applies
  live `outcome_weights` read-time (`017`, by design: "no per-call score stamping"). So if
  anyone has edited weights in the Settings admin UI, the new export columns will disagree with
  the Scores tab until `recalculate_call_scores()` is run (wired to a button at
  `index.html:3958`). Hardcoded values currently match the `005` seed.
- **Next:** confirm live weights still match the `005` seed; if not, run
  `recalculate_call_scores()` before anyone trusts the exported scores, and consider having
  `process.js` read `outcome_weights` at startup. External sources (Granola/Jira) not pulled.

## Week of Oct 5, 2026

### 2026-10-09 (Pier)
- **MK-175 (Calls tab filters):** added an outcome-group filter (Positive / Neutral / Negative x
  Advertiser / Publisher, derived from live `outcome_weights` score sign) and a vertical
  multi-select to the Calls toolbar. Both flow through `crBuildFilters`, so the table, summary
  strip, revenue, flag breakdown and CSV export all respect them. Deep links accept
  `outcomeGroup` and `vertical` params. Picking a single outcome clears the group and vice versa.
- **Performance finding:** exact `count(*)` over a 90-day window already took ~7.5s (cap is 8s),
  and either new filter pushed it to a 57014 timeout; page fetches were always fast (~15ms).
  Fix: migration `043` adds `(our_outcome, created_at) INCLUDE (vertical_name)` and
  `(vertical_name, created_at) INCLUDE (our_outcome)`. Counts now run ~15-75ms warm, 2-5s on a
  cold first touch, all under the cap. Also changed `crLoad` to render rows first and fill in the
  exact total in the background (`crLoadTotal`), so the table no longer waits on the count.
- Confirmed live `outcome_weights` matches the `005` seed (closes the earlier drift question).
- Applied `043` to production by hand via the Supabase CLI. Brief write lock on `canoe_calls`.
- **Next:** browser check (all six groups, multi-vertical, deep link, ~375px), then PR. Still
  open: `process.js` hardcoded `OUTCOME_SCORES`. External sources (Wispr/Jira) not pulled.

## Week of Oct 12, 2026

### 2026-10-15 (Pier) - MK-183 step 1: Review-board AM/SM filters, objective, notes (data layer)
- **Ticket (Hot, target Fri Oct 23):** filter the Review board by Account Manager -> Advertisers
  -> IVRs or Supply Manager -> Publishers -> IVRs, plus a per-agent IVR objective and a notes
  log (Lydia's comment). Decided: extend the Review board (no new tab), any logged-in user can
  edit the objective, notes are an append-only log reusing `agent_updates` (038, live, 0 rows,
  UI removed in a113a62).
- **No new role needed:** "Supply Manager" = a manager with publisher assignments in
  `account_manager_assignments`; "Account Manager" = advertiser assignments.
- **Coverage gap (blocker for usefulness, not for build):** of accounts active on IVRs in the
  last 30d, 69/154 publishers and 15/98 advertisers have no manager assigned. Team needs to
  fill these in via Settings -> Accounts -> Unassigned before launch.
- **Perf:** raw 30d ivr -> counterparty group-by on `canoe_calls` took ~11.3s (55k heap
  fetches), over the 8s cap. Wrote `044_agent_counterparties_and_objective.sql`: daily
  `agent_counterparty_daily` rollup (~17k rows for 45d) + `agent_counterparties(since_ts)` RPC
  + pg_cron `refresh-agent-counterparty-rollup` 01:15 UTC, and `agents.objective`. Board read
  measured at ~10ms against a session-only temp copy. **Applied to prod 2026-10-15** via the
  Supabase CLI (~18s): 16,806 rollup rows (Aug 31 to Oct 15), RPC ~13ms, cron job scheduled.
- Objective needs no RPC: `agents` already has an authenticated update policy (002).
- Context: Oct 9 Q3 review with Andre touched a registry performance drop tied to
  compliance/blacklisting (details in Wispr). Jira: MK-183 only.
- **Review board (step 2, per Pier's feedback):** "View by" Account Manager / Supply Manager
  -> manager -> multi-select advertisers/publishers (searchable popover, IVR counts), plus the
  reviewer filter. Filters are staged and take effect on **Apply** (like Calls-tab Load calls);
  **Refresh** reloads board data. All / Needs review / My agents stay instant. Defaults to my own
  accounts on first load. Dropped the "N / M reviewed" progress (Pier: not useful) - column is
  now plain "AI calls (30d)". Status column replaced by "Last reviewed" (date of the latest
  submitted review, any reviewer; "—" if never). Needs review filter + sort unchanged.
- **Review workspace rework (step 3):** objective card at the top (inline edit, PATCH on
  `agents`, guarded with return=representation); calls + KPIs follow the board scope with a
  "Show all calls" toggle; one Notes log (`agent_updates`, "what changed and why"); review form
  slimmed to 4 option questions + #1 change + optional details, collapsible, open by default only
  when due, and no longer wipes on save; Review history lists all reviewers' saved reviews (old
  per-question notes still render). Removed the localStorage-only "Clear all notes" and the
  Reviewed KPI tile. Objective also shows read-only in the Agents drawer.
- **Browser-verified (desktop + 375px, live Supabase):** board scope + multi-select + search +
  Apply/Refresh; Lydia (adv) and Mike Polz (pub) each scope to 23 rows (22 agents + the known
  Pest Control duplicate row - `042` still unapplied); Caius scopes to 0, correct (his 5 IVRs
  are passthrough/unregistered, incl. an unaliased "Electrician Compliance ... - outgoing"
  IVR). Workspace: scope carried (Pest Control 67 calls / 10 advs scoped vs 500 / 17 all),
  objective save, note add, review save + empty-review guard + history all write and render;
  labelled test rows deleted afterwards. Fixed during check: objective text collided with the
  global `.empty` class (huge card on mobile), Refresh tap target, long scope line truncated.
- **Pre-existing mobile issue (not from this change):** every page scrolled sideways at 375px
  (~527px wide). Cause was the nav tabs, the header row/email pill and the login card - not
  `#comp-drawer` as first suspected. Fixed separately in PR #5 (`fix/mobile-horizontal-overflow`).
- **Shipped as PR #4** (`feat/mk-183-review-filters`, commit 8eca9b1); `044` already on prod.
- **Live 2026-10-15:** PR #4 (97d1c48) and PR #5 (373c716) squash-merged to `main`; Netlify
  production confirmed serving both, and the live site is 375px wide at 375px.
- **Applied `042` to prod 2026-10-15** (Pest Control duplicate). Inspected first: the variant
  "Pest Control Compliance" row's qualifying/disqualify were an exact copy of the real
  `...Pest Control Compliance - Outgoing` agent and its 2 IVR targets were short-name copies of
  the canonical's, so nothing was lost. Now one row each for Pest Control / Pest Control
  Compliance / Pest Control D2M; one-space variant still aliased to the canonical; canonical's
  reviewer assignment kept. Lydia / Mike Polz boards should now read 22 (was 23 incl. the
  duplicate) - verified in the DB, not re-checked in the browser.
- **Next:** alias the "Electrician Compliance ... - outgoing" IVR; team to assign the unassigned accounts. Not done:
  call-list filters (Pier didn't pick them).

### 2026-10-15 (Pier) - Agents view: instant load + instant drawer (branch `perf/agents-view-load`)
- **Root cause of "slow" was mostly failure, not query time.** (1) Boot fired data requests with
  the stored token while the auth boot refreshed it in parallel; an expired token got
  `401 JWT expired`, nothing retried, and the Agents grid sat on "No agents match." / 0s until a
  manual reload (reproduced on the live site). (2) `toggleAgent` set `openAgent` then called
  `applyFilters()`, which reset it to null, so the post-load re-render never fired: a first-time
  drawer stuck on "Loading…" (Pier's screenshot) until closed and reopened.
- **Fixes:** `sbFetch` waits for a due/in-flight token refresh and retries once on 401;
  `refreshSession` is single-flight (overlapping refreshes spent the same refresh token twice,
  which can log you out). `applyFilters(keepOpen)` for the drawer. Breakdown failures now show
  "Couldn't load this breakdown" + Retry instead of an endless "Loading…".
- **Speed:** migration `045` (applied to prod) adds sent/paid/revenue to
  `agent_counterparty_daily`, backfills from 2026-05-31 (56,948 rows, ~48s), and adds
  `agent_breakdown_all(from_ts, to_ts)` (~55ms for every agent). The frontend prefetches it with
  the card metrics, so a drawer opens in ~18ms with no request. Verified identical to the raw
  query for all agents over 90 days (2,501 rows, 0 diffs). Freshness date now fetched in
  parallel with metrics.
- **Measured locally against live Supabase:** all data in ~0.4s after the HTML; with an expired
  token ~1.2s (one refresh, then data) instead of never.
- **Mobile (drawer, pre-existing):** breakdown tables pushed past the drawer edge (`1fr` grid
  min-content) and the 7-stat strip made the page 494px wide at 375px. Now `minmax(0,1fr)`,
  tables scroll sideways in place, stats wrap 3-up; page is 375px. Desktop unchanged.
- **Next:** commit + PR + deploy (awaiting Pier). Possible follow-up: cache the last Agents data
  in localStorage for an instant first paint. Wispr/Jira not re-pulled this round.

### 2026-10-16 (Pier) - MK-179 / MK-184 / MK-186 (branch `feat/mk-179-184-186-call-flags`)
- Ranked the 9 open MK tickets by complexity; Pier picked the three easiest. (MK-183 closed by
  Pier; unassigned accounts + unlinked Electrician IVR: Pier said ignore.)
- **MK-179 (notes not saving):** corrections WERE saved to `call_corrections` (27 notes / 22 calls,
  incl. Mike's 4 on Sep 21-22) but never read back. Call drawer now shows "Saved notes" (newest
  first, author, time, outcome/flag changes) and refreshes after a save. Note: a correction still
  doesn't change the call's own outcome/flags (pre-existing; possible separate ticket).
- **MK-184 (quoted abandoned):** Pier chose filter + badge over a stored flag, so flagged totals,
  "Flagged only" and digests are unaffected. `quoted_abandoned` added to the Calls flag-type filter
  (maps to `our_outcome`), purple badge in Calls table / call drawer / Review rows. Combines with the
  vertical multi-select (MK-175). Verified: Oct 9-15 = 175 calls (59 Auto Insurance (Insured)), = DB.
- **MK-186 (coached calls):** new `coached_call` compliance flag. Migration `046` inserts prompt
  v4 (= v3 + a coached_call definition; outcome prompt identical) INACTIVE. `process.js` VALID_FLAGS
  + fallback prompt, `alert.js` digest (Pier: include), Calls filter / correction buttons / flag
  breakdown / model-test review flags. Plan: test v4 on a fixed 100-call sample (50 insurance
  quoted_abandoned, 25 other insurance, 25 non-insurance; test mode -> model_test_results only),
  review, then activate v4 for new calls (no re-score of history).
- **Mobile:** the call drawer was a fixed 540px, so on phones its left ~165px was off-screen; now
  `min(540px, 100vw)`. Desktop unchanged.
- **MK-186 test results (gemini-3.6-flash native, test mode, nothing written to canoe_calls):**
  random 100 (50 insurance quoted_abandoned / 25 other insurance / 25 non-insurance) -> 0
  coached_call; targeted 40 transcripts matching coaching-like phrases -> 1 flagged (caller asks
  "what am I supposed to tell them"), the other 39 were benign uses ("they told me it would cost",
  referrals, hold messages) and correctly not flagged. v3 re-run baseline on the same 100: outcomes
  match production 84/100 vs v4 85/100, flags 99/100 both -> v4 changes nothing else; the ~15%
  outcome drift is model re-run variance. Flag is conservative; recall unproven without known
  coached examples. OpenRouter key in GH secrets returns 401 "User not found" (Settings model
  testing via OpenRouter is broken); `process.yml` now passes GEMINI_API_KEY so tests use native
  Gemini. Test ids: ed986d27 (v4 random), 66f31e56 (v4 targeted), d1e7a4d1 (v3 baseline).
- **Next:** PR + merge (process.js/alert.js must be on main first), then activate prompt v4.
- **Changes after Pier's 2026-10-16 meeting with Vicky (Wispr: "AI Registry and SaaS Direction"):**
  - MK-184 reversed to a REAL flag (meeting decision: "quoted abandon is added as a compliance flag
    while also staying an outcome"). `process.js` `addOutcomeFlags` adds `quoted_abandoned` when the
    outcome is quoted_abandoned (batch + sync paths); badge/filter workaround removed; flag breakdown
    includes it. NOT in the AM digest (Pier). Backfill = migration `047` (2,457 calls), to run right
    after merge. Kept separate from coached_call (Pier).
  - MK-186: v4 prompt now also names incentives ("I was told I'd get an Amazon card") - migration
    `048` (applied; v4 still inactive) + fallback prompt. Re-test on 40 incentive-phrase calls:
    1 flagged (reward-card mailer caller), 1 similar reward-card caller missed, 38 correctly not
    flagged (card payments, insurer rewards programs, IVR "if anyone promised you a gift card"
    disclaimers). Conservative; Vicky's framing: judge publishers by flag-rate outliers, not per call.
  - MK-183 follow-up ("we don't need assignments"): Review board loses the Assigned reviewer column,
    reviewer filter and "My agents". `agent_review_assignments` data left in place, unused.
  - Later / separate ticket: publisher coached-flag-rate vs average outlier view (Vicky's idea).
  - Also from the meeting: MK-177 naming conventions is next priority; MK-180 is Pier's; Pier to get
    Vicky Cowork + Claude Code access.

## Week of Nov 9, 2026

### 2026-11-09 (Pier) - Calls to Review empty since the DST change: webhook time-zone bug (branch `fm/ivr-calls-review`)
- **Symptom:** Review tab showed no AI calls newer than 2026-11-03. Frontend/API healthy (all board +
  pane requests 200, list query ~0.1-0.4s); the calls simply had no `ascnd_transcript`.
- **Cause - our own edge function `hl-call-webhook`:** GHL sends `call_timestamp` as US-Pacific wall
  time with no offset; the function picked PDT vs PST by asking `Intl` about **America/Vancouver**.
  tzdata 2026 makes Vancouver permanent UTC-7 (BC dropped the fall-back), so once the Edge runtime
  picked up that tzdata (~2026-11-03 04:00 UTC; function itself last deployed 2026-08-25) every
  post-fall-back call was converted with -7 instead of -8 and stored 1h early.
  `sync_hl_to_canoe_calls` pairs on +/-7s, so it paired 0 calls (sync Pass 3 "Enriched 0" every
  night since 11-04). Median offset -1s through 11-02, +3599s from 11-03.
- **Fix 1 - function:** source (never committed before) added verbatim as v4, then `America/Vancouver`
  -> `America/Los_Angeles`. Deno regression test `supabase/functions/hl-call-webhook/test/` pins the
  2026 tzdata behaviour; fails on v4 (09:00 PST stored as 16:00Z), passes with the fix. **Deployed
  by Pier 2026-11-09 ~19:58 UTC (v5)**; first webhook after it stamped correctly (received 19:59:38,
  call 19:58:26). GHL needs no change.
- **Fix 2 - migration `049` (repairs rows already stored skewed, 11-03 -> function deploy):** pairing
  accepts a gap within 7s of 0 or +/-1h, preferring exact-time matches, plus a backfill from 11-03.
  Dry run: existing pairs unchanged (0 of 1,877 picks differ); 679 of 854 skewed calls pair (624 with
  transcript). Regression test `supabase/tests/049_ascnd_pairing_test.sql` (read-only, run after
  049); also verified in a local PGlite Postgres. **Applied by Pier in the SQL editor
  2026-11-09 ~20:00 UTC** (the agent's live apply was blocked by its permission gate). Backfill
  result: ASCND calls since 11-03 with a transcript 12 -> 636; `review_counts` 30d reviewable
  3,523 -> 4,144; newest reviewable call 11-03 03:31 -> 11-08 22:21 (later calls pair on the next
  nightly sync).
- External sources (Wispr/Jira) not pulled this session (reconciled earlier today).

### 2026-11-09 (Pier) - Renamed IVRs reconnected, score tiers, outliers-first digest (branch `fm/ivr-features-ship`)
- **Renamed IVRs (migration `050`, not yet applied):** Canoe's Oct 7 rename (`_<DID>` suffix) left every
  agent at 0 calls since mid-October. 050 aliases all 35 renamed names (28 by stripping the suffix,
  Multi-Category (GLS) by Canoe `ivr_id`, 4 to newly registered agents) and registers 6 new agents
  (home service compliance, Check For Transfers + marketplace, Pest Control BH Direct, Insurance
  (auto+home), Wildlife Removal Saved Listing, Medicare - Aragon). Read-only dry run: 7,194 calls since
  Oct 7 resolve to agents afterwards. Self-healing: `heal_renamed_ivr_aliases()` learns `ivr_id` ->
  agent and aliases future renames nightly (pg_cron 00:45 UTC). New IVRs still need registering by hand.
- **Score tiers (Scores tab):** Defect, Conv-adj and Tier columns. Thresholds re-tuned from the live
  90d quartiles because the old Tier 1 bar fit 1 of 559 publisher pairings; now 31/125/168/235.
- **Digest:** outliers first (flag rate z >= 3 vs vertical baseline, 3+ calls), the rest one line each.
- Next: apply 050 in the SQL editor; Vicky to confirm tier bars and the new agents' vertical/routing.
- External sources (Wispr/Jira) not pulled this session.

## Week of Nov 9, 2026

### 2026-11-12 (Pier) - Insights + Calls loading fix (branch `fm/ivr-insights`)
- **Insights:** a month-vs-month run paged raw `canoe_calls` with deep OFFSETs. Each page
  re-reads every row before it, so the 44k/37k pages hit the 8s signed-in statement timeout
  (57014) and the whole analysis failed. A page at offset 100k takes 28.8s. It now fetches one
  UTC day at a time (`order=id`, 3 days in parallel). The worst page is ~1-2s.
- **Calls:** "Has recording" filtered on `recording_url`, which sync never fills (NULL on every
  row since May). The query walked the whole range looking for 25 matches and timed out on
  ranges of 2+ weeks. It now filters on `recording_id` (9.5s -> 1ms). The Recording column's
  Listen link still reads `recording_url`, so it shows a dash for every row. Not changed here.
- Shared class, separate triggers: both hit the 8s timeout on raw `canoe_calls`. The Calls
  background counts also failed once while an Insights run was loading at the same time.
- Regression test: `tests/insights-calls-load.test.js`. No migration or Supabase setting change.
- External sources (Wispr/Jira) not pulled this session.

### 2026-11-12 (Pier) - Page fixes from the Nov 9 bug bash + speed review (branch `fm/ivr-pagefix`)
- **Calls:** paging/export sorted by a non-unique column repeated and dropped rows (319 of 13,273
  for Nov 2-8 by Publisher); every sort now ends `id.asc`, and Pub/Adv Score sort unscored calls
  last. The date range is the viewer's local days (was UTC, ~7 h off). Search is a server-side
  filter (it only searched the 25 loaded rows). Export no longer sticks on "Exporting…".
- **Calls speed:** total, strip and per-flag hover breakdown come from 2 aggregate requests
  instead of 4-20 count scans. The hover tooltip was clipped by the strip and never showed; fixed.
- **Settings > Admin:** AI Prompts list loads (call counts are planner estimates filled in after;
  it used to download ~120k rows and fail with a 500). Weights button says "about N calls" or
  "count unavailable", never "0 calls". Admin sections no longer wait on the accounts list.
- **Scores:** names with an apostrophe expand again. Weights + vectors load in parallel.
- **Insights:** vertical filter quotes values, so "Auto Insurance (Insured)" etc. match.
- **Hardening:** Calls/Settings requests use `sbFetch`'s token refresh; `esc()`/`jsStr()` escape
  quotes; DB text in Agents/Calls/drawer/Insights is escaped; stored URLs must be http(s).
- **Boot:** landing on a non-Agents tab no longer loads Agents metrics/breakdowns/verticals.
- **Pending migrations (need approval, not applied):** `054` (Scores per-pairing RPC + work_mem /
  bitmap plan, ~0.35 s vs 8.7-14 s, ~0.6 MB vs 2.8 MB), `055` (accounts list via index skip scan).
  The page works before and after 054 (falls back to the old RPC).
- Tests: `tests/page-fixes.test.js`. External sources (Wispr/Jira) not pulled this session.

### 2026-11-12 (Pier) - Insights still timed out after #12 (branch `fm/ivr-insights2`)
- **Cause:** per-day paging was not enough. At 18:30Z the first page of 2026-09-04 and
  2026-10-02 took 8.5s/8.7s and hit the 8s timeout; later pages of the same day took 0.1-0.4s.
  Offset doesn't matter (`order=id` sorts the whole day every page). What matters is the first
  touch of a day's ~3-5k heap pages on this 1 GB instance: 1-1.6s alone, 2-4.2s with 6 in
  flight (measured), up to 8.7s in the real run. One failed page failed the whole run.
- **Live aggregate ruled out:** one month as a server-side GROUP BY took 17.8s (39k heap fetches).
- **Fix:** migration `051_insights_rollup.sql`. `insights_daily` (day x vertical x agent x
  publisher x advertiser, ~700 rows/day) holds settled days (older than yesterday, since
  sync re-pulls 2 days and runs ~03:00-05:00Z). `insights_period()` sums it and reads only
  the newest days live (~1s), as one jsonb array. pg_cron `refresh-insights-rollup` at 07:30Z,
  45-day window (~15s). Rollback: `supabase/rollbacks/051_insights_rollup_down.sql`.
- **Page:** Insights makes one RPC per period. Until 051 is applied it falls back to the
  per-day fetch, and both paths retry 57014 (3 tries, backoff).
- Tests: `tests/insights-calls-load.test.js` (replays the 18:30 failure) and
  `supabase/tests/051_insights_rollup_test.sql` (passes locally in PGlite, as does the rollback).
- Noticed, not changed: the 01:00-01:30Z rollup crons (agents/counterparty/scores) run
  before the sync actually lands (~03:00-05:00Z), so their newest day stays partial a night.
- Next: captain OK, then apply 051 in the SQL editor + run its test; then remove the fallback.
- External sources (Wispr/Jira) not pulled this session.

### 2026-11-12 (Pier) - Data fixes: rollups, digest window, dry run, recordings, sync catch-up (branch `fm/ivr-datafix`)
- **Rollups (migration `052`):** yesterday was ~90% missing from Agents/Scores/Review
  (Nov 11: 28 of 539 calls) because the 01:00-01:30Z refreshes ran before the sync landed
  (02:40-04:50Z). And every refresh dropped its boundary day's first ~hour for good: 3,086 calls
  short in `agent_metrics_daily`, 1,166 in `agent_counterparty_daily`. 052 uses one
  UTC-midnight cutoff, adds a refresh queue that sync and ingest fill and pg_cron drains every
  10 min (refreshes take 20-90s, past the API's 8s timeout), moves the nightly safety net to
  06:45-07:05Z, and adds `sync_state`. `053` rebuilds the lost days once. Both tested in PGlite.
- **Digest:** windowed on `ai_processed_at` instead of `created_at` (Nov 9 send: 225 of 529 flagged
  calls were scored after the send and never reported). Scoring writes are now write-once so a call
  is reported exactly once. `DRY_RUN` no longer writes `alert_log`, so it can't block real digests.
- **Recordings:** sync stopped upserting null over `recording_type`/`recording_url`. Canoe's
  recording URL field is unverified (no Canoe key/docs here): Pass 2 now logs the recordings/get
  field names. Calls tab Listen falls back to the ASCND AI-agent recording.
- **Sync/scheduling:** Canoe calls back off exponentially; a failed Pass 1 no longer skips Pass 2/3
  (run still fails); the next run catches up from the last full sync. Submit chains off the sync;
  ingest every 2h; crons off the top of the hour; concurrency groups.
- Not changed: Canoe `service_mismatch` weight (needs a decision).
- **Applied to prod (captain's standing OK), each tested:** `051` (+ its test; 133,913 rows),
  `052` (+ its test), `053` (rollups now match `canoe_calls` on every day: +3,633 calls
  in `agent_metrics_daily` incl. Nov 11-12, +1,091 calls in `outcome_score_daily`), `054` (pairings totals =
  vectors), `055` (same 354 names). Signed-in timings: Insights month-vs-month ~0.6s warm / 4.9s
  cold, Scores 90d 0.15s, Admin accounts 0.30s.
- External sources (Wispr/Jira) not pulled this session.

### 2026-11-12 (Pier) - Bug + UI bundle from the Nov 12 audit (branch `fm/ivr-bundle`)
- **Review:** un-marking "Reviewed" no longer deletes the reviewer's note. Migration `059` adds
  `call_reviews.reviewed` (un-mark = `reviewed=false`, row and note kept; `review_counts` counts
  `reviewed` rows only, based on the faster definition live on prod, which was never committed).
  A colleague's review shows as theirs and can't be flipped off. Rows show the AI outcome +
  summary; Mark reviewed is a button. Date label no longer a day early; recording links http(s) only.
- **Insights:** renamed IVRs group under their agent; rows in other sections expand after a sort.
- **Settings/Scores weights:** a failed weights load can't save zeros over every outcome (Execute
  off, error shown), Execute sends only edited outcomes, Scores no longer caches a failed load and
  picks up saved weights. A transient managers-load error no longer hides Admin/Training.
- **Calls:** Load more / Export use the loaded table's filters; Recording/Disposition/Reason off by
  default (Flags fits at 1440); column choices saved per browser; correction "Saved" only when the
  call was marked reviewed (Reviewed column updates). Digest "View flagged calls" link now carries
  the exact account, scored window and flag set (`scripts/alert.js` + page), so it shows exactly the
  calls the email counted; old links still work. Scores detail has a "View all calls" hand-off.
- **Stale replies dropped:** Agents range race (and a failed load shows "No data", not 0/Inactive),
  Scores Publisher/Advertiser toggle, call drawer transcript, Review board refresh over a review.
- **Copy:** Calls revenue card says it follows the table filters; Nemotron labels fixed; digest's
  "normal range" heading; model compare prices gemini-3.6-flash + NVIDIA ("price n/a" if unknown).
- Tests: `tests/audit-bundle.test.js` (26; 25 fail on the old code, 1 keeps old digest links working), migration 059
  tested in PGlite (+ rollback) and applied to prod (recorded there as `058_call_reviews_reviewed_flag`,
  renumbered after a collision), its test run there (rolled back, no rows left).
  Checked at 1440/375 on a local stub harness; the captain's Chrome was not connected, so no signed-in check.
- Next: merge, then a signed-in look at Review (un-mark keeps note) and a digest link.
- External sources (Wispr/Jira) not pulled this session.

### 2026-11-13 (Pier) - AI agent performance scoring goes live (branch `fm/ivr-agent-scoring`)
- **Why:** scoring only ever read the buyer leg (`transcription`); the AI agent's own side
  (`ascnd_transcript`) was graded on 0% of calls, and ~70% of agent calls (no Canoe transcript) got
  no score at all.
- **Scorer:** `scripts/agent_eval.js`, separate from `process.js` (writes only `agent_call_evals`,
  never `our_outcome`/scores/flags). Approved agent-v1.1 prompt on Gemini 3.6 Flash batch, low
  thinking, token usage (incl. thinking) logged per job. Verdict decided in code; calls with no
  caller line are `no_conversation` with no model call (462 of 3,605 in 30 days). Agents with no
  registered rules are not judged on rules. Runs as an extra step in `process-submit.yml` /
  `process-ingest.yml` (500 calls per submit, 30-day window, newest first); own job table
  `agent_eval_jobs` so the call scorer's ingest can never pick up an agent job.
- **Migration `056`** (applied to prod, captain's standing OK; test passes in prod + PGlite,
  rollback `supabase/rollbacks/056_agent_call_evals_down.sql`): `agent_call_evals`,
  `agent_eval_jobs`, `call_reviews.eval_disagree`, `agent_eval_pending()`, `agent_eval_metrics()`.
- **UI:** Review rows show verdict/decision/finding chips + the AI summary and fix; filters (Needs a
  look, Over-rejects, Over-transfers, Caller drop-offs, Not scored); AI KPI strip; rule checklist,
  evidence and "AI got this wrong" in the expanded row; AI tallies beside the review form; Issues
  (30d) on the board. Agents: quality line on cards, quality strip + latest fixes in the drawer,
  Defect rate sort.
- Verified: code verdicts match all 22 model replies in the design test; tests
  `tests/agent-eval.test.js`, `tests/agent-quality-page.test.js`; UI checked locally at desktop and
  390px with fixture data.
- **Not done here:** a live Gemini dry run of the 24 design calls and the 30-day backfill (dispatching
  the workflow from the unmerged branch was blocked). After merge the scheduled submit backfills
  ~500 calls per run, or dispatch `process-submit.yml` with `target=agent` for a same-day backfill.
- Draft rules for the 9 rule-less live agents are with the captain for review (not in `agents`).
- External sources (Wispr/Jira) not pulled this session.

### 2026-11-13 (Pier) - New AI IVRs are detected after each sync (branch `fm/ivr-newivr`)
- **Why:** a brand-new AI IVR was silent (audit I6 / UI3): its calls matched no agent, so they
  counted nowhere until someone registered it by hand. Renames already self-healed (050), but that
  job ran at 00:45 UTC, before the sync lands (N18).
- **Detect + register:** migration `060` adds `check_new_ivrs()`. It heals renames first, then
  registers every other `ASCND%` IVR seen in the last 7 days as an agent with status `needs_setup`,
  its first-seen date and call count (one name per Canoe ivr_id). Its calls count from the first
  one. `sync.js` runs it at the end of every sync; the nightly pg_cron job moved from 00:45 to
  07:15 UTC and runs the same check as a safety net. `new_ivr_detections` (service-role only)
  remembers each IVR, so it is registered and emailed once, ever.
- **Rule:** an AI agent IVR = name starts with `ASCND` (same rule as the heal job and the ASCND
  pairing). All registered agents and every IVR with an ASCND transcript in the last 30 days match
  it; none of the ~130 other Canoe IVRs had one.
- **Alert:** "New IVRs" banner on the Agents tab with a setup form (name, vertical, routing,
  screening rules, disqualify, notes; live or internal/test). Setup agents are off the Review
  board's All / Needs review counts until set up. `alert.js ALERT_MODE=new_ivrs` (a new step in
  `sync.yml`) sends one email per new IVR through the GHL webhook to the admins who get the digest,
  linking to `?tab=agents&setup=<IVR>`.
- **Applied to prod:** `060` plus its first run over 30 days registered 2 IVRs, each with 1 call
  (`hvac - Incoming`, `incoming - multicategory GLS`). Their emails go out on the first sync after
  merge. Test `supabase/tests/060_new_ivr_detection_test.sql` passed on prod (rolled back); the
  rollback script was not run on prod (the connector wanted a manual Accept for its DROPs).
- **Left alone:** `ASCND AI Agent - Dentist - Aspen - Outgoing` (~31k calls Sep 3 - Oct 5, never
  registered, no calls since). `select check_new_ivrs(60);` would register it.
- Tests: `tests/new-ivr.test.js` (15). UI checked locally against live data at 1440/375; no
  signed-in check (the change is not on the live site yet).

### 2026-11-13 (Pier) - Inactive agents + Settings > Team rebuild (branch `fm/ivr-inactive-team`)
- **Inactive agents:** an agent with no call in 30 days (aliases resolved) now leaves the Agents grid and the
  Review board's All / Needs review counts and sits in a collapsed "Inactive (no calls in 30 days)" section
  with its last call date. Its next call moves it back. Source: new `agent_last_call_days()` RPC over the
  `agent_metrics_daily` rollup (migration `057`). Prod data today: 14 agents inactive, 3 with no calls ever.
- **Settings > Team rebuilt:** one card per manager with the accounts assigned in Admin > Assignments,
  flagged calls on them in the last 7 days (linking to the Calls tab), and digest on/off. New
  `team_overview(since_ts)` RPC (`057`) replaces the 5,000-row sample grouped by a never-filled column.
- **Applied to prod (standing OK):** `057`, after its test passed in a rolled-back transaction.
- Signed-in Chrome was not connected: UI checked at 1440px and 375px on a local harness with synthetic data.
- External sources (Wispr/Jira) not pulled this session.

### 2026-11-13 (Pier) - Missing ASCND transcripts and Canoe recordings (branch `fm/ivr-rec-tx`)
- **Transcripts, cause:** 1,247 of 4,847 ASCND calls (30d) had no `ascnd_transcript`. Webhook
  deliveries were all 200. 417 had their transcript in `hl_call_data` already: ASCND stamps a call
  8-120s after Canoe does, and pairing only allowed +/-7s. 331 arrived with an empty transcript,
  494 never arrived (446 repeat calls minutes apart from a caller ASCND has one record for, 48
  callers it has none for; 339 lasted 5s or less), 5 other. ASCND also re-sends the caller's
  previous transcript on 48 of 361 repeat calls, so its webhook likely fires before the new
  transcript is on the GHL contact (empty 9% on first calls, 17% on repeats).
- **Fix (migration `058`, applied):** pairing accepts ASCND up to 120s behind (also on top of the
  1h DST skew), ranked after exact matches; one hl row pairs one call (mutual best); fills only
  (never nulls a stored value); re-pairs calls with a disposition but no transcript. 31-day
  backfill: missing 1,247 -> 829 (418 recovered). Previous values kept in
  `ascnd_pairing_backfill_058` for the rollback. Test passed on prod and in PGlite (with the 049
  test, and failing on 049 as it should). Nightly Pass 3 runs the new rule.
- **Not fixable from here:** the project has no GHL API access (transcripts came from a CSV
  export). Per-call fetch needs a GHL Private Integration token with `voice-ai-dashboard.readonly`
  (Voice AI "List Call Logs"). A Wait step before the webhook action in the GHL workflow should
  stop new empty/stale transcripts.
- **Recordings:** Canoe's `recordings/get` returns `provider_recording_url` (Twilio, plays without
  auth). Sync Pass 2b stores it in `recording_url` (id + recording_url upserts). Calls Listen
  prefers it, then the ASCND recording; "Has recording" now means "has a Listen link"; Review shows
  both buttons when both exist. Backfill (branch sync dispatch): 62,231 calls linked; Canoe only
  has links from 2026-09-10 23:57 UTC on (98-100% since Sep 11, none before).
- **Older pairing (side effect of that backfill):** May 31 - Oct 12 ASCND calls missing a
  transcript 71,360 -> 55,190 (fills only; not in the 058 rollback record; partly 036's
  contact-level transcripts). 5 summer chunks timed out at 8s and were re-run in 1-day calls.
- Side requests: n8n "Dispo: Error handler" now sends one grouped digest at 8 AM + 3 PM ET instead
  of per-failure emails (live, previous version restorable); UI suggestions mockup page for review.
- External sources (Wispr/Jira) not pulled this session.

### 2026-11-13 (Pier) - DB re-measure and free canoe_calls upkeep (branch `fm/ivr-db-measure`)
- Re-measured after 051-055: production saw 0 errors and a 2.3 s worst request after the Nov 12
  fixes (11 timeouts and 2.5-13 s requests before). Every tab's main query is under ~2 s idle.
  What remains: the 1.5 GB DB does not stay cached on Micro (1 GB), and the shared CPU makes the
  same cached query 27 ms or 2.9 s. Pro plan's $10 compute credit covers Micro; Small is +$5/month,
  same project/URL/keys. Captain approved Small; resize is a dashboard step (no CLI/MCP tool).
- Migration `061` (not yet applied to prod): daily autovacuum + fillfactor 90 on `canoe_calls`
  (last autovacuum Oct 30, 44k dead rows, 75% all-visible), drops 5 unused indexes (~36 MB), and
  adds `upsert_canoe_calls` so sync Pass 1 skips rows whose Canoe fields did not change
  (`synced_at` now means "last changed"). After applying, run `vacuum (analyze) public.canoe_calls`
  off-peak. Rollback + SQL test in `supabase/rollbacks` / `supabase/tests`; function test passed
  on prod in a rolled-back transaction.
- Next: apply 061, vacuum, resize to Small, then re-time the tabs.
- External sources (Wispr/Jira) not pulled this session.

### 2026-11-13 (Pier) - Site-wide UI cleanup and a new look (branch `fm/ivr-newivr`, second PR)
- **Why:** the captain flagged "AI slop" across the site. Two independent audits (design review + the
  impeccable detector) found 54 issues; the captain approved all of them on a Lavish board.
- **Shell:** the hero heading, tagline, freshness pill and "Data window" footer are gone; freshness
  is one plain line in the logo bar. No em dashes in visible copy (an empty value is a muted "-"),
  no glyphs used as icons, one close button, one segmented control + one toggle pill, raw
  snake_case replaced by readable labels everywhere, numbers in DM Mono, nothing under 11px.
- **Agents:** cards show only exceptions (no "Live", routing type or "No test call" on every card);
  details open right under the clicked card's row; test-call add/edit moved into the details.
- **Insights:** opens on the last 7 days vs the 7 before; "movers" instead of "flagged"; pp unit.
- **Calls:** every filter applies on change ("Load calls" removed); one Outcome select; separate
  Outcome and Canoe columns. **Review:** one summary line and at most 2 chips per call row, real
  toggle buttons. **Scores:** the window is labelled as the Agents range. Errors everywhere are a
  coral message with Retry instead of raw JSON. **Settings:** "Save and rescore", plain Training
  labels, "Label calls". Dead CSV-upload code removed.
- **New look (captain's pick from a side-by-side):** DM Sans 600 for headings and agent names
  (Instrument Serif dropped) on a white page; grays retuned so the lightest text is 5.3:1.
  Project CLAUDE.md design-system line updated to match.
- Detector findings 46 -> 1 (11px tile labels, intentional). Tests 108 -> 151, all passing.
- Repo: invited a new collaborator with write access (pending acceptance).
- External sources (Wispr/Jira) not pulled this session.

### 2026-11-13 (Pier) - New IVRs banner is admin-only (branch `fm/ivr-newivr-admin`)
- Captain decision: only admins see the New IVRs banner, its setup form, and the Review board's
  "N new IVRs waiting for setup" note with its button. Non-admins see none of it; new agents stay
  out of Needs review for everyone. The card's "New · needs setup" chip is unchanged.
- Uses the existing `window.isAdmin` (from `account_managers.is_admin`). Nothing renders until it
  resolves to true, so a non-admin never sees the banner flash in. Signed out it isn't read (the
  managers list reads as empty there and would cache "not an admin"); every sign-in re-reads it.
  A non-admin following a `?setup=` link just lands on the agent's card.
- UI only: database-level enforcement belongs to the parked security lockdown.
- Tests: 3 new in `tests/new-ivr.test.js`; 155/155 pass.
- External sources (Wispr/Jira) not pulled this session.

### 2026-11-13 (Pier) - Compliance flag severity, Option A (branch `fm/ivr-newivr-flags`)
- **Why:** geo_mismatch is ~42% of flags, so "Flagged only", the flag rate and the digest buried
  outbound dials and coached calls (audit item 10). Captain picked Option A for the tiers.
- **Tiers:** High = outbound_dial, facebook_marketplace, coached_call, suspicious_call; Medium =
  duplicate_caller, wrong_business, angry_caller; Info = geo_mismatch, quoted_abandoned. One map in
  `index.html` and the same one in `scripts/alert.js` (a test checks they match).
- **Calls:** flag badges colored by tier (high coral, medium amber, info gray), most severe first;
  suspicious_call now shows as a high badge. New "High severity only" toggle. The strip shows
  "N high severity" under "flagged". The flag breakdown opens on click, tap or Enter (it was
  hover-only) and is grouped High / Medium / Info. Review rows show the most severe flag collapsed.
- **Digest:** within Outliers and Other accounts, accounts with more high-severity calls come first,
  then the higher flag rate; each account's flags list high severity first.
- Tests: `tests/flag-severity.test.js` (7); 159/159 pass.
- External sources (Wispr/Jira) not pulled this session.

### 2026-11-13 (Pier) - New-IVR emails go to a fixed list (branch `fm/ivr-newivr-recips`)
- Lydia started getting "New AI IVR needs setup" emails because she is an admin. They now go to
  `NEW_IVR_RECIPIENTS` at the top of `scripts/alert.js` (Pier, Luke, James), not every admin with
  the digest on. No digest/alert-settings row needed; admin flags and digests unchanged.
- `emailed_to` still holds account_managers ids (email for a listed address with no manager row),
  so IVRs already sent are not re-sent. No migration.
- Tests: `tests/new-ivr.test.js` updated + 2 new; 164/164 pass.
- External sources (Wispr/Jira) not pulled this session.

### 2026-11-13 (Pier) - Publisher campaigns + buyer targets come from the calls (branch `fm/ivr-auto-targets`)
- The Agents details' "Publisher campaign IVRs" and "Buyer targets" were hand-entered in May and
  never updated (new IVRs got none). Migration 062 derives both per agent from the last 30 days of
  `canoe_calls` (aliases resolved) into `agent_targets`; `sync.js` rebuilds it right after
  `check_new_ivrs` (~150 ms), plus a 07:20 UTC pg_cron safety net. New IVRs get lists from their first calls.
- Publisher campaigns = publisher + `api_campaign_name`; buyer targets = advertiser + `campaign_name`
  with the main vertical. Both sorted by calls, top 25 stored, totals shown.
- The hand-entered columns are kept, renamed `*_manual`. Drawer tables fixed: header/cell alignment, no empty
  columns, Calls column, footer total, fine at 375px.
- Tested in local PGlite (migration, test, rollback, re-apply); real-agent check via read-only SELECTs.
  Not applied to prod yet (firstmate applies after merge). Tests: 170/170 pass.
- External sources (Wispr/Jira) not pulled this session.

### 2026-11-13 (Pier) - Security lockdown, migration 063 (branch `fm/ivr-security`)
- Bug bash items 1-3. Inventoried every database consumer first (code, 7 days of API and
  function logs, n8n): the page (publishable key + session), the scripts and the
  hl-call-webhook (service role), pg_cron (postgres), and `reports_ro` (direct login, external).
  Nothing needs access without a login.
- **063:** anon gets no table, sequence or function access in public; RLS on for the two import
  tables; anon/"allow all" policies dropped; default privileges stop re-granting anon.
  `public.is_admin()` gates writes on account_managers, assignments, alert settings, ai_prompts,
  outcome_weights, agents and agent_review_assignments. Signed-in users update only
  `canoe_calls.compliance_reviewed`; no signed-in writes on hl_call_data/agent_calls_raw;
  rollup/pairing RPCs are service-only; `recalculate_call_scores` refuses non-admins.
- **Page:** a signed-out boot no longer reads agents (it relied on anon access); every sign-in
  loads them. Add/Remove manager, account assignment and the IVR objective Edit are admin-only.
- Removed the unused `admin-users` edge function source (deployed as `quick-responder`, 0 calls in
  7 days); deleting the deployed copy is a dashboard step.
- Tested in local PGlite rebuilt from prod's catalog (test fails before, passes after; rollback
  restores the catalog exactly). `scripts/check_anon_access.js` is the after-apply proof.
  Page deployed first, then 063 applied to prod (Nov 13, 20:46 UTC, captain approved). On prod:
  the 063 SQL test passes (its reports_ro step became a catalog check: postgres can't SET ROLE
  to reports_ro there) and `check_anon_access.js` is all PASS, sign-ups off.
- External sources (Wispr/Jira) not pulled this session.

### 2026-11-13 (Pier) - MK-176 Dashboard, PR 1 of 4: data layer, migration 064 (branch `fm/ivr-mk176`)
- Building MK-176 ("Dashboard Enhancements - visualizations") now, using the board round 2
  definitions (Q1-Q8). Plan: data layer, then the overview tab, then outcomes/CPA/quality, then
  flag/outcome trendlines, one PR each.
- **064:** two new daily rollups next to `insights_daily`: `caller_daily` (one row per caller per
  day and filter keys, caller stored as a hash, for unique calls) and `outcome_daily` (calls,
  billable calls, revenue per AI outcome; unscored = ''). Read-only, signed-in query functions
  encode the definitions: `dashboard_summary`, `_outcomes`, `_quality`, `_trend`, `_cpa`.
  Nightly refresh at 07:45 UTC; the Gemini ingest also queues it through 052's queue because
  outcomes land late. History is built by the queue right after apply, not inside the migration.
- `check_anon_access.js` now covers the new tables and RPCs.
- Tested in local PGlite (test fails before, passes after, re-runnable, rollback restores the
  catalog exactly, mutated expectations fail). Not applied to prod yet (firstmate applies after merge).
- External sources (Wispr/Jira) not pulled this session.

### 2026-11-13 (Pier) - MK-176 Dashboard, PR 2 of 4: overview tab (branch `fm/ivr-mk176`)
- 064 applied to prod (captain approved). The first refresh ran through the queue in ~24s
  (outcome_daily 163k rows, caller_daily 441k, May 31 - Nov 11, 138 MB). For Nov 7-13 all five
  functions matched raw `canoe_calls` exactly (calls, unique, billable, revenue, cost, scored,
  qualified, conversions). Warm timings 0.1-0.3s at 90 days; the first cold summary call took 2.6s.
- `check_anon_access.js` probed RPCs with HEAD, which PostgREST answers 200 with arguments
  without running the function (false FAILs). It now uses GET: every check passes, anon gets 401.
- New **Dashboard** tab (Insights unchanged), loaded on first open, one `dashboard_summary` call:
  - 7d/30d/90d presets (complete UTC days) or a custom range.
  - Searchable vertical, publisher and advertiser multi-selects.
  - Calls Breakdown card (total, unique, with payout) and Calls Payout card (revenue, $/call,
    $/paid call, publisher cost, margin), with share and change vs the previous period.
  - "Export N calls" writes the Calls CSV for the same days and filters (the CSV writer is now
    shared with the Calls tab).
- Checked at 1440 and 375 px on a local preview with synthetic data. Tests: 186/186 pass.
- External sources (Wispr/Jira) not pulled this session.

### 2026-11-13 (Pier) - MK-176: one page on Mountain days, migration 065 (branch `fm/ivr-mk176`)
- PR 30 (Dashboard tab) merged on the captain's go. Captain's decisions:
  - fold the Dashboard into the Calls page (one filter bar for the charts and the call list);
  - the whole page uses Mountain Time days;
  - the quality gauge shows qualified leads as a % of AI-scored calls (the basis the Scores tier cutoffs were tuned on), with the all-calls rate under it.
- **065 (data, ships first):**
  - `caller_daily` and `outcome_daily` are re-keyed on America/Denver days (`dashboard_tz()`).
  - `outcome_daily` gains publisher payout, so `dashboard_summary` no longer reads the UTC `insights_daily` (Insights is unchanged).
  - New `flag_daily` holds the exact flag set per AI-scored call plus suspicious_call. It backs `dashboard_flags`, which serves the Calls strip without raw scans, and `dashboard_flag_trend` for PR C.
  - The rebuild runs inline (~30 s).
- Tested in local PGlite:
  - the test fails before the migration and passes after;
  - the migration is re-runnable;
  - the rollback restores the post-064 catalog exactly, and the 064 test passes again after it;
  - mutations (the `flags` name clash, UTC instead of Mountain) fail.
- Not applied to prod yet.
- External sources (Wispr/Jira) not pulled this session.

### 2026-11-13 (Pier) - MK-176: one Calls page with the overview on top (branch `fm/ivr-mk176`)
- 065 merged (https://github.com/piermadsen-blcalls/BLCallsAIAgentRegistry/pull/31) and applied on the captain's go.
  - All 16 function bodies match the repo by md5.
  - Rollups rebuilt on Mountain days (May 30 to Nov 11).
  - The Mountain week Nov 7-13 matches raw `canoe_calls` on every figure.
  - The anon check passes.
- **The Dashboard tab folds into Calls.** One filter bar (7d/30d/90d or custom Mountain days, plus vertical, publisher and advertiser pickers) scopes the overview and the call list below it. `?tab=dashboard` links land on Calls.
- **Overview cards** (one rollup RPC each, loaded on first open):
  - Calls Breakdown and Calls Payout.
  - **Call Outcomes:** Qualified Lead first, then each outcome as % of AI-scored calls, with +/− signs from the advertiser weights. Clicking a row filters the list.
  - **Call Quality:** a gauge on the Scores tier cutoffs per vertical (pending Vicky); qualified leads as % of AI-scored calls, with the all-calls rate shown under it.
  - **Call Quality Trend:** daily and 7-day lines with Tier 1 and Tier 3 reference lines, a hover/keyboard crosshair, and a table of daily values.
  - **CPA:** appointment + sale, or plus quoted interested; by publisher or by Scores tier; a group = publishers picked in the filter bar.
- **The list** now uses Mountain days, exact publisher/advertiser picks, and excludes test calls.
  - Its stat strip and total come from the rollups unless a list-only filter is on.
  - Old digest links keep their substring account match.
  - The Calls date picker, the text publisher/advertiser inputs and the Calls vertical picker are gone.
- Checked at 1440 and 375 px on the synthetic preview. Fixed along the way:
  - a 10px overflow at 375 caused by the new outcome-group label;
  - the gauge needle covering a cutoff label;
  - outcome signs rendering before the weights loaded.
- Tests: 190/190. The N6 export test now really exercises the export: since PR 30 it had been passing vacuously.
- External sources (Wispr/Jira) not pulled this session.

### 2026-11-13 (Pier) - MK-176: trend picker, collapsible overview (branch `fm/ivr-mk176`)
- PR 32 (one Calls page) merged and live.
  - The GitHub Pages copy (the repo homepage) serves it.
  - Signed out: login screen, no Dashboard tab, no dashboard requests (only the pre-existing logo freshness 401).
- **Trend picker** (MK-176 Phase 3). The trend card follows qualified leads (default, with the tier lines), a positive/negative outcome group, one outcome, any flag, high severity, or one flag including suspicious calls, all under the filter bar. It uses the live `dashboard_trend` / `dashboard_flag_trend`; no migration.
  - The axis steps are round (2.5 / 5 / 7.5 / 10%), with finer steps for small rates.
- **Captain's ask:** the top section is titled "Overview" and the list "Call list".
  - One button collapses the overview, remembered per browser; the filter bar stays.
  - While collapsed the cards don't load; opening loads what changed.
- Checked at 1440 and 375 px on the synthetic preview. Tests: 192/192.
- External sources (Wispr/Jira) not pulled this session.

## Week of Nov 16, 2026

### 2026-11-17 (Pier) - Claude connector for the call data (branch `fm/ivr-calls-mcp`)
- **What:** registry users can add the registry to their own Claude as a custom connector and ask about the calls in plain English, or save a question as a report and re-run it later. The registry is where they connect, see or disconnect it, and manage their reports.
- **Server:** new edge function `mcp`, a remote MCP server (Streamable HTTP, stateless). Tools:
  - describe_data, search_calls, get_call, aggregate_calls, list_values, run_sql;
  - list/run/create/update/delete reports.
- **Auth:** Supabase Auth's OAuth 2.1 server. Claude signs the user in with their registry login on a new consent card at `/oauth/consent`. That card only approves Claude's own callbacks (claude.ai / claude.com, or local for Claude Code).
  - Every query runs as that user through PostgREST. The function holds no service key.
- **066 (security, needs the captain's go):** one read door, `mcp_run_sql`:
  - a live-session check;
  - SELECT/WITH only, with system functions blocked;
  - runs as the new NOLOGIN role `mcp_reader` in a read-only sub-transaction that is always rolled back;
  - reads only the `mcp` views; 1000-row cap; the 8 s timeout;
  - logs every query to `mcp_query_log`.
- **067:** `mcp_saved_reports` (owner-only RLS) and its list/save/delete functions.
- **068:** a covering index so 90-day aggregates are index-only. Measured on prod: 6.7 s from the heap vs 0.41 s index-only.
- **Page:** new Claude tab (connector URL and steps, connected apps with Disconnect and last use, saved reports with rename/delete, recent queries) and the consent card. Checked at 1440 and 375 px on a synthetic preview.
- **Tested:**
  - PGlite: the tests fail before the migrations and pass after; re-runnable; rollbacks restore the catalog exactly; 5 mutations are caught; the generated SQL reads the new index index-only.
  - Deno: 23 tests. Page: 202/202.
  - End to end: the real function code and real Claude, against two weeks of pseudonymized real calls. The answers matched prod exactly.
- **Not applied or deployed:** waiting on the captain (066 grants and role, the OAuth server switch, the deploy).
- External sources (Wispr/Jira) not pulled this session.

### 2026-11-20 (Pier) - CLAUDE.md: stack statement + related systems (branch `fm/registry-claudemd`)
- Added a short "Stack (keep it this way)" section and a "Related systems and projects" section (Canoe/RingPartner, ASCND, Supabase, Netlify URL, Jira MK) to `CLAUDE.md`.
- Fixed stale facts: `agent_eval.js` job, `supabase/rollbacks` + `supabase/tests`, real test commands (`node --test`, `deno test`, SQL asserts), GitHub Pages noted as non-canonical.
- Docs only, no code changes. External sources (Wispr/Jira) not pulled this session.

### 2026-11-20 (Pier) - Claude connector switch-on: 066 fixed before applying (branch `fm/registry-connector`)
- **The captain approved switching the connector on.** The GitHub Pages copy is off (CLAUDE.md hosting line corrected); the Netlify consent card is the one in use.
- **The merged 066 failed on prod:** `permission denied for schema mcp_private`. The transaction rolled back; prod was checked afterwards and nothing was left.
  - **Cause:** on Supabase, `postgres` is not a superuser. A function's new owner needs CREATE on its schema, and `mcp_reader` had none on `mcp_private`.
  - The PGlite tests ran as a superuser, which skips that check.
- **Fix (066 was never applied anywhere, so it is corrected in place):**
  - `mcp_reader` gets CREATE on `mcp_private` only for the owner change, revoked right after.
  - The self-check now aborts if `mcp_reader` can create objects in any schema; the 066 test asserts the same.
- **Tested:**
  - On a PGlite stand-in where `postgres` is not a superuser, as on prod:
    - the merged 066 fails with the prod error;
    - the fixed 066 passes its test, re-runs cleanly, and 067 and its test pass;
    - both rollbacks restore the catalog, and re-applying works;
    - leaving out the revoke makes the self-check abort.
  - **Prod dry run:** the corrected 066 ran to the end inside a transaction that cannot commit (owner `mcp_reader`, CREATE revoked). Nothing remained afterwards.
  - Node 202/202, Deno 23/23, `deno lint` clean.
- **Not applied yet:** the captain approves the merge first. Then: 066-068 for real, the SQL and anon checks, the OAuth server settings, the `mcp` deploy, and the end-to-end check.
- External sources (Wispr/Jira) not pulled this session.

### 2026-11-20 (Pier) - No secrets in the browser: admin edge function (branch `fm/registry-admin-edge`)
- **What:** Settings no longer asks for the Supabase service-role key (Dashboard Users) or a GitHub PAT (model calibration, A/B test runner). Those boxes are gone; admins just see the user list.
- **Server:** new edge function `admin`. It checks `public.is_admin()` with the caller's own session (401 signed out/expired, 403 non-admin) and holds the service key and a GitHub dispatch token server-side.
  - Actions: list users, invite, remove; dispatch `process.yml` (only its declared inputs, on `main`).
  - Upstream status and messages come back unchanged, so the page shows the same results.
- **No fallback to the paste-key path:** deploy the function and set its token before merging, so there is no gap.
- **Tested:** Deno 25 (allow/deny per action, input checks). Page 206/206. Settings flows checked in a browser against a stubbed function.
- **Deployed** after the captain set `GITHUB_DISPATCH_TOKEN`; live gate checks (401s, preflight, prod `is_admin()`) are in the PR. The real 200/403 need a signed-in check.
- External sources (Wispr/Jira) not pulled this session.

### 2026-11-20 (Pier) - MK-195 Suspicious tab (branch `fm/registry-suspicious-tab`)
- **What:** new read-only **Suspicious** tab, a coached-caller triage queue built from Luke's mock: Repeat callers, Same script, Odd timing. Every row opens to Listen → Read → Decide; Decide = Agree / Disagree / Unknown, one verdict per person per phone number, shared with the team, removable by its owner. Hide decided (on by default) with a toggle.
- **Migration `069`:** `coached_verdicts` (RLS: team reads, own writes), read RPCs `suspicious_repeat_callers` / `suspicious_conversions` / `suspicious_similar_transcripts`, `script_matches` + `refresh_script_matches()`. The 07:45 UTC `refresh-dashboard-rollup` job now calls a procedure that commits the dashboard refresh, then runs the matching in its own transaction (a matching failure or timeout cannot undo the dashboard). No new cron job.
- **Calibration finding (read-only on prod):** raw pg_trgm similarity at the ticket's 55% matched ~9.5k pairs/week in Dentist alone, all buyer IVR greetings. Shipped: drop lines repeated word-for-word in 3+ calls (recordings), then 3-word-sequence overlap; same 55% / same vertical / 40 words. Result: 65 pairs/week across all verticals, ~8 s. Calls the AI flagged `coached_call` did not resemble each other, so expect a short Same-script queue.
- **Window:** 7/14/30 days. 90 days took 7.3 s for repeat callers (8 s limit); needs an index if wanted.
- **Tested:** SQL test + rollback + re-run in PGlite, plus the nightly procedure's failure isolation; node 214/214; browser check in the signed-in registry (desktop + 390 px) with a temporary shim for the unapplied RPCs.
- **PR review (Luke, same branch):** Same script now sorts highest match first, with an agent pick and a 0-100% match slider (starts at 55%); Odd timing is long conversions only (the booked-fast list is gone), with a call-length slider (2-60 min, starts at 10) and an agent pick, longest first. 069 edited in place (still unapplied): `suspicious_conversions(from_ts, to_ts, min_secs, max_rows)` replaces the fast/long split and returns `ivr_name`; `suspicious_similar_transcripts` returns `a_ivr_name` / `b_ivr_name`; `refresh_script_matches` keeps pairs from 30% (was 55%) so the slider has range. Each list's agent `<select>` lists the agents on its rows (aliases resolved, display names). SQL test updated; node tests rewritten for the new lists (not run here: no node on this machine).
- **Not applied:** 069 adds RLS and grants (captain's call). Follow-up: feed verdicts into training examples / MK-186.
- External sources (Wispr/Jira) not pulled this session.

### 2026-11-23 (Luke) - MK-195 Suspicious tab: node suite and 069 SQL test run locally (branch `fm/registry-suspicious-tab`)
- **Why:** the 2026-11-20 review commit said its node tests were not run (no node on that machine). Node is installed now, so both suites were run here, off prod.
- **Node:** `node --test tests/` 215/215, `tests/suspicious-tab.test.js` included.
- **069 in PGlite (off prod):** a throwaway harness (not committed: the repo stays package-free) stands in for Supabase's roles, `auth.jwt()` / `auth.uid()`, a `cron.job` table + `cron.schedule()`, and the tables that predate the numbered migrations (`agents`, `account_managers`, `hl_call_data`, ...), then applies 001-068 before 069 (68 of 69 apply; 066's self-check trips on PGlite's `pg_temp_0` schema, a PGlite quirk, not a repo problem). Results: the 069 test fails before the migration (no `coached_verdicts`) and passes after it; 069 re-runs cleanly and the test passes again; the rollback leaves the catalog (tables, functions, policies, the cron job) exactly as before 069; re-apply + test pass.
- **No code changes were needed.** 069 is still not applied to prod (captain's call on the RLS and grants).

### 2026-11-23 (Luke) - MK-196 Suspicious tab v2: odd timing by agent, 30-day margin, Same script removed (branch `fm/mk196-suspicious-v2`)
- **Why:** MK-195's first use asked for three changes (Jira MK-196). The ticket's two "check first" items were run read-only on prod before anything was built (Luke ran the SELECTs in the SQL editor and exported CSVs; no sign-in or key in the session):
  - **A. Buyer connection = `result = 'connected'`.** 20 recent calls checked against their recordings/transcripts: 20/20 right (10 connected: 8 reached a live person, 2 the buyer's IVR; 10 `duplicate`: error messages or hold queue, none reached anyone). `connect_duration > 0` was wrong on all 10 duplicates and disagrees with `result` on ~3,600 calls a month. Only connected and duplicate calls ever have a recording; ~1,087 connected calls a month have no duration (1 s recording), so "typical" also requires `duration > 0`.
  - **B. Revenue and payout = `advertiser_payin` / `publisher_payout`,** per call, non-null on all 52,344 calls of the last 30 days (zero when unpaid); 11,453 have both > 0 (35% of connected). 30-day sums: $439,581.60 in, $281,462.38 out.
- **Migration `070`** (not applied; on top of 069):
  - `suspicious_odd_timing(from_ts, to_ts, min_pct, max_rows)` replaces `suspicious_conversions` (dropped): every connected call with a duration, each against the typical call for its agent (median of the agent's connected calls over the trailing 30 days, agent = canonical IVR via `agent_ivr_aliases`); under 20 such calls, or no IVR name, the vertical's median. Returns `pct_above`, `typical_secs`, `typical_n`, `typical_from` ('agent' | 'vertical'); highest % first; `min_pct` is the page's slider.
  - `suspicious_repeat_callers` gains `payin_30d` / `payout_30d` / `margin_30d` (every non-test call from the number, any format, in `to_ts - 30 days .. to_ts`) and loses `conversions` (the "N became an appointment or sale" count was not accurate).
  - Same script out: the 07:45 UTC `refresh-dashboard-rollup` job is back on 064's `refresh_dashboard_daily(45)`; `refresh_dashboard_nightly`, `refresh_script_matches`, `suspicious_similar_transcripts` and `script_matches` are dropped. `coached_verdicts` untouched (verdicts with `source = 'script'` stay valid).
- **Page:** the Suspicious tab keeps Repeat callers and Odd timing (Same script sub-tab, tile, slider and code gone). Odd timing lists every connected call, highest "% over typical" first, with a 0-300% "% over typical" slider (starts at 50%) in place of the 2-60 min one and the Agent pick kept; each row and its "Why it's here" say the agent's typical and what it rests on. Repeat caller rows show `$N margin / 30d` before they are opened (negative in coral; the tooltip and the why give the in/out amounts). The "became an appointment or sale" tag is gone.
- **Tests:** node 215/215 (`tests/suspicious-tab.test.js` rewritten; `security-lockdown.test.js` now subtracts tables a later migration drops). `scripts/check_anon_access.js` lists the 070 RPCs. `supabase/tests/070_suspicious_tab_v2_test.sql` + `rollbacks/070_suspicious_tab_v2_down.sql`, run in a throwaway PGlite harness (0.2.17; 0.3.4 crashes on Node 26, not committed): the 070 test fails before 070 and passes after; 070 re-runs cleanly; the rollback restores the 069 catalog exactly and the 069 test passes again; re-apply + test pass. 069's SQL test describes the pre-070 state and does not pass once 070 is applied.
- **Not checked:** the page in a signed-in browser (no sign-in in this session); the node tests render the tab from fixtures. Apply 070 before merging the page, or the Odd timing list and repeat callers 404.

### 2026-11-27 (Luke) - MK-199 Suspicious tab v3: transcript keywords, Odd timing removed, Decided lists, Blocked in Canoe, coached caller stats, CSV export (branch `fm/mk199-suspicious-v3`)
- **Why:** daily use of MK-196 showed six gaps (Jira MK-199; the attached mock.html is the spec). 070 was confirmed applied on prod before this was built (the SQL editor lists `suspicious_odd_timing` alone).
- **Migration `071`** (not applied; on top of 070):
  - `canoe_blocks` (caller key, blocked_by, blocked_at): one "Blocked in Canoe" tick per caller for the whole team; RLS lets any signed-in user tick (as themselves) or untick; `canoe_block_set` / `canoe_block_clear`. A record only: ticking blocks nothing in Canoe.
  - `coached_verdicts.source` accepts `'keywords'` and `'decided'` as well as the 069 values.
  - `canoe_calls_caller_key_idx` on `suspicious_caller_key(called_from)` (non-test calls) so a caller's calls can be read across all time. Plain `CREATE INDEX` (holds a share lock while it builds); run that statement alone with `CONCURRENTLY` instead if the lock matters.
  - `suspicious_transcript_search(from_ts, to_ts, keywords[], agent_key, max_rows)`: connected calls in the window whose transcript `ILIKE`s every keyword (`% _ \` escaped), optional canonical-agent filter, newest first, with a one-line snippet around the first keyword and no transcript. Plain matching, not AI. Not measured on prod yet: if 30 days is slow, the smallest fix is a pg_trgm GIN index on `transcription` (say so in the PR before changing behaviour).
  - `suspicious_decided_callers(p_verdict)`: every caller anyone gave that verdict, whatever the window, with all its call ids, every verdict (who, what, when), the tick, and the 30-day pieces of the "why it's here" sentence (connected calls, ZIPs, verticals, publishers; money over every call), the 070 rules.
  - `suspicious_coached_calls(max_rows)`: one row per non-test call, all time, of every caller marked Agree; no transcript or recording link. Feeds the stats and the export.
  - `suspicious_odd_timing` dropped (the sub-tab is replaced); its verdicts stay.
- **Page:** three sub-tabs: Repeat callers, Transcript keywords (keyword boxes joined with AND, +/× to add and remove, Agent pick, Search/Clear; results are call rows with the words marked in the snippet and in the transcript once opened; Hide decided applies) and Coached caller stats (By vertical / By publisher cards: distinct coached callers and their connected calls in the Window, most callers first, bars). Odd timing, its slider, agent pick, tile and RPC call are gone; "callers awaiting a verdict" counts repeat callers only. Beside Hide decided: `Decided:` Coached call (coral) and Unknown (amber) with caller counts; each opens a list in place of the queue (every decided caller, all synced calls 25 at a time with a "Show the next N" button, who decided what and when, the Canoe tick as a chip and in step 3, the why sentence on coached callers); the same button again or Back to the queue returns. Every step 3 has the "Blocked in Canoe?" box (unticked by default, saved for the team, shows who ticked it and when); a ticked caller's closed row carries a "✓ Blocked in Canoe" chip. Export CSV on the Coached call list: built in the browser from the decided rows and the coached calls, one row per call, columns per the ticket (caller as its digits key, why it's here as plain text, verdicts, blocked yes/no + by whom + when, 30-day pay-in/payout/margin, call id, local date and time, agent, vertical, publisher, advertiser, ZIP, length, outcome, AI summary); every cell quoted, cells starting with `= + - @` tab or CR get a leading apostrophe; UTF-8 BOM, CRLF; `coached-callers-YYYY-MM-DD.csv`. No new endpoint, nothing stored, no phone number in the file name, URL, console or error text.
- **Decisions (Luke, 2026-11-27):** new read-only RPCs are fine (the "no new endpoint" rule is about the export); anyone can untick; the who columns are emails; call date and time in local time; the caller column is the digits key (no `+`, nothing for Excel to run); the Decided lists page through calls 25 at a time; search speed to be checked on prod with one EXPLAIN ANALYZE before any index.
- **Tests:** node 220/220 (`tests/suspicious-tab.test.js` rewritten: 14 tests over made-up numbers; `security-lockdown.test.js` covers `canoe_blocks`; `scripts/check_anon_access.js` lists the 071 table and RPCs). `supabase/tests/071_suspicious_tab_v3_test.sql` + `rollbacks/071_suspicious_tab_v3_down.sql` run in a throwaway PGlite 0.2.17 harness (stubs + 069 + 070, not committed): the 071 test fails before 071 and passes after; 071 re-runs cleanly; the 070 test fails after 071 (it asserts `suspicious_odd_timing`) and passes again after the rollback; the rollback restores the 070 catalog exactly (function bodies, grants, policies, the source check); re-apply + test pass. The page was rendered locally from made-up rows with `sbFetch` stubbed (every sub-tab, an open row, the Decided list, the CSV text): no console errors.
- **Not checked:** the page against live Supabase (no sign-in in this session), the search's speed on 30 days of prod transcripts, and the CSV opened in Excel. Apply 071 before merging the page, or the Suspicious tab's new lists 404.

## Week of Nov 30, 2026

### 2026-11-30 (Pier) - Claude connector is live (branch `fm/registry-connector`)
- **Switched on (2026-11-20, after PR #37 merged), each step checked before the next:**
  - 066, 067, 068 applied to prod from main. 066's catalog self-check and the 067 asserts passed; `canoe_calls_mcp_cover_idx` built concurrently and is valid; `scripts/check_anon_access.js` all PASS.
  - Supabase Auth: Site URL is the Netlify app; OAuth 2.1 server on, Authorization Path `/oauth/consent`, dynamic client registration on. Discovery answers with a registration endpoint.
  - `mcp` deployed from main with `--no-verify-jwt` (the function checks the token itself).
- **Proof (server side, read-only):**
  - No token: 401 with `WWW-Authenticate` pointing at the protected-resource document, which names the Supabase auth server. A forged token: 401 `invalid_token`.
  - Claude registered as a dynamic client (redirect `claude.ai/api/mcp/auth_callback` only), the captain signed in on the consent card and approved, and tokens were issued and refreshed (two connector sessions, one of them refreshing for 10 days).
  - Tool calls are logged in `mcp_query_log` with the signed-in user and client: two `list_values` calls on 2026-11-23. Re-run on prod with the same window, they match the direct `canoe_calls` query (the 7-day call returned 60 rows, the 60-row cap of 157 verticals; the 30-day solar call 2 of 2). `mcp.calls` and `canoe_calls` agree on the last day's count.
  - The captain's Claude Code session lists the tools today (initialize/list traffic, 200s). No tool call has been logged since 2026-11-23, so `describe_data` / `aggregate_calls` from today have no log rows yet.
- **Existing app unaffected:** Netlify page and `/oauth/consent` 200; Sync, Gemini submit/ingest and alert workflows green since; `hl-call-webhook` all 200s.
- **Open:**
  - The Site URL was saved with a trailing slash, so the dashboard previews the consent link as `//oauth/consent`. The card works (two consents went through), but its "log out" would misroute; dropping the slash in URL Configuration fixes it.
  - A few POSTs to `mcp` answer 400 (not from our code, likely the MCP transport rejecting a request shape); tool listing works. Worth a look if Claude reports connection errors.
  - One authorization from 2026-12-01 was left pending (a re-add that was not approved); harmless, it expires.
- External sources (Wispr/Jira) not pulled this session.

### 2026-12-01 (Luke) - MK-201 Suspicious tab v4: saved reason, all-time ZIPs and states, margin tie-break, phone number search (branch `fm/mk201-suspicious-v4`)
- **Why:** daily use of MK-199 showed four gaps (Jira MK-201; the attached mock.html is the spec). 071 is live on prod (the keyword search works there).
- **Migration `072`** (not applied; on top of 071; apply together with the page, it changes the shape of two functions the live page calls):
  - The "why" sentence is built in SQL: `suspicious_reason_text(...)` from a caller's aggregates, `suspicious_caller_reason(caller, as_of)` from the connected non-test calls on record before `as_of` and the money of the 30 days before it. The page shows it as text; `coached_verdict_set` stores it with the verdict (`coached_verdicts.reason`, `reason_saved_at`) and now returns the saved row; the backfill rebuilds every existing verdict's reason as of its `decided_at` (exact for every call the registry still holds; a call synced later with an earlier timestamp would be counted, a one-day edge).
  - `suspicious_caller_stats(callers[])`: the per-caller record every list shares. Calls, ZIPs, states (from the state on each call, upper-cased), verticals and publishers count every connected non-test call on record; `calls_30d`; money over every non-test call in the trailing 30 days; call ids newest first; the live reason. Reads through 071's caller-key index.
  - `suspicious_repeat_callers` (same arguments, new shape): membership unchanged (2+ connected calls in the window), the rest from the shared record, `cross_only` on the all-time counts. `suspicious_decided_callers`: the shared record plus each verdict's reason. Both order by most ZIPs, then most calls, then highest 30-day margin, then most recent call.
  - `suspicious_phone_search(p_mode, p_digits, max_rows)`: ends with / starts with / contains / is exactly on the 10-digit caller key (non-digits stripped server-side too; under 3 digits finds nothing; "exact" accepts the 11-digit form), connected non-test calls only, same record and order, `total` for the first-300 note. Nothing logged.
  - `coached_verdicts.source` accepts `'phone'`. Rollback `072_suspicious_tab_v4_down.sql` (loses the saved reasons) + test `072_suspicious_tab_v4_test.sql`.
- **Page:** one caller row (`susCallerRow`) for Repeat callers, the new Phone numbers sub-tab and the Decided lists: "N ZIPs" / "repeat" / "1 call" badge from the all-time count; line 2 "4 calls across 4 ZIPs (4 states), 2 verticals and 2 publishers · 3 of those calls in the last 30 days" (the tail only when some calls are older); the margin; the why box: "Why it was flagged (saved when who decided what on date): …" once anyone has decided (the earliest verdict's reason), else "Why it's here: …" from the RPC. A vote keeps the row `coached_verdict_set` returns, so the box flips at once; removing the last verdict flips it back. Phone numbers: mode select, digits box, Search/Clear; the digits travel in the RPC body only, the error text carries nothing, Hide decided applies, a mode change re-runs. The page keeps the RPCs' order. CSV: `why_its_here` is the saved reason; new `reason_saved_on`, `total_calls`, `total_zips`, `states` columns after it (call_date_time stays, the v3 decision).
- **Decisions (Luke, 2026-12-01):** the mock's defaults; phone search over connected calls only (a number with only abandoned calls would show a zero row); the who in the saved-reason label is the email, as elsewhere.
- **Tests:** node 223/223 (`tests/suspicious-tab.test.js` rewritten: 17 tests over made-up numbers; `scripts/check_anon_access.js` lists the 072 RPCs). 072's SQL test in the throwaway PGlite harness (stubs + 069-071, not committed): fails before 072, passes after, re-run clean; the rollback restores the 071 catalog exactly (functions, columns, the source check, grants) and 071's test passes again; re-apply + test pass. The page was rendered locally from made-up rows with `sbFetch` stubbed (repeat rows open with the live and the saved why, the phone search, the Decided list): no console errors.
- **Not checked:** live Supabase in a signed-in browser; the speed of `suspicious_repeat_callers` (now aggregating every call on record for up to 300 callers) and of an "ends with" phone search (a full scan of the caller-key index) on prod: one EXPLAIN ANALYZE each after 072 is applied, a reversed-key index is the smallest fix for "ends with" if needed; the CSV in Excel.
- **Same day, 073 `suspicious_tab_v4_speed`:** 072 was applied on prod and measured: `suspicious_repeat_callers` 12.7 s (the page gives up at 8), an "ends with" phone search timed out; 072 was rolled back to keep the live tab working. The plan (the stats query written out under EXPLAIN ANALYZE): a hash join reading every non-test call (565k through the cover index) and computing `suspicious_caller_key()` per row at ~16 µs a call. Causes: the key was a SQL function with a SET clause (re-planned, setting saved and restored, on every call), and the key expression had no statistics (nothing analysed the table after 071's index), so the planner assumed 0.5% of the table per caller and preferred one scan over 2,700 index probes. 073, no result changes: `suspicious_caller_key` in plpgsql, pg_catalog-qualified, no SET (the index on it stays valid and still matches); `suspicious_caller_stats` probes the key index once per caller (LATERAL + OFFSET 0); `pg_trgm` + `canoe_calls_caller_key_trgm_idx` (GIN on the key, connected non-test calls) and `suspicious_phone_search` in plpgsql with one plain LIKE per mode; `ANALYZE canoe_calls`. Rollback restores the 072 catalog exactly (and 069's key); test checks the key's outputs, language and the index, and 072's test still passes after 073. Harness: ALL OK, the lateral probe plans as a nested loop. Prod: apply 072 then 073 together with the page, then re-time both queries.
- **Measured on prod after 072 + 073 (2026-12-01):** `suspicious_repeat_callers` over 30 days 4.8 s on the first run after the index build (disk reads), 1.05 s on the second (was 12.7 s); the written-out core shape 191 ms, of which the 2,698 per-caller probes take 32 ms (0.012 ms each) and the window scan ~150 ms. `suspicious_phone_search('ends', '0000')` 154 ms (was a timeout). The planner still estimates ~2,800 calls per caller on the key index, so keep the LATERAL probe. If a cold first load ever matters, the next step is a covering key index (INCLUDE the columns the stats read) so the probes skip the table; not done, no need shown.

### 2026-12-11 (Luke) - MK-208 part 1: paid call admission flags on the Calls tab (branch `fm/mk208-paid-call-flags`)
- **Ticket:** the nightly agent grading reads the "are you being paid to call" question off the ASCND transcript; a yes becomes `paid_admission_ended` (not transferred, medium) or `paid_admission_not_ended` (still transferred = the Sent column, high). Decisions (Luke, 2026-12-08): the answer lives on the eval row and a go-live trigger mirrors it into `flags`; the 30-day back-fill uses a paid-question-only prompt (not a full re-grade); no per-agent "does not ask" line; the Suspicious tab's match tile (part 2) uses the label saved with the verdict. Guiding rule: change nothing that works today.
- **Migration `074`** (apply before the Deploy Preview, safe on live): five nullable columns on `agent_call_evals` (`paid_to_call` yes/no/unclear/not_asked, `paid_taken_back`, `paid_quote`, `paid_question`, `paid_flag` ended/not_ended) with checks and two partial indexes. Nothing the live page or alert.js reads changes.
- **Migration `075`** (apply at merge, after stage C): `paid_flag_of()` (the rule), `paid_admission_sync_flags()` (rewrites the two strings in `canoe_calls.flags`, other flags kept, row touched only when something changes), a trigger on `agent_call_evals` (insert / update of paid_flag / delete) and one on `canoe_calls` (update of connect_duration: sync pass 2 can patch the duration after grading, so ended / not_ended re-derives), a one-off back-fill of the flags from the stored answers, and `refresh_dashboard_daily(45)` if present so the strip and the trend count them at once. First triggers in the schema. Rollbacks for both; `075`'s strips the two strings and keeps the answers.
- **`scripts/agent_eval.js`:** prompt `agent-v1.2` = v1.1 + item 19 (`PAID_RULES`, shared with the short `paid-v1` prompt): first clear reply counts, taken_back, quote for yes/unclear, talk-over lines read as one question. `paidOf()` validates the block (no block = all nulls, so the back-fill picks the row up; asked:false wins; unknown answer = unclear), `paidFlagOf()` = the 075 rule in JS, the ingest reads `connect_duration`. `PAID_BACKFILL_DAYS=N` (workflow input `paid_backfill_days`, submit only): graded rows in the window with `paid_to_call` null, newest first, `BATCH_SIZE` at a time; no-conversation rows written as not_asked without a model call; the rest in `paid-v1` jobs whose ingest PATCHes the five paid columns only (`ingestPaidJob`, routed on the job's prompt_version); a reply that fails to parse leaves the row null for next time. Dry runs print the paid fields. `AI_FLAGS` in alert.js untouched, so the flags never reach an email; its `FLAG_SEVERITY` copy updated.
- **Page:** `FLAG_SEVERITY` + the two; `labelOf` knows the two phrases; badge tooltips carry the mock's sentences; Flag type gains "paid call admission (either) / call ended / call not ended" (either = an `or` of the two `cs` tests); High severity only lists the new high flag (its tooltip too); `CALLS_FLAG_TYPES` + the two (strip breakdown, trend picker). The list query embeds `agent_call_evals(paid_*)` (left join on the primary key); if the columns are missing (074 not applied) the list reloads once without them (`paAvailable`). The counts line above the list (`#cr-pa-note`): two counts under the table's own filters, hidden for other options, hidden on a failed count. Drawer: "Paid call question" box between Compliance flags and Summary (Agent asked / Caller answered / Read as / Call transferred? / Result; coral when yes and transferred, amber when yes and ended; every call gets one: not checked yet, no AI agent transcript, graded before the question was added), plus the AI agent transcript under it in a closed `<details>` with the question and the reply marked; the Canoe transcript stays where it was. Two correction buttons for the new flags (same path as the others: a correction row, the stored flag unchanged). Stage C gate: on `deploy-preview-N--…netlify.app` (or localhost) the page reads the flags off the eval row (inner embed + `agent_call_evals.paid_flag` filters) so a preview shows them before 075; the live site reads `flags`. The gate goes in a follow-up commit once 075 is live.
- **Tests:** node 240/240 (`tests/agent-eval.test.js` +6, new `tests/paid-call-admission.test.js` 11 tests over made-up calls; severity/High-only/trend expectations updated for the new high flag). 074 + 075 SQL tests in a fresh PGlite harness (056 + stubs): fail before, pass after, re-apply clean, the two rollbacks restore the pre-074 catalog exactly, upsert-on-conflict moves the flag through the trigger. The page rendered locally from made-up rows with `sbFetch` stubbed, preview path and live path: badges, counts line, drawer box, marked transcript; no console errors beyond the usual 401 without a sign-in.
- **Not done yet (stages B to D, in the PR):** dry run on Luke's test call ids; 074 on prod; the back-fill count/cost from the SELECT in the PR, then `paid_backfill_days=30` (dry run first); the Deploy Preview on real data (counts only); EXPLAIN ANALYZE of the list query with the embed, the three filter variants, the two counts and the back-fill queue (`MK-208-stage-d.sql`). Then 075 at merge. Known: the strip tiles count AI-scored calls only, so an ended call that never had a buyer leg shows in the list and the Flag type filter but not in "flagged" (as for every flag today).
- **Stage B (2026-12-11, PR 45):** dry run on five of Luke's test calls from the Actions page (`target=agent`, `dry_run=true`, nothing written): two calls read "no", two "not asked" (one disqualified before the question, one from an agent that does not ask it), one "yes" on a rejected call read as "paid call admission, call ended". All five match the calls. No transferred yes was among them; that rule is covered by the tests. ~2.7k input tokens a call.
