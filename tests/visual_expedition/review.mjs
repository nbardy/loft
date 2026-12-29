// From Loft root, run node tests/visual_expedition/review.mjs.
// Use the installed runner and its real status transitions, replacing only provider turns.
import assert from 'node:assert/strict';
import { mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { homedir, tmpdir } from 'node:os';
import { join } from 'node:path';
import { setTimeout as sleep } from 'node:timers/promises';

const require = createRequire(join(homedir(), 'git/buddies/package.json'));
await import(require.resolve('tsx'));
const { createExpeditions, readState } = require('./server/src/expedition/engine.ts');
const { hash } = require('./server/src/expedition/exec.ts');
const { modelOf } = require('./server/src/expedition/call.ts');
const repo = process.cwd();
const file = join(repo, 'tools/loft-verify/visual_expedition/archive/review-20261229.ts');
const home = mkdtempSync(join(tmpdir(), 'loft-visual-'));
process.env.HOME = home;
assert.equal(homedir(), home);
const evidence = join(home, 'git/loft/out/studies/expedition-review-20261229');
const pixel = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=', 'base64');

function answer(key, prompt, scenario) {
  if (key !== 'decision') assert.doesNotMatch(prompt, /key\.json|README|RECEIPTS|\.md\b/);
  if (key === 'strategy') {
    assert.doesNotMatch(prompt, /\.png|[GNPESWV]\d[A-E]|eyes\//);
    return { priority:'A', strongestRival:'B', reason:'mock', opportunityCost:'mock', changeMyMindIf:'mock', givenUp:'mock' };
  }
  if (key === 'decision') {
    assert.match(prompt, /RECEIPTS\.md/);
    const pivot = scenario === 'dispute';
    return {
      disposition: scenario === 'decline' ? 'NEED_EVIDENCE' : pivot ? 'PIVOT' : 'PROBE',
      approach: pivot ? 'B2' : 'A2', evidenceIDs: [scenario === 'citation' ? 'UNK' : 'V0A'],
      qualityFinding:'mock', dissent:'mock', opportunityCost:'mock', control:'mock', intervention:'mock',
      heldOutCase:'mock', predictionAndUnits:'mock', stopRule:'no control', nextIfFalsified:'mock',
    };
  }
  const seen = Array.from(prompt.matchAll(/\/([A-Z][012][A-E])\.png/g), m => m[1]);
  assert.ok(seen.length && prompt.includes(evidence));
  const groups = [...new Set(seen.map(s => s.slice(0, 2)))];
  const rows = groups.map(group => ({ group, pick:group+'A', reason:'mock', keep:'mock', defectAndLocation:'mock' }));
  const missing = scenario === 'missing' && key === 'eyes/enclosure' ? [seen.pop()] : [];
  const priority = scenario === 'dispute' && key === 'eyes/enclosure' ? 'B' : 'A';
  return { seen, missing, priority, prediction:'mock', rows };
}

try {
  for (const [dir, key, groups] of [
    ['blind', 'key.json', 'G0ABC G1AB G2AB N0AB N1AB N2AB P0AB P1AB E0AB E1AB S0AB S1AB'],
    ['concealed', 'fork-key.json', 'W0ABCDE W2ABCDE'],
    ['enclosure', 'space-key.json', 'V0ABCD V2ABCD'],
  ]) {
    mkdirSync(join(evidence, dir), { recursive:true });
    const labels = {};
    for (const group of groups.split(' ')) for (const letter of group.slice(2)) {
      const name = group.slice(0, 2) + letter + '.png';
      writeFileSync(join(evidence, dir, name), pixel);
      labels[name] = name;
    }
    writeFileSync(join(evidence, key), JSON.stringify(labels));
  }

  for (const [id, expected, n, reason] of [
    ['agree', 'PROBE', 7], ['dispute', 'PIVOT', 8], ['missing', 'held', 6, /enclosure missing V2D/],
    ['citation', 'held', 7, /citation UNK/], ['decline', 'held', 7, /no control/],
  ]) {
    const host = createExpeditions({
      root:home, gate:{ t:'enabled' }, resolve:async who => modelOf(who), cancelTurn:async () => {},
      async runTurn(req) {
        assert.equal(req.capabilities.files.t, 'read');
        assert.equal(req.capabilities.web, 'off');
        assert.equal(req.capabilities.agents, 'off');
        const out = answer(req.title.slice('Expedition '.length), req.prompt, id);
        return { t:'complete', text:JSON.stringify(out), usage:{ t:'unreported', why:'fixture', requests:[] } };
      },
    });
    try {
      const before = readdirSync(evidence).length;
      await host.launch({ id, file, hash:hash(readFileSync(file, 'utf8')), repo,
        preview:{start:{commit:'0'.repeat(40),line:'fixture'}} });
      const end = Date.now() + 5000;
      while (host.view(id).status === 'running' && Date.now() < end) await sleep(10);
      const state = readState(join(home, id));
      const steps = Object.values(state.steps);
      assert.equal(state.status, reason ? 'held' : 'met', state.reason);
      assert.equal(steps.length, n);
      assert.ok(steps.every(s => s.state === 'passed'), JSON.stringify(steps.map(s => s.why)));
      assert.equal(steps.some(s => s.key === 'challenge/enclosure'), id === 'dispute');
      assert.equal(readdirSync(evidence).length, before + (reason ? 0 : 1));
      if (reason) {
        assert.match(state.reason, /NEED_EVIDENCE/);
        assert.match(state.reason, reason);
      } else {
        const sid = steps.find(s => s.key === 'decision').sid;
        const receipt = JSON.parse(readFileSync(join(evidence, 'decision-' + sid + '.json'), 'utf8'));
        assert.equal(receipt.disposition, expected);
        assert.equal(receipt.reviewedAgain, id === 'dispute' ? 'enclosure' : null);
      }
      console.log(id, state.status, state.reason ?? expected);
    } finally { await host.close(); }
  }
} finally { rmSync(home, { recursive:true, force:true }); }
