# Stars study: the closing sky

Studies of `lsDeep` (the sky behind the ship and alone from 14.5 to 18 s) on the
live raster graph. Nothing outside this folder is changed.

```sh
node scenes/serenity_studies/stars/study.cjs            # everything; reruns render only what changed
node scenes/serenity_studies/stars/study.cjs measure    # flicker, AV1 survival, sky-pass cost (all or named variants)
```

Run from any directory of this checkout. Each variant is one GPU batch through
`agent-build --gpu-share`. Output goes to `~/git/loft/out/serenity-studies/stars/`:
`index.html` (clips 14.0 to 18.0 s, then the 16.5 s sheet, the finalists at 7.0,
10.25 and 13.1 s, and 2400x1040 stills). Lossless stills and the clips are cached
under `cache/<key>/`, keyed by a hash of the variant's block in `sky.wgsl`, the
shared code around it, any other variant block it calls (reveal2-bold calls
reveal2, which calls the original), the graph, the renderer and the mesh assets.

## Files

- `variants.js`: the table, in page order. Name, handler, one line, and `finalist` /
  `hires` / `lowCrf` flags (`lowCrf` adds a CRF 30 copy of the clip for comparison).
- `sky.wgsl`: fork of `orbital_burn/limb.wgsl`. Only `lsDeep` is replaced: it now
  switches on Lens row 11 to one handler per variant. Shared star and dust code sits
  above the handlers. `orbitRadiance`, `district` and `plume` are untouched.
- `fitted.loft`: fork of `orbital_burn/fitted.loft`. One more Lens row, and only the
  two sky passes read `sky.wgsl`; the hull passes still read `limb.wgsl`.
- `fitted_scene.loft`: a link to the original, so `use self::fitted_scene` resolves.
- `study.cjs`: renderer, cache, sheets, clips, page, measurements. `measure.py`: star
  statistics (count, flux law, spacing, flicker) from lossless PNGs.
- `PREDICTIONS.md`: what was predicted before the measured round, and its score.

## Variants

| # | name | what it changes |
|---|---|---|
| 0 | original | unchanged `lsDeep` from b01fb0fa |
| 1 | reveal | `band`, with faint stars and glow adapting in from 14.45 to 16.6 s (`instant`) |
| 2 | reveal2 | the original until 13.2 s, crossing to a richer band under the jet's glare by 14.6 s, full by 15.8 s |
| 3 | reveal2-bold | reveal2 with 1.7x light, 1.45x dust and 1.7x stars |
| 4 | band | galactic band along the departed jet, star clouds, dust rift, warm bulge at the focus |
| 5 | cluster | globular cluster at the focus, blue open cluster lower left, clean power-law field |
| 6 | nursery | gas lit from inside by hot stars: cavity, radial pillars, glowing fronts, extinction |
| 7 | deep | no gas: clustered power-law stars in temperature colour, one brilliant star, faint galaxies |
| 8 | veil | domain-warped reflection-nebula filaments along the jet line, lit from the focus |
| 9 | rift | dense star cloud cut by a ragged dark river along the jet line |

## Adding a variant

1. In `sky.wgsl`, write `fn skyName(ray: vec3f,pixel: f32) -> vec3f` between
   `// variant name` and `// end name`, and add `case Nu: { return skyName(ray,pixel); }`
   to `lsDeep`, where N is its row in the table.
2. Add `{name: 'name', fn: 'skyName', line: '...'}` to `variants.js` at row N.
3. Run `study.cjs`. It refuses to start if the table and the `case` lines disagree.

The shared helpers are `stars(ray, Stars(cells, occupancy, bright, faint, hot, limit, halo), pixel, salt)`
for a population with a Pareto flux law, `nearby` and `distant` for the standard
foreground and background, `star` for one named star, `galactic` / `sphere` for
coordinates on the jet's great circle, and `FOCUS_L`, `FOCUS_B` for where the eye rests.
Fluxes are in micro radiance-steradians: 1 is a clear star, .02 is at the noise.
