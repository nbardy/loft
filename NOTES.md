# stage_ocean_dance_rig · Reefback lineup: dance rig, ocean stage, harness

Spec: `specs/reefback_lineup_faithful_port.md`. Branch `rollout/reefback_lineup_faithful_port/stage_ocean_dance_rig`.
Outputs: `out/rollouts/reefback_lineup_faithful_port/20261209_opus55_fanout/stage_ocean_dance_rig/`
(`renders/stage_dance_rig.webp`, `metrics.json`, this file).

## What was built

| File | Role |
|---|---|
| `scenes/reefback_lineup/dance_rig.loft` | The 64-count routine (BPM 120, PERIOD 32 s) as pure functions of `(member, t)`: places and transitions, ten per-member channels, the slam, the grab/throw, chorus motif, solos, struck button, and the GROUP.wide / SINGLE camera rig (`stage_camera`, `stage_camera_aim`). |
| `scenes/reefback_lineup/ocean_stage.loft` | `ocean_sdf`/`ocean_mat` (swell + chop, indigo water with Fresnel coat, foot-foam collars, slam crash foam, ring waves, crown spray), `boat_at` (afloat, carried, wound back, thrown on a ballistic arc, landed), the scaled sloop `sailboat_sdf`/`sailboat_mat`, the sunset `stage_sky`, `stage_light`, and `pub schedule stage_sun_sky`. |
| `scenes/reefback_lineup/test_stage.loft` | Harness: 5 stand-in dancers driven by every channel, the sea, 5 sloops, Sun + Sky rows, one camera, `stage_sun_sky`. |
| `scenes/reefback_lineup/preview_stage.py` | CPU NumPy twin (uv script): the same SDF / material / light equations line for line, sphere-traced into the 4-panel sheet. |

0 LOC in `crates/` (`git diff --stat 3c302458 HEAD -- crates/` is empty; the branch point is the spec commit).

## Sources and how faithful

The TS `src/` tree is gone from the checkout; `routine.ts`, `lively.ts`, `sea.ts` and `ring.ts` were recovered from git
`33cdcbf7^`. Inherited from the TS, unchanged: formations (V `x=-8|m-2|`, line `x=-2a²`, diagonals), the routine law
(cyclic tracks, arrive 0.15 s snap 4, `over` keys power 2, struck `hit` keys anticipated over 0.13 s, the groove
`-0.35((cos+1)/2)²` held off by the struck hold, clicks open 0.125 s / snap 2/30 s), the swell (two TS swells, 16 s and
8 s), the ring wave (speed √(5·2.16) = 3.286, length 6, crest 0.5, trough 0.3, reach 22, dying from 0.75), the throw
physics (windback = taken − keel·1.5 + up·2.15; v0 from land, g 20, T 3, stroke 0.3; one turn in flight), the sloop
spec × 0.5429 (L 3.8, beam 1.194, mast 5.157, heel 0.2), the SUNSET washes, the red sun toward [−1, 0.012, 0] r 0.075,
engravingSunset's light [−0.95, 0.3, 0.05].

Mine (additions or approximations, each commented at the code site):
- Three chop octaves (L 3.2/1.6/0.8) over the TS swells so the glitter path breaks up.
- Crown spray at the slam (a 1.3 m jet plus eleven flared fingers per landing for 1.2 s). The TS had only crash foam and
  rings; the slam needed a silhouette above the water.
- Ring-wave falloff: TS 1/√r is replaced by an exp fit `0.45 + 0.55·exp(−0.16(r−3.4))` and a linear end fade
  (the interval prover bounds √ and smoothstep badly; see Lipschitz).
- Solo own-manner emotes use the base temper; the stance solver's slam/grab body is keyed segments, not solved.
- Stand-in dancers (carapace, eyes, crusher, cutter, eight legs) are placeholders for the crab modules of other lanes;
  the channel contract they obey is documented in `dance_rig.loft`'s header.
- Only one camera per program (E520): the harness uses GROUP.wide.V; the other shots go through `stage_camera(shot, t)`.

## Lipschitz (all sound, no `unproved`)

`loft check scenes/reefback_lineup/test_stage.loft`: **StageSea 2.3629, StageCrab 1.0000, StageBoat 2.1172**
(limit 2.5). What it took:
- Dynamic rotations of dancers and boats go through map stages (`move |> rot_y |> rot_x`), not hand-written trig;
  crab 9 → 1.0.
- The sheer polynomial is clamped to its domain; boat 98 → 2.12.
- Discontinuous `select`s in fields (ring shape, sheer) became branch-free abs/half-angle forms (E211).
- The sea: one ring alone certifies at 1.80, but the prover sums every ring that can reach a cell over the whole loop
  (up to five near the line), giving 6.75 at scale 0.6. `OCEAN_SCALE = 0.21` keeps it proven at 2.36. **Cost:** the
  sea marches ~2.9× more steps than the true bound (≈1.05·0.6) would need. The twin marches at 0.6 (same surface, the
  bound it actually needs). A per-ring cell cull in the prover would recover this, but that is `crates/` work.

## Verification (CPU twin; GPU was held by a 12 h training job, then memory pressure stopped `agent-build`)

`renders/stage_dance_rig.webp`, 1600×900, four 800×450 panels, ~3 min on 2 threads:
1. **V formation**, count 63.2 (the struck button), GROUP.wide.V.
2. **Line slam**, count 12.9: crash foam, ring waves, crown spray, all five crabs flat after the strike
   (`pose_y −0.62`, roll 0.12, slam_phase 2.25).
3. **The throw**, count 26.6: five sloops at the 25.7 m apex, tumbled 2.72 rad, with arcs from `boat_at` sampled 12–15 s.
   A level eye pulled back past lineClose (lens 4 crops the apex).
4. **Sloop close-up**, count 19: the islander's boat afloat at (12.6, 0.07, −4.6).

Inspected and fixed during this pass:
- The sun disc was the sRGB ink ×7 as an emitter; ACES blew it to cream. It is now the ink decoded to linear at gain
  1.4, and it reads vermilion, half set.
- Two glitter paths: `sky_patch(4)` ([−0.95, 0.25, −0.17]) mirrored in the 0.07 GGX lobe like a second sun.
  `stage_light` now evaluates the twelve sky patches from the normal (view = n), which keeps their diffuse share.
  Now one path.
- The crown fingers stood upright and 0.32 thick, reading as posts; they now flare out and thin. The 3.2 m column read
  as a pillar, so it is 1.3 m now.
- The throw panel cropped the boats; the eye was moved.

Self-critique (what still looks wrong):
- The stand-in crabs are tube toys; their eye stalks dominate the close-up. Expected, since the real crab modules come
  from other lanes.
- Ring craters at count 12.9 read as deep bowls with toothed rims, too graphic next to the soft TS reference. Crest 0.5
  and trough 0.3 are TS values but the 0.65·s|s| sharpening exaggerates them; a softer profile is the next knob.
- Foot-foam collars print as dotted rings (eight feet each) rather than a churned patch.
- In the throw panel the boats are small at 25 m; a dedicated throw shot would sell it better.
- The twin's noise2 hash differs from WGSL, so chop detail is not bit-identical to a GPU frame; shapes and colours are.
- No GPU frame was taken: `stage_sun_sky` is checked by `loft check` (modules 6, Vis/Shadow/Shade passes) only.
