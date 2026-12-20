// Spark discharges in a glass bottle. Each flash is a discharge that heats a
// thin channel in microseconds and launches an N-wave: overpressure falling
// linearly to an equal underpressure over T, rounded by absorption.
// T scales with energy^(1/3) (blast scaling); here 80-250 us, peaking near
// 3-7 kHz, and 400 us for the larger discharge of an ember meeting the
// glass. Quartz reflects almost all of it (Z ratio ~ 3e4; beta = 0.9 with
// scattering). Early reflections come from images of the source in the
// local wall: the vessel cross-section is treated as a square of half-width
// R(z), so lateral images sit at 2iR + (-1)^i r, plus the closed top at
// z = -1.354. Orders up to two: 18 paths per spark. Late energy follows
// Polack's model: exponentially decaying noise whose energy is the sum of
// spark energies, T60 = 0.161 V/(S a) = 0.35 s for V = 0.27 m^3,
// S = 2.5 m^2, a = 0.05. The critical distance sqrt(V/T60)*0.057 = 5 cm,
// so the camera is in the reverberant field; the tail is set 6 dB under
// the direct and early energy rather than the 18 dB over it that a bare
// diffuse field would give, a mixing choice. Escaped embers spark outside
// the glass: direct path only.
const {RATE, TOP, wallRadius, hash, stream, gaussian, onsetOf, radiate} = require('./common.js')

const BETA = .9, T60 = .35

function erf(x) {
  const s = Math.sign(x), a = Math.abs(x), t = 1 / (1 + .3275911 * a)
  const y = 1 - (((((1.061405429 * t - 1.453152027) * t) + 1.421413741) * t - .284496736) * t + .254829592) * t * Math.exp(-a * a)
  return s * y
}
const Phi = x => .5 * (1 + erf(x / Math.SQRT2))
const phi = x => Math.exp(-x * x / 2) / Math.sqrt(2 * Math.PI)

// N-wave of duration T convolved with a Gaussian of width s, in closed form.
function nwave(T, s) {
  const lead = Math.ceil(4 * s * RATE), n = Math.ceil(T * RATE) + 2 * lead
  const dry = new Float32Array(n)
  for (let i = 0; i < n; i++) {
    const t = (i - lead) / RATE, a = t / s, b = (t - T) / s
    const mass = Phi(a) - Phi(b)
    dry[i] = mass - 2 / T * (t * mass - s * (phi(b) - phi(a)))
  }
  return dry
}

function images(e) {
  const r = Math.hypot(e.x, e.y), Rw = wallRadius(e.z)
  const ux = r > 1e-4 ? e.x / r : 1, uy = r > 1e-4 ? e.y / r : 0
  const paths = []
  for (let i = -2; i <= 2; i++) for (let j = -2; j <= 2; j++) for (const cap of [0, 1]) {
    const order = Math.abs(i) + Math.abs(j) + cap
    if (order > 2) continue
    const u = 2 * i * Rw + (i & 1 ? -r : r), v = 2 * j * Rw
    const x = ux * u - uy * v, y = uy * u + ux * v
    const z = cap ? 2 * TOP - e.z : e.z
    paths.push({x, y, z, gain: BETA ** order})
  }
  return paths
}

module.exports = function spark(scene, L, R) {
  const N = 13 * RATE, energy = new Float64Array(N)
  const fire = (e, onset, T, amp, enclosed) => {
    if (onset >= N) return
    const dry = nwave(T, 14e-6)
    for (let i = 0; i < dry.length; i++) dry[i] *= amp
    const head = scene.frames[e.frame].head
    for (const p of enclosed ? images(e) : [{x: e.x, y: e.y, z: e.z, gain: 1}]) {
      const shot = p.gain === 1 ? dry : dry.map(v => v * p.gain)
      scene.spatialVoice(L, R, shot, onset, head.at(p.x, p.y, p.z), e.reference)
    }
    if (enclosed) energy[onset] += amp * amp * T * RATE
  }
  for (const f of scene.flashes) {
    const seed = hash(f.id, f.frame, 0x5a), u = stream(seed)
    const T = (80 + 170 * u()) * 1e-6
    fire(f, onsetOf(f.frame, seed), T, .5 + .5 * u(), f.hot < .5)
  }
  for (const s of scene.strikes) {
    const seed = hash(s.id, s.frame, 0xa5), u = stream(seed)
    fire(s, onsetOf(s.frame, seed), 400e-6 * (.8 + .4 * u()), 1.1 + .4 * u(), true)
  }
  // Diffuse tail at two points in the bulb, independent noise each.
  const decay = Math.exp(-6.91 / (T60 * RATE))
  for (const [k, p] of [[0, [.17, .05, -1.75]], [1, [-.17, -.05, -1.75]]]) {
    const n = gaussian(hash(k, 0x7a1)), dry = new Float32Array(N)
    let e = 0, lp = 0, hp = 0
    for (let i = 0; i < N; i++) {
      e = e * decay + energy[i]
      // Glass and gas absorb the top octave faster: roll off above ~6 kHz,
      // and the bulb supports little below its first mode near 340 Hz.
      const white = n()
      lp += .55 * (white - lp)
      hp += .045 * (lp - hp)
      // Gain 1.17 puts the tail's energy 6 dB under the direct and early
      // energy (about four N-wave energies T/3 after distance loss).
      dry[i] = 1.17 * Math.sqrt(e * (1 - decay)) * (lp - hp)
    }
    radiate(scene, L, R, dry, p)
  }
}
