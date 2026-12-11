# Capabilities, limits and known gaps

Current state as of 2026-12-11, written for a gap analysis: what the registry does today, what it
does not do, and what it costs. Volumes are production figures for the 30 days before 2026-12-08
unless stated. Gaps are stated as facts; deciding which to close is roadmap work.

## 1. What it can do today

| Capability | Detail |
|---|---|
| Ingest every Canoe call | ~51k calls in 30 days, all fields Canoe exposes plus transcripts and recording links. History since 2026-05-31. |
| Capture the AI agent's side of every ASCND call | Real-time webhook; paired to the Canoe call by caller phone + time. History since 2025-12-31. |
| Auto-register new AI agents | New `ASCND` IVRs are detected after each sync, emailed, and set up by an admin in one form. Renames become aliases automatically. |
| Classify call outcomes | 28 fixed outcomes, by Gemini 3.6 Flash in batch. ~22k calls with a Canoe transcript in 30 days, essentially all scored. |
| Raise compliance flags | 9 traffic flags (5 by the model, 3 by code, plus `suspicious_call`). See [security-and-compliance.md](security-and-compliance.md#7-compliance-checks-the-system-performs). |
| Score publishers and advertisers | Per publisher x vertical and advertiser x vertical, -5 to +10, from admin-editable weights applied at read time; tiers; Canoe vs Ours side by side; what-if. |
| Grade the AI agents | ~6.9k agent evaluations in 30 days: decision right or wrong, screening rules followed, drop-off point, script issues; verdict good / minor / major. |
| Coached-caller investigation | Suspicious tab: repeat callers, keyword and phone search, verdicts with reasons, CSV export. |
| Tell account managers | Twice-weekly digest per manager with flags and performance moves for their accounts. |
| Answer questions in plain language | Claude connector: any registry user, read-only, as themselves, every query logged; saved reports. |
| Compare and choose models | Run any model and prompt on a fixed sample, compared with a human-labelled gold set. |
| Run cheaply with no servers | One static page, Postgres, three edge functions, five scheduled workflows, zero npm packages in the jobs. |

## 2. What it does not do

- **No real-time scoring.** Calls are scored in batch, usually the day after the call. Nothing acts
  on a call while it is happening.
- **No action back into the call flow.** It does not block callers, change routing, adjust
  payouts or update Canoe or ASCND. People act on what it shows.
- **No outcome for calls without a Canoe transcript.** About 43% of calls in the last 30 days had a
  transcript; the rest get call facts only.
- **No agent grade without an ASCND transcript.** Some ASCND posts arrive before GoHighLevel has the
  transcript, and the registry cannot fetch it later.
- **No configuration of the AI agents themselves.** Prompts, scripts and voice settings for the
  ASCND agents live in GoHighLevel. The registry records each agent's screening rules and grades
  against them, but does not push changes.
- **No other business units.** Only BL Calls' Canoe traffic and BL Calls' ASCND agents.
- **No public or customer-facing view.** Internal staff only.

## 3. Limits and failure points

| Area | Current state |
|---|---|
| Scheduling | GitHub Actions cron is the only scheduler for the jobs. The 00:23 UTC sync has started anywhere from about 1 to 21 hours late, and occasionally skips a day; jobs catch up safely, but data arrives late. |
| Pairing | Canoe and ASCND share no call id; pairing is caller phone + time window. Repeat calls minutes apart and ASCND timestamp lag (8-120 s) are the known failure modes. |
| Source dependencies | Canoe API availability (bursts of 5xx handled by retries); ASCND webhook delivery; Gemini batch quota, which caps how much can be queued and forces three submit runs a day. |
| Accuracy evidence | Gold set is 120 calls labelled in July 2026, before prompt v4. July test: 78/100 outcome match. Production output vs that gold set: 70/100 (strict exact match, mixed prompt versions). No gold set for agent grading. No automatic drift check. |
| Taxonomy changes | Outcome and flag lists are repeated in `scripts/process.js`, the active prompt row, `scripts/alert.js` and `index.html`; a change touches all of them. |
| Database size and speed | ~2 GB on a small compute tier; heavy tabs rely on daily rollups and indexes; signed-in queries time out at 8 s. Several performance fixes were needed as data grew. |
| Releases | Migrations applied by hand; no staging database, so job writes during testing hit production. |
| Webhook security | The ASCND webhook accepts any well-formed POST to its URL. |
| Retention | No retention or purge policy; data grows indefinitely. |
| People | Day-to-day ownership sits with a small team; deep Canoe knowledge is concentrated in one or two people. |

## 4. Costs

| Item | Cost | Basis |
|---|---|---|
| Production AI (Gemini 3.6 Flash, batch) | On the order of **$100 per month** for ~30k model calls | Agent scorer logs tokens (about $36/month at the price assumed in code). Call scorer does not log tokens; estimated $50-80/month. The 3.6 Flash batch price is not verified in the repo. |
| Model comparisons (OpenRouter, Anthropic) | Small, per run | Only when an admin runs a comparison. |
| Supabase | Paid plan with a small compute add-on | Not visible in the repo. |
| Netlify, GitHub Actions | Free or included tiers | Not visible in the repo. |

## 5. Gap checklist for the summit

Use as a starting list; each line is a current-state fact that a requirement may or may not need.

- [ ] Real-time or near-real-time scoring (today: next day).
- [ ] Coverage of calls without a Canoe transcript (today: ~57% have no outcome).
- [ ] A shared call id between Canoe and ASCND (today: heuristic pairing).
- [ ] Scheduler independent of GitHub Actions cron (today: often hours late).
- [ ] Current accuracy measurement on the live prompt, and an agent-grading gold set.
- [ ] Automatic accuracy or drift monitoring.
- [ ] Authenticated inbound webhook from ASCND / GoHighLevel.
- [ ] Data retention policy and purge.
- [ ] Read audit log for the dashboard (the connector already logs).
- [ ] Staging environment for database changes.
- [ ] Token logging for the call scorer, for exact cost.
- [ ] Single source of truth for the outcome and flag taxonomy.
- [ ] Write-back or automated action (blocking, routing, payout tiers) if the business wants it.
- [ ] Support for other business units' agents and data, with separation, if in scope.
