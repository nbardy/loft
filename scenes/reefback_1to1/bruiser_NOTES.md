# s4_bruiser — Reefback Titan `bruiser`, 1-to-1 surface port

Spec: `specs/reefback_lineup_1to1_surface.md`. The bruiser is `reefback_titan.ts` `variants.bruiser`: claws
`fiddlerAside` (crusher 2.4, crushRadius 4.4, cutter 0.75, clawFat 0.6, crushRise 0.4), face `brow`, back `terraces`
(with `beacon`), base carapace and base legs, temper SHOW_OFF.

## Deliverables

| file | what |
|---|---|
| `scenes/reefback_1to1/bruiser_grids.py` | `build_bruiser_grids(origin_xz, t, yaw, lift, lean, claw_raise, claw_open, slam)` → `list[SurfGrid]`: every `surface` / `strand` of the TS translated verbatim to numpy. `--emit-loft PATH` regenerates the Loft file's seeded growth block. |
| `scenes/reefback_1to1/bruiser.loft` | the native port: `surface(u, v) grid NxM` kinds + `stdlib::geometry::strand` + `reefback_woodblock_passes`. `loft check`: 0 errors, 20 draw kinds, 342 reef cone rows. |
| `scenes/reefback_1to1/render_bruiser.py` | the CPU woodblock turnaround via `wb_raster.render_woodblock(..., ssaa=2)`. |
| `renders/bruiser_1to1.webp` | 2×2 turnaround: low front (as `01_wide_V`), three-quarter, high back, face close-up (as `05_t18`). |
| `renders/bruiser_1to1_pose.webp` | the Claw Crush wind-up and slam poses (as `02_slam`). |

## Approach

1. **Python first, exact.** `bruiser_grids.py` is a line-by-line port of the TS: numbers.ts constants with the bruiser's
   overrides, `chain`/`twoBone` IK, monotone `keys`, `alive`, `spiralLine`, `through` (Catmull-Rom), the superellipsoid
   `dome` with its relief, every paint (ink.ts `cut`, `mottle`, `chance`), `growth.ts` seeded sprouting, headland.ts
   `broadleaf`, terraces stacks/boulders and the beacon. Coordinates are titan's: +x bow, +y up from the water, +z the
   crab's right. A pose's body frame comes from `rig.ts` (lift, lean, Claw Crush wind-up `p` and slam `q`).
2. **Loft second, the same math under the language's rules.** Each TS part is one `kind` with a `surface(u, v)`; the
   rig (IK, eye placement, gaze, mandible hinges, moustache turns, beacon geometry) runs in `build fn`s, which allow
   C0 ops. Paint goes in `material(p, n, uv)`, where C0 is free, so every paint is the exact TS form.
3. **Growth as data.** growth.ts runs once on the CPU at build in the TS too; the Python port runs it and writes the
   342 `emit Cone(...)` rows into the GENERATED block, so the two ports place the same barnacles, mussels, corals,
   fans, kelp, tree trunks and crowns, stacks and boulders.

## Where the Loft port is not bit-exact (and why)

Loft's `surface(u, v)` is auto-differentiated and interval-bounded. That rules out C0 ops on (u, v) (E307), `atan2`
and `log` (E405), `pow` of a base not provably > 0, and divisors not provably ≠ 0 (E212). Inside a surface:

- `min/max/clamp/abs` → `smin_k/smax_k` (sqrt blend, k 0.01–0.02), `ssat`, `sabs`. Geometric error ≤ k/2.
- `turnFrom` (a wrapped bearing difference) → `turn_s(d)`, an arcsin series in sin d. It is exact to 0.4% inside ±45°
  and gated off the far side by `near_side`. It is used for the island's plate windows, ledges and cove.
- `through(m, 3 points)` (Catmull-Rom) → the quadratic Bézier through the same three points (it passes the middle at
  m = 0.5). This applies to the carapace spine and the hood brows. The gulls' five-point V is the quartic Bézier on
  its points.
- A jointed `polyline` spine (legs, arms, shutters) → one straight-bone row per segment, with the whole-limb `m`
  carried as (m0, m1). The geometry is exact, except that the round tip sits per bone, not per limb.
- `keys` (monotone Hermite) and `log` → frame scans baked to a LUT (`scan … on bake_lut`, C0 allowed). The leg girth,
  the great claw's girth and side, and ln g for the three spiral tapers are baked this way.
- `x*x` → `pow(x, 2.0)` (the checker proves it ≥ 0). `isl_cape`'s divisor gets +1e-4, a 0.04% change in the radius.
- The island row remap (30 of 46 rows to the rim) is a smooth-min kink. The material uses the exact remap.
- The head's `tall` select (down below the middle, up above) is blended over a ±0.02 band in ys.

The Loft scene is posed at the rig's rest: t = 0 with every `alive` idle at zero, no blink, no chew, no wave, and the
CAST's posing rest. The Python port takes the full clock and the Claw Crush poses. The Loft `Cone` paints read crab
coordinates as `p − (0, 1.35, 0)`, which is exact at rest because the shell frame equals the body frame there.

## Where the Python port approximates the TS

- **Claw Crush lunge.** The TS reads the disc and the crab's footprint from the live game. The port fixes the disc at
  the lineup's centre (9.6, 5.6) and uses `footprint_lead()` ≈ 2.818. The cocked wrist is `rest − lane·1.5 + up·2.0`,
  and the landed wrist is clamped to 0.98 of the arm's span.
- **Hit-style paints.** Paints that read `hit.p` / `hit.normal` (growth, crowns, rocks) read the nearest strand
  station's crab-coordinate point and normal, via `lookup`.

## Visual self-critique

Read side by side with `05_t18.png`, `01_wide_V.png` and `02_slam.png`.

**What reads as the reference.**
- *Face.* The heavy brick-dark hood brows sit over cream eyeballs with green irises, ringed pupils and glints, and the
  eyes look at the viewer. The crab's left eye is half-lidded under a coral lid and the right eye is wide (the `cock`
  asymmetry), as in `05_t18`. The black handlebar moustache curls up at both ends, the twin cream buck mandibles hang
  below it, and the cutter claw crosses in front of the mouth.
- *Head, legs, antennae.* The head shows the black cheek folds and the vertical streaks of the lower dome. The long
  antennae are banded and lean back. The legs are banded with cream undersides and black joint rings.
- *Great claw.* In the close-up it is a vast brick oval with its black engraved line in the top-left corner, framed
  as in `05_t18`.
- *Back.* The high back view shows the whole terraces build: the turf cap with its wandering edge, the cream cliffs,
  the six leaning brick shell plates with their ribs and cream lips, both tree groves, and the barnacle, mussel,
  coral and kelp growth along the seams. On the point are the lighthouse (brick-mortared tower, black lantern dome,
  gallery), the sea stacks and the boulders.
- *Poses.* The Claw Crush landing lays the great hand flat on the water and shows the furious face (bared mandibles,
  the brows down). The wind-up rears the claw back and shows the gleeful open laugh with the pink tongue.

**Where it falls short of the reference.**
- *Blots.* The reference is covered in round dark-brick ink blots on the head, the great claw and the legs. Ours
  shows `ink.ts` `mottle` exactly (its paint form is ported verbatim), and that pattern is sparser and streakier. The
  round blots are the TS renderer's pigment layer, which `wb_raster` does not reproduce. The fix belongs in the
  shared rasterizer (or the Loft `reefback_woodblock_pigment` pass), not in this crab.
- *Paper.* The reference's paper grain and fine hatch run over every surface. `wb_raster` gives a light fibre grain,
  plus hatch only in engraving mode (the pose sheet's fourth panel).
- *Pose.* At t = 0 the bruiser stands at the rest of its `fiddlerAside` display, with the great claw held up beside
  the face. The `01_wide_V` still catches it mid-wave (SHOW_OFF), with the claw higher and the fingers spread, so the
  claw's silhouette differs from that still by design.
- *Lighting.* Our sun is the stdlib default `[0.15, 0.8, 0.6]` with hard two-tone cel shading. The reference's
  shadow side is softer and warmer. That is shading, not geometry.

The native Loft scene could not be GPU-rendered in this lane: the GPU was held by a 4-hour training job with three
more queued. It is verified by `loft check` (0 errors) and by being the same math as the CPU twin, which renders the
above.

---

<!-- Earlier study notes kept below unchanged. -->
