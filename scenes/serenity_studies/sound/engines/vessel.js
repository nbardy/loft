// The vessel as one physical system: the hot gas column inside the bulb and
// the quartz shell around it, each a bank of modes, coupled through the
// wall. Round 2 varies this one model by data (engines.js). Either part can
// be absent: no shell gives a thermoacoustic variant, no gas a quartz one.
//
// GAS. Closed cylinder of radius R, length L. Pressure modes
//   psi = cos(mz pi zeta) J_n(j'_nq rho) cos(n phi - o),
//   f = c/(2 pi) sqrt((j'/R)^2 + (mz pi/L)^2),  c = 20.05 sqrt(T).
// T = T0 + dT * heat, heat smoothed over `smooth` seconds; every gas mode
// scales with c. n >= 1 modes are cos/sin pairs split by wall asymmetry.
// Drive: (1) turbulent heat release from each burning ember, noise of
// variance sum q_f^2 psi^2 (q_f = the ember's light pulse); (2) a steady
// bed from the glowing swarm, ~sqrt(heat); (3) Rayleigh gain. Either the
// gain is a function of the coherent heat release, G = |sum q_f psi| / S0
// plus a base gain from the steady glow, saturating as amplitude nears A
// (van der Pol); or (feedback) heat release is an explicit delayed,
// saturating response to the pressure at the burning embers,
// Q' = S tanh(beta p(t - tau)) with tau shortening as the gas heats, so the
// delay picks which modes grow (cos(omega tau) > 0) and they compete.
//
// SHELL. Thin cylindrical shell, thickness h, radius Rs, plate speed cp:
//   fb = h cp/(4 sqrt3 pi Rs^2) n(n^2-1)/sqrt(n^2+1),
//   fs = cp/(2 pi Rs) lambda^2/(n^2+lambda^2),  lambda = m pi Rs/L,
//   f = sqrt(fb^2 + fs^2). n = 0 is the breathing ring mode.
// T60 = at300 (300/f)^exp, clamped. Pairs split by `split`. Drive: strikes
// (half-sine contact of duration `contact`, weight cos(n phi) sin(m pi zeta)
// at the contact), and optionally turbulent buffeting by the gas (`bow`).
//
// COUPLING. The gas pressure on the wall loads the shell and the wall's
// motion pumps the gas: stiffness coupling kappa * overlap(psi_gas, shell
// shape over the wall), symmetric, so it exchanges energy without adding
// any. Where a gas mode and a shell mode with the same n meet in frequency
// they split by ~kappa*overlap and beat; as the gas heats its modes sweep
// through the shell's.
const {RATE, TOP, SPAN, axial, wallRadius, hash, stream, gaussian, glow, onsetOf, radiate, insideness, control} = require('./common.js')

function bessel(n, x) {
  let term = (x / 2) ** n, sum = 0
  for (let k = 1; k <= n; k++) term /= k
  for (let k = 0; k < 24; k++) {
    sum += term
    term *= -(x * x / 4) / ((k + 1) * (k + 1 + n))
  }
  return sum
}
// [n, q, j'_nq]: zeros of J_n' (rigid wall). (0,0) is the plane wave.
const ROOTS = [[0, 0, 0], [1, 1, 1.8412], [2, 1, 3.0542], [0, 1, 3.8317], [3, 1, 4.2012],
  [4, 1, 5.3176], [1, 2, 5.3314], [5, 1, 6.4156], [2, 2, 6.7061], [0, 2, 7.0156]]
const C0 = 582 // m/s at T = 844 K, the opening's heat 0.06

function gasModes(p) {
  const modes = []
  for (const [n, q, j] of ROOTS) {
    // Normalize the radial shape by its largest magnitude on [0, 1].
    let peak = 0
    for (let k = 0; k <= 200; k++) peak = Math.max(peak, Math.abs(j ? bessel(n, j * k / 200) : 1))
    for (let mz = 0; mz <= p.mzMax; mz++) {
      if (!j && !mz) continue
      const f = C0 / (2 * Math.PI) * Math.hypot(j / p.R, mz * Math.PI / SPAN)
      if (f > p.maxHz) continue
      const orients = n ? [0, 1] : [0]
      for (const o of orients) {
        const u = stream(hash(n, q, mz, o, 0x6a))
        const split = n ? (o ? 1 : -1) * (p.split[0] + (p.split[1] - p.split[0]) * u()) / 2 : 0
        modes.push({kind: 'gas', n, q, mz, o, f0: f * (1 + split), Q: p.Q,
          shape(x, y, z) {
            const rho = Math.min(1, Math.hypot(x, y) / wallRadius(z)), phi = Math.atan2(y, x)
            const radial = j ? bessel(n, j * rho) / peak : 1
            return radial * Math.cos(n * phi - o * Math.PI / (2 * Math.max(1, n))) * Math.cos(mz * Math.PI * axial(z))
          }})
      }
    }
  }
  return modes
}

function shellModes(p) {
  const modes = []
  const f0 = p.h * p.cp / (4 * Math.sqrt(3) * Math.PI * p.R * p.R), ring = p.cp / (2 * Math.PI * p.R)
  for (let m = 1; m <= p.mMax; m++) {
    const l2 = (m * Math.PI * p.R / SPAN) ** 2
    for (let n = p.nMin; n <= p.nMax; n++) {
      const f = Math.hypot(f0 * n * (n * n - 1) / Math.sqrt(n * n + 1), ring * l2 / (n * n + l2))
      if (f > p.maxHz) continue
      const t60 = Math.min(p.t60.max, Math.max(p.t60.min, p.t60.at300 * (300 / f) ** p.t60.exp))
      const u = stream(hash(n, m, 0x51))
      const split = p.split[0] + (p.split[1] - p.split[0]) * u()
      for (const o of n ? [0, 1] : [0]) {
        const phase = o * Math.PI / (2 * Math.max(1, n))
        modes.push({kind: 'shell', n, m, o, f0: f * (1 + (n ? (o - .5) * split : 0)), t60,
          shape: (phi, z) => Math.cos(n * phi - phase) * Math.sin(m * Math.PI * axial(z))})
      }
    }
  }
  return modes
}

// Half-sine contact spectrum, 1 at DC.
function contact(f, T) {
  const x = 2 * f * T
  if (Math.abs(1 - x) < 1e-6) return Math.PI / 4
  return Math.abs(Math.cos(Math.PI * f * T) / (1 - x * x))
}

module.exports = function vessel(scene, L, R, params) {
  const N = 13 * RATE, TICKS = 13 * 96
  const gp = params.gas, sp = params.shell
  const gas = gp ? gasModes(gp) : [], shell = sp ? shellModes(sp) : []
  const G = gas.length, S = shell.length, M = G + S
  const heat = control(scene, 'heat'), inside = insideness(scene)
  // Low layer (engines/low.js): computed first so its wall pressure can
  // buffet the shell. Each shell mode sees a fixed random projection of the
  // turbulent wall field.
  const low = params.low ? require('./low.js')(scene, params.low) : null
  const project = shell.map((_, k) => (stream(hash(k, 0x3c))() < .5 ? -1 : 1) * (.5 + .5 * stream(hash(k, 0x3d))()))

  // --- Heat release per tick: coherent sum S_g, variance V_g, burning B.
  const coh = gas.map(() => new Float64Array(TICKS + 1)), vari = gas.map(() => new Float64Array(TICKS + 1))
  const burning = new Float64Array(TICKS + 1)
  for (const f of scene.flashes) {
    if (f.hot > .5 || !G) continue // escaped embers burn outside the glass
    const volatility = stream(hash(f.id, 0x7e))()
    const psi = gas.map(m => m.shape(f.x, f.y, f.z))
    for (let k = f.frame; k <= TICKS; k++) {
      const q = glow((k - f.frame) / 96 + .005, volatility)
      if (k - f.frame > 8 && q < .01) break
      burning[k] += q
      for (let g = 0; g < G; g++) { coh[g][k] += q * psi[g]; vari[g][k] += q * q * psi[g] * psi[g] }
    }
  }
  // Gas temperature and sound speed per tick.
  const ratio = new Float64Array(TICKS + 1), heatS = new Float64Array(TICKS + 1)
  if (gp) {
    let warm = scene.frames[0].heat
    for (let k = 0; k <= TICKS; k++) {
      warm += (scene.frames[k].heat - warm) / (gp.temp.smooth * 96)
      heatS[k] = warm
      ratio[k] = 20.05 * Math.sqrt(gp.temp.T0 + gp.temp.dT * warm) / C0
    }
  }

  // --- Strike impulses, sorted by sample.
  const kicks = []
  for (const s of scene.strikes) {
    const seed = hash(s.id, s.frame, 0x0a), u = stream(seed)
    const at = onsetOf(s.frame, seed)
    if (at >= N) continue
    const J = (.65 + .75 * u()) * (1 + s.pressure)
    const phi = Math.atan2(s.y, s.x)
    const w = new Float64Array(M)
    for (let g = 0; g < G; g++) w[g] = gp.kick * J * gas[g].shape(s.x, s.y, s.z)
    for (let k = 0; k < S; k++) w[G + k] = sp.J * J * shell[k].shape(phi, s.z) * contact(shell[k].f0, sp.contact)
    kicks.push({at, w})
  }
  kicks.sort((a, b) => a.at - b.at)

  // --- Coupling through the wall: overlap of gas pressure and shell shape.
  const pairs = []
  if (G && S && params.kappa) {
    const grid = []
    for (let a = 0; a < 48; a++) for (let b = 0; b < 24; b++) {
      const phi = 2 * Math.PI * (a + .5) / 48, zeta = (b + .5) / 24, z = -1.354 - SPAN * zeta
      const Rw = wallRadius(z) * .999
      grid.push([Rw * Math.cos(phi), Rw * Math.sin(phi), z, phi])
    }
    const gv = gas.map(m => grid.map(([x, y, z]) => m.shape(x, y, z)))
    const sv = shell.map(m => grid.map(([, , z, phi]) => m.shape(phi, z)))
    const norm = v => Math.sqrt(v.reduce((s, x) => s + x * x, 0)) || 1
    for (let g = 0; g < G; g++) for (let k = 0; k < S; k++) {
      if (Math.abs(gas[g].f0 - shell[k].f0) / shell[k].f0 > .4) continue
      let dot = 0
      for (let i = 0; i < grid.length; i++) dot += gv[g][i] * sv[k][i]
      const overlap = dot / (norm(gv[g]) * norm(sv[k]))
      if (Math.abs(overlap) > .05) pairs.push([g, G + k, params.kappa * overlap])
    }
  }

  // --- Pickups. Gas: four points in the bulb and the camera's own position
  // while inside. Shell: four points round the nozzle wall, two on the far
  // bulb, and the hull mount (structure-borne, inside only).
  const gasPts = [[0, 0, -1.60], [.22, 0, -1.80], [-.11, .19, -1.80], [-.11, -.19, -1.80]]
  const nz = -2.08, nr = wallRadius(nz), bz = -1.70, br = wallRadius(bz)
  const shellPts = [.6, 2.5, 3.8, 5.7].map(a => [nr * Math.cos(a), nr * Math.sin(a), nz])
    .concat([1.1, 4.2].map(a => [br * Math.cos(a), br * Math.sin(a), bz]))
  const mount = [0, -nr, nz]
  const corner = sp?.corner ?? 800, radiation = f => f / (f + corner)
  const W = [] // [point, weights over all modes, destination]
  for (const p of gasPts) W.push({p, w: Float64Array.from([...gas.map(m => m.shape(...p)), ...shell.map(() => 0)])})
  for (const p of shellPts) W.push({p, w: Float64Array.from([...gas.map(() => 0),
    ...shell.map(m => params.shellMix * m.shape(Math.atan2(p[1], p[0]), p[2]) * radiation(m.f0))])})
  const camera = Float64Array.from([...gas.map(m => m.shape(0, 0, -2.19)), ...shell.map(() => 0)])
  const hull = Float64Array.from([...gas.map(() => 0),
    ...shell.map(m => params.shellMix * m.shape(Math.atan2(mount[1], mount[0]), mount[2]) * radiation(m.f0))])
  const outs = W.map(() => new Float32Array(N)), direct = new Float32Array(N)

  // --- Integrate. Two-pole resonators with per-sample coefficients; inputs
  // carry the sample's force times dt^2 (sin w / w), so an impulse J rings
  // at amplitude J for every mode.
  const y1 = new Float64Array(M), y2 = new Float64Array(M), energy = new Float64Array(M)
  const gain = new Float64Array(G), input = new Float64Array(M)
  const noise = Array.from({length: M}, (_, i) => gaussian(hash(i, M, 0x91)))
  const fb = gp?.feedback, delay = fb ? new Float64Array(4096) : null
  let lastT = 0, next = 0
  const r0 = new Float64Array(M), w0 = Float64Array.from([...gas, ...shell].map(m => 2 * Math.PI * m.f0 / RATE))
  for (let k = 0; k < S; k++) r0[G + k] = Math.exp(-6.91 / (shell[k].t60 * RATE))
  let activity = 0
  const peakEnergy = new Float64Array(G) // diagnostic, returned
  for (let i = 0; i < (M ? N : 0); i++) {
    const tick = Math.floor(i / 500), u = (i - tick * 500) / 500
    const lerp = a => a[tick] + u * (a[tick + 1] - a[tick])
    input.fill(0)
    while (next < kicks.length && kicks[next].at === i) {
      const w = kicks[next++].w
      for (let j = 0; j < M; j++) input[j] += w[j]
    }
    for (const [a, b, c] of pairs) { input[a] += c * w0[a] * y1[b]; input[b] += c * w0[b] * y1[a] }
    const h = heat[i]
    activity += ((tick < TICKS ? scene.flashCount[tick] : 0) - activity) / (.25 * RATE)

    // Gas.
    let Tnow = 0
    if (G) {
      const cr = lerp(ratio), hs = lerp(heatS), B = lerp(burning)
      const base = Math.min(gp.base.cap, gp.base.g * (Math.max(1e-6, hs) / .08) ** gp.base.slope)
      if (fb) {
        // Pressure at the burning embers' centroid, delayed by tau.
        let pc = 0
        if (B > 1e-6) for (let g = 0; g < G; g++) pc += lerp(coh[g]) / B * y1[g]
        delay[i & 4095] = pc
        const tau = Math.min(4000, Math.round(fb.tau0 * Math.sqrt(.12 / Math.max(.03, hs)) * RATE))
        Tnow = Math.tanh(fb.beta * delay[(i - tau) & 4095])
      }
      const dT = Tnow - lastT
      for (let g = 0; g < G; g++) {
        const w = w0[g] * cr, sw = Math.sin(w), f = w * RATE / (2 * Math.PI)
        const damp = Math.PI * f / gas[g].Q, rp = Math.exp(-damp / RATE)
        let rate = -damp
        if (!fb) {
          gain[g] += (Math.abs(lerp(coh[g])) / gp.S0 - gain[g]) / (.06 * RATE)
          rate = Math.min(40, damp * ((gain[g] + base) * Math.max(0, 1 - energy[g] / (gp.A * gp.A)) - 1))
        } else {
          rate = Math.min(40, damp * (base * Math.max(0, 1 - energy[g]) - 1))
          // Force K S_g dT/dt; as a resonator input that is K S_g dT / omega.
          // Loop gain at resonance ~ K B psi^2 beta Q / omega: K = 2 puts the
          // threshold near 40 burning embers at 500 Hz.
          input[g] += fb.k * lerp(coh[g]) * dT / (2 * Math.PI * f)
        }
        const r = Math.exp(rate / RATE)
        const level = gp.kf * Math.sqrt(lerp(vari[g])) + gp.kb * Math.sqrt(Math.max(0, h))
        input[g] = sw * (input[g] + Math.sqrt(1 - rp * rp) * level * noise[g]())
        const y = 2 * r * Math.cos(w) * y1[g] - r * r * y2[g] + input[g]
        y2[g] = y1[g]; y1[g] = y
        energy[g] += (y * y - energy[g]) / (.03 * RATE)
        if (energy[g] > peakEnergy[g]) peakEnergy[g] = energy[g]
      }
    }
    lastT = Tnow
    // Shell.
    for (let k = G; k < M; k++) {
      const w = w0[k], sw = Math.sin(w), r = r0[k]
      let bow = sp.bow ? sp.bow * Math.sqrt(Math.max(0, h) + .002 * activity) * Math.sqrt(1 - r * r) * noise[k]() : 0
      if (low) bow += params.low.drive * low.wall[i] * project[k - G] * Math.sqrt(1 - r * r)
      const y = 2 * r * Math.cos(w) * y1[k] - r * r * y2[k] + sw * (input[k] + bow)
      y2[k] = y1[k]; y1[k] = y
    }
    for (let p = 0; p < W.length; p++) {
      const w = W[p].w
      let s = 0
      for (let j = 0; j < M; j++) s += w[j] * y1[j]
      outs[p][i] = s
    }
    let c = 0
    for (let j = 0; j < M; j++) c += (camera[j] * .6 + hull[j] * .55) * y1[j]
    direct[i] = inside[i] * c
  }
  if (!direct.every(Number.isFinite)) throw Error('vessel: unstable integration')
  if (M) {
    for (let p = 0; p < W.length; p++) radiate(scene, L, R, outs[p], W[p].p)
    for (let i = 0; i < N; i++) { L[i] += direct[i]; R[i] += direct[i] }
  }
  if (low) {
    // Balance: lowMix is the low layer's 0-5 s RMS over the rest of the
    // vessel's (1 = equal RMS). With no modes it is an absolute gain.
    const rms = x => { let e = 0; for (let i = 0; i < 5 * RATE; i++) e += x[i] * x[i]; return Math.sqrt(e / (5 * RATE)) }
    const upper = M ? Math.sqrt(outs.reduce((a, o) => a + rms(o) ** 2, 0) / outs.length + rms(direct) ** 2) : 1
    const g = params.lowMix * upper / (rms(low.core) || 1)
    // The hull carries the core to the camera whatever its position (as the
    // film's throat does); the throat and two bulb points radiate it and the jet.
    for (let i = 0; i < N; i++) { const v = .7 * g * low.core[i]; L[i] += v; R[i] += v }
    const at = (x, k) => { const d = new Float32Array(N); for (let i = 0; i < N; i++) d[i] = g * x[i] * k; return d }
    radiate(scene, L, R, at(low.core, .5), [0, 0, -2.1])
    radiate(scene, L, R, at(low.jetL, 1), [.15, .05, -1.95])
    radiate(scene, L, R, at(low.jetR, 1), [-.15, -.05, -1.95])
  }

  // Unresonated turbulent breath of the gas (bloom variant's bed).
  if (gp?.hiss) {
    for (const [k, p] of [[0, [.15, .05, -1.75]], [1, [-.15, -.05, -1.75]]]) {
      const n = scene.band(0x4a5 + k, 200, 3000), dry = new Float32Array(N)
      for (let i = 0; i < N; i++) dry[i] = gp.hiss * Math.sqrt(Math.max(0, heat[i])) * n()
      radiate(scene, L, R, dry, p)
    }
  }
  // Gas vented behind an impact: a short hiss starting 3-11 ms after contact.
  if (sp?.vent) {
    for (const s of scene.strikes) {
      const seed = hash(s.id, s.frame, 0x0a), at = onsetOf(s.frame, seed)
      if (at >= N) continue
      const v = scene.band(seed ^ 0x253, 1500, 4400), dry = new Float32Array(Math.round(.09 * RATE))
      for (let i = 0; i < dry.length; i++) {
        const t = i / RATE
        dry[i] = sp.vent * sp.J * v() * scene.rise(.003, .011, t) * Math.exp(-53 * t) * (1 - scene.rise(.063, .09, t))
      }
      scene.spatialVoice(L, R, dry, at, s.position, s.reference)
    }
  }
  return {gas: gas.map((m, g) => ({n: m.n, q: m.q, mz: m.mz, f0: m.f0, peakRms: Math.sqrt(peakEnergy[g])}))}
}
module.exports.gasModes = gasModes
module.exports.shellModes = shellModes
