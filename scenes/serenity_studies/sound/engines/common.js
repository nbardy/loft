// Shared physical quantities for the firefly engines. Geometry is read from
// scenes/orbital_burn/fireflies.js position(): station s = -z, the glass
// radius narrows from 0.433 m at the closed top to the nozzle at s = 2.199.
const {RATE} = require('../film.js')

const TOP = -1.354, THROAT = -2.199, SPAN = .845
const clamp = x => Math.min(1, Math.max(0, x))
const axial = z => clamp((-z - 1.354) / SPAN)
function wallRadius(z) {
  const u = axial(z)
  return .433 - .075 * u - .264 * u * u
}

// Deterministic integer hash and uniform stream, independent of call order.
function hash(...values) {
  let h = 0x811c9dc5
  for (const v of values) {
    h = Math.imul(h ^ (v | 0), 0x01000193)
    h ^= h >>> 15
    h = Math.imul(h, 0x2c1b3c6d)
    h ^= h >>> 12
  }
  return h >>> 0
}
function stream(seed) {
  let s = seed >>> 0 || 1
  return () => {
    s ^= s << 13; s >>>= 0
    s ^= s >>> 17
    s ^= s << 5; s >>>= 0
    return s / 4294967296
  }
}

// Gaussian white noise from a seeded stream (Box-Muller, one value per call).
function gaussian(seed) {
  const u = stream(seed)
  return () => Math.sqrt(-2 * Math.log(1 - u())) * Math.cos(2 * Math.PI * u())
}

// The ember's light pulse from fireflies.js: a 22 ms rise, held until 46 ms,
// then a decay of 6 to 9 per second set by its volatility.
function glow(age, volatility) {
  if (age < 0) return 0
  const s = clamp(age / .022)
  return s * s * (3 - 2 * s) * Math.exp(-Math.max(0, age - .046) * (6 + 3 * volatility))
}

// Sample at which a tick's event begins. The GPU tick is 10.4 ms long; the
// shipped score dithers inside it so a synchronized flash is not one sample.
const onsetOf = (frame, seed) => frame * 500 + Math.floor((seed & 511) * 500 / 512)

// A fixed point in the ship, heard by the moving camera for the whole chamber
// cue. The propagator takes one reference radius, so the ratio of distance
// gains is applied to the dry signal between 96 Hz knots, as the shipped
// iris ports do. dry must be 13 s long.
function radiate(scene, L, R, dry, [px, py, pz]) {
  const {frames, listener, spatialVoice} = scene
  if (dry.length !== 13 * RATE) throw RangeError('radiate expects a 13 s dry signal')
  const r = frames[0].head.reference
  let gain = 1
  for (let i = 0; i < dry.length; i += 500) {
    const {head} = frames[i / 500 + 1]
    const [x, y, d] = head.at(px, py, pz), d2 = x * x + y * y + d * d, ref = head.reference
    const next = ref / r * Math.sqrt((r * r + d2) / (ref * ref + d2))
    for (let j = 0; j < 500; j++) dry[i + j] *= gain + (next - gain) * j / 500
    gain = next
  }
  for (let i = 0; i < 700; i++) dry[dry.length - 1 - i] *= scene.rise(0, 700, i)
  spatialVoice(L, R, dry, 0, t => listener(t).at(px, py, pz), r)
}

// Per-sample control from the 96 Hz frames, linearly interpolated.
function control(scene, key) {
  const out = new Float32Array(13 * RATE), {frames} = scene
  for (let i = 0; i < out.length; i++) {
    const tick = Math.floor(i / 500), u = (i - tick * 500) / 500
    out[i] = frames[tick][key] + u * (frames[tick + 1][key] - frames[tick][key])
  }
  return out
}

// How much of the camera's pickup is still inside the bulb, per sample.
function insideness(scene) {
  const out = new Float32Array(13 * RATE), {frames} = scene
  for (let i = 0; i < out.length; i++) {
    const tick = Math.floor(i / 500), u = (i - tick * 500) / 500
    out[i] = frames[tick].head.inside + u * (frames[tick + 1].head.inside - frames[tick].head.inside)
  }
  return out
}

module.exports = {RATE, TOP, THROAT, SPAN, clamp, axial, wallRadius, hash, stream, gaussian,
  glow, onsetOf, radiate, control, insideness}
