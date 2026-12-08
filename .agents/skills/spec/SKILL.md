---
name: spec
description: Turn an accepted intent into spec.md - numbered testable behaviors plus flagged policy concerns.
disable-model-invocation: true
---

# Write the spec

From the accepted `intent/<name>.md`, produce `spec.md` using `templates/spec.md`.

1. Write every behavior as a numbered, testable statement; each becomes an assertion later. For "fast", "intuitive", or "robust", ask for the measurable version.
2. Check each behavior against the policy skills in `.claude/skills/` (`secure-api` and any org policies). Record conflicts in the **Flagged concerns** table with an owner; the policy owner resolves them.
3. Write **Out of scope** explicitly.
4. Resolve the intent's open questions, or carry each as a flagged concern with an owner.
5. Commit alongside the intent, citing its SHA.

Done when: spec.md is committed, every behavior is testable, and every concern has an owner. Engineering starts only after the product owner accepts it and the flagged concerns are resolved.
