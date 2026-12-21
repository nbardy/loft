# s2_mask: 1-to-1 port of the heikegani samurai crab (mask variant)

Spec: `specs/reefback_lineup_1to1_surface.md`. Variant `mask` of `examples/bosses/reefback_titan.ts`:
`carapace: kabuto, face: mask, legs: armoured, claws: gauntlet, back: keep`.

## Deliverables

| File | What |
|---|---|
| `scenes/reefback_1to1/mask.loft` | 16 native `surface(u, v)` kinds, 64 instances, `woodblock` passes; `loft check` 0 errors |
| `scenes/reefback_1to1/mask_grids.py` | `build_mask_grids(origin_xz, t, yaw, lift, lean, claw_raise, claw_open, slam, mood=None, audience=None)` -> 57 `SurfGrid`s |
| `scenes/reefback_1to1/render_mask.py` | 4-panel woodblock turnaround via `wb_raster.render_woodblock(..., ssaa=2)` + `metrics.json` |

## Approach: port, not sculpt

Every `strand` / `surface` of `face/mask.ts`, `carapace/kabuto.ts`, `legs/armoured.ts`, `claws/gauntlet.ts`
(through `claws/base.ts` `clawsOf`) and `back/keep.ts` is translated with its own control points, girth law,
section (aspect, squareness), tips, detail and paint. The library laws they call are mirrored from `753f5fc6`:
`through` (Catmull-Rom with mirrored phantoms), monotone `keys`, `chain` (two-bone law of cosines, 3-segment with a
held foot), `polyline`, `spiralTube`/`spiralLine`, `Body.frame` (finger hinges at `palm.frame(0.88, v, 0.35)`),
tip laws (round `sqrt(1 - q^2)`, point `x / len`). The parts are built in crab coordinates and carried by the body
frame (the TS `place(..., rigid(body))`).

Parts (count): kabuto hull (1), sode (2), agemaki tassels (2), mask face 96x96 (1), flat eyes (2), brow plates (2),
tusks (2), armoured legs (8), gauntlet arm / palm / 2 spiral fingers (2 x 4), mound (1), keep tiers (7: battered
stone base, three white walls with window rows, three concave red roofs, the top pointed), pine trunk and limb cones
(14), needle pads (7).

### Smooth forms for Loft's differentiated `surface(u, v)` (my substitutions, documented at each site)

Loft rejects C0 ops on u/v (`E307`) and has no derivative for `log`/`atan` (`E405`). So in `mask.loft`:

- smooth relu `rl(x) = (x + sqrt(x^2 + 1e-6)) / 2` stands in for `max(., 0)`, `abs`, `clamp`; corners round over ~1e-3.
- `through` of 3 points is written in its truncated-power form. With mirrored phantoms the 3-point Catmull-Rom is C2,
  so `q0(tau) - (p0 - 2 p1 + p2) rl(tau - 1)^3` is the spline to within the epsilon.
- a `chain` polyline is linear plus slope jumps at the knots, `rl(m - k)`.
- the leg girth `keys` is a cubic plus `rl^2` / `rl^3` jumps at 0.4 and 0.8 (max error 3e-6 against the monotone Hermite).
- the finger spiral is reparametrized by its turn (`th = 0.8 u`, `g = exp(k th)`), which avoids `log`.
  The TS arc parameter `m = (1 - g) / 0.84` is recovered exactly for the girth, tip and paint.
- `fract` sawtooth in *geometry* (the leg and arm lames' stepped girth, the sode's stepped rows) is a 6-harmonic
  Lanczos-sigma Fourier series: 0.005 error mid-tooth, and each tooth's drop rounded over about 1/14 of a lame. This
  is the one place the Loft silhouette can differ from the TS. Paint (`material`) keeps the TS's `fract`/`abs`/`min`.
- `reefback_woodblock_passes(world, shadow)` takes one kind per slot (its `Vis` pass draws only `world`), so the
  schedule is written out inline with all 16 kinds: the same seven passes in the same order.

### What is not ported (outside this study's files)

`rig.ts` is not in the list: the fight score's clocks, Claw Crush's lunge law, the walk's gait, `alive` drift.
Pose arguments stand in for them. `claw_raise` lifts the crusher's wrist by `crushRise` 7.8 and coils it back by
`crushCoil` 3.0, and its palm unfolds. `slam` drives the wrist to the crush disc and flings the sode and tassels.
`mood` strikes CAST poses in the score's order. The default is `furious` weighted by `claw_raise`, then `wincing`
by `slam`. `audience` is the point the face plays to (`slid`), as it is for a staged crab. The volume-preserving
stretch of `strand` is not applied (it is 1 at rest).
