// Run with node tools/loft-verify/film-pattern.cjs. Fixed prefixes only.
const assert = require('node:assert/strict')
const {readFileSync} = require('node:fs')
const {resolve} = require('node:path')
const source = readFileSync(resolve(__dirname, '../../stdlib/sampling/adaptive_film.wgsl'), 'utf8')
const pattern = /const\s+FILM_PAIRS\s*=\s*array<vec3f,\s*8>\s*\(([\s\S]*?)\)\s*;/.exec(source)
assert(pattern, 'Expected eight FILM_PAIRS vectors')
const pairs = Array.from(pattern[1].matchAll(/vec3f\(([^()]*)\)/g), m => m[1].split(',').map(Number))
assert.equal(pairs.length, 8)
assert(pairs.every(p => p.length === 3 && p.every(Number.isInteger)))
assert.match(source, /select\(\s*\.03125,\s*-\.03125,\s*\(i&1\)==1\)/, 'Check filmOffset pair scale and order')

// Enumerate every low hash nibble, including the optional x/y swap.
const films = Array.from({length:16}, (_, h) => pairs.flatMap(([x,y,t]) => {
  const p = (h & 1 ? [y,x,t] : [x,y,t]).map((v,k) => (h & (2 << k) ? -v : v) / 32)
  return [p, p.map(v => -v)]
}))
for (const film of films) {
  for (let axis = 0; axis < 3; axis++) {
    let moment = 0
    for (let i = 0; i < 16; i++) {
      const x = film[i][axis]
      assert(x > -.5 && x < .5)
      moment += x
      if (i % 2) assert.equal(moment, 0, 'Nonzero first moment after pair')
    }
    for (const n of [2,4,8,16]) {
      const strata = film.slice(0,n).map(p => Math.floor((p[axis]+.5)*n))
      assert.equal(new Set(strata).size, n, 'Repeated stratum on axis '+axis+' at '+n+' taps')
    }
  }
  const cells = film.map(([x,y]) => Math.floor(4*x+2) + 4*Math.floor(4*y+2))
  assert.equal(new Set(cells).size, 16, 'Repeated spatial cell')
}
console.log('All 16 permutations passed moment, marginal and 4×4 occupancy checks.')

// For independent centered unit uniforms X,Y,T, visibility is aX+bY-vT <= d.
// Reflect negative coefficients, drop zero axes, then clip a simplex against
// each upper box face by inclusion-exclusion. Use symmetry for the upper tail.
function coverage(a,b,v,d) {
  const w = [a,b,v].map(Math.abs).filter(x => x > 1e-12)
  const limit = .5*w.reduce((s,x) => s+x, 0) - Math.abs(d)
  function volume(i,u) {
    if (u <= 0) return 0
    if (i === w.length) return u ** i
    return volume(i+1,u) - volume(i+1,u-w[i])
  }
  const p = volume(0,limit) / w.reduce((s,x,i) => s*x*(i+1), 1)
  return d > 0 ? 1-p : p
}

// Orbital legacyOffset uses this rotated grid with evenly spaced shutter times.
const rgss = [[1,-3,-3],[-1,3,-1],[3,1,1],[-3,-1,3]].map(p => p.map(x => x/8))
const rules = [['RGSS 4',[rgss]], ...[2,4,8,16].map(n => ['Film '+n,films.map(f => f.slice(0,n))])]
console.log('Travel (px/shutter)   Pattern    Coverage RMSE      MAE     Max')
for (const v of [0,.25,1,2,4]) {
  for (const [name,sets] of rules) {
    let total = 0, square = 0, worst = 0, count = 0
    for (let j = 0; j < 64; j++) {
      const angle = 2*Math.PI*j/64, a = Math.cos(angle), b = Math.sin(angle)
      const span = Math.abs(a)+Math.abs(b)+v
      // Sample 128 midpoint offsets across the entire partially covered band.
      for (let i = 0; i < 128; i++) {
        const d = span*((i+.5)/128-.5), exact = coverage(a,b,v,d)
        for (const taps of sets) {
          let hits = 0
          for (const [x,y,t] of taps) if (a*x+b*y-v*t <= d) hits++
          const error = Math.abs(hits/taps.length-exact)
          total += error
          square += error*error
          worst = Math.max(worst,error)
          count++
        }
      }
    }
    const stats = [Math.sqrt(square/count),total/count,worst].map(x => x.toFixed(5))
    console.log(v.toFixed(2).padStart(19),name.padStart(9),stats[0].padStart(16),...stats.slice(1))
  }
}
