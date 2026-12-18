#!/usr/bin/env node
// Render every firefly engine into the film's mix, meter it, cut the opening
// of the film under each, and rebuild the study page. Cached by content
// hash: change one engine and only that engine re-renders.
//   node scenes/serenity_studies/sound/render.js [--round 1|2] [--pick A,B,..] [--replay F] [--film F] [--out DIR]
// The first pick also gets the full 18 s film.
const fs = require('node:fs'), path = require('node:path'), crypto = require('node:crypto')
const {execFileSync} = require('node:child_process')
const film = require('./film.js')
const {TABLE, ENGINES, chamber} = require('./engines.js')

const HERE = __dirname
const PRIMARY = path.resolve(execFileSync('git', ['rev-parse', '--git-common-dir'], {cwd: HERE}).toString().trim(), '..')
const args = Object.fromEntries(process.argv.slice(2).reduce((acc, a, i, all) =>
  a.startsWith('--') ? [...acc, [a.slice(2), all[i + 1] && !all[i + 1].startsWith('--') ? all[i + 1] : true]] : acc, []))
const REPLAY = path.resolve(args.replay || path.join(PRIMARY, 'out/fitted-loft/replay.json'))
const FILM = path.resolve(args.film || path.join(PRIMARY, 'out/serenity-cinema/Serenity-Cinema-48.mp4'))
const ROUND = Number(args.round || 1)
if (![1, 2, 3].includes(ROUND)) throw Error('--round must be 1, 2 or 3')
const OUT = path.resolve(args.out || path.join(PRIMARY, 'out/serenity-studies/' + ['sound', 'sound-round2', 'sound-round3'][ROUND - 1]))
const PICKS = args.pick ? String(args.pick).split(',') : [['flamelet'], ['vessel-coupled', 'thermo-full', 'quartz-fused'], ['ring-bowed', 'low-blast']][ROUND - 1]
const PICK = PICKS[0]
for (const p of PICKS) if (!ENGINES.has(p)) throw Error(`--pick ${p} is not an engine`)
const ROWS = TABLE.filter(([round, , name]) => round === ROUND || name === 'original')
const CACHE = path.join(OUT, 'cache')
fs.mkdirSync(CACHE, {recursive: true})
fs.mkdirSync(path.join(OUT, 'media'), {recursive: true})

const {RATE, LENGTH} = film
const sha = (...parts) => {
  const h = crypto.createHash('sha256')
  for (const p of parts) h.update(Buffer.isBuffer(p) ? p : String(p)), h.update('\0')
  return h.digest('hex')
}
const source = file => fs.readFileSync(path.join(HERE, file))
const DEPENDS = [source('film.js'), source('engines/common.js'),
  fs.readFileSync(path.join(HERE, '../../orbital_burn/preview.js')),
  fs.readFileSync(path.join(HERE, '../../../stdlib/audio/spatial/propagation.js'))]
const replayBytes = fs.readFileSync(REPLAY)
const replay = JSON.parse(replayBytes)

// Float32 stereo cache: [L | R].
function cached(key, make) {
  const file = path.join(CACHE, key.slice(0, 24) + '.f32')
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

// The shipped WAV writer: 16-bit PCM, Math.round(x * 32767).
function writeWav(file, L, R, scale = 1) {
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

// ITU-R BS.1770-4 gated integrated loudness of a stereo span, 48 kHz.
function lufs(L, R, from, to) {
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

// 1. The film's own path, which must reproduce score.wav bit for bit.
const exactKey = sha('exact', ...DEPENDS, source('engines/original.js'), replayBytes)
let scale0
const exact = cached(exactKey, () => { const o = film.bakeOriginal(replay); scale0 = o.scale; return o })
const scaleFile = path.join(CACHE, exactKey.slice(0, 24) + '.scale')
if (scale0 !== undefined) fs.writeFileSync(scaleFile, String(scale0))
scale0 = Number(fs.readFileSync(scaleFile, 'utf8'))

// 2. The rest of the mix and each chamber stem, each through the linear master.
let scene
const sceneOf = () => scene || (scene = film.prepare(replay))
const restKey = sha('rest', ...DEPENDS, replayBytes)
const rest = cached(restKey, () => {
  const L = new Float32Array(LENGTH), R = new Float32Array(LENGTH)
  film.renderRest(sceneOf(), L, R, true)
  film.master(L, R)
  return {L, R}
})
function stem(name, render, file) {
  const engine = ENGINES.get(name)
  // Round 1 keys are unchanged; parameterized engines add their params.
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

const FIVE = 5 * RATE
// Round 2 carries the shipped flash spray (engines/fizz.js) at its shipped
// level, outside the engine's gain, so the escape cue's fold-down stays filled.
const ZERO = {L: new Float32Array(LENGTH), R: new Float32Array(LENGTH)}
const fizz = ROUND >= 2 ? stem('fizz', require('./engines/fizz.js'), 'engines/fizz.js') : ZERO
const bedOf = name => name === 'original' ? ZERO : fizz
const mixOf = (c, g, bed) => {
  const L = new Float64Array(LENGTH), R = new Float64Array(LENGTH)
  for (let i = 0; i < LENGTH; i++) {
    L[i] = scale0 * (rest.L[i] + bed.L[i] + g * c.L[i]); R[i] = scale0 * (rest.R[i] + bed.R[i] + g * c.R[i])
  }
  return {L, R}
}
const openingLufs = (c, g, bed) => {
  const L = new Float64Array(FIVE), R = new Float64Array(FIVE)
  for (let i = 0; i < FIVE; i++) {
    L[i] = scale0 * (rest.L[i] + bed.L[i] + g * c.L[i]); R[i] = scale0 * (rest.R[i] + bed.R[i] + g * c.R[i])
  }
  return lufs(L, R, 0, FIVE)
}
// Round 3 spends 0.8 of the allowed 1 LU on the low layer's weight.
const OFFSET = ROUND === 3 ? .8 : 0
const target = lufs(exact.L, exact.R, 0, FIVE) + OFFSET

const variants = []
ROWS.forEach(([, family, name, , , line], index) => {
  const c = stem(name, (s, L, R) => chamber(name, s, L, R)), bed = bedOf(name)
  let gain = 1
  if (name !== 'original') {
    // Loudness of the opening rises monotonically with the chamber gain.
    let lo = -100, hi = 60
    for (let k = 0; k < 40; k++) {
      const mid = (lo + hi) / 2
      if (openingLufs(c, 10 ** (mid / 20), bed) < target) lo = mid; else hi = mid
    }
    gain = 10 ** ((lo + hi) / 40)
  }
  // How far the chamber could rise before the opening is 0.9 LU over target.
  let lo = -100, hi = 60
  for (let k = 0; k < 40; k++) {
    const mid = (lo + hi) / 2
    if (openingLufs(c, gain * 10 ** (mid / 20), bed) < target + .9) lo = mid; else hi = mid
  }
  const headroom = (lo + hi) / 2
  const tag = `${String(index).padStart(2, '0')}-${name}`
  const mix = name === 'original' ? exact : mixOf(c, gain, bed)
  const wav = `${tag}.wav`, chamberWav = `${tag}-chamber.wav`
  const hash = writeWav(path.join(OUT, wav), mix.L, mix.R)
  {
    const cl = new Float32Array(LENGTH), cr = new Float32Array(LENGTH)
    for (let i = 0; i < LENGTH; i++) { cl[i] = bed.L[i] + gain * c.L[i]; cr[i] = bed.R[i] + gain * c.R[i] }
    writeWav(path.join(OUT, chamberWav), cl, cr, scale0)
  }
  variants.push({index, family, name, line, wav, chamber: chamberWav, gain_db: 20 * Math.log10(gain),
    js_lufs_0_5: lufs(mix.L, mix.R, 0, FIVE), headroom_db: headroom, hash})
  console.log(`${tag}: chamber gain ${(20 * Math.log10(gain)).toFixed(2)} dB (+${headroom.toFixed(1)} dB to +0.9 LU), opening ${variants.at(-1).js_lufs_0_5.toFixed(2)} LUFS (target ${target.toFixed(2)})`)
})
writeWav(path.join(OUT, 'rest.wav'), rest.L, rest.R, scale0)

// The two shipped chamber voices apart, for the "doot" diagnosis.
const parts = ROUND === 1 ? {flashes: film.originalFlashes, strikes: film.originalStrikes} : {}
for (const [part, render] of Object.entries(parts)) {
  const c = stem('original-' + part, render)
  writeWav(path.join(OUT, `00-original-${part}.wav`), c.L, c.R, scale0)
}
// The formula's pitches for every strike in the first five seconds.
const strikes = sceneOf().strikes.filter(s => s.frame < 5 * 96).map(s => {
  const seed = Math.imul(s.id, 0x632be59b) ^ Math.imul(s.frame, 0x85ebca6b)
  const pitch = .83 + .34 * (seed >>> 12) / 1048576 + .085 * s.pressure
  const distance = Math.hypot(...s.position.slice(0, 3))
  return {t: s.frame / 96, arrival: s.frame / 96 + distance / 343, f1: 834 * pitch, f2: 2174 * pitch,
    strength: .036 * (.65 + (seed & 255) / 340), id: s.id}
})
const bursts = []
replay.forEach((row, tick) => { if (row[4].length >= 20) bursts.push({t: tick / 96, flashes: row[4].length}) })

// Bit-for-bit check against the film's own score.
const score = path.join(path.dirname(REPLAY), 'score.wav')
const exactHash = variants[0].hash
const shipped = fs.existsSync(score) ? sha(fs.readFileSync(score)) : null
const check = {score, shipped_sha256: shipped, variant0_sha256: exactHash, identical: shipped === exactHash}
// The linear split must rebuild the exact path to float precision.
{
  const c = stem('original', (s, L, R) => chamber('original', s, L, R))
  let worst = 0
  for (let i = 0; i < LENGTH; i++) worst = Math.max(worst, Math.abs(scale0 * (rest.L[i] + c.L[i]) - exact.L[i]), Math.abs(scale0 * (rest.R[i] + c.R[i]) - exact.R[i]))
  check.split_max_abs_error = worst
}
console.log(`variant 0 ${check.identical ? 'is bit-identical to' : 'DIFFERS from'} ${score}; split error ${check.split_max_abs_error.toExponential(2)}`)

const manifest = {round: ROUND, replay: REPLAY, film: FILM, out: OUT, pick: PICK, picks: PICKS, scale: scale0, target_lufs_0_5: target,
  check, bursts, strikes, variants}
fs.writeFileSync(path.join(OUT, 'manifest.json'), JSON.stringify(manifest, null, 2))

// 3. Meters and spectrograms (Python), then media.
execFileSync('uv', ['run', '--quiet', '--script', path.join(HERE, 'analyze.py'), path.join(OUT, 'manifest.json')], {stdio: 'inherit'})
const metrics = JSON.parse(fs.readFileSync(path.join(OUT, 'metrics.json')))

function ffmpeg(out, key, argv) {
  const stamp = out + '.key'
  if (fs.existsSync(out) && fs.existsSync(stamp) && fs.readFileSync(stamp, 'utf8') === key) return
  execFileSync('ffmpeg', ['-y', '-v', 'error', ...argv, out], {stdio: 'inherit'})
  fs.writeFileSync(stamp, key)
}
const filmStat = fs.statSync(FILM)
const filmKey = `${filmStat.size}:${filmStat.mtimeMs}`
for (const v of variants) {
  v.clip = `media/${String(v.index).padStart(2, '0')}-${v.name}-opening.mp4`
  ffmpeg(path.join(OUT, v.clip), sha(v.hash, filmKey, 'clip6'), ['-i', FILM, '-i', path.join(OUT, v.wav),
    '-map', '0:v:0', '-map', '1:a:0', '-t', '6', '-c:v', 'copy', '-af', 'afade=t=out:st=5.94:d=0.06',
    '-c:a', 'aac', '-b:a', '192k', '-movflags', '+faststart'])
}
const pick = variants.find(v => v.name === PICK)
const full = `media/Serenity-Cinema-48-${PICK}.mp4`
ffmpeg(path.join(OUT, full), sha(pick.hash, filmKey, 'full'), ['-i', FILM, '-i', path.join(OUT, pick.wav),
  '-map', '0:v:0', '-map', '1:a:0', '-c:v', 'copy', '-c:a', 'aac', '-b:a', '192k', '-movflags', '+faststart'])

// 4. The page.
const esc = s => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;')
const num = (x, d = 1) => x === null || x === undefined ? '–' : Number(x).toFixed(d)
const doot = metrics.doot
let lastFamily = null
const bandTable = b => `<table><tr><th>band</th><th>chamber gap dBFS</th><th>chamber hit dBFS</th><th>share of chamber &lt;400 Hz at hit</th><th>mix hit peak</th><th>film launch peak</th></tr>
  ${['20-60', '60-120', '120-400'].map(k => `<tr><td>${k} Hz</td><td>${num(b.chamber_gap[k])}</td><td>${num(b.chamber_hit[k])}</td><td>${num(b.hit_share_percent[k], 0)}%</td><td>${num(b.mix_hit_peak[k])}</td><td>${num(b.launch_peak[k])}</td></tr>`).join('')}
  <tr><td>laptop (&gt;150 Hz)</td><td colspan="5">chamber build gap→hit ${num(b.laptop_build_lu)} LU (full band ${num(b.full_build_lu)} LU); the hit loses ${num(b.laptop_hit_loss_db)} dB above 150 Hz</td></tr></table>`
const rows = variants.map(v => {
  const m = metrics.variants[v.name], pick = PICKS.includes(v.name)
  const heading = ROUND >= 2 && v.family !== lastFamily ? `<h3 class="family">${esc(v.name === 'original' ? 'reference' : v.family)}</h3>` : ''
  lastFamily = v.family
  return `${heading}<section${pick ? ' class="pick"' : ''}>
  <h2>${v.index} · ${esc(v.name)}${pick ? ' <span>pick</span>' : ''}</h2>
  <p>${esc(v.line)}</p>
  <video src="${v.clip}" controls playsinline preload="metadata"></video>
  <table><tr><th>LUFS 0–5 s</th><th>true peak</th><th>tonal fraction</th><th>pitch salience</th><th>onset ACF peak</th><th>L/R corr</th><th>clicks</th><th>chamber: gap → landing</th><th>escape fold notch</th></tr>
  <tr><td>${num(m.lufs_0_5)}</td><td>${num(m.tp_film_dbtp)} dBTP</td><td>${num(m.tonal_fraction_chamber, 2)}</td><td>${num(m.salience_chamber, 2)}</td>
  <td>${num(m.acf_peak, 2)} at ${num(m.acf_lag_s, 2)} s</td><td>${num(m.corr_0_5, 2)}</td><td>${m.clicks_0_6}</td><td>${num(m.chamber_shape.gap_median_lufs)} → ${num(m.chamber_shape.landing_peak_lufs)} LUFS at ${num(m.chamber_shape.landing_peak_t)} s</td><td>${num(m.escape_notch_db)} dB</td></tr></table>
  ${m.bands ? bandTable(m.bands) : ''}
  <img src="${m.spectrogram}" alt="Spectrogram of the first six seconds, ${esc(v.name)}" loading="lazy">
  <p class="files"><a href="${v.wav}">full mix WAV</a> · <a href="${v.chamber}">chamber stem WAV</a></p>
</section>`
}).join('\n')
const intro = ROUND === 1 ? `<h1>Serenity opening: five firefly sound engines</h1>
<p class="note">Each clip is the film's first six seconds with the picture copied from the film and only the chamber stem changed. Every engine is driven by the same recorded swarm replay (flashes, the waves of ignition, strikes on the glass, positions, heat). The throat, iris and jump are unchanged. Each chamber stem is scaled so the first five seconds have the original's integrated loudness (${num(target, 1)} LUFS). The ear is the judge: these numbers only rule out faults and measure tonality and regularity.</p>
<p class="note"><b>The "doot".</b> ${esc(doot.summary)}</p>
<img src="media/doot.webp" alt="The shipped strike voice alone and the film mix, 0–6 s">` : `<h1>Serenity opening, round 2: the gas column and the quartz shell</h1>
<p class="note">Variants of the two engines the owner liked, and the two coupled as one vessel. Each clip is the film's first six seconds with only the chamber stem changed; the throat, iris and jump are the film's own. All variants are one model (<code>engines/vessel.js</code>) with different physical parameters, driven only by the swarm replay. Each is scaled so 0–5 s has the original's integrated loudness (${num(target, 1)} LUFS). Every round-2 variant also carries the shipped ember spray, without its pitched chirp, at its shipped level: that refills the escape cue's mono fold-down. "Gap" is the chamber's median momentary loudness from 2.0 to 3.6 s, when no ember flashes; "landing" is its peak after the 3.95 s wave. The ear is the judge.</p>
<p class="note">Picks: ${PICKS.map(esc).join(', ')}. Full 18 s film with ${esc(PICK)}: <a href="${full}">${full}</a></p>`
const intro3 = `<h1>Serenity opening, round 3: the quartz ring over a roar and a bass hit</h1>
<p class="note">Three low layers alone, then the three quartz rings the owner liked over the best low layer as one coupled vessel (the roar buffets the glass, the strikes ring it), then two balances. Picture copied from the film; only the chamber stem changes. 0–5 s is matched to the original's loudness plus 0.8 LU (the allowance is 1 LU): ${num(target, 1)} LUFS. Bands are RMS levels of the chamber stem: gap is 2.0–3.6 s, hit is 3.9–4.7 s. "Laptop" is the chamber stem high-passed at 150 Hz. The launch row is the film's own jump at 13.0–14.3 s (unchanged), peak 100 ms level per band, against this variant's opening hit. The ear is the judge.</p>
<p class="note">Picks: ${PICKS.map(esc).join(', ')}. Full 18 s film (opening and launch) with ${esc(PICK)}: <a href="${full}">${full}</a></p>`
const html = `<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Serenity opening: firefly sound engines${ROUND > 1 ? ', round ' + ROUND : ''}</title>
<style>
body{margin:0;background:#0d0f12;color:#d9dde3;font:15px/1.5 -apple-system,system-ui,sans-serif}
main{max-width:1100px;margin:0 auto;padding:24px}
h1{font-size:22px;margin:0 0 8px}h2{font-size:18px;margin:0 0 4px}h2 span{font-size:12px;background:#e0a040;color:#000;padding:2px 6px;border-radius:3px;vertical-align:middle}
section{border-top:1px solid #2a2f37;padding:20px 0}section.pick{border-top:2px solid #e0a040}
video,img{width:100%;display:block;background:#000;margin:8px 0}
table{border-collapse:collapse;font-size:13px;width:100%}th,td{text-align:left;padding:3px 8px 3px 0;border-bottom:1px solid #222}th{color:#8a93a0;font-weight:500}
h3.family{font-size:14px;text-transform:uppercase;letter-spacing:.08em;color:#e0a040;margin:28px 0 0}
a{color:#7fb3ff}.files{font-size:13px;color:#8a93a0}.note{color:#aab2bd;max-width:820px}
</style></head><body><main>
${ROUND === 3 ? intro3 : intro}
${ROUND === 1 ? `<p class="note">Full 18 s film with the pick (${esc(PICK)}): <a href="${full}">${full}</a></p>` : ''}
${rows}
</main></body></html>
`
fs.writeFileSync(path.join(OUT, 'index.html'), html)
console.log(`wrote ${path.join(OUT, 'index.html')}`)
