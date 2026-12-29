// Buddies runs this file at the frozen base. Each candidate contributes shader data only.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { createHash, randomInt } from 'node:crypto';
import { accessSync, constants, mkdirSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { userInfo } from 'node:os';
import { basename, dirname, join } from 'node:path';

const run = (exe, args, opts = {}) =>
  execFileSync(exe, args, { maxBuffer: 32 << 20, stdio: ['pipe', 'pipe', 'inherit'], ...opts });
const git = (...args) => run('git', args).toString().trim();
const digest = (data) => createHash('sha256').update(data).digest('hex');
const sha = (file) => digest(readFileSync(file));
const scope = {
  geometry: 'banks cliffs grow',
  lighting: 'field openings shaft spray transport',
  materials: 'pool surface',
  composition: 'fringe riparian valley',
};
const reference = 'docs/ravine/figures/approach.webp';
const lens = ['--size', '960x540', '--repeat', 'open_sample..remember=9', '--live', 'pixel_width=0.333333'];
const water = [
  'aim_x=0.22929',
  'aim_y=3.08579',
  'aim_z=-4.69634',
  'width=10.6',
  'yaw=3.12',
  'pitch=-33.08',
  'focal_mm=18',
  'aperture_mm=1',
].flatMap((value) => ['--live', value]);

function checkPatch(base, lane, commit) {
  assert(Object.hasOwn(scope, lane), 'Unknown lane ' + lane);
  assert.match(commit, /^[a-f0-9]{40}$/);
  assert.equal(git('show', '-s', '--format=%P', commit), base, 'Expected one commit on the frozen base');
  const changes = git('diff', '--raw', '--no-renames', base, commit);
  assert(changes, 'Empty candidate patch');
  const files = scope[lane].split(' ');
  for (const change of changes.split('\n')) {
    const match = /^:100644 100644 [a-f0-9]+ [a-f0-9]+ M\tscenes\/fern_bank\/(\w+)\.wgsl$/.exec(change);
    assert(match && files.includes(match[1]), 'Out-of-scope change for ' + lane + ' ' + change);
  }
}

function render(loft, jobs) {
  // The scheduler must see the machine's real queue. Restore the Buddies scratch HOME for Loft.
  const home = userInfo().homedir;
  accessSync(join(home, '.local/bin/agent-build'), constants.X_OK);
  const batch = `const {execFileSync} = require("node:child_process");
  for (const {cwd,args} of JSON.parse(process.argv[2]))
    execFileSync(process.argv[1],args,{cwd,stdio:"inherit"});`;
  try {
    run(
      'tools/gpu_lock.sh',
      [
        '--gpu-burst',
        '--gpu-util',
        '35',
        '--cpu-cores',
        '1',
        '--mem',
        '2',
        '--max-minutes',
        '4',
        'Compare Fern Bank against Ravine',
        'env',
        'HOME=' + process.env.HOME,
        process.execPath,
        '-e',
        batch,
        loft,
        JSON.stringify(jobs),
      ],
      { env: { ...process.env, HOME: home, PATH: join(home, '.local/bin') + ':' + process.env.PATH } },
    );
  } catch (error) {
    // Buddies retains only a short error tail. Preserve the queue failure instead of a huge argv.
    if (error.status === 69) error.message = 'GPU queue timed out before rendering';
    else if (error.status === 75) error.message = 'GPU batch reached the reservation limit or was cancelled';
    else error.message = 'Fern Bank render failed in ' + dirname(jobs[0].cwd);
    throw error;
  }
}

function capture(args) {
  assert(args.length === 0 || args.length === 3, 'Expected no arguments or <round-id> <lane> <commit>');
  const [id, lane, commit] = args;
  const base = git('rev-parse', 'HEAD');
  if (args.length) {
    assert.match(id, /^round-[a-zA-Z0-9]{6}$/);
    checkPatch(base, lane, commit);
  }
  const root = dirname(git('rev-parse', '--path-format=absolute', '--git-common-dir'));
  const loft = join(root, 'target/lab/loft');
  accessSync(loft, constants.X_OK);
  const binary = sha(loft);
  assert.equal(
    git('hash-object', reference),
    '85cddc608895afdb8b495f15ca3e0fd8e22b0cea',
    'Unexpected WebGPU reference',
  );
  const studies = join(root, 'out/studies/beat-ravine');
  mkdirSync(studies, { recursive: true });
  const dir = id ? join(studies, id) : mkdtempSync(join(studies, 'round-'));
  const meta = join(dir, 'control.json');
  const control = id ? JSON.parse(readFileSync(meta, 'utf8')) : null;
  if (id) {
    assert.equal(control.base, base, 'Control belongs to a different base');
    assert.equal(control.binary, binary, 'Loft executable differs from the control');
    assert.deepEqual(control.lens, lens);
    assert.deepEqual(control.water, water);
    for (const name of ['Ravine.png', 'Hcontrol.png', 'Wcontrol.png'])
      assert.equal(sha(join(dir, name)), control.hashes[name], 'Changed control ' + name);
  }
  // Even retries of the same commit must not overwrite any previous lane's evidence.
  const work = mkdtempSync(join(dir, 'capture-'));
  const raw = (name) => join(work, 'raw', name + '.png');
  mkdirSync(join(work, 'raw'));
  const jobs = [];
  function prepare(revision, name, views) {
    const cwd = join(work, name);
    mkdirSync(cwd);
    run('tar', ['-x', '-C', cwd], { input: run('git', ['archive', revision, 'stdlib', 'scenes/fern_bank']) });
    for (const view of views) {
      const args = [
        'render',
        'scenes/fern_bank/main.loft',
        ...lens,
        ...(view === 'W' ? water : []),
        '--out',
        raw(view + name),
      ];
      jobs.push({ cwd, args });
    }
  }
  const subject = id ? 'candidate' : 'control';
  if (id) prepare(base, 'repeat', 'H');
  prepare(commit ?? base, subject, 'HW');
  render(loft, jobs);
  assert.equal(sha(loft), binary, 'Loft executable changed while capturing');
  if (id) assert.equal(sha(raw('Hrepeat')), control.repeat, 'Control drifted. Repeat with fixed inputs.');

  const hashes = {};
  function decode(input, name) {
    const path = join(id ? work : dir, name + '.png');
    run('dwebp', [input, '-quiet', '-o', path]);
    const img = readFileSync(path);
    assert.equal(img.readUInt32BE(16), 960);
    assert.equal(img.readUInt32BE(20), 540);
    hashes[name + '.png'] = digest(img);
  }
  if (!id) decode(reference, 'Ravine');
  for (const view of 'HW') {
    const name = view + subject;
    const path = join(work, name + '.webp');
    run('cwebp', ['-quiet', '-q', '95', '-m', '6', raw(name), '-o', path]);
    decode(path, name);
  }
  const key = {};
  if (!id) {
    Object.assign(key, { Ravine: 'Ravine', Loft: 'Hcontrol' });
  } else {
    const openings = [control.hashes['Ravine.png'], control.hashes['Hcontrol.png'], hashes['Hcandidate.png']];
    assert.equal(new Set(openings).size, 3, 'Duplicate approach');
    for (const [prefix, names] of [
      ['H', ['Ravine', 'Hcontrol', 'Hcandidate']],
      ['W', ['Wcontrol', 'Wcandidate']],
    ]) {
      for (const label of 'ABC'.slice(0, names.length))
        key[prefix + label] = names.splice(randomInt(names.length), 1)[0];
    }
  }
  // Only anonymous images enter the panel diff. Verify bytes at sealing as a second guard against drift.
  const additions = Object.entries(key).map(([label, name]) => {
    const file = name + '.png';
    const data = readFileSync(join(name.endsWith('candidate') ? work : dir, file));
    assert.equal(digest(data), hashes[file] ?? control.hashes[file], 'Changed frame ' + name);
    const oid = run('git', ['hash-object', '-w', '--stdin'], { input: data }).toString().trim();
    return '100644 blob ' + oid + '\t' + label + '.png\n';
  });
  const tree = run('git', ['mktree'], { input: run('git', ['ls-tree', base]).toString() + additions.join('') })
    .toString()
    .trim();
  const panel = git(
    '-c',
    'user.name=Visual study',
    '-c',
    'user.email=study@localhost',
    'commit-tree',
    tree,
    '-p',
    base,
    '-m',
    'Masked stills for visual review',
  );
  const result = { id: basename(dir), dir, base, panel, key, scope };
  writeFileSync(
    join(work, 'manifest.json'),
    JSON.stringify({ ...result, binary, jobs, lane, commit, hashes }, null, 2),
  );
  if (!id)
    writeFileSync(
      meta,
      JSON.stringify({ base, binary, lens, water, hashes, repeat: sha(raw('Hcontrol')) }, null, 2),
    );
  return result;
}

try {
  console.log(JSON.stringify(capture(process.argv.slice(2))));
} catch (error) {
  console.error(error.message);
  process.exitCode = error.status || 1;
}
