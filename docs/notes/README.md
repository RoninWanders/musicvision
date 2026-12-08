# docs/notes/ — distilled context, the disk checkpoint

This folder is the token-optimization core: raw exploration is expensive once,
distilled notes are cheap forever.

## Convention
- One file per subsystem or topic: `auth-flow.md`, `billing-pipeline.md`.
- Written by the `scribe` subagent, usually from `/handoff` at the end of a heavy
  session. 1 to 3 KB each: file paths, key functions, invariants, gotchas, built
  from pointers and distilled facts.
- `wip-<task>.md` holds a mid-task handoff: next action, files, proof of done.
  It is git-ignored and local to your checkout; delete it when the task merges.
- Notes never hold secrets, tokens, or personal data.
- Standard: a fresh session reading only the note can work on the subsystem
  without re-exploring.
- CLAUDE.md's Architecture section points here ("before touching X, read
  docs/notes/x.md"), so a note loads only when relevant.
- Stale note found mid-task? Fix it in the same commit, same as plan.md.
