// Thermoacoustic vessel. The sealed bulb is a hot-gas cavity, ~0.85 m long
// and ~0.36 m in radius where the embers burn. Its acoustic modes, with
// sound speed c = 20.05 sqrt(T):
//   axial      f = m c / (2 L)                    m = 1, 2
//   transverse f = j' c / (2 pi R)                j'11 = 1.841, j'21 = 3.054
//   radial     f = 3.832 c / (2 pi R)
//   mixed      f = sqrt(f11^2 + f_axial1^2)
// The gas warms with the swarm's light: T = 700 K + 2400 K * heat, heat
// smoothed over 0.8 s, so c rises from ~580 to ~700 m/s and the modes rise
// about three semitones as the chamber heats (first axial 344 -> 410 Hz).
// Heat release drives each mode (Rayleigh): burning embers add turbulent
// noise with variance sum q_f^2 psi_m(x_f)^2. When the heat release is in
// step, the sum S_m = sum q_f psi_m(x_f) is large and the mode gains energy
// faster than the walls take it away: damping (pi f / Q)(1 - G), G = |S|/60,
// saturating as amplitude approaches 1 (van der Pol). The synchronized
// burst on the axis pumps the radial mode (J0 = 1 there); as the ignition
// front reaches the glass the transverse modes (J1 peaks at the wall) take
// over. The camera sits in the nozzle inside this field.
const {RATE, TOP, SPAN, axial, wallRadius, hash, stream, gaussian, glow, insideness, radiate} = require('./common.js')

const LONG = SPAN, RAD = .36, Q = 35
function bessel(n, x) {
  let term = (x / 2) ** n, sum = 0
  for (let k = 1; k <= n; k++) term /= k
  for (let k = 0; k < 20; k++) {
    sum += term
    term *= -(x * x / 4) / ((k + 1) * (k + 1 + n))
  }
  return sum
}
const J0MAX = 1, J1MAX = bessel(1, 1.841), J2MAX = bessel(2, 3.054)

// Each entry: frequency at sound speed c, and pressure shape at a point.
const MODES = [
  {name: 'axial 1', f: c => c / (2 * LONG), psi: (rho, phi, z) => Math.cos(Math.PI * axial(z))},
  {name: 'axial 2', f: c => c / LONG, psi: (rho, phi, z) => Math.cos(2 * Math.PI * axial(z))},
  {name: '1,1 cos', f: c => 1.841 * c / (2 * Math.PI * RAD), psi: (rho, phi) => bessel(1, 1.841 * rho) / J1MAX * Math.cos(phi)},
  {name: '1,1 sin', f: c => 1.0031 * 1.841 * c / (2 * Math.PI * RAD), psi: (rho, phi) => bessel(1, 1.841 * rho) / J1MAX * Math.sin(phi)},
  {name: '2,1 cos', f: c => 3.054 * c / (2 * Math.PI * RAD), psi: (rho, phi) => bessel(2, 3.054 * rho) / J2MAX * Math.cos(2 * phi)},
  {name: '2,1 sin', f: c => 1.0024 * 3.054 * c / (2 * Math.PI * RAD), psi: (rho, phi) => bessel(2, 3.054 * rho) / J2MAX * Math.sin(2 * phi)},
  {name: '0,1', f: c => 3.832 * c / (2 * Math.PI * RAD), psi: rho => bessel(0, 3.832 * rho) / J0MAX},
  {name: '1,1,1', f: c => Math.hypot(1.841 * c / (2 * Math.PI * RAD), c / (2 * LONG)),
   psi: (rho, phi, z) => bessel(1, 1.841 * rho) / J1MAX * Math.cos(phi - .9) * Math.cos(Math.PI * axial(z))},
]

function shape(mode, x, y, z) {
  const rho = Math.min(1, Math.hypot(x, y) / wallRadius(z))
  return mode.psi(rho, Math.atan2(y, x), z)
}

module.exports = function thermoacoustic(scene, L, R) {
  const N = 13 * RATE, TICKS = 13 * 96, M = MODES.length
  // Heat release at tick resolution: coherent sum and incoherent variance.
  const S = MODES.map(() => new Float64Array(TICKS + 1)), V = MODES.map(() => new Float64Array(TICKS + 1))
  const sources = []
  for (const f of scene.flashes) {
    if (f.hot > .5) continue // escaped embers burn outside the glass
    const volatility = stream(hash(f.id, 0x7e))()
    sources.push({frame: f.frame, volatility, psi: MODES.map(m => shape(m, f.x, f.y, f.z))})
  }
  for (const src of sources) {
    for (let k = src.frame; k <= TICKS; k++) {
      const q = glow((k - src.frame) / 96 + .005, src.volatility)
      if (k - src.frame > 8 && q < .01) break
      for (let m = 0; m < M; m++) { S[m][k] += q * src.psi[m]; V[m][k] += q * q * src.psi[m] ** 2 }
    }
  }
  // Strikes slap the gas at the wall: a short coherent kick at the wall shape.
  const kicks = MODES.map(() => new Float64Array(N))
  for (const s of scene.strikes) {
    const u = stream(hash(s.id, s.frame, 0x3a))
    const at = s.frame * 500 + Math.floor(500 * u())
    if (at >= N) continue
    const J = .6 + .8 * u()
    for (let m = 0; m < M; m++) kicks[m][at] += J * shape(MODES[m], s.x, s.y, s.z)
  }

  // Gas temperature lags the light by 0.8 s.
  const heat = new Float64Array(TICKS + 1)
  let warm = scene.frames[0].heat
  for (let k = 0; k <= TICKS; k++) { warm += (scene.frames[k].heat - warm) / (.8 * 96); heat[k] = warm }

  const noise = MODES.map((_, m) => gaussian(hash(m, 0x91)))
  const out = MODES.map(() => new Float32Array(N))
  for (let m = 0; m < M; m++) {
    const mode = MODES[m], o = out[m], n = noise[m], kick = kicks[m]
    let y1 = 0, y2 = 0, energy = 0, gain = 0
    for (let i = 0; i < N; i++) {
      const tick = Math.floor(i / 500), u = (i - tick * 500) / 500
      const lerp = a => a[tick] + u * (a[tick + 1] - a[tick])
      const T = 700 + 2400 * lerp(heat), c = 20.05 * Math.sqrt(T)
      const f = mode.f(c), w = 2 * Math.PI * f / RATE
      // Rayleigh gain follows the coherent heat release within 60 ms.
      gain += (Math.abs(lerp(S[m])) / 60 - gain) / (.06 * RATE)
      const drive = gain * Math.max(0, 1 - energy)
      const sigma = Math.min(40, Math.PI * f / Q * (drive - 1)) // growth rate, 1/s
      const r = Math.exp(sigma / RATE), r0 = Math.exp(-Math.PI * f / Q / RATE)
      // Turbulent heat release from every burning ember plus the steady glow.
      // Linear response stays ~10 dB under the limit cycle in a burst and
      // ~40 dB under it from the steady glow alone.
      const level = Math.sqrt(lerp(V[m]) + 2 * lerp(heat))
      const x = Math.sin(w) * (Math.sqrt(1 - r0 * r0) * .07 * level * n() + .04 * kick[i])
      const y = 2 * r * Math.cos(w) * y1 - r * r * y2 + x
      y2 = y1; y1 = y
      energy += (y * y - energy) / (.03 * RATE)
      o[i] = y
    }
  }
  // Pressure in the field at four points in the bulb and at the camera.
  const points = [[0, 0, -1.60], [.22, 0, -1.80], [-.11, .19, -1.80], [-.11, -.19, -1.80]]
  for (const p of points) {
    const w = MODES.map(m => shape(m, ...p)), dry = new Float32Array(N)
    for (let i = 0; i < N; i++) {
      let s = 0
      for (let m = 0; m < M; m++) s += w[m] * out[m][i]
      dry[i] = .5 * s
    }
    radiate(scene, L, R, dry, p)
  }
  const at = MODES.map(m => shape(m, 0, 0, -2.19)), inside = insideness(scene)
  for (let i = 0; i < N; i++) {
    let s = 0
    for (let m = 0; m < M; m++) s += at[m] * out[m][i]
    L[i] += .6 * inside[i] * s
    R[i] += .6 * inside[i] * s
  }
}
module.exports.MODES = MODES
module.exports.TOP = TOP
