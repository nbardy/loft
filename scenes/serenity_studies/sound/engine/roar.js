#!/usr/bin/env node
// Bakes, level-solves and scores the five roars (roar.loft). Written by the author of the roars (19 Dec 2026), on top of bake.js.
//
//   node roar.js alone R [k=v ...]     bake roar R alone (strikes 0, hit 0, throat_level 0, crystal low gain, rim 0.4, the whole 13 s)
//                                      at roar_k = 1 (or roar_k=K), solve roar_k so its 20 to 400 Hz rms over 0 to 6 s equals roar 0's
//                                      (secant on dB: the system is linear before the throat), keep the stem as roar/alone-NAME.*.
//                                      NAME defaults to rR; `name=NAME` sets it. Writes roar/alone-NAME.json (settings, solved k, scores).
//   node roar.js measure NAME          the scores of an existing roar/NAME.wav32f (and NAME-tap.f32)
//   node roar.js stem NAME [k=v ...]   one bake of the whole cue for listening, taps on; writes roar/NAME.wav32f and roar/NAME.json
//   node roar.js table                 roar/scores.json and roar/scores.md from the six roar/alone-rN.json
//
// Every bake goes through bake.js `run`, which uses agent-build's gpu-share slot (one at a time).
const fs = require('node:fs'), path = require('node:path'), os = require('node:os')
const {spawnSync} = require('node:child_process')

const HERE = __dirname
const OUT = path.join(os.homedir(), 'git/loft/out/audio-engine'), ROAR = path.join(OUT, 'roar'), USE = path.join(OUT, 'use2')
const RATE = 48000, N = 500, LEAD = 140, SIX = 6 * RATE
const LEVELS = JSON.parse(fs.readFileSync(path.join(OUT, 'check/reference.json'))).levels
fs.mkdirSync(ROAR, {recursive: true})

// ---- disk: only what a score or a listener needs stays (the disk is tight for everyone); single files, mine only ----
const drop = (...names) => { for (const n of names) { try { fs.unlinkSync(path.join(ROAR, n)) } catch (e) { /* already gone */ } } }
const dropBake = id => drop(id + '.wav32f', id + '-events.json', id + '-tap.f32')

// ---- baking ----
const ALONE = ['levels', 'low=crystal', 'rim=0.4', 'throat_level=0', 'shell=1', 'strikes=0', 'hit_trim=0']
function bake(name, tokens, why) {
  const r = spawnSync('node', [path.join(HERE, 'bake.js'), 'run', '../roar/' + name, 'roar.loft', ...tokens],
    {cwd: HERE, stdio: 'inherit', env: {...process.env, FRAMES: '1390', TAPS: 'tap', WHY: why}})
  if (r.status !== 0) throw Error(`bake ${name} failed (${r.status})`)
}

// ---- reading ----
function wav(file) {
  const b = fs.readFileSync(file)
  let at = 12
  while (b.toString('latin1', at, at + 4) !== 'data') at += 8 + b.readUInt32LE(at + 4)
  const all = new Float32Array(b.buffer.slice(b.byteOffset + at + 8, b.byteOffset + b.length - ((b.length - at - 8) & 7))), n = all.length >> 1
  const L = new Float32Array(n), R = new Float32Array(n)
  for (let i = 0; i < n; i++) { L[i] = all[2 * i]; R[i] = all[2 * i + 1] }
  return {L, R}
}
function fft(re, im, inverse = false) {
  const n = re.length
  for (let i = 1, j = 0; i < n; i++) {
    let bit = n >> 1
    for (; j & bit; bit >>= 1) j ^= bit
    j ^= bit
    if (i < j) { [re[i], re[j]] = [re[j], re[i]]; [im[i], im[j]] = [im[j], im[i]] }
  }
  for (let len = 2; len <= n; len <<= 1) {
    const a = (inverse ? 2 : -2) * Math.PI / len, wr = Math.cos(a), wi = Math.sin(a)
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
  if (inverse) for (let i = 0; i < n; i++) { re[i] /= n; im[i] /= n }
}
const pow2 = n => { let s = 1; while (s < n) s <<= 1; return s }
// Hann-windowed spectrum of x[from, to). mean square of a band = 2 sum |X|^2 / (size wsum), so a white noise of variance v reads v.
function spec(x, from, to, size = pow2(to - from)) {
  const re = new Float64Array(size), im = new Float64Array(size), n = to - from
  let wsum = 0
  for (let i = 0; i < n; i++) { const w = 0.5 - 0.5 * Math.cos(2 * Math.PI * (i + 0.5) / n); re[i] = x[from + i] * w; wsum += w * w }
  fft(re, im)
  const p = new Float64Array(size / 2 + 1)
  for (let k = 0; k <= size / 2; k++) p[k] = 2 * (re[k] * re[k] + im[k] * im[k]) / (size * wsum)
  return {p, size, hz: RATE / size}
}
const band = (s, lo, hi) => { let e = 0; for (let k = Math.max(1, Math.ceil(lo / s.hz)); k <= Math.min(s.p.length - 1, Math.floor(hi / s.hz)); k++) e += s.p[k]; return e }
// -200 dB stands for exact silence (the reference's roar is exactly zero until 15 units of light burn)
const db10 = x => 10 * Math.log10(Math.max(x, 1e-20)), db20 = x => 20 * Math.log10(Math.max(x, 1e-10))
const rmsOf = (x, a, b) => { let e = 0; for (let i = a; i < b; i++) e += x[i] * x[i]; return Math.sqrt(e / (b - a)) }
function bandpass(x, lo, hi) {
  const size = pow2(x.length), re = new Float64Array(size), im = new Float64Array(size)
  re.set(x)
  fft(re, im)
  for (let k = 0; k <= size / 2; k++) {
    const f = k * RATE / size
    if (f < lo || f > hi) { re[k] = 0; im[k] = 0; if (k > 0) { re[size - k] = 0; im[size - k] = 0 } }
  }
  fft(re, im, true)
  return Float32Array.from(re.subarray(0, x.length))
}

// ---- scores ----
function scores(name) {
  const {L, R} = wav(path.join(ROAR, name + '.wav32f')), n = L.length
  const mono = new Float32Array(n)
  for (let i = 0; i < n; i++) mono[i] = (L[i] + R[i]) / 2
  const S = spec(mono, 0, SIX, 1 << 19)
  const b = {'20-60': band(S, 20, 60), '60-120': band(S, 60, 120), '120-400': band(S, 120, 400), 'above 400': band(S, 400, RATE / 2)}
  const sum4 = Object.values(b).reduce((a, c) => a + c, 0)
  const share = Object.fromEntries(Object.entries(b).map(([k, v]) => [k, +(100 * v / sum4).toFixed(2)]))
  const out = {name, frames_s: n / RATE, low400_rms: Math.sqrt(band(S, 20, 400)), low400_db: db10(band(S, 20, 400)),
    share_pct: share, band_db: Object.fromEntries(Object.entries(b).map(([k, v]) => [k, +db10(v).toFixed(2)])),
    below20_share_pct: +(100 * band(S, 1, 20) / band(S, 1, RATE / 2)).toFixed(3),
    below10_share_pct: +(100 * band(S, 1, 10) / band(S, 1, RATE / 2)).toFixed(3),
    laptop_keeps_db: +db10(band(S, 150, RATE / 2) / band(S, 1, RATE / 2)).toFixed(2)}
  // ---- the marks
  const slice = (a, c) => [Math.round(a * RATE), Math.round(c * RATE)]
  const rms01 = rmsOf(mono, ...slice(0, 1)), rms4 = rmsOf(mono, ...slice(3.5, 4.5))
  out.marks = {rms_0_1_over_3p5_4p5_db: +db20(rms01 / rms4).toFixed(2)}
  // centroid
  const centroid = (a, c) => { const s = spec(mono, ...slice(a, c), 1 << 16); let num = 0, den = 0; for (let k = Math.ceil(20 / s.hz); k < s.p.length; k++) { num += k * s.hz * s.p[k]; den += s.p[k] } return den > 0 ? num / den : null }
  const c01 = centroid(0, 1), c4 = centroid(3.5, 4.5)
  out.marks.centroid_0_1_hz = c01 === null ? null : +c01.toFixed(1); out.marks.centroid_3p5_4p5_hz = c4 === null ? null : +c4.toFixed(1)
  out.marks.centroid_ratio = out.marks.centroid_0_1_hz ? +(out.marks.centroid_3p5_4p5_hz / out.marks.centroid_0_1_hz).toFixed(2) : null   // null: nothing to take a centroid of in 0 to 1 s
  // a line at 42 to 46 Hz over its neighbours (1 s windows, hop 0.5 s, over 0 to 6 s): the best window
  let line = -99, lineWhen = 0
  for (let t = 0; t + 1 <= 6; t += 0.5) {
    const s = spec(mono, ...slice(t, t + 1), 1 << 17)
    let pk = 0
    for (let k = Math.ceil(42 / s.hz); k <= Math.floor(46 / s.hz); k++) pk = Math.max(pk, s.p[k])
    const nb = []
    for (let k = Math.ceil(30 / s.hz); k <= Math.floor(40 / s.hz); k++) nb.push(s.p[k])
    for (let k = Math.ceil(50 / s.hz); k <= Math.floor(60 / s.hz); k++) nb.push(s.p[k])
    nb.sort((a, c) => a - c)
    const v = db10(pk / nb[nb.length >> 1])
    if (v > line) { line = v; lineWhen = t }
  }
  out.marks.line_42_46_over_neighbours_db = +line.toFixed(1); out.marks.line_window_start_s = lineWhen
  // envelope modulation at 5 to 10 Hz: the 20 to 120 Hz band's envelope (|x| through a 25 ms Hann) in 2 s windows; peak-to-trough dB
  const lowband = bandpass(mono.subarray(0, 7 * RATE), 20, 120), env = new Float32Array(lowband.length), h = 1200
  { let acc = 0; const w = new Float64Array(h); for (let i = 0; i < h; i++) w[i] = 0.5 - 0.5 * Math.cos(2 * Math.PI * (i + 0.5) / h)
    const ws = w.reduce((a, c) => a + c, 0)
    for (let i = h; i < lowband.length; i++) { acc = 0; for (let j = 0; j < h; j += 4) acc += w[j] * Math.abs(lowband[i - j]); env[i - h / 2] = 4 * acc / ws } }
  let mod = 0, modWhen = 0
  for (let t = 0.5; t + 2 <= 6; t += 0.5) {
    const a = Math.round(t * RATE), size = 1 << 17, re = new Float64Array(size), im = new Float64Array(size)
    let mean = 0
    for (let i = 0; i < 2 * RATE; i++) mean += env[a + i]
    mean /= 2 * RATE
    for (let i = 0; i < 2 * RATE; i++) re[i] = (env[a + i] - mean) * (0.5 - 0.5 * Math.cos(2 * Math.PI * (i + 0.5) / (2 * RATE)))
    fft(re, im)
    let pk = 0
    for (let k = Math.ceil(5 * size / RATE); k <= Math.floor(10 * size / RATE); k++) pk = Math.max(pk, Math.hypot(re[k], im[k]))
    // a sinusoid of amplitude A under a Hann window of n samples reads |X| = A n / 4, so A = 4 |X| / n
    const A = 4 * pk / (2 * RATE), depth = Math.min(0.99, A / mean), v = db20((1 + depth) / (1 - depth))
    if (v > mod) { mod = v; modWhen = t }
  }
  out.marks.envelope_modulation_5_10_hz_db = +mod.toFixed(1); out.marks.modulation_window_start_s = modWhen
  // T60 of the low band after the wave: the loudest 50 ms of 20 to 120 Hz in 3 to 5.5 s, then the time its smoothed level takes to fall 20 dB, times 3
  const lb = bandpass(mono, 20, 120), hop = 480, win = 2400, e = []
  for (let a = 0; a + win <= lb.length; a += hop) e.push(db20(rmsOf(lb, a, a + win)))
  let ip = Math.round(3 * RATE / hop)
  for (let i = ip; i < Math.round(5.5 * RATE / hop); i++) if (e[i] > e[ip]) ip = i
  let i20 = ip
  while (i20 < e.length && e[i20] > e[ip] - 20) i20++
  out.marks.low_band_peak_s = +((ip * hop + win / 2) / RATE).toFixed(2)
  out.marks.low_band_t20_s = i20 < e.length ? +((i20 - ip) * hop / RATE).toFixed(3) : null
  out.marks.low_band_t60_s = i20 < e.length ? +(3 * (i20 - ip) * hop / RATE).toFixed(2) : null
  // left-right level difference in 0.25 s windows over 0 to 3 s (the first 0.25 s is the swarm's run-in)
  const lr = []
  for (let t = 0.25; t + 0.25 <= 3; t += 0.25) lr.push(db20(rmsOf(L, ...slice(t, t + 0.25)) / Math.max(rmsOf(R, ...slice(t, t + 0.25)), 1e-30)))
  out.marks.lr_db_per_quarter_s = lr.map(v => +v.toFixed(1))
  // the same above 100 Hz, where the whirl's wall places are heard (below it the stem is the bulb and hull, conducted to both ears equally)
  { const Lh = bandpass(L.subarray(0, 4 * RATE), 100, 2000), Rh = bandpass(R.subarray(0, 4 * RATE), 100, 2000), v = []
    for (let t = 0.25; t + 0.25 <= 3; t += 0.25) v.push(db20(rmsOf(Lh, ...slice(t, t + 0.25)) / Math.max(rmsOf(Rh, ...slice(t, t + 0.25)), 1e-30)))
    out.marks.lr_above_100hz_db_per_quarter_s = v.map(x => +x.toFixed(1)); out.marks.lr_above_100hz_swing_db = +(Math.max(...v) - Math.min(...v)).toFixed(1) }
  out.marks.lr_swing_db = +(Math.max(...lr) - Math.min(...lr)).toFixed(1)
  // 96 Hz and 192 Hz: the largest narrow line (within 1 Hz) over the median of its neighbours 3 to 7 Hz away (a resonance's skirt is broader than that), in any half second, 0 to 6 s. Only the first two
  // multiples: above 250 Hz the stem is the crystal shell's few sparse modes on an empty floor, and a mode that falls within a
  // bin of 288 Hz reads +50 dB over neighbours that hold nothing (the reference itself does, at 3.5 s).
  let worst = -99, worstAt = null
  for (let t = 0; t + 0.5 <= 6; t += 0.25) {
    const s = spec(mono, ...slice(t, t + 0.5), 1 << 17)
    for (let m = 1; m <= 2; m++) {
      const k0 = Math.round(96 * m / s.hz)
      let pk = 0
      for (let k = k0 - 3; k <= k0 + 3; k++) pk = Math.max(pk, s.p[k])
      const nb = []
      for (let d = 8; d <= 19; d++) { nb.push(s.p[k0 + d]); nb.push(s.p[k0 - d]) }   // 3 to 7 Hz away at 0.37 Hz a bin
      nb.sort((a, c) => a - c)
      const v = db10(pk / Math.max(nb[nb.length >> 1], 1e-30))
      if (v > worst) { worst = v; worstAt = {multiple: m, t} }
    }
  }
  out.line_96_over_neighbours_db = +worst.toFixed(1); out.line_96_at = worstAt
  out.line_96_superseded = 'revision 2 uses tick_edge: the hull has a mode at 92 Hz, so a 96 Hz line test reads resonances'
  // ---- revision 2 measures
  // tick edges (the tear study's test): second difference of the mono stem over 0-6 s, outliers beyond 6 sigma of the local 20 ms rms, the share
  // within two samples of a tick edge (chance 5 of 500 = 1 %)
  { const n6 = SIX, d2 = new Float64Array(n6), pre = new Float64Array(n6 + 1)
    for (let i = 1; i < n6 - 1; i++) d2[i] = mono[i + 1] - 2 * mono[i] + mono[i - 1]
    for (let i = 0; i < n6; i++) pre[i + 1] = pre[i] + d2[i] * d2[i]
    let total = 0, edge = 0
    for (let i = 1; i < n6 - 1; i++) {
      const a = Math.max(0, i - 480), b = Math.min(n6, i + 481), sigma = Math.sqrt((pre[b] - pre[a]) / (b - a))
      if (sigma > 0 && Math.abs(d2[i]) > 6 * sigma) { total++; if ((i + 2) % 500 <= 4) edge++ }
    }
    out.tick_edge = {outliers: total, near_edge: edge, share_pct: total ? +(100 * edge / total).toFixed(1) : null} }
  // furnace: harmonics 2 to 8 of its line, in the window where the line is strongest
  { const t0 = out.marks.line_window_start_s, s1 = spec(mono, ...slice(t0, t0 + 1), 1 << 17)
    let k0 = 0
    for (let k = Math.ceil(38 / s1.hz); k <= Math.floor(50 / s1.hz); k++) if (s1.p[k] > s1.p[k0]) k0 = k
    const f0 = k0 * s1.hz, pk = (f, w) => { let m = 0; for (let k = Math.round((f - w) / s1.hz); k <= Math.round((f + w) / s1.hz); k++) m = Math.max(m, s1.p[k] || 0); return m }
    const harm = []
    for (let h = 2; h <= 8; h++) {
      const f = h * f0, nb = []
      for (const d of [-14, -13, -12, -11, -10, -9, -8, -7, -6, 6, 7, 8, 9, 10, 11, 12, 13, 14]) nb.push(pk(f + d, 0.4))
      nb.sort((a, c) => a - c)
      harm.push({h, hz: +f.toFixed(1), re_fundamental_db: +db10(pk(f, 3) / s1.p[k0]).toFixed(1), over_neighbours_db: +db10(pk(f, 3) / Math.max(nb[nb.length >> 1], 1e-30)).toFixed(1)})
    }
    out.furnace_harmonics = {fundamental_hz: +f0.toFixed(1), window_start_s: t0, harmonics: harm} }
  // bloom: the centroid above 100 Hz in 0.5 s windows (hop 0.25 s) from the wave's peak to 1.5 s after it
  { const tp = out.marks.low_band_peak_s, track = []
    for (let j = 0; j <= 4; j++) {
      const s2 = spec(mono, ...slice(tp + 0.25 * j, tp + 0.25 * j + 0.5), 1 << 16)
      let num = 0, den = 0
      for (let k = Math.ceil(100 / s2.hz); k < s2.p.length; k++) { num += k * s2.hz * s2.p[k]; den += s2.p[k] }
      track.push(den > 0 ? +(num / den).toFixed(1) : null)
    }
    out.centroid_above_100hz_after_peak = {peak_s: tp, track_hz: track, first_over_last: track[0] && track[4] ? +(track[0] / track[4]).toFixed(2) : null} }
  // the swarm's own light (the roars' Qn, tapped, row 5): mean 0-1 s over mean 3.5-4.5 s, in dB
  {
    const lf = path.join(ROAR, name + '-tap.f32')
    if (fs.existsSync(lf)) {
      const b8 = fs.readFileSync(lf), tp = new Float32Array(b8.buffer.slice(b8.byteOffset, b8.byteOffset + b8.length)), fr = tp.length / 4000
      const mean = (a, c) => { let e = 0, m = 0; for (let f = LEAD; f < fr; f++) for (let s = 0; s < N; s++) { const t = ((f - LEAD) * N + s) / RATE; if (t >= a && t < c) { e += tp[f * 4000 + 5 * N + s]; m++ } } return e / m }
      out.light_ratio_0_1_over_3p5_4p5_db = +db20(mean(0, 1) / mean(3.5, 4.5)).toFixed(1)
    }
  }
  // the throat's measure, from the tapped pre-throat low layer
  const tapFile = path.join(ROAR, name + '-tap.f32')
  if (fs.existsSync(tapFile)) {
    const b8 = fs.readFileSync(tapFile), tap = new Float32Array(b8.buffer.slice(b8.byteOffset, b8.byteOffset + b8.length))
    const frames = tap.length / 4000, scale = 17.72 / 13.34, k = LEVELS.throat_k / scale, sat = LEVELS.throat_sat * scale
    const over = {all: [0, 0], six: [0, 0]}
    let worstGain = 0, peak = 0
    for (let f = LEAD; f < frames; f++) for (let s = 0; s < N; s++) {
      const c = tap[f * 4000 + s], c2 = c + k * c * Math.abs(c), t = ((f - LEAD) * N + s) / RATE
      const gain = (1 - Math.tanh(c2 / sat) ** 2) * (1 + 2 * k * Math.abs(c))
      worstGain = Math.min(worstGain === 0 ? 1 : worstGain, gain)
      peak = Math.max(peak, Math.abs(c))
      for (const key of ['all', 'six']) if (key === 'all' || t < 6) { over[key][1]++; if (Math.abs(c2) > sat) over[key][0]++ }
    }
    out.throat = {pre_throat_peak: +peak.toFixed(3), choke_input_over_ceiling_pct_0_13s: +(100 * over.all[0] / over.all[1]).toFixed(4),
      choke_input_over_ceiling_pct_0_6s: +(100 * over.six[0] / over.six[1]).toFixed(4), worst_small_signal_gain_db: +db10(worstGain * worstGain) .toFixed(2),
      law: {k, sat, scale}, note: 'small-signal gain = d out / d c of c -> sat tanh((c + k c|c|) / sat), in dB; the stem here is the roar alone with the hit off'}
  }
  return out
}

// ---- the solve ----
function alone(r, tokens) {
  const opt = Object.fromEntries(tokens.filter(t => /^(name|target_from)=/.test(t)).map(t => t.split('=')))
  const rest = tokens.filter(t => !/^(name|target_from)=/.test(t))
  const name = 'alone-' + (opt.name ?? 'r' + r)
  const refFile = path.join(ROAR, 'alone-r0.json')
  let target
  if (r === 0) target = null
  else { if (!fs.existsSync(refFile)) throw Error('bake roar 0 alone first'); target = JSON.parse(fs.readFileSync(refFile)).scores.low400_db }
  const probes = []
  let k = Number((rest.find(t => t.startsWith('roar_k=')) ?? 'roar_k=1').split('=')[1])
  const base = rest.filter(t => !t.startsWith('roar_k='))
  for (let i = 0; i < 5; i++) {
    const id = `${name}-p${i}`
    bake(id, [...ALONE, `roar=${r}`, ...(r ? [`roar_k=${k}`] : []), ...base], `roar ${r} alone, probe ${i}, roar_k ${k}`)
    const sc = scores(id)
    if (!Number.isFinite(sc.low400_db) || sc.low400_db < -150) throw Error(`roar ${r} at roar_k ${k}: 20-400 Hz level ${sc.low400_db} dB: silent or broken, not solving`)
    probes.push({id, roar_k: k, low400_db: sc.low400_db})
    console.log(`probe ${i}: roar_k=${k.toPrecision(5)} 20-400 Hz ${sc.low400_db.toFixed(2)} dB (target ${target === null ? '-' : target.toFixed(2)})`)
    if (r === 0 || Math.abs(sc.low400_db - target) <= 0.1) {
      for (const ext of ['.wav32f', '-tap.f32']) fs.renameSync(path.join(ROAR, id + ext), path.join(ROAR, name + ext))
      drop(id + '-events.json')
      const final = scores(name)
      fs.writeFileSync(path.join(ROAR, name + '.json'), JSON.stringify({roar: r, settings: [...ALONE, `roar=${r}`, ...(r ? [`roar_k=${k}`] : []), ...base],
        roar_k: r ? k : null, target_low400_db: target, probes, scores: final}, null, 2))
      console.log(JSON.stringify(final))
      return
    }
    dropBake(id)
    k *= 10 ** ((target - sc.low400_db) / 20)
  }
  throw Error(`roar ${r}: 5 probes without landing within 0.1 dB`)
}

// ---- the prediction table (roar_sources.md), as ranges ----
const PRED = {
  0: {bands: [[80, 90], [5, 10], [2, 6], [0, 2]], keeps: -17},
  1: {bands: [[40, 55], [25, 35], [15, 25], [0, 5]], keeps: -8},
  2: {bands: [[55, 70], [20, 30], [8, 15], [0, 3]], keeps: -10},
  3: {bands: [[10, 25], [30, 40], [35, 50], [3, 10]], keeps: -4},
  4: {bands: [[65, 80], [12, 20], [5, 12], [0, 3]], keeps: -12},
  5: {bands: [[40, 55], [25, 35], [15, 25], [0, 5]], keeps: -8},
}
const NAMES = ['reference', 'combustion', 'furnace', 'jet', 'bloom', 'whirl']
const BANDS = ['20-60', '60-120', '120-400', 'above 400']
function table() {
  const rows = [], md = []
  // re-score every final stem with the current measures, so a measure fixed late applies to all six
  const all = [0, 1, 2, 3, 4, 5].map(r => { const j = JSON.parse(fs.readFileSync(path.join(ROAR, `alone-r${r}.json`))); j.scores = scores(`alone-r${r}`); return j })
  const hit = (v, lo, hi) => v >= lo && v <= hi
  const cell = (r, quantity, predicted, measured, ok, extra = {}) => rows.push({roar: r, name: NAMES[r], quantity, predicted, measured, verdict: ok ? 'hit' : 'miss', ...extra})
  for (const a of all) {
    const r = a.roar, s = a.scores, p = PRED[r]
    BANDS.forEach((bn, i) => cell(r, `share ${bn} Hz`, i === 3 && r !== 3 && r !== 0 || i === 3 && r === 0 ? `under ${p.bands[i][1]} %` : `${p.bands[i][0]} to ${p.bands[i][1]} %`,
      `${s.share_pct[bn]} %`, hit(s.share_pct[bn], p.bands[i][0], p.bands[i][1])))
    cell(r, 'laptop keeps (above 150 Hz re whole)', `${p.keeps} dB +-3`, `${s.laptop_keeps_db} dB`, Math.abs(s.laptop_keeps_db - p.keeps) <= 3)
    const m = s.marks
    if (r === 0) cell(r, 'mark: baseline T60 of the low band after the wave', 'under 0.3 s', `${m.low_band_t60_s} s`, m.low_band_t60_s !== null && m.low_band_t60_s < 0.3)
    if (r === 1) cell(r, 'mark: rms 0-1 s vs 3.5-4.5 s', 'within 12 dB', `${m.rms_0_1_over_3p5_4p5_db} dB`, Math.abs(m.rms_0_1_over_3p5_4p5_db) <= 12)
    if (r === 2) {
      cell(r, 'mark: line at 42-46 Hz over its neighbours', 'at least 15 dB', `${m.line_42_46_over_neighbours_db} dB`, m.line_42_46_over_neighbours_db >= 15)
      cell(r, 'mark: envelope modulation at 5-10 Hz', 'at least 6 dB', `${m.envelope_modulation_5_10_hz_db} dB`, m.envelope_modulation_5_10_hz_db >= 6)
    }
    if (r === 3) cell(r, 'mark: centroid 3.5-4.5 s over 0-1 s', 'at least 2', `${m.centroid_ratio} (${m.centroid_3p5_4p5_hz} / ${m.centroid_0_1_hz} Hz)`, m.centroid_ratio >= 2)
    if (r === 4) cell(r, 'mark: T60 of the low band after the wave', 'at least 0.8 s', `${m.low_band_t60_s} s`, m.low_band_t60_s !== null && m.low_band_t60_s >= 0.8)
    if (r === 5) cell(r, 'mark: left-right level difference swing, 0-3 s', 'at least 3 dB', `${m.lr_swing_db} dB`, m.lr_swing_db >= 3)
    cell(r, 'energy below 20 Hz', 'small (under 5 % of the whole)', `${s.below20_share_pct} %`, s.below20_share_pct < 5)
    cell(r, 'largest 96 Hz line over neighbours', 'under 6 dB', `${s.line_96_over_neighbours_db} dB`, s.line_96_over_neighbours_db < 6)
  }
  fs.writeFileSync(path.join(ROAR, 'scores.json'), JSON.stringify({definitions: {
    stem: 'each roar alone: strikes 0, hit_trim 0, throat_level 0, low_gain of ring-crystal, rim 0.4, 13 s; roar_k solved so 20-400 Hz rms over 0-6 s equals roar 0',
    shares: 'of the sum of the four bands, Hann-windowed FFT of (L+R)/2 over 0-6 s', laptop_keeps: '10 log10 of the energy above 150 Hz over the energy from 1 Hz up, 0-6 s',
    below20: 'energy from 1 to 20 Hz over the energy from 1 Hz up, 0-6 s', line_96: 'peak within 1 Hz of 96 m Hz (m = 1, 2) over the median of bins 3 to 7 Hz away, half-second windows, hop 0.25 s, 0-6 s'},
    roars: all, cells: rows}, null, 2))
  const hits = rows.filter(c => c.verdict === 'hit').length
  md.push(`# Five roars: predictions against measurements (19 Dec 2026)\n`, `${hits} hits, ${rows.length - hits} misses of ${rows.length} cells. Each roar alone (strikes 0, hit 0, no throat wheel), rim 0.4, level solved so its 20-400 Hz rms over 0-6 s equals the reference's. Shares are of the four bands, 0-6 s. A miss is information, not a fault: no roar was retuned to hit a prediction (see the report for any change made because a roar was broken).\n`)
  md.push('| roar | quantity | predicted | measured | |', '|---|---|---|---|---|')
  for (const c of rows) md.push(`| ${c.roar} ${c.name} | ${c.quantity} | ${c.predicted} | ${c.measured} | ${c.verdict} |`)
  md.push('\n## Throat, roar alone (hit off)\n', '| roar | pre-throat peak | choke input over ceiling, 0-13 s | worst small-signal gain |', '|---|---|---|---|')
  for (const a of all) md.push(`| ${a.roar} ${NAMES[a.roar]} | ${a.scores.throat?.pre_throat_peak} | ${a.scores.throat?.choke_input_over_ceiling_pct_0_13s} % | ${a.scores.throat?.worst_small_signal_gain_db} dB |`)
  md.push('\n## Solved gains\n', '| roar | roar_k | probes |', '|---|---|---|')
  for (const a of all) md.push(`| ${a.roar} ${NAMES[a.roar]} | ${a.roar_k ?? '(the five levels of reference.json)'} | ${a.probes.length} |`)
  fs.writeFileSync(path.join(ROAR, 'scores.md'), md.join('\n') + '\n')
  console.log(md.slice(0, 2).join('\n'))
}

// node roar.js stages: put the roar section's rows at the end of stages.json (replacing any of the same id; the two liked references
// keep their rows and gain the section), so they are the newest section.
function stages(dropWhirl = false) {
  const file = path.join(OUT, 'stages.json'), rows = JSON.parse(fs.readFileSync(file)), SEC = 'The fire roar (19 Dec)', FOLD = 'Revision 1 (first render)'
  const keep = id => rows.splice(rows.findIndex(r => r.id === id), 1)[0]
  const section = []
  for (const id of ['use1-crystal', 'use1-bright']) section.push({...keep(id), section: SEC})
  section[0].heading = 'The two you liked, as they were'
  const mk = (id, title, note, stem, extra = {}) => section.push({id, title, note, stem: `roar/${stem}.wav32f`, section: SEC, ...extra})
  mk('tear-crystal-fixed', 'Crystal with the tear fixed', 'The film\'s swarm, crystal shell: compare with use1-crystal above. Rim 1.45, the hit at the film\'s loudness (the film\'s meter fails it at the throat: the fix did not trim the hit).', 'crystal-fixed', {block: 'tear'})
  mk('tear-bright-fixed', 'Bright with the tear fixed', 'Compare with use1-bright above.', 'bright-fixed')
  mk('tear-rim-chamber-fixed', 'Crowded glass (rim 0.4), chamber alone, tear fixed', 'Compare with use2-rim-chamber in the earlier stages.', 'rim-chamber-fixed')
  const notes = ['The film\'s own roar, kept as the reference: band noise from 22 to 140 Hz that stays silent until 15 units of light burn together, pushed on the bulb and the hull.',
    'Heat released unsteadily in a closed bulb: the burning follows the turbulent cascade, and the pressure is how fast the fire changes, so the roar is broad and grows with every ember.',
    'The bulb breathing: outflow draws in fresh mixture, it burns in one burst per cycle and pushes again, a chug at the bulb\'s own 42 to 46 Hz that slows as the gas heats.',
    'Hot gas leaving the throat: turbulent mixing noise whose pitch climbs with the exit speed (about 20 Hz to 150 Hz) and whose level grows as the cube of that speed.',
    'The wave as one deflagration: the chamber\'s pressure builds and thumps the hull, then leaks out through the throat as a rush that starts high and slides down as the chamber empties.',
    'Combustion again, in eight sectors round the axis, each heard from its own place on the wall, so the fire moves round you as the swarm turns.']
  // one chamber gain for the whole section (the reference row's), the film's other sound lowered by one value; shell_stem is the stem with the roar at zero
  const sec = (shell, extra = {}) => ({gain_from: 'roar-0', bed_db: 'roar-section', shell_stem: `roar/shell-${shell}.wav32f`, ...extra})
  const COMBOS = [
    ['x', 'Bloom with combustion at -6 dB, under crystal', 'A falling rush with the broad combustion roar under it at half the level (the bloom\'s thump is nearly gone in revision 2).', 'crystal'],
    ['y', 'Furnace with jet (tear 0.5) at -6 dB, under bright', 'A chugging pulse with a moving rush at half its level, under the dense bright shell.', 'bright'],
    ['z1', 'Furnace with combustion at -6 dB, under crystal', 'The chugging 42 to 46 Hz pulse for weight, with the broad combustion roar under it at half the level.', 'crystal'],
    ['z2', 'Furnace with combustion at -6 dB, under bright', 'The same pair under the dense bright shell.', 'bright'],
    ['y2', 'Furnace with jet (tear 0.5) at -12 dB, under bright', 'The chugging pulse with the moving rush at a quarter of its level, under the bright shell.', 'bright']]
  const combos = (pre, stem, extra, live) => {
    COMBOS.forEach(([id, title, note, shell], n) => {
      if (!live && (id === 'z1' || id === 'z2' || id === 'y2')) return
      mk(pre + 'combo-' + id, title + (live ? ', fire lifted' : ''), note, stem('combo-' + id), extra({...(n === 0 ? {heading: 'Combinations (what to try first is at the top of this section)'} : {}), ...(live ? sec(shell) : {})}))
      if (live) mk('combo-' + id + '-film', title + ': as it sits in the film', 'The same stem with the film\'s other sound at its own level.', stem('combo-' + id), sec(shell, {bed_db: 0}))
    })
  }
  const singles = (pre, stem, extra, live) => {
    notes.forEach((n, r) => { if (!(dropWhirl && r === 5)) mk(pre + 'roar-' + r, `Roar ${r}: ${NAMES[r]}, under the crystal shell`, n, stem('r' + r), extra({...(r === 0 ? {heading: 'Five roars and the reference, under the crystal shell (crowded-glass swarm, rim 0.4)'} : {}), ...(live ? sec('crystal', r === 0 ? {gain_from: undefined, solve_bed_db: 0} : {}) : {})})) })
    mk(pre + 'roar-3-tear0', 'Jet, tear 0', 'The jet as a smooth rush: no intermittent large eddies, no steepened fronts.', stem('jt0'), extra({heading: 'The jet\'s tear, as a control (0.5 is roar 3 above)', ...(live ? sec('crystal') : {})}))
    mk(pre + 'roar-3-tear1', 'Jet, tear 1', 'The jet torn: large eddies come and go and the fronts steepen into crackle.', stem('jt1'), extra(live ? sec('crystal') : {}))
  }
  // roars 0 and 3 (and the jet's tear controls) are unchanged from revision 1 (proved by `proof`): their stems stay under r1/, one copy
  const live = n => (['r0', 'r3', 'jt0', 'jt1'].includes(n) ? 'r1/s-' : 's-') + n
  combos('', n => 's-' + n, x => x, true)
  singles('', live, x => x, true)
  for (let r = 0; r < 6; r++) if (!(dropWhirl && r === 5)) section.push({id: 'alone-' + r, plain: true, title: `Roar ${r}: ${NAMES[r]}`, stem: `roar/${r === 3 ? 'r1/' : ''}alone-r${r}.wav32f`, section: SEC})
  // revision 1, kept under its own fold (stems under roar/r1/)
  const f = x => ({...x, fold: FOLD}), r1 = n => 'r1/s-' + n
  combos('r1-', r1, f, false)
  singles('r1-', r1, f, false)
  if (dropWhirl) { const i = rows.findIndex(x => x.id === 'roar-5'); if (i >= 0) rows.splice(i, 1) }   // dropped: no stem under roar/ any more
  for (const r of section) { const i = rows.findIndex(x => x.id === r.id); if (i >= 0) rows.splice(i, 1) }
  for (const r of section) if (r.id.startsWith('r1-')) { r.title = 'Revision 1: ' + r.title; r.heading = undefined }
  fs.writeFileSync(file, JSON.stringify([...rows, ...section], null, 2) + '\n')
}

// ---- revision 2: the predictions of design_docs/roar_sources.md "Revision 2", scored into scores-r2.json and scores-r2.md
const PRED2 = {
  1: {bands: [[25, 45], [12, 22], [25, 40], [8, 20]], keeps: [-7, -3]},
  2: {bands: [[45, 65], [15, 25], [15, 30], [2, 8]], keeps: [-10, -6]},
  4: {bands: [[45, 65], [12, 22], [18, 35], [2, 8]], keeps: [-10, -6]},
  5: {bands: [[25, 45], [12, 22], [25, 40], [8, 20]], keeps: [-7, -3]},
}
function table2() {
  const rows = [], md = []
  const alone = r => { const j = JSON.parse(fs.readFileSync(path.join(ROAR, `alone-r${r}.json`))); j.scores = scores(`alone-r${r}`); return j }
  const all = [0, 1, 2, 3, 4, 5].map(r => { try { return alone(r) } catch (e) { return null } })
  const r1 = n => JSON.parse(fs.readFileSync(path.join(ROAR, 'r1', 'scores.json'))).roars.find(a => a.roar === n)
  const within = (v, [lo, hi]) => v >= lo && v <= hi
  const cell = (r, quantity, predicted, measured, ok, r1v) => rows.push({roar: r, name: NAMES[r], quantity, predicted, measured, revision_1: r1v ?? null, verdict: ok ? 'hit' : 'miss'})
  for (const r of [1, 2, 4, 5]) {
    const a = all[r]
    if (!a) { rows.push({roar: r, name: NAMES[r], quantity: 'all', predicted: '', measured: 'dropped or not baked', verdict: 'dropped'}); continue }
    const s = a.scores, p = PRED2[r], m = s.marks, o = r1(r).scores
    BANDS.forEach((bn, i) => cell(r, `share ${bn} Hz`, `${p.bands[i][0]} to ${p.bands[i][1]} %`, `${s.share_pct[bn]} %`, within(s.share_pct[bn], p.bands[i]), `${o.share_pct[bn]} %`))
    cell(r, 'laptop keeps', `${p.keeps[0]} to ${p.keeps[1]} dB`, `${s.laptop_keeps_db} dB`, within(s.laptop_keeps_db, p.keeps), `${o.laptop_keeps_db} dB`)
    if (r === 1 || r === 5) {
      const roar = m.rms_0_1_over_3p5_4p5_db, light = s.light_ratio_0_1_over_3p5_4p5_db
      cell(r, 'mark: rms 0-1 s over 3.5-4.5 s tracks the swarm light\'s own ratio', `within 12 dB only if the light is (light ${light} dB)`, `${roar} dB`, (Math.abs(roar) <= 12) === (Math.abs(light) <= 12), `${o.marks.rms_0_1_over_3p5_4p5_db} dB`)
    }
    if (r === 2) {
      const h = s.furnace_harmonics.harmonics
      cell(r, 'mark: harmonics of the line visible to the eighth', 'harmonics 2 to 8 at least 6 dB over their neighbours', h.map(x => `${x.h}: ${x.re_fundamental_db} re f0, +${x.over_neighbours_db} over nb`).join('; '), h.every(x => x.over_neighbours_db >= 6))
      cell(r, 'mark: envelope modulation', 'at least 5 dB', `${m.envelope_modulation_5_10_hz_db} dB`, m.envelope_modulation_5_10_hz_db >= 5, `${o.marks.envelope_modulation_5_10_hz_db} dB`)
    }
    if (r === 4) cell(r, 'mark: centroid above 100 Hz falls over 1.5 s after the wave', 'factor 2 or more', `${s.centroid_above_100hz_after_peak.first_over_last} (${s.centroid_above_100hz_after_peak.track_hz.join(', ')} Hz)`, (s.centroid_above_100hz_after_peak.first_over_last ?? 0) >= 2)
    if (r === 5) cell(r, 'mark: left-right swing, 0-3 s', 'at least 3 dB, or dropped', `${m.lr_swing_db} dB (above 100 Hz ${m.lr_above_100hz_swing_db} dB)`, m.lr_swing_db >= 3, `${o.marks.lr_swing_db} dB`)
    cell(r, 'energy below 20 Hz', 'under 3 %', `${s.below20_share_pct} %`, s.below20_share_pct < 3, `${o.below20_share_pct} %`)
    cell(r, 'tick-edge share of curvature outliers', 'under 3 % (chance 1 %)', `${s.tick_edge.share_pct ?? 'none'} % of ${s.tick_edge.outliers}`, s.tick_edge.share_pct === null || s.tick_edge.share_pct < 3)
  }
  fs.writeFileSync(path.join(ROAR, 'scores-r2.json'), JSON.stringify({revision: 2, definitions: {
    stem: 'each roar alone: strikes 0, hit_trim 0, throat_level 0, low_gain of ring-crystal, rim 0.4, 13 s; roar_k solved so 20-400 Hz rms over 0-6 s equals roar 0',
    shares: 'of the sum of the four bands, Hann-windowed FFT of (L+R)/2 over 0-6 s', laptop_keeps: '10 log10 of the energy above 150 Hz over the energy from 1 Hz up, 0-6 s',
    below20: 'energy from 1 to 20 Hz over the energy from 1 Hz up, 0-6 s', tick_edge: 'second difference of the mono stem over 0-6 s; outliers beyond 6 sigma of the local 20 ms rms; share within 2 samples of a tick edge',
    line_96: 'SUPERSEDED (kept in each roar\'s scores as line_96_over_neighbours_db): the hull has a mode at 92 Hz'}, roars: all.filter(Boolean), cells: rows}, null, 2))
  const hits = rows.filter(c => c.verdict === 'hit').length, n = rows.filter(c => c.verdict !== 'dropped').length
  md.push('# Five roars, revision 2: predictions against measurements (19 Dec 2026)\n', `${hits} hits of ${n} cells (revision 1: 11 of 49, `+'see r1/scores.md'+`). Each roar alone (strikes 0, hit 0, no throat wheel), rim 0.4, level solved so its 20-400 Hz rms over 0-6 s equals the reference's. No roar was tuned to hit a prediction.\n`)
  md.push('| roar | quantity | predicted | measured | revision 1 | |', '|---|---|---|---|---|---|')
  for (const c of rows) md.push(`| ${c.roar} ${c.name} | ${c.quantity} | ${c.predicted} | ${c.measured} | ${c.revision_1 ?? ''} | ${c.verdict} |`)
  md.push('\n## Solved gains\n', '| roar | roar_k | probes |', '|---|---|---|')
  for (const a of all.filter(Boolean)) md.push(`| ${a.roar} ${NAMES[a.roar]} | ${a.roar_k ?? '(the five levels of reference.json)'} | ${a.probes.length} |`)
  fs.writeFileSync(path.join(ROAR, 'scores-r2.md'), md.join('\n') + '\n')
  for (let r = 0; r < 6; r++) drop(`alone-r${r}-tap.f32`)
  console.log(md[1])
}
// node roar.js proof R: bake roar R alone (0 or 3) with revision 1's solved settings and give the residual against its revision 1 stem
function proof(r) {
  const j1 = JSON.parse(fs.readFileSync(path.join(ROAR, 'r1', `alone-r${r}.json`)))
  const id = `proof-r${r}`
  bake(id, j1.settings, `revision 2 proof: roar ${r} against revision 1`)
  const A = wav(path.join(ROAR, 'r1', `alone-r${r}.wav32f`)), B = wav(path.join(ROAR, id + '.wav32f'))
  let ea = 0, ed = 0, n = 0, mx = 0
  for (const ch of ['L', 'R']) for (let i = 0; i < A[ch].length; i++) { const d = B[ch][i] - A[ch][i]; ea += A[ch][i] ** 2; ed += d * d; n += d !== 0; mx = Math.max(mx, Math.abs(d)) }
  const res = {roar: r, settings: j1.settings, samples_differing: n, max_abs_diff: mx, residual_db: ed === 0 ? '-inf (bit-identical)' : +db10(ed / ea).toFixed(1)}
  fs.writeFileSync(path.join(ROAR, id + '.json'), JSON.stringify(res, null, 2))
  console.log(JSON.stringify(res))
  dropBake(id)
}

// node roar.js additive NAME ALONE SHELL: is the full stem NAME the roar alone ALONE plus the shell-only stem SHELL? (sample by sample, both ears)
function additive(full, alone, shell) {
  const F = wav(path.join(ROAR, full + '.wav32f')), A = wav(path.join(ROAR, alone + '.wav32f')), S = wav(path.join(ROAR, shell + '.wav32f'))
  let ef = 0, ed = 0, mx = 0
  for (const ch of ['L', 'R']) for (let i = 0; i < F[ch].length; i++) { const d = F[ch][i] - A[ch][i] - S[ch][i]; ef += F[ch][i] ** 2; ed += d * d; mx = Math.max(mx, Math.abs(d)) }
  const res = {full, alone, shell, residual_db: +db10(ed / ef).toFixed(1), max_abs_diff: mx}
  fs.writeFileSync(path.join(ROAR, `additive-${full}.json`), JSON.stringify(res, null, 2))
  console.log(JSON.stringify(res))
}
const [, , step, ...args] = process.argv
if (step === 'alone') alone(Number(args[0]), args.slice(1))
else if (step === 'measure') console.log(JSON.stringify(scores(args[0]), null, 1))
else if (step === 'stem') {
  const name = args[0]
  bake(name, ['levels', 'low=crystal', 'rim=0.4', 'throat_level=0', ...args.slice(1)], 'stem for listening')
  fs.writeFileSync(path.join(ROAR, name + '.json'), JSON.stringify({settings: args.slice(1), scores: scores(name)}, null, 2))
  drop(name + '-tap.f32', name + '-events.json')
} else if (step === 'table') table2()
else if (step === 'proof') proof(Number(args[0]))
else if (step === 'additive') additive(args[0], args[1], args[2])
else if (step === 'stages') stages(args[0] === 'drop-whirl')
else { console.error('usage: roar.js alone R | measure NAME | stem NAME k=v... | table'); process.exit(2) }
