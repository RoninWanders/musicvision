# Plan: <short name>

> The contract for implementation. Standard: someone who never saw the planning
> conversation can implement from this file alone.
> Diverged during implementation? Update this file in the same commit. The review's
> correctness pass compares the diff to this file.
> At most 150 lines: every build session reads this file. Say what changes and why,
> not the code; a signature or a query is enough.

## Tier
<standard | high-risk> — <one line on why>

## Source
`spec.md` @ <commit SHA>

## Steps, in order
Each step is a vertical slice: verifiable on its own, small enough for one context window.
1. `<path>` — <what changes and why first>
2. `<path>` — ...

## Tests (written with, not after)
- `<test path>` — asserts spec behavior #<n>

## Risks
- Riskiest step: <which, and why>
- What could break: <call sites / consumers / data>
- Rejected options: <what was considered and why not — prevents re-litigating>

## Open questions
- <one line each: what the spec leaves open. The product owner answers; the plan does not.>

## Proof of done
<The command(s) whose green output ends the task.>
