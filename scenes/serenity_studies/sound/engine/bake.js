#!/usr/bin/env node
// Bake and meter the opening scenes (opening.loft and its successors). Written by the
// author of the opening, not the engine; check.js is the model and is not edited.
//
//   node bake.js gains                       low_gain of the study's ring-crystal and ring-bright (CPU, once)
//   node bake.js run NAME SCENE [k=v ...]    one GPU bake of the first 6.5 s; `levels` expands to the five
//                                            reference levels; `low=bowed|crystal|bright` sets low_gain
//                                            TAPS=1 also streams Tap and Carried to use2/NAME-tap.f32, -carried.f32
//   node bake.js metrics NAME                use1/NAME.json from the stem and the event log
//   node bake.js dump NAME SCENE FRAMES [k=v ...]   swarm-only dump of Vessel, Sprites (identity proof)
//   node bake.js compare NAME [USE1NAME]     use1/USE1NAME against use2/NAME over 0 to 6 s: residual dB re use1 rms, correlation
//   node bake.js dial NAME SCENE knob=K metric=M target=T [lo= hi= tol= lo_from=STEM tie=LEVEL] [k=v ...]
//                                            solve a knob for a measured target by bisection over bakes (Use 2)
//   Metrics for dial (mono (L+R)/2): rms03 = rms of 0 to 3 s in dB; roar = rms of 1 to 3 s in dB; hit_over_roar = loudest 100 ms of 0 to 6 s above that rms, dB; hit = that loudest 100 ms, dB re 1.
//   Target T: a number (the metric's value) or STEM+X / use1:STEM+X (the metric of that stem plus X dB).
//   Every bake appends to use2/bakes.jsonl (name, settings, wall seconds, why).
const fs = require('node:fs'), path = require('node:path'), os = require('node:os')
const {execFileSync} = require('node:child_process')

const HERE = __dirname, STUDY = path.join(HERE, '..'), ROOT = path.join(HERE, '../../../..')
const OUT = path.join(os.homedir(), 'git/loft/out/audio-engine'), CHECK = path.join(OUT, 'check'), USE = path.join(OUT, 'use2'), USE1 = path.join(OUT, 'use1')
// FRAMES=1390 in the environment bakes the whole 13 s cue (roar.js does); 764 is the first 6.5 s.
const RATE = 48000, N = 500, LEAD = 140, FRAMES = Number(process.env.FRAMES) || 764, SIX = 6 * RATE
fs.mkdirSync(path.join(USE, 'dial'), {recursive: true})
const f32 = file => { const b = fs.readFileSync(file); return new Float32Array(b.buffer.slice(b.byteOffset, b.byteOffset + b.length)) }

function gains() {
  const film = require(path.join(STUDY, 'film.js')), vessel = require(path.join(STUDY, 'engines/vessel.js'))
  const {ENGINES} = require(path.join(STUDY, 'engines.js'))
  const sc = film.prepare(JSON.parse(fs.readFileSync(path.join(ROOT, 'out/fitted-loft/replay.json'))))
  const core = f32(path.join(CHECK, 'low-core.f32')), ref = JSON.parse(fs.readFileSync(path.join(CHECK, 'reference.json')))
  const result = {bowed: ref.runs.bowed.low_gain}
  for (const [name, engine] of [['crystal', 'ring-crystal'], ['bright', 'ring-bright']]) {
    const dries = [], still = {reference: 1, at: () => [0, 0, 1, 0]}
    const flat = {...sc, frames: sc.frames.map(f => ({...f, head: {...f.head, ...still}})),
      spatialVoice: (L, R, dry) => dries.push(Float32Array.from(dry))}
    vessel(flat, new Float32Array(film.LENGTH), new Float32Array(film.LENGTH), ENGINES.get(engine).params)
    // vent voices (bright) are radiated after the thirteen: keep the first thirteen.
    if (dries.length < 13) throw Error(`${engine}: expected at least 13 dry stems, got ${dries.length}`)
    dries.length = 13
    dries.splice(0, 4)
    let ab = 0, bb = 0
    for (let i = 0; i < SIX; i++) { ab += dries[6][i] * core[i]; bb += core[i] * core[i] }
    result[name] = 2 * ab / bb
  }
  fs.writeFileSync(path.join(USE, 'gains.json'), JSON.stringify(result, null, 2))
  console.log(result)
}

function sets(tokens) {
  const ref = JSON.parse(fs.readFileSync(path.join(CHECK, 'reference.json'))), out = []
  for (const t of tokens) {
    if (t === 'levels') for (const [k, v] of Object.entries(ref.levels)) out.push([k, v])
    else if (t.startsWith('low=')) out.push(['low_gain', JSON.parse(fs.readFileSync(path.join(USE1, 'gains.json')))[t.slice(4)]])
    else if (t.startsWith('lowx=')) { // low=crystal*2.5
      const [name, k] = t.slice(5).split('*')
      out.push(['low_gain', JSON.parse(fs.readFileSync(path.join(USE1, 'gains.json')))[name] * Number(k)])
    } else out.push(t.split('='))
  }
  // loft takes the FIRST --set of a name (crates/loft-passes/src/pipeline/mod.rs apply_overrides: `.find`), so
  // `levels throat_k=0` used to bake throat_k from `levels` and drop the 0 silently (friction F43). Later wins here.
  return [...new Map(out).entries()].flatMap(([k, v]) => ['--set', `${k}=${v}`])
}

// Every `key: value` argument of a dispatch must have its {{KEY}} hole in the shader it names. The engine does not
// check this (a dispatch of the wrong file with the right arguments compiles): see friction log F21.
function holes(scene) {
  const text = fs.readFileSync(path.join(HERE, scene), 'utf8')
  for (const m of text.matchAll(/dispatch\("([^"]+)",\s*"(\w+)",\s*\d+((?:,\s*\w+:\s*"?[\w.\/-]+"?)*)\)/g)) {
    const shader = fs.readFileSync(path.join(HERE, m[1]), 'utf8')
    for (const a of m[3].matchAll(/(\w+):/g)) if (!shader.includes('{{' + a[1].toUpperCase() + '}}'))
      throw Error(`${scene}: dispatch of ${m[1]} passes ${a[1]}: but ${m[1]} has no {{${a[1].toUpperCase()}}}`)
  }
}

// loft check does not read WGSL (friction F20): expand every module with `loft show` and give it to naga.
function validate(scene) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'bake-naga-'))
  const show = execFileSync(path.join(ROOT, 'target/lab/loft'), ['show', path.join(HERE, scene)], {cwd: ROOT, maxBuffer: 1 << 28}).toString()
  let n = 0
  for (const part of show.split(/^\/\/ ===== module (\w+) =====$/m).slice(1).reduce((a, x, i, all) => i % 2 ? a : [...a, [x, all[i + 1]]], [])) {
    if (/^(cull|classify|present|Vis|Shade)/.test(part[0])) continue
    const file = path.join(dir, part[0] + '.wgsl')
    fs.writeFileSync(file, part[1])
    try { execFileSync(path.join(os.homedir(), '.cargo/bin/naga'), [file], {stdio: 'pipe'}) }
    catch (e) { throw Error(`${scene}: naga rejects module ${part[0]}:\n${e.stderr}`) }
    n++
  }
  fs.rmSync(dir, {recursive: true})
  return n
}

// Bake the first 6.5 s into use2/NAME.*, append the record to bakes.jsonl, return the wall seconds (GPU queue included).
function run(name, scene, tokens, why = '') {
  holes(scene)
  validate(scene)
  fs.mkdirSync(path.dirname(path.join(USE, name)), {recursive: true})
  const cmd = [path.join(os.homedir(), '.local/bin/agent-build'), '--gpu-share', '--mem', '1', '--max-wait', '40',
    path.join(ROOT, 'target/lab/loft-tools'), 'dump', path.join(HERE, scene), ...sets(tokens),
    '--stream', '--skip-render', '--fps', '96', '--start', String(-LEAD / 96), '--frames', String(FRAMES),
    '--samples-per-frame', String(N), '--trim-leading-samples', String(LEAD * N),
    '--tables', path.join(CHECK, 'tables.json'),
    '--table', `AudioOutBlock=${path.join(USE, name + '.wav32f')}`,
    '--table', `AudioEvents=${path.join(USE, name + '-events.json')}`,
    // TAPS=1: also stream, per frame from the first lead frame (raw f32 is not trimmed), the scene's Tap rows and every
    // place's carried signal at the ears (listen's Carried: 17 places x 500 samples x L, R). Their sum is the stem.
    ...(process.env.TAPS === 'tap' ? ['--table', `Tap=${path.join(USE, name + '-tap.f32')}`] : process.env.TAPS ? ['--table', `Tap=${path.join(USE, name + '-tap.f32')}`, '--table', `Carried=${path.join(USE, name + '-carried.f32')}`] : [])]
  console.log(cmd.join(' '))
  const t = Date.now()
  // stderr is read for agent-build's "gpu acquired after XmYs": the queue wait is not the bake.
  const r = require('node:child_process').spawnSync(cmd[0], cmd.slice(1), {cwd: ROOT, stdio: ['inherit', 'inherit', 'pipe'], maxBuffer: 1 << 26})
  process.stderr.write(r.stderr)
  if (r.status !== 0) {
    fs.appendFileSync(path.join(USE, 'bakes.jsonl'), JSON.stringify({name, scene, set: tokens, failed: r.status, why}) + '\n')
    throw Error(`bake ${name} exited ${r.status}`)
  }
  const wall = (Date.now() - t) / 1000, q = /acquired after (?:(\d+)m)?(\d+)s/.exec(r.stderr.toString())
  const queue = q ? Number(q[1] ?? 0) * 60 + Number(q[2]) : 0
  console.log(`wall s ${wall} (GPU queue ${queue}, bake ${(wall - queue).toFixed(1)})`)
  fs.appendFileSync(path.join(USE, 'bakes.jsonl'), JSON.stringify({name, scene, set: tokens, wall_s: wall, queue_s: queue, bake_s: wall - queue, why}) + '\n')
  return wall - queue
}

function dump(name, scene, frames, tokens) {
  const fork = scene.includes('opening'), tables = path.join(USE, 'dials-only.json')
  if (!fork) fs.writeFileSync(tables, JSON.stringify({Dials: JSON.parse(fs.readFileSync(path.join(CHECK, 'tables.json'))).Dials}))
  const cmd = [path.join(os.homedir(), '.local/bin/agent-build'), '--gpu-share', '--mem', '1', '--max-wait', '40',
    path.join(ROOT, 'target/lab/loft-tools'), 'dump', path.join(fork ? HERE : ROOT, scene), ...sets(tokens),
    ...(fork ? ['--omit-pass', 'vessel_sources', '--omit-pass', 'ring', '--omit-pass', 'vessel_throat', '--omit-pass', 'listen'] : []),
    '--skip-render', '--fps', '96', '--start', String(-LEAD / 96), '--frames', String(frames),
    '--tables', fork ? path.join(CHECK, 'tables.json') : tables,
    ...['Vessel', 'Sprites', 'Flies'].flatMap(t => ['--table', `${t}=${path.join(USE, `${name}-${t}.f32`)}`])]
  console.log(cmd.join(' '))
  execFileSync(cmd[0], cmd.slice(1), {cwd: ROOT, stdio: 'inherit'})
}

// Bit-for-bit comparison of the film's swarm and the fork: Vessel whole, and the first `kept` floats of
// each row of Sprites (4 of 5 vec4) and Flies (9 of 10 vec4). Prints the counts and the first difference.
function identity(a, b) {
  const report = {}
  const rows = {Vessel: [null, null], Sprites: [16, 20], Flies: [36, 40]}
  for (const [t, [keep, width]] of Object.entries(rows)) {
    const x = fs.readFileSync(path.join(USE, `${a}-${t}.f32`)), y = fs.readFileSync(path.join(USE, `${b}-${t}.f32`))
    let same = 0, differ = 0, first = null
    if (!keep) { // Vessel: one row
      const n = Math.min(x.length, y.length) >> 2
      for (let i = 0; i < n; i++) { if (x.readUInt32LE(4 * i) === y.readUInt32LE(4 * i)) same++; else { differ++; first ??= i } }
      report[t] = {bytes: [x.length, y.length], words_same: same, words_differ: differ, first_difference_word: first}
    } else {
      const wa = x.length / 4 / (t === 'Flies' ? 36 : 16), wb = y.length / 4 / width
      const nrows = Math.min(wa, wb)
      for (let r = 0; r < nrows; r++) for (let i = 0; i < keep; i++) {
        const u = x.readUInt32LE(4 * (r * keep + i)), v = y.readUInt32LE(4 * (r * width + i))
        if (u === v) same++; else { differ++; first ??= [r, i] }
      }
      report[t] = {rows: [wa, wb], words_compared: same + differ, words_same: same, words_differ: differ, first_difference_row_word: first}
    }
  }
  console.log(JSON.stringify(report, null, 2))
  fs.writeFileSync(path.join(USE, 'identity.json'), JSON.stringify(report, null, 2))
}

function wav(file) {
  const b = fs.readFileSync(file)
  let at = 12
  while (b.toString('latin1', at, at + 4) !== 'data') at += 8 + b.readUInt32LE(at + 4)
  const all = new Float32Array(b.buffer.slice(b.byteOffset + at + 8)), n = all.length >> 1
  const L = new Float32Array(n), R = new Float32Array(n)
  for (let i = 0; i < n; i++) { L[i] = all[2 * i]; R[i] = all[2 * i + 1] }
  return {L, R}
}

// In-place radix-2 FFT.
function fft(re, im) {
  const n = re.length
  for (let i = 1, j = 0; i < n; i++) {
    let bit = n >> 1
    for (; j & bit; bit >>= 1) j ^= bit
    j ^= bit
    if (i < j) { [re[i], re[j]] = [re[j], re[i]]; [im[i], im[j]] = [im[j], im[i]] }
  }
  for (let len = 2; len <= n; len <<= 1) {
    const a = -2 * Math.PI / len, wr = Math.cos(a), wi = Math.sin(a)
    for (let i = 0; i < n; i += len) {
      let cr = 1, ci = 0
      for (let k = 0; k < len / 2; k++) {
        const u = i + k, v = i + k + len / 2
        const xr = re[v] * cr - im[v] * ci, xi = re[v] * ci + im[v] * cr
        re[v] = re[u] - xr; im[v] = im[u] - xi; re[u] += xr; im[u] += xi
        const t = cr * wr - ci * wi; ci = cr * wi + ci * wr; cr = t
      }
    }
  }
}

function events(file) {
  const words = new Uint32Array(new Float32Array(JSON.parse(fs.readFileSync(file))).buffer), rows = new Float32Array(words.buffer)
  const out = {impact: [], heat: []}
  for (let r = 0; r * 16 < words.length; r++) {
    const kind = words[r * 16 + 13] & 255, t = rows[r * 16 + 3]
    if (kind === 1) out.impact.push({t, J: rows[r * 16 + 7], id: words[r * 16 + 12]})
    if (kind === 10) out.heat.push({t, J: rows[r * 16 + 7], id: words[r * 16 + 12]})
  }
  return out
}

// The two numbers `dial` aims at, on (L+R)/2: rms of 0 to 3 s, and the loudest 100 ms (hop 10 ms) of 0 to 6 s.
function dialMetrics(file) {
  const {L, R} = wav(file), mono = new Float32Array(SIX)
  for (let i = 0; i < SIX; i++) mono[i] = (L[i] + R[i]) / 2
  let e = 0
  for (let i = 0; i < 3 * RATE; i++) e += mono[i] * mono[i]
  const rms03 = Math.sqrt(e / (3 * RATE))
  let hit = 0
  for (let at = 0; at + 4800 <= SIX; at += 480) {
    let w = 0
    for (let i = at; i < at + 4800; i++) w += mono[i] * mono[i]
    hit = Math.max(hit, Math.sqrt(w / 4800))
  }
  // 1 to 3 s: the roar alone. The first second is the pressure pulse of the first flashes, so rms03 does not follow roar_trim.
  let r = 0
  for (let i = RATE; i < 3 * RATE; i++) r += mono[i] * mono[i]
  return {roar_db: 20 * Math.log10(Math.sqrt(r / (2 * RATE))), hit_db: 20 * Math.log10(hit), rms03_db: 20 * Math.log10(rms03), hit_over_rms03_db: 20 * Math.log10(hit / rms03), hit_100ms_rms: hit, rms03}
}

function metrics(name) {
  const {L, R} = wav(path.join(USE, name + '.wav32f')), ev = events(path.join(USE, name + '-events.json'))
  const inSix = e => e.t >= 0 && e.t < 6
  let e2 = 0, peak = 0
  const mono = new Float32Array(SIX)
  for (let i = 0; i < SIX; i++) {
    e2 += (L[i] * L[i] + R[i] * R[i]) / 2
    peak = Math.max(peak, Math.abs(L[i]), Math.abs(R[i]))
    mono[i] = (L[i] + R[i]) / 2
  }
  const size = 1 << 19, re = new Float64Array(size), im = new Float64Array(size)
  for (let i = 0; i < SIX; i++) re[i] = mono[i] * (0.5 - 0.5 * Math.cos(2 * Math.PI * i / SIX))
  fft(re, im)
  const edges = [20, 60, 150, 1000, 8000], share = []
  let total = 0
  const bandE = edges.slice(1).map((hi, b) => {
    let e = 0
    for (let k = Math.ceil(edges[b] * size / RATE); k < Math.floor(hi * size / RATE); k++) e += re[k] * re[k] + im[k] * im[k]
    total += e
    return e
  })
  bandE.forEach(e => share.push(+(e / total).toFixed(4)))
  let hit = {rms: 0, t: 0}
  for (let at = 0; at + 4800 <= SIX; at += 480) {
    let e = 0
    for (let i = at; i < at + 4800; i++) e += mono[i] * mono[i]
    const r = Math.sqrt(e / 4800)
    if (r > hit.rms) hit = {rms: r, t: (at + 2400) / RATE}
  }
  const stat = list => ({n: list.length, mean_J: list.length ? list.reduce((a, e) => a + e.J, 0) / list.length : 0})
  const result = {name, strikes_0_6s: ev.impact.filter(inSix).length, flashes_0_6s: ev.heat.filter(inSix).length,
    strike_impulse: stat(ev.impact.filter(inSix)),
    rms: Math.sqrt(e2 / SIX), peak, band_energy_share: {'20-60': share[0], '60-150': share[1], '150-1000': share[2], '1000-8000': share[3]},
    hit_100ms_rms: hit.rms, hit_time_s: hit.t, note: 'rms and peak over both channels, bands and hit on (L+R)/2, hit = 100 ms window, hop 10 ms, centre time'}
  result.dial_metrics = dialMetrics(path.join(USE, name + '.wav32f'))
  fs.writeFileSync(path.join(USE, name + '.json'), JSON.stringify(result, null, 2))
  console.log(JSON.stringify(result, null, 2))
}

// node bake.js stage NAME "title" "note" [none]: append one row to stages.json (read-modify-write, never overwrite).
function stage([name, title, note, rest]) {
  const file = path.join(OUT, 'stages.json'), rows = fs.existsSync(file) ? JSON.parse(fs.readFileSync(file)) : []
  const row = {id: 'use2-' + name, title, note, stem: `use2/${name}.wav32f`, clip_only: true, ...(rest === 'none' ? {rest: 'none'} : {})}
  const at = rows.findIndex(r => r.id === row.id)
  if (at >= 0) rows[at] = row; else rows.push(row)
  fs.writeFileSync(file, JSON.stringify(rows, null, 2))
}

// node bake.js sharing ALL CHAMBER THROAT: is the stem with both sounds on one hull the sum of the two alone?
// r = ALL - (CHAMBER + THROAT), left channel and right. Reports rms of r against rms of ALL, per second, and the
// throat as it sounds inside ALL (ALL - CHAMBER) against the throat alone, over the loudest 400 ms and elsewhere.
function sharing(all, chamber, throat) {
  const A = wav(path.join(USE, all + '.wav32f')), C = wav(path.join(USE, chamber + '.wav32f')), T = wav(path.join(USE, throat + '.wav32f'))
  const rms = (x, from, to) => { let e = 0; for (let i = from; i < to; i++) e += x[i] * x[i]; return Math.sqrt(e / (to - from)) }
  const db = x => 20 * Math.log10(Math.max(x, 1e-30))
  const out = {}
  for (const ch of ['L', 'R']) {
    const a = A[ch], c = C[ch], t = T[ch], n = SIX
    const r = new Float32Array(n), inside = new Float32Array(n)
    for (let i = 0; i < n; i++) { r[i] = a[i] - c[i] - t[i]; inside[i] = a[i] - c[i] }
    const perSecond = []
    for (let k = 0; k < 6; k++) perSecond.push({s: k, all_rms: rms(a, k * RATE, (k + 1) * RATE), residual_rms: rms(r, k * RATE, (k + 1) * RATE),
      residual_db: db(rms(r, k * RATE, (k + 1) * RATE) / rms(a, k * RATE, (k + 1) * RATE)),
      throat_alone_rms: rms(t, k * RATE, (k + 1) * RATE), throat_inside_all_rms: rms(inside, k * RATE, (k + 1) * RATE)})
    // Loudest 400 ms of ALL
    let at = 0, top = 0
    for (let i = 0; i + 19200 <= n; i += 2400) { const v = rms(a, i, i + 19200); if (v > top) { top = v; at = i } }
    out[ch] = {residual_db_whole_0_6s: db(rms(r, 0, n) / rms(a, 0, n)), per_second: perSecond,
      loudest_400ms_start_s: at / RATE, throat_gain_in_loudest_400ms_db: db(rms(inside, at, at + 19200) / rms(t, at, at + 19200)),
      throat_gain_0_6s_db: db(rms(inside, 0, n) / rms(t, 0, n)), throat_alone_rms_0_6s: rms(t, 0, n)}
  }
  fs.writeFileSync(path.join(USE, 'sharing.json'), JSON.stringify(out, null, 2))
  console.log(JSON.stringify(out, null, 2))
}

// node bake.js compare NAME [USE1NAME]: sample-by-sample, per channel, over 0 to 6 s. Residual = use2 - use1; dB is
// 20 log10 (rms residual / rms use1); correlation is Pearson. Also per second, to see where the residual lives.
function compare(name, old = name) {
  const A = wav(path.join(USE1, old + '.wav32f')), B = wav(path.join(USE, name + '.wav32f')), out = {name, against: 'use1/' + old}
  const rms = (x, from, to) => { let e = 0; for (let i = from; i < to; i++) e += x[i] * x[i]; return Math.sqrt(e / (to - from)) }
  for (const ch of ['L', 'R']) {
    const a = A[ch], b = B[ch], r = new Float32Array(SIX)
    let ab = 0, aa = 0, bb = 0
    for (let i = 0; i < SIX; i++) { r[i] = b[i] - a[i]; ab += a[i] * b[i]; aa += a[i] * a[i]; bb += b[i] * b[i] }
    out[ch] = {residual_db: 20 * Math.log10(rms(r, 0, SIX) / rms(a, 0, SIX)), correlation: ab / Math.sqrt(aa * bb),
      use1_rms: rms(a, 0, SIX), use2_rms: rms(b, 0, SIX),
      per_second_db: Array.from({length: 6}, (_, k) => +(20 * Math.log10(rms(r, k * RATE, (k + 1) * RATE) / rms(a, k * RATE, (k + 1) * RATE))).toFixed(1))}
  }
  fs.writeFileSync(path.join(USE, name + '-vs-use1.json'), JSON.stringify(out, null, 2))
  console.log(JSON.stringify(out))
}

// node bake.js dial NAME SCENE knob=K metric=M target=T [lo=1 hi=4 tol=0.1 lo_from=STEM] [k=v ...]
// Bisection on log K between lo and hi. The metric must rise with the knob. Each probe is a bake of SCENE with K set
// (use2/dial/NAME-pN.*); the probe that lands within tol dB becomes the stem NAME. lo_from = a stem whose metric is the
// value at lo (saves the bake); hi is always baked, so a target hi cannot reach is an error, not a silent extrapolation.
function dial(name, scene, tokens) {
  const opt = {lo: '1', hi: '4', tol: '0.1'}, rest = []
  for (const t of tokens) { const m = /^(knob|metric|target|lo|hi|tol|lo_from|tie)=(.*)$/.exec(t); if (m) opt[m[1]] = m[2]; else rest.push(t) }
  for (const k of ['knob', 'metric', 'target']) if (!opt[k]) throw Error('dial needs ' + k + '=')
  const keyOf = {rms03: 'rms03_db', roar: 'roar_db', hit_over_roar: 'hit_over_rms03_db', hit: 'hit_db'}
  if (!keyOf[opt.metric]) throw Error('metric: rms03, roar, hit_over_roar or hit')
  const measure = file => dialMetrics(file)[keyOf[opt.metric]]
  let target = Number(opt.target)
  if (Number.isNaN(target)) {
    const m = /^(?:(use1):)?([\w-]+)([+-][\d.]+)$/.exec(opt.target)
    if (!m) throw Error('target: a number or [use1:]STEM+dB')
    target = measure(path.join(m[1] ? USE1 : USE, m[2] + '.wav32f')) + Number(m[3])
  }
  const probes = []
  let seconds = 0
  const probe = (x, label) => {
    const id = `dial/${name}-p${probes.length}`
    // tie=KEY: a level the knob must carry with it (the choke ceiling, for the hit). Its reference value is scaled by the
    // knob and `levels` stops setting it, so one --set per key.
    const ref = JSON.parse(fs.readFileSync(path.join(CHECK, 'reference.json'))).levels
    const toks = rest.flatMap(t => t === 'levels' && opt.tie ? Object.entries(ref).filter(([k]) => k !== opt.tie).map(([k, v]) => `${k}=${v}`) : [t])
    if (opt.tie) toks.push(`${opt.tie}=${ref[opt.tie] * x}`)
    seconds += run(id, scene, [...toks, `${opt.knob}=${x}`], `dial ${name}: ${opt.knob}=${x}${opt.tie ? ' tie ' + opt.tie : ''}`)
    const value = measure(path.join(USE, id + '.wav32f'))
    probes.push({id, [opt.knob]: x, value, error_db: value - target})
    console.log(`probe ${probes.length}: ${opt.knob}=${x.toFixed(4)} ${opt.metric}=${value.toFixed(3)} (target ${target.toFixed(3)})`)
    return value
  }
  let lo = Number(opt.lo), hi = Number(opt.hi)
  const vlo = opt.lo_from ? measure(path.join(USE, opt.lo_from + '.wav32f')) : probe(lo)
  if (vlo > target) throw Error(`dial: already above target at ${opt.knob}=${lo} (${vlo.toFixed(2)} > ${target.toFixed(2)})`)
  if (probe(hi) < target) throw Error(`dial: ${opt.knob}=${hi} does not reach the target`)
  let won = Math.abs(probes[probes.length - 1].error_db) <= Number(opt.tol) ? probes.length - 1 : -1
  while (won < 0) {
    const mid = Math.sqrt(lo * hi), v = probe(mid)
    if (Math.abs(v - target) <= Number(opt.tol)) won = probes.length - 1
    else if (v < target) lo = mid
    else hi = mid
    if (probes.length > 14) throw Error('dial: 14 probes without landing; widen tol')
  }
  const w = probes[won]
  for (const ext of ['.wav32f', '-events.json']) fs.copyFileSync(path.join(USE, w.id + ext), path.join(USE, name + ext))
  const result = {name, scene, knob: opt.knob, metric: opt.metric, target, solved: w[opt.knob], achieved: w.value, error_db: w.error_db,
    bakes: probes.length, seconds_wall: seconds, lo_from: opt.lo_from ?? null, probes}
  fs.writeFileSync(path.join(USE, name + '-dial.json'), JSON.stringify(result, null, 2))
  console.log(JSON.stringify({...result, probes: undefined}))
  metrics(name)
}

const [, , step, ...args] = process.argv
if (step === 'gains') gains()
else if (step === 'run') run(args[0], args[1], args.slice(2), process.env.WHY ?? '')
else if (step === 'dump') dump(args[0], args[1], Number(args[2]), args.slice(3))
else if (step === 'metrics') metrics(args[0])
else if (step === 'sharing') sharing(args[0], args[1], args[2])
else if (step === 'identity') identity(args[0], args[1])
else if (step === 'stage') stage(args)
else if (step === 'compare') compare(args[0], args[1])
else if (step === 'dial') dial(args[0], args[1], args.slice(2))
else if (step === 'validate') console.log(validate(args[0]), 'modules valid')
else { console.error('usage: bake.js gains | run NAME SCENE [k=v...] | dump NAME SCENE FRAMES | metrics NAME'); process.exit(2) }
