# Camera study

The opening of the Serenity film (0 to 8 s), on new camera paths. **A** retimes the film's own move so the pullback stops
strobing. **B** tries new paths that look into the glass bulb from the side. Every clip uses the embers study's
`slow-small-even` swarm with the plain dot ember. Every path rejoins the film's camera, which is unchanged from there
to 18 s. The page is `~/git/loft/out/serenity-studies/camera/index.html`.

## Run

From anywhere. The script runs on the CPU and wraps each GPU batch of up to 80 frames in `agent-build --gpu-share --mem 1`.

```sh
node scenes/serenity_studies/camera/studies.cjs               # measure, render what changed, rebuild the page
node scenes/serenity_studies/camera/studies.cjs orbit gentle  # render only these paths (the page shows all)
node scenes/serenity_studies/camera/studies.cjs measure       # numbers and page only, no GPU
node scenes/serenity_studies/camera/studies.cjs match         # variant 0 against fitted-native.cjs, pixel for pixel
node scenes/serenity_studies/camera/studies.cjs still round 4.5 5.8   # single frames into out/.../probe/
```

Frames are cached in `out/serenity-studies/camera/.cache/` under the hash of the forked sources, the dials, the Lens and
Gear rows, the time and the size. A rerun renders only the frames whose camera changed. Where a path is on the film's
camera and every gate is either ahead or behind, it writes the film's own rows and shares the original's cached
frames.

## Paths

All paths are in [paths.js](paths.js), one entry each: a `kind`, a slug `name`, one `line`, and the knobs for that kind
(documented at the top of the file and checked by `validate`). `studies.cjs` has one handler per kind.

| name | kind | what it does |
|---|---|---|
| original | film | The film's camera |
| gentle | retime | Same move, same span (2.75 to 7.25 s), eased to a flat top: peak 36 to 23 px/frame |
| long | retime | Pullback stretched to 8.1 s, taking time from the arc after it |
| capped | retime | Starts at 1.15 s so the picture never moves more than 16 px/frame |
| round | side | Backs slowly out of the nozzle and drifts round to a three-quarter view through the glass |
| beside | side | Starts beside the glass between two arms, drifts aft along the bulb, lifts away to the reveal |
| low | side | Low on the port side looking up into the bulb, sinking aft as the ship opens up above it |
| orbit | side | A steady 19 deg/s orbit behind the bulb over the top: parallax shows depth |

**To add a path**, add one entry to `paths`:
- **retime**: give a `span` [start, end] and an `ease` fraction. The clock is solved so the picture moves at a flat
  rate between the eases. To set the rate instead, give `cap` (px per 48 fps frame) and leave one span end `null`;
  it is solved.
- **side**: give `keys` [t, eye, target, vertical field in degrees, roll] in hull coordinates (+z forward; the bulb's
  middle is `C`), or `[t,'film']` to pass through the film's camera at t. Give `join` [a, b], the blend into the film.
  b must be 8.2 s or earlier, before the launch build-up. Add `leave` [a, b] to start on the film's camera and blend
  out of it.

Then run `measure`. The page's table gives the peak motion, the closest approach to the ship, whether the near plane
cuts anything, and how the rejoin matches. Render once those numbers look right.

## What is forked

Only files in this folder. The swarm and the sprite looks are read from `../embers/`, and everything else from
`../../orbital_burn/`.

- `view.wgsl`, `sky.wgsl`, `motes.wgsl`, `bore-light.wgsl`: the film switched four things at fixed film seconds,
  chosen for where its camera was at those times. Those are when the hull and sky appear (4 s), when the ember look is
  fully exterior (6.7 s), and the bore fade (5.55 to 7.15 s). They now come from Lens row 11 (`gates()` in
  `view.wgsl`), so a path can move them. Before its gate the renderer paints the chamber as the full-screen bore. A
  side view needs the hull from frame 0.
- `fitted.loft`, `fitted_scene.loft`, `swarm.loft`: copies of the embers fork's graph, repointed at these files, with a
  12-row Lens.
- `motion.js`: screen motion and clearance on the CPU, from the baked mesh (the eight arms posed as in
  `fitted-mesh.wgsl`).

With the film's gates the fork draws the film's pixels exactly (`match`).

## For a final cut

The microphone follows the camera, so a new path needs the score re-recorded from 0 s to the rejoin. Swarm-driven
light does not change. See the page's weak spots for the full list.

## Round 2: seeing the embers through the glass

`node scenes/serenity_studies/camera/studies.cjs round2` renders the variants in [round2.js](round2.js) to
`~/git/loft/out/serenity-studies/camera-round2/index.html`. It copies round 1's `beside` and `orbit` clips in as
references. `round2 stills` renders only the sheet frames, the axial stills and the drive probes.
`node scenes/serenity_studies/camera/diagnose.js` prints the CPU diagnosis: the gas along side rays, ember size in
pixels, and where the swarm sits on screen.

Each variant is a path, a swarm timing and named settings. Every setting defaults to the film, and with all
defaults the original path still matches `fitted-native.cjs` (`match`):

| setting | where | what |
|---|---|---|
| `gas`, `local`, `haze` | Lens row 12; `gas.wgsl` `eyeChamber`, called by `surface.wgsl` for the quartz passes only | density and glow of the gas seen through the glass; keep it only near the swarm's light clusters; the clusters' soft glow. The gas's light on the hull is unchanged. |
| `size`, `gain`, `cue`, `strike` | Lens row 13; `motes.wgsl` | ember size and brightness, a depth cue (d0/d)^cue, and near-side strike marks. They apply only once the lens is outside the throat. |
| `station` | Dials row 265; `swarm.wgsl` `stationAt` | where flies circulate along the bulb. This changes the swarm, and with it the drive. |

To add a variant, add a line to `variants` in `round2.js` (and to `axial` if it changes the glass or the swarm).
New forks: `gas.wgsl` (from `corona.wgsl`), `surface.wgsl`, `swarm.wgsl` (from the embers fork), and
`probe.loft`, `probe.wgsl` and `probe-show.wgsl` (the embers recorder, here used for the drive table).
