# s1_fiddler: 1-to-1 surface & strand port of the Reefback fiddler

Spec: `specs/reefback_lineup_1to1_surface.md`. Files: `scenes/reefback_1to1/fiddler.loft` (native Loft v1),
`scenes/reefback_1to1/fiddler_grids.py` (exact numpy port, `build_fiddler_grids(...)`),
`scenes/reefback_1to1/render_fiddler.py` (4-panel woodblock sheet + `metrics.json`).

## Approach: port, don't sculpt

Every strand comes from the TS with its control points, girth keys, section, tips and `paint(m, v)` unchanged. The rig
quantities the TS computes each frame are ported too, from `753f5fc6`:

| TS source | strands | rig law ported |
|---|---|---|
| carapace/pebble.ts | titan (pebble) | `through` Catmull-Rom |
| legs/slim.ts | 8 legs | `chain` 3-bone IK, knots, `nearKnot` pinch |
| claws/fiddler.ts | crusherArm, crusherPalm, crusherDactyl | banner frame (a, o, nrm), GIRTH/SIDE keys, `spiralLine`, `footprintLead` |
| claws/base.ts (`cutterOf`) | cutterArm, cutterPalm, 2 fingers | `pincerClaw`, `palm.frame(0.88, v, 0.35)`, fold |
| face/jitter.ts | 2 stalks, 2 teeth | `bent` (Gauss-Legendre exp-map spine), resting `CAST`, FOLLOW crook |
| lib/stalk_eyes.ts | 2 balls, 4 lids | `lookOf`, pupil/glint/rim paint, lune lids |
| back/lighthouse.ts | rock, tower, gallery, lantern, 5 gulls | `mortar`, TOWER, `gullsRound` on the TS clock |

That is 35 strands, plus the sea. The fiddler variant's inks override the base: brick `[0.34,0.14,0.14]`, brickDark
`[0.16,0.09,0.11]` (oxblood to near-black), and accent `[0.78,0.22,0.12]` (the claw's vermilion).

### Theory before the first render

From numbers.ts and the rig I worked out three heights before rendering: claw tip = 1.35 + 1.2 + 8.64 × 0.94 ≈ 10.7;
lantern top = 1.35 + 1.55 + 7.4 × 0.95 ≈ 9.9; right eye ≈ 6.2. The built grids measure 10.86 / 10.09 / 6.09. The
remaining offsets are the girths (the palm's and lantern's radii add to the spine's height). The run therefore matched
before I looked at any picture.

## Loft-specific choices (fiddler.ts → fiddler.loft)

- **One kind, a sum type.** `kind Fiddler` has one row per TS strand. `part` names the variant; `strand_at` and
  `paint_at` are the two thin exhaustive dispatchers, with one handler per variant. That lets the scene wire straight
  into `reefback_woodblock_passes(Fiddler, Fiddler)`, which takes a single world kind. The sea is variant 0.
- **The build is the rig.** IK knees (`knee_of`), the banner's hand frame, the bent stalks' tips (the same
  `bent_point` the surface uses), the eye's look and the cutter's finger frames are all computed in `build fn`s.
- **C0 TS laws, made smooth for E307.** These are `keys` tables, `chain` polylines, Catmull-Rom, and the sweep's
  clamped round/point tip laws. Each is written with soft corners: `srelu(x) = (x + sqrt(x² + k²))/2` with
  k = 0.004 of the strand's length. That is exact away from a corner and off by at most k/2 at one; the tip laws keep
  their TS shapes (`sqrt(1 − q²)`, linear point), not the smoothstep stand-ins in stdlib.
- **Exact closed form for the pebble.** Its three evenly spaced points with mirrored phantom ends make the Catmull-Rom
  exactly x = −1.6 + 6.6m, y = 0.2 − 0.3d² + 0.15|d|³ (d = 1 − 2m). That is what the scene uses.
- **`log` can't be differentiated (E405).** The spiral tubes (dactyl, cutter fingers) are walked by angle instead:
  g = e^(kθ), and m = (g − 1)/(taper − 1). That gives the TS point exactly; only the stations move.
- **Leg and arm dorsal = in-plane normal of the chain (pn × t).** For a planar chain this is the TS transported
  frame, and it doesn't degenerate on the vertical foot segment (an `up`-projection frame would collapse there).
- **The eyeball** is parametrised pole to pole by angle (a 4-station strand with round-0.5 tips is exactly a sphere).
  The material recovers m = (1 − cos πu)/2 for the verbatim pupil/glint/rim paint.
- Gulls wheel and flap, and the teeth chatter, on Loft's `time` with the TS formulas.
- All paint lives in `material`, verbatim, with `lambert` only: no specular, as the woodblock overprint wants.

## What is deliberately not ported

The stuff that is noise or clocks, not shape: the `alive` idle drift, `tremor`, the restless `dart` look-clock and the
expression score's moods. The pose is the resting cast with both eyes on the audience. The slam in
`build_fiddler_grids(slam=...)` approximates the `lunge` law, which is not in the base files: the wind-up pulls the
wrist back `crushCoil` 3.0 and up `crushRise` 0.4; the strike lands it `footprintLead` (2.818, ported) short of the
disc centre at height 0.7. The lean, the dactyl's wind-up gape and the stretch-in-flight are the TS formulas. The Loft
scene carries rest + wave + open + yaw/lift/lean; it does not carry the slam.

The task says "3 gulls". `TOWER.gulls` in lighthouse.ts is **5**, and 01_wide_V.png shows about 5, so I ported 5.

## Visual self-critique (thumbnail previews, then the full sheet)

- **Front hero vs 01_wide_V.** The silhouette, inks and every landmark match: the raised vermilion banner with two
  cream fingers and a black palm stripe; the cream forearm block at its foot; red ringed stalks with bone eyes; the
  salmon brick tower leaning back and to camera-right behind the right eye; the cream band and railed gallery; the
  black/cream broken lantern; gulls; the oxblood dome with a cream belly at the waterline; two cream teeth; slim
  banded legs splayed into the water.
- **Fixed after the first preview.** The pupils looked off to the side, because the eyes played to the game camera.
  The lineup stages each crab with `audience: {kind: "at", eye}`, so the hero panels now pass the panel's eye. The
  pupils stare out of the print as in the refs.
- **Remaining differences, all traceable to the TS.** The refs' palm carries dark blotches. `fiddler.ts`'s palm paint
  has no `mottle` term (the cutter arm's does), so I ported it without them. The refs' banner gapes wider and the
  stalks bow apart: that is the dance score at that instant (`wave`, triumph), not the resting cast.
  `build_fiddler_grids(claw_raise=1, claw_open=…)` reproduces it.
- **The CPU rasteriser** (`wb_raster`) draws per-pixel paint and keyline hulls in world units. I set the hull widths per
  size class (0.06 / 0.04 / 0.018) so the lines read like the print's at the lineup distance.

## Full sheet (`renders/fiddler_1to1.webp`, 2 x 800x540, ssaa 2, 5.5 to 8.5 s per panel on CPU)

- **Panel 1, front hero.** It matches 01_wide_V's fiddler landmark for landmark. Measured heights: claw tip 10.86,
  lantern 10.09, right eye 6.09 (predicted 10.7 / 9.9 / 6.2).
- **Panel 2, 3/4.** As in 02_slam: the banner stands in front of the right eye, the tower and gallery behind it, the
  cutter tucked under the face.
- **Panel 3, back.** The rock's strata, the brick courses with offset joints, the windows up one side, the 18-rail
  gallery and the open black/cream lantern all read.
- **Panel 4, Claw Crush wind-up** (slam 0.6, dactyl wide): the hand is thrown back over the shoulder, as the TS
  "cocked" pose describes.
- **Self-critique.**
  - The keylines are thinner than the print's heavy hull. A thicker `OUT_BIG` would bring them closer, but that is a
    rasteriser look choice, not a port error.
  - Panel 3's label is black on dark sea and hard to read, and that camera crops the banner's tip.
  - The palm has no blotches (not in the TS paint, see above).
