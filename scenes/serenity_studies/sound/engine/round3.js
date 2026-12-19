#!/usr/bin/env node
// Round 3 (19 Dec 2026), on the CPU from stems already on disk (the disk is too full for the GPU queue): the pairings (roar 0 with
// roar 1 at -9, -6, -3 dB, with the jet, under bright), the three doors of design_docs/trapped_ring.md previewed on the -6 pairing,
// and the scores of the note's prediction table. Writes roar/r3/*.wav32f (the stems with page rows), roar/doors.json and doors.md.
//   node round3.js            stems and scores
// The preview (the note's method): the shell stem above 250 Hz stands for the six glass places, each roar-alone stem above 150 Hz for
// its gas-borne part, everything below those corners is untouched (the hull). A door is gain g(t) and two low-pass poles at fc(t) on the
// gas-borne parts, from the film's camera (x beyond the lip, theta off the axis); the conducted remnant (the shell's gas-borne part
// through two poles at 400 Hz) comes in at -14 dB times (1 - g).
const fs = require('node:fs'), path = require('node:path'), os = require('node:os')
const HERE = __dirname, ROOT = path.join(HERE, '../../../..')
const OUT = path.join(os.homedir(), 'git/loft/out/audio-engine'), ROAR = path.join(OUT, 'roar'), R3 = path.join(ROAR, 'r3')
fs.mkdirSync(R3, {recursive: true})
const RATE = 48000, SIX = 6 * RATE, LIP = -2.199
const lens = require(path.join(ROOT, 'scenes/orbital_burn/preview.js'))

// ---- wav ----
function readWav(file) {
  const b = fs.readFileSync(file)
  let at = 12
  while (b.toString('latin1', at, at + 4) !== 'data') at += 8 + b.readUInt32LE(at + 4)
  const len = b.length - at - 8, all = new Float32Array(b.buffer.slice(b.byteOffset + at + 8, b.byteOffset + at + 8 + (len & ~7))), n = all.length >> 1
  const L = new Float32Array(n), R = new Float32Array(n)
  for (let i = 0; i < n; i++) { L[i] = all[2 * i]; R[i] = all[2 * i + 1] }
  return {L, R}
}
function writeWav(file, s) { // float32 stereo, 48 kHz
  const n = s.L.length, d = Buffer.alloc(44 + n * 8)
  d.write('RIFF', 0); d.writeUInt32LE(d.length - 8, 4); d.write('WAVEfmt ', 8); d.writeUInt32LE(16, 16); d.writeUInt16LE(3, 20); d.writeUInt16LE(2, 22)
  d.writeUInt32LE(RATE, 24); d.writeUInt32LE(RATE * 8, 28); d.writeUInt16LE(8, 32); d.writeUInt16LE(32, 34); d.write('data', 36); d.writeUInt32LE(n * 8, 40)
  for (let i = 0; i < n; i++) { d.writeFloatLE(s.L[i], 44 + 8 * i); d.writeFloatLE(s.R[i], 48 + 8 * i) }
  fs.writeFileSync(file, d)
}
const stem = f => readWav(path.join(ROAR, f + '.wav32f'))
const each = (a, f) => ({L: f(a.L), R: f(a.R)})
const sum = (...parts) => ({L: parts.reduce((x, p) => { for (let i = 0; i < x.length; i++) x[i] += p.L[i]; return x }, new Float32Array(parts[0].L.length)),
  R: parts.reduce((x, p) => { for (let i = 0; i < x.length; i++) x[i] += p.R[i]; return x }, new Float32Array(parts[0].R.length))})
const scale = (a, g) => each(a, x => x.map(v => v * g))
const sub = (a, b) => ({L: a.L.map((v, i) => v - b.L[i]), R: a.R.map((v, i) => v - b.R[i])})
const dB = g => 10 ** (g / 20)

// ---- filters ----
function lowpass2(x, hz) { // two one-pole low-passes at hz
  const a = 1 - Math.exp(-2 * Math.PI * hz / RATE), y = new Float32Array(x.length)
  let p = 0, q = 0
  for (let i = 0; i < x.length; i++) { p += a * (x[i] - p); q += a * (p - q); y[i] = q }
  return y
}
function lowpassVar(x, fc) { // the gate's two poles at fc[i]; fc >= 20 kHz leaves the top alone, the memory following the signal
  const y = new Float32Array(x.length)
  let p = 0, q = 0
  for (let i = 0; i < x.length; i++) {
    if (fc[i] >= 20000) { p = q = x[i]; y[i] = x[i]; continue }
    const a = 1 - Math.exp(-2 * Math.PI * fc[i] / RATE)
    p += a * (x[i] - p); q += a * (p - q); y[i] = q
  }
  return y
}
function fft(re, im, inverse = false) {
  const n = re.length
  for (let i = 1, j = 0; i < n; i++) { let bit = n >> 1; for (; j & bit; bit >>= 1) j ^= bit; j ^= bit; if (i < j) { [re[i], re[j]] = [re[j], re[i]]; [im[i], im[j]] = [im[j], im[i]] } }
  for (let len = 2; len <= n; len <<= 1) {
    const a = (inverse ? 2 : -2) * Math.PI / len, wr = Math.cos(a), wi = Math.sin(a)
    for (let i = 0; i < n; i += len) { let cr = 1, ci = 0
      for (let k = 0; k < len / 2; k++) { const u = i + k, v = i + k + len / 2, xr = re[v] * cr - im[v] * ci, xi = re[v] * ci + im[v] * cr
        re[v] = re[u] - xr; im[v] = im[u] - xi; re[u] += xr; im[u] += xi; const t = cr * wr - ci * wi; ci = cr * wi + ci * wr; cr = t } }
  }
  if (inverse) for (let i = 0; i < n; i++) { re[i] /= n; im[i] /= n }
}
const pow2 = n => { let s = 1; while (s < n) s <<= 1; return s }
function bandpass(x, lo, hi) {
  const size = pow2(x.length), re = new Float64Array(size), im = new Float64Array(size)
  re.set(x); fft(re, im)
  for (let k = 0; k <= size / 2; k++) { const f = k * RATE / size; if (f < lo || f > hi) { re[k] = 0; im[k] = 0; if (k > 0) { re[size - k] = 0; im[size - k] = 0 } } }
  fft(re, im, true)
  return Float32Array.from(re.subarray(0, x.length))
}
function bandMs(x, from, to, lo, hi) { // mean square in [lo, hi] over x[from, to), Hann
  const n = to - from, size = pow2(n), re = new Float64Array(size), im = new Float64Array(size)
  let ws = 0
  for (let i = 0; i < n; i++) { const w = 0.5 - 0.5 * Math.cos(2 * Math.PI * (i + 0.5) / n); re[i] = x[from + i] * w; ws += w * w }
  fft(re, im)
  let e = 0
  for (let k = Math.max(1, Math.ceil(lo * size / RATE)); k <= Math.min(size / 2, Math.floor(hi * size / RATE)); k++) e += 2 * (re[k] ** 2 + im[k] ** 2) / (size * ws)
  return e
}
const db10 = x => 10 * Math.log10(Math.max(x, 1e-20))
const mono = s => s.L.map((v, i) => (v + s.R[i]) / 2)

// ---- the camera: x beyond the lip and theta off the axis, per sample, smoothed at 60 Hz ----
const ticks = 14 * 96, xk = new Float64Array(ticks + 1), rk = new Float64Array(ticks + 1)
for (let k = 0; k <= ticks; k++) { const {eye} = lens(k / 96, 1200, 520, {}); xk[k] = Math.max(0, LIP - eye[2]); rk[k] = Math.hypot(eye[0], eye[1]) }
function track(n) {
  const x = new Float64Array(n), th = new Float64Array(n), a = 1 - Math.exp(-2 * Math.PI * 60 / RATE)
  let sx = xk[0], sr = rk[0]
  for (let i = 0; i < n; i++) {
    const f = i / RATE * 96, k = Math.min(ticks - 1, Math.floor(f)), u = f - k
    sx += a * (xk[k] * (1 - u) + xk[k + 1] * u - sx); sr += a * (rk[k] * (1 - u) + rk[k + 1] * u - sr)
    x[i] = sx; th[i] = Math.atan2(sr, Math.max(sx, 1e-6))
  }
  return {x, th}
}
const ss = (a, b, x) => { const t = Math.min(1, Math.max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t) }
const DOORS = {
  soft: (x) => ({g: 1 - ss(0.10, 0.90, x), fc: 6000 + (1500 - 6000) * ss(0.10, 0.90, x)}),
  firm: (x) => ({g: 1 - ss(0.10, 0.18, x), fc: 6000 + (800 - 6000) * ss(0.10, 0.18, x)}),
  aperture: (x, th) => ({g: 1 - x / Math.sqrt(x * x + 0.178 * 0.178), fc: Math.min(40000, 582 / (2 * Math.PI * 0.089 * Math.max(Math.sin(th), 1e-4)))}),
}
function door(name, n) {
  const {x, th} = track(n), g = new Float32Array(n), fc = new Float32Array(n)
  for (let i = 0; i < n; i++) { const d = DOORS[name](x[i], th[i]); g[i] = d.g; fc[i] = d.fc }
  return {g, fc}
}
// a chamber stem (shell + roars) through a door: the shell's gas part and the roars' above 150 Hz pass it; the conducted remnant comes in
function through(shell, roars, d) {
  const out = {}
  for (const ch of ['L', 'R']) {
    const sLow = lowpass2(shell[ch], 250), ring = shell[ch].map((v, i) => v - sLow[i])
    const rLow = lowpass2(roars[ch], 150), rHi = roars[ch].map((v, i) => v - rLow[i])
    const ringOut = lowpassVar(ring, d.fc), rHiOut = lowpassVar(rHi, d.fc), rem = lowpass2(ring, 400)
    out[ch] = new Float32Array(shell[ch].length)
    for (let i = 0; i < out[ch].length; i++) out[ch][i] = sLow[i] + rLow[i] + d.g[i] * (ringOut[i] + rHiOut[i]) + dB(-14) * (1 - d.g[i]) * rem[i]
  }
  return out
}

// ---- scores ----
function roarBands(roars) { // the roar pair alone: shares in the four bands over 0-6 s, laptop keeps
  const m = mono(roars), b = [[20, 60], [60, 120], [120, 400], [400, RATE / 2]].map(([lo, hi]) => bandMs(m, 0, SIX, lo, hi)), t = b.reduce((x, y) => x + y, 0)
  return {share_pct: b.map(v => +(100 * v / t).toFixed(1)), laptop_keeps_db: +db10(bandMs(m, 0, SIX, 150, RATE / 2) / bandMs(m, 0, SIX, 1, RATE / 2)).toFixed(1)}
}
function ringLevels(chamber, shell) { // ring band 250 Hz to 8 kHz of the shell's part of the stem (the stem minus the roars), against 3 to 4 s
  const band = bandpass(mono(shell), 250, 8000), ms = (a, c) => { let e = 0; for (let i = a; i < c; i++) e += band[i] * band[i]; return e / (c - a) }
  const ref = ms(3 * RATE, 4 * RATE), out = {}
  for (const t of [5.0, 5.5, 6.0, 7.0]) out[t.toFixed(1) + ' s'] = +db10(ms(Math.round((t - 0.25) * RATE), Math.round((t + 0.25) * RATE)) / ref).toFixed(1)
  return out
}
function clicks(m, near = 4.5) { // curvature outliers beyond 6 sigma of the local 20 ms rms, within 20 ms of `near`
  const a = Math.round((near - 0.02) * RATE), b = Math.round((near + 0.02) * RATE), d2 = i => m[i + 1] - 2 * m[i] + m[i - 1]
  let n = 0
  for (let i = a; i < b; i++) {
    let e = 0
    for (let j = i - 480; j <= i + 480; j++) e += d2(j) ** 2
    if (Math.abs(d2(i)) > 6 * Math.sqrt(e / 961)) n++
  }
  return n
}
const below120 = m => +db10(bandMs(m, 5 * RATE, 7 * RATE, 1, 120)).toFixed(2)

// ---- build ----
const shellC = stem('shell-crystal'), shellB = stem('shell-bright'), r0 = stem('alone-r0'), r1 = stem('alone-r1'), jet = stem('r1/alone-r3')
const n = shellC.L.length
const pair = g => sum(r0, scale(r1, dB(g)))
const stems = {
  'pair-control': {shell: shellC, roars: r0},
  'pair-m9': {shell: shellC, roars: pair(-9)}, 'pair-m6': {shell: shellC, roars: pair(-6)}, 'pair-m3': {shell: shellC, roars: pair(-3)},
  'pair-jet': {shell: shellC, roars: sum(pair(-6), scale(jet, dB(-12)))},
  'pair-bright': {shell: shellB, roars: pair(-6)},
}
const result = {definitions: {
  preview: 'CPU preview, not the engine: the shell stem above 250 Hz stands for the six glass places, each roar-alone stem above 150 Hz for its gas-borne part (design_docs/trapped_ring.md); the remnant is the shell above 250 Hz through two poles at 400 Hz at -14 dB times (1 - g). The jet is r1/alone-r3 (roar 3 is unchanged from revision 1, bit-identical) at -12 dB.',
  ring_level: 'ring band 250 Hz to 8 kHz of the stem minus the roars, rms in 0.5 s around t, in dB against its rms over 3 to 4 s',
  below_120: 'energy 1 to 120 Hz of the whole chamber stem in 5 to 7 s, dB; a door must change it by under 1 dB',
  clicks: 'curvature outliers (6 sigma of the local 20 ms rms) within 20 ms of 4.5 s of the whole chamber stem'}, pairings: {}, doors: {}}
for (const [name, p] of Object.entries(stems)) {
  const chamber = sum(p.shell, p.roars)
  writeWav(path.join(R3, name + '.wav32f'), chamber)
  result.pairings[name] = {roar: roarBands(p.roars), ring: ringLevels(chamber, p.shell)}
}
const base = {crystal: stems['pair-m6'], bright: stems['pair-bright']}
for (const [shellName, p] of Object.entries(base)) {
  const open = sum(p.shell, p.roars), mOpen = mono(open), today = {ring: ringLevels(open, p.shell), below_120_db: below120(mOpen), clicks_near_4p5: clicks(mOpen)}
  result.doors[shellName] = {today}
  for (const name of Object.keys(DOORS)) {
    const d = door(name, n), out = through(p.shell, p.roars, d), m = mono(out)
    // the shell's part of the output: the output minus what the roars alone make through the same door
    const roarsOut = through({L: new Float32Array(n), R: new Float32Array(n)}, p.roars, d), shellPart = sub(out, roarsOut)
    const at = t => { const i = Math.round(t * RATE); return {g_db: +db10(d.g[i] ** 2).toFixed(1), fc_hz: Math.round(d.fc[i])} }
    // when the door closes: gain below -3 dB and below -20 dB
    let t3 = null, t20 = null
    for (let i = Math.round(3 * RATE); i < n; i++) { if (t3 === null && d.g[i] < 0.708) t3 = +(i / RATE).toFixed(2); if (t20 === null && d.g[i] < 0.1) { t20 = +(i / RATE).toFixed(2); break } }
    const drop = Object.fromEntries(['5.0 s', '5.5 s', '6.0 s', '7.0 s'].map(k => [k, +(ringLevels(out, shellPart)[k] - today.ring[k]).toFixed(1)]))
    result.doors[shellName][name] = {ring: ringLevels(out, shellPart), ring_drop_vs_today: drop, below_120_db: below120(m), below_120_change_db: +(below120(m) - today.below_120_db).toFixed(2),
      clicks_near_4p5: clicks(m), clicks_open: today.clicks_near_4p5, door_at: {'5.0': at(5.0), '5.5': at(5.5), '6.0': at(6.0), '7.0': at(7.0)}, gain_below_minus3_db_at_s: t3, gain_below_minus20_db_at_s: t20}
    writeWav(path.join(R3, (shellName === 'crystal' ? 'door-' : `door-${shellName}-`) + name + '.wav32f'), out)
  }
}
// verdicts against the note's table
const PRED = {today: {'5.0 s': [-3, 3], '5.5 s': [-4, 4], '6.0 s': [-6, 6], '7.0 s': [-8, 8]},
  soft: {'5.0 s': [-4, -1], '5.5 s': [-14, -8], '6.0 s': [-99, -20], '7.0 s': [-30, -22]},
  firm: {'5.0 s': [-99, -25], '5.5 s': 'remnant', '6.0 s': 'remnant', '7.0 s': 'remnant'},
  aperture: {'5.0 s': [-13, -9], '5.5 s': [-25, -19], '6.0 s': [-99, -28], '7.0 s': 'remnant'}}
const cells = []
for (const shellName of Object.keys(result.doors)) for (const door of ['today', 'soft', 'firm', 'aperture']) {
  const r = result.doors[shellName][door]
  for (const t of ['5.0 s', '5.5 s', '6.0 s', '7.0 s']) {
    const p = PRED[door][t], v = r.ring[t]
    // "remnant only" = under -20 dB (the remnant is -14 dB x (1 - g) of a band-limited slice)
    const ok = p === 'remnant' ? v <= -20 : v >= p[0] && v <= p[1]
    cells.push({shell: shellName, door, at: t, predicted: p === 'remnant' ? 'remnant only (at or below -20 dB)' : `${p[0] <= -99 ? 'at or below ' + p[1] : p[0] + ' to ' + p[1]} dB`, measured: `${v} dB`, verdict: ok ? 'hit' : 'miss'})
  }
  if (door !== 'today') {
    cells.push({shell: shellName, door, at: '5-7 s', predicted: 'energy below 120 Hz changes under 1 dB', measured: `${r.below_120_change_db} dB`, verdict: Math.abs(r.below_120_change_db) < 1 ? 'hit' : 'miss'})
    cells.push({shell: shellName, door, at: '4.5 s', predicted: 'no click the open stem lacks', measured: `${r.clicks_near_4p5} outliers (open ${r.clicks_open})`, verdict: r.clicks_near_4p5 <= r.clicks_open ? 'hit' : 'miss'})
  }
}
result.cells = cells
fs.writeFileSync(path.join(ROAR, 'doors.json'), JSON.stringify(result, null, 2))
const md = ['# The doors, CPU preview (19 Dec 2026)\n', result.definitions.preview + '\n', '## Pairings (roar pair alone, 0 to 6 s)\n', '| stem | shares 20-60 / 60-120 / 120-400 / above 400 % | laptop keeps |', '|---|---|---|']
for (const [k, v] of Object.entries(result.pairings)) md.push(`| ${k} | ${v.roar.share_pct.join(' / ')} | ${v.roar.laptop_keeps_db} dB |`)
md.push('\n## Doors: the note\'s predictions\n', `${cells.filter(c => c.verdict === 'hit').length} hits of ${cells.length}.\n`, '| shell | door | at | predicted | measured | |', '|---|---|---|---|---|---|')
for (const c of cells) md.push(`| ${c.shell} | ${c.door} | ${c.at} | ${c.predicted} | ${c.measured} | ${c.verdict} |`)
md.push('\n## When each door closes (gain of the gas-borne places)\n', '| door | below -3 dB at | below -20 dB at | at 5.0 s | at 5.5 s | at 6.0 s |', '|---|---|---|---|---|---|')
for (const door of ['soft', 'firm', 'aperture']) { const r = result.doors.crystal[door]; md.push(`| ${door} | ${r.gain_below_minus3_db_at_s} s | ${r.gain_below_minus20_db_at_s} s | ${r.door_at['5.0'].g_db} dB, ${r.door_at['5.0'].fc_hz} Hz | ${r.door_at['5.5'].g_db} dB, ${r.door_at['5.5'].fc_hz} Hz | ${r.door_at['6.0'].g_db} dB, ${r.door_at['6.0'].fc_hz} Hz |`) }
fs.writeFileSync(path.join(ROAR, 'doors.md'), md.join('\n') + '\n')
console.log(md.slice(0, 12).join('\n'))
