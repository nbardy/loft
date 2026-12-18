# Inserts study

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
| studs | metal | `Studs` preset: a track along the row of domed studs, 2 s |
| sign | sign | `Registry` preset: surroundings at 0.16, the lamp strikes on as a spotlight, slow push, 2.75 s |
| cockpit | cockpit | chairs, back along the cabin, in on the toys; ghost hand pushes the throttle, 3.75 s |

**Camera keys** are either a `framing.js` preset moved in its own frame (`move` in units of its range: a real dolly
with parallax; `look` shifts the aim; `zoom` scales the lens angle) or explicit hull coordinates (`eye`, `target`,
`lens` = frame height over distance). Keys are joined by a C1 cubic; `ends` sets the speed at the first and last key.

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
