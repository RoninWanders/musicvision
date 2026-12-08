---
name: authoring
description: Writing for agents. Use when creating or editing skills, subagents, CLAUDE.md, REVIEW.md, or hook messages.
---

# Writing for agents

Every file in this kit is a prompt. These rules keep the kit lean as it grows.

## Choose where it lives
Ask what it costs and who must reach it:
1. **CLAUDE.md**: true on every task. Paid every turn.
2. **Model-invoked skill**: the agent must reach it on its own. Its description is paid every turn; its body only on trigger.
3. **User-invoked skill** (`disable-model-invocation: true`): a human starts it deliberately. Zero standing cost.
4. **Disclosed file** next to a SKILL.md: only some branches need it. Reached by a pointer that names the condition ("for a bug that does not reproduce, read DIAGNOSIS.md").
5. **Hook**: it must hold. Zero tokens.

## Write the description as a pointer
Form: `<what it is>. Use when <triggers>.` Front-load the leading word. Triggers are the literal words a user types ("debug this", "red-green"). One trigger per branch.

## Write the body
- State the target behavior. "Report findings only" beats a list of prohibitions.
- Cut no-ops: delete any sentence describing what the model does by default. Delete whole sentences, not words.
- One source of truth per rule. Point to it; never restate it. Use `GLOSSARY.md` terms instead of re-defining them.
- End every procedure with a checkable `Done when:` line.
- Give each subagent one policy. Preload a model-invoked skill with `skills:` in the agent's frontmatter (the full skill is injected at startup); a user-invoked skill cannot be preloaded. A subagent that needs three policies has a design problem.
- One skill depends on another through an explicit step: `Call the Skill tool with "<name>"`. A user-invoked skill is run by the human, so write "ask the human to run `/<name>`".

## Verify the change
- Try three phrasings of the request. The right skill should fire each time, and no wrong one.
- After a hook change, run `bash scripts/test-hooks.sh` and add a case for the behavior you changed.
- A change to CLAUDE.md or `.claude/**` triggers the eval suite in CI. A pass-rate drop is a regression; revert it like code.

Done when: the file is shorter or does more than before, and the evals still pass.
