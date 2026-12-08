---
name: intent
description: Intent capture. Use when someone has an idea, a ticket, or an incident that should become work - "I want to build X", "we should change Y", "capture this", "turn this ticket into an intent".
---

# Capture intent

Turn the conversation into `intent/<kebab-name>.md` using `templates/intent.md`.

1. **Grill in rounds.** Map the decisions this intent depends on. Each round, ask every question whose prerequisites are settled: numbered, each with a recommended answer, worded so "yes" accepts it. Wait for the answers, then ask the next round.
2. **Facts are yours, decisions are theirs.** Look up anything the repo can answer (brief the `researcher` subagent). Put only decisions to the originator.
3. Stop grilling when no decision is open, or the rest are recorded as open questions.
4. Capture the problem in their words. Move "how" statements into constraints. Fill the template in under a page.
5. Show the draft for correction. The product owner owns the final text.
6. Commit to `intent/` as `intent: <name>`, citing the source ticket or incident ID.

Done when: the intent is committed and the originator confirms it says what they meant.
