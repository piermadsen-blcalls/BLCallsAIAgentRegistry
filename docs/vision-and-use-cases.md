# Vision, use cases and requirements (current state)

> **Status: current state, reconstructed from the repo on 2026-12-11.** This describes what the
> registry is built to do today and the intent visible in its code and history. It is not an
> approved forward vision. Where intent cannot be known from the repo, it is listed under
> [Open questions](#5-open-questions-for-pier) for Pier to answer.

## 1. Purpose

Buyerlink Calls buys calls from publishers and sells them to advertisers through Canoe / RingPartner
Exchange, and runs its own AI phone agents (ASCND, on GoHighLevel) that screen callers before
transfer. The registry exists to answer, for every call and every agent:

1. **Was this a good call?** What happened on it (outcome), and what it is worth to the publisher's
   and the advertiser's quality score.
2. **Was it clean?** Whether the traffic broke a rule or looks fraudulent (compliance flags,
   coached and repeat callers).
3. **Did our AI agent do its job?** Whether the agent followed its screening rules and made the
   right transfer or reject decision.
4. **Who needs to know?** Getting the answer to the account manager responsible, and to anyone who
   wants to ask questions of the data.

## 2. Who uses it

| User | What they use | Why |
|---|---|---|
| Account managers | Digest email, Calls and Scores tabs | See which of their publishers and advertisers had flagged calls or performance moves, and act on them. |
| Ad ops / registry operators | Agents, Review, Calls, Suspicious tabs | Set up new AI agents, review agent quality, investigate coached and repeat callers. |
| Quality and taxonomy owner | Settings (prompts, weights), review and correction tools | Keep outcomes, weights and the gold set right; compare models. |
| Leadership | Insights, Scores, Claude connector | Trends, publisher and advertiser quality, ad hoc questions in plain language. |
| AI agent builders | Review tab and agent grades | Find where an agent mishandles calls (wrong transfers, missed rules, drop-off points) and fix the agent in GoHighLevel. |

## 3. Use cases supported today

1. **A new AI agent goes live.** Its IVR appears in Canoe; the registry detects it after the next
   sync, emails the owners, and an admin records its vertical and screening rules. Its calls count
   from the first one.
2. **Score traffic quality.** Each transcribed call gets an outcome; publishers and advertisers get
   a score per vertical from admin-set weights, with tiers and a Canoe vs Ours comparison.
3. **Catch non-compliant traffic.** Calls are flagged for outbound dialing, Facebook Marketplace
   leads, angry callers, wrong-business calls, coached callers, duplicate callers across verticals
   and ZIP mismatches.
4. **Tell account managers.** Each manager gets a twice-weekly email listing each of their accounts
   with the flags its calls received and notable volume, revenue or conversion moves, with links
   straight to the calls.
5. **Investigate coached callers.** Find callers who call repeatedly across publishers and
   verticals, search transcripts and numbers, record a verdict and reason, mark them as blocked in
   Canoe, export the list.
6. **Grade the AI agents.** See per agent how often its decisions were right, which screening rules
   it skips, and where callers drop off, with evidence quotes.
7. **Ask questions in plain language.** Any registry user connects their Claude and asks, for
   example, about call counts, revenue or flags by publisher; results respect that user's access.
8. **Choose and re-check the model.** Run candidate models on the same calls and compare them with
   human-labelled answers before switching.

## 4. Requirements the current build meets

Functional:

- Every Canoe call is captured, daily, with catch-up after missed runs.
- Every ASCND call is captured in real time and linked to its Canoe call.
- Each transcribed call receives exactly one outcome from a fixed list and zero or more flags.
- Scores are per entity x vertical and re-computable from editable weights without re-scoring
  calls.
- New AI agents are detected automatically and cannot be silently missed.
- Account managers receive only their own accounts, once per call, with no consumer data in the
  email.

Non-functional:

- Access is invite-only and every read goes through row-level security as the signed-in user.
- No secret is ever in the browser or the repository.
- Production AI cost stays small (on the order of $100 per month today).
- Simple to run: no application server, no build step, no npm packages in the jobs.
- Each job is safe to re-run (idempotent), so a late or repeated run cannot double-score or
  double-email.

## 5. Open questions for Pier

These decide direction and cannot be answered from the repo:

1. **Scope.** Should the registry stay BL Calls only, or become the shared registry for other
   business units' AI agents? If shared, which data must stay separated, and from whom?
2. **Speed.** Is next-day scoring enough, or is there a use case that needs scoring during or right
   after the call?
3. **Action.** Should the registry stay visibility-only, or start acting (blocking callers,
   adjusting routing or payout tiers, writing back to Canoe)?
4. **Agent configuration.** Should agent screening rules be owned here and pushed to GoHighLevel,
   or stay owned in GoHighLevel and copied here?
5. **Accuracy target.** What outcome accuracy is good enough, measured how, and who labels the
   next gold set? Is an agent-grading gold set wanted?
6. **Retention.** How long must transcripts, caller numbers and recording links be kept, and must
   they be deleted after that?
7. **AI data terms.** Are the Google AI Studio terms on the account in use acceptable for call
   transcripts, or is a specific provider or contract required?
8. **`reports_ro`.** Which external report uses this database login, and who owns it?
9. **Ownership.** Who owns the registry day to day after the summit, and who is the backup for
   Canoe and ASCND knowledge?
10. **Success measure.** Which business numbers should the registry move (for example bad-traffic
    share, agent transfer accuracy, advertiser acceptance), and who reports them?

## 6. Earlier planning documents

The August 2026 context snapshot and the scoring and digest spec are kept, unchanged apart from an
archive note, in [archive/](archive/). Parts of them are out of date; this folder's other pages
describe the current state.
