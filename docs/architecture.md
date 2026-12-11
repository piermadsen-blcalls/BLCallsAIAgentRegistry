# Architecture: how everything is connected

Current state as of 2026-12-11. Two diagrams: the systems and how they connect, then one call's path
from the phone ringing to a score on the dashboard. Both are Mermaid and render on GitHub.
Words used here are defined in [how-it-works.md](how-it-works.md#glossary).

## 1. Systems map

Arrows show which way data moves. Each label says whether the move is a **push** (the sender starts
it) or a **pull** (the receiver goes and fetches it), and when it happens.

```mermaid
flowchart TB
  subgraph PHONE["Phone network and partners (outside this repo)"]
    CALLER(["Caller"])
    PUB["Publisher<br/>(sends the call)"]
    CANOE["Canoe / RingPartner Exchange<br/>(routes, records, transcribes)"]
    ASCND["ASCND AI agents<br/>(GoHighLevel Voice AI)"]
    BUYER["Buyer / advertiser"]
  end

  subgraph GHA["GitHub Actions (scheduled Node jobs)"]
    SYNC["Sync<br/>scripts/sync.js"]
    SUBMIT["Submit<br/>process.js + agent_eval.js"]
    INGEST["Ingest<br/>process.js + agent_eval.js"]
    ALERT["Alerts<br/>scripts/alert.js"]
    CALIB["Calibration run<br/>process.yml (manual)"]
  end

  subgraph SUPA["Supabase (Postgres, Auth, edge functions)"]
    WEBHOOK["Edge fn hl-call-webhook"]
    HL[("hl_call_data<br/>agent-side call data")]
    CC[("canoe_calls<br/>master call table")]
    EVAL[("agent_call_evals<br/>agent grades")]
    CONFIG[("Config: agents, ai_prompts,<br/>outcome_weights, account managers")]
    ROLLUP[("Daily rollup tables<br/>rebuilt by pg_cron")]
    AUTH["Supabase Auth<br/>(email login, OAuth server)"]
    ADMINFN["Edge fn admin"]
    MCPFN["Edge fn mcp<br/>(Claude connector)"]
  end

  subgraph AI["AI providers"]
    GEMINI["Google Gemini Batch API<br/>(production scoring)"]
    OR["OpenRouter / Anthropic<br/>(model comparison only)"]
  end

  subgraph WEB["Netlify"]
    PAGE["index.html dashboard"]
  end

  USERS(["Registry users<br/>(browser)"])
  CLAUDE(["Claude<br/>(user's own claude.ai or Claude Code)"])
  INBOX(["Account managers' email"])

  CALLER --> PUB --> CANOE
  CANOE -- "AI IVR calls" --> ASCND
  ASCND -- "transfer" --> BUYER
  CANOE -- "other calls" --> BUYER

  ASCND -- "PUSH, real time, one post per call" --> WEBHOOK --> HL
  CANOE -- "PULL by Sync, daily: calls, transcripts, recording links" --> SYNC
  SYNC -- "upsert calls, pair ASCND rows by phone + time" --> CC
  HL -- "paired in Postgres during Sync" --> CC
  SYNC -- "queue rollups, detect new AI IVRs" --> ROLLUP

  CC -- "unscored transcripts" --> SUBMIT
  CONFIG -- "active prompt, agent rules" --> SUBMIT
  SUBMIT -- "PUSH batch jobs, 3x a day" --> GEMINI
  GEMINI -- "PULL results by Ingest, every 2 h" --> INGEST
  INGEST -- "outcome, flags, scores" --> CC
  INGEST -- "agent verdicts" --> EVAL

  CC --> ROLLUP
  EVAL --> ROLLUP
  CONFIG --> ROLLUP

  USERS -- "sign in" --> AUTH
  USERS --> PAGE
  PAGE -- "PULL on page load, as the signed-in user (RLS)" --> CC
  PAGE -- "reads rollups + RPCs" --> ROLLUP
  PAGE -- "admin edits, reviews" --> CONFIG
  PAGE -- "admin actions" --> ADMINFN
  ADMINFN -- "PUSH: dispatch calibration run" --> CALIB
  CALIB -- "PUSH test prompts" --> OR
  CALIB -- "PUSH test prompts" --> GEMINI

  CC -- "flags since last digest" --> ALERT
  ALERT -- "PUSH Mon + Thu, and after Sync for new IVRs" --> ASCND
  ASCND -- "sends the email" --> INBOX

  CLAUDE -- "PULL on demand, OAuth per user, read-only" --> MCPFN
  MCPFN --> CC
  MCPFN -. "token check" .-> AUTH
```

What the picture says in one paragraph: calls happen on Canoe and, for AI calls, on ASCND. ASCND
**pushes** each agent call to a Supabase webhook as it happens. Once a day a GitHub Actions job
**pulls** every Canoe call into Supabase and pairs the two sources. Scoring jobs **push** batches to
Google Gemini and later **pull** the results back. The dashboard and the Claude connector **pull**
from Supabase as the signed-in user. The only outbound pushes are the alert emails (sent through
ASCND's GoHighLevel workflow) and admin-triggered model comparison runs. Nothing is pushed back into
Canoe or ASCND's call handling.

## 2. One call, from ring to score

```mermaid
sequenceDiagram
  autonumber
  participant C as Caller
  participant K as Canoe / RingPartner
  participant A as ASCND agent (GHL)
  participant W as hl-call-webhook
  participant DB as Supabase Postgres
  participant S as Sync job (daily)
  participant U as Submit job
  participant G as Gemini Batch API
  participant I as Ingest job (every 2 h)
  participant P as Dashboard / Claude

  C->>K: Dials a publisher's tracking number
  K->>A: Routes to the AI agent (AI IVR calls only)
  A->>C: Screens the caller against the agent's rules
  A->>K: Transfers to a buyer, or rejects
  A->>W: PUSH call record (agent transcript, disposition, intent)
  W->>DB: Insert row into hl_call_data (timestamp converted to UTC)
  S->>K: PULL calls, transcripts, recording links (next daily run)
  S->>DB: Upsert canoe_calls, pair hl_call_data onto the call by phone + time
  S->>DB: Register any new AI IVR as an agent needing setup, queue rollups
  Note over S,U: Submit starts when Sync finishes, plus 09:41 and 17:41 UTC
  U->>DB: Pick unscored calls with a transcript, load active prompt and agent rules
  U->>G: PUSH batch: active prompt + call facts + transcript
  I->>G: PULL finished batch results
  I->>DB: Write outcome, summary, compliance flags, publisher and advertiser scores
  I->>DB: Write the agent grade (agent_call_evals) for ASCND calls
  DB->>DB: pg_cron rebuilds daily rollups (queue every 10 min)
  P->>DB: Read as the signed-in user (RLS), scores weighted at read time
```

Timing in practice: GitHub's scheduler often starts the daily Sync hours late (see
[capabilities-and-gaps.md](capabilities-and-gaps.md)), so a call usually reaches the dashboard with
its score the day after it happens, sometimes later.

## 3. Where each box lives in the repo

| Box | Repo path |
|---|---|
| Sync | `scripts/sync.js`, `.github/workflows/sync.yml` |
| Submit / Ingest | `scripts/process.js`, `scripts/agent_eval.js`, `.github/workflows/process-submit.yml`, `.github/workflows/process-ingest.yml` |
| Calibration run | `scripts/process.js` (`TEST_MODE`), `.github/workflows/process.yml` |
| Alerts | `scripts/alert.js`, `.github/workflows/alert.yml` (+ a step in `sync.yml`) |
| Edge functions | `supabase/functions/hl-call-webhook/`, `supabase/functions/admin/`, `supabase/functions/mcp/` |
| Tables, RPCs, RLS, pg_cron | `supabase/migrations/` (numbered, applied by hand) |
| Dashboard | `index.html`, `netlify.toml` |
