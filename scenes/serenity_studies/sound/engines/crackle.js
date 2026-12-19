// Thermal fracture crackle. A flash heats an ember's crust faster than heat
// can diffuse into it; the crust spalls. Acoustic emission from cracking
// is crackling noise: crack energies follow a power law P(E) ~ E^-1.65
// (Gutenberg-Richter) and the cracks after a thermal shock follow Omori's
// law, rate ~ (c + t)^-p, c = 4 ms, p = 1.15, for 1.6 s while it cools.
// The mainshock waits for heat to reach the crust: 5-40 ms after the flash.
// One crack is a step in volume: a bipolar pulse of width 22 us * E^(1/3)
// (crack length ~ E^(1/3)) and peak ~ E^(1/3), then the freed flake rings
// briefly at 9 kHz * E^(-1/3), Q = 7. Large cracks are low pops, small
// ones are ticks. An ember striking the glass shatters: a cascade of 8-16
// cracks in 6 ms at five times the energy, with a short aftershock tail.
const {RATE, hash, stream, onsetOf} = require('./common.js')

const ALPHA = 1.65, CAP = 2000, C = .004, P = 1.15, HORIZON = 1.6

function pareto(u) {
  return Math.min(CAP, (1 - u) ** (-1 / (ALPHA - 1)))
}
function omori(u, horizon) {
  const a = C ** (1 - P), b = (C + horizon) ** (1 - P)
  return (a - u * (a - b)) ** (1 / (1 - P)) - C
}

function crack(energy) {
  const sigma = 22e-6 * Math.cbrt(energy) * RATE
  const f = 9000 / Math.cbrt(energy), w = 2 * Math.PI * f / RATE
  const decay = Math.exp(-w / (2 * 7))
  const ring = Math.ceil(5 * 7 / (Math.PI * f) * RATE)
  const half = Math.ceil(4 * sigma) + 1
  const dry = new Float32Array(2 * half + ring)
  const peak = Math.cbrt(energy)
  // Derivative of a Gaussian, peak normalized: zero mean, band-limited.
  for (let i = 0; i < 2 * half; i++) {
    const x = (i - half) / sigma
    dry[i] = -peak * x * Math.exp(.5 - x * x / 2)
  }
  // The flake rings from the moment the crack opens.
  let y1 = 0, y2 = 0
  const a1 = 2 * decay * Math.cos(w), a2 = -decay * decay
  for (let i = 0; i < dry.length - half; i++) {
    const x = i === 0 ? .6 * peak * Math.sin(w) : 0
    const y = a1 * y1 + a2 * y2 + x
    y2 = y1; y1 = y
    dry[half + i] += y
  }
  return dry
}

module.exports = function crackle(scene, L, R) {
  const voice = (onset, energy, ev) => {
    if (onset >= 13 * RATE) return
    scene.spatialVoice(L, R, crack(energy), onset, ev.position, ev.reference)
  }
  for (const f of scene.flashes) {
    const seed = hash(f.id, f.frame, 0xc2), u = stream(seed)
    const start = onsetOf(f.frame, seed)
    voice(start + Math.round((.005 + .035 * u()) * RATE), 20 * pareto(u()), f)
    const count = 6 + Math.floor(10 * u())
    for (let k = 0; k < count; k++) {
      const t = .005 + omori(u(), HORIZON)
      voice(start + Math.round(t * RATE), pareto(u()) * Math.exp(-t / .7), f)
    }
  }
  for (const s of scene.strikes) {
    const seed = hash(s.id, s.frame, 0x5c), u = stream(seed)
    const start = onsetOf(s.frame, seed)
    const cascade = 8 + Math.floor(9 * u())
    for (let k = 0; k < cascade; k++) voice(start + Math.round(.006 * u() * u() * RATE), 5 * pareto(u()), s)
    const tail = 4 + Math.floor(5 * u())
    for (let k = 0; k < tail; k++) {
      const t = .006 + omori(u(), .3)
      voice(start + Math.round(t * RATE), 2 * pareto(u()) * Math.exp(-t / .2), s)
    }
  }
}
