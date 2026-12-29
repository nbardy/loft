// Buddies runs this trusted file at the base commit. Candidates supply shader data only.
import { execFileSync } from 'node:child_process';
import { createHash, randomInt } from 'node:crypto';
import { accessSync, constants, mkdirSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { userInfo } from 'node:os';
import { dirname, join } from 'node:path';
import assert from 'node:assert/strict';

const run = (exe, args, opts = {}) => execFileSync(exe, args,
  { maxBuffer: 32 << 20, stdio: ['pipe','pipe','inherit'], ...opts });
const git = (...args) => run('git', args).toString().trim();
const sha = file => createHash('sha256').update(readFileSync(file)).digest('hex');
const base = git('rev-parse','HEAD');
const root = dirname(git('rev-parse','--path-format=absolute','--git-common-dir'));
const loft = join(root,'target/lab/loft');
const studies = join(root,'out/studies/beat-ravine');
const args = process.argv.slice(2);
assert(args.length === 0 || args.length === 3, 'Expected no arguments or the control ID and two commits');
const [id, ...forks] = args;
if (id) assert.match(id, /^round-[a-zA-Z0-9]{6}$/);
const scope = {
  shape:'banks cliffs field fringe grow riparian site valley',
  light:'openings pool shaft spray surface transport water',
};
for (const [i,ref] of forks.entries()) {
  assert.match(ref, /^[a-f0-9]{40}$/);
  assert.equal(git('show','-s','--format=%P',ref), base, 'Expected one commit on the frozen base');
  const diff = git('diff','--raw','--no-renames',base,ref).split('\n');
  const files = (i===0 ? scope.shape : scope.light).split(' ');
  for (const change of diff) {
    const match = /^:100644 100644 [a-f0-9]+ [a-f0-9]+ M\tscenes\/fern_bank\/(\w+)\.wgsl$/.exec(change);
    assert(match && files.includes(match[1]), 'Out-of-scope shader change: '+change);
  }
}
assert.equal(new Set(forks).size, forks.length);
accessSync(loft, constants.X_OK);
const ref = 'docs/ravine/figures/approach.webp';
assert.equal(git('hash-object',ref),'85cddc608895afdb8b495f15ca3e0fd8e22b0cea','Unexpected WebGPU reference');
const binary = sha(loft);
const home = userInfo().homedir;
accessSync(join(home,'.local/bin/agent-build'), constants.X_OK);
mkdirSync(studies, {recursive:true});
const dir = id ? join(studies,id) : mkdtempSync(join(studies,'round-'));
const file = name => join(dir,name);
const meta = file('control.json');
const control = id ? JSON.parse(readFileSync(meta, 'utf8')) : null;
if (id) {
  assert.equal(control.base,base);
  assert.equal(control.binary,binary);
  for (const [name,hash] of Object.entries(control.hashes)) assert.equal(sha(file(name)),hash);
}
const work = mkdtempSync(join(dir, 'capture-'));
const lens = ['--size','960x540','--repeat','open_sample..remember=9','--live','pixel_width=0.333333'];
const water = ['aim_x=0.22929','aim_y=3.08579','aim_z=-4.69634','width=10.6',
  'yaw=3.12','pitch=-33.08','focal_mm=18','aperture_mm=1'].flatMap(v=>['--live',v]);
const jobs = [];
function prepare(commit, name, repeatOnly = false) {
  const cwd = join(work,name);
  mkdirSync(cwd);
  run('tar',['-x','-C',cwd], {input: run('git',['archive',commit,'stdlib','scenes/fern_bank'])});
  for (const view of repeatOnly ? ['H'] : ['H','W']) {
    const output = join(work,view+name+'.png');
    jobs.push({cwd, args:['render','scenes/fern_bank/main.loft',...lens,
      ...(view==='W' ? water : []),'--out',output]});
  }
}
if (!id) prepare(base,'control');
else {
  prepare(base,'repeat',true);
  prepare(forks[0],'one');
  prepare(forks[1],'two');
}
// Buddies gives commands a scratch HOME. Share the actual machine's queue and restore
// the command sandbox's HOME before running the trusted renderer. Reserve once per batch.
const batch = `const {execFileSync} = require("node:child_process");
for (const {cwd,args} of JSON.parse(process.argv[2]))
  execFileSync(process.argv[1],args,{cwd,stdio:"inherit"});`;
run('tools/gpu_lock.sh',['--gpu-burst','--gpu-util','35','--cpu-cores','1','--mem','2',
  '--max-minutes','4','Compare original Fern Bank forks against Ravine',
  'env','HOME='+process.env.HOME, process.execPath,'-e',batch,loft,JSON.stringify(jobs)],
  {env:{...process.env, HOME:home, PATH:join(home,'.local/bin')+':'+process.env.PATH}});
assert.equal(sha(loft),binary,'Loft executable changed while capturing');
const raw = name => join(work,name+'.png');
if (id) assert.equal(sha(raw('Hrepeat')),control.repeat,'Control drifted. Repeat with fixed inputs.');
const hashes = {};
function decode(input, name) {
  const path = file(name+'.png');
  run('dwebp',[input,'-quiet','-o',path]);
  const img = readFileSync(path);
  assert.equal(img.readUInt32BE(16),960);
  assert.equal(img.readUInt32BE(20),540);
  hashes[name+'.png'] = sha(path);
}
if (!id) decode(ref,'Ravine');
for (const name of id ? ['one','two'] : ['control']) for (const v of ['H','W']) {
  const path = join(work,v+name+'.webp');
  run('cwebp',['-quiet','-q','95','-m','6',raw(v+name),'-o',path]);
  decode(path,v+name);
}
const key = {};
if (!id) {
  writeFileSync(meta, JSON.stringify({base,binary,lens,water,hashes,repeat:sha(raw('Hcontrol'))},null,2));
  Object.assign(key,{Ravine:'Ravine',Loft:'Hcontrol'});
} else {
  for (const [view,names] of [['H',['Ravine','Hcontrol','Hone','Htwo']],['W',['Wcontrol','Wone','Wtwo']]]) {
    if (view==='H') assert.equal(new Set(names.map(n=>sha(file(n+'.png')))).size,4,'Duplicate approach');
    for (const label of 'ABCD'.slice(0,names.length)) key[view+label]=names.splice(randomInt(names.length),1)[0];
  }
}
// Pinned read-only calls see just the masked additions in their Git diff. No labels,
// rendered assets or evidence commits become ancestors of either scene patch.
const additions = Object.entries(key).map(([label,name]) =>
  '100644 blob '+git('hash-object','-w',file(name+'.png'))+'\t'+label+'.png\n');
const tree = run('git',['mktree'],{input:run('git',['ls-tree',base]).toString()+additions.join('')}).toString().trim();
const panel = git('-c','user.name=Visual study','-c','user.email=study@localhost',
  'commit-tree',tree,'-p',base,'-m','Masked stills for visual review');
const result = {id:dir.split('/').at(-1),dir,base,panel,key,scope};
writeFileSync(join(work,'manifest.json'),JSON.stringify({...result,binary,jobs,forks,hashes},null,2));
console.log(JSON.stringify(result));
