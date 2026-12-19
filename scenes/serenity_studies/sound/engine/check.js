#!/usr/bin/env node
// Score the vessel on the audio engine (vessel.loft, on the GPU, from the
// swarm's own tables) against the study's JavaScript (../engines/vessel.js
// and low.js, from the recorded replay) on the film's first six seconds.
//
//   node scenes/serenity_studies/sound/engine/check.js camera    camera track and tables.json only (CPU, <1 s)
//   node scenes/serenity_studies/sound/engine/check.js prepare   reference stems, camera track, levels (CPU)
//   node scenes/serenity_studies/sound/engine/check.js bake      two GPU bakes through agent-build
//   node scenes/serenity_studies/sound/engine/check.js compare   the numbers of design_docs/audio_engine_rework.md section 9
//
// The reference code is not modified. Its dry stems are taken by handing it a
// scene whose propagator records instead of mixing, and its level constants
// by loading low.js with three probes added to its source text.
const fs = require('node:fs'), path = require('node:path'), os = require('node:os'), Module = require('node:module')
const {execFileSync} = require('node:child_process')

const HERE = __dirname, STUDY = path.join(HERE, '..'), ROOT = path.join(HERE, '../../../..')
const OUT = process.env.AUDIO_ENGINE_OUT || path.join(os.homedir(), 'git/loft/out/audio-engine')
const WORK = path.join(OUT, 'check')
const film = require(path.join(STUDY, 'film.js'))
const vessel = require(path.join(STUDY, 'engines/vessel.js'))
const {ENGINES} = require(path.join(STUDY, 'engines.js'))
const lens = require(path.join(ROOT, 'scenes/orbital_burn/preview.js'))
const {RATE, LENGTH} = film
const N = 500, LEAD = 140, FRAMES = LEAD + 1250, PLACES = 16, SIX = 6 * RATE

const BOWED = ENGINES.get('ring-bowed').params
// The same vessel with the shell's hiss off: everything left is deterministic.
const RUNS = {still: {...BOWED, shell: {...BOWED.shell, bow: 0}}, bowed: BOWED}

const f32 = file => { const b = fs.readFileSync(file); return new Float32Array(b.buffer, b.byteOffset, b.length >> 2) }
const put = (file, a) => fs.writeFileSync(file, Buffer.from(a.buffer, a.byteOffset, a.byteLength))
const db = x => 20 * Math.log10(Math.max(x, 1e-12))
const rms = (a, from = 0, to = a.length) => { let e = 0; for (let i = from; i < to; i++) e += a[i] * a[i]; return Math.sqrt(e / (to - from)) }
// Level of (a - b) against b over the first six seconds, in dB.
function residual(a, b, to = SIX) {
  let e = 0, s = 0
  for (let i = 0; i < to; i++) { const d = a[i] - b[i]; e += d * d; s += b[i] * b[i] }
  return 10 * Math.log10(Math.max(e, 1e-30) / Math.max(s, 1e-30))
}
function correlation(a, b, to = SIX) {
  let ab = 0, aa = 0, bb = 0
  for (let i = 0; i < to; i++) { ab += a[i] * b[i]; aa += a[i] * a[i]; bb += b[i] * b[i] }
  return ab / Math.sqrt(aa * bb || 1)
}

function scene() {
  return film.prepare(JSON.parse(fs.readFileSync(path.join(ROOT, 'out/fitted-loft/replay.json'))))
}

// low.js with its internal levels exposed. Fails if the source no longer has the probed lines.
function probedLow() {
  const file = path.join(STUDY, 'engines/low.js')
  let src = fs.readFileSync(file, 'utf8')
  const edit = (from, to) => { if (!src.includes(from)) throw Error('low.js changed near: ' + from); src = src.replace(from, to) }
  edit('module.exports = function low(scene, p) {', 'module.exports = function low(scene, p) {\n  const probe = {}')
  edit('  // Throat nonlinearity, scaled to the loudest moment of the core.', '  probe.linear = Float32Array.from(core)')
  edit('const sat = p.choke * top', 'const sat = p.choke * top; probe.sat = sat')
  edit('  return {core, jetL, jetR, wall}', '  return {core, jetL, jetR, wall, probe: {...probe, roarGain, bloomScale, blastGain, k}}')
  const m = new Module(file, module)
  m.filename = file
  m.paths = Module._nodeModulePaths(path.dirname(file))
  m._compile(src, file)
  return m.exports
}

// Regenerate camera.bin and tables.json quickly without running the slow JS audio reference (F58).
function camera() {
  fs.mkdirSync(WORK, {recursive: true})
  const ticks = 18 * 96 + 1, cam = new Float32Array(ticks * 20)
  for (let k = 0; k < ticks; k++) {
    const {side, up, front, roll, eye} = lens(k / 96, 1200, 520, {}), c = Math.cos(roll), s = Math.sin(roll)
    cam.set([...eye, k / 96, ...front, 0, ...side.map((v, i) => v * c + up[i] * s), 1,
      ...up.map((v, i) => v * c - side[i] * s), 0, 0, 0, 0, 343], k * 20)
  }
  const camFile = path.join(WORK, 'camera.bin'), tablesFile = path.join(WORK, 'tables.json')
  put(camFile, cam)
  fs.writeFileSync(tablesFile, JSON.stringify({
    Dials: path.join(ROOT, 'out/fitted-loft/Dials.bin'), CameraTrack: camFile}))
  console.log(`wrote ${camFile} (${ticks} ticks, ${cam.byteLength} bytes) and ${tablesFile}`)
}

function prepare() {
  camera()
  const sc = scene()

  // Levels the study set from statistics of the whole cue.
  const low = probedLow()(sc, BOWED.low), plain = require(path.join(STUDY, 'engines/low.js'))(sc, BOWED.low)
  if (!plain.core.every((v, i) => v === low.core[i])) throw Error('probed low.js differs from low.js')
  put(path.join(WORK, 'low-linear.f32'), low.probe.linear)
  put(path.join(WORK, 'low-core.f32'), low.core)

  const ref = {levels: {roar_gain: low.probe.roarGain, bloom_scale: low.probe.bloomScale,
    blast_gain: low.probe.blastGain, throat_k: low.probe.k, throat_sat: low.probe.sat}, runs: {}}
  for (const [name, params] of Object.entries(RUNS)) {
    // Dry stems: a propagator that records, and a camera that never moves.
    const dries = [], still = {reference: 1, at: () => [0, 0, 1, 0]}
    const flat = {...sc, frames: sc.frames.map(f => ({...f, head: {...f.head, ...still}})),
      spatialVoice: (L, R, dry) => dries.push(Float32Array.from(dry))}
    const hull = new Float32Array(LENGTH)
    vessel(flat, hull, new Float32Array(LENGTH), params)
    // vessel.js radiates four gas points first. With no gas modes they are silent.
    if (dries.length !== 13 || dries.slice(0, 4).some(d => d.some(v => v !== 0)))
      throw Error(`expected 4 silent gas stems, 6 glass stems, the throat and two jets, got ${dries.length}`)
    dries.splice(0, 4)
    // dries[6] is lowMix gain * 0.5 * core.
    let ab = 0, bb = 0
    for (let i = 0; i < SIX; i++) { ab += dries[6][i] * low.core[i]; bb += low.core[i] * low.core[i] }
    const lowGain = 2 * ab / bb
    dries.forEach((d, i) => put(path.join(WORK, `${name}-dry${i}.f32`), d))
    put(path.join(WORK, `${name}-hull.f32`), hull)
    // The stem as the film hears it.
    const L = new Float32Array(LENGTH), R = new Float32Array(LENGTH)
    vessel(sc, L, R, params)
    put(path.join(WORK, `${name}-L.f32`), L)
    put(path.join(WORK, `${name}-R.f32`), R)
    ref.runs[name] = {low_gain: lowGain, bow: params.shell.bow}
  }
  ref.events = {flashes: sc.flashes.length, strikes: sc.strikes.length}
  fs.writeFileSync(path.join(WORK, 'reference.json'), JSON.stringify(ref, null, 2))
  console.log(ref)
}

function command(name, ref) {
  const sets = {...ref.levels, low_gain: ref.runs[name].low_gain, bow: ref.runs[name].bow}
  return [path.join(os.homedir(), '.local/bin/agent-build'), '--gpu-share', '--mem', '1', '--max-wait', '40',
    path.join(ROOT, 'target/lab/loft-tools'), 'dump', path.join(HERE, 'vessel.loft'),
    ...Object.entries(sets).flatMap(([k, v]) => ['--set', `${k}=${v}`]),
    '--stream', '--skip-render', '--fps', '96', '--start', String(-LEAD / 96), '--frames', String(FRAMES),
    '--samples-per-frame', String(N), '--trim-leading-samples', String(LEAD * N),
    '--tables', path.join(WORK, 'tables.json'),
    '--table', `AudioOutBlock=${path.join(WORK, name + '.wav32f')}`,
    '--table', `Dry=${path.join(WORK, name + '-dry.f32')}`,
    '--table', `AudioEvents=${path.join(WORK, name + '-events.json')}`]
}

function bake() {
  const ref = JSON.parse(fs.readFileSync(path.join(WORK, 'reference.json'))), times = {}
  for (const name of Object.keys(RUNS)) {
    const cmd = command(name, ref)
    console.log(cmd.join(' '))
    const t = Date.now()
    execFileSync(cmd[0], cmd.slice(1), {cwd: ROOT, stdio: 'inherit'})
    times[name] = (Date.now() - t) / 1000
  }
  // Wall time includes the wait for a shared GPU: it is not a cost measurement.
  fs.writeFileSync(path.join(WORK, 'bake.json'), JSON.stringify(times))
}

// Float WAV written by loft-tools: find the data chunk.
function wav(file) {
  const b = fs.readFileSync(file)
  let at = 12
  while (b.toString('latin1', at, at + 4) !== 'data') at += 8 + b.readUInt32LE(at + 4)
  const all = new Float32Array(b.buffer.slice(b.byteOffset + at + 8)), n = all.length >> 1
  const L = new Float32Array(n), R = new Float32Array(n)
  for (let i = 0; i < n; i++) { L[i] = all[2 * i]; R[i] = all[2 * i + 1] }
  return {L, R}
}
// Dry stems streamed per frame: 17 rows of 500 (16 places after the throat, then place 5 before it).
function dry(file) {
  const all = f32(file), frames = all.length / (17 * N) - LEAD, out = Array.from({length: 17}, () => new Float32Array(frames * N))
  for (let f = 0; f < frames; f++) for (let j = 0; j < 17; j++)
    out[j].set(all.subarray(((f + LEAD) * 17 + j) * N, ((f + LEAD) * 17 + j + 1) * N), f * N)
  return out
}
// Third-octave band levels of a signal over the first six seconds (Goertzel power on 4096-sample frames).
function bands(x, centres) {
  const size = 8192, hop = 4096, out = centres.map(() => 0)
  let frames = 0
  for (let at = 0; at + size <= SIX; at += hop, frames++) {
    centres.forEach((fc, b) => {
      const lo = fc / 2 ** (1 / 6), hi = fc * 2 ** (1 / 6)
      for (let bin = Math.ceil(lo * size / RATE); bin <= Math.floor(hi * size / RATE); bin++) {
        const w = 2 * Math.PI * bin / size, c = 2 * Math.cos(w)
        let s1 = 0, s2 = 0
        for (let i = 0; i < size; i++) {
          const s0 = x[at + i] * (0.5 - 0.5 * Math.cos(2 * Math.PI * i / size)) + c * s1 - s2
          s2 = s1; s1 = s0
        }
        out[b] += s1 * s1 + s2 * s2 - c * s1 * s2
      }
    })
  }
  return out.map(e => 10 * Math.log10(e / frames + 1e-30))
}

function compare() {
  const ref = JSON.parse(fs.readFileSync(path.join(WORK, 'reference.json'))), report = {}
  const load = (name, part) => f32(path.join(WORK, `${name}-${part}.f32`))
  const sc = scene()

  // 2. Events the GPU derived from Sprites against the recorded replay.
  const words = new Uint32Array(new Float32Array(JSON.parse(fs.readFileSync(path.join(WORK, 'still-events.json')))).buffer)
  const rows = new Float32Array(words.buffer), got = {1: [], 10: []}
  for (let r = 0; r * 16 < words.length; r++) {
    const kind = words[r * 16 + 13] & 255
    if (got[kind]) got[kind].push({id: words[r * 16 + 12], x: rows[r * 16], y: rows[r * 16 + 1], z: rows[r * 16 + 2], t: rows[r * 16 + 3]})
  }
  const match = (mine, theirs) => {
    let same = 0, far = 0
    theirs.forEach((e, i) => {
      const m = mine[i]
      if (!m || m.id !== e.id || Math.floor(m.t * 96 + 1e-4) !== e.frame) return
      same++
      far = Math.max(far, Math.hypot(m.x - e.x, m.y - e.y, m.z - e.z))
    })
    return {engine: mine.length, replay: theirs.length, same, farthest_m: far}
  }
  report.events = {strikes: match(got[1], sc.strikes), flashes: match(got[10], sc.flashes)}

  for (const name of Object.keys(RUNS)) {
    const mine = dry(path.join(WORK, name + '-dry.f32')), g = ref.runs[name].low_gain, r = report[name] = {}
    const theirs = Array.from({length: 9}, (_, i) => load(name, 'dry' + i))
    r.glass_db = [0, 1, 2, 3, 4, 5].map(p => +residual(mine[9 + p], theirs[p]).toFixed(1))
    r.glass_level_db = [0, 1, 2, 3, 4, 5].map(p => +(db(rms(mine[9 + p], 0, SIX)) - db(rms(theirs[p], 0, SIX))).toFixed(2))
    r.low_before_throat_db = +residual(mine[16], f32(path.join(WORK, 'low-linear.f32'))).toFixed(1)
    r.low_after_throat_db = +residual(mine[6], f32(path.join(WORK, 'low-core.f32'))).toFixed(1)
    r.jets_db = [7, 8].map((p, i) => +residual(mine[p].map(v => v * g), theirs[7 + i]).toFixed(1))
    const hull = new Float32Array(SIX)
    for (let i = 0; i < SIX; i++) hull[i] = mine[15][i] + 0.7 * g * mine[5][i]
    r.hull_db = +residual(hull, load(name, 'hull')).toFixed(1)
    const out = wav(path.join(WORK, name + '.wav32f'))
    r.stem_db = {L: +residual(out.L, load(name, 'L')).toFixed(1), R: +residual(out.R, load(name, 'R')).toFixed(1)}
    r.stem_correlation = {L: +correlation(out.L, load(name, 'L')).toFixed(5), R: +correlation(out.R, load(name, 'R')).toFixed(5)}
    r.stem_level_db = +(db(rms(out.L, 0, SIX)) - db(rms(load(name, 'L'), 0, SIX))).toFixed(2)
  }

  // 6. The bowed hiss alone: each run minus the still run, engine against reference, by third octave.
  const centres = [250, 315, 400, 500, 630, 800, 1000, 1250, 1600, 2000, 2500, 3150]
  const mine = dry(path.join(WORK, 'bowed-dry.f32'))[9], base = dry(path.join(WORK, 'still-dry.f32'))[9]
  const theirs = load('bowed', 'dry0'), theirBase = load('still', 'dry0')
  const a = new Float32Array(SIX), b = new Float32Array(SIX)
  for (let i = 0; i < SIX; i++) { a[i] = mine[i] - base[i]; b[i] = theirs[i] - theirBase[i] }
  const la = bands(a, centres), lb = bands(b, centres)
  report.hiss = {centres, engine_minus_reference_db: la.map((v, i) => +(v - lb[i]).toFixed(2)),
    overall_db: +(db(rms(a)) - db(rms(b))).toFixed(2), waveform_residual_db: +residual(a, b).toFixed(1)}

  if (fs.existsSync(path.join(WORK, 'bake.json'))) report.bake_wall_seconds_contended = JSON.parse(fs.readFileSync(path.join(WORK, 'bake.json')))
  fs.writeFileSync(path.join(OUT, 'check.json'), JSON.stringify(report, null, 2))
  console.log(JSON.stringify(report, null, 2))
}

const step = process.argv[2]
if (step === 'camera') camera()
else if (step === 'prepare') prepare()
else if (step === 'bake') bake()
else if (step === 'compare') compare()
else { console.error('usage: check.js camera|prepare|bake|compare'); process.exit(2) }
