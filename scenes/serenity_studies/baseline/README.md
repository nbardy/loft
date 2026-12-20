# Baseline: the studies' picks in one film (v3)

`picks.js` is one table, a row per study. `render.cjs` renders any frame with those picks, `film.cjs` the whole film with
the inserts. A study of one thing is the baseline plus one override. The page is
`~/git/loft/out/serenity-studies/baseline/index.html` (v1 is in its `v1/` folder; v3 polish notes and A/B metrics are in `V3_POLISH.md`).

```sh
node scenes/serenity_studies/baseline/render.cjs picks                      # what the picks resolve to
node scenes/serenity_studies/baseline/render.cjs still 2 13.6 --pick jet=original
node scenes/serenity_studies/baseline/render.cjs clip 0 8 --pick spread=soft --name opening-soft
node scenes/serenity_studies/baseline/film.cjs queue|clip|sheet|original     # whole film, inserts included
node scenes/serenity_studies/baseline/film.cjs clip --pick sky=original      # a variant of the whole film
node scenes/serenity_studies/baseline/page.cjs                               # index.html
node scenes/serenity_studies/baseline/checks.cjs check1                      # all original vs fitted-native.cjs
node scenes/serenity_studies/baseline/make-graph.cjs [--check]               # regenerate the four loft graphs
node scenes/serenity_studies/baseline/compose-limb.cjs [--check]             # regenerate limb.wgsl
```

Rows: `spread timing glow signal look camera jet planet sky drive`. `--original` sets every row to its `original`;
`--pick row=name` sets one (`original` is accepted for any row). Names are checked against each study's own table and an
unknown one is an error. Frames are cached under `out/serenity-studies/baseline/.cache` by the hash of every shader and
loft file (stdlib, orbital_burn, the studies, this folder), the tables, time and size. Each GPU batch runs under
`agent-build --gpu-share --mem 1` (`BASELINE_BATCH`, default 120 frames; use 60 when the GPU is shared: a batch is
killed at 10 minutes, and a frame took 4 to 6 s then); the graph is checked with `loft check` before queueing.

`glow` and `signal` are names of choices in `../lab/settings.js` (`CHOICES` groups `flash` and `signal`), or of its
`RECIPES` object when the lab has one (a recipe is read as a patch of `curve`, `linger`, `signal`, `dist`, `any`). So
when the lab branch with `rim-snap` is merged, `glow: 'rim-snap'` is the whole change. Recipes that set other things
(timing, spread) are not read: those stay separate rows.

## Orbital lighting

The current picks use `iss-night` with `starlight-v4`. See the [planet gallery](../planet/README.md)
for the camera and review frames. To recover the earlier exterior, pass
`--pick planet=moonlit-clean --pick sky=starlight-v3`. Cinema's trace shader also reads the composed
limb, with a cone angle supplied by the ray. The original hull lighting still handles rough reflections.

## What changed from v2 to v3

- Fireflies (`#4/#6`): `glow: 'owner-snap'` (5/20/47/155 ms curve + one-flash behaviour) and `look: 'fizzle'` (look 18,
  added to `../embers/looks.wgsl` and `../embers/variants.js`) over `spread: 'rim'` and `timing: 'original'`. `Dials`
  now packs all 272 rows for `../lab/swarm.loft`, and `make-graph.cjs` emits `view.wgsl`/`view-inserts.wgsl` with the
  5-`vec4f` `Sprite` struct.
- Boost jet (`#21`): `jet: 'final-tamed'` (`gasFinalTamed` in `../jet/jets.wgsl`) keeps `final`'s straight onset and
  mid-trail waves/knots while smoothly taming radius bloat, sideways curl lobes and knot glare near the lens (`z < 10.5`
  hull) at 14 s. `final` stays intact for A/B comparison.
- End sky (`#30`): `sky: 'starlight-v3'` (`skyStarlightV3` in `../stars/sky.wgsl`, composed into `limb.wgsl`) adds
  richer granulated Milky Way star clouds, deeper fog-free dust-lane cuts, and a wider flux-scaled perceptual star-size
  hierarchy across `V < 6.5`. `starlight-rich` stays intact for A/B comparison.

## What changed from v1 to v2

Camera `orbit` and the old planet, sky, jet, ember and spread picks are gone; the swarm is the lab's
(`swarm.loft` is a symlink to `../lab/swarm.loft`, 272-row `Dials`); the whole film is assembled with the inserts.

## The graphs (generated, so they can be redone after a study moves on)

`make-graph.cjs` writes, by re-basing every `.wgsl`/`.loft` path of the study's own file to this folder:

| file | from | then |
|---|---|---|
| `fitted.loft`, `fitted_scene.loft` | `../camera/` (embers swarm looks, camera gates, glass gas, arms) | sky passes read `sky.wgsl` + composed `limb.wgsl`; display pass is the jet study's; `fit_scene(17)` |
| `inserts.loft`, `inserts_scene.loft` | `../inserts/` (hull passes with the insert controls, ghost hand) | same sky and display; sprite passes are `../embers/motes.wgsl` + `looks.wgsl`; `fit_scene(20)` |

By reference (a path in the graph): lab swarm, embers looks and motes, camera view / bore light / mesh / gas / surface /
motes, jet display, `jump`, `jets`, `plumes` (their holes filled by `gen/gas.wgsl`, `gen/plume.wgsl`, which `render.cjs`
writes per frame from the jet's variant row), planet handlers, inserts' surface, lamps and ghost. Study JS is loaded as is:
camera paths and `camera()`, embers `dials()`, `frame()`, `traceFor()`, the inserts' camera and light rows, the lab's
`settings.js`.

Composed (copied by function): `limb.wgsl` (`compose-limb.cjs`), read by both sky passes and the Cinema environment:
`lsDeep`, `skyOf` and all sky functions up to `district` from `../stars/sky.wgsl` (its `Lens[11]` becomes
`Lens[STARS_ROW]`, a constant each sky shader defines); `orbitRadiance` and `orbitOriginal` from `../planet/limb.wgsl`;
`plume` as the `{{PLUMES}}` hole from `../jet/limb.wgsl`; the rest from `orbital_burn/limb.wgsl`. It fails if a study
changed a function that is not its own. Hull lighting still reads the original `limb.wgsl`. `sky.wgsl` and
`sky-inserts.wgsl` are the camera's / the film's sky pass plus the planet module (`planetVariant` from the Lens row,
`planetChart` 0).

Lens rows, film graph: 0-10 the film's, 11 camera gates, 12-13 glass gas and ember knobs (the camera study's film
values), 14 arms, 15 stars variant, 16 planet variant. Insert graph: 0-10, 11-17 insert controls, 18 stars, 19 planet.
Dials rows 0-264 the embers' (look, spread, pin), 265 the bulb fill (off), 266-268 the lab's glow curve and signal.

The drive pin: `drive=rejoin` pins the swarm drive (pressure, light, hinge) to the original's recorded trace from the
camera's rejoin time (`join[1]` of a side path; 4.5 s on the film's camera) over 1 s. The trace needs one probe render of
the original swarm.

## The film

The timeline in `film.cjs` follows [shots.js](../inserts/shots.js). At 10.625 s the hinge, feed, sign and cockpit
inserts start. Flight resumes at 12.5 s, one tick after the last cockpit pose. Hinge and sign use `inserts.loft`.
Feed and cockpit render through [extras.loft](../inserts/extras.loft) with the Extra mesh, 34 Lens rows,
the shot's clock and the baseline sky selections. This preserves the chair geometry and throttle motion.

**The fifth insert is not in.** `film.cjs` has it behind `--fifth`: the camera study's round 3 `close` framing (clear
glass, bigger embers), its first 2.5 s shifted to the cut and run live. At 10.6 s the chamber is already a blazing
furnace: through the glass it is a solid wall of orange with no embers or arms to read, not the half-open glass the study
showed on a cool swarm. It would need the glass gas turned far down and a different framing, which is more than a small
adaptation.

## Speed

The fast path (`../tools/serve-clip.cjs`) was not adapted: it serves the Flight camera of the original graph; the baseline
needs its own tables (17, 20 or 34 Lens rows, 272 baseline Dials, Trace or Extra), the gen files per frame and the insert cameras. Frames are
rendered one process each, in batches under the 10 minute slot: 1.9 s a frame when the GPU is idle, 4 to 6 s when shared.

## Checks

`checks.cjs check1`: every pick original against `fitted-native.cjs`, decoded RGBA hash (`checks.json`). Check 2
(`checks.cjs check2`, each pick alone against its own study's script) was written for v1 and is not run for v2; its case
list needs the new picks.
