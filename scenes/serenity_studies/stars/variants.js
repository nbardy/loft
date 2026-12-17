// The stars study's variants, in sheet order. `fn` is the handler in sky.wgsl;
// the row's position is the index lsDeep switches on (Lens row 11), and
// study.cjs refuses to run if sky.wgsl's `case` lines disagree with this list.
// `finalist` adds stills at 7.0, 10.25 and 13.1 s; `hires` adds a 2400x1040 still.
module.exports = [
  {name: 'original', fn: 'skyOriginal', finalist: true,
    line: 'Unchanged lsDeep from b01fb0fa: teal value-noise mottle and three lattice star layers with a cubic peak.'},
  {name: 'band', fn: 'skyBand', finalist: true, hires: true,
    line: 'A galactic band laid along the departed jet, star clouds, a reddening dust rift and a warm bulge just below where the ship vanished.'},
  {name: 'cluster', fn: 'skyCluster', finalist: true, hires: true,
    line: 'A globular cluster (King profile) where the eye rests after the ship vanishes, a blue open cluster lower left, a clean power-law field.'},
  {name: 'nursery', fn: 'skyNursery',
    line: 'A cavity blown by hot stars: teal inside, broken gold rim, silhouetted pillars lit at their tips, dust hiding the stars.'},
  {name: 'deep', fn: 'skyDeep',
    line: 'No gas: a power law of clustered stars in temperature colour, one brilliant blue-white star and three faint galaxies.'},
  {name: 'veil', fn: 'skyVeil', finalist: true,
    line: 'A reflection nebula: domain-warped dust filaments along the jet line, blue near the star that lights them, dark elsewhere.'},
  {name: 'reveal', fn: 'skyReveal', finalist: true,
    line: 'The band, adapting as the glare clears: faint stars and the glow come up from 14.45 to 16.6 s (a function of film time).'},
  {name: 'rift', fn: 'skyRift',
    line: 'A dense star cloud behind the vanishing point cut by a soft, broken dark river that runs on along the jet line.'},
]
