# Planet study

Studies of the planet behind the ship in the Serenity flight (about 4 to 13 s). The owner's note
was "the planet needs a little more detail". Read [PREDICTIONS.md](PREDICTIONS.md) for the theory and its score.

## Orbital gallery

From the checkout root, with the prebuilt Loft CLI available, run

```sh
LOFT="$HOME/git/loft/target/lab/loft" node scenes/serenity_studies/planet/gallery.cjs
```

The script submits separate bridge and flight batches through `agent-build` and writes ten 1200×520 PNGs
to `~/git/loft/out/serenity-studies/planet-v2/stills/`. A positional directory selects a different
round. Wide and shoulder hold frame 84 at two camera positions. Frame 124 checks the pulled
lever. The flight frames are the original path at 10.25, 12 and 16 seconds.

| ID | Preset | Bare study |
|---|---|---|
| 35 | `iss-night` | Moonlit coast with a 95 km oxygen shell over three cloud decks |
| 36 | `iss-terminator` | Low sun through the curved atmosphere above the same coast |
| 37 | `cassini-ringed` | Oblate giant from 4.15 equatorial radii, with a shallow view of its rings |
| 38 | `iss-sunglint` | Wind-roughened sea with the sun high enough to see the specular return |
| 39 | `iss-night-helium` | Helium's layered airglow and brighter atmospheric veil |
| 40 | `iss-night-astra2` | Port districts and rail corridors under broken cloud, with a warm lower airglow layer |
| 41 | `iss-sunglint-astra2` | The same coast and marine weather in daylight, with offset cloud shadows |
| 42 | `cassini-ringed-astra2` | A sheared ammonia plume over smoother belts with the original ring profile |

The [Astra synthesis gallery](../astra_synthesis/README.md) covers the last four
presets. The original `gallery.cjs` continues to render 35–38.

The standalone Earth camera sits 420 km above a 6,371 km sphere. The bridge uses the same
altitude, with an independent attitude for the entire dolly. The flight camera retains the
film's angular diameter. All use the same body-fixed geography. The scene chooses lighting
and exposure. The [planet library](../../../stdlib/INDEX.md#planetary-radiance) accepts
a pixel cone and distances in km for Earth or equatorial radii for the giant.

### What to check in the gallery

- Compare the wide view and frame 124. A single sky attitude carries the horizon across
  the mullions as the camera moves. The coast should frame a dark bay behind the throttle.
- In the night portrait, the tangent to the 95 km oxygen shell sits about 30 pixels above
  the blue edge. The 245 km oxygen layer is much fainter. Neither is a screen-space stripe.
- Compare the day and night shores. Both use the same procedural terrain. Moonlight changes
  the exposure and illuminant. Settlement emission stops at sea level and travels through
  the same clouds as reflected light. Check the snow in the foreground of the glint view.
  The width of a valley accounts for its slope across the pixel footprint so steep banks
  keep a continuous edge.
- On the giant, the thin foreground ring and broad bands of shadow are different views of
  one radial optical-depth profile. The camera sees the rings closer to edge-on than the sun.

The weather model integrates one column along each spherical cloud chord and traces
shadow rays to the overlying decks. It approximates the density through each deck by its
midpoint. Surface relief changes shading and local visibility on a spherical ground hit.
The study uses synthetic geography and colors chosen for the film, without satellite
texture maps or spectral calibration.

Cinema reads the baseline picks into Lens rows 18 and 19. The driver sets
`cinema_samples` on the trace dispatch. The camera and weather stay fixed while each
pixel accumulates its samples, then the denoiser runs once. A cut or change of sky
resets the history. At 3840 × 2160 the history buffer alone uses 886 MiB. The driver
requests the exclusive GPU slot for that size. To check the environment on primary rays
at preview resolution, run

```sh
LOFT="$HOME/git/loft/target/lab/loft" node scenes/serenity_studies/cinema_upgrades/render.cjs render \
  --camera Flight --variant v3-cinema-24spp --size 480x208 --time 10.25 --no-heatmap
```

## Run

From the worktree root:

```sh
node scenes/serenity_studies/planet/study.cjs                     # everything, cached
node scenes/serenity_studies/planet/study.cjs --only original,blend --skip clips,shimmer
node scenes/serenity_studies/planet/study.cjs --big blend,cities  # also 2400x1040 stills
```

Round 2 (toward the owner's ISS photographs) writes its own folder and page, and reuses round 1's cached frames:

```sh
node scenes/serenity_studies/planet/study.cjs --out planet-round2 --stills 7,10.25,12 \
  --only original,soft,quiet,web,alpine,all,daylit,moonlit --big moonlit,web,daylit,alpine --check0
```

`--check0` renders variant 0 and `fitted-native.cjs` now and stops if their RGBA differs. `--dry` prints the
cache keys and the frame count. The page is `~/git/loft/out/serenity-studies/planet-round2/index.html` (built by
`page2.py`; the photograph crop pairs are listed in `pairs2.json`).

Round 3 (cloud without a grid, over alpine) writes `planet-round3` with `page3.py`:

```sh
node scenes/serenity_studies/planet/study.cjs --out planet-round3 --stills 7,10.25,12 \
  --only original,soft,alpine,calm,clean,flow,cells,cloud-alpine,cloud-body,cloud-wisps,cloud-calm,cloud-flow,cloud-cells \
  --bare-large 7,10.25,12 --big clean,cells --clips clean,cells --skip shimmer
```

`--chart` adds a top-down view of each chosen variant (`Planet.z = 1`): a patch of the globe at the film's 2400 footprint, as a
satellite sees it. `grid.py` measures cloud-only renders for a lattice (autocorrelation periodicity on the chart view; orientation and
spectrum indices on screen tiles) and the size power law. Variants 18–20 and 25–31 are diagnostics or round 3 variants (see `variants.js`).

Each render batch runs under `agent-build --gpu-share` and lasts under about 8 minutes. Pass `--direct` if you
are already inside a GPU slot. A frame is cached by a hash of the shared sources, the
WGSL chunks the variant actually reaches (its dispatcher case, its handler and everything
they call, found by name), and its id. Editing one handler re-renders only that variant.
Editing a shared helper re-renders only the variants that call it. Results go to
`~/git/loft/out/serenity-studies/planet/index.html`, which shows clips first, then the sheets,
the magnified crops, the large stills and `metrics.json`.

## Variants

These are defined in [variants.js](variants.js) and rendered by the handler of the same name in
[planet-study.wgsl](planet-study.wgsl):

| id | name | what it changes |
|---|---|---|
| 0 | original | Unchanged b01fb0fa globe |
| 1 | weather | Curl-warped zonal fronts, a stratus deck and open cells at two heights, with parallax and shadows |
| 2 | coasts | Oceans, fractal coasts, a pale shelf and a broad sun glint under 20% thinner cloud |
| 3 | cities | Power-law metros along coasts and rivers, joined by highways, glowing through cloud |
| 4 | relief | Ridged ranges lit along the sun azimuth, with snow |
| 5 | atmosphere | Lambert falloff, aerial perspective and two faint layers above the limb |
| 6 | storms | A cyclone with an eye and spiral bands, and storm towers with anvils and shadows |
| 7 | blend | A restrained mix: cloud parallax and shadow, half-contrast coasts, the city network and aerial perspective |
| 8 | crisp | The original layout and light level with structure inside it: a mean-preserving threshold of rank-normalised gradient noise, giving frayed cells, holes, filaments, sunward-lit tops and offset shadows |
| 9 | charted | Crisp cloud at 85% over a teal-grey coastline; lights gather on coasts and metros and stop at the sea |
| 10 | final | Charted judged at film size: cloud at 92%, coast at 85% contrast |
| 11 | soft | The original soft cloud with wisps where it thins, gentle sunward shading and a faint blurred shadow, over charted coasts at 78% with lights along the shore |
| 12 | web | Soft, with the lights as a web: amber points along coasts, rivers and highways, white in metros, blooming through cloud; the dark bay moved away |
| 13 | alpine | Web plus snow ranges cut by a dendritic valley net, lights in the valleys |
| 14 | daylit | The film's real sun as the day photograph: cumulus, sheets and fronts with relief and shadows, black sea and glint, blue limb, no lights |
| 15 | moonlit | Not the film's light: night under a full moon, blue-grey cloud, snow, the light web, green and red airglow |
| 16 | all | Daylit's cloud and sea with alpine's snow and lights and the blue limb |
| 17 | quiet | Soft with the bay gone, a deeper sea, half snow and the web at .8 |

To add a variant, append a row to `variants.js` with the next id, add
`case <id>u: { return <handler>(g); }` to `studyPlanet()` and write the handler. Handlers
get a `PsGlobe` (the hit normal, footprint `px`, `day`, `limb` and so on). They usually call
`psGround` and `psTown` for the original's look and `psFinish` for the original
limb and haze. Wrap every new scale in `psFbm`/`psFade` so it fades before
one pixel. An unknown name stops `study.cjs`, and an id with no case renders magenta.

## How the fork is wired

- `fitted.loft` is `../../orbital_burn/fitted.loft` with paths repointed. It adds a one-row
  `Planet` table (the variant id and a planet-only flag) and sends the two sky passes to
  `planet-sky.wgsl` + `limb.wgsl` + `planet-study.wgsl`. The hull passes still use the
  original `../../orbital_burn/limb.wgsl`, so the ship's lighting is the original's by construction.
- `limb.wgsl` is the original with a single change: `orbitRadiance` sends `rough==0` to
  `studyPlanet` and everything else to `orbitOriginal`, the original body kept verbatim.
  Variant 0 renders the same RGBA bytes as `fitted-native.cjs`.
- `planet-only.loft` is a study-only view: the forked sky passes and the film print, with
  no hull, motes or jets (`empty-depth.wgsl` clears the window depth).
- `fitted_scene.loft` is a symlink to `../../orbital_burn/fitted_scene.loft`, because a Loft
  `use self::` import cannot climb directories. The symlink resolves to its real path, so its passes still
  read their shaders from `orbital_burn/`.
- `publish.py` builds the sheets, crops, metrics (planet mean luminance and silhouette-band
  detail at 10.25 s, plus the camera-compensated frame-to-frame residual at 7 and 10 s at both
  sizes) and the page.
