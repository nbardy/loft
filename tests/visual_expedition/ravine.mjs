// Run the installed Buddies authoring API against synthetic steps and a virtual clock.
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { mkdtempSync, readFileSync, readdirSync, rmSync } from 'node:fs';
import { createRequire } from 'node:module';
import { homedir, tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { mock } from 'node:test';
import { setImmediate as settle } from 'node:timers/promises';
const require = createRequire(join(homedir(), 'git/buddies/package.json'));
await import(require.resolve('tsx'));
const { loadWorkflow, normalizeContract, runInContext } = require('./server/src/expedition/author.ts');
const { modelOf } = require('./server/src/expedition/call.ts');
const plan = await loadWorkflow(resolve('tools/loft-verify/visual_expedition/ravine.workflow.ts'));
const contract = normalizeContract(plan, process.cwd());
const sha = (s) => createHash('sha1').update(s).digest('hex');
const base = sha('base'),
  diagnostic = sha('control');
const scope = { geometry: 'banks', lighting: 'field', materials: 'pool', composition: 'valley' };
const key = { HA: 'Hcontrol', HB: 'Hcandidate', HC: 'Ravine', WA: 'Wcandidate', WB: 'Wcontrol' };
const note = {
  cause: 'observation',
  intervention: 'experiment',
  predictionWithUnits: '1m',
  failure: 'wrong direction',
};
const minute = 60_000;
assert.deepEqual(contract.budget, { usd: 40_000, hours: 2 });
assert.equal(contract.pools.capture, 1);

async function simulate(test) {
  const dir = mkdtempSync(join(tmpdir(), 'loft-async-'));
  const ledger = () => JSON.parse(readFileSync(join(dir, 'ledger.json')));
  const calls = [],
    receipts = new Map();
  let cost = 0,
    paused = false;
  const slow = Promise.withResolvers();
  const action = test === 'spawn' ? 'SPAWN' : test === 'retire' ? 'RETIRE' : 'REDIRECT';
  async function respond(c) {
    const pass = (out, commit = base) => ({ t: 'passed', ref: { id: c.key, commit, base }, out });
    const [lane, n, stage, judge] = c.key.split('/');
    const id = lane + '/' + n;
    if (c.t === 'command') {
      assert.deepEqual(c.needs, ['capture']);
      assert.deepEqual(c.inputs, {});
      if (test === 'control failure' || (test === 'failed lane' && lane === 'geometry'))
        return { t: 'errored', why: 'queue timed out' };
      if (c.key !== 'control')
        assert.equal(
          c.command,
          'node tools/loft-verify/visual_expedition/capture.mjs round-abcdef ' + lane + ' ' + sha(id),
        );
      const mask = test === 'bad labels' && lane === 'geometry' ? { ...key, WA: key.WB } : key;
      return pass({
        id: 'round-abcdef',
        dir,
        base,
        scope,
        panel: c.key === 'control' ? diagnostic : sha('panel/' + id),
        key: c.key === 'control' ? {} : mask,
      });
    }
    modelOf(c.by);
    assert(!c.web && !c.agents);
    const assessment = {
      choice: test === 'early pivot' ? 'PIVOT' : 'PROBE',
      reason: 'prior rationale',
      alternative: 'camera test',
    };
    switch (lane) {
      case 'diagnose':
        assert.doesNotMatch(c.brief, /RECEIPTS|opportunityCost/);
        return pass({ ...assessment, protect: 'falls', problems: scope });
      case 'strategy':
        assert.match(c.brief, /RECEIPTS/);
        return pass({
          ...assessment,
          choice:
            test === 'missing strategy' ? 'NEED_EVIDENCE' : test === 'dispute' ? 'PIVOT' : assessment.choice,
          opportunityCost: 'risk',
          stopRule: 'stop at two',
          objections: scope,
        });
      case 'resolve':
        return pass(assessment);
      case 'theory':
        return pass(
          stage === 'derive'
            ? { claim: 'math', check: 'counterexample', consequence: 'drop' }
            : { verdict: 'REJECT', reason: 'units' },
        );
      case 'redteam':
        return pass({ claim: 'claim', check: 'challenge', consequence: 'redirect' });
      case 'director':
        return pass({ lane: 'geometry', action, reason: 'review', instruction: 'new mechanism' });
    }
    assert(Object.hasOwn(scope, lane));
    if (stage === 'research') {
      if (n === '1') assert.equal(c.baseCommit, diagnostic);
      else {
        const previous = lane + '/' + (Number(n) - 1);
        assert.equal(c.baseCommit, sha('panel/' + previous));
        assert.equal(c.inputs.reads[0].commit, sha(previous));
        assert.match(c.brief, /HB.png = Hcandidate/);
        assert.doesNotMatch(c.brief, /Wcandidate/);
        assert.match(c.brief, /pattern/);
      }
      if (test === 'pause replay' && lane === 'geometry' && !paused) {
        paused = true;
        return { t: 'cancelled', partial: { id: c.key } };
      }
      return pass(note);
    }
    if (stage === 'build') {
      assert(c.checkout);
      assert.match(c.modeSuffix, /code only/);
      if (
        (['independence', 'clock', 'retire'].includes(test) && lane === 'geometry') ||
        (test === 'deadline' && lane === 'materials')
      )
        await slow.promise;
      return pass(note, sha(id));
    }
    assert.equal(stage, 'judge');
    assert.equal(c.baseCommit, sha('panel/' + id));
    assert.doesNotMatch(c.brief, /Ravine|Hcandidate|prior rationale|new mechanism|camera test/);
    assert.deepEqual(c.inputs, {});
    const win = lane === 'lighting' && ['winner', 'split', 'regression', 'tie', 'dispute'].includes(test);
    const ranks = win ? [3, 1, 2, 1, 2] : [2, 3, 1, 2, 1];
    if (test === 'split' && judge === '1') [ranks[1], ranks[2]] = [2, 1];
    if (test === 'regression') [ranks[3], ranks[4]] = [2, 1];
    if (test === 'tie') ranks[2] = 1;
    const images = Object.keys(key).map((id, j) => ({
      id,
      rank: ranks[j],
      strongestRegion: 'rock',
      weakestRegion: 'leaf',
    }));
    return pass({
      images,
      missing: test === 'incomplete' && lane === 'geometry' ? ['HC'] : [],
      rejectOpening: false,
      reason: 'pattern',
      nextTest: 'structure',
    });
  }
  const dispatch = async (c) => {
    const saved = receipts.get(c.key);
    if (saved) {
      assert.equal(JSON.stringify(c), saved.call, 'replay changed a payload');
      return saved.value;
    }
    calls.push(c.key);
    cost += c.usd;
    const value = await respond(c);
    if (value.t !== 'cancelled') receipts.set(c.key, { call: JSON.stringify(c), value });
    return value;
  };
  const go = () => runInContext({ contract, dispatch }, () => plan.run());
  try {
    mock.timers.enable({ apis: ['Date', 'setTimeout'], now: 1700000000000 });
    if (test === 'pause replay') {
      await assert.rejects(go, /Cancelled/);
      assert(ledger().entries.some((e) => !e.result));
      assert(calls.includes('lighting/2/judge/1'));
    }
    const result = go();
    if (['independence', 'clock', 'deadline', 'retire'].includes(test)) {
      await settle();
      assert(calls.includes('lighting/2/build'));
      if (test !== 'deadline') assert(!calls.includes('geometry/1/render'));
      if (test === 'clock' || test === 'deadline') {
        mock.timers.tick(61 * minute);
        await settle();
        for (const k of ['theory/2/verify', 'redteam/2', 'director/2']) assert(calls.includes(k), k);
        if (test === 'deadline') mock.timers.tick(65 * minute);
      }
      slow.resolve();
    }
    if (['failed lane', 'bad labels', 'incomplete', 'missing strategy', 'control failure'].includes(test)) {
      await assert.rejects(result, test === 'control failure' ? /control/ : /NEED_EVIDENCE/);
      if (test === 'control failure') assert.equal(cost, 0);
      if (['control failure', 'missing strategy'].includes(test)) assert.deepEqual(readdirSync(dir), []);
      else {
        assert(calls.includes('lighting/2/judge/1'));
        assert.equal(JSON.parse(readFileSync(join(dir, 'verdict.json'))).disposition, 'NEED_EVIDENCE');
      }
    } else {
      const receipt = await result;
      if (test === 'early pivot') {
        assert.equal(receipt.stage, 'direction');
        assert.equal(cost, 2);
      } else {
        assert.equal(
          receipt.disposition,
          ['winner', 'dispute', 'split'].includes(test) ? 'HUMAN_REVIEW' : 'PIVOT',
        );
        if (receipt.disposition === 'HUMAN_REVIEW') assert.equal(receipt.recommendedCommit, sha('lighting/1'));
        assert.equal(calls.includes('resolve'), test === 'dispute');
        assert.equal(calls.includes('lighting/1/judge/2'), test === 'split');
        assert.equal(calls.includes('geometry/3/build'), test === 'spawn');
        if (test === 'retire') assert(!calls.includes('geometry/2/build'));
        if (test === 'deadline') assert(!calls.includes('materials/2/build'));
        if (test === 'independence')
          assert(calls.indexOf('lighting/2/build') < calls.indexOf('geometry/1/render'));
        assert(ledger().entries.every((e) => e.result));
        const before = calls.length;
        assert.deepEqual(await go(), receipt);
        assert.equal(calls.length, before);
      }
    }
    assert(cost <= contract.budget.usd && cost <= 115);
    console.log('PASS', test);
  } finally {
    mock.timers.reset();
    rmSync(dir, { recursive: true, force: true });
  }
}
for (const test of [
  'early pivot',
  'control failure',
  'missing strategy',
  'independence',
  'winner',
  'dispute',
  'split',
  'tie',
  'regression',
  'failed lane',
  'bad labels',
  'incomplete',
  'retire',
  'spawn',
  'clock',
  'deadline',
  'pause replay',
])
  await simulate(test);
