# s3_islander — 1-to-1 port of the Center Hermit Islander

Spec: `specs/reefback_lineup_1to1_surface.md`. Deliverables:

- `scenes/reefback_1to1/islander_grids.py`: `build_islander_grids(origin_xz, t, yaw, lift, lean, claw_raise, claw_open, slam) -> list[SurfGrid]`,
  the 4-panel render (`--out DIR`), and the `.loft` data generator (`--write-loft FILE`).
- `scenes/reefback_1to1/islander.loft`: 23 native `surface(u, v)` kinds plus the woodblock sea, wired to
  `reefback_woodblock_passes` through two `world` stores. `loft check`: 0 errors.
- `renders/islander_1to1.webp`: front hero, 3/4 hero, the coil's face, and the Claw Crush wind-up in engraving.

## What the islander is (from the TS, not from the pictures)

`reefback_titan.ts` → `islander = { claws: fiddler, face: dandy, back: spiral, legs: hermit }`, `carapace.rise = 2.2`.
The override chain matters: `fiddler.numbers` (crusher 2.4, cutter 0.75, clawFat 0.6, crushRise 0.4) and
`hermit.numbers` (legRoots 3.6/2.8/2.0, feet fanned forward) replace `S`'s values. The light on the shell is
`lightOn` from `lighthouse.ts` (coral brick in 16 × 10 courses, gallery, *broken* black lantern, size 0.4, no gulls),
not `beacon.ts`'s intact lantern room. `beacon.ts` is the terraces' light; it shares `mortar` and `galleryRound` with
`lighthouse.ts`, which are ported here.

The shell's numbers produce a different picture from the round-5 concept art. With `rake 3.22, tilt 0.08` the axis is
(0.078, 0.080, −0.994): the coil's face looks almost straight to the crab's left, as the `lowLeft`/`lowRight`
camera comment in `reefback_titan.ts` says. `mouth.axial 4.6` makes the last whorl 10.3 units thick along that axis,
so it straddles the whole body. The mouth opens forward and down, and the rising carapace sits inside its lip.
`spire 0.7` raises the curl into a low cone. The coil face's centre is 0.86 above the still water, so its lower half
is under the sea, and under the TS sun (0.15, 0.8, 0.6) the face is on the shadow side, printed in indigo
overprint. I kept all of this as the TS has it: it is the 1-to-1 port, not a re-sculpt toward the concept art.

## Plan numbers (computed, not hand-set)

| quantity | value | source |
|---|---|---|
| shell axis | (0.07808, 0.07991, −0.99374) | `planOf` |
| tip (crab coords) | (−1.549, −0.486, −6.663) | `planOf` |
| suture φ (lo), own suture | 0.00668, 1.91064 | bisection, 60 steps |
| summit (back, φ) | (0.0975, 0.1396) → crab (−0.96, 3.80, −0.98) | `summitOf` 41 × 90 |
| groves (b0, φ0) | (0.1975, 0.2965), (0.2875, 0.5930) | `shoulderOf` |
| copies | 108 barnacles, 7 trunks, 21 crown blobs, 1 plinth | `run`, `tree`, ring, crust |
| crushLead | 2.818 | `footprintLead` |

## The two ports

**Python (`islander_grids.py`): the exact one.** Monotone `keys`, the Catmull-Rom `through`, `chain` IK with its
polyline, `spiralLine`, `gridU` grid spacing, the barnacle `run` with its gaps and `chance` seeds, `hash3`'s PCG,
`twin.where` and every paint formula are ported as written. Each part is a plan function returning plain numbers
(`leg_plans`, `great_claw_plan`, `cutter_plan`, `face_plan`, `growth_copies`, `light_plan`) and a grid built from it.

**Loft (`islander.loft`): the same formulas under the surface rules.** The compiler differentiates `surface(u, v)`
for normals, so I rewrote each piecewise TS function in C1 arithmetic and named the change at its site:

- `coil_frame` normalises (`dir`, E405), so the coil is three `scan … on bake_lut` rails (outside, lip roll, throat)
  built from `coil_frame`. `frame()` has `b = t × n`, so the sinistral hand needs `angle = −TAU·back` and
  `growth = +ln W / TAU`. That gives `centre = tip + W^−back (c·out(back) − t·axis)`, Raup's point exactly.
- The carapace's `through3` spine is a transported-frame rail.
- `log` has no derivative (E405). The shell's outside is gridded evenly in turns, where the TS uses `gridU`; spiral
  tubes run by turning angle with `g = e^{kθ}` instead of arc length. Both change the grid spacing, not the surface.
- `keys` tables became smoothstep sums: exact at every key, with zero slope at each key where the TS uses the
  harmonic-mean slope. Measured max deviation: hand girth 0.037, hand side 0.033 (units of the 2.28 half-width), leg
  girth 0.054 (of 0.5).
- Each polyline chain is one straight kind per segment. The pinch at an inner knot comes from that segment's own end,
  which equals the TS `min` form because every segment is longer than 0.1 in m.
- The data the TS searches or scatters (the suture bisection, the summit and shoulder searches, the 137 copies, the
  IK joints at the feet's homes) is a generated block, `islander_grids.py --write-loft`, produced from the same plan
  functions. The `.loft` and the turnaround therefore cannot drift apart. Kinds are code; rows are data.

## Not the TS (stated so nobody mistakes it for the source)

- No `alive(...)` noise and no rig clocks. The pose arguments stand in for them: `claw_raise` is the banner's `wave`,
  `claw_open` is the dance's click toward `DACTYL_WIDE`, and `slam` drives Claw Crush's posture p (0 → 0.5) and
  progress q (0.5 → 1). `lean` is the stance lean (pitch −0.12 rad per unit, as `pitchOf`).
- The crush lunge law lives in `rig.ts`, which is not ported. The wrist mixes rest → cocked (back `crushCoil`, up
  `crushRise`) → landed (`crushLead` short of the disc, 0.7 above the water) in straight lines.
- The shell frame is the body frame; the TS reads it `temper.lag` (0.25 s) late, and at rest the two coincide.
- `cut` in the TS is a one-pixel screen-derivative edge. Here it is a fixed-width smoothstep in the painted
  quantity's units (`CUT_W`, or the width given at the call).
- Loft round tips use `tip_round_s` / `tip_point_s` (smoothstep closures). The eyeball's 0.5 round tips are written
  as the exact sphere, `2√(u(1−u))`. Growth copies are capsule-like strands, not exact sphere-plus-tangent-cone hulls.

## Verification

- `./target/lab/loft check scenes/reefback_1to1/islander.loft`: 0 errors, 23 kinds, row counts match the plan.
- The GPU was held by another project's training run (agent-build `gpu` slot, 4 h limit, queue of 3), so no GPU still
  was rendered. The verification render is the CPU woodblock raster (`wb_raster.render_woodblock`, ssaa 2).
- `git diff --stat main -- crates/` is empty.

## Visual self-critique

(filled in after inspecting the final render; see below)
