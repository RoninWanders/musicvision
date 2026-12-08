---
name: retro
description: Review a finished session for ways to improve the agent environment - checks, pointers, and rules.
disable-model-invocation: true
---

# Retro

Find what made this session slower, costlier, or wrong, and fix the environment so it does not recur. Call the Skill tool with "authoring" first; its rules govern every change proposed here.

Look for, in this order:
1. **Missing checks.** A mistake a machine could have caught (a banned pattern, a file location, an import shape) becomes a deterministic check: a hook case in `scripts/test-hooks.sh`, a lint rule, or an eval. Building the check is the default; a written rule is the fallback for judgement calls.
2. **Unwired checks.** Read the repo's own scripts and CI. A check that exists but never runs is the finding.
3. **Navigation.** Where the session searched for a long time, add a pointer: a line in CLAUDE.md's Architecture section or a note in `docs/notes/`.
4. **Tool economy.** A command that flooded the context gets a filtered form in CLAUDE.md's Commands.
5. **No-ops.** Lines in CLAUDE.md, skills, or agents that changed nothing this session are candidates for deletion.
6. **Missing access.** Information the agent needed and could not reach (logs, a read-only API) is named for the human.

Present the candidates most severe first, each with the exact change proposed. Apply only what the human accepts; changes to `CLAUDE.md` and `.claude/**` run the evals in CI.

Done when: every repeated mistake from the session has a proposed check or rule, and the human has ruled on each.
