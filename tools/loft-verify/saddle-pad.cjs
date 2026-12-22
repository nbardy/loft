// Run with node tools/loft-verify/saddle-pad.cjs. Catch a quantized cache
// lifting the strap through its contact plane or moving a painted pin.
const assert = require('node:assert/strict')
const padSection = require('../../scenes/fired_hearth/review/satin/pad.js')

for (const painted of [false, true]) {
  const pad = padSection()
  if (painted) pad.weights.fill(0, 12, 26)
  const table = pad.bake()
  assert.equal(table.bytes, 17 * 17 * 65 * 2)
  let peak = 0, sum = 0, count = 0, drift = 0
  for (let depth = 0; depth <= 65; depth++) {
    for (let r = -50; r <= 50; r += 5) {
      const ref = pad.solve(depth, r / 100)
      const cached = table.sample(depth, r / 100)
      const check = depth % 13 === 0 ? pad.solve(depth, r / 100, 160) : null
      for (let i = 0; i < pad.n; i++) {
        for (const d of [ref.d[i], cached[i]]) {
          assert(d >= ref.lo[i] && d <= ref.hi[i] && d <= ref.roof[i])
          if (!pad.weights[i]) assert(d === ref.carrier[i])
          if (depth === 0) assert(Math.abs(d) < 1e-9)
        }
        if (check) drift = Math.max(drift, Math.abs(check.d[i] - ref.d[i]))
        const delta = Math.abs(cached[i] - ref.d[i])
        peak = Math.max(peak, delta)
        sum += delta * delta
        count++
      }
    }
  }
  const rms = Math.sqrt(sum / count)
  console.log({ painted, bytes: table.bytes, count, rms, peak, drift })
  assert(drift < .01 && peak < 2 && rms < .25)
}
