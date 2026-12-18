#!/usr/bin/env node
// The film's first six seconds with each alien engine: alone, under the crystal shell and under the bright shell,
// with the fire roar first as the reference.
//   node scenes/serenity_studies/sound/alien/page.js
// Reads ~/git/loft/out/audio-engine/alien/stems/*.wav32f (bake.js) and measure.json (analyze.py stems), writes
// index.html, NAME.wav (16-bit, 18 s), media/NAME-6s.wav, media/picture-6s.mp4, mixes.json, rows.json.
//
// The mix is the existing page's (../engine/page.js, which runs on require, so its functions are copied and marked):
//   mix = scale0 * (rest + fizz + g * master(chamber)), g solved so 0 to 5 s is the original's loudness + 0.8 LU.
// What is new here:
//   - a chamber is a sum of stems baked apart: the struck glass, plus one engine at a level. The scene is linear
//     in both (bake.js `check-sum`), and so is the film's master.
//   - an engine's level under a shell is set so that it is as loud (BS.1770, 0 to 5 s, in mix units) as the fire
//     roar is under that shell: the opening's stem less the glass baked alone.
//   - the film's flash fizz (1 to 6.7 kHz noise sprays, one per flash) is left out of the alien rows. It is
//     noise, and reads as sparks.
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
const SOLO_DB = 6          // an engine alone is played this much above its level in the crystal mix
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
function dragon() {
  const h = S('horn-dragon').raw, d = S('dive-dragon').raw, b = S('bottle-dragon').raw
  return [['horn-dragon', 1], ['dive-dragon', BLOW[0] * rmsOf(h, 4.2, 4.6) / rmsOf(d, 4.2, 4.6)], ['bottle-dragon', BLOW[1] * rmsOf(h, 0, 6) / rmsOf(b, 0, 6)]]
}
// Bloom: no horn. The dive; the bottle's grain a quarter of the dive's landing; the glass's beat at 0.7 of it.
function bloom(shell) {
  const d = S('dive-dragon').raw, b = S('bottle-dragon').raw, g = S(`beat-${shell}`).raw, land = rmsOf(d, 4.2, 4.6)
  return [['dive-dragon', 1], ['bottle-dragon', .25 * land / rmsOf(b, 0, 6)], [`beat-${shell}`, .7 * land / rmsOf(g, 4.3, 4.8)]]
}
const ENGINES = [
  {id: 'bottle', name: 'Bottle', parts: () => [['bottle', 1]]},
  {id: 'dive', name: 'Dive', parts: () => [['dive', 1]]},
  {id: 'horn', name: 'Horn', parts: () => [['horn', 1]]},
  {id: 'beat', name: 'Beat', parts: shell => [[`beat-${shell}`, 1]]},
  {id: 'dragon', name: 'Dragon', parts: dragon},
  {id: 'bloom', name: 'Bloom', parts: bloom},
].filter(e => !process.env.ALIEN_ONLY || process.env.ALIEN_ONLY.split(',').includes(e.id)).filter(e => { try { e.parts('crystal').forEach(([n]) => S(n)); return true } catch (err) { console.log(`skipping ${e.id}: ${err.message}`); return false } })

const rows = [], solved = {}
for (const shell of SHELLS) {
  const fire = S(`fire-${shell}`), g = solve(fire, fizz)
  solved[shell] = {g, fireLow: sum([[`fire-${shell}`, 1], [`shell-${shell}`, -1]])}
  rows.push({id: `fire-${shell}`, group: 'fire', shell, kind: 'mix', gain_db: 20 * Math.log10(g), fizz: true, mix: mixOf(fire, g, fizz, rest)})
}
const unit = x => { const L = new Float64Array(LENGTH), R = new Float64Array(LENGTH); for (let i = 0; i < LENGTH; i++) { L[i] = x.L[i]; R[i] = x.R[i] } return {L, R} }
const scaled = (x, k) => { const y = unit(x); for (let i = 0; i < LENGTH; i++) { y.L[i] *= k; y.R[i] *= k } return y }
const solo = 10 ** (SOLO_DB / 20)
rows.push({id: 'fire-alone', group: 'fire', kind: 'alone', mix: scaled(solved.crystal.fireLow, scale0 * solved.crystal.g * solo)})
const levels = {}
for (const e of ENGINES) {
  levels[e.id] = {}
  for (const shell of SHELLS) {
    const {g, fireLow} = solved[shell], body = sum(e.parts(shell))
    // As loud as the fire roar under this shell, in mix units.
    const want = lufs(...Object.values(scaled(fireLow, scale0 * g)), 0, FIVE), have = lufs(...Object.values(scaled(body, scale0 * g)), 0, FIVE)
    const level = 10 ** ((want - have) / 20)
    const chamber = sum([[`shell-${shell}`, 1], [body, level]]), gain = solve(chamber, LATE)
    levels[e.id][shell] = {level, parts: e.parts(shell), gain_db: 20 * Math.log10(gain), fire_gain_db: 20 * Math.log10(g)}
    rows.push({id: `${e.id}-${shell}`, group: e.id, shell, kind: 'mix', gain_db: 20 * Math.log10(gain), fizz: false, mix: mixOf(chamber, gain, LATE, rest)})
    if (shell === 'crystal') {
      rows.push({id: `${e.id}-alone`, group: e.id, kind: 'alone', mix: scaled(body, scale0 * gain * level * solo)})
      // The same mix with the film's flash fizz, to hear what leaving it out changed.
      if (e.id === 'dragon') rows.push({id: 'dragon-crystal-fizz', group: e.id, shell, kind: 'mix', fizz: true, gain_db: 20 * Math.log10(solve(chamber, fizz)), mix: mixOf(chamber, solve(chamber, fizz), fizz, rest)})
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
  writeWav(path.join(OUT, row.id + '.wav'), m.L, m.R)
  const L = new Float64Array(SIX), R = new Float64Array(SIX)
  for (let i = 0; i < SIX; i++) { L[i] = fade(m.L[i], i); R[i] = fade(m.R[i], i) }
  writeWav(path.join(MEDIA, row.id + '-6s.wav'), L, R)
  console.log(`${row.id}: ${row.kind === 'mix' ? `chamber gain ${row.gain_db.toFixed(2)} dB, ` : ''}0-5 s ${row.lufs_0_5.toFixed(2)} LUFS, sample peak ${(20 * Math.log10(row.peak)).toFixed(1)} dBFS`)
  delete row.mix
}
const haveFilm = fs.existsSync(FILM)
if (haveFilm) ff(['-i', FILM, '-t', '6', '-an', '-c:v', 'copy', '-movflags', '+faststart', path.join(MEDIA, 'picture-6s.mp4')])

// ---- meters ----
for (const row of rows.filter(r => r.kind === 'mix')) {
  const file = path.join(OUT, row.id + '.wav')
  const r = spawnSync('uv', ['run', '--quiet', '--script', path.join(ROOT, 'tools/loft-verify/serenity-audio.py'), file], {cwd: ROOT, encoding: 'utf8', maxBuffer: 1 << 26})
  let stats = null
  try { stats = JSON.parse(r.stdout).delivery[file] } catch (e) { /* recorded below */ }
  row.verify = {passed: !!stats?.passed && r.status === 0, failed_checks: stats?.failed_checks ?? null, true_peak_dbtp: stats?.true_peak_dbtp,
    lufs: stats?.integrated_lufs ?? stats?.lufs, lr_correlation: stats?.lr_correlation, max_step: stats?.max_step,
    cues: stats ? Object.fromEntries(Object.entries(stats.cues).map(([k, c]) => [k, {crest_db: c.crest_db, stereo_corr: c.stereo_corr, notch_db: c.mono_fold_max_notch_db}])) : null,
    stderr_tail: stats ? undefined : (r.stderr || '').split('\n').slice(-6).join('\n')}
  console.log(`${row.id}: serenity-audio ${row.verify.passed ? 'pass' : 'FAIL ' + (row.verify.failed_checks || ['no result']).join(', ')}`)
}
const an = spawnSync('uv', ['run', '--quiet', '--script', path.join(HERE, 'analyze.py'), 'mixes', OUT, ...rows.map(r => r.id)], {encoding: 'utf8', maxBuffer: 1 << 26, stdio: ['ignore', 'pipe', 'inherit']})
if (an.status !== 0) throw Error('analyze.py mixes failed')
const mixes = JSON.parse(an.stdout)
const measure = JSON.parse(fs.readFileSync(path.join(OUT, 'measure.json')))
fs.writeFileSync(path.join(OUT, 'rows.json'), JSON.stringify({target_lufs_0_5: target, scale: scale0, solo_db: SOLO_DB, levels, rows}, null, 2))

// ---- page ----
const text = require('./text.js')
const esc = s => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/"/g, '&quot;')
const num = (x, d = 1) => x === null || x === undefined || Number.isNaN(x) ? '–' : Number(x).toFixed(d)
const row = id => rows.find(r => r.id === id)
const play = (id, label) => row(id) ? `<button class="play" data-src="media/${id}-6s.wav" data-name="${esc(id)}">${esc(label)}</button>` : ''
const verdict = r => !r?.verify ? '–' : r.verify.passed ? 'pass' : `<b class="miss">fail</b> ${esc((r.verify.failed_checks || ['no result']).join(', '))}`
const BAND = ['20-60', '60-120', '120-400', 'above 400']
const stemOf = id => id === 'fire' ? 'fire-alone-crystal' : id === 'beat' ? 'beat-crystal' : id === 'dragon' || id === 'bloom' ? null : id
const bandCells = s => s ? BAND.map(b => `<td>${num(s[b])} %</td>`).join('') + `<td>${num(s.laptop_db)} dB</td>` : '<td colspan="5">–</td>'
const section = e => {
  const t = text.engines[e.id], spec = stemOf(e.id)
  return `<section id="${e.id}">
  <h2>${esc(e.name)} <span class="sub">${esc(t.tag)}</span></h2>
  <p>${t.physics}</p>
  <p class="buttons">${play(`${e.id}-alone`, 'alone')}${play(`${e.id}-crystal`, 'under crystal')}${play(`${e.id}-bright`, 'under bright')}${e.id === 'dragon' ? play('dragon-crystal-fizz', 'under crystal, with the film\'s flash fizz left in') : ''}</p>
  <img loading="lazy" src="spec/${spec || e.id + '-alone'}.webp" alt="Spectrogram of ${esc(e.name)} alone, 0 to 6.5 s">
  <p class="note"><b>Risk to the ear:</b> ${t.risk}</p>
  <p class="note"><b>Against the prediction:</b> ${t.score}</p>
  <p class="files">Whole film, 18 s: ${SHELLS.map(s => `<a href="${e.id}-${s}.wav">${e.id}-${s}.wav</a>`).join(' · ')} · stems: ${[...new Set(SHELLS.flatMap(s => e.parts(s).map(([n]) => n)))].map(n => `<a href="stems/${n}.wav32f">${n}.wav32f</a>`).join(' · ')}</p>
</section>`
}
const alone = [['fire', 'Fire roar (the reference)', measure.stems['fire-alone-crystal']], ...ENGINES.map(e => [e.id, e.name, stemOf(e.id) ? measure.stems[stemOf(e.id)] : mixes[`${e.id}-alone`]?.bands_0_6])]
const mixRows = rows.filter(r => r.kind === 'mix')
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
.sub{font-weight:400;color:var(--dim);font-size:15px;margin-left:6px}
section{border-top:1px solid var(--line);padding:20px 0;scroll-margin-top:calc(34vh + 70px)}
p,li{overflow-wrap:break-word}code{overflow-wrap:anywhere}
.stage{position:sticky;top:0;z-index:2;background:var(--bg);padding:8px 0 10px;border-bottom:1px solid var(--line)}
.stage video{width:100%;display:block;background:#000;max-height:34vh;object-fit:contain}
.now{font-size:13px;color:var(--dim);margin:6px 0 0;min-height:1.5em}
.buttons{display:flex;flex-wrap:wrap;gap:8px;margin:10px 0}
button.play{font:inherit;font-size:14px;padding:7px 14px;border-radius:6px;border:1px solid var(--line);background:var(--panel);color:var(--fg);cursor:pointer}
button.play:hover{border-color:var(--accent)}
button.play.on{background:var(--accent);border-color:var(--accent);color:var(--on)}
button.play:focus-visible{outline:2px solid var(--accent);outline-offset:2px}
img{width:100%;height:auto;display:block;margin:10px 0;border-radius:4px}
.note{color:var(--dim);margin:6px 0}.files{font-size:13px;color:var(--dim);overflow-wrap:anywhere}
a{color:var(--accent)}
.scroll{overflow-x:auto}table{border-collapse:collapse;font-size:13px;font-variant-numeric:tabular-nums}th,td{text-align:left;padding:4px 12px 4px 0;border-bottom:1px solid var(--line);white-space:nowrap}th{font-weight:500;color:var(--dim)}
.miss{color:var(--bad)}code{font-size:.9em}
</style></head><body><main>
<h1>Serenity opening: an engine with no fire in it</h1>
<p>${text.intro}</p>
<div class="stage">
  ${haveFilm ? '<video id="picture" src="media/picture-6s.mp4" muted playsinline preload="auto"></video>' : '<p class="note"><b>No picture:</b> the film file was not found.</p>'}
  <p class="now" id="now">Press any button below. The picture restarts with the sound; pressing another button while it plays switches the sound in place.</p>
</div>
<section id="fire">
  <h2>Fire roar <span class="sub">the reference to beat</span></h2>
  <p>${text.fire}</p>
  <p class="buttons">${play('fire-alone', 'alone')}${play('fire-crystal', 'under crystal')}${play('fire-bright', 'under bright')}</p>
  <img loading="lazy" src="spec/fire-alone-crystal.webp" alt="Spectrogram of the fire roar alone, 0 to 6.5 s">
</section>
${ENGINES.map(section).join('\n')}
<section id="pick"><h2>Pick</h2>${text.pick}</section>
<section id="numbers">
  <h2>Numbers</h2>
  <h3>Each roar alone, 0 to 6 s: where its energy is, and what a speaker with nothing below 150 Hz keeps</h3>
  <div class="scroll"><table><tr><th></th><th>20–60 Hz</th><th>60–120 Hz</th><th>120–400 Hz</th><th>above 400 Hz</th><th>laptop keeps</th></tr>
  ${alone.map(([id, name, s]) => `<tr><th>${esc(name)}</th>${bandCells(s)}</tr>${text.predicted[id] ? `<tr class="pred"><th>&nbsp;&nbsp;predicted</th>${text.predicted[id].map(c => `<td>${esc(c)}</td>`).join('')}</tr>` : ''}`).join('\n')}
  </table></div>
  <p class="note">Shares of the stem's own energy. "Laptop keeps" is everything above 150 Hz against the whole stem: 0 dB would lose nothing, −20 dB keeps a hundredth of the energy.</p>
  <h3>In the film's mix, 0 to 6 s</h3>
  <div class="scroll"><table><tr><th></th><th>level</th><th>level above 150 Hz</th><th>ring over the gap</th><th>the same on a laptop</th><th>true peak, film</th><th>chamber gain</th><th>film meters</th></tr>
  ${mixRows.map(r => { const m = mixes[r.id]; return `<tr><th>${esc(r.id)}</th><td>${num(m.level_0_6_dbfs)} dBFS</td><td>${num(m.laptop_level_0_6_dbfs)} dBFS</td><td>${num(m.ring_over_gap_full_db)} dB</td><td>${num(m.ring_over_gap_laptop_db)} dB</td><td>${num(r.verify.true_peak_dbtp)} dBTP</td><td>${num(r.gain_db)} dB</td><td>${verdict(r)}</td></tr>` }).join('\n')}
  </table></div>
  <p class="note">Every mix has the same loudness over 0 to 5 s (${num(target)} LUFS, the original plus ${OFFSET} LU). "Ring over the gap" is the loudest 400 ms between 3.8 and 5.0 s against 2.5 to 3.5 s; "on a laptop" is the same after a 150 Hz high-pass. The film meters are <code>tools/loft-verify/serenity-audio.py</code> on the 18 s mix.</p>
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
