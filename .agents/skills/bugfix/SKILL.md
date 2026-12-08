---
name: bugfix
description: Test-first bug fix. Use when the user reports a bug or regression, or says something is broken, failing, throwing, or slow.
---

# Test-first bug fix

1. **Reproduce.** Brief the `test-writer` subagent to write the failing test and confirm it fails for the expected reason. If the bug does not reproduce on the first try, or it is a performance regression, read `DIAGNOSIS.md` in this folder and run that loop first.
2. **Commit the failing test** as `test: reproduce <bug>` and note its SHA. Then `touch .claude/.bugfix-in-progress`; while that file exists, the edit hook freezes test files.
3. **Fix the code.** If the test itself looks wrong, stop and tell the human.
4. **Verify.** Brief the `verifier` subagent with the reproduction SHA and the test paths. It runs the new test and the scoped suite, and confirms the test files are unchanged since that SHA.
5. **Close the loop.** Remove `.claude/.bugfix-in-progress`. If the bug reached production, add the reproduction to `evals/`. Commit the fix citing the incident or ticket ID.

Scope is the fix. A refactor the fix exposes becomes a new intent.

Done when: the test that was red before the fix is green and unchanged since its reproduction commit, and the scoped suite passes.
