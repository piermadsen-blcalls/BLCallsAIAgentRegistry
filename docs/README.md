# Documentation

Everything about how the AI Agent Registry works, for people and for AI tools. Start with the
architecture diagram, then read whichever page answers your question. All pages describe the
**current state** (2026-12-11) unless they say otherwise.

| Page | Answers |
|---|---|
| [architecture.md](architecture.md) | How everything is connected (systems diagram) and one call's path from ring to score (sequence diagram). |
| [how-it-works.md](how-it-works.md) | How a call comes in, how an agent is set up, how a call becomes an outcome, flags and scores, where results go. Includes a glossary. |
| [integrations.md](integrations.md) | Every external system, push or pull, schedule, auth and what data moves. |
| [data-and-custody.md](data-and-custody.md) | What data is held and where, who can read it, retention, what leaves and what never does. |
| [security-and-compliance.md](security-and-compliance.md) | Sign-in, roles, row-level security, secrets (by name), edge function checks, the compliance flags. |
| [capabilities-and-gaps.md](capabilities-and-gaps.md) | What it can and cannot do, limits, costs, and a gap checklist. |
| [vision-and-use-cases.md](vision-and-use-cases.md) | Purpose, users, use cases and requirements as built, plus open questions. |
| [archive/](archive/) | Earlier planning documents (August 2026), kept for history. Partly out of date. |

Other sources in the repo:

- [`../README.md`](../README.md): repo map, how to run and deploy.
- [`../HISTORY.md`](../HISTORY.md): week-by-week log of every change and decision.
- [`../CLAUDE.md`](../CLAUDE.md): working rules for AI coding agents in this repo.
- Migration headers in `../supabase/migrations/` explain each database change in detail.

## Keeping these current

These pages restate facts from the code. When a change alters something described here (a new
integration, a schedule, a table that holds personal data, a role), update the matching page in
the same pull request.
