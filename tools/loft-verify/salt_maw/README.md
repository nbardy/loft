# Salt Maw · study archive

The [current scene](../../../scenes/salt_maw/README.md) runs directly in Loft. This folder preserves how the earlier pictures were made. It contains the camera lists, independent measurements, film assembly and offline gallery. All commands below start in the repository root. Picture links point into the published atlas.

For a new shot, start in the scene. For an older picture, use its number in the atlas. Each shot's manifest records the original settings. To reproduce an older shader revision exactly, use the matching source under `out/sandworm_atlas/history`. The last complete checkout before separating this archive is `fbeda360`.

[Over the ridge](cutting.html) is the 38-second edit. Six stills per shot let you follow the entire storyboard, compare the earlier camera pass and open the nearest 3D pose. The film button plays the contiguous verified footage. The measurements refer to the chosen camera at the indicated sample. The two sequence clocks part company when time cuts back to the rise at shot 13.

[Direction](NORTH_STAR.md) · [Studio journal](RESEARCH.md)

## Looking at the work

[A minute in the studio](progress.html) follows thirty pictures from the clay model to the current portrait. Press **Play** or use the arrow keys. Switch to **All artboards** for one key frame per plate. **Working tests** covers the smaller experiments. The browser address keeps the selected picture.

[Watch the mouth change](progress.html#portrait=velour&part=face) holds the camera at 3.924 seconds. Pick the hook, the fold of red, all three tongues, the shoulder, the dune or the full picture. **Show previous** puts the preceding print into exactly the same crop. **Compare settings** opens a wipe between the two originals. The camera and clock are fixed, and the pose of the animal can still change with the sculpt.

[Follow the sand](flow.html) from any point on the bank through the sixteen metres measured inside the mouth. The first diagram shows the plan, the second the side view. **Save path CSV** samples the selected trajectory at least 120 times a second. Elevation is available from the entrance onward. The first and last samples of each stage use the actual crossing times. **All sources** shows the entire feeding area. The counters always include the full 780 m³.

[Follow the two showers](spray.html#packet=16911&t=2.25) through the first eruption and the dive. Pick an airborne point or type a number between 1 and 147,456. **See an impact** goes to the moment when the moving shoulder strikes the sand. The dashed line keeps gravity and air drag and removes the deflection from the animal. **Both banks** opens the view. The drawing counts all flights even where the film hides them. **Save CSV** includes both paths and the first recorded strike. **Save print** keeps a 1500 × 900 WebP.

[Inside the lip](anatomy.html#cut=25) takes half-metre cuts through the quiet pose. Turn on **Find teeth** to see which enamel remains in view. Choose **Isolate cut** for just the tissue the plane has reached. The callipers measure between two points on the cut, including any intervening air. Their positions and the selected plane travel with **Copy view**. Print the page in landscape to keep one plate and the scale.

For a single file to carry away, use [the offline edition](review.html). It holds the films, turning points, print selection, reduced artboards and test sheets, journal and direction. Use the arrow keys to follow a series and Shift with the arrows to move a chapter at a time. The offline edition is a snapshot. The local results trail below also shows the latest verified frame and capture count while a film is being made.

Start in [the results trail](trail.html) in the finished atlas. The first screen has the films, current portrait and latest decision. **Study trail** contains every mounted sheet. The key frame opens the original images in sequence. Left and right step through the exposures. Add Shift to change sheets. Choose **First to last** to start with the clay. **Working tests** includes unmounted sets with image receipts, including diagnostic masks that carry encoded numbers in their colours. **Turning points** follows a selection of decisions from the open cup through the view of the disappearing animal.

Use [the study wall](trail.html#wall) to see the whole sequence from the first sheet. Slide **Picture size** to change its scale. Point or use the arrow keys to read the caption. Open a picture to see its full series. Closing the study returns you to its place in the wall. All the usual filters work, including **Working tests**.

[By the hour](trail.html#hours) groups sets by the file time of the last picture on the sheet in Seoul. Reprinted pictures can move an early plate into a later hour. The date stays on the link when you select a time and then open a frame. The strip responds to subject and search filters. During a new colour or form study the first picture and latest complete WebP can appear together above the trail. Captures become part of the permanent index after the whole study has a receipt.

Choose **Keep frame** in any study, then **My picks**. The browser remembers the original files, so a working test can become a numbered plate without losing its place. Compare two numbered frames, print the selection, or copy a list of frame references. **Save settings** downloads a JSON file with the selected exposures. The picks belong to this browser. Moving the folder can change which local settings are available.

Each published revision has a small stamp beside the trail. The page checks it when you return and once a minute while visible. A notice lets you load new work without interrupting a film. **Mark through** remembers your place in this browser. The count includes numbered plates. The working tests are listed separately. **Copy link** keeps the exact set and frame, along with the search and filter. The HTML works from local disk with its sibling files. The selected cameras are also available as [text](TRAIL.md) and [JSON](trail.json).

The [atlas](index.html) has the interactive sand maps, material and motion controls and the contact sheets. Extract the archive with its folders intact. The 3D viewers use WebGL 2. The films are AV1. If a browser cannot play one, the frame strip beside each film still opens.

On `compare.html` pick any two exposures by plate and frame number. The **Wipe** control slides between them. **Step both photographs together** keeps the same offset through two series. **Save settings** writes a plain JSON pair with both cameras and all recorded live values. The link keeps the pair and the viewing mode. A displayed frame number starts at one. An original file name can start at zero. If a plate predates a control the comparison shows a dash. A few early instruments recorded only the image, size and time.

In `sculpt/viewer.html`, **Head** shows the three tips, **Section** cuts through the rolled lip and **Teeth** takes the eye inside the mouth. Change from colour to clay at the same angle to see how little the enamel stands proud. Drag to turn, shift-drag to pan, and scroll or pinch to move closer. The interactive study uses WebGL 2, simplified pigments and baked occlusion. `salt-maw.glb` has the full-precision crest mesh in metres. It is open below ground. The prints and movies are the Loft lighting reference.

## Run a camera in Loft

Work from the repository root. Use lab binaries for this revision. A compatible `loft-tools` has persistent targets, raw table reads and the option to omit the final print on a subframe.

```sh
CARGO_BUILD_JOBS=2 tools/dev.sh build loft-tools --fast
CARGO_BUILD_JOBS=2 tools/dev.sh build loft-cli --fast
export PATH="$PWD/target/lab:$PATH"
export OUT="$PWD/out/sandworm_atlas"
s=tools/loft-verify/salt_maw
loft check scenes/salt_maw/story.loft
tools/gpu_lock.sh --gpu-burst --gpu-util 40 --cpu-cores 2 loft render scenes/salt_maw/story.loft --size 1280x1440 --out out/salt-maw.webp
```

To revisit a pair from the atlas, point OUT to the folder containing `catalog.js`. Plate 455, pictures 6 and 18, shows the change in the wet sand at one instant. Give every new set a fresh name.

```sh
node "$s/replay.mjs" coat-again 455.06 455.18
tools/gpu_lock.sh --gpu-burst --gpu-util 40 --cpu-cores 2 --max-minutes 5 "Read the wet neck" node "$s/render.mjs" coat-again
node "$s/replay.mjs" coat-silver 455.06 455.18 stock=5 size=1280x720
tools/gpu_lock.sh --gpu-burst --gpu-util 40 --cpu-cores 2 --max-minutes 5 "Check the value structure" node "$s/render.mjs" coat-silver
```

Each exposure plan records the originating set, dimensions, time and live values. A reprint uses the current sculpt and code. Earlier plates remain the record of their revision. The replay command groups exposures from a common scene and reports unrecorded or retired controls. It refuses to overwrite an existing plan.

## The engine

The arc under the jaw is a separate movement. In the fitted burrow schedule, call `burrow_swing` after transport. Provide the start and end stations in metres and a signed angle in radians as a function of time, leading length and the local window. Both ends stay fixed. See `swing_profile.mjs` for the independent construction, `shoulder.mjs` for the cameras and `check_swing.mjs` for the measurements.

The animal, cameras and all named effects live in authored Loft modules and WGSL. There is no sandworm dispatch in the Rust runner.

| Place | Role |
| --- | --- |
| `story.loft` | Full pose, atmosphere, surface, shadow and film graph. `main.loft` is the earlier lightweight clay rig. `studio.loft` isolates specimens. |
| `stdlib/motion/burrow.wgsl` and `score.wgsl` | Transport a frame along a bent axial path and cue the 13 s gestures. Inertia drives the delayed free edge. A captured history keeps consecutive observations consistent. |
| `anatomy.wgsl` and `sledge.wgsl` | Turn one continuous outer surface under the lip, seat three staggered rows of 48 crowns, and place the traveller on a separate mesh. The same vertices drive the camera and shadow. |
| `stdlib/materials/continuum_tissue.loft` and `shade.wgsl` | Bake the donors and read them in material coordinates. Carry the projected footprint into the finish. Separate dry abrasion, pliant pad, creases, saliva and layered enamel. |
| `stdlib/lighting` | Trace visibility and model the transfer of warm light across the gap in the throat. The tissue response, turbidity and soft film reflections are art directed. |
| `stdlib/physics/sand_bed.loft` and `sand_patch.loft` | Combine the axial section and local terrain history, apply packet receipts, redistribute material and drive a continuous sampled bed. |
| `launch.wgsl`, `break.wgsl`, `swallow.wgsl`, `course.wgsl` | Allocate the shattering sheet, contact with moving skin, runoff and re-entry. Hold the gate assigned at debit, even across shutter samples. |
| `air.wgsl` and `grains.wgsl` | Integrate light along a ray up to the visible surface. Distinguish resolved grains, suspended particles and low dust. |
| `dawn.mjs` and `camera_runs.mjs` | Read the chosen body, tissue and daylight settings. Follow the feeding and plunging paths with the actual perspective cameras. |
| `response.loft`, `stdlib/audio/core/impulse.loft` and `score.py` | Probe the enclosed air on the voxelised body and place the resulting low-frequency pressure, sand, body and sail at a moving listener. |

This is a study of an imagined animal. The path and the intent of the motion are authored. The contact solve, moving rings, sampled deformation and time of flight give them consequences. The sand solver conserves assigned volumes with fixed-point receipts and follows representative clumps. A saturated local height field and a finite number of impact corrections approximate the bank. The body is a deforming surface. The acoustic probe uses a separate volume closed below the active region.

## Live controls

Lengths without another unit are in metres, time in seconds and angles in radians.

| Group | Controls |
| --- | --- |
| Spine | `travel`, `lean`, `crown`, `pitch`, `sway`, `inertia`, `wave_m`, `wave_mps` |
| Valves | `roll`, `reach`, `bias`, `notch`, `jaw`, `saddle`, `brow`, `brim_m`, `turn_in`, `beak` |
| Teeth | `row_depth`, `teeth`, `tooth_tip`, `cusp`, `tooth_sweep`, `renewal`, `tooth_cycle`, `mineral_depth` |
| Shell | `shoulder`, `spacing`, `flatten`, `annuli`, `collar_m`, `cant_m`, `neck_wear`, `weathering` |
| Mouth | `pad_stops`, `pad_width_m`, `pad_depth_m`, `pleat_mm`, `pleat_m`, `pleat_slope`, `branches`, `saliva`, `rim_mm` |
| Live action | `action=1` feeds. `action=3` dives. `action=2` uses the earlier edited camera. `skiffs` sets the scale witnesses. |
| Bed | `sand`, `curtain`, `throw_m`, `wind_x`, `wind_z`, `winnow`, `settle_mps`, `cling`, `carry`, `glide`, `siphon`, `throat_mps` |
| Light | `sun`, `altitude`, `exchange`, `return_gain`, `blush`, `sun_disc`, `stratus_tau`, `dust`, `dust_path_m`, `dust_height_m` |
| Dry film | `dust_coat` sets optical density after a rise. `shed_s` sets the decay time. `flag_stops` and `sand_return` control the light across the exposed mantle. Use `bank_gain` and `bank_height_m` for reflected light on the whole slope. |
| Camera | `yaw`, `elevation`, `height` at focus, `pan` and `rise` in frame heights, `focal_mm`, `eye_m`, `tripod_m`, `closeup`, `aperture_mm` |
| Mount | 0 orbit, 1 skin chart, 2 tooth chart, 3 terrain chart, 4 world point, 5 inside neck, 6 tracked grain. Use `mark_x`, `mark_y`, `mark_z` as described in `story.loft`. |
| Print | `stock`, `exposure` in stops, `strength`, `diffusion`, `grain`, `edition` for continuous tone, cut or monochrome |
| Diagnostic | `channel` for beauty, clay, pigment, normal, roughness, visibility, tissue masks and individual transport passes. `cloud_view` separates aerosol and foreground effects. |

## Colour

Open `grades/paint.html` to look at the fourteen prints in a single light. Touch a swatch for its value. `paint.zip` contains this study, all the cubes and the 135 measured colours in ASE, GIMP, CSS and JSON formats. The first seven and the first run of ten reds are samples from reference I. The other colours come from Loft. The seven colours of a finished view and the underlying control points on a print curve have different purposes. Only the former show how the light lands on the animal. Regenerate them with `agent-build --light --cpu-cores 2 node scenes/salt_maw/palettes.mjs` after the `presshead` renders and the `check_umber.mjs` measurements.

`palette.mjs` builds the 33³ RGB tables and the matching WGSL. Apply a cube to the compressed, display-encoded **Camera** image with diffusion and grain disabled. Use full strength to compare against the same stock in Loft. The local response of a tissue to light precedes that print transformation. Bloom, grain and cut hatching remain separate. These cubes expect full-range values from 0 to 1. Neither a log camera transform nor an HDR transfer curve is built into them.

| Index | Print | Index | Print |
| --- | --- | --- | --- |
| 0 | Kiln | 7 | Oxide |
| 1 | Saffron | 8 | Calcite |
| 2 | Salt | 9 | Sage |
| 3 | Carmine | 10 | Eclipse |
| 4 | Night | 11 | Azurite |
| 5 | Silver | 12 | Umber |
| 6 | Sienna | 13 | Camera, the identity |

## Make a fresh sheet

The tools use a recent Node with built-in Zstandard support, ImageMagick, cwebp and FFmpeg with SVT-AV1. The mounted sheets use Avenir, Baskerville and Menlo. Set OUT to a fresh path before generating new experiments. Use `--gpu-burst` only for short jobs. Large prints use the shared or exclusive reservations specified in the repository instructions.

```sh
export OUT="$PWD/out/salt_maw_study"
s=tools/loft-verify/salt_maw
node "$s/palette.mjs"
agent-build --light --cpu-cores 2 node "$s/check_luts.mjs"
node "$s/experiments.mjs"
tools/gpu_lock.sh --gpu-burst --gpu-util 40 --cpu-cores 2 --max-minutes 5 "Revise the portrait" node "$s/render.mjs" terra
agent-build --light --cpu-cores 2 bash "$s/boards.sh"
```

`experiments.mjs` produces the plans. `boards.sh` only mounts complete sets. Use `RESUME=1` for a batch interrupted with unchanged sources and `REPRINT=1` to remount existing plates. Where a plan requests a table, `tables.mjs` reads the headerless captures and the new checksummed Zstandard captures. The latter are also readable with `zstd -dc`.

## Examine the motion

```sh
tools/gpu_lock.sh --gpu-burst --gpu-util 40 --cpu-cores 2 --max-minutes 5 "Measure the deployed body" node "$s/render.mjs" portproof toneproof
agent-build --sim --cpu-cores 1 node "$s/sculpt_pack.mjs"
agent-build --light --cpu-cores 1 node "$s/mass_track.mjs"
agent-build --light --cpu-cores 1 node "$s/contact_score.mjs"
tools/gpu_lock.sh --gpu-util 40 --cpu-cores 2 --mem 3 --max-minutes 9 "Probe the bore" node "$s/response.mjs" bake
RESUME=1 bash "$s/film.sh" draught descent
agent-build --light --cpu-cores 2 uv run --script "$s/score.py" render draught descent
agent-build --light --cpu-cores 2 uv run --script "$s/score.py" mux draught descent
```

`film.sh` requests its own GPU slots. Its AV1 segments are joined without a second video compression. `encode.sh` decodes the joined movie, and the geometry checks reopen the ordered camera measurements. The sound mix uses stereo 48 kHz audio. The recorded pressure responses describe the lower register. The upper breath and abrasive impacts are synthesis, guided by the measured trajectories, pressure and flow.

The edited atlas is a record of multiple revisions. `publish.mjs` expects the retained pictures, manifests, proofs and mounted sheets. A fresh sheet works on its own. It does not require regenerating this entire archive.

## Make the edited film

The two complete movement studies and the measured impulse responses above supply the body and sound of the edited film. Capture the action tables at the new throw height. Use a separate output directory for a new edition. The saved negative in an existing edition is pinned to the camera path, scene and library it started with.

```sh
agent-build --sim --cpu-cores 2 node "$s/movement_pack.mjs" draught descent
node "$s/ridge.mjs" clock
tools/gpu_lock.sh --gpu-burst --gpu-util 40 --cpu-cores 2 --max-minutes 5 "Measure both actions" node "$s/render.mjs" cinemaproof
agent-build --light --cpu-cores 1 node "$s/mass_track.mjs" cinemaproof
agent-build --light --cpu-cores 1 node "$s/contact_score.mjs" cinemaproof
node "$s/ridge.mjs" film
node "$s/reels.mjs" overbank plan
node "$s/reels.mjs" overbank capture
agent-build --sim --cpu-cores 2 uv run --script "$s/score.py" edit overbank
agent-build --light --cpu-cores 2 uv run --script "$s/score.py" mux overbank
```

The capture requests a slot per batch. Continue an interrupted capture with the same capture command. It starts with the first missing half-second of film.

## Read a cut through the jaw

With the original study plans for `intaglio`, `redcut`, `underprint` and `clasp` in the output directory, run `node "$s/sections_ink.mjs"`. Render `platecore` for the paired ochre and blue drawings. Render `sectionstable` for the lossless comparison and run `node "$s/check_sections.mjs"` to compare the wall with the teeth in place and removed. Pass `sectionstable sectionray` to compare counts against the archived intermediate edition as well. The first 21 views are shared. The final eleven test different angles.

## Reopen the plates for the book

`node "$s/field_camera.mjs"` specifies the twelve film views in `bookfront bookfall` plus `reliefink gumlight satiny umberbank`. Render with the usual GPU wrapper. Run `node "$s/check_field_camera.mjs" bookfront bookfall` against the original dailies and their measured bounds. Nine pupil records in the new exposure are stored with each still. The central record should recover the original gate. The art book uses the original high resolution renders where available. See `folio.py` for the placement of every photograph and the drawing of the movement charts.

## Follow the rolling lip and the new enamel

Open `trail.html#step33` to look over the edge of the mouth. The matched portrait at `progress.html#portrait=upturn&part=face` also shows the change from the earlier roll. The settings in the study drawer can be saved with the source frame.

Starting from the mounted studies, run `node "$s/hanging.mjs"` to specify the returning arch. Render `tiedproof` and the four sets `mooringproof{0,12,24,36}` in separate GPU reservations. Run `node "$s/check_hanging.mjs" sweep`. The shorter interval in the same turn is specified by `node "$s/strain.mjs"`. Its sets are `strainproof{0,13,26,39}` and its check is `node "$s/check_strain.mjs"`. Run `node "$s/hook.mjs"` after the first bridge cast. Render `hookproof` and `pivotproof` before `node "$s/check_hook.mjs"`. The visible sheets are `upturn` and `hookface`.

For the light passing through the enamel, render the chart on the same adapter as the diagnostic views. It measures the conversion from a half-float colour attachment to each of the 256 output values.

```sh
s=tools/loft-verify/salt_maw
export OUT="${OUT:-$PWD/out/sandworm_atlas}"
mkdir -p "$OUT/checks"
node "$s/veneer.mjs"
tools/gpu_lock.sh --gpu-burst --gpu-util 22 --cpu-cores 1 loft render tools/loft-verify/half_chart.loft --size 512x961 --out "$OUT/checks/half-chart.png"
node tools/loft-verify/half_chart.mjs "$OUT/checks/half-chart.png" "$OUT/checks/half-chart.json"
tools/gpu_lock.sh --gpu-burst --gpu-util 32 --cpu-cores 1 --max-minutes 5 "Check the enamel" node "$s/render.mjs" veneerproof corecast
agent-build --light --cpu-cores 1 node "$s/check_veneer.mjs"
```

In the published study, compare `innerivory` and `succession`. The former holds the same tooth under each of five cameras. The latter advances the ages by a sixth of a cycle along each row.
