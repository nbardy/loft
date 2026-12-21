# Inserts study

### Night watch

`shots.js` exports `watch` as a separate take. It keeps the existing cockpit keys,
127-frame beat sheet and lens exposure. The two cubic segments share velocity
and acceleration at the grip. The aperture follows the actual canopy rake,
and the switch shadows use the same spacing, cap height and throws as the mesh.
Mode bit 16 selects the new fixture returns, phosphor sweep, emissive T. rex and
flexing wrist. The standard cockpit and the cut keep their prior settings.

Run from the worktree root with the fitted assets linked at `out/fitted-loft`.
The insert worker reserves GPU batches through `agent-build`.

```sh
export LOFT="$HOME/git/loft/target/lab/loft"
export INSERTS_OUT="$HOME/git/loft/out/serenity-studies/astra-synthesis/.bridge"
export INSERTS_TABLES="$PWD/out/bridge-tables"
insert=scenes/serenity_studies/inserts
node "$insert/inserts.cjs" probe "$insert/watch.cjs"
node "$insert/inserts.cjs" clip watch
```

The proofs are in `$INSERTS_OUT/probe` and the clip is `$INSERTS_OUT/watch.mp4`.
The wide uses the opening camera at frame 84. The shoulder uses the moving
camera then, and the grip uses a closer camera on the same action. Only the
sky changes for `cockpit-wide-planet`. In the three-way comparison the earlier
sets use the same spline and lens as this take so the framing stays registered.

**Round 3** (current `shots.js`, page `~/git/loft/out/serenity-studies/inserts-round3/index.html`): hinge, feed
(the riveted strap down to the copper feed line, whose sight glasses show the fireflies streaming aft into the engine),
sign (a wider skirt of light and distinct paint finishes), cockpit (seated eye with the seat cut, the end scene's sky,
and a real launch throttle the ghost hand yanks down). Decision stills (throttle designs, old and new framing, old and
new sign) are `decisions` in `shots.js`, rendered by `inserts.cjs decide`.

### Round 3 parts (reusable)

[parts.js](parts.js) holds the study's own ship parts as mesh.js details with the ship's paint IDs:

- `throttles.quadrant | latch | dring`: the launch throttle on the centre pedestal (pivot `pivot`), a fixed base, a
  lever that turns about x (group 1) and for `latch` a flap on the grip (group 2); lamps 0-6 (armed, five travel,
  launch). A cockpit shot names one in `throttle`.
- `sightGlasses(h, feedLine)` and `feedLine`: quartz sight glasses (thick wall, sooty inner face) with brass collars
  and steel bands on the **feed line**: the axial copper line on the starboard side of the drive collar at azimuth
  0.333 rad around the drive axis (centre 0.505 from it, pipe radius 0.019), from z -1.02 (forward, hull side) to
  z -1.29. **The engine is the aft (-z) end**: the line runs under the collar from about z -1.16 and on to the bulb.
  The second axial line at azimuth 0.875 is its mirror partner on the upper side.
- [pipe-embers.wgsl](pipe-embers.wgsl): the embers in the line, as a full-screen pass (rows 25-28: line, radius,
  spans, count, speed, clock); [extras-place.wgsl](extras-place.wgsl) cuts the copper inside each sight glass.

[extras.cjs](extras.cjs) builds the `Extra` table from a part list; [extras.loft](extras.loft) is fitted.loft plus the
Extra draws (opaque, depth, glass), the embers pass, the seat cut and [sky-cockpit.wgsl](sky-cockpit.wgsl) (the
composed `starlight-v4` and `iss-night` sky at 420 km, with heading and pitch in radians). These parts are drawn by the live renderer; the
path tracer's BVH is built from the baked hull only, so they would need folding into the baked tables to be path traced.

**Round 2** (`shots.js` at commit `f95d17d3`, page `~/git/loft/out/serenity-studies/inserts-round2/index.html`): hinge, rivets
(path traced), sign, and a seated point-of-view cockpit shot where a ghost glow gathers on the toys, the T. rex
flickers, and a ghost hand grips the stick and yanks it down; the film resumes at 12.5 s, 0.54 s before the drive
fires. Round 1 below; its page is `~/git/loft/out/serenity-studies/inserts/index.html`.

Four moving close-ups cut into the Serenity flight before the launch: a hinge (mid close-up), a row of studs
(extreme close-up), the name plate as its lamp strikes on in the dark, and the cockpit, where a ghost hand pushes a
throttle forward just before the film cuts back for the launch. The page is
`~/git/loft/out/serenity-studies/inserts/index.html`.

## Run

From anywhere. GPU work is wrapped in `agent-build --gpu-share --mem 1` batches of at most 130 frames.

```sh
node scenes/serenity_studies/inserts/inserts.cjs            # render what changed, then clips, the cut, stills, contrast, page
node scenes/serenity_studies/inserts/inserts.cjs page       # clips, cut, contrast and page only (no GPU)
node scenes/serenity_studies/inserts/inserts.cjs match      # the film's frames through the fork vs fitted-native.cjs
node scenes/serenity_studies/inserts/inserts.cjs probe F.js # stills from a list of {name, shot, frame, camera?, patch?}
```

Frames are cached in `out/serenity-studies/inserts/.cache/` under the hash of the forked sources, the asset tables,
the renderer binary, the Lens rows, the time and the size. A rerun renders only frames whose data changed.

## Shots

All in [shots.js](shots.js): `name`, `kind`, `seconds`, one `line`, camera `keys` and the kind's own data.
`inserts.cjs` has one handler per kind, and an unknown kind is an error.

| name | kind | what it is |
|---|---|---|
| hinge | metal | `Hinge` preset: a sideways drift with a slight push, 2 s |
| rivets | metal | `Rivets` preset: push in while panning down onto the rivet row, 2.25 s, path traced (`samples`) |
| sign | sign | `Registry` preset: surroundings at 0.16, the lamp strikes on as a spotlight, slow push, 2.75 s |
| cockpit | cockpit | seated POV; glow, flicker, hand reaches, grips, yanks the lever down; beats in frames, 5.29 s |
| (slot) | slot | a held place drawn as a dark card, no GPU (none in the current list) |

**Camera keys** are either a `framing.js` preset moved in its own frame (`move` in units of its range: a real dolly
with parallax; `look` shifts the aim; `zoom` scales the lens angle) or explicit hull coordinates (`eye`, `target`,
`lens` = frame height over distance). Keys are joined by a C1 cubic; `ends` sets the speed at the first and last key. `samples` renders a shot on the path
tracer (`../../orbital_burn/cinema.loft`); `clock:'film'` runs a shot on the film's clock up to `resume`; `dip` fades
the previous shot to black over that many frames.

**To add a shot**, add an entry with an existing kind and rerun. To add a kind, add its handler to `kinds` in
`inserts.cjs` (it writes Lens rows 11-17; see below).

## What is forked

Only files in this folder; everything else is read from `../../orbital_burn/`.

- `fitted.loft`, `fitted_scene.loft`, `swarm.loft`: copies of the live graph, repointed, with an 18-row Lens and two
  added passes `ghost_a`/`ghost_b` after the motes.
- `surface.wgsl`: in the sign shot only (Lens[11].x bit 1) every hull term is multiplied by Lens[11].y and the name
  lamp's three discs are replaced by the same discs times a cone `cos^k` (k = Lens[11].z) times the strike's colour
  (Lens[12].xyz). Other emitters in frame are darkened too.
- `lamps.wgsl`: `markerLight` gives the name lamp's tube the strike colour (Lens[17].xyz) in the sign shot.
- `ghost.wgsl` (new): the throttle lever (no lever exists in the baked mesh) and the ghost hand, as distance fields,
  ray marched and cut against the exposure's depth. Rows 12.w (opacity), 13-15 (palm centre, finger axis, palm
  normal, curl, size, lever angle) and 16 (lever pivot and length).

With rows 11-17 zero, the fork draws the film's pixels exactly (`match`).

## Renderer and cost

Live (`fitted.loft`) for every shot: one launch of `target/lab/loft render` per frame, about 2.5-4 s at 1200 x 520 on
the shared GPU (contended). The path tracer took 7-18 s a frame at 16 samples in the tests and cannot draw the ghost
pass.
