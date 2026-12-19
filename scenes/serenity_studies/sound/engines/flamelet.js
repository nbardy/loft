// Flamelet roar. Each flash is a small burning pocket whose heat release
// q(t) is the ember's own light pulse (22 ms rise, decay 6-9 /s). Burning
// gas radiates as a monopole, p ~ (gamma - 1)/(4 pi c^2 r) dq/dt. That has
// two parts. The mean pulse is smooth: one flamelet's dq/dt is a soft
// thump below ~40 Hz, and N flamelets lit in the same tick add coherently
// (amplitude ~ N), so the synchronized clock flash is a deep "whump". The
// wrinkled flame front fluctuates: band noise around a wrinkling frequency
// of 180-880 Hz scaled by q(t), which adds incoherently (~ sqrt N): the
// roar. An ember striking cold glass is quenched: q falls to zero over
// 6 ms, a smooth negative pressure bump, with a short puff of displaced
// gas. Under it all the swarm's steady glow is turbulent combustion whose amplitude follows
// the measured heat. Sources are pooled to 24 fixed points in the bulb (6
// azimuths x 2 radii x 2 heights), each heard along its own moving path.
const {RATE, wallRadius, hash, stream, glow, onsetOf, radiate, control} = require('./common.js')

const COHERENT = .0015, LENGTH = Math.round(.85 * RATE)

module.exports = function flamelet(scene, L, R) {
  const N = 13 * RATE
  const points = []
  for (const z of [-1.62, -1.90]) for (const rho of [.3, .75]) for (let k = 0; k < 6; k++) {
    const a = (k + (rho > .5 ? .5 : 0)) * Math.PI / 3, r = rho * wallRadius(z)
    points.push({p: [r * Math.cos(a), r * Math.sin(a), z], dry: new Float32Array(N)})
  }
  const nearest = (x, y, z) => {
    let best = points[0], d = Infinity
    for (const pt of points) {
      const e = (pt.p[0] - x) ** 2 + (pt.p[1] - y) ** 2 + (pt.p[2] - z) ** 2
      if (e < d) { d = e; best = pt }
    }
    return best.dry
  }
  for (const f of scene.flashes) {
    const seed = hash(f.id, f.frame, 0xf1), u = stream(seed)
    const volatility = stream(hash(f.id, 0x7e))()
    const fw = 180 + 700 * u()
    const wrinkle = scene.band(seed, .4 * fw, 2.5 * fw)
    const dry = nearest(f.x, f.y, f.z), start = onsetOf(f.frame, seed)
    let previous = 0
    for (let i = 0; i < LENGTH && start + i < N; i++) {
      const q = glow(i / RATE, volatility)
      dry[start + i] += q * wrinkle() + COHERENT * (q - previous) * RATE
      previous = q
    }
  }
  for (const s of scene.strikes) {
    const seed = hash(s.id, s.frame, 0x1f), u = stream(seed)
    const puff = scene.band(seed, 600, 3000), burning = .2 + .3 * u()
    const dry = nearest(s.x, s.y, s.z), start = onsetOf(s.frame, seed)
    // q falls from its burning level to zero over 6 ms (smoothstep), so
    // dq/dt is a smooth negative bump peaking at 1.5 x burning / 6 ms.
    for (let i = 0; i < RATE / 5 && start + i < N; i++) {
      const t = i / RATE, u = Math.min(1, t / .006)
      const fall = t < .006 ? 6 * u * (1 - u) / .006 : 0
      dry[start + i] += -COHERENT * burning * fall + .5 * burning * puff() * Math.exp(-t / .03) * Math.min(1, t / .001)
    }
  }
  const heat = control(scene, 'heat')
  const glowL = scene.band(0x5e1, 70, 700), glowR = scene.band(0x5e2, 70, 700)
  for (let i = 0; i < N; i++) {
    points[0].dry[i] += 3 * heat[i] * glowL()
    points[3].dry[i] += 3 * heat[i] * glowR()
  }
  for (const pt of points) radiate(scene, L, R, pt.dry, pt.p)
}
