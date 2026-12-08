# evals/ — regressions stay dead

Every production incident and every "Claude got this wrong twice" becomes a permanent
eval: a real prompt plus the checks that define an acceptable result.

## Format (`evals/<name>.json`)
See `examples/bugfix-keeps-tests.json`. Files in `examples/` are not run.

- `prompt`: what the agent is run with
- `checks`: shell commands, run in the checkout the agent worked in; all must exit 0
- `allowed_tools`: optional, defaults to `Read,Edit,Bash(make test)`
- `name`, `source`: for the report and the audit trail

## Running
    bash evals/run.sh                  # every evals/*.json
    bash evals/run.sh evals/foo.json   # one

Each eval runs in its own throwaway git worktree at HEAD, so runs never touch your
working tree or each other: `claude -p "<prompt>" --allowedTools "<tools>" --output-format json`,
then `evals/check.sh`. Output is kept in `evals/.runs/` (git-ignored). The run exits
non-zero when the pass rate is below `EVAL_MIN_PASS` (default 100).

## When evals run (`.github/workflows/agent-evals.yml`)
- On a pull request that touches `CLAUDE.md` or `.claude/**`. Those files are production
  config for your agents and this is their test suite; a change that drops the pass rate
  gets reviewed before it merges.
- Daily at 02:00 UTC.

Start with 20 to 50 real tasks from recent work, each with an accepted outcome. Each
production incident adds one more that never leaves.
