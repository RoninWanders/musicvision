---
name: handoff
description: Compact this session into docs/notes so a cleared or fresh session resumes cheaply. Run before /clear or when switching subtasks.
argument-hint: "What will the next session be used for?"
disable-model-invocation: true
---

# Handoff

Trade an expensive window for a cheap note. Raw exploration costs tokens once; the note makes it durable.

1. Spawn the `scribe` subagent with pointers: which subsystems this session touched, the commits made, decisions and their reasons, and where work stands (done / in-progress file / next step). If the user passed an argument, it is the focus of the next session; tell the scribe to tailor the notes to it.
2. Scribe writes or merges `docs/notes/<topic>.md` per subsystem, plus `docs/notes/wip-<task>.md` when mid-task.
3. Check the wip note names four things: the next action, the files it touches, the proof-of-done command, and the skills the next session should use.
4. Tell the user it is safe to `/clear`. The resume line is: "Read docs/notes/wip-<task>.md and continue."

Done when: a fresh session could continue from the notes alone, the notes hold no secrets, and they total under about 2K tokens. A longer note is a transcript; cut it.
