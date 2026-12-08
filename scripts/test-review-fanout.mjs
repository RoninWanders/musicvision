// Logic tests for workflows/review-fanout.js with stubbed agents (no tokens spent).
//   node scripts/test-review-fanout.mjs
// Run after any edit to the workflow.
import { readFileSync } from 'node:fs'
const src = readFileSync(new URL('../workflows/review-fanout.js', import.meta.url), 'utf8').replace(/^export const meta/m, 'const meta')
const AsyncFn = Object.getPrototypeOf(async function () {}).constructor
const run = async (agentImpl, a = {}) => {
  const calls = [], logs = []
  const agent = async (prompt, opts) => { calls.push({ prompt, opts }); return agentImpl(prompt, opts) }
  // Same contract as the Workflow runtime: a thunk that throws or rejects resolves to null.
  const parallel = async thunks => Promise.all(thunks.map(async t => { try { return await t() } catch { return null } }))
  const fn = new AsyncFn('agent', 'parallel', 'pipeline', 'phase', 'log', 'args', src)
  const out = await fn(agent, parallel, null, () => {}, m => logs.push(m), a)
  return { out, calls, logs }
}
let fails = 0
const ok = (c, msg) => { console.log((c ? '  ok    ' : '  FAIL  ') + msg); if (!c) fails++ }
const F = (file, line, severity, claim, verdict = 'confirmed') => ({ file, line, verdict, severity, claim, scenario: 's' })

const reviews = {
  correctness: [F('/home/x/repo/src/oms/a.py', 117, 'blocker', 'stop collar uses synthetic BBO'), F('src/oms/a.py', 176, 'major', 'no plan.md')],
  'spec-drift': [F('src/oms/a.py', 35, 'major', 'no spec.md or plan.md'), F('src/gw/s.py', 447, 'major', 'price defaults to 20450')],
  security: [F('src/oms/a.py', 116, null, 'collar checked against own stop_px', 'needs-validation'), F('lib/src/x.py', 3, 'nit', 'naming'),
             F('src/gw/index.html', 1682, null, 'REJECTED: new fields use textContent', 'rejected')],
  tests: [F('src/oms/a.py', 289, 'major', 'trigger guard untested')],
}
const skeptic = (prompt, lensVerdicts) => {
  const f = JSON.parse(prompt.slice(prompt.indexOf('{')))
  const lens = prompt.match(/Lens: ([a-z ]+)\./)[1]
  return lensVerdicts(f, lens)
}
const base = (prompt, opts) => {
  if (opts.phase === 'Review') return { findings: reviews[opts.label.split(':')[1]] }
  if (opts.phase === 'Merge') {
    // ids per listing order: 0 blocker117, 1 noplan, 2 nospec, 3 price, 4 nv116, 5 nit, 6 trigger
    return { groups: [{ ids: [0, 4] }, { ids: [1, 2] }, { ids: [3] }, { ids: [5, 5] }, { ids: [99] }] } // drops 6, repeats 5, bogus 99
  }
}
// Helpers for the focused cases below: passes named in `map` return its value (null = the
// pass died), the rest return no findings; the merge stub keeps every finding separate.
const passes = (map, rest) => (p, o) => o.phase === 'Review'
  ? (o.label.split(':')[1] in map ? map[o.label.split(':')[1]] : { findings: [] })
  : rest(p, o)
const solo = p => ({ groups: Array.from({ length: +p.match(/Below are (\d+)/)[1] }, (_, i) => ({ ids: [i] })) })
const real = { verdict: 'real', evidence: ['x:1'], reason: 'r' }
const refuted = { verdict: 'refuted', evidence: [], reason: 'guarded' }

console.log('merge + verify')
{
  const { out, calls, logs } = await run((p, o) => o.phase === 'Verify'
    ? skeptic(p, (f, lens) =>
        f.claim.startsWith('stop collar') ? ({ reachability: { verdict: 'real', evidence: ['a:1'], severity: 'major', reason: 'r' }, intent: { verdict: 'by-design', evidence: ['a:100'], reason: 'docstring' }, impact: { verdict: 'by-design', evidence: ['a:100'], reason: 'r' } })[lens]
        : f.claim === 'no plan.md' ? { verdict: 'refuted', evidence: [], reason: 'process, not code' }
        : f.claim.startsWith('price') ? { verdict: 'real', evidence: ['s:447'], severity: 'major', reason: 'r' }
        : { verdict: 'real', evidence: ['a:289'], severity: 'nit', reason: 'r' })
    : base(p, o))
  const r = out
  ok(calls.filter(c => c.opts.phase === 'Merge').length === 1, 'one merge agent')
  ok(logs.some(l => l === 'merged 7 findings into 5'), 'groups: 7 -> 5 (dropped id 6 kept, repeat and bogus ids ignored)')
  ok(r.byDesign.length === 1 && r.byDesign[0].alsoReported.length === 1 && r.byDesign[0].file === 'src/oms/a.py', 'blocker + its needs-validation twin merged, 2/3 by-design -> byDesign, absolute path trimmed')
  ok(r.needsValidation.length === 0, 'merged needs-validation twin not reported twice')
  ok(r.killed.length === 1 && r.killed[0].claim === 'no plan.md', 'no-plan/no-spec merged into one, then killed')
  ok(r.killed[0].alsoReported.length === 1 && r.killed[0].alsoReported[0].claim === 'no spec.md or plan.md' && r.killed[0].passes.length === 2, 'killed group keeps its merged twin and both passes')
  ok(r.confirmed.length === 2, 'price and trigger confirmed')
  ok(r.confirmed.find(c => c.claim.startsWith('trigger')).severity === 'nit', 'skeptic re-rates major -> nit')
  ok(r.nits.length === 1 && r.nits[0].file === 'lib/src/x.py', 'relative path left alone')
  ok(r.failedPasses.length === 0 && r.disputed.length === 0, 'no failed passes, nothing disputed')
  const v = calls.filter(c => c.opts.phase === 'Verify')
  ok(v.every(c => c.opts.agentType === 'skeptic' && c.opts.effort === 'high'), 'skeptics: agentType skeptic, effort high')
  ok(v.filter(c => c.opts.label.includes('a.py')).length === 3 + 1 + 1, '3 lenses for the blocker, 1 per major')
  ok(new Set(v.filter(c => /stop collar/.test(c.prompt)).map(c => c.prompt.match(/Lens: (\w+)/)[1])).size === 3, 'blocker lenses are distinct')
  ok(calls.every(c => ['code-reviewer', 'security-reviewer', 'finding-merger', 'skeptic'].includes(c.opts.agentType)), 'every agent is a read-only kit subagent, the merge agent included')
}

console.log('rejected coverage records and security scope')
{
  const { out, calls, logs } = await run((p, o) => o.phase === 'Verify' ? real : base(p, o))
  ok(out.rejected.length === 1 && out.rejected[0].file === 'src/gw/index.html', 'rejected item returned as coverage')
  ok(!JSON.stringify([out.confirmed, out.needsValidation, out.nits, out.unverified]).includes('textContent'), 'rejected item is not reported as a finding')
  ok(!calls.find(c => c.opts.phase === 'Merge').prompt.includes('textContent'), 'rejected item is kept out of merging')
  ok(logs.includes('1 checked-and-refuted items kept as coverage, not findings'), 'logged')
  const sec = calls.find(c => c.opts.label === 'review:security').prompt
  ok(/every file the diff changes read in full/.test(sec) && /innerHTML/.test(sec), 'security brief covers whole changed files and existing sinks')
  const only = await run(passes({ security: { findings: [F('a.py', 1, null, 'ok', 'rejected')] } }, () => null))
  ok(only.out.note === 'No findings from the four passes.' && only.out.rejected.length === 1 && only.out.confirmed.length === 0, 'only rejected items: early exit still returns coverage')
}

console.log('a pass that dies is reported, never read as clean')
{
  const one = await run(passes({ security: null, tests: { findings: [F('src/a.py', 1, 'nit', 'naming')] } }, () => real))
  ok(one.out.failedPasses.length === 1 && one.out.failedPasses[0] === 'security', 'failedPasses names the dead security pass')
  ok(one.logs.some(l => l.startsWith('INCOMPLETE REVIEW') && l.includes('security')), 'logged as an incomplete review')
  const quiet = await run(passes({ security: null }, () => real))
  ok(quiet.out.failedPasses.length === 1 && /^Incomplete/.test(quiet.out.note), 'no findings + a dead pass: note says incomplete')
  const none = await run(() => null)
  ok(none.out.failedPasses.length === 4 && none.out.note === 'No review ran: all four passes failed.', 'all four dead: says no review ran')
  ok(Array.isArray(none.out.confirmed) && Array.isArray(none.out.killed) && Array.isArray(none.out.disputed), 'early exit returns the same buckets as a full run')
}

console.log('confirmed finding with no severity')
{
  const noSev = { file: 'src/a.py', line: 1, verdict: 'confirmed', claim: 'no severity given', scenario: 's' }
  const { out, calls, logs } = await run(passes({ correctness: { findings: [noSev, F('src/b.py', 2, 'major', 'normal major')] } },
    (p, o) => o.phase === 'Merge' ? solo(p) : real))
  const kept = out.confirmed.find(c => c.claim === 'no severity given')
  ok(out.confirmed.length === 2 && kept && kept.severity === 'major' && kept.severityAssumed === true, 'kept, verified as a major, flagged severityAssumed')
  ok(calls.filter(c => c.opts.phase === 'Verify').length === 2, 'one skeptic each')
  ok(logs.includes('1 confirmed findings came back with no severity; treated as major'), 'logged')
}

console.log('blocker vote patterns')
{
  const bucket = async votes => {
    const { out } = await run(passes({ security: { findings: [F('src/a.py', 1, 'blocker', 'auth bypass')] } },
      p => votes[['reachability', 'intent', 'impact'].indexOf(p.match(/Lens: (\w+)/)[1])]))
    return ['confirmed', 'byDesign', 'disputed', 'killed', 'unverified'].find(k => out[k].length)
  }
  const byDesign = { verdict: 'by-design', evidence: ['adr:1'], reason: 'documented' }
  ok(await bucket([real, real, byDesign]) === 'confirmed', 'real / real / by-design -> confirmed')
  ok(await bucket([real, byDesign, byDesign]) === 'byDesign', 'real / by-design / by-design -> byDesign')
  ok(await bucket([refuted, refuted, byDesign]) === 'byDesign', 'refuted / refuted / by-design -> byDesign (no real vote, one cited record)')
  ok(await bucket([real, refuted, refuted]) === 'killed', 'real / refuted / refuted -> killed')
  ok(await bucket([real, byDesign, refuted]) === 'disputed', 'real / by-design / refuted -> disputed, not by-design')
  ok(await bucket([real, null, refuted]) === 'disputed', 'real / dead skeptic / refuted -> disputed, not killed')
  ok(await bucket([null, null, null]) === 'unverified', 'all skeptics dead -> unverified')
}

console.log('merge agent fails')
{
  const { out, logs } = await run((p, o) => o.phase === 'Merge' ? null : o.phase === 'Verify' ? real : base(p, o))
  ok(logs.includes('merge agent failed; findings are not merged'), 'logged')
  ok(out.confirmed.length === 5 && out.needsValidation.length === 1, 'all findings kept unmerged')
}

console.log('every skeptic dies')
{
  const { out } = await run((p, o) => o.phase === 'Verify' ? null : base(p, o))
  ok(out.confirmed.length === 0 && out.unverified.length === 4 && out.killed.length === 0, 'returned as unverified, not killed')
}

console.log('maxVerify')
{
  const stub = passes({ tests: { findings: [F('src/a.py', 1, 'major', 'x')] } }, () => real)
  const zero = await run(stub, { maxVerify: 0 })
  ok(!zero.calls.some(c => c.opts.phase === 'Verify') && zero.out.unverified.length === 1 && zero.out.confirmed.length === 0, 'maxVerify 0: no skeptics, finding returned unverified')
  const dflt = await run(stub)
  ok(dflt.calls.filter(c => c.opts.phase === 'Verify').length === 1 && dflt.out.confirmed.length === 1, 'default: verified')
  ok(!dflt.calls.some(c => c.opts.phase === 'Merge'), 'one finding: no merge agent')
}

console.log('absolute paths')
{
  const nits = files => passes({ tests: { findings: files.map((f, i) => F(f, i + 1, 'nit', 'n' + i)) } }, (p, o) => o.phase === 'Merge' ? solo(p) : real)
  const fileOf = (r, i) => r.out.nits.find(n => n.claim === 'n' + i).file
  const given = await run(nits(['/home/u/repo/cmd/main.go', '/home/u/repo/README.md']), { root: '/home/u/repo/' })
  ok(fileOf(given, 0) === 'cmd/main.go' && fileOf(given, 1) === 'README.md', 'args.root trims any path under the root')
  const inferred = await run(nits(['/r/src/a.py', 'src/a.py', 'a.py', '/r/cmd/main.go']))
  ok(fileOf(inferred, 0) === 'src/a.py' && fileOf(inferred, 3) === 'cmd/main.go', 'root inferred from a file cited both ways; a bare filename does not shorten it')
  const unknown = await run(nits(['/home/u/src/myrepo/pkg/a.py', 'other/b.py']))
  ok(fileOf(unknown, 0) === '/home/u/src/myrepo/pkg/a.py' && unknown.logs.some(l => l.includes('absolute paths')), 'no root known: path left as cited and logged, never guessed')
}

console.log('verification order when the cap bites')
{
  // Listing ids: 0 owner check (correctness), 1 and 2 the limit (two passes), 3 the tests-only
  // blocker. The merge stub returns the tests-only blocker first, to prove the sort moves it.
  const stub = passes({
    correctness: { findings: [F('src/a.py', 1, 'blocker', 'share has no owner check'), F('src/b.py', 2, 'major', 'limit is 500')] },
    'spec-drift': { findings: [F('src/b.py', 2, 'major', 'limit 500, spec says 50')] },
    tests: { findings: [F('tests/t.py', 9, 'blocker', 'no test for the owner check'), F('tests/t.py', 20, 'major', 'no test for delete twice')] },
  }, (p, o) => o.phase === 'Merge' ? { groups: [{ ids: [3] }, { ids: [4] }, { ids: [0] }, { ids: [1, 2] }] } : real)
  const skeptics = r => r.calls.filter(c => c.opts.phase === 'Verify').length
  const three = await run(stub, { maxSkeptics: 3 })
  ok(skeptics(three) === 3 && three.out.confirmed.length === 1 && three.out.confirmed[0].claim === 'share has no owner check', 'budget 3: the code defect takes it, ahead of the tests-only blocker')
  ok(three.out.unverified.map(u => u.claim).join('|') === 'no test for the owner check|limit is 500|no test for delete twice', 'the rest: severity first, tests-only last within a severity')
  ok(three.out.unverified.every(u => u.why === 'over the budget of 3 skeptics'), 'each says why: over the budget')
  ok(three.logs.includes('3 findings over the budget of 3 skeptics are returned unverified'), 'logged')
  const four = await run(stub, { maxSkeptics: 4 })
  ok(skeptics(four) === 4 && four.out.confirmed.map(c => c.claim).join('|') === 'share has no owner check|limit is 500', 'budget 4: the second blocker does not fit, so the next major takes the last skeptic')
  const six = await run(stub, { maxSkeptics: 6 })
  ok(skeptics(six) === 6 && six.out.confirmed.every(c => c.severity === 'blocker'), 'budget 6: both blockers before any major')
  const dflt = await run(stub)
  ok(skeptics(dflt) === 8 && dflt.out.unverified.length === 0, 'default budget of 30: all four verified with 3 + 3 + 1 + 1 skeptics')
  const none = await run(stub, { maxSkeptics: 0 })
  ok(skeptics(none) === 0 && none.out.unverified.length === 4, 'budget 0: no skeptics')
  const capped = await run(stub, { maxVerify: 1 })
  ok(skeptics(capped) === 3 && capped.out.unverified.every(u => u.why === 'over the maxVerify cap of 1'), 'maxVerify still caps findings and is named in why')
  const dead = await run(passes({ tests: { findings: [F('src/a.py', 1, 'major', 'x')] } }, () => null))
  ok(dead.out.unverified.length === 1 && dead.out.unverified[0].why === 'no skeptic returned a verdict', 'a finding whose skeptic died says so instead')
}

console.log('one skeptic cannot create a blocker')
{
  const blocker = { ...real, severity: 'blocker' }, major = { ...real, severity: 'major' }
  // The first skeptic (lens "reachability and intent") rates the major a blocker; `extra`
  // gives the answers of the two lenses added after it, [impact, intent].
  const raise = async (first, extra) => {
    const { out, calls, logs } = await run(passes({ security: { findings: [F('src/a.py', 211, 'major', 'order id overwritten')] } },
      p => { const lens = p.match(/Lens: ([a-z ]+)\./)[1]; return lens === 'reachability and intent' ? first : extra[['impact', 'intent'].indexOf(lens)] }))
    const bucket = ['confirmed', 'byDesign', 'disputed', 'killed', 'unverified'].find(k => out[k].length)
    return { bucket, f: out[bucket][0], skeptics: calls.filter(c => c.opts.phase === 'Verify'), logs }
  }
  const same = await raise(major, [])
  ok(same.skeptics.length === 1 && same.f.severity === 'major' && !same.f.raised, 'skeptic agrees it is a major: one skeptic, as before')
  const up = await raise(blocker, [blocker, major])
  ok(up.skeptics.length === 3 && up.skeptics.slice(1).map(c => c.prompt.match(/Lens: (\w+)/)[1]).join() === 'impact,intent', 'skeptic says blocker: impact and intent lenses are added')
  ok(up.skeptics.slice(1).every(c => JSON.parse(c.prompt.slice(c.prompt.indexOf('{'))).severity === 'blocker'), 'they are asked about it as a blocker')
  ok(up.bucket === 'confirmed' && up.f.severity === 'blocker' && up.f.claimedSeverity === 'major' && up.f.raised === true && up.f.votes.length === 3, 'two of three say blocker: confirmed as a blocker, flagged raised')
  ok(up.logs.includes('1 majors were rated blocker by their skeptic and got two more lenses'), 'logged')
  const stay = await raise(blocker, [major, major])
  ok(stay.bucket === 'confirmed' && stay.f.severity === 'major' && stay.f.votes.length === 3, 'the other two say major: stays a major')
  const alone = await raise(blocker, [null, null])
  ok(alone.bucket === 'confirmed' && alone.f.severity === 'major' && alone.f.votes.length === 1, 'both added skeptics die: one vote cannot make it a blocker')
  const pair = await raise(blocker, [blocker, null])
  ok(pair.f.severity === 'blocker' && pair.f.votes.length === 2, 'one added skeptic dies, the other says blocker: two votes, blocker')
  const out = await raise(blocker, [refuted, refuted])
  ok(out.bucket === 'killed', 'the two added skeptics refute it: killed by the majority')
  const split = await raise(blocker, [refuted, { verdict: 'by-design', evidence: ['adr:1'], reason: 'documented' }])
  ok(split.bucket === 'disputed', 'real / refuted / by-design after the raise: disputed')
}
console.log(fails ? `${fails} failed` : 'all passed'); process.exit(fails ? 1 : 0)
