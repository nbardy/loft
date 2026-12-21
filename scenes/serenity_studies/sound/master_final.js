#!/usr/bin/env node
// Master the final no-doop Serenity film audio mixes (pure CPU, 0 GPU needed).
// Pairs the owner-locked Alien R3 "2. Hand-over" opening engine on the crystal
// shell with the trapped-bulb doors (aperture vs firm) and strictly dogs = false
// (no FM-chirp dog latches at 5.96-7.00 s or 9.87-10.54 s).
// Also produces a gently smoothed horn-return aperture variant that tames the
// horn's 5.5-7.5 s duck-release swell / upper-harmonic wobble.
//
// Usage:
//   node scenes/serenity_studies/sound/master_final.js [--out DIR] [--cut]
const fs = require('node:fs'), path = require('node:path'), crypto = require('node:crypto')
const {execFileSync} = require('node:child_process')

const HERE = __dirname
const ROOT = path.resolve(HERE, '../../..')
const PRIMARY = path.resolve(execFileSync('git', ['rev-parse', '--git-common-dir'], {cwd: HERE}).toString().trim(), '..')
const film = require(path.join(HERE, 'film.js'))
const lens = require(path.join(ROOT, 'scenes/orbital_burn/preview.js'))
const {RATE, LENGTH} = film

const FIVE = 5 * RATE
const LIP = -2.199
const HUSH = Math.round(12.76 * RATE)

const args = {}
for (let i = 2; i < process.argv.length; i++) {
  const a = process.argv[i]
  if (a.startsWith('--')) args[a.slice(2)] = process.argv[i + 1] && !process.argv[i + 1].startsWith('--') ? process.argv[++i] : true
}

const OUT = path.resolve(args.out || path.join(PRIMARY, 'out/serenity-studies/helium-swarm/audio-mix'))
const ALIEN_DIR = path.join(PRIMARY, 'out/audio-engine/alien')
const STEMS_DIR = path.join(ALIEN_DIR, 'stems')
const REPLAY = path.join(PRIMARY, 'out/fitted-loft/replay.json')
const SCORE = path.join(PRIMARY, 'out/fitted-loft/score.wav')
fs.mkdirSync(OUT, {recursive: true})

const sha = buf => crypto.createHash('sha256').update(buf).digest('hex')
const db = x => 20 * Math.log10(Math.max(x, 1e-12))
const ss = (a, b, x) => { const t = Math.min(1, Math.max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t) }

function readWav32f(file, padLen = LENGTH) {
  const b = fs.readFileSync(file)
  let at = 12
  while (b.toString('latin1', at, at + 4) !== 'data') at += 8 + b.readUInt32LE(at + 4)
  const n = Math.min(padLen, (b.length - at - 8) >> 3)
  const L = new Float32Array(padLen), R = new Float32Array(padLen)
  for (let i = 0; i < n; i++) {
    L[i] = b.readFloatLE(at + 8 + 8 * i)
    R[i] = b.readFloatLE(at + 12 + 8 * i)
  }
  return {L, R}
}

function wav16Buffer(L, R) {
  const count = L.length, data = Buffer.alloc(44 + count * 4)
  data.write('RIFF', 0); data.writeUInt32LE(data.length - 8, 4); data.write('WAVEfmt ', 8)
  data.writeUInt32LE(16, 16); data.writeUInt16LE(1, 20); data.writeUInt16LE(2, 22)
  data.writeUInt32LE(RATE, 24); data.writeUInt32LE(RATE * 4, 28); data.writeUInt16LE(4, 32)
  data.writeUInt16LE(16, 34); data.write('data', 36); data.writeUInt32LE(count * 4, 40)
  const q = x => Math.max(-32768, Math.min(32767, Math.round(x * 32767)))
  for (let i = 0; i < count; i++) {
    data.writeInt16LE(q(L[i]), 44 + 4 * i)
    data.writeInt16LE(q(R[i]), 46 + 4 * i)
  }
  return data
}

function writeWav32f(file, L, R) {
  const n = L.length, d = Buffer.alloc(44 + n * 8)
  d.write('RIFF', 0); d.writeUInt32LE(d.length - 8, 4); d.write('WAVEfmt ', 8)
  d.writeUInt32LE(16, 16); d.writeUInt16LE(3, 20); d.writeUInt16LE(2, 22)
  d.writeUInt32LE(RATE, 24); d.writeUInt32LE(RATE * 8, 28); d.writeUInt16LE(8, 32)
  d.writeUInt16LE(32, 34); d.write('data', 36); d.writeUInt32LE(n * 8, 40)
  for (let i = 0; i < n; i++) {
    d.writeFloatLE(L[i], 44 + 8 * i)
    d.writeFloatLE(R[i], 48 + 8 * i)
  }
  fs.writeFileSync(file, d)
}

// ITU-R BS.1770-4 gated integrated loudness, stereo 48 kHz.
function lufs(L, R, from = 0, to = L.length) {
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

// Filters matching scenes/serenity_studies/sound/engine/round3.js verbatim.
function lowpass2(x, hz) {
  const a = 1 - Math.exp(-2 * Math.PI * hz / RATE), y = new Float32Array(x.length)
  let p = 0, q = 0
  for (let i = 0; i < x.length; i++) { p += a * (x[i] - p); q += a * (p - q); y[i] = q }
  return y
}
function lowpassVar(x, fc) {
  const y = new Float32Array(x.length)
  let p = 0, q = 0
  for (let i = 0; i < x.length; i++) {
    if (fc[i] >= 20000) { p = q = x[i]; y[i] = x[i]; continue }
    const a = 1 - Math.exp(-2 * Math.PI * fc[i] / RATE)
    p += a * (x[i] - p); q += a * (p - q); y[i] = q
  }
  return y
}

// Camera track: distance x beyond nozzle lip (z = -2.199 m) and off-axis angle theta,
// smoothed at 60 Hz exactly as round3.js.
function cameraTrack(n) {
  const ticks = 14 * 96, xk = new Float64Array(ticks + 1), rk = new Float64Array(ticks + 1)
  for (let k = 0; k <= ticks; k++) {
    const {eye} = lens(k / 96, 1200, 520, {})
    xk[k] = Math.max(0, LIP - eye[2])
    rk[k] = Math.hypot(eye[0], eye[1])
  }
  const x = new Float64Array(n), th = new Float64Array(n)
  const a = 1 - Math.exp(-2 * Math.PI * 60 / RATE)
  let sx = xk[0], sr = rk[0]
  for (let i = 0; i < n; i++) {
    const f = Math.min(ticks - 1e-6, i / RATE * 96)
    const k = Math.min(ticks - 1, Math.floor(f)), u = f - k
    sx += a * (xk[k] * (1 - u) + xk[k + 1] * u - sx)
    sr += a * (rk[k] * (1 - u) + rk[k + 1] * u - sr)
    x[i] = sx
    th[i] = Math.atan2(sr, Math.max(sx, 1e-6))
  }
  return {x, th}
}

const DOORS = {
  firm: (x) => ({g: 1 - ss(0.10, 0.18, x), fc: 6000 + (800 - 6000) * ss(0.10, 0.18, x)}),
  aperture: (x, th) => ({g: 1 - x / Math.sqrt(x * x + 0.178 * 0.178), fc: Math.min(40000, 582 / (2 * Math.PI * 0.089 * Math.max(Math.sin(th), 1e-4)))}),
}

function buildDoor(name, n, cam) {
  const g = new Float32Array(n), fc = new Float32Array(n)
  for (let i = 0; i < n; i++) {
    const d = DOORS[name](cam.x[i], cam.th[i])
    g[i] = d.g
    fc[i] = d.fc
  }
  return {g, fc}
}

// Physical trapped-bulb door (design_docs/trapped_ring.md):
// shell >250 Hz and engine >150 Hz pass (g, fc); sub-250 Hz shell and sub-150 Hz engine
// diffract freely past the 0.178 m lip; conducted glass remnant (two poles at 400 Hz)
// fades in at -14 dB * (1 - g).
function applyDoor(shell, engine, door) {
  const n = shell.L.length, remGain = 10 ** (-14 / 20)
  const out = {L: new Float32Array(n), R: new Float32Array(n)}
  for (const ch of ['L', 'R']) {
    const sLow = lowpass2(shell[ch], 250)
    const ring = new Float32Array(n)
    for (let i = 0; i < n; i++) ring[i] = shell[ch][i] - sLow[i]
    const eLow = lowpass2(engine[ch], 150)
    const eHi = new Float32Array(n)
    for (let i = 0; i < n; i++) eHi[i] = engine[ch][i] - eLow[i]
    const ringOut = lowpassVar(ring, door.fc)
    const eHiOut = lowpassVar(eHi, door.fc)
    const rem = lowpass2(ring, 400)
    for (let i = 0; i < n; i++) {
      out[ch][i] = sLow[i] + eLow[i] + door.g[i] * (ringOut[i] + eHiOut[i]) + remGain * (1 - door.g[i]) * rem[i]
    }
  }
  return out
}

// Gentle smooth tame strictly for the horn-duck-crystal stem across the 5.2-7.5 s
// duck-release window:
//  - Smooths the 5.4-7.2 s +9.8 dB surge down by up to -2.5 dB so it stays warm
//    and present (no dip/hole) without popping up as a resonant "wooh".
//  - Gently rolls the horn's 2nd/3rd/4th harmonics (101/152/204 Hz) down through a
//    smooth 2-pole cutoff (65% wet at 115 Hz) in the 5.3-7.5 s window while leaving
//    the 48-52 Hz fundamental and all other times / stems completely untouched.
function tameHornWindow(horn) {
  const n = horn.L.length
  const out = {L: new Float32Array(n), R: new Float32Array(n)}
  // Keep phase/continuity clean by blending dry vs gently low-passed horn using w(t).
  for (const ch of ['L', 'R']) {
    const lp = lowpass2(horn[ch], 115)
    for (let i = 0; i < n; i++) {
      const t = i / RATE
      const w = ss(5.05, 5.55, t) * (1 - ss(7.05, 7.65, t))
      // Modest -2.5 dB swell cap in the middle of the duck release + smooth harmonic soften.
      const g = 10 ** ((-2.5 * w) / 20)
      out[ch][i] = g * (horn[ch][i] * (1 - 0.65 * w) + lp[i] * (0.65 * w))
    }
  }
  return out
}

function rmsWindow(L, R, a, b) {
  const i0 = Math.round(a * RATE), i1 = Math.round(b * RATE)
  let e = 0
  for (let i = i0; i < i1; i++) e += L[i] * L[i] + R[i] * R[i]
  return Math.sqrt(e / (2 * (i1 - i0)))
}

function main() {
  // 1. Verify bakeOriginal is still bit-identical to out/fitted-loft/score.wav.
  const replay = JSON.parse(fs.readFileSync(REPLAY, 'utf8'))
  const orig = film.bakeOriginal(replay)
  const origBuf = wav16Buffer(orig.L, orig.R)
  const scoreBuf = fs.readFileSync(SCORE)
  const origExact = origBuf.equals(scoreBuf)
  if (!origExact) throw Error(`bakeOriginal differs from ${SCORE}`)
  console.log(`bakeOriginal bit-identical to ${SCORE}: true`)

  // 2. Render film rest STRICTLY with dogs = false (0 FM-chirp dog latches).
  const scene = film.prepare(replay)
  const restL = new Float32Array(LENGTH), restR = new Float32Array(LENGTH)
  film.renderRest(scene, restL, restR, true, false)
  film.master(restL, restR)

  // Verify zero difference between dogs=true and dogs=false after HUSH (12.76 s).
  const restCheckL = new Float32Array(LENGTH), restCheckR = new Float32Array(LENGTH)
  film.renderRest(scene, restCheckL, restCheckR, true, true)
  film.master(restCheckL, restCheckR)
  let dogDiffPostHush = 0
  for (let i = HUSH; i < LENGTH; i++) {
    dogDiffPostHush = Math.max(dogDiffPostHush, Math.abs(restL[i] - restCheckL[i]), Math.abs(restR[i] - restCheckR[i]))
  }
  console.log(`dogs=false verified: post-hush (12.76-18s) diff = ${dogDiffPostHush.toExponential(2)}`)

  // 3. Load locked Alien R3 "2. Hand-over" crystal stems and mix weights.
  const rows = JSON.parse(fs.readFileSync(path.join(ALIEN_DIR, 'rows.json'), 'utf8'))
  const lv = rows.levels.handover.crystal
  const scale0 = rows.scale
  const targetLufs = rows.target_lufs_0_5
  const beatW = Object.fromEntries(lv.parts)['beat-crystal']

  const hornDuck = readWav32f(path.join(STEMS_DIR, 'horn-duck-crystal.wav32f'))
  const hornSmooth = tameHornWindow(hornDuck)
  const beat = readWav32f(path.join(STEMS_DIR, 'beat-crystal.wav32f'))
  const shell = readWav32f(path.join(STEMS_DIR, 'shell-crystal.wav32f'))
  const hum = readWav32f(path.join(STEMS_DIR, 'hum.wav32f'))

  const sumEngine = horn => {
    const L = new Float32Array(LENGTH), R = new Float32Array(LENGTH)
    for (let i = 0; i < LENGTH; i++) {
      L[i] = lv.level * (horn.L[i] + beatW * beat.L[i]) + lv.bed * hum.L[i]
      R[i] = lv.level * (horn.R[i] + beatW * beat.R[i]) + lv.bed * hum.R[i]
    }
    return {L, R}
  }
  const engineRaw = sumEngine(hornDuck)
  const engineSmooth = sumEngine(hornSmooth)

  const cam = cameraTrack(LENGTH)
  const doorAperture = buildDoor('aperture', LENGTH, cam)
  const doorFirm = buildDoor('firm', LENGTH, cam)

  const specs = [
    {id: 'master-handover-aperture-nodoop', door: 'aperture', horn: 'horn-duck-crystal', raw: applyDoor(shell, engineRaw, doorAperture)},
    {id: 'master-handover-firm-nodoop', door: 'firm', horn: 'horn-duck-crystal', raw: applyDoor(shell, engineRaw, doorFirm)},
    {id: 'master-handover-smooth-aperture-nodoop', door: 'aperture', horn: 'horn-duck-crystal-smooth-5.05-7.65s', raw: applyDoor(shell, engineSmooth, doorAperture)},
  ]

  const report = {
    created_at: new Date().toISOString(),
    opening_voice: 'Alien R3: 2. Hand-over (crystal shell)',
    dogs: false,
    bake_original_bit_identical_to_score_wav: origExact,
    score_sha256: sha(scoreBuf),
    target_lufs_0_5: targetLufs,
    scale0,
    post_hush_dog_diff: dogDiffPostHush,
    variants: {},
  }

  for (const spec of specs) {
    const mL = Float32Array.from(spec.raw.L), mR = Float32Array.from(spec.raw.R)
    film.master(mL, mR)
    const unitL = new Float64Array(FIVE), unitR = new Float64Array(FIVE)
    for (let i = 0; i < FIVE; i++) { unitL[i] = scale0 * mL[i]; unitR[i] = scale0 * mR[i] }
    const G = 10 ** ((targetLufs - lufs(unitL, unitR, 0, FIVE)) / 20)
    const k = scale0 * G

    const outL = new Float64Array(LENGTH), outR = new Float64Array(LENGTH)
    let peak = 0
    for (let i = 0; i < LENGTH; i++) {
      outL[i] = k * mL[i] + (i >= HUSH ? scale0 * restL[i] : 0)
      outR[i] = k * mR[i] + (i >= HUSH ? scale0 * restR[i] : 0)
      peak = Math.max(peak, Math.abs(outL[i]), Math.abs(outR[i]))
    }

    const wavPath = path.join(OUT, spec.id + '.wav')
    const wavBuf = wav16Buffer(outL, outR)
    fs.writeFileSync(wavPath, wavBuf)

    const rms = {}
    for (const [a, b] of [[0, 4], [4, 5], [5, 6], [6, 7], [7, 8], [8, 10], [10, 12.5], [13, 14.3]]) {
      rms[`${a}-${b}s`] = +db(rmsWindow(outL, outR, a, b)).toFixed(2)
    }

    report.variants[spec.id] = {
      wav: wavPath,
      sha256: sha(wavBuf),
      door: spec.door,
      horn_stem: spec.horn,
      gain_db: +db(G).toFixed(3),
      lufs_0_5: +lufs(outL, outR, 0, FIVE).toFixed(3),
      lufs_0_18: +lufs(outL, outR, 0, LENGTH).toFixed(3),
      sample_peak_dbfs: +db(peak).toFixed(3),
      rms_dbfs: rms,
    }
    console.log(`${spec.id}.wav: gain ${db(G).toFixed(2)} dB, 0-5s ${report.variants[spec.id].lufs_0_5.toFixed(2)} LUFS, 0-18s ${report.variants[spec.id].lufs_0_18.toFixed(2)} LUFS, peak ${db(peak).toFixed(2)} dBFS`)

    // Also save raw pre-master 13 s aperture stem to scratch for optional cut preview scoring.
    if (spec.id === 'master-handover-aperture-nodoop' && args.cut) {
      const cutDir = path.join(OUT, 'scratch-cut')
      fs.mkdirSync(cutDir, {recursive: true})
      const chamber13 = path.join(cutDir, 'chamber-handover-aperture.wav32f')
      const n13 = 13 * RATE
      writeWav32f(chamber13, spec.raw.L.subarray(0, n13), spec.raw.R.subarray(0, n13))
    }
  }

  fs.writeFileSync(path.join(OUT, 'metrics-node.json'), JSON.stringify(report, null, 2))
  console.log(`wrote ${path.join(OUT, 'metrics-node.json')}`)
}

main()
