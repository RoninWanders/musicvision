# Diagnosis loop

For bugs that do not reproduce on the first try, and for performance regressions. Reached from `bugfix/SKILL.md` step 1.

## 1. Build the feedback loop first
No hypotheses until there is a loop that is deterministic, fast, agent-runnable, and able to go red. Try in this order:
1. Failing test at the seam that reaches the bug
2. `curl` or CLI script diffed against a known-good snapshot
3. Headless browser script
4. Replay of a captured trace or payload
5. Throwaway harness around the suspect module
6. Property or fuzz loop
7. `git bisect` harness, or old-vs-new differential run
8. Human-in-the-loop script, as the last resort

Tighten it: faster, sharper assertion, pinned time and randomness. For an intermittent bug, raise the hit rate (loop it 100 times, run in parallel) until the loop is trustworthy. If no loop is possible, stop and ask for environment access, a redacted artifact, or instrumentation.

## 2. Minimize
Cut one element at a time until everything left is load-bearing.

## 3. Hypothesize
Write 3 to 5 ranked, falsifiable hypotheses in the form: "If X is the cause, changing Y makes the bug disappear." Show them to the user before testing.

## 4. Instrument
One variable at a time. Tag every debug line with one unique prefix (for example `[DEBUG-a4f2]`) so cleanup is a single grep. For performance, measure the baseline first.

## 5. Return to the bugfix protocol
Carry the loop back as the failing test at a seam that matches the real call-site. No such seam exists? Report that as a finding.

Redaction: replace secrets with `<REDACTED>` in every artifact; build loops against env vars.

Done when: the loop is red on demand, one hypothesis is confirmed, all tagged debug lines are removed, and the confirmed hypothesis is stated in the commit message.
