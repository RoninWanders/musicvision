// plan-panel — for wide/high-risk changes where one plan anchors too hard.
// Three independent plan drafts from different angles, judged, synthesized into a plan.md draft.
// Run via the Workflow tool: { scriptPath: "workflows/plan-panel.js",
//   args: { intent: "intent/feature-x.md", spec: "spec.md" } }
// Optional args:
//   maxLines  the longest plan.md accepted (default 150, the limit in templates/plan.md)
// 7 agents, 8 when the synthesized plan is over maxLines and gets one tightening pass.
// For routine changes use the `planner` subagent alone — this panel is for decisions
// that are expensive to reverse.
//
// Read `overLimit` in the result: true means the plan is still too long after tightening
// and a human shortens it before accepting it.

export const meta = {
  name: 'plan-panel',
  description: 'Three independent implementation plans, judged, synthesized into a plan.md draft',
  phases: [
    { title: 'Draft', detail: 'three planners, blind to each other' },
    { title: 'Judge', detail: 'score each against the spec' },
    { title: 'Synthesize', detail: 'winner + grafted ideas -> plan.md, tightened if too long' },
  ],
}

const intent = (args && args.intent) || 'intent/ (most recent file)'
const spec = (args && args.spec) || 'spec.md'
const MAX_LINES = args && Number.isInteger(args.maxLines) && args.maxLines > 0 ? args.maxLines : 150
// Every build session reads plan.md, so its length is a cost paid many times.
const LIMIT = `At most ${MAX_LINES} lines. Say what changes and why, not the code: a signature or a query is enough. ` +
  `One line per test. A question the spec leaves open is one line under Open questions, not resolved in the plan.`
const lineCount = s => String(s || '').trim().split('\n').length

const ANGLES = [
  'smallest-correct-change: minimum diff that satisfies every spec behavior; reuse before building',
  'risk-first: order work so the riskiest integration is proven first; design for rollback',
  'maintainability: optimize for the next ten changes to this area, not just this one',
]

const PLAN = {
  type: 'object',
  properties: {
    plan: { type: 'string', description: `complete plan.md markdown per templates/plan.md, at most ${MAX_LINES} lines` },
    riskiest_step: { type: 'string' },
  },
  required: ['plan', 'riskiest_step'],
}

const SCORE = {
  type: 'object',
  properties: {
    score: { type: 'number', description: '0-10' },
    weaknesses: { type: 'array', items: { type: 'string' } },
    strongest_idea: { type: 'string' },
  },
  required: ['score', 'weaknesses', 'strongest_idea'],
}

// Draft -> judge as a pipeline: each draft is scored as soon as it lands.
const judged = (await pipeline(
  ANGLES,
  (angle, _, i) => agent(
    `Read ${intent} and ${spec}, then draft plan.md (format: templates/plan.md) from this angle: ${angle}.\n` +
    `Ground it in the real repo: verify file paths with Glob, integration points with Grep. ` +
    `Name files in order, tests per spec behavior, risks, and rejected options. ${LIMIT}`,
    { label: `draft:${i + 1}`, phase: 'Draft', schema: PLAN }
  ),
  (draft, angle, i) => draft && agent(
    `Judge this implementation plan against ${spec}: feasibility in this repo, risk handling, ` +
    `test coverage per spec behavior, and whether a stranger could implement from it alone. ` +
    `A plan over ${MAX_LINES} lines, or one that carries code the implementer would write anyway, is weaker for it.\n\n${draft.plan}`,
    { label: `judge:${i + 1}`, phase: 'Judge', schema: SCORE, effort: 'low' }
  ).then(s => s && { ...draft, ...s, angle })
)).filter(Boolean)

if (!judged.length) return { error: 'All drafts failed — check journal.jsonl.' }
const ranked = [...judged].sort((a, b) => b.score - a.score)
const scores = ranked.map(p => ({ angle: p.angle, score: p.score }))
log(`Winner: ${ranked[0].angle} (${ranked[0].score}/10)`)

const final = await agent(
  `Synthesize the final plan.md (format: templates/plan.md). Base it on the winning plan, graft in the ` +
  `runners-up ideas worth keeping, and fix the judges' weaknesses. ${LIMIT} Output complete plan.md markdown only.\n\n` +
  `WINNER (${ranked[0].score}/10, angle: ${ranked[0].angle}):\n${ranked[0].plan}\n\n` +
  ranked.slice(1).map(p => `RUNNER-UP (${p.score}/10, angle: ${p.angle}) — strongest idea: ${p.strongest_idea}`).join('\n') +
  `\n\nWEAKNESSES TO FIX: ${JSON.stringify(ranked.flatMap(p => p.weaknesses))}`,
  { label: 'synthesize', phase: 'Synthesize' }
)
// Synthesis died: the winning draft is still a usable plan. Say which one the caller got.
if (!final) log('synthesis failed; returning the winning draft unsynthesized')
let plan = final || ranked[0].plan
let lines = lineCount(plan)

// The limit is asked for in every prompt and checked here, because asking is not enough:
// grafting ideas and fixing weaknesses both add lines. One tightening pass, then report.
if (lines > MAX_LINES) {
  log(`plan is ${lines} lines, over the limit of ${MAX_LINES}; tightening once`)
  const tight = await agent(
    `This plan.md is ${lines} lines and the limit is ${MAX_LINES}. Cut it to fit. Keep every step, test, risk and open ` +
    `question; remove code, restated spec text and explanation a competent implementer does not need. ` +
    `Output complete plan.md markdown only.\n\n${plan}`,
    { label: 'tighten', phase: 'Synthesize', effort: 'low' }
  )
  if (tight && lineCount(tight) < lines) { plan = tight; lines = lineCount(tight) }
}
const overLimit = lines > MAX_LINES
if (overLimit) log(`plan is still ${lines} lines; shorten it by hand before accepting it`)

return { plan_md: plan, lines, overLimit, synthesized: Boolean(final), scores }
