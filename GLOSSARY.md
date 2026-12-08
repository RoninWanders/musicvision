# Glossary

Shared vocabulary. Skills, agents, and briefs use these words instead of re-explaining them,
which keeps prompts short and meaning stable. Add your domain terms below the kit terms.

## Kit terms
- **intent**: the committed problem statement in the originator's words (`intent/*.md`)
- **spec**: numbered, testable behaviors derived from an intent (`spec.md`)
- **plan**: the implementation contract: files, order, tests, risks, proof of done (`plan.md`)
- **tier**: trivial, standard, or high-risk; decides which stages and subagents run
- **proof of done**: the commands whose green output ends a task
- **review diff**: the saved diff file reviewers read (`.claude/scratch/review.diff`)
- **seam**: an interface a test goes through
- **fixed point**: the commit a review diffs against (`git diff --merge-base <fixed point>`)
- **finding**: a review claim with `file:line`, a verdict, and a failure scenario
- **confirmed / needs-validation / rejected**: the three verdicts a reviewer gives; only confirmed carries severity
- **skeptic**: the agent that tries to refute one finding through one lens (reachability, intent, impact)
- **by-design / disputed / killed / unverified**: what `review-fanout` makes of a finding after the skeptics vote (`REVIEW.md`)
- **failed pass**: a review pass that returned nothing; the review is incomplete until it is re-run
- **note**: distilled subsystem knowledge in `docs/notes/`
- **handoff**: compacting a session into notes before clearing it
- **brief**: the prompt given to a subagent; pointers, under 400 words
- **gate**: a point only a human passes (accept intent, approve plan, approve PR, release)

## Domain terms
- <term>: <one-line definition>
