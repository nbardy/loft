// The low layer: the bulb's gas roar and the ignition's pressure pulse, as
// heard through the bulb's Helmholtz resonance and the hull's own low modes.
//
// Source terms, all from the replay's flashes:
//  - Heat release H(t) = sum of each ember's light pulse (fireflies.js glow).
//    Coherent pressure from burning gas is p ~ dQ/dt (monopole). For the
//    blast, ignition of a synchronized burst is a deflagration: the heat is
//    released over a 6 ms rise (not the 22 ms light rise), so N embers in
//    one tick give a pulse ~N times one ember's, with energy up to ~80 Hz.
//  - Turbulent roar: band noise whose amplitude follows a chosen envelope:
//    steady   E ~ heat (the swarm's light), smoothed 0.5 s
//    bloom    E ~ max(0, B - B0), B = burning embers smoothed (0.3 s up,
//             1.2 s down), B0 = 15: silent between waves
//    bed      a quiet steady roar at `bed` of the steady level (blast version)
// Resonators the sources drive:
//  - Bulb Helmholtz: V = 0.27 m^3, throat A = 0.025 m^2, L_eff = 0.45 m,
//    f = c/(2 pi) sqrt(A/(V L)) = 43 Hz at c = 600 m/s, rising with sqrt(T); Q 4.
//  - Hull: the film's own low modes, 38, 48, 69, 92, 113 Hz (Q 4.7-6.8),
//    the keel, frame and mounts that the throat and the jump already ring.
//  - Jet roar: the hot gas through the throat, 120-400 Hz, unresonated.
// Finite amplitude at the throat: the orifice loss is quadratic in flow,
// p_rad = p + k p|p|/P, which adds odd harmonics (3f, 5f: 130-560 Hz) only
// when the pressure is large. The hit keeps its fundamental below 60 Hz
// but a laptop hears its harmonics and the jet band. Quiet rumble stays clean.
// Choked flow saturates the loudest swings (`choke`, a fraction of the peak).
// Returns dry signals for the caller to radiate, plus wall forcing for a shell.
const {RATE, hash, stream, glow, onsetOf, control} = require('./common.js')

function resonator(hz, q) {
  const w = 2 * Math.PI * hz / RATE, r = Math.exp(-w / (2 * q))
  const a = 2 * r * Math.cos(w), b = r * r, c = (1 - b) * Math.sin(w)
  let x = 0, y = 0
  return {
    step(drive, ratio = 1) {
      const wr = w * ratio, s = 2 * r * Math.cos(wr) * x - b * y + c * drive
      y = x; x = s
      return s
    }
  }
}

module.exports = function low(scene, p) {
  if (!['steady', 'bloom', 'bed'].includes(p.roar)) throw Error(`low: unknown roar "${p.roar}"`)
  const N = 13 * RATE, TICKS = 13 * 96
  const heat = control(scene, 'heat')
  // Per-tick burning count and per-sample deflagration source.
  const burning = new Float64Array(TICKS + 1), blastSrc = new Float64Array(N)
  const rise = Math.round(.006 * RATE), kernel = new Float64Array(Math.round(.25 * RATE))
  for (let i = 0; i < kernel.length; i++) {
    const t = i / RATE, u = Math.min(1, i / rise)
    kernel[i] = u * u * (3 - 2 * u) * Math.exp(-Math.max(0, t - .006) * 12)
  }
  // d/dt of the kernel: the pressure pulse shape of one ember's deflagration.
  const pulse = kernel.map((v, i) => (i ? v - kernel[i - 1] : v) * RATE / 1000)
  for (const f of scene.flashes) {
    const volatility = stream(hash(f.id, 0x7e))()
    for (let k = f.frame; k <= TICKS; k++) {
      const q = glow((k - f.frame) / 96 + .005, volatility)
      if (k - f.frame > 8 && q < .01) break
      burning[k] += q
    }
    if (p.blast) {
      const at = onsetOf(f.frame, hash(f.id, f.frame, 0x0b))
      for (let i = 0; i < pulse.length && at + i < N; i++) blastSrc[at + i] += pulse[i]
    }
  }
  // Envelopes.
  let warm = heat[0], B = 0
  const steadyEnv = new Float32Array(N), bloomEnv = new Float32Array(N), ratio = new Float32Array(N)
  for (let i = 0; i < N; i++) {
    warm += (heat[i] - warm) / (.5 * RATE)
    const tick = Math.floor(i / 500), u = (i - tick * 500) / 500
    const b = burning[tick] + u * (burning[tick + 1] - burning[tick])
    B += (b - B) / ((b > B ? .3 : 1.2) * RATE)
    steadyEnv[i] = warm / .08
    bloomEnv[i] = Math.max(0, B - 15) / 40
    ratio[i] = Math.sqrt((700 + 2400 * warm) / 844) // gas sound speed / c at the opening
  }
  // Three linear cores through identical resonators: steady roar, bloom
  // roar, blast. Levels are set relative to the steady roar's 0-5 s RMS so
  // the parameters read as ratios: `blast` is the hit's peak in those units.
  const bank = () => {
    const helm = resonator(43, 4)
    const hull = [[38, 6.8, .8], [48, 4.7, 1], [69, 5.7, .7], [92, 5.4, .6], [113, 6.7, .45]].map(([f, q, g]) => ({r: resonator(f, q), g}))
    return (drive, i) => {
      const h = helm.step(drive, ratio[i])
      let s = 1.4 * h
      for (const m of hull) s += m.g * m.r.step(drive + .5 * h)
      return s
    }
  }
  const steadyBank = bank(), bloomBank = bank(), blastBank = bank()
  const deepA = scene.band(0x10a, 22, 140), deepB = scene.band(0x10e, 22, 140)
  const steadyCore = new Float32Array(N), bloomCore = new Float32Array(N), blastCore = new Float32Array(N)
  for (let i = 0; i < N; i++) {
    steadyCore[i] = steadyBank(steadyEnv[i] * deepA(), i)
    bloomCore[i] = bloomBank(bloomEnv[i] * deepB(), i)
    blastCore[i] = blastBank(blastSrc[i], i)
  }
  const rms = (x, a, b) => { let e = 0; for (let i = a; i < b; i++) e += x[i] * x[i]; return Math.sqrt(e / (b - a)) }
  const loudest = x => { let m = 0; for (let i = 0; i + 4800 <= N; i += 2400) m = Math.max(m, rms(x, i, i + 4800)); return m }
  const ref = rms(steadyCore, 0, 5 * RATE) || 1
  const bloomScale = loudest(steadyCore) / (loudest(bloomCore) || 1)
  let blastPeak = 0
  for (let i = 0; i < N; i++) blastPeak = Math.max(blastPeak, Math.abs(blastCore[i]))
  const roarGain = p.roar === 'steady' ? 1 / ref : p.roar === 'bloom' ? bloomScale / ref : p.bed / ref
  const blastGain = p.blast ? p.blast / (blastPeak || 1) : 0
  const envOf = i => p.roar === 'bloom' ? bloomScale * bloomEnv[i] : (p.roar === 'steady' ? 1 : p.bed) * steadyEnv[i]
  const jetA = scene.band(0x10b, 120, 400), jetB = scene.band(0x10c, 120, 400), wallNoise = scene.band(0x10d, 100, 1500)
  const core = new Float32Array(N), jetL = new Float32Array(N), jetR = new Float32Array(N), wall = new Float32Array(N)
  for (let i = 0; i < N; i++) {
    const e = envOf(i)
    core[i] = roarGain * (p.roar === 'bloom' ? bloomCore[i] : steadyCore[i]) + blastGain * blastCore[i]
    jetL[i] = p.jet * e * jetA()
    jetR[i] = p.jet * e * jetB()
    wall[i] = e * wallNoise() + .2 * blastGain * blastCore[i]
  }
  // Throat nonlinearity, scaled to the loudest moment of the core.
  let peak = 0
  for (let i = 0; i < N; i++) peak = Math.max(peak, Math.abs(core[i]))
  const k = p.harmonics / (peak || 1)
  for (let i = 0; i < N; i++) core[i] += k * core[i] * Math.abs(core[i])
  // Choked flow: the throat cannot pass more than a sonic mass flow, so the
  // largest pressure swings saturate (tanh, at `choke` of the peak). That
  // caps the hit's crest and moves its energy into harmonics a laptop plays.
  if (p.choke) {
    let top = 0
    for (let i = 0; i < N; i++) top = Math.max(top, Math.abs(core[i]))
    const sat = p.choke * top
    for (let i = 0; i < N; i++) core[i] = sat * Math.tanh(core[i] / sat)
  }
  return {core, jetL, jetR, wall}
}
