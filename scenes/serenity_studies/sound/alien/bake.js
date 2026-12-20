#!/usr/bin/env node
// Bake the alien engines' stems (alien.loft) for the film's 13 s chamber cue.
//
//   node bake.js validate            loft check, every dispatch argument has its hole, naga accepts every expanded module
//   node bake.js batch [NAME ...]    bake the named stems (all of them if none is named) in ONE hold of the GPU
//   node bake.js list                the stems and their settings
//
// Stems go to ~/git/loft/out/audio-engine/alien/stems/ (env ALIEN_OUT overrides the alien folder): NAME.wav32f,
// NAME-events.json, and one line per bake in bakes.jsonl. Every engine is baked alone at level 1 with the glass
// unheard; the page (page.js) sets levels and adds the glass afterwards, because the scene is linear in both
// (`check-sum` is the bake that tests that).
const fs = require('node:fs'), path = require('node:path'), os = require('node:os')
const {execFileSync, spawnSync} = require('node:child_process')

const HERE = __dirname, ROOT = path.join(HERE, '../../../..')
const SHARED = path.join(os.homedir(), 'git/loft/out/audio-engine')       // the existing page's folder, read only
const OUT = path.resolve(process.env.ALIEN_OUT || path.join(SHARED, 'alien')), STEMS = path.join(OUT, 'stems')
const LEAD = 140, FRAMES = LEAD + 1250, N = 500
const TOOLS = path.join(ROOT, 'target/lab/loft-tools'), LOFT = path.join(ROOT, 'target/lab/loft')

// The fire roar the engines are measured against: the opening as it stands, baked for the whole cue.
function fire(shell, low) {
  const ref = JSON.parse(fs.readFileSync(path.join(SHARED, 'check/reference.json'))).levels
  const gains = JSON.parse(fs.readFileSync(path.join(SHARED, 'use1/gains.json')))
  return {scene: '../engine/opening.loft', set: {...ref, low_gain: gains[low], shell, throat_level: 0}}
}
const alone = set => ({scene: 'alien.loft', set: {glass: 0, ...set}})
const STEM = {
  'shell-crystal': {scene: 'alien.loft', set: {shell: 1}},
  'shell-bright': {scene: 'alien.loft', set: {shell: 2}},
  bottle: alone({bottle: 1}),
  dive: alone({dive: 1}),
  horn: alone({horn: 1}),
  'beat-crystal': alone({beat: 1, shell: 1}),
  'beat-bright': alone({beat: 1, shell: 2}),
  // Dragon's three parts: the lit embers push the field (lurch) and radiate more (flare).
  'horn-dragon': alone({horn: 1, flare: 4, lurch: 0.25}),
  'dive-dragon': alone({dive: 1, lurch: 0.25}),
  'bottle-dragon': alone({bottle: 1, lurch: 0.25}),
  // Round 2: the machine's own bed, the strikes' shove on the mount, and two dives without the pluck.
  hum: alone({hum: 1, lurch: 0.25}),
  shove: alone({shove: 1, shell: 1}),
  sway: alone({dive: 1, lurch: 0.25, fall: 0.25, spread: 1, edge: 3}),
  breath: alone({dive: 1, lurch: 0.25, fall: 0, spread: 0, bite: 4, teeth: 9, sip: 0.15, reach: 1}),
  // Checks: everything at once (must equal the sum of the stems above), and the horn again (must be the same bytes).
  'check-sum': {scene: 'alien.loft', set: {shell: 1, bottle: 1, dive: 1, horn: 1, beat: 1}, ring: true},
  'check-repeat': alone({horn: 1}),
  // Dragon under crystal as one bake, at the levels the page solved (rows.json): must equal the page's sum of stems.
  'check-dragon': {scene: 'alien.loft', get set() {
    const d = JSON.parse(fs.readFileSync(path.join(OUT, 'rows.json'))).levels.dragon.crystal, w = Object.fromEntries(d.parts)
    return {shell: 1, flare: 4, lurch: 0.25, horn: d.level * w['horn-dragon'], dive: d.level * w['dive-dragon'], bottle: d.level * w['bottle-dragon']}
  }},
  'fire-crystal': fire(1, 'crystal'),
  'fire-bright': fire(2, 'bright'),
}

// Every `key: value` argument of a dispatch must have its {{KEY}} hole in the shader it names (friction log F21).
function holes(scene) {
  const file = path.join(HERE, scene), text = fs.readFileSync(file, 'utf8')
  for (const m of text.matchAll(/dispatch\("([^"]+)",\s*"(\w+)",\s*\d+((?:,\s*\w+:\s*"?[\w.\/-]+"?)*)\)/g)) {
    const shader = fs.readFileSync(path.join(path.dirname(file), m[1]), 'utf8')
    for (const a of m[3].matchAll(/(\w+):/g)) if (!shader.includes('{{' + a[1].toUpperCase() + '}}'))
      throw Error(`${scene}: dispatch of ${m[1]} passes ${a[1]}: but ${m[1]} has no {{${a[1].toUpperCase()}}}`)
  }
}
// loft check does not read WGSL (friction log F20): expand every module with `loft show` and give it to naga.
function validate(scene = 'alien.loft') {
  holes(scene)
  execFileSync(LOFT, ['check', path.join(HERE, scene)], {cwd: ROOT, stdio: ['ignore', 'ignore', 'inherit']})
  fs.mkdirSync(OUT, {recursive: true})
  const dir = fs.mkdtempSync(path.join(OUT, 'naga-'))
  const show = execFileSync(LOFT, ['show', path.join(HERE, scene)], {cwd: ROOT, maxBuffer: 1 << 28}).toString()
  const parts = show.split(/^\/\/ ===== module (\w+) =====$/m).slice(1)
  let n = 0
  for (let i = 0; i < parts.length; i += 2) {
    if (/^(cull|classify|present|Vis|Shade)/.test(parts[i])) continue
    const file = path.join(dir, parts[i] + '.wgsl')
    fs.writeFileSync(file, parts[i + 1])
    try { execFileSync(path.join(os.homedir(), '.cargo/bin/naga'), [file], {stdio: 'pipe'}) }
    catch (e) { throw Error(`${scene}: naga rejects module ${parts[i]} (kept in ${dir}):\n${e.stderr}`) }
    n++
  }
  fs.rmSync(dir, {recursive: true})
  return n
}

function tables() {
  fs.mkdirSync(STEMS, {recursive: true})
  const camera = path.join(STEMS, 'camera.bin')
  if (!fs.existsSync(camera)) fs.copyFileSync(path.join(SHARED, 'check/camera.bin'), camera)   // check.js prepare made it from the film's lens
  const file = path.join(STEMS, 'tables.json')
  fs.writeFileSync(file, JSON.stringify({Dials: path.join(ROOT, 'out/fitted-loft/Dials.bin'), CameraTrack: camera}))
  return file
}
function command(name) {
  const s = STEM[name]
  if (!s) throw Error(`no stem named ${name}; try: ${Object.keys(STEM).join(', ')}`)
  return [TOOLS, 'dump', path.join(HERE, s.scene), ...Object.entries(s.set).flatMap(([k, v]) => ['--set', `${k}=${v}`]),
    '--stream', '--skip-render', '--fps', '96', '--start', String(-LEAD / 96), '--frames', String(FRAMES),
    '--samples-per-frame', String(N), '--trim-leading-samples', String(LEAD * N), '--tables', tables(),
    '--table', `AudioOutBlock=${path.join(STEMS, name + '.wav32f')}`,
    '--table', `AudioEvents=${path.join(STEMS, name + '-events.json')}`,
    ...(s.ring ? ['--table', `Ring=${path.join(STEMS, name + '-ring.f32')}`] : [])]
}

// Inside the GPU hold: one dump after another, each timed.
function runAll(names) {
  for (const name of names) {
    const cmd = command(name), t = Date.now()
    const r = spawnSync(cmd[0], cmd.slice(1), {cwd: ROOT, stdio: 'inherit'})
    const row = {name, scene: STEM[name].scene, set: STEM[name].set, bake_s: (Date.now() - t) / 1000, ...(r.status ? {failed: r.status} : {})}
    fs.appendFileSync(path.join(STEMS, 'bakes.jsonl'), JSON.stringify(row) + '\n')
    console.log(JSON.stringify(row))
    if (r.status) process.exit(r.status)
  }
}
function batch(names) {
  if (!names.length) names = Object.keys(STEM).filter(n => n !== 'check-dragon')   // that one needs the page's levels first
  names.forEach(command)
  for (const scene of new Set(names.map(n => STEM[n].scene))) console.log(`${scene}: ${validate(scene)} modules valid`)
  const t = Date.now()
  const r = spawnSync(path.join(os.homedir(), '.local/bin/agent-build'), ['--gpu-share', '--mem', '1', '--max-wait', '40',
    process.execPath, __filename, 'inside', ...names], {cwd: ROOT, stdio: 'inherit'})
  console.log(`batch of ${names.length}: ${((Date.now() - t) / 1000).toFixed(1)} s of wall, the wait for the GPU included`)
  process.exit(r.status ?? 1)
}

const [, , step, ...args] = process.argv
if (step === 'validate') console.log(validate(args[0]), 'modules valid')
else if (step === 'batch') batch(args)
else if (step === 'inside') runAll(args)
else if (step === 'list') for (const [k, v] of Object.entries(STEM)) console.log(k.padEnd(14), v.scene.padEnd(24), JSON.stringify(v.set))
else { console.error('usage: bake.js validate | batch [NAME ...] | list'); process.exit(2) }
