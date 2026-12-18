// Ember fizz: the shipped flash grain's band noise without its pitched
// cavity chirp. Same seeds, onsets, positions, density normalization and
// level as film.js emberGrain, so the 1-6.7 kHz spray that kept the escape
// cue's mono fold-down filled is back at the shipped level, and nothing
// pitched is added. Round 2 mixes it outside the engine's loudness gain.
const {band, rise, mixSpatial} = require('../film.js')

function density(values, frame) {
  let sum = 0
  for (let k = Math.max(0, frame - 2); k <= frame + 2; k++) sum += values[k]
  return sum
}

module.exports = function fizz(scene, L, R) {
  for (const {frame, id, hot, position, reference} of scene.flashes) {
    const seed = Math.imul(id, 0x9e3779b1) ^ Math.imul(frame, 0x85ebca6b)
    const onset = frame * 500 + Math.floor((seed & 511) * 500 / 512)
    const level = .036 / Math.sqrt(1 + .205 * density(scene.flashCount, frame))
    const grit = (seed >>> 9) / 8388608
    const spray = band(seed, 1060 + 980 * grit, 4900 + 1800 * hot + 900 * grit)
    const gain = level * (.48 + grit * grit + .38 * hot)
    const cool = Math.exp(-1 / (48000 * (.004 + .004 * hot + .002 * grit)))
    const snap = cool ** 5
    const dry = new Float32Array(1440)
    let tail = 1, edge = 1
    for (let i = 0; i < dry.length; i++) {
      dry[i] = gain * spray() * (.43 * tail + edge) * rise(0, 16, i) * (1 - rise(1152, 1440, i))
      tail *= cool
      edge *= snap
    }
    mixSpatial(L, R, dry, onset, position, reference)
  }
}
