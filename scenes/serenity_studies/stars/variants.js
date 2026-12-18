// The stars study's variants, in sheet order. `fn` is the handler in sky.wgsl;
// the row's position is the index lsDeep switches on (Lens row 11), and
// study.cjs refuses to run if sky.wgsl's `case` lines disagree with this list.
// `finalist` adds stills at 7.0, 10.25 and 13.1 s; `hires` adds a 2400x1040 still;
// `lowCrf` adds a CRF 30 copy of the clip beside the CRF 42 one.
module.exports = [
  {name: 'original', fn: 'skyOriginal', finalist: true, hires: true,
    line: 'Unchanged lsDeep from b01fb0fa: teal value-noise mottle and three lattice star layers with a cubic peak.'},
  {name: 'reveal', fn: 'skyReveal', finalist: true,
    line: 'The band, adapting as the glare clears: faint stars and the glow come up from 14.45 to 16.6 s (a function of film time).'},
  {name: 'reveal2', fn: 'skyReveal2', finalist: true, hires: true, lowCrf: true,
    line: 'Reveal, richer: the original sky until 13.2 s, crossing under the jet glare by 14.6 s; dense star clouds, branching dust, full by 15.8 s.'},
  {name: 'reveal2-bold', fn: 'skyReveal2Bold', finalist: true, hires: true, lowCrf: true,
    line: 'reveal2 pushed to show where too much begins: 1.7x light, 1.45x dust, 1.7x stars.'},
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
  {name: 'rift', fn: 'skyRift',
    line: 'A dense star cloud behind the vanishing point cut by a soft, broken dark river that runs on along the jet line.'},
  // Round 3: continuum dust (page stars-round3, `study.cjs round3`).
  {name: 'lanes-small', fn: 'skyLanesSmall', round: 3,
    line: 'Small cut: a main rift and two side lanes with fractal, feathered edges, streaks and comet globules that resolve as you zoom.'},
  {name: 'lanes-bold', fn: 'skyLanesBold', round: 3,
    line: 'Bold cut: the same lanes, thinner side lanes and more breaks.'},
  {name: 'lanes-least', fn: 'skyLanesLeast', round: 3,
    line: 'The least dust that still reads as a galaxy: only the main rift, broken into clouds.'},
  {name: 'threads', fn: 'skyThreads', round: 3,
    line: 'Bold-cut amount in a second character: lane edges split into long strands along the band, strong parallel streaks.'},
  {name: 'chimneys', fn: 'skyChimneys', round: 3,
    line: 'A third character: one strong broken rift with wisps rising off it at right angles, as in edge-on galaxies.'},
  // Round 4: one star density and a dust field (page stars-round4, `study.cjs round4`).
  {name: 'night', fn: 'skyNight', round: 4,
    line: 'The new foundation: stars and glow from one count-per-magnitude law, a k^-2.7 lognormal dust field among the stars, near lanes-bold\'s amount.'},
  {name: 'night-less', fn: 'skyNightLess', round: 4,
    line: 'The same with half the dust.'},
  {name: 'night-more', fn: 'skyNightMore', round: 4,
    line: 'The same with 1.8 times the dust.'},
  {name: 'night-rich', fn: 'skyNightRich', round: 4,
    line: 'A richer core: twice the bulge of faint stars and strong star clouds.'},
  {name: 'streamers', fn: 'skyStreamers', round: 4,
    line: 'My bolder idea: a near dark cloud whose filament streamers cross the band in front of every star.'},
]
