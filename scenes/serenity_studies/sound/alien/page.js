#!/usr/bin/env node
// The film's first six seconds with each alien engine: alone, with the crystal shell and with the bright shell,
// on no bed and on the machine's own bed, with the fire roar as the reference.
//   node scenes/serenity_studies/sound/alien/page.js
// Reads ~/git/loft/out/audio-engine/alien/stems/*.wav32f (bake.js) and measure.json (analyze.py stems), writes
// index.html, NAME.wav (16-bit, 18 s, the rows that are whole film mixes), media/NAME-6s.wav, media/picture-6s.mp4,
// mixes.json, pluck.json, rows.json.
//
// Two kinds of mix.
//   The fire rows are the existing page's (../engine/page.js, which runs on require, so its functions are copied and
//   marked): mix = scale0 * (rest + fizz + g * master(chamber)), g solved so 0 to 5 s is the original's loudness + 0.8 LU.
//   The alien rows have none of the film's bed (`rest` is the throat's wheel, valve and duct air: a fire-style rumble)
//   before the film's hush. They are three layers of the same machine, each a sum of stems baked apart (the scene and
//   the film's master are linear): the engine; the struck glass 4 dB under it; the windings' hum 1 dB under the
//   engine's quietest half second. One gain on the three is solved to the same loudness. "Alone" is the engine at
//   exactly its level in that mix.
const fs = require('node:fs'), path = require('node:path'), os = require('node:os'), crypto = require('node:crypto')
const {execFileSync, spawnSync} = require('node:child_process')

const HERE = __dirname, STUDY = path.join(HERE, '..'), ROOT = path.join(HERE, '../../../..')
const film = require(path.join(STUDY, 'film.js'))
const PRIMARY = path.resolve(execFileSync('git', ['rev-parse', '--git-common-dir'], {cwd: HERE}).toString().trim(), '..')
const SHARED = path.join(os.homedir(), 'git/loft/out/audio-engine')
const OUT = path.resolve(process.env.ALIEN_OUT || path.join(SHARED, 'alien')), STEMS = path.join(OUT, 'stems')
const REPLAY = path.join(PRIMARY, 'out/fitted-loft/replay.json'), SCORE = path.join(PRIMARY, 'out/fitted-loft/score.wav')
const FILM = path.join(PRIMARY, 'out/serenity-cinema/Serenity-Cinema-48.mp4')
const CACHE = path.join(OUT, 'cache'), MEDIA = path.join(OUT, 'media')
const OLD_CACHES = [path.join(SHARED, 'cache'), path.join(PRIMARY, 'out/serenity-studies/sound-round3/cache')]   // same keys, read only
fs.mkdirSync(CACHE, {recursive: true}); fs.mkdirSync(MEDIA, {recursive: true})
const {RATE, LENGTH} = film, FIVE = 5 * RATE, SIX = 6 * RATE
const OFFSET = .8          // round 3: the opening is the original + 0.8 LU

// ---- copied from ../engine/page.js (sha, cached, writeWav, lufs) ----
const sha = (...parts) => {
  const h = crypto.createHash('sha256')
  for (const p of parts) h.update(Buffer.isBuffer(p) ? p : String(p)), h.update('\0')
  return h.digest('hex')
}
const source = file => fs.readFileSync(path.join(STUDY, file))
const DEPENDS = [source('film.js'), source('engines/common.js'),
  fs.readFileSync(path.join(STUDY, '../../orbital_burn/preview.js')),
  fs.readFileSync(path.join(ROOT, 'stdlib/audio/spatial/propagation.js'))]
const replayBytes = fs.readFileSync(REPLAY), replay = JSON.parse(replayBytes)
function cached(key, make) {
  const name = key.slice(0, 24) + '.f32', file = path.join(CACHE, name)
  for (const old of OLD_CACHES) if (!fs.existsSync(file) && fs.existsSync(path.join(old, name))) fs.copyFileSync(path.join(old, name), file)
  if (fs.existsSync(file)) {
    const b = fs.readFileSync(file), all = new Float32Array(b.buffer, b.byteOffset, b.length / 4)
    return {L: all.subarray(0, LENGTH), R: all.subarray(LENGTH)}
  }
  const {L, R} = make()
  const all = new Float32Array(2 * LENGTH)
  all.set(L, 0); all.set(R, LENGTH)
  fs.writeFileSync(file, Buffer.from(all.buffer))
  return {L, R}
}
function writeWav(file, L, R, count = L.length) {
  const data = Buffer.alloc(44 + count * 4)
  data.write('RIFF', 0); data.writeUInt32LE(data.length - 8, 4); data.write('WAVEfmt ', 8)
  data.writeUInt32LE(16, 16); data.writeUInt16LE(1, 20); data.writeUInt16LE(2, 22)
  data.writeUInt32LE(RATE, 24); data.writeUInt32LE(RATE * 4, 28); data.writeUInt16LE(4, 32)
  data.writeUInt16LE(16, 34); data.write('data', 36); data.writeUInt32LE(count * 4, 40)
  const q = x => Math.max(-32768, Math.min(32767, Math.round(x * 32767)))
  for (let i = 0; i < count; i++) { data.writeInt16LE(q(L[i]), 44 + 4 * i); data.writeInt16LE(q(R[i]), 46 + 4 * i) }
  fs.writeFileSync(file, data)
  return sha(data)
}
function lufs(L, R, from, to) { // BS.1770-4 gated, stereo, 48 kHz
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

// ---- the film's own path (../engine/page.js steps 1, 2, 4) ----
const exactKey = sha('exact', ...DEPENDS, source('engines/original.js'), replayBytes)
let scale0
const exact = cached(exactKey, () => { const o = film.bakeOriginal(replay); scale0 = o.scale; return o })
{
  const name = exactKey.slice(0, 24) + '.scale', file = path.join(CACHE, name)
  if (scale0 !== undefined) fs.writeFileSync(file, String(scale0))
  for (const old of OLD_CACHES) if (!fs.existsSync(file) && fs.existsSync(path.join(old, name))) fs.copyFileSync(path.join(old, name), file)
  scale0 = Number(fs.readFileSync(file, 'utf8'))
}
// The film's own score must still come out bit for bit.
const originalSha = writeWav(path.join(OUT, 'original.wav'), exact.L, exact.R)
if (originalSha !== sha(fs.readFileSync(SCORE))) throw Error(`the original mix is NOT bit-identical to ${SCORE}; the film's path has changed`)
console.log(`original is bit-identical to ${SCORE}`)

let scene
const sceneOf = () => scene || (scene = film.prepare(replay))
const rest = cached(sha('rest', ...DEPENDS, replayBytes), () => {
  const L = new Float32Array(LENGTH), R = new Float32Array(LENGTH)
  film.renderRest(sceneOf(), L, R, true)
  film.master(L, R)
  return {L, R}
})
const fizz = cached(sha('stem', 'fizz', ...DEPENDS, source('engines/fizz.js'), replayBytes), () => {
  const L = new Float32Array(LENGTH), R = new Float32Array(LENGTH)
  require(path.join(STUDY, 'engines/fizz.js'))(sceneOf(), L, R)
  film.master(L, R)
  return {L, R}
})
const target = lufs(exact.L, exact.R, 0, FIVE) + OFFSET

// ---- stems: float WAV from loft-tools, padded to 18 s, through the film's master ----
function stem(name) {
  const b = fs.readFileSync(path.join(STEMS, name + '.wav32f'))
  let at = 12
  while (b.toString('latin1', at, at + 4) !== 'data') at += 8 + b.readUInt32LE(at + 4)
  const n = Math.min(LENGTH, (b.length - at - 8) >> 3), L = new Float32Array(LENGTH), R = new Float32Array(LENGTH)
  for (let i = 0; i < n; i++) { L[i] = b.readFloatLE(at + 8 + 8 * i); R[i] = b.readFloatLE(at + 12 + 8 * i) }
  const raw = new Float32Array(SIX + RATE)
  for (let i = 0; i < raw.length; i++) raw[i] = (L[i] + R[i]) / 2
  film.master(L, R)
  return {L, R, raw}
}
const stems = new Map()
const S = name => stems.get(name) || (stems.set(name, stem(name)), stems.get(name))
// A weighted sum of mastered stems: [[name or {L, R}, weight], ...].
function sum(parts) {
  const L = new Float64Array(LENGTH), R = new Float64Array(LENGTH)
  for (const [x, w] of parts) { const s = typeof x === 'string' ? S(x) : x; for (let i = 0; i < LENGTH; i++) { L[i] += w * s.L[i]; R[i] += w * s.R[i] } }
  return {L, R}
}
const rmsOf = (x, a, b) => { let e = 0; for (let i = Math.round(a * RATE); i < Math.round(b * RATE); i++) e += x[i] * x[i]; return Math.sqrt(e / Math.round((b - a) * RATE)) }
// The flash fizz for the alien rows: silent for the first six seconds, back by seven (the film's own meter needs it
// later: without it `escape_mono` fails at 9 to 12.55 s).
const LATE = {L: new Float32Array(LENGTH), R: new Float32Array(LENGTH)}
for (let i = 0; i < LENGTH; i++) { const u = Math.min(1, Math.max(0, i / RATE - 6)), k = u * u * (3 - 2 * u); LATE.L[i] = k * fizz.L[i]; LATE.R[i] = k * fizz.R[i] }
const mixOf = (c, g, bed, others, n = LENGTH) => {
  const L = new Float64Array(n), R = new Float64Array(n)
  for (let i = 0; i < n; i++) { L[i] = scale0 * (others.L[i] + bed.L[i] + g * c.L[i]); R[i] = scale0 * (others.R[i] + bed.R[i] + g * c.R[i]) }
  return {L, R}
}
function solve(chamber, bed) {   // ../engine/page.js step 6
  let lo = -100, hi = 60
  for (let k = 0; k < 40; k++) {
    const mid = (lo + hi) / 2, m = mixOf(chamber, 10 ** (mid / 20), bed, rest, FIVE)
    if (lufs(m.L, m.R, 0, FIVE) < target) lo = mid; else hi = mid
  }
  return 10 ** ((lo + hi) / 40)
}

// ---- the engines ----
const SHELLS = ['crystal', 'bright']
// Dragon: the horn (flare, lurch); the dive at BLOW[0] times the horn's level where it lands (4.2 to 4.6 s); the
// bottle's grain at BLOW[1] times the horn's level over the six seconds.
const BLOW = (process.env.ALIEN_BLOW || '3,0.4').split(',').map(Number)
const raw = name => S(name).raw
function dragon() {
  const h = raw('horn-dragon'), d = raw('dive-dragon'), b = raw('bottle-dragon')
  return [['horn-dragon', 1], ['dive-dragon', BLOW[0] * rmsOf(h, 4.2, 4.6) / rmsOf(d, 4.2, 4.6)], ['bottle-dragon', BLOW[1] * rmsOf(h, 0, 6) / rmsOf(b, 0, 6)]]
}
// Bloom as first built: the dive; the bottle's grain a quarter of the dive's landing; the glass's beat at 0.7 of it.
function bloom(shell) {
  const d = raw('dive-dragon'), b = raw('bottle-dragon'), g = raw(`beat-${shell}`), land = rmsOf(d, 4.2, 4.6)
  return [['dive-dragon', 1], ['bottle-dragon', .25 * land / rmsOf(b, 0, 6)], [`beat-${shell}`, .7 * land / rmsOf(g, 4.3, 4.8)]]
}
// Round 2. Struck: no dive. The beat; the strikes' shove on the mount level with it at the landing; the grain at GRAIN[0] of it.
const GRAIN = (process.env.ALIEN_GRAIN || '0.35,0.25,0.2').split(',').map(Number)
function struck(shell) {
  const g = raw(`beat-${shell}`), s = raw('shove'), b = raw('bottle-dragon'), land = rmsOf(g, 4.3, 4.8)
  return [[`beat-${shell}`, 1], ['shove', land / rmsOf(s, 4.2, 4.7)], ['bottle-dragon', GRAIN[0] * land / rmsOf(b, 0, 6)]]
}
// Sway: the first Bloom with the dive that only leans.
function sway(shell) {
  const d = raw('sway'), b = raw('bottle-dragon'), g = raw(`beat-${shell}`), land = rmsOf(d, 4.2, 4.6)
  return [['sway', 1], ['bottle-dragon', GRAIN[1] * land / rmsOf(b, 0, 6)], [`beat-${shell}`, .7 * land / rmsOf(g, 4.3, 4.8)]]
}
// Breath: the bubble that stays on the note; the beat at 0.7 of its landing, the shove at half, the grain at a fifth.
const CMIX = (process.env.ALIEN_C || '0.7,0.5').split(',').map(Number)
function breath(shell) {
  const d = raw('breath'), b = raw('bottle-dragon'), g = raw(`beat-${shell}`), s = raw('shove'), land = rmsOf(d, 4.2, 4.6)
  return [['breath', 1], [`beat-${shell}`, CMIX[0] * land / rmsOf(g, 4.3, 4.8)], ['shove', CMIX[1] * land / rmsOf(s, 4.2, 4.7)], ['bottle-dragon', GRAIN[2] * land / rmsOf(b, 0, 6)]]
}
// Round 3: Horn and Beat. The Beat 6 dB over the (free) Horn in the half second after the second landing. `handover`
// and `onevoice` use Horn stems that combine.py made from the baked ones: ducked by the Beat, and locked to it.
const pair = horn => shell => {
  const h = raw('horn'), g = raw(`beat-${shell}`)
  return [[horn(shell), 1], [`beat-${shell}`, BEAT_OVER * rmsOf(h, 4.3, 4.8) / rmsOf(g, 4.3, 4.8)]]
}
const BEAT_OVER = Number(process.env.ALIEN_BEAT || 2)
const ROUND2 = ['breath', 'sway', 'struck'], ROUND3 = ['both', 'handover', 'onevoice']
const ENGINES = [
  {id: 'both', name: '1. Both', parts: pair(() => 'horn')},
  {id: 'handover', name: '2. Hand-over', parts: pair(shell => `horn-duck-${shell}`)},
  {id: 'onevoice', name: '3. One voice', parts: pair(shell => `horn-lock-${shell}`)},
  {id: 'breath', name: 'Bloom C: Breath', parts: breath},
  {id: 'sway', name: 'Bloom B: Sway', parts: sway},
  {id: 'struck', name: 'Bloom A: Struck', parts: struck},
  {id: 'bloom', name: 'Bloom as first built', parts: bloom},
  {id: 'dragon', name: 'Dragon', parts: dragon},
  {id: 'bottle', name: 'Bottle', parts: () => [['bottle', 1]]},
  {id: 'dive', name: 'Dive', parts: () => [['dive', 1]]},
  {id: 'horn', name: 'Horn', parts: () => [['horn', 1]]},
  {id: 'beat', name: 'Beat', parts: shell => [[`beat-${shell}`, 1]]},
].filter(e => !process.env.ALIEN_ONLY || process.env.ALIEN_ONLY.split(',').includes(e.id))

// ---- levels: the engine and the glass in front, the machine's own bed under them ----
const SHELL_UNDER_DB = Number(process.env.ALIEN_SHELL || 4)      // the glass sits this far under the engine (rms, 0 to 6 s)
const BED_UNDER_DB = 1        // the bed sits this far under the engine's quietest half second between 1 and 6 s
const BED_AT_MOST_DB = -3     // and never closer to the engine than this over 0 to 6 s
const HUSH = Math.round(12.76 * RATE)   // the film's master is shut from 12.55 to 12.975 s: the film's own jump and wake follow
const rms2 = (x, a = 0, b = 6) => { let e = 0; const i0 = Math.round(a * RATE), i1 = Math.round(b * RATE); for (let i = i0; i < i1; i++) e += x.L[i] * x.L[i] + x.R[i] * x.R[i]; return Math.sqrt(e / (2 * (i1 - i0))) }
const db = x => 20 * Math.log10(Math.max(x, 1e-12))
const scaled = (x, k) => { const L = new Float64Array(LENGTH), R = new Float64Array(LENGTH); for (let i = 0; i < LENGTH; i++) { L[i] = k * x.L[i]; R[i] = k * x.R[i] } return {L, R} }
const withFilm = x => { for (let i = HUSH; i < LENGTH; i++) { x.L[i] += scale0 * rest.L[i]; x.R[i] += scale0 * rest.R[i] } return x }
const HALVES = Array.from({length: 19}, (_, k) => 1 + k * .25)   // half-second windows from 1 to 6 s, every quarter second

const rows = [], solved = {}, levels = {}, fore = {}
// The fire roar, as on the main page: the film's bed and fizz, the opening's stem at the film's loudness.
for (const shell of SHELLS) {
  const fire = S(`fire-${shell}`), g = solve(fire, fizz)
  solved[shell] = {g, fireLow: sum([[`fire-${shell}`, 1], [`shell-${shell}`, -1]])}
  rows.push({id: `fire-${shell}`, group: 'fire', shell, kind: 'film', gain_db: db(g), mix: mixOf(fire, g, fizz, rest)})
}
rows.push({id: 'fire-alone', group: 'fire', kind: 'clip', mix: scaled(solved.crystal.fireLow, scale0 * solved.crystal.g)})
rows.push({id: 'bed-film', group: 'bed', kind: 'clip', mix: scaled(rest, scale0)})
const hum = S('hum')
for (const e of ENGINES) {
  levels[e.id] = {}
  for (const shell of SHELLS) {
    const parts = e.parts(shell), body = sum(parts), glass = S(`shell-${shell}`)
    const level = rms2(glass) * 10 ** (SHELL_UNDER_DB / 20) / rms2(body), engine = scaled(body, level)
    let bed = rms2(engine) / rms2(hum) * 10 ** (BED_AT_MOST_DB / 20)
    for (const t of HALVES) bed = Math.min(bed, rms2(engine, t, t + .5) / rms2(hum, t, t + .5) * 10 ** (-BED_UNDER_DB / 20))
    const dry = sum([[glass, 1], [engine, 1]]), chamber = sum([[dry, 1], [hum, bed]])
    // One gain on glass, engine and bed together: 0 to 5 s at the film's loudness. Nothing of the film's plays before the hush.
    const unit = scaled(chamber, scale0), G = 10 ** ((target - lufs(unit.L, unit.R, 0, FIVE)) / 20)
    const k = scale0 * G, E = scaled(engine, k), H = scaled(hum, k * bed), Sh = scaled(glass, k)
    const worst = Math.min(...HALVES.map(t => db(rms2(E, t, t + .5) / Math.max(rms2(H, t, t + .5), 1e-12))))
    levels[e.id][shell] = {level, bed, gain_db: db(G), parts}
    let duet = {}
    if (ROUND3.includes(e.id)) {   // can each be heard? The Horn between the waves, the Beat in the second after a landing.
      const [h, b] = parts.map(([name, w]) => scaled(S(name), k * level * w)), over = (x, y, a, c) => db(rms2(x, a, c) / rms2(y, a, c))
      duet = {horn_over_beat_2_5_to_3_5_db: over(h, b, 2.5, 3.5), beat_over_horn_4_3_to_5_05_db: over(b, h, 4.3, 5.05), beat_over_horn_1_25_to_1_75_db: over(b, h, 1.25, 1.75)}
    }
    fore[`${e.id}-${shell}`] = {engine_dbfs: db(rms2(E)), bed_dbfs: db(rms2(H)), shell_dbfs: db(rms2(Sh)),
      engine_over_bed_db: db(rms2(E) / Math.max(rms2(H), 1e-12)), worst_half_second_db: worst, shell_under_engine_db: db(rms2(E) / rms2(Sh)), ...duet}
    rows.push({id: `${e.id}-${shell}`, group: e.id, shell, kind: 'film', gain_db: db(G), mix: withFilm(scaled(chamber, k))})
    rows.push({id: `${e.id}-${shell}-dry`, group: e.id, shell, kind: 'clip', mix: scaled(dry, k)})
    if (shell === 'crystal') {
      rows.push({id: `${e.id}-alone`, group: e.id, kind: 'clip', mix: E})
      if (e.id === ROUND2[0]) {
        rows.push({id: 'bed-alien', group: 'bed', kind: 'clip', mix: H})
        // The same glass and engine as the first page mixed them: on the film's bed, the engine as loud as the fire roar was.
        const {g, fireLow} = solved[shell]
        const old = 10 ** ((lufs(...Object.values(scaled(fireLow, scale0 * g)), 0, FIVE) - lufs(...Object.values(scaled(body, scale0 * g)), 0, FIVE)) / 20)
        const was = sum([[glass, 1], [body, old]]), gain = solve(was, LATE)
        rows.push({id: `${e.id}-${shell}-filmbed`, group: e.id, shell, kind: 'film', gain_db: db(gain), mix: mixOf(was, gain, LATE, rest)})
      }
    }
  }
}

// ---- files ----
const ff = argv => execFileSync('ffmpeg', ['-y', '-v', 'error', ...argv], {stdio: 'inherit'})
const fade = (x, i) => i < SIX - 2880 ? x : x * (SIX - i) / 2880    // 60 ms, as the existing clips
for (const row of rows) {
  const m = row.mix
  row.lufs_0_5 = lufs(m.L, m.R, 0, FIVE)
  row.peak = 0
  for (let i = 0; i < LENGTH; i++) row.peak = Math.max(row.peak, Math.abs(m.L[i]), Math.abs(m.R[i]))
  if (row.kind === 'film') writeWav(path.join(OUT, row.id + '.wav'), m.L, m.R)
  const L = new Float64Array(SIX), R = new Float64Array(SIX)
  for (let i = 0; i < SIX; i++) { L[i] = fade(m.L[i], i); R[i] = fade(m.R[i], i) }
  writeWav(path.join(MEDIA, row.id + '-6s.wav'), L, R)
  console.log(`${row.id}: ${row.gain_db !== undefined ? `gain ${row.gain_db.toFixed(2)} dB, ` : ''}0-5 s ${row.lufs_0_5.toFixed(2)} LUFS, sample peak ${db(row.peak).toFixed(1)} dBFS`)
  delete row.mix
}
const haveFilm = fs.existsSync(FILM)
if (haveFilm) ff(['-i', FILM, '-t', '6', '-an', '-c:v', 'copy', '-movflags', '+faststart', path.join(MEDIA, 'picture-6s.mp4')])

// ---- meters ----
const py = (args, what) => {
  const r = spawnSync('uv', ['run', '--quiet', '--script', path.join(HERE, 'analyze.py'), ...args], {encoding: 'utf8', maxBuffer: 1 << 28, stdio: ['ignore', 'pipe', 'inherit']})
  if (r.status !== 0) throw Error(`analyze.py ${what} failed`)
  return r.stdout
}
for (const row of rows.filter(r => r.kind === 'film')) {
  const file = path.join(OUT, row.id + '.wav')
  const r = spawnSync('uv', ['run', '--quiet', '--script', path.join(ROOT, 'tools/loft-verify/serenity-audio.py'), file], {cwd: ROOT, encoding: 'utf8', maxBuffer: 1 << 26})
  let stats = null
  try { stats = JSON.parse(r.stdout).delivery[file] } catch (e) { /* recorded below */ }
  row.verify = {passed: !!stats?.passed && r.status === 0, failed_checks: stats?.failed_checks ?? null, true_peak_dbtp: stats?.true_peak_dbtp,
    lr_correlation: stats?.lr_correlation, max_step: stats?.max_step,
    cues: stats ? Object.fromEntries(Object.entries(stats.cues).map(([k, c]) => [k, {crest_db: c.crest_db, stereo_corr: c.stereo_corr, notch_db: c.mono_fold_max_notch_db}])) : null,
    stderr_tail: stats ? undefined : (r.stderr || '').split('\n').slice(-6).join('\n')}
  console.log(`${row.id}: serenity-audio ${row.verify.passed ? 'pass' : 'FAIL ' + (row.verify.failed_checks || ['no result']).join(', ')}`)
}
const mixes = JSON.parse(py(['mixes', OUT, ...rows.map(r => r.id)], 'mixes'))
const pluckNames = ['bloom', ...ROUND2, ...ROUND3, 'horn', 'beat', 'dive', 'bottle'].filter(id => rows.some(r => r.id === `${id}-alone`)).map(id => `${id}-alone`)
py(['pluck', OUT, ...pluckNames], 'pluck')
const pluck = JSON.parse(fs.readFileSync(path.join(OUT, 'pluck.json')))
const measure = JSON.parse(fs.readFileSync(path.join(OUT, 'measure.json')))
// The glass must tell: the bright mix against its crystal twin, 600 Hz to 4 kHz.
for (const e of ENGINES) for (const shell of SHELLS) {
  const f = fore[`${e.id}-${shell}`]
  f.mix_600_4k_dbfs = mixes[`${e.id}-${shell}`].band_600_4k_dbfs
  f.bright_over_crystal_600_4k_db = mixes[`${e.id}-bright`].band_600_4k_dbfs - mixes[`${e.id}-crystal`].band_600_4k_dbfs
}
fs.writeFileSync(path.join(OUT, 'rows.json'), JSON.stringify({target_lufs_0_5: target, scale: scale0, rule: {SHELL_UNDER_DB, BED_UNDER_DB, BED_AT_MOST_DB}, levels, fore, rows}, null, 2))

// ---- page ----
const text = require('./text.js')
const esc = s => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/"/g, '&quot;')
const num = (x, d = 1) => x === null || x === undefined || Number.isNaN(x) ? '–' : Number(x).toFixed(d)
const row = id => rows.find(r => r.id === id)
const play = (id, label) => row(id) ? `<button class="play" data-src="media/${id}-6s.wav" data-name="${esc(id)}">${esc(label)}</button>` : ''
const verdict = r => !r?.verify ? '–' : r.verify.passed ? 'pass' : `<b class="miss">fail</b> ${esc((r.verify.failed_checks || ['no result']).join(', '))}`
const BAND = ['20-60', '60-120', '120-400', 'above 400']
const bandCells = s => s ? BAND.map(b => `<td>${num(s[b])} %</td>`).join('') + `<td>${num(s.laptop_db)} dB</td>` : '<td colspan="5">–</td>'
const buttons = id => `<p class="buttons">${play(`${id}-alone`, 'alone')}${play(`${id}-crystal-dry`, 'with crystal')}${play(`${id}-bright-dry`, 'with bright')}${play(`${id}-crystal`, 'with crystal, on the hum')}${play(`${id}-bright`, 'with bright, on the hum')}${play(`${id}-crystal-filmbed`, 'for comparison: with crystal on the film\'s bed, as the first page mixed it')}</p>`
const slide = g => g?.longest_slide ? `${g.longest_slide.from_hz} to ${g.longest_slide.to_hz} Hz in ${Math.round(1000 * (g.longest_slide.to_s - g.longest_slide.from_s))} ms (${num(g.longest_slide.octaves, 2)} octave, ${num(g.longest_slide.loudest_db)} dB)` : 'none'
const foreTable = ids => `<div class="scroll"><table><tr><th></th><th>engine</th><th>bed</th><th>glass</th><th>engine over bed</th><th>in the worst half second</th><th>glass under engine</th><th>600 Hz–4 kHz of the mix</th><th>bright over crystal there</th><th>film meters</th></tr>
${ids.flatMap(id => SHELLS.map(s => { const f = fore[`${id}-${s}`], r = row(`${id}-${s}`); return f ? `<tr><th>${esc(id)}, ${s}</th><td>${num(f.engine_dbfs)} dBFS</td><td>${f.bed_dbfs < -90 ? 'none' : num(f.bed_dbfs) + ' dBFS'}</td><td>${num(f.shell_dbfs)} dBFS</td><td>${f.bed_dbfs < -90 ? '–' : num(f.engine_over_bed_db) + ' dB'}</td><td>${f.bed_dbfs < -90 ? '–' : num(f.worst_half_second_db) + ' dB'}</td><td>${num(f.shell_under_engine_db)} dB</td><td>${num(f.mix_600_4k_dbfs)} dBFS</td><td>${s === 'bright' ? num(f.bright_over_crystal_600_4k_db) + ' dB' : ''}</td><td>${verdict(r)}</td></tr>` : '' })).join('\n')}</table></div>`
const aloneStats = id => mixes[`${id}-alone`]?.bands_0_6
const round2 = e => {
  const t = text.round2.blooms[e.id], p = pluck[`${e.id}-alone`]
  return `<div class="engine" id="${e.id}">
  <h3 class="big">${esc(e.name)} <span class="sub">${esc(t.tag)}</span></h3>
  <p>${t.what}</p>
  <p><b>What makes it roar:</b> ${t.roar}</p>
  ${buttons(e.id)}
  <img loading="lazy" src="spec/zoom-${e.id}-alone.webp" alt="${esc(e.name)} alone, the second ring close up">
  <p class="note"><b>Risk to the ear:</b> ${t.risk}</p>
  <p class="note"><b>Against the prediction:</b> ${t.score}</p>
  <p class="note">Longest slide of a tone above 100 Hz, second ring: ${slide(p?.['ring_2_3.90_4.40'])}; first ring: ${slide(p?.['ring_1_0.76_1.26'])}.</p>
</div>`
}
const section = e => {
  const t = text.engines[e.id], spec = ['dragon', 'bloom'].includes(e.id) ? `${e.id}-alone` : e.id === 'beat' ? 'beat-crystal' : e.id
  return `<section id="${e.id}">
  <h2>${esc(e.name)} <span class="sub">${esc(t.tag)}</span></h2>
  <p>${t.physics}</p>
  ${buttons(e.id)}
  <img loading="lazy" src="spec/${spec}.webp" alt="Spectrogram of ${esc(e.name)} alone, 0 to 6.5 s">
  <p class="note"><b>Risk to the ear:</b> ${t.risk}</p>
  <p class="note"><b>Against the prediction:</b> ${t.score}</p>
  <p class="files">Whole film, 18 s: ${SHELLS.map(s => `<a href="${e.id}-${s}.wav">${e.id}-${s}.wav</a>`).join(' · ')} · stems: ${[...new Set(SHELLS.flatMap(s => e.parts(s).map(([n]) => n)))].map(n => `<a href="stems/${n}.wav32f">${n}.wav32f</a>`).join(' · ')}</p>
</section>`
}
const second = ENGINES.filter(e => ROUND2.includes(e.id)), third = ENGINES.filter(e => ROUND3.includes(e.id)), first = ENGINES.filter(e => !ROUND2.includes(e.id) && !ROUND3.includes(e.id))
const round3 = e => {
  const t = text.round3.combos[e.id], f = fore[`${e.id}-crystal`], a = aloneStats(e.id)
  return `<div class="engine" id="${e.id}">
  <h3 class="big">${esc(e.name)} <span class="sub">${esc(t.tag)}</span></h3>
  <p>${t.what}</p>
  <p class="buttons">${play(`${e.id}-crystal`, 'with crystal, on the hum')}${play(`${e.id}-alone`, 'alone')}${play(`${e.id}-bright`, 'with bright, on the hum')}</p>
  <img loading="lazy" src="spec/zoom-${e.id}-alone.webp" alt="${esc(e.name)} alone, the second landing close up">
  <p class="note"><b>Can each be heard?</b> Horn over Beat between the waves (2.5 to 3.5 s): ${num(f.horn_over_beat_2_5_to_3_5_db)} dB. Beat over Horn after the second landing (4.3 to 5.05 s): ${num(f.beat_over_horn_4_3_to_5_05_db)} dB; after the first (1.25 to 1.75 s): ${num(f.beat_over_horn_1_25_to_1_75_db)} dB. The note at 1.4 to 1.6 s: ${num(a?.note_hz?.['1.4-1.6'])} Hz; at 4.3 to 4.8 s: ${num(a?.note_hz?.['4.3-4.8'])} Hz; throb of the bottom (40 to 55 Hz) over 4.3 to 4.9 s: ${num(a?.throb_db)} dB.</p>
  <p class="note"><b>Risk to the ear:</b> ${t.risk}</p>
  <p class="note"><b>Against the prediction:</b> ${t.score}</p>
  <p class="note"><b>Film meter:</b> with crystal ${verdict(row(`${e.id}-crystal`))}; with bright ${verdict(row(`${e.id}-bright`))}.</p>
</div>`
}
const html = `<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="color-scheme" content="light dark">
<title>Serenity opening: an engine with no fire in it</title>
<style>
:root{--bg:#fff;--fg:#1b1d21;--dim:#5f6670;--line:#dcdfe4;--accent:#0b6e8f;--on:#fff;--bad:#b3261e;--panel:#f4f5f7}
@media(prefers-color-scheme:dark){:root{--bg:#0f1114;--fg:#d9dde3;--dim:#8d96a3;--line:#262b32;--accent:#5cc8e8;--on:#06222b;--bad:#ff8a80;--panel:#171a1f}}
body{margin:0;background:var(--bg);color:var(--fg);font:16px/1.5 -apple-system,system-ui,sans-serif}
main{max-width:900px;margin:0 auto;padding:20px 16px 64px}
h1{font-size:22px;margin:0 0 8px}h2{font-size:18px;margin:0 0 6px}h3{font-size:14px;margin:20px 0 6px;color:var(--dim)}
h3.big{font-size:17px;color:var(--fg);margin:0 0 6px}
.sub{font-weight:400;color:var(--dim);font-size:15px;margin-left:6px}
section{border-top:1px solid var(--line);padding:20px 0;scroll-margin-top:calc(34vh + 70px)}
.engine{border-top:1px dashed var(--line);padding:18px 0 6px;scroll-margin-top:calc(34vh + 70px)}
p,li{overflow-wrap:break-word}code{overflow-wrap:anywhere}
.stage{position:sticky;top:0;z-index:2;background:var(--bg);padding:8px 0 10px;border-bottom:1px solid var(--line)}
.stage video{width:100%;display:block;background:#000;max-height:34vh;object-fit:contain}
.now{font-size:13px;color:var(--dim);margin:6px 0 0;min-height:1.5em}
.buttons{display:flex;flex-wrap:wrap;gap:8px;margin:10px 0}
button.play{font:inherit;font-size:14px;padding:7px 14px;border-radius:6px;border:1px solid var(--line);background:var(--panel);color:var(--fg);cursor:pointer;text-align:left}
button.play:hover{border-color:var(--accent)}
button.play.on{background:var(--accent);border-color:var(--accent);color:var(--on)}
button.play:focus-visible{outline:2px solid var(--accent);outline-offset:2px}
img{width:100%;height:auto;display:block;margin:10px 0;border-radius:4px}
.pair{display:grid;grid-template-columns:1fr 1fr;gap:10px}@media(max-width:700px){.pair{grid-template-columns:1fr}}
.note{color:var(--dim);margin:6px 0}.files{font-size:13px;color:var(--dim);overflow-wrap:anywhere}
a{color:var(--accent)}
.scroll{overflow-x:auto}table{border-collapse:collapse;font-size:13px;font-variant-numeric:tabular-nums}th,td{text-align:left;padding:4px 12px 4px 0;border-bottom:1px solid var(--line);white-space:nowrap}th{font-weight:500;color:var(--dim)}
.miss{color:var(--bad)}code{font-size:.9em}
</style></head><body><main>
<h1>Serenity opening: an engine with no fire in it</h1>
<div class="stage">
  ${haveFilm ? '<video id="picture" src="media/picture-6s.mp4" muted playsinline preload="auto"></video>' : '<p class="note"><b>No picture:</b> the film file was not found.</p>'}
  <p class="now" id="now">Press any button below. The picture restarts with the sound; pressing another button while it plays switches the sound in place.</p>
</div>
<section id="round3">
  <h2>Round 3 <span class="sub">Horn and Beat</span></h2>
  ${text.round3.intro}
  <h3>The two you picked, as they were</h3>
  <p class="buttons">${play('horn-crystal', 'Horn, with crystal, on the hum')}${play('beat-crystal', 'Beat, with crystal, on the hum')}${play('horn-alone', 'Horn alone')}${play('beat-alone', 'Beat alone')}</p>
  ${third.map(round3).join('\n')}
  <div class="engine"><h3 class="big">Pick</h3>${text.round3.pick}</div>
  <h3>The same three numbers for every row of this round</h3>
  ${foreTable(['horn', 'beat', ...ROUND3])}
  <p class="note">${text.round3.table}</p>
  <h3>Alone, 0 to 6 s</h3>
  <div class="scroll"><table><tr><th></th><th>20–60 Hz</th><th>60–120 Hz</th><th>120–400 Hz</th><th>above 400 Hz</th><th>laptop keeps</th></tr>
  ${[...first.filter(e => ['horn', 'beat'].includes(e.id)), ...third].map(e => `<tr><th>${esc(e.name)}</th>${bandCells(aloneStats(e.id))}</tr>${text.round3.predicted[e.id] ? `<tr><th>&nbsp;&nbsp;predicted</th>${text.round3.predicted[e.id].map(c => `<td>${esc(c)}</td>`).join('')}</tr>` : ''}`).join('\n')}
  </table></div>
</section>
<section id="round2">
  <h2>Round 2 <span class="sub">Bloom without the pluck, on the machine's own bed</span></h2>
  ${text.round2.intro}
  <h3>The two beds</h3>
  <p>${text.round2.bed}</p>
  <p class="buttons">${play('bed-alien', 'the hum alone, at its level under Bloom C')}${play('bed-film', 'the film\'s bed alone, at its level in the film')}</p>
  <h3>The pluck, found</h3>
  <p>${text.round2.pluck}</p>
  <div class="pair"><img loading="lazy" src="spec/zoom-bloom-alone.webp" alt="Bloom as first built, the second ring close up"><img loading="lazy" src="spec/zoom-${ROUND2[0]}-alone.webp" alt="Bloom C, the second ring close up"></div>
  <p class="buttons">${play('bloom-alone', 'Bloom as first built, alone: the pluck is at 0.8 and 3.9 s')}</p>
  ${second.map(round2).join('\n')}
  <div class="engine"><h3 class="big">Pick</h3>${text.round2.pick}</div>
  <h3>Every "with a shell" row: is the engine in front, and can the glass be told?</h3>
  ${foreTable(ENGINES.filter(e => !ROUND3.includes(e.id)).map(e => e.id))}
  <p class="note">${text.round2.table}</p>
  <h3>The three Blooms alone, 0 to 6 s</h3>
  <div class="scroll"><table><tr><th></th><th>20–60 Hz</th><th>60–120 Hz</th><th>120–400 Hz</th><th>above 400 Hz</th><th>laptop keeps</th></tr>
  ${[...second, ...first.filter(e => e.id === 'bloom')].map(e => `<tr><th>${esc(e.name)}</th>${bandCells(aloneStats(e.id))}</tr>${text.round2.predicted[e.id] ? `<tr><th>&nbsp;&nbsp;predicted</th>${text.round2.predicted[e.id].map(c => `<td>${esc(c)}</td>`).join('')}</tr>` : ''}`).join('\n')}
  </table></div>
</section>
<section id="first"><h2>Round 1 <span class="sub">the engines as first shown, now on the same footing</span></h2><p>${text.intro}</p></section>
${first.map(section).join('\n')}
<section id="fire">
  <h2>Fire roar <span class="sub">the reference</span></h2>
  <p>${text.fire}</p>
  <p class="buttons">${play('fire-alone', 'alone')}${play('fire-crystal', 'under crystal, in the film\'s mix')}${play('fire-bright', 'under bright, in the film\'s mix')}</p>
  <img loading="lazy" src="spec/fire-alone-crystal.webp" alt="Spectrogram of the fire roar alone, 0 to 6.5 s">
</section>
<section id="numbers">
  <h2>Numbers</h2>
  <h3>Each roar alone, 0 to 6 s: where its energy is, and what a speaker with nothing below 150 Hz keeps</h3>
  <div class="scroll"><table><tr><th></th><th>20–60 Hz</th><th>60–120 Hz</th><th>120–400 Hz</th><th>above 400 Hz</th><th>laptop keeps</th></tr>
  ${[['fire', 'Fire roar', mixes['fire-alone']?.bands_0_6], ...first.map(e => [e.id, e.name, aloneStats(e.id)])].map(([id, name, s]) => `<tr><th>${esc(name)}</th>${bandCells(s)}</tr>${text.predicted[id] ? `<tr><th>&nbsp;&nbsp;predicted</th>${text.predicted[id].map(c => `<td>${esc(c)}</td>`).join('')}</tr>` : ''}`).join('\n')}
  </table></div>
  <p class="note">Shares of the roar's own energy. "Laptop keeps" is everything above 150 Hz against the whole: 0 dB would lose nothing, −20 dB keeps a hundredth of the energy.</p>
  ${text.checks}
</section>
</main>
<script>
const video = document.getElementById('picture'), audio = new Audio(), now = document.getElementById('now')
let on = null
function start(at) {
  audio.currentTime = at
  if (video) { video.currentTime = at; video.play() }
  audio.play()
}
for (const b of document.querySelectorAll('button.play')) b.addEventListener('click', () => {
  const playing = !audio.paused && on !== b, at = playing ? audio.currentTime : 0
  if (on === b && !audio.paused) { audio.pause(); if (video) video.pause(); b.classList.remove('on'); now.textContent = 'Paused: ' + b.dataset.name; return }
  if (on) on.classList.remove('on')
  on = b; b.classList.add('on'); now.textContent = 'Playing: ' + b.dataset.name + ' (first 6 s; press again to pause)'
  if (audio.getAttribute('src') !== b.dataset.src) {
    audio.src = b.dataset.src
    audio.addEventListener('loadedmetadata', () => start(at), {once: true})
    audio.load()
  } else start(at)
})
audio.addEventListener('ended', () => { if (video) video.pause(); if (on) on.classList.remove('on'); now.textContent = 'Ended: ' + (on ? on.dataset.name : '') })
audio.addEventListener('timeupdate', () => { if (video && !audio.paused && Math.abs(video.currentTime - audio.currentTime) > 0.12) video.currentTime = audio.currentTime })
</script>
</body></html>
`
fs.writeFileSync(path.join(OUT, 'index.html'), html)
console.log(`wrote ${path.join(OUT, 'index.html')}`)
