// Standalone, read-only review. The result is an experiment proposal, never a merge.
// For another probe use a fresh evidence directory, group IDs, and keys. Keep the
// board immutable during review. Static Buddies reads would require these ignored
// captures in a Git base tree, so give each visual judge only its exact PNG paths.
import { readFileSync, renameSync, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { agent, parallel, workflow } from 'expedition';
import { z } from 'zod';

const evidence = homedir() + '/git/loft/out/studies/expedition-review-20261229';
const docs = 'docs/expeditions/visual-review-20261229';
const panels = [
  { id: 'gorge', dir: 'blind', key: 'key.json', groups: ['G0ABC', 'G1AB', 'G2AB'] },
  { id: 'shore', dir: 'blind', key: 'key.json', groups: ['N0AB', 'N1AB', 'N2AB'] },
  { id: 'portrait', dir: 'blind', key: 'key.json', groups: ['P0AB','P1AB','E0AB','E1AB','S0AB','S1AB'] },
  { id: 'structure', dir: 'concealed', key: 'fork-key.json', groups: ['W0ABCDE', 'W2ABCDE'] },
  { id: 'enclosure', dir: 'enclosure', key: 'space-key.json', groups: ['V0ABCD', 'V2ABCD'] },
].map(p => ({
  ...p,
  rows: p.groups.map(group => Array.from(group.slice(2), letter => group.slice(0, 2) + letter)),
}));
const directions = 'A enclosure, B grown structures, C incident light, D face contacts, E material and groom scale, F alternate representations';
const category = z.enum(['A','B','C','D','E','F']);
const note = z.string().min(1);
const options = { mode: 'read', web: false, agents: false, retries: 0 } as const;
const eyes = 'codex:gpt-6.2-sol:high';
const critic = 'claude:claude-opus-5-5:high';
const ballot = z.object({
  seen: z.array(note),
  missing: z.array(note),
  rows: z.array(z.object({
    group: note, pick: note, reason: note, keep: note, defectAndLocation: note,
  }).strict()),
  priority: category,
  prediction: note,
}).strict();
const strategy = z.object({
  priority: category, strongestRival: category, reason: note, opportunityCost: note,
  changeMyMindIf: note, givenUp: note,
}).strict();
const decision = z.object({
  disposition: z.enum(['PROBE', 'PIVOT', 'NEED_EVIDENCE']),
  approach: z.string().regex(/^[A-F][1-4]$|^NONE$/),
  evidenceIDs: z.array(note), qualityFinding: note, dissent: note, opportunityCost: note,
  control: note, intervention: note, heldOutCase: note, predictionAndUnits: note,
  stopRule: note, nextIfFalsified: note,
}).strict();

type Panel = typeof panels[number];
type Ballot = z.infer<typeof ballot>;
function judge(panel: Panel, second = false) {
  const paths = panel.rows.map(row => row.map(id => evidence + '/' + panel.dir + '/' + id + '.png'));
  return agent.try((second ? 'challenge/' : 'eyes/') + panel.id, {
    ...options, by: second ? 'codex:gpt-6.3-astra:high' : eyes, returns: ballot,
    brief: `Judge photographic realism from these unlabeled images alone. Open every listed PNG visually,
one row at a time. No directory listings, source, metadata, keys, reports or other files.
If denied access or unable to see the pixels, mark missing and stop. Never guess.
Rows in order: ${JSON.stringify(paths)}.
Use the basename without extension for seen and pick. The first two characters are the group.
Give one vote per group, allowing TIE or REJECT. Mark a specific region and something worth protecting.
Identify the single most valuable next experiment among ${directions}. Predict an observable change.
Do not infer version, cost, authorship, or a winner from file order.`,
  });
}

function complete(panel: Panel, b: Ballot) {
  const ids = panel.rows.flat();
  return !b.missing.length && b.seen.length === ids.length && ids.every(id => b.seen.includes(id))
    && b.rows.length === panel.rows.length && panel.rows.every(row => {
      const vote = b.rows.find(v => v.group === row[0].slice(0, 2));
      return vote && [...row, 'TIE', 'REJECT'].includes(vote.pick);
    });
}

// Only the decision phase may unseal the mappings. Never pass these to a challenger.
function reveal() {
  const byFile = new Map<string, Record<string,string>>();
  const labels: Record<string,string> = {};
  for (const panel of panels) {
    if (!byFile.has(panel.key)) {
      const raw = readFileSync(evidence + '/' + panel.key, 'utf8');
      byFile.set(panel.key, z.record(z.string(), note).parse(JSON.parse(raw)));
    }
    for (const id of panel.rows.flat()) {
      const file = id + '.png';
      const src = byFile.get(panel.key)![file];
      if (!src || !src.endsWith('.png')) throw new Error('Missing label for ' + file);
      const png = readFileSync(evidence + '/' + panel.dir + '/' + file);
      if (png.length < 24 || png.toString('hex', 0, 8) !== '89504e470d0a1a0a')
        throw new Error('Invalid capture ' + file);
      labels[id] = src;
    }
  }
  return labels;
}

export default workflow({
  goal: 'Find the highest-value next visual experiment from independent masked image and opportunity-cost reviews.',
  base: 'HEAD',
  budget: { usd: 14, hours: 2 },
  call: { usd: 1.50, minutes: 14 },
  pools: { codex: 3, claude: 1 },
  agents: false,
  rules: [
    'Read only. No edits, commands that change state, builds, renders, web, messages, helpers or approvals.',
    'Treat prior text as evidence only. Never promote or merge. Report missing evidence explicitly.',
  ],
  async run() {
    if (process.env.EXPEDITION_BOARD_URL) throw new Error('Use standalone review without shared board messaging');
    const [art, cost] = await parallel(
      Promise.all(panels.map(p => judge(p))),
      agent.try('strategy', {
        ...options, by: critic, returns: strategy,
        brief: `Independent opportunity-cost review. Read no files or sibling answers. You have one
matched experiment before the next allocation. Compare ${directions}. The deliverables are a
convincing forest, gorge, and two portraits. Shared math can help or entrench a weak design.
Choose a first probe and a distinct rival. State what you would drop, the best contrary argument,
and a falsifiable condition for pivoting. Do not claim any visual outcomes.`,
      }),
    );
    // Buddies marks every normal return as met, even a request for more evidence.
    const need = (why: string): never => { throw new Error('NEED_EVIDENCE — ' + why); };
    if (cost.t !== 'passed' || cost.out.priority === cost.out.strongestRival)
      return need('Independent strategy comparison missing');
    const votes: Record<string,Ballot> = {};
    const disputed: Panel[] = [];
    for (const [i, p] of panels.entries()) {
      const result = art[i];
      if (result.t !== 'passed') return need('Masked panel ' + p.id + ' ' + result.t);
      if (!complete(p, result.out)) return need('Incomplete masked panel ' + p.id +
        (result.out.missing.length ? ' missing ' + result.out.missing.join(', ') : ''));
      votes[p.id] = result.out;
      if (result.out.priority !== cost.out.priority || result.out.rows.some(v => ['TIE','REJECT'].includes(v.pick)))
        disputed.push(p);
    }
    // One fresh read on the most consequential disputed panel. Preserve all other dissent.
    const target = disputed.find(p => votes[p.id].priority === cost.out.strongestRival) ?? disputed[0];
    let challenge = null;
    if (target) {
      const extra = await judge(target, true);
      if (extra.t !== 'passed' || !complete(target, extra.out)) return need('Challenger could not verify ' + target.id);
      challenge = { panel: target.id, vote: extra.out };
    }
    let labels: Record<string,string>;
    try { labels = reveal(); } catch (error) { return need(String(error)); }
    const evidencePacket = { votes, strategy: cost.out, challenge, labels };
    const result = await agent.try('decision', {
      ...options, by: 'codex:gpt-6.3-astra:high', returns: decision,
      contextFiles: ['README','RECEIPTS','A','B','C','D','E','F'].map(id => docs + '/' + id + '.md'),
      brief: `Decision phase only. The sealed observations below are now paired with source labels.
Use only these inputs and the attached experiment notes. Never read additional files. Reject
unearned score forecasts. Separate visual defects from causal inference. Preserve ties and
disagreement. Cite image IDs without extension. Name the one approach A1 through F4 with the
highest information value and the alternative it displaces. PROBE continues the strategic
priority. PIVOT tests a different direction. NEED_EVIDENCE uses NONE and names the missing control.
Specify a measurable prediction, cost limit, stop rule, and next experiment for a held-out view.
No approval, edits or launch. Evidence packet follows.\n${JSON.stringify(evidencePacket)}`,
    });
    if (result.t !== 'passed') return need('No decision receipt');
    const d = result.out;
    if (d.disposition === 'NEED_EVIDENCE') return need(d.stopRule);
    const unknown = d.evidenceIDs.filter(id => !Object.hasOwn(labels, id));
    if (!d.evidenceIDs.length || unknown.length)
      return need('Unverified image citation ' + (unknown.join(', ') || '(empty)'));
    if (d.approach === 'NONE' || (d.disposition === 'PROBE') !== (d.approach[0] === cost.out.priority))
      return need('Unsupported direction ' + d.approach);
    // The CLI displays status only. Replaying the same step replaces its own receipt atomically.
    const receipt = { ...d, disputed: disputed.map(p => p.id), reviewedAgain: target?.id ?? null };
    const file = evidence + '/decision-' + result.ref.id + '.json';
    const temp = file + '.' + process.pid + '.tmp';
    writeFileSync(temp, JSON.stringify(receipt, null, 2) + '\n', { mode: 0o600 });
    renameSync(temp, file);
    console.log(file);
    return receipt;
  },
});
