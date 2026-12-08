"""plan-panel — Antigravity (run_workflow) port of workflows/plan-panel.js.

Three independent plan drafts from different angles, judged, synthesized into
a bounded plan.md draft (<= 150 lines) with one tightening pass if over.
Run via run_workflow(ScriptPath="workflows/plan-panel.py", Args={"intent": "...", "spec": "..."}).
"""

import json

MAX_LINES = 150
intent = args.get("intent") or "intent/ (most recent file)"
spec = args.get("spec") or "spec.md"

ANGLES = [
    "smallest-correct-change: minimum diff that satisfies every spec behavior; reuse before building",
    "risk-first: order work so the riskiest integration is proven first; design for rollback",
    "maintainability: optimize for the next ten changes to this area, not just this one",
]

PLAN_SCHEMA = {
    "type": "object",
    "properties": {
        "plan": {"type": "string", "description": "complete plan.md markdown per templates/plan.md"},
        "riskiest_step": {"type": "string"},
    },
    "required": ["plan", "riskiest_step"],
}

SCORE_SCHEMA = {
    "type": "object",
    "properties": {
        "score": {"type": "number", "description": "0-10"},
        "weaknesses": {"type": "array", "items": {"type": "string"}},
        "strongest_idea": {"type": "string"},
    },
    "required": ["score", "weaknesses", "strongest_idea"],
}


def line_count(text):
    return len(text.splitlines()) if text else 0


async def draft_and_judge(idx_angle):
    idx, angle = idx_angle
    draft = await agent(
        f"Read {intent} and {spec}, then draft plan.md (format: templates/plan.md) from this angle: {angle}.\n"
        f"Keep plan.md <= {MAX_LINES} lines: omit code snippets and restated spec text.\n"
        f"Ground it in the real repo: verify file paths and integration points. "
        f"Name files in order, tests per spec behavior, risks, and rejected options.",
        schema=PLAN_SCHEMA,
        role=f"Draft {idx + 1} ({angle.split(':')[0]})",
        type_name="research",
    )
    if not draft or not draft.get("plan"):
        return None
    score = await agent(
        f"Judge this implementation plan against {spec}: feasibility in this repo, risk handling, "
        f"test coverage per spec behavior, and whether a stranger could implement from it alone. "
        f"A plan over {MAX_LINES} lines, or one that carries code the implementer would write anyway, is weaker for it.\n\n"
        f"{draft['plan']}",
        schema=SCORE_SCHEMA,
        role=f"Judge {idx + 1}",
        type_name="research",
        model="flash",
    )
    if not score:
        return None
    return {**draft, **score, "angle": angle}


phase("Draft & Judge")
judged = [r for r in await parallel(list(enumerate(ANGLES)), draft_and_judge) if r]
if not judged:
    print(json.dumps({"error": "All drafts failed."}))
else:
    ranked = sorted(judged, key=lambda p: p["score"], reverse=True)
    winner = ranked[0]
    scores = [{"angle": p["angle"], "score": p["score"]} for p in ranked]
    log(f"Winner: {winner['angle']} ({winner['score']}/10)")

    phase("Synthesize")
    runners_up = "\n".join(
        f"RUNNER-UP ({p['score']}/10, angle: {p['angle']}) — strongest idea: {p['strongest_idea']}"
        for p in ranked[1:]
    )
    weaknesses = json.dumps([w for p in ranked for w in p.get("weaknesses", [])])
    final = await agent(
        f"Synthesize the final plan.md (format: templates/plan.md). Base it on the winning plan, graft in the "
        f"runners-up ideas worth keeping, and fix the judges' weaknesses. Keep it <= {MAX_LINES} lines. "
        f"Output complete plan.md markdown only.\n\n"
        f"WINNER ({winner['score']}/10, angle: {winner['angle']}):\n{winner['plan']}\n\n"
        f"{runners_up}\n\nWEAKNESSES TO FIX: {weaknesses}",
        schema={"type": "string"},
        role="Synthesize plan.md",
        type_name="research",
    )

    plan = final or winner["plan"]
    lines = line_count(plan)
    if lines > MAX_LINES:
        log(f"plan is {lines} lines, over limit of {MAX_LINES}; tightening once")
        tight = await agent(
            f"This plan.md is {lines} lines and the limit is {MAX_LINES}. Cut it to fit. Keep every step, test, "
            f"risk and open question; remove code, restated spec text and explanation a competent implementer does "
            f"not need. Output complete plan.md markdown only.\n\n{plan}",
            schema={"type": "string"},
            role="Tighten plan.md",
            type_name="research",
            model="flash",
        )
        if tight and line_count(tight) < lines:
            plan = tight
            lines = line_count(plan)

    over_limit = lines > MAX_LINES
    if over_limit:
        log(f"plan is still {lines} lines; shorten it by hand before accepting it")

    print(json.dumps({
        "plan_md": plan,
        "lines": lines,
        "overLimit": over_limit,
        "synthesized": bool(final),
        "scores": scores,
    }, indent=2))
