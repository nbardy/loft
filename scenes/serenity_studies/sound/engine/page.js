#!/usr/bin/env node
// The film's opening, the original score against each stage of the audio-engine work.
//   node scenes/serenity_studies/sound/engine/page.js
// Writes ~/git/loft/out/audio-engine/ (env AUDIO_ENGINE_OUT overrides): index.html, metrics.json,
// <id>.wav (16-bit, 18 s), media/<id>-6s.{wav,mp4}. A row's optional `section` groups it: the section whose rows were appended last
// is shown first and open, the others (and rows with no section) fold under <details>; a row's optional `heading` starts a block
// in its section, and `block: "tear"` adds the tear's before-and-after picture and words (roar/tear/proof.json). Rows come from OUT/stages.json (created with the
// two initial rows if missing, never rewritten): {id, title, note, engine | stem, gain_from?, rest?: "none", clip_only?}.
//
// What it reproduces from ../render.js --round 3 (render.js runs on require, so nothing can be imported;
// functions copied from it are marked "render.js"):
//  1. film.bakeOriginal(replay) is the original mix and gives the peak scale `scale0` (render.js "exact").
//  2. rest = film.renderRest(scene, L, R, true) then film.master (render.js `rest`).
//  3. A JavaScript chamber stem = chamber(name) then film.master (render.js `stem`). A WAV stem is the
//     raw chamber stem as vessel.js leaves it (engine/check.js compares it to vessel() before the
//     master), so it is padded to 18 s and passed through the same film.master.
//  4. The fizz layer (engines/fizz.js through film.master, shipped level) is added to every row but the
//     original, outside the chamber gain (render.js `fizz`, `bedOf`).
//  5. mix = scale0 * (rest + fizz + g * chamber), in float64 (render.js `mixOf`).
//  6. g solved by 40 bisection steps in dB so 0-5 s has the original's BS.1770 gated loudness + 0.8 LU
//     (render.js round 3 OFFSET, `openingLufs`, `lufs` copied). A row with gain_from reuses that row's g.
//  7. 16-bit WAV by render.js writeWav (copied), and the original's WAV is asserted equal to
//     out/fitted-loft/score.wav byte for byte, as render.js reports in manifest `check`.
// Not reproduced: render.js's headroom search, the doot report, spectrograms, round-1/2 rows.
// Meters (integrated LUFS by FFmpeg ebur128 and the 4x true peak) are called from tools/audio_qa/
// spectral_metrics.py; the checks are tools/loft-verify/serenity-audio.py, run as a program.
const fs = require('node:fs'), path = require('node:path'), os = require('node:os'), crypto = require('node:crypto')
const {execFileSync, spawnSync} = require('node:child_process')

const HERE = __dirname, STUDY = path.join(HERE, '..'), ROOT = path.join(HERE, '../../../..')
const film = require(path.join(STUDY, 'film.js'))
const {ENGINES, chamber} = require(path.join(STUDY, 'engines.js'))
const PRIMARY = path.resolve(execFileSync('git', ['rev-parse', '--git-common-dir'], {cwd: HERE}).toString().trim(), '..')
const OUT = path.resolve(process.env.AUDIO_ENGINE_OUT || path.join(os.homedir(), 'git/loft/out/audio-engine'))
const REPLAY = path.join(PRIMARY, 'out/fitted-loft/replay.json')
const SCORE = path.join(PRIMARY, 'out/fitted-loft/score.wav')
const FILM = path.join(PRIMARY, 'out/serenity-cinema/Serenity-Cinema-48.mp4')
const CACHE = path.join(OUT, 'cache'), MEDIA = path.join(OUT, 'media')
const ROUND3_CACHE = path.join(PRIMARY, 'out/serenity-studies/sound-round3/cache') // same keys, read-through only
fs.mkdirSync(CACHE, {recursive: true}); fs.mkdirSync(MEDIA, {recursive: true})
const {RATE, LENGTH} = film, FIVE = 5 * RATE, SIX = 6 * RATE

const sha = (...parts) => {
  const h = crypto.createHash('sha256')
  for (const p of parts) h.update(Buffer.isBuffer(p) ? p : String(p)), h.update('\0')
  return h.digest('hex')
}
const source = file => fs.readFileSync(path.join(STUDY, file))
// render.js DEPENDS
const DEPENDS = [source('film.js'), source('engines/common.js'),
  fs.readFileSync(path.join(STUDY, '../../orbital_burn/preview.js')),
  fs.readFileSync(path.join(ROOT, 'stdlib/audio/spatial/propagation.js'))]
const replayBytes = fs.readFileSync(REPLAY)
const replay = JSON.parse(replayBytes)

// ---- stages.json ----
const STAGES = path.join(OUT, 'stages.json')
if (!fs.existsSync(STAGES)) fs.writeFileSync(STAGES, JSON.stringify([
  {id: 'study', title: 'Study round 3: ring-bowed (JavaScript, from the recorded replay)', note: 'The reference: scenes/serenity_studies/sound/engines/vessel.js and low.js.', engine: 'ring-bowed'},
  {id: 'rework1', title: 'Rework 1: the same vessel on the audio engine (GPU, from the swarm\'s own tables)', note: 'stdlib::audio::modal::ring and listen, scenes/serenity_studies/sound/engine/vessel.loft.', stem: 'check/bowed.wav32f', gain_from: 'study'},
], null, 2) + '\n')
// rows with `plain` are bare audio (no mix, no meter): see plainRows below
const stagesAll = JSON.parse(fs.readFileSync(STAGES)), stages = stagesAll.filter(r => !r.plain), plainRows = stagesAll.filter(r => r.plain)
{
  const seen = new Set(['original'])
  for (const s of stages) {
    if (!/^[a-z0-9][a-z0-9_-]*$/i.test(s.id || '') || seen.has(s.id)) throw Error(`stages.json: bad or duplicate id ${JSON.stringify(s.id)}`)
    seen.add(s.id)
    if (!!s.engine === !!s.stem) throw Error(`stages.json: row ${s.id} needs exactly one of engine, stem`)
    if (s.engine && !ENGINES.has(s.engine)) throw Error(`stages.json: ${s.id}: ${s.engine} is not an engine`)
    if (s.gain_from && !stages.some(o => o.id === s.gain_from && o !== s)) throw Error(`stages.json: ${s.id}: gain_from ${s.gain_from} is not another row`)
  }
}

// ---- caches, writer, loudness (render.js) ----
function cached(key, make) { // render.js `cached`, with a read-through to round 3's cache
  const name = key.slice(0, 24) + '.f32', file = path.join(CACHE, name), old = path.join(ROUND3_CACHE, name)
  if (!fs.existsSync(file) && fs.existsSync(old)) fs.copyFileSync(old, file)
  if (fs.existsSync(file)) {
    const b = fs.readFileSync(file), all = new Float32Array(b.buffer, b.byteOffset, b.length / 4)
    return {L: all.subarray(0, LENGTH), R: all.subarray(LENGTH), cached: true}
  }
  const {L, R} = make()
  const all = new Float32Array(2 * LENGTH)
  all.set(L, 0); all.set(R, LENGTH)
  fs.writeFileSync(file, Buffer.from(all.buffer))
  return {L, R, cached: false}
}
function writeWav(file, L, R, scale = 1) { // render.js writeWav: 16-bit PCM, Math.round(x * 32767)
  const count = L.length, data = Buffer.alloc(44 + count * 4)
  data.write('RIFF', 0); data.writeUInt32LE(data.length - 8, 4); data.write('WAVEfmt ', 8)
  data.writeUInt32LE(16, 16); data.writeUInt16LE(1, 20); data.writeUInt16LE(2, 22)
  data.writeUInt32LE(RATE, 24); data.writeUInt32LE(RATE * 4, 28); data.writeUInt16LE(4, 32)
  data.writeUInt16LE(16, 34); data.write('data', 36); data.writeUInt32LE(count * 4, 40)
  const q = x => Math.max(-32768, Math.min(32767, Math.round(x * scale * 32767)))
  for (let i = 0; i < count; i++) { data.writeInt16LE(q(L[i]), 44 + 4 * i); data.writeInt16LE(q(R[i]), 46 + 4 * i) }
  fs.writeFileSync(file, data)
  return sha(data)
}
function lufs(L, R, from, to) { // render.js lufs: BS.1770-4 gated, stereo, 48 kHz (used only to solve the gain)
  const k = x => {
    const out = new Float64Array(to - from)
    let a1 = 0, a2 = 0, b1 = 0, b2 = 0, c1 = 0, c2 = 0, d1 = 0, d2 = 0
    for (let i = from; i < to; i++) {
      const v = x[i]
      const s = 1.53512485958697 * v - 2.69169618940638 * a1 + 1.19839281085285 * a2 + 1.69065929318241 * b1 - .73248077421585 * b2
      a2 = a1; a1 = v; b2 = b1; b1 = s
      const h = s - 2 * c1 + c2 + 1.99004745483398 * d1 - .99007225036621 * d2
      c2 = c1; c1 = s; d2 = d1; d1 = h
      out[i - from] = h * h
    }
    return out
  }
  const l = k(L), r = k(R), block = .4 * RATE, hop = .1 * RATE, powers = []
  for (let s = 0; s + block <= l.length; s += hop) {
    let p = 0
    for (let i = s; i < s + block; i++) p += l[i] + r[i]
    powers.push(p / block)
  }
  const loud = p => -.691 + 10 * Math.log10(p)
  const mean = a => a.reduce((x, y) => x + y, 0) / a.length
  const abs = powers.filter(p => loud(p) > -70)
  const rel = loud(mean(abs)) - 10
  return loud(mean(abs.filter(p => loud(p) > rel)))
}

// ---- WAV reader: walks chunks; float32, or 16/24-bit PCM; stereo at 48 kHz ----
function readWav(file) {
  const b = fs.readFileSync(file)
  if (b.toString('latin1', 0, 4) !== 'RIFF' || b.toString('latin1', 8, 12) !== 'WAVE') throw Error(`${file}: not a RIFF/WAVE file`)
  let fmt = null, data = null
  for (let p = 12; p + 8 <= b.length;) {
    const id = b.toString('latin1', p, p + 4), size = b.readUInt32LE(p + 4), body = p + 8
    if (id === 'fmt ') {
      let tag = b.readUInt16LE(body)
      if (tag === 0xFFFE) tag = b.readUInt16LE(body + 24) // WAVE_FORMAT_EXTENSIBLE sub-format
      fmt = {tag, channels: b.readUInt16LE(body + 2), rate: b.readUInt32LE(body + 4), bits: b.readUInt16LE(body + 14)}
    } else if (id === 'data') data = b.subarray(body, Math.min(b.length, body + size))
    p = body + size + (size & 1)
  }
  if (!fmt || !data) throw Error(`${file}: no fmt or data chunk`)
  if (fmt.channels !== 2 || fmt.rate !== RATE) throw Error(`${file}: need stereo ${RATE} Hz, got ${fmt.channels} ch ${fmt.rate} Hz`)
  const width = fmt.bits / 8, n = Math.floor(data.length / (2 * width))
  const get = fmt.tag === 3 && fmt.bits === 32 ? o => data.readFloatLE(o)
    : fmt.tag === 1 && fmt.bits === 16 ? o => data.readInt16LE(o) / 32768
    : fmt.tag === 1 && fmt.bits === 24 ? o => data.readIntLE(o, 3) / 8388608 : null
  if (!get) throw Error(`${file}: unsupported format tag ${fmt.tag} with ${fmt.bits} bits`)
  if (n > LENGTH) throw Error(`${file}: ${n} frames is longer than the film's ${LENGTH}`)
  const L = new Float32Array(LENGTH), R = new Float32Array(LENGTH) // padded with silence to 18 s
  for (let i = 0; i < n; i++) { L[i] = get(2 * width * i); R[i] = get(2 * width * i + width) }
  return {L, R, frames: n}
}

// ---- the film's own path ----
const exactKey = sha('exact', ...DEPENDS, source('engines/original.js'), replayBytes)
let scale0
const exact = cached(exactKey, () => { const o = film.bakeOriginal(replay); scale0 = o.scale; return o })
const scaleFile = path.join(CACHE, exactKey.slice(0, 24) + '.scale'), oldScale = path.join(ROUND3_CACHE, exactKey.slice(0, 24) + '.scale')
if (scale0 !== undefined) fs.writeFileSync(scaleFile, String(scale0))
else if (!fs.existsSync(scaleFile) && fs.existsSync(oldScale)) fs.copyFileSync(oldScale, scaleFile)
scale0 = Number(fs.readFileSync(scaleFile, 'utf8'))

let scene
const sceneOf = () => scene || (scene = film.prepare(replay))
const rest = cached(sha('rest', ...DEPENDS, replayBytes), () => {
  const L = new Float32Array(LENGTH), R = new Float32Array(LENGTH)
  film.renderRest(sceneOf(), L, R, true)
  film.master(L, R)
  return {L, R}
})
function jsStem(name, render, file) { // render.js `stem`
  const engine = ENGINES.get(name)
  const id = engine?.params ? name + JSON.stringify(engine.params) : name
  const key = sha('stem', id, ...DEPENDS, source(file || (engine ? engine.file : 'film.js')), replayBytes)
  return cached(key, () => {
    const L = new Float32Array(LENGTH), R = new Float32Array(LENGTH)
    const t0 = Date.now()
    render(sceneOf(), L, R)
    film.master(L, R)
    console.log(`rendered ${name} in ${((Date.now() - t0) / 1000).toFixed(1)} s`)
    return {L, R}
  })
}
const fizz = jsStem('fizz', require(path.join(STUDY, 'engines/fizz.js')), 'engines/fizz.js')
const ZERO = {L: new Float32Array(LENGTH), R: new Float32Array(LENGTH)}
// A row with rest: "none" carries the film's other stems itself (its stem holds the throat too),
// so the JavaScript rest is left out of its mix.
// bedGain scales the film's other sound (rest + fizz) for a row's `bed_db` (default 0: the film's own balance)
const mixOf = (c, g, bed, n = LENGTH, others = rest, bedGain = 1) => { // render.js mixOf / openingLufs (n = FIVE)
  const L = new Float64Array(n), R = new Float64Array(n)
  for (let i = 0; i < n; i++) {
    L[i] = scale0 * (bedGain * (others.L[i] + bed.L[i]) + g * c.L[i]); R[i] = scale0 * (bedGain * (others.R[i] + bed.R[i]) + g * c.R[i])
  }
  return {L, R}
}
const restOf = row => row.rest === 'none' ? ZERO : rest
// ---- levels of the three things that meet in a mix (a roar row with `shell_stem`: the chamber stem with the roar's gain at zero) ----
function fftInPlace(re, im) {
  const n = re.length
  for (let i = 1, j = 0; i < n; i++) { let bit = n >> 1; for (; j & bit; bit >>= 1) j ^= bit; j ^= bit; if (i < j) { [re[i], re[j]] = [re[j], re[i]]; [im[i], im[j]] = [im[j], im[i]] } }
  for (let len = 2; len <= n; len <<= 1) {
    const a = -2 * Math.PI / len, wr = Math.cos(a), wi = Math.sin(a)
    for (let i = 0; i < n; i += len) { let cr = 1, ci = 0
      for (let k = 0; k < len / 2; k++) { const u = i + k, v = i + k + len / 2, xr = re[v] * cr - im[v] * ci, xi = re[v] * ci + im[v] * cr
        re[v] = re[u] - xr; im[v] = im[u] - xi; re[u] += xr; im[u] += xi; const t = cr * wr - ci * wi; ci = cr * wi + ci * wr; cr = t } }
  }
}
// mean square over 0 to 6 s of one channel in [lo, hi] Hz (Hann window; lo = 0, hi = RATE/2 is the whole), averaged over L and R
function bandMs(sig, lo, hi) {
  let total = 0
  for (const ch of ['L', 'R']) {
    const size = 1 << 19, re = new Float64Array(size), im = new Float64Array(size)
    let wsum = 0
    for (let i = 0; i < SIX; i++) { const w = 0.5 - 0.5 * Math.cos(2 * Math.PI * (i + 0.5) / SIX); re[i] = sig[ch][i] * w; wsum += w * w }
    fftInPlace(re, im)
    let e = 0
    for (let k = Math.max(1, Math.ceil(lo * size / RATE)); k <= Math.min(size / 2, Math.floor(hi * size / RATE)); k++) e += 2 * (re[k] * re[k] + im[k] * im[k]) / (size * wsum)
    total += e / 2
  }
  return total
}
const db10 = x => 10 * Math.log10(Math.max(x, 1e-30))
function levelsOf(row, g, bedGain) {
  const full = chamberOf(row), hasShell = !!row.shell_stem, shell = hasShell ? shellOf(row) : null
  const chamSig = {L: new Float64Array(SIX), R: new Float64Array(SIX)}
  const bedSig = {L: new Float64Array(SIX), R: new Float64Array(SIX)}
  const roarSig = hasShell ? {L: new Float64Array(SIX), R: new Float64Array(SIX)} : null
  const shellSig = hasShell ? {L: new Float64Array(SIX), R: new Float64Array(SIX)} : null
  for (const ch of ['L', 'R']) for (let i = 0; i < SIX; i++) {
    chamSig[ch][i] = scale0 * g * full[ch][i]
    bedSig[ch][i] = scale0 * bedGain * (rest[ch][i] + fizz[ch][i])
    if (hasShell) {
      roarSig[ch][i] = scale0 * g * (full[ch][i] - shell[ch][i])
      shellSig[ch][i] = scale0 * g * shell[ch][i]
    }
  }
  const out = {has_shell: hasShell}
  for (const [k, lo, hi] of [['all', 0, RATE / 2], ['b20_400', 20, 400]]) {
    const c = bandMs(chamSig, lo, hi), b = bandMs(bedSig, lo, hi)
    const entry = {chamber_db: db10(c), bed_db: db10(b), chamber_minus_bed_db: db10(c / b)}
    if (hasShell) {
      const r = bandMs(roarSig, lo, hi), sh = bandMs(shellSig, lo, hi)
      Object.assign(entry, {roar_db: db10(r), shell_db: db10(sh), roar_minus_bed_db: db10(r / b),
        shell_minus_roar_db: db10(sh / r), shell_minus_bed_db: db10(sh / b)})
    }
    out[k] = entry
  }
  return out
}
const shells = new Map()
function shellOf(row) { // the shell-only stem of a row, through the master like the chamber's
  if (!shells.has(row.shell_stem)) { const w = readWav(path.join(OUT, row.shell_stem)); film.master(w.L, w.R); shells.set(row.shell_stem, w) }
  return shells.get(row.shell_stem)
}
const OFFSET = .8 // round 3
const target = lufs(exact.L, exact.R, 0, FIVE) + OFFSET

// ---- rows ----
const rows = [{id: 'original', title: 'The film\'s original score', note: 'As shipped: out/fitted-loft/score.wav, a 30 ms gas-cavity chirp per flash and two ringing quartz modes per strike.'}, ...stages]
const mixes = new Map(), gains = new Map()
// A row's bed_db: a number of dB on rest + fizz, or "roar-section": the one value that puts roar 0 (under crystal, the reference row) 6 dB
// above the film's other sound in 20 to 400 Hz over 0 to 6 s. solve_bed_db is the bed its gain is solved at (the film's own balance).
let sectionBedDbValue = null
function sectionBedDb() {
  if (sectionBedDbValue === null) {
    const ref = rows.find(r => r.id === 'roar-0'), lv = levelsOf(ref, gainOf(ref), 1)
    ref.levels_at_film_bed = lv
    sectionBedDbValue = lv.b20_400.roar_minus_bed_db - 6   // lowering the bed by this many dB leaves the roar 6 dB above it
  }
  return sectionBedDbValue
}
const bedDbOf = (row, forSolve = false) => {
  const v = forSolve && row.solve_bed_db !== undefined ? row.solve_bed_db : row.bed_db
  return v === 'roar-section' ? sectionBedDb() : (v ?? 0)
}
const bedGainOf = (row, forSolve = false) => 10 ** (bedDbOf(row, forSolve) / 20)
function gainOf(row) {
  if (gains.has(row.id)) return gains.get(row.id)
  let g
  if (row.gain_from) g = gainOf(rows.find(r => r.id === row.gain_from))
  else {
    const c = chamberOf(row)
    let lo = -100, hi = 60
    for (let k = 0; k < 40; k++) {
      const mid = (lo + hi) / 2, m = mixOf(c, 10 ** (mid / 20), fizz, FIVE, restOf(row), bedGainOf(row, true))
      if (lufs(m.L, m.R, 0, FIVE) < target) lo = mid; else hi = mid
    }
    g = 10 ** ((lo + hi) / 40)
  }
  gains.set(row.id, g)
  return g
}
const chambers = new Map()
function chamberOf(row) {
  if (!chambers.has(row.id)) {
    if (row.engine) chambers.set(row.id, jsStem(row.engine, (s, L, R) => chamber(row.engine, s, L, R)))
    else {
      const w = readWav(path.join(OUT, row.stem))
      film.master(w.L, w.R) // raw stem -> through the shared return, as jsStem does
      chambers.set(row.id, {L: w.L, R: w.R, frames: w.frames})
    }
  }
  return chambers.get(row.id)
}

const writeAll = {}
for (const row of rows) {
  let mix
  if (row.id === 'original') { mix = exact; row.gain_db = null }
  else {
    const g = gainOf(row)
    mix = mixOf(chamberOf(row), g, fizz, LENGTH, restOf(row), bedGainOf(row))
    row.gain_db = 20 * Math.log10(g)
    row.bed_db_used = bedDbOf(row)
    if (row.rest !== 'none') row.levels = levelsOf(row, g, bedGainOf(row))
  }
  mixes.set(row.id, mix)
  row.js_lufs_0_5 = lufs(mix.L, mix.R, 0, FIVE)
  row.wav = `${row.id}.wav`
  row.sha256 = writeWav(path.join(OUT, row.wav), mix.L, mix.R)
  console.log(`${row.id}: chamber gain ${row.gain_db === null ? '–' : row.gain_db.toFixed(2) + ' dB'}${row.gain_from ? ` (from ${row.gain_from})` : ''}, 0-5 s ${row.js_lufs_0_5.toFixed(2)} LUFS (target ${target.toFixed(2)})`)
}
// the roars alone (no shell, no hit, no throat wheel): through the master and the reference row's one chamber gain, no bed
for (const p of plainRows) {
  const w = readWav(path.join(OUT, p.stem))
  film.master(w.L, w.R)
  p.wav = `media/${p.id}.wav`
  writeWav(path.join(OUT, p.wav), w.L, w.R, scale0 * gainOf(rows.find(r => r.id === 'roar-0')))
}
// 2. the original must be the shipped score, byte for byte
const shipped = fs.existsSync(SCORE) ? sha(fs.readFileSync(SCORE)) : null
if (shipped !== rows[0].sha256) throw Error(`the original mix is NOT bit-identical to ${SCORE} (${rows[0].sha256} vs ${shipped}); the film's path has changed`)
console.log(`original is bit-identical to ${SCORE}`)

// ---- clips and muxes ----
const haveFilm = fs.existsSync(FILM)
const ff = argv => execFileSync('ffmpeg', ['-y', '-v', 'error', ...argv], {stdio: 'inherit'})
for (const row of rows) {
  const clipS = row.clip_s || 6, fadeSt = (clipS - 0.06).toFixed(2)
  row.clip_s_used = clipS
  row.clip_wav = `media/${row.id}-${clipS}s.wav`
  ff(['-i', path.join(OUT, row.wav), '-t', String(clipS), '-af', `afade=t=out:st=${fadeSt}:d=0.06`, '-c:a', 'pcm_s16le', path.join(OUT, row.clip_wav)])
  row.clip_mp4 = null
  if (haveFilm) {
    row.clip_mp4 = `media/${row.id}-${clipS}s.mp4`
    ff(['-i', FILM, '-i', path.join(OUT, row.wav), '-map', '0:v:0', '-map', '1:a:0', '-t', String(clipS), '-c:v', 'copy',
      '-af', `afade=t=out:st=${fadeSt}:d=0.06`, '-c:a', 'aac', '-b:a', '192k', '-movflags', '+faststart', path.join(OUT, row.clip_mp4)])
  }
}

// ---- meters: Python, calling spectral_metrics ----
const METER = `# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=1.26", "scipy>=1.13"]
# ///
import json, sys
import numpy as np
sys.path.insert(0, sys.argv[1])
from spectral_metrics import Audio, decode_wav, integrated_lufs, true_peak, db
RATE = 48000
BANDS = {"20-60": (20, 60), "60-150": (60, 150), "150-1000": (150, 1000), "1000-8000": (1000, 8000)}
out = {}
for path in sys.argv[2:]:
    a = decode_wav(path); x = a.samples; six = Audio(RATE, x[:6 * RATE])
    n = len(six.samples); f = np.fft.rfftfreq(n, 1 / RATE)
    p = np.abs(np.fft.rfft(six.samples, axis=0)) ** 2 * 2 / n ** 2   # one-sided mean-square per bin (Parseval)
    bands = {}
    for k, (lo, hi) in BANDS.items():
        sel = (f >= lo) & (f < hi)
        bands[k] = float(10 * np.log10(max(p[sel].sum(axis=0).mean(), 1e-30)))  # dBFS, RMS, mean of both ears
    # the five roars' table: four bands and what a laptop keeps (the energy above 150 Hz over all from 1 Hz up), 0 to 6 s
    wide = {"20-60": (20, 60), "60-120": (60, 120), "120-400": (120, 400), "above 400": (400, 24001)}
    ms = {k: float(p[(f >= lo) & (f < hi)].sum(axis=0).mean()) for k, (lo, hi) in wide.items()}
    whole = float(p[f >= 1].sum(axis=0).mean()); keeps = float(p[f >= 150].sum(axis=0).mean())
    out[path] = dict(lufs_film=integrated_lufs(a), lufs_0_6=integrated_lufs(six), tp_film_dbtp=db(true_peak(a)),
                     tp_0_6_dbtp=db(true_peak(six)), bands_0_6_dbfs=bands,
                     wide_db={k: float(10 * np.log10(max(v, 1e-30))) for k, v in ms.items()},
                     wide_share={k: v / sum(ms.values()) for k, v in ms.items()},
                     keeps_db=float(10 * np.log10(keeps / whole)))
print(json.dumps(out))
`
const meterFile = path.join(CACHE, 'meter.py')
fs.writeFileSync(meterFile, METER)
const meterRun = spawnSync('uv', ['run', '--quiet', '--script', meterFile, path.join(ROOT, 'tools/audio_qa'), ...rows.map(r => path.join(OUT, r.wav))],
  {encoding: 'utf8', maxBuffer: 1 << 26, stdio: ['ignore', 'pipe', 'inherit']})
if (meterRun.status !== 0) throw Error('meter.py failed')
const meters = JSON.parse(meterRun.stdout)
for (const row of rows) {
  row.meters = meters[path.join(OUT, row.wav)]
  if (row.bed_db_used) { row.verify = {skipped: true, passed: null}; continue }   // a lowered bed is for listening, not a film mix: the meter does not judge it
  const r = spawnSync('uv', ['run', '--quiet', '--script', path.join(ROOT, 'tools/loft-verify/serenity-audio.py'), path.join(OUT, row.wav)],
    {cwd: ROOT, encoding: 'utf8', maxBuffer: 1 << 26})
  let stats = null
  try { stats = JSON.parse(r.stdout).delivery[path.join(OUT, row.wav)] } catch (e) { /* recorded below */ }
  row.verify = {exit_code: r.status, passed: !!stats?.passed && r.status === 0, failed_checks: stats?.failed_checks ?? null,
    measurements: stats, stderr_tail: stats ? undefined : (r.stderr || '').split('\n').slice(-8).join('\n')}
  console.log(`${row.id}: serenity-audio exit ${r.status}${stats ? ', failed: ' + (stats.failed_checks.join(', ') || 'none') : ', no result'}`)
}

// ---- differences against gain_from rows, 0-6 s, per channel ----
const differences = []
for (const row of rows.filter(r => r.gain_from)) {
  const a = mixes.get(row.id), b = mixes.get(row.gain_from), per = {}
  for (const ch of ['L', 'R']) {
    let dd = 0, bb = 0, sa = 0, sb = 0, ab = 0, aa = 0
    for (let i = 0; i < SIX; i++) {
      const x = a[ch][i], y = b[ch][i]
      dd += (x - y) ** 2; bb += y * y; sa += x; sb += y; ab += x * y; aa += x * x
    }
    const cov = ab - sa * sb / SIX, va = aa - sa * sa / SIX, vb = bb - sb * sb / SIX
    per[ch] = {residual_db: 10 * Math.log10(dd / bb), correlation: cov / Math.sqrt(va * vb)}
  }
  differences.push({id: row.id, against: row.gain_from, per_channel: per})
  console.log(`${row.id} vs ${row.gain_from} 0-6 s: ` + ['L', 'R'].map(c => `${c} ${per[c].residual_db.toFixed(1)} dB, r=${per[c].correlation.toFixed(4)}`).join('; '))
}

// ---- optional inputs ----
const optional = f => { try { return JSON.parse(fs.readFileSync(path.join(OUT, f))) } catch (e) { return null } }
const checkJson = optional('check.json'), predictions = optional('predictions.json')

fs.writeFileSync(path.join(OUT, 'metrics.json'), JSON.stringify({target_lufs_0_5: target, offset_lu: OFFSET, scale: scale0,
  original_bit_identical_to_score: true, film_for_mux: haveFilm ? FILM : null, rows: rows.map(({title, note, ...r}) => ({title, note, ...r})),
  differences, check: checkJson, predictions}, null, 2))

// ---- page ----
const esc = s => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/"/g, '&quot;')
const num = (x, d = 1) => x === null || x === undefined || Number.isNaN(x) ? '–' : Number(x).toFixed(d)
const orig = rows[0]
const meterTable = row => {
  const cell = (r, f) => `<td>${f(r)}</td>`
  const cols = [['LUFS film', r => num(r.meters.lufs_film)], ['LUFS 0–6 s', r => num(r.meters.lufs_0_6)],
    ['true peak film', r => num(r.meters.tp_film_dbtp) + ' dBTP'], ['true peak 0–6 s', r => num(r.meters.tp_0_6_dbtp) + ' dBTP'],
    ...Object.keys(orig.meters.bands_0_6_dbfs).map(k => [`${k.replace('-', '–')} Hz, 0–6 s`, r => num(r.meters.bands_0_6_dbfs[k]) + ' dB']),
    ['chamber gain', r => r.gain_db === null ? '–' : num(r.gain_db) + ' dB'],
    ['serenity-audio', r => r.verify.passed ? 'pass' : `<b class="miss">fail</b> ${esc((r.verify.failed_checks || ['no result']).join(', '))}`]]
  const head = `<tr><th></th>${cols.map(([h]) => `<th>${h}</th>`).join('')}</tr>`
  const line = (label, r) => `<tr><th>${label}</th>${cols.map(([, f]) => cell(r, f)).join('')}</tr>`
  return `<div class="scroll"><table>${head}${line(esc(row.id), row)}${row === orig ? '' : line('original', orig)}</table></div>`
}
const diffNote = row => {
  const d = row.section ? null : differences.find(x => x.id === row.id)
  if (!d) return ''
  const p = d.per_channel
  return `<p class="note">Against <code>${esc(d.against)}</code>, same mix gain, 0–6 s, sample by sample: left ${num(p.L.residual_db)} dB (r = ${num(p.L.correlation, 4)}), right ${num(p.R.residual_db)} dB (r = ${num(p.R.correlation, 4)}). Residual is relative to ${esc(d.against)}'s rms; 0 dB would be no resemblance, −∞ identical.</p>`
}
const levelsLine = row => {
  if (!row.levels) return ''
  const a = row.levels.all, b = row.levels.b20_400
  if (row.levels.has_shell) {
    return `<p class="note">Part-against-part levels in mix, 0–6 s (20–400 Hz in brackets): chamber vs bed <b>${num(a.chamber_minus_bed_db)}</b> (${num(b.chamber_minus_bed_db)}) dB · roar vs bed <b>${num(a.roar_minus_bed_db)}</b> (${num(b.roar_minus_bed_db)}) dB · shell (+strikes+hit) vs roar <b>${num(a.shell_minus_roar_db)}</b> (${num(b.shell_minus_roar_db)}) dB · shell vs bed <b>${num(a.shell_minus_bed_db)}</b> (${num(b.shell_minus_bed_db)}) dB.</p>`
  }
  return `<p class="note">Part-against-part levels in mix, 0–6 s (20–400 Hz in brackets): chamber vs film bed <b>${num(a.chamber_minus_bed_db)}</b> (${num(b.chamber_minus_bed_db)}) dB (chamber ${num(a.chamber_db)} dB, bed ${num(a.bed_db)} dB).</p>`
}
const roarTable = row => {
  const m = row.meters, bands = ['20-60', '60-120', '120-400', 'above 400']
  return `<div class="scroll"><table><tr><th>band</th><th>energy</th><th>share</th></tr>${bands.map(k =>
    `<tr><th>${k.replace('-', '–')} Hz</th><td>${num(m.wide_db[k])} dB</td><td>${num(100 * m.wide_share[k])} %</td></tr>`).join('')}</table></div>
  <p class="note">In the 6 s clip, the whole mix. Laptop keeps (above 150 Hz against the whole) <b>${num(m.keeps_db)} dB</b> · loudness of the film <b>${num(m.lufs_film)} LUFS</b> · true peak <b>${num(m.tp_film_dbtp)} dBTP</b> · the film's meter <b>${row.verify.skipped ? 'not judged (the film\'s other sound is lowered in this row: it is for listening to the roar, not a film mix)' : row.verify.passed ? 'pass' : `<span class="miss">fail</span>: ${esc((row.verify.failed_checks || ['no result']).join(', '))}`}</b>.</p>${levelsLine(row)}`
}
const tearBlock = () => {
  const proof = optional('roar/tear/proof.json'), c = proof?.crystal, r = proof?.['rim-chamber']
  if (!c || !r) return missing('The tear\'s proof (<code>roar/tear/proof.json</code>) is')
  return `<h3>The tear, before and after</h3>
  <p><b>What it was.</b> When the ignition wave lit at 3.9 s, the pulse that carries it swelled below 20 Hz, which a bulb open to its throat cannot hold; the swell drove the throat's choke ${num(c.throat_before.in_peak / 13.34, 1)} times past the level it was fitted to, so its gain fell to ${num(c.throat_before.worst_gain_db, 0)} dB for about 20 ms (the roar cut out under the wave, and the wave was flat-topped), and in the crowded-glass swarm that swell was the largest band of the sound (${num(r['surge_3.9_4.4_bands_before'][0], 0)} rms below 20 Hz against ${num(r['surge_3.9_4.4_bands_before'][1], 0)} for the roar's 48 Hz band).</p>
  <p><b>How it was fixed.</b> The pulse is now vented (two high-passes at 10 Hz) and rounded (150 Hz) before it pushes, and the throat's law is scaled to the new pulse; the glass and the jets are bit-identical, the choke's worst gain is ${num(c.throat_after.worst_gain_db, 1)} dB, and the sub-20 Hz band fell from ${num(r['surge_3.9_4.4_bands_before'][0], 0)} to ${num(r['surge_bands_after'][0], 0)} rms. Before: the two rows above (crystal and bright, as the owner heard them) and <code>use2-rim-chamber</code> in the earlier stages. After: the three rows below. Nobody has listened to them.</p>
  <a href="roar/tear/crystal-before-after.png"><img src="roar/tear/crystal-before-after.png" alt="crystal, before and after the fix: spectrogram and waveform" loading="lazy"></a>`
}
const roarScores = () => {
  const sc = optional('roar/scores-r2.json'), s1 = optional('roar/r1/scores.json')
  if (!sc) return missing('The roars\' predictions (<code>roar/scores-r2.json</code>) are')
  const live = sc.cells.filter(c => c.verdict !== 'dropped'), hits = live.filter(c => c.verdict === 'hit').length
  const h1 = s1 ? s1.cells.filter(c => c.verdict === 'hit').length : null
  return `<h3>The roars: revision 2 predictions against measurements, revision 1 beside</h3>
  <p class="note">Revision 2: ${hits} of ${live.length} cells hit${h1 === null ? '' : ` (revision 1: ${h1} of ${s1.cells.length})`}. Each roar alone (no shell strikes, no hit, no throat wheel) on the crowded-glass swarm, level solved so its 20–400 Hz rms over 0–6 s equals the reference's. The predictions are in <code>design_docs/roar_sources.md</code> (revision 2 written after seeing revision 1's render). A miss is information, and no roar was tuned to hit a prediction. Roar 0 and the jet (3) are unchanged from revision 1 and are not in the table. Measured by a program; nobody has listened.</p>
  <div class="scroll"><table><tr><th>roar</th><th>quantity</th><th>predicted</th><th>measured</th><th>rev. 1</th><th></th></tr>${sc.cells.map(c =>
    `<tr${c.verdict === 'miss' ? ' class="missrow"' : ''}><td>${c.roar} ${esc(c.name)}</td><td>${esc(c.quantity)}</td><td>${esc(c.predicted)}</td><td>${esc(c.measured)}</td><td>${esc(c.revision_1 ?? '')}</td><td>${c.verdict === 'miss' ? '<b class="miss">miss</b>' : esc(c.verdict)}</td></tr>`).join('')}</table></div>`
}
const round3Blocks = list => {
  const gpu = optional('roar/doors-gpu.json'), cpu = optional('roar/doors.json')
  const filmRows = list.filter(r => r.verify && !r.verify.skipped)
  const checkBar = filmRows.length ? `<p><b>Audio-check status (<code>serenity-audio</code> on in-film mixes):</b> ${filmRows.map(r =>
    `<a href="#${esc(r.id)}">${esc(r.id)}</a> ${r.verify.passed ? '<b>pass</b>' : `<b class="miss">fail</b> (${esc((r.verify.failed_checks || []).join(', '))})`}`).join(' · ')}.</p>` : ''
  let before = checkBar
  if (gpu) {
    const hits = gpu.cells.filter(c => c.verdict === 'hit').length
    const allFin = Object.values(gpu.doors).every(sh => Object.values(sh).every(d => d.finite))
    before += `<p><b>Real GPU <code>listen(..., gate)</code> doors (${gpu.duration_s} s bakes, roar 0 + roar 1 at ${gpu.pairing.ratio_db} dB, rim ${gpu.pairing.rim}):</b> ${hits} of ${gpu.cells.length} cells hit against <code>design_docs/trapped_ring.md</code> · finiteness check: <b>${allFin ? 'all finite (pass)' : '<span class="miss">non-finite detected</span>'}</b>. Audio &amp; video clips in this section run <b>8 s</b> so you hear and see the camera leave the bulb (4.5–7.0 s).</p>`
    before += `<h3>GPU doors: predictions against measurements (real <code>listen(..., gate)</code>)</h3>
    <div class="scroll"><table><tr><th>shell</th><th>door</th><th>at</th><th>predicted</th><th>measured (vs 3–4 s)</th><th>vs open</th><th></th></tr>${gpu.cells.map(c =>
      `<tr${c.verdict === 'miss' ? ' class="missrow"' : ''}><td>${esc(c.shell)}</td><td>${esc(c.door)}</td><td>${esc(c.at)}</td><td>${esc(c.predicted)}</td><td>${esc(c.measured)}</td><td>${esc(c.drop_vs_open)}</td><td>${c.verdict === 'miss' ? '<b class="miss">miss</b>' : esc(c.verdict)}</td></tr>`).join('')}</table></div>`
    before += `<h3>GPU remnant above 600 Hz at 7.0 s (600 Hz–8 kHz vs 3–4 s ring band)</h3>
    <div class="scroll"><table><tr><th>shell</th><th>open</th><th>soft</th><th>firm</th><th>aperture</th></tr>${Object.entries(gpu.doors).map(([sh, d]) =>
      `<tr><th>${esc(sh)}</th>${['open', 'soft', 'firm', 'aperture'].map(k => `<td>${num(d[k]?.above_600_at_7s_db)} dB</td>`).join('')}</tr>`).join('')}</table></div>`
  }
  let after = ''
  if (cpu) {
    const hits = cpu.cells.filter(c => c.verdict === 'hit').length
    after += `<h3>CPU preview: Roar 0 + Roar 1 pairings (roar pair alone, 0–6 s)</h3>
    <div class="scroll"><table><tr><th>stem</th><th>20–60 / 60–120 / 120–400 / &gt;400 Hz (%)</th><th>laptop keeps (&gt;150 Hz)</th></tr>${Object.entries(cpu.pairings).map(([k, v]) =>
      `<tr><th>${esc(k)}</th><td>${v.roar.share_pct.join(' / ')}</td><td>${num(v.roar.laptop_keeps_db)} dB</td></tr>`).join('')}</table></div>`
    after += `<h3>CPU preview doors: predictions against measurements (${hits} of ${cpu.cells.length} hits)</h3>
    <p class="note">${esc(cpu.definitions.preview)}</p>
    <div class="scroll"><table><tr><th>shell</th><th>door</th><th>at</th><th>predicted</th><th>measured</th><th></th></tr>${cpu.cells.map(c =>
      `<tr${c.verdict === 'miss' ? ' class="missrow"' : ''}><td>${esc(c.shell)}</td><td>${esc(c.door)}</td><td>${esc(c.at)}</td><td>${esc(c.predicted)}</td><td>${esc(c.measured)}</td><td>${c.verdict === 'miss' ? '<b class="miss">miss</b>' : esc(c.verdict)}</td></tr>`).join('')}</table></div>`
    after += `<h3>Door gate closure timing (gas-borne places)</h3>
    <div class="scroll"><table><tr><th>door</th><th>below −3 dB at</th><th>below −20 dB at</th><th>at 5.0 s</th><th>at 5.5 s</th><th>at 6.0 s</th></tr>${['soft', 'firm', 'aperture'].map(d => {
      const r = cpu.doors.crystal[d]
      return `<tr><th>${esc(d)}</th><td>${r.gain_below_minus3_db_at_s} s</td><td>${r.gain_below_minus20_db_at_s} s</td><td>${r.door_at['5.0'].g_db} dB, ${r.door_at['5.0'].fc_hz} Hz</td><td>${r.door_at['5.5'].g_db} dB, ${r.door_at['5.5'].fc_hz} Hz</td><td>${r.door_at['6.0'].g_db} dB, ${r.door_at['6.0'].fc_hz} Hz</td></tr>`
    }).join('')}</table></div>`
  }
  return {before, after}
}
const section = (row, compact = false) => `${row.block === 'tear' ? tearBlock() : ''}${row.heading ? `<h3>${esc(row.heading)}</h3>` : ''}<section id="${esc(row.id)}">
  <h2>${esc(row.id)} · ${esc(row.title)}</h2>
  <p class="note">${esc(row.note || '')}${row.gain_from ? ` Mix gain taken from <code>${esc(row.gain_from)}</code>.` : ''}</p>
  <p class="label">First ${row.clip_s_used || 6} s</p><audio controls preload="none" src="${row.clip_wav}"></audio>
  ${row.clip_only ? '<p class="note">This stage scores the opening only, so there is no whole-film mix to play.</p>' : `<p class="label">Whole film (18 s)</p><audio controls preload="none" src="${row.wav}"></audio>`}
  ${row.clip_mp4 ? `<p class="label">First ${row.clip_s_used || 6} s with the picture</p><video controls playsinline preload="metadata" src="${row.clip_mp4}"></video>` : '<p class="note">No picture clip: the film file was not found.</p>'}
  ${compact ? roarTable(row) : meterTable(row) + levelsLine(row)}${diffNote(row)}
</section>`
const missing = what => `<p class="note">${what} not yet measured.</p>`
const val = v => Array.isArray(v) ? v.map(x => typeof x === 'number' ? num(x, 2) : esc(x)).join(', ')
  : v && typeof v === 'object' ? Object.entries(v).map(([k, x]) => `${esc(k)} ${val(x)}`).join('; ')
  : typeof v === 'number' ? num(v, Math.abs(v) < 1 && v !== 0 ? 5 : 2) : esc(v)
const checks = () => {
  if (!checkJson) return missing('The engine\'s parity with the JavaScript reference (<code>check.json</code>) is')
  const c = checkJson
  let h = ''
  if (c.events) h += `<h3>Events</h3><div class="scroll"><table><tr><th></th><th>engine</th><th>replay</th><th>identical</th><th>farthest, m</th></tr>${Object.entries(c.events).map(([k, e]) =>
    `<tr><th>${esc(k)}</th><td>${e.engine}</td><td>${e.replay}</td><td>${e.same}${e.same === e.replay && e.engine === e.replay ? '' : ' <b class="miss">differs</b>'}</td><td>${e.farthest_m.toExponential(1)}</td></tr>`).join('')}</table></div>`
  for (const run of ['still', 'bowed']) {
    if (!c[run]) { h += `<h3>${run}</h3>${missing('This run is')}`; continue }
    h += `<h3>Run: ${run}, engine against the reference (residuals in dB)</h3><div class="scroll"><table>${Object.entries(c[run]).map(([k, v]) => `<tr><th>${esc(k)}</th><td>${val(v)}</td></tr>`).join('')}</table></div>`
  }
  if (c.hiss) {
    const x = c.hiss
    h += `<h3>Hiss, engine minus reference by third octave (dB)</h3><div class="scroll"><table><tr><th>Hz</th>${x.centres.map(f => `<th>${f}</th>`).join('')}</tr><tr><th>dB</th>${x.engine_minus_reference_db.map(v => `<td>${num(v, 2)}</td>`).join('')}</tr></table></div>
      <p class="note">Overall ${num(x.overall_db, 2)} dB; waveform residual ${num(x.waveform_residual_db, 1)} dB.</p>`
  }
  const rest = Object.entries(c).filter(([k]) => !['events', 'still', 'bowed', 'hiss'].includes(k))
  if (rest.length) h += `<h3>Other</h3><div class="scroll"><table>${rest.map(([k, v]) => `<tr><th>${esc(k)}</th><td>${val(v)}</td></tr>`).join('')}</table></div>`
  return h
}
const predictionTable = () => {
  if (!Array.isArray(predictions)) return `<h3>Predictions</h3>${missing('The predictions (<code>predictions.json</code>) are')}`
  return `<h3>Predictions against measurements</h3><div class="scroll"><table><tr><th>#</th><th>quantity</th><th>predicted</th><th>measured</th><th>verdict</th></tr>${predictions.map(p =>
    `<tr${p.verdict === 'miss' ? ' class="missrow"' : ''}><td>${esc(p.n)}</td><td>${esc(p.quantity)}</td><td>${esc(p.predicted)}</td><td>${esc(p.measured)}</td><td>${p.verdict === 'miss' ? '<b class="miss">miss</b>' : esc(p.verdict)}</td></tr>`).join('')}</table></div>`
}
// Sections: a row's `section`; the one appended last to stages.json is first and open, the rest fold. Rows with none are the
// earlier stages. The original score is shown with the earlier stages.
function pageBody() {
  const names = []
  for (const r of rows) if (r.section) { const at = names.indexOf(r.section); if (at >= 0) names.splice(at, 1); names.push(r.section) }   // by last appearance
  names.reverse()
  const earlier = rows.filter(r => !r.section)
  // a row's `fold` puts it, at the end of its section, under a closed <details> of that title
  const block = (title, list, open, before = '', after = '') => {
    const main = list.filter(r => !r.fold), folds = [...new Set(list.filter(r => r.fold).map(r => r.fold))]
    return `<details${open ? ' open' : ''}><summary><b>${esc(title)}</b> · ${list.length} stages</summary>${before}${main.map(r => section(r, !!r.section)).join('\n')}${after}${folds.map(f => `<details><summary><b>${esc(f)}</b></summary>${list.filter(r => r.fold === f).map(r => section(r, true)).join('\n')}</details>`).join('')}</details>`
  }
  const ref = rows.find(r => r.id === 'roar-0')
  const sentence = ref?.levels_at_film_bed ? (() => { const a = ref.levels_at_film_bed.all, b = ref.levels_at_film_bed.b20_400, N = sectionBedDb()
    return `<p>Levels, for the reference roar under the crystal shell, 0–6 s, as they enter the mix (20–400 Hz in brackets): the roar is <b>${num(a.roar_minus_bed_db)}</b> (${num(b.roar_minus_bed_db)}) dB against the film's other sound (the throat, rotor, air and fizz), and the shell with its strikes and the hit is <b>${num(a.shell_minus_roar_db)}</b> (${num(b.shell_minus_roar_db)}) dB against the roar. Every roar in this section is at one chamber gain, the reference's, so these hold for all of them. <b>The film's other sound is lowered by ${num(-N, 1)} dB in this section so the fire is what you hear</b>; rows marked "as it sits in the film" keep it at the film's own level, and only those are judged by the film's meter. The other rows are for listening to the roar, not film mixes.</p>` })() : ''
  // which in-film combination rows pass the film's meter, and the two picks (crystal: Z1 if it passes else X; bright: Z2 if it passes, else Y2)
  const film = rows.filter(r => /^combo-.*-film$/.test(r.id) && r.verify && !r.verify.skipped)
  const passes = id => !!film.find(r => r.id === id)?.verify.passed
  const link = id => `<a href="#${id.replace('-film', '')}">${id.replace('-film', '')}</a>`
  const pickC = passes('combo-z1-film') ? 'combo-z1-film' : 'combo-x-film', pickB = passes('combo-z2-film') ? 'combo-z2-film' : 'combo-y2-film'
  const picks = film.length ? `<p><b>Picks to try first:</b> under crystal ${link(pickC)}, under bright ${link(pickB)}. The film's meter on the combinations as they sit in the film: ${film.map(r => `${link(r.id)} ${r.verify.passed ? '<b>pass</b>' : `<b class="miss">fail</b> (${esc((r.verify.failed_checks || []).join(', '))})`}`).join(' · ')}.</p>` : ''
  const plain = plainRows.length ? `<h3>The roars alone: no shell, no hit, no throat, at the same gain</h3><ul class="plain">${plainRows.map(p => `<li>${esc(p.title)}<audio controls preload="none" src="${p.wav}"></audio></li>`).join('')}</ul>` : ''
  return [...names.map((n, i) => {
    const list = rows.filter(r => r.section === n)
    if (n === 'Round 3: Roar 0+1 Pairings & Trapped Bulb Doors') {
      const {before, after} = round3Blocks(list)
      return block(n, list, i === 0, before + sentence, after)
    }
    if (n === 'The fire roar (19 Dec)') return block(n, list, i === 0, picks + sentence, plain + roarScores())
    return block(n, list, i === 0)
  }), block('Earlier stages', earlier, false)].join('\n')
}
const html = `<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="color-scheme" content="light dark">
<title>Serenity opening: the audio engine, stage by stage</title>
<style>
:root{--bg:#fff;--fg:#1b1d21;--dim:#5f6670;--line:#dcdfe4;--accent:#9a5b00;--bad:#b3261e}
@media(prefers-color-scheme:dark){:root{--bg:#0f1114;--fg:#d9dde3;--dim:#8d96a3;--line:#262b32;--accent:#e0a040;--bad:#ff8a80}}
body{margin:0;background:var(--bg);color:var(--fg);font:16px/1.5 -apple-system,system-ui,sans-serif}
main{max-width:900px;margin:0 auto;padding:20px 16px 48px}
h1{font-size:22px;margin:0 0 8px}h2{font-size:17px;margin:0 0 4px}h3{font-size:14px;margin:20px 0 6px;color:var(--dim)}
section{border-top:1px solid var(--line);padding:18px 0}
audio,video{width:100%;display:block;margin:2px 0 8px}video{background:#000}
.label{margin:10px 0 0;font-size:13px;color:var(--dim)}.note{color:var(--dim);margin:4px 0}
.scroll{overflow-x:auto}table{border-collapse:collapse;font-size:13px}th,td{text-align:left;padding:3px 10px 3px 0;border-bottom:1px solid var(--line);white-space:nowrap}th{font-weight:500;color:var(--dim)}
.plain{list-style:none;padding:0}.plain li{margin:4px 0;font-size:14px}.miss{color:var(--bad)}details{border-top:1px solid var(--line);padding:6px 0}summary{cursor:pointer;padding:8px 0;font-size:16px}img{max-width:100%;height:auto;border:1px solid var(--line)}.missrow td{background:rgba(179,38,30,.12)}code{font-size:.9em}
</style></head><body><main>
<h1>Serenity opening: the audio engine, stage by stage</h1>
<p><a href="cut/index.html">The cut, scored: interior scene, timeline, meters</a></p>
<p>The newest work is the first section, open: five different physical sources for the fire roar, the tear's fix, and two combinations. Everything older is folded under <i>Earlier stages</i>. Nobody has listened to the new stems yet; the tables are measurements, not judgements.</p>
<p>The film's opening (the firefly chamber, 0–13 s of 18) with its original score first, then each stage of the audio-engine work in the same mix: same rest of the film, same master, one chamber gain per stage so 0–5 s is ${num(target, 1)} LUFS (the original plus ${OFFSET} LU, as in study round 3). Listen on headphones or on speakers with bass; the loudness is already matched, so compare by ear rather than by volume knob. The tables give the meters and the original's beside them.</p>
${haveFilm ? '' : '<p class="note"><b>Picture clips skipped:</b> the film file <code>out/serenity-cinema/Serenity-Cinema-48.mp4</code> was not found.</p>'}
${pageBody()}
<section><h2>Checks</h2>${checks()}${predictionTable()}</section>
</main></body></html>
`
fs.writeFileSync(path.join(OUT, 'index.html'), html)
console.log(`wrote ${path.join(OUT, 'index.html')}`)
