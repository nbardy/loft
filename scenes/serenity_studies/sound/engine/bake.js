#!/usr/bin/env node
// Bake and meter the opening scenes (opening.loft and its successors). Written by the
// author of the opening, not the engine; check.js is the model and is not edited.
//
//   node bake.js gains                       low_gain of the study's ring-crystal and ring-bright (CPU, once)
//   node bake.js run NAME SCENE [k=v ...]    one GPU bake of the first 6.5 s; `levels` expands to the five
//                                            reference levels; `low=bowed|crystal|bright` sets low_gain
//   node bake.js metrics NAME                use1/NAME.json from the stem and the event log
//   node bake.js dump NAME SCENE FRAMES [k=v ...]   swarm-only dump of Vessel, Sprites (identity proof)
const fs = require('node:fs'), path = require('node:path'), os = require('node:os')
const {execFileSync} = require('node:child_process')

const HERE = __dirname, STUDY = path.join(HERE, '..'), ROOT = path.join(HERE, '../../../..')
const OUT = path.join(os.homedir(), 'git/loft/out/audio-engine'), CHECK = path.join(OUT, 'check'), USE = path.join(OUT, 'use1')
const RATE = 48000, N = 500, LEAD = 140, FRAMES = 764, SIX = 6 * RATE
fs.mkdirSync(USE, {recursive: true})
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
    else if (t.startsWith('low=')) out.push(['low_gain', JSON.parse(fs.readFileSync(path.join(USE, 'gains.json')))[t.slice(4)]])
    else if (t.startsWith('lowx=')) { // low=crystal*2.5
      const [name, k] = t.slice(5).split('*')
      out.push(['low_gain', JSON.parse(fs.readFileSync(path.join(USE, 'gains.json')))[name] * Number(k)])
    } else out.push(t.split('='))
  }
  return out.flatMap(([k, v]) => ['--set', `${k}=${v}`])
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

function run(name, scene, tokens) {
  holes(scene)
  const cmd = [path.join(os.homedir(), '.local/bin/agent-build'), '--gpu-share', '--mem', '1', '--max-wait', '40',
    path.join(ROOT, 'target/lab/loft-tools'), 'dump', path.join(HERE, scene), ...sets(tokens),
    '--stream', '--skip-render', '--fps', '96', '--start', String(-LEAD / 96), '--frames', String(FRAMES),
    '--samples-per-frame', String(N), '--trim-leading-samples', String(LEAD * N),
    '--tables', path.join(CHECK, 'tables.json'),
    '--table', `AudioOutBlock=${path.join(USE, name + '.wav32f')}`,
    '--table', `AudioEvents=${path.join(USE, name + '-events.json')}`]
  console.log(cmd.join(' '))
  const t = Date.now()
  execFileSync(cmd[0], cmd.slice(1), {cwd: ROOT, stdio: 'inherit'})
  console.log('wall s (includes the GPU queue):', (Date.now() - t) / 1000)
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
  fs.writeFileSync(path.join(USE, name + '.json'), JSON.stringify(result, null, 2))
  console.log(JSON.stringify(result, null, 2))
}

// node bake.js stage NAME "title" "note" [none]: append one row to stages.json (read-modify-write, never overwrite).
function stage([name, title, note, rest]) {
  const file = path.join(OUT, 'stages.json'), rows = fs.existsSync(file) ? JSON.parse(fs.readFileSync(file)) : []
  const row = {id: 'use1-' + name, title, note, stem: `use1/${name}.wav32f`, ...(rest === 'none' ? {rest: 'none', clip_only: true} : {})}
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

const [, , step, ...args] = process.argv
if (step === 'gains') gains()
else if (step === 'run') run(args[0], args[1], args.slice(2))
else if (step === 'dump') dump(args[0], args[1], Number(args[2]), args.slice(3))
else if (step === 'metrics') metrics(args[0])
else if (step === 'sharing') sharing(args[0], args[1], args[2])
else if (step === 'identity') identity(args[0], args[1])
else if (step === 'stage') stage(args)
else { console.error('usage: bake.js gains | run NAME SCENE [k=v...] | dump NAME SCENE FRAMES | metrics NAME'); process.exit(2) }
