// Logic tests for workflows/plan-panel.js with stubbed agents (no tokens spent).
//   node scripts/test-plan-panel.mjs
// Run after any edit to the workflow.
import { readFileSync } from 'node:fs'
const src = readFileSync(new URL('../workflows/plan-panel.js', import.meta.url), 'utf8').replace(/^export const meta/m, 'const meta')
const AsyncFn = Object.getPrototypeOf(async function () {}).constructor
const run = async (agentImpl, a) => {
  const calls = [], logs = []
  const agent = async (prompt, opts = {}) => { calls.push({ prompt, opts }); return agentImpl(prompt, opts) }
  // Same contract as the Workflow runtime: each item runs through every stage with
  // (previous result, item, index); a stage that throws drops the item to null.
  const pipeline = async (items, ...stages) => Promise.all(items.map(async (item, i) => {
    let prev = item
    for (const stage of stages) { try { prev = await stage(prev, item, i) } catch { return null } }
    return prev
  }))
  const fn = new AsyncFn('agent', 'parallel', 'pipeline', 'phase', 'log', 'args', src)
  const out = await fn(agent, null, pipeline, () => {}, m => logs.push(m), a)
  return { out, calls, logs }
}
let fails = 0
const ok = (c, msg) => { console.log((c ? '  ok    ' : '  FAIL  ') + msg); if (!c) fails++ }
const text = n => Array.from({ length: n }, (_, i) => 'line ' + (i + 1)).join('\n')
// A stub panel: drafts named by angle, judge scores given per draft number, then `rest`
// answers the synthesize and tighten calls by label.
const panel = ({ scores = [6, 9, 7], drafts = [true, true, true], rest }) => (p, o) => {
  const [kind, n] = (o.label || '').split(':')
  if (kind === 'draft') return drafts[n - 1] ? { plan: 'DRAFT ' + n, riskiest_step: 'r' } : null
  if (kind === 'judge') return scores[n - 1] == null ? null : { score: scores[n - 1], weaknesses: ['w' + n], strongest_idea: 'idea ' + n }
  return rest(o.label, p)
}

console.log('a plan inside the limit')
{
  const { out, calls, logs } = await run(panel({ rest: () => text(120) }))
  ok(calls.length === 7 && calls.filter(c => c.opts.phase === 'Draft').length === 3 && calls.filter(c => c.opts.phase === 'Judge').length === 3, '3 drafts, 3 judges, 1 synthesis')
  ok(out.lines === 120 && out.overLimit === false && out.synthesized === true && out.plan_md === text(120), 'returned as is, with its line count')
  ok(out.scores[0].score === 9 && out.scores[0].angle.startsWith('risk-first') && logs.some(l => l.startsWith('Winner: risk-first')), 'highest score wins')
  const synth = calls.find(c => c.opts.label === 'synthesize').prompt
  ok(synth.includes('WINNER (9/10') && synth.includes('DRAFT 2') && synth.includes('idea 1') && synth.includes('"w3"'), 'synthesis gets the winner, the runners-up ideas and every weakness')
  ok(calls.filter(c => c.opts.phase === 'Draft').every(c => c.prompt.includes('At most 150 lines')) && synth.includes('At most 150 lines'), 'drafts and synthesis are told the limit')
  ok(calls.filter(c => c.opts.phase === 'Judge').every(c => c.prompt.includes('over 150 lines')), 'judges mark an over-long plan down')
}

console.log('a plan over the limit')
{
  const fixed = await run(panel({ rest: label => label === 'tighten' ? text(140) : text(324) }))
  ok(fixed.calls.length === 8 && fixed.calls[7].opts.label === 'tighten' && fixed.calls[7].prompt.includes('324 lines'), 'one tightening agent, told the count')
  ok(fixed.out.lines === 140 && fixed.out.overLimit === false && fixed.out.plan_md === text(140), 'the tightened plan is returned')
  ok(fixed.logs.includes('plan is 324 lines, over the limit of 150; tightening once'), 'logged')
  const partly = await run(panel({ rest: label => label === 'tighten' ? text(200) : text(324) }))
  ok(partly.out.lines === 200 && partly.out.overLimit === true && partly.calls.length === 8, 'shorter but still over: kept, flagged overLimit, no second pass')
  ok(partly.logs.includes('plan is still 200 lines; shorten it by hand before accepting it'), 'logged for the human')
  const dead = await run(panel({ rest: label => label === 'tighten' ? null : text(324) }))
  ok(dead.out.lines === 324 && dead.out.overLimit === true && dead.out.plan_md === text(324), 'tightening agent dies: the long plan is kept and flagged')
  const longer = await run(panel({ rest: label => label === 'tighten' ? text(400) : text(324) }))
  ok(longer.out.lines === 324 && longer.out.overLimit === true, 'tightening made it longer: the original is kept')
}

console.log('maxLines')
{
  const small = await run(panel({ rest: label => label === 'tighten' ? text(40) : text(120) }), { maxLines: 50 })
  ok(small.calls.length === 8 && small.out.lines === 40 && small.calls[0].prompt.includes('At most 50 lines'), 'args.maxLines replaces the default everywhere')
  const bad = await run(panel({ rest: () => text(120) }), { maxLines: 0 })
  ok(bad.calls.length === 7 && bad.out.overLimit === false && bad.calls[0].prompt.includes('At most 150 lines'), 'a maxLines that is not a positive whole number falls back to 150')
}

console.log('agents that die')
{
  const none = await run(panel({ drafts: [false, false, false], rest: () => text(10) }))
  ok(none.out.error && none.calls.length === 3, 'every draft dies: an error, no judges, no synthesis')
  const one = await run(panel({ drafts: [true, false, true], scores: [6, 9, null], rest: () => text(10) }))
  ok(one.out.scores.length === 1 && one.out.scores[0].score === 6 && one.calls.length === 6, 'a dead draft and a dead judge are dropped; the plan comes from what is left')
  const noSynth = await run(panel({ rest: () => null }))
  ok(noSynth.out.plan_md === 'DRAFT 2' && noSynth.out.synthesized === false && noSynth.logs.includes('synthesis failed; returning the winning draft unsynthesized'), 'synthesis dies: the winning draft is returned and marked unsynthesized')
}
console.log(fails ? `${fails} failed` : 'all passed'); process.exit(fails ? 1 : 0)
