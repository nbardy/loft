// Singing quartz. The vessel is a thin fused-quartz shell: R = 0.43 m,
// h = 6 mm, plate wave speed 5.9 km/s, ring frequency c/(2 pi R) = 2.18 kHz.
// Cylindrical-shell modes (n lobes round, m half-waves along 0.845 m):
//   f^2 = fb^2 + fs^2,  fb = 8.8 Hz n(n^2-1)/sqrt(n^2+1)   (bending)
//   fs = 2184 Hz lambda^2/(n^2+lambda^2), lambda = m pi R/L (stretching)
// m = 1 gives 289, 325, 336, 433, 484, 556, 703, 846, 869, 1053, 1256 Hz...
// Each n is a degenerate cos/sin pair. Imperfect glass splits the pair by
// 0.15-0.4 %, so the pair beats at 0.4-3 Hz: the shimmer. Only contact
// excites the shell: a flash heats the glass over 22 ms, which cannot reach
// a 289 Hz mode. An ember strike is a 0.5 ms half-sine force at its
// azimuth and height; it rings every mode by its shape there.
const {RATE, wallRadius, axial, hash, stream, onsetOf, radiate, insideness} = require('./common.js')

const F0 = 8.8, RING = 2184, LONG = .845, RADIUS = .43

function shellModes() {
  const modes = []
  for (const [m, top] of [[1, 14], [2, 10]]) {
    const lambda2 = (m * Math.PI * RADIUS / LONG) ** 2
    for (let n = 2; n <= top; n++) {
      const fb = F0 * n * (n * n - 1) / Math.sqrt(n * n + 1)
      const fs = RING * lambda2 / (n * n + lambda2)
      const f = Math.hypot(fb, fs)
      const u = stream(hash(n, m, 0x51))
      const split = .0015 + .0025 * u()
      // Mount and gas loading: T60 2.2 s at 300 Hz, shorter with frequency.
      const t60 = Math.min(2.6, Math.max(.4, 2.2 * Math.sqrt(300 / f)))
      for (const [phase, k] of [[0, -.5], [Math.PI / 2, .5]])
        modes.push({n, m, phase, f: f * (1 + k * split), t60})
    }
  }
  return modes
}

// Spectrum of a half-sine contact of duration T at f, normalized to 1 at DC.
function contact(f, T) {
  const x = 2 * f * T
  if (Math.abs(1 - x) < 1e-6) return Math.PI / 4
  return Math.abs(Math.cos(Math.PI * f * T) / (1 - x * x))
}

module.exports = function quartz(scene, L, R) {
  const modes = shellModes(), N = 13 * RATE
  const shape = (mode, phi, z) => Math.cos(mode.n * phi - mode.phase) * Math.sin(mode.m * Math.PI * axial(z))
  // Below coincidence a bending mode radiates weakly; efficiency rises with f.
  const radiation = f => f / (f + 800)

  // Impulses into each oscillator, sorted by sample.
  const kicks = []
  for (const s of scene.strikes) {
    const seed = hash(s.id, s.frame, 0x0a)
    const u = stream(seed)
    const phi = Math.atan2(s.y, s.x)
    // Ember momentum varies with its lunge; chamber pressure stiffens it.
    const J = (.65 + .75 * u()) * (1 + s.pressure)
    kicks.push({at: onsetOf(s.frame, seed), phi, z: s.z, J})
  }
  kicks.sort((a, b) => a.at - b.at)

  const coef = modes.map(mode => {
    const w = 2 * Math.PI * mode.f / RATE, r = Math.exp(-6.91 / (mode.t60 * RATE))
    return {a1: 2 * r * Math.cos(w), a2: -r * r, norm: Math.sin(w), w: contact(mode.f, .0005)}
  })

  // Four pickup points round the nozzle wall next to the camera and two on
  // the far bulb. A hull pickup on the nozzle mount carries the same modes
  // as structure-borne vibration while the camera is still mounted inside.
  const points = []
  const nozzleZ = -2.08, nozzleR = wallRadius(nozzleZ), bulbZ = -1.70, bulbR = wallRadius(bulbZ)
  for (const a of [.6, 2.5, 3.8, 5.7]) points.push([nozzleR * Math.cos(a), nozzleR * Math.sin(a), nozzleZ])
  for (const a of [1.1, 4.2]) points.push([bulbR * Math.cos(a), bulbR * Math.sin(a), bulbZ])
  const mount = [nozzleR * Math.cos(-Math.PI / 2), nozzleR * Math.sin(-Math.PI / 2), nozzleZ]
  const pickups = [...points, mount]
  const weights = pickups.map(([x, y, z]) => modes.map(mode =>
    shape(mode, Math.atan2(y, x), z) * radiation(mode.f)))

  const outs = pickups.map(() => new Float32Array(N))
  const y1 = new Float64Array(modes.length), y2 = new Float64Array(modes.length)
  const input = new Float64Array(modes.length)
  let next = 0
  for (let i = 0; i < N; i++) {
    input.fill(0)
    while (next < kicks.length && kicks[next].at === i) {
      const k = kicks[next++]
      for (let j = 0; j < modes.length; j++)
        input[j] += k.J * shape(modes[j], k.phi, k.z) * coef[j].w * coef[j].norm
    }
    if (next < kicks.length && kicks[next].at < i) throw Error('Unsorted strike impulses')
    for (let j = 0; j < modes.length; j++) {
      const c = coef[j], y = c.a1 * y1[j] + c.a2 * y2[j] + input[j]
      y2[j] = y1[j]; y1[j] = y
    }
    for (let p = 0; p < pickups.length; p++) {
      const w = weights[p]
      let s = 0
      for (let j = 0; j < modes.length; j++) s += w[j] * y1[j]
      outs[p][i] = s
    }
  }
  for (let p = 0; p < points.length; p++) radiate(scene, L, R, outs[p], points[p])
  const inside = insideness(scene), hull = outs[points.length]
  for (let i = 0; i < N; i++) {
    const v = .55 * inside[i] * hull[i]
    L[i] += v
    R[i] += v
  }
}
