# crab_01_fiddler — design log

Study: faithful 1-to-1 port of Reefback Titan's `fiddler` variant
(`pick { carapace: pebble, legs: slim, claws: fiddler, face: jitter, back: lighthouse }`, fiddler inks) into
`scenes/reefback_lineup/fiddler.loft` (`fiddler_sdf`, `fiddler_mat` on the shared contract), with the harness
`scenes/reefback_lineup/test_fiddler.loft` (Vis64 + ShadowMap + sun_sky + tonemap_aces) and the CPU twin
`scenes/reefback_lineup/preview_fiddler.py`. 0 LOC in `crates/`.

## What I took from the TypeScript, number for number

| Part | TS source | Ported as |
|---|---|---|
| Stance | numbers.ts `ride 1.35`, `floor -1.7` | body frame origin `[0, 1.35 + pose_y, lean_z]`, feet on y = -1.7 |
| Pebble | pebble.ts: spine -1.6..5.0 arching 0.05/0.2/0.05, half-width 4.1(0.86+0.14m), half-height 1.7(...), tips 0.5/0.42 | three overlapping ellipsoids (rear/mid/front) whose union matches the rounded trapezoid, wider in front |
| Pebble paint | dark body ink, brick growth lines at s = 0.32 and 0.12, black rim at s = -0.1, cream belly | same lines on s = section sine; wet chitin coat 0.9 over micro-granules on `carapace_dome_warp` coordinates |
| Slim legs | roots `[3.2, 2.0, 0.8, -0.4]` at y -0.1, z ±0.85·4.1; feet `legFeet`; lengths 4.0/3.8/1.6; knee bend `y + 0.4 s z`; last segment straight down; girth keys ×0.34 | 2-bone IK to the ankle 1.6 above the foot, then the foot segment hanging down; tapered bones 0.34 → 0.21 → 0.124 → 0.03 |
| Leg paint | brick top / cream under (cut s > -0.3), cream band + black ring at each knot, black past m 0.9 | same, m measured along the whole 9.4 leg; `limb_tilt` facets + granules under a wet coat |
| Great claw | fiddler.ts: crusher 2.4 → hand 8.64 long, 2.28 widest; GIRTH/SIDE keys; aspect 0.5; arm 2.688/2.52 from shoulder `[3.9, -0.1, 2.255]`; wrist rest `[5.6, 1.2, 4.955]`; `along [-0.3, 0.92, 0.15]`, face `[0.7, 0, 0.7]` | flat hand = 14 ellipsoid stations along the spine in a 3-stage rigid map; dactyl hinged at 0.55 L, 0.45 R out, 0.5 L long, curl 0.75, taper 0.22 |
| Claw paint | accent → cream at a ragged m 0.6, three engraved lines per palm face, black point and wrist; dactyl accent → cream at 0.2, black past 0.93 | same, m from `claw_arc_warp`; wet coat 0.85 |
| Claw motion | display wave (wrist +[0,1.1,0.8], hand swung up/out/back), Claw Crush (cocked over the shoulder, landed face down along the lane, stretch 16% mid-strike, squash 10% at contact), clicks to DACTYL_WIDE 1.1 | `claw_lift`, `claw_out`, `slam_phase`, `click_phase` channels |
| Cutter | base pincer at cutter 0.75, clawFat 0.6: palm 2.175, arm 2.219/2.13, fingers 0.95 palm, curl 0.8, gape 0.3 | same; palm brick with a cream band beneath; `small_lift` raises it |
| Jitter face | EYES R root `[4.35,0.9,0.95]` len 4.0 r 0.72, L `[4.3,0.9,-0.95]` len 3.6 r 0.66; rest cast; FOLLOW 0.45; TREMBLE 0.12; dart clocks 0.6/0.8 s; blink 4 in 10 | 3-bone bent stalk per eye (lean, bow, crook), restless look targets, tremble bursts, a snap on every half-beat, whip after the slam, blinks |
| Eyes | cream ball, pupil 0.42 slid 0.32 toward the look, glint 0.34, ring 0.06, lids as lunes (LID_BACK -0.4) with a black edge, flush 0.22 | same; the lids are thin spherical lune shells; cornea coat |
| Mouth | MOUTH hinge `[4.74, 0.8, -0.1]`, tip `[4.99, 0.18]`, ±0.23, girth 0.25 aspect 0.4, jaw 0.1 chattering | two rounded plates in a rot_z map |
| Lighthouse | rock spine `[-2.6,1.15,-0.5]→[0.9,1.35,-0.3]` girth 1.9; TOWER foot `[-0.9,1.55,-0.7]`, height 6.4, girth 1.05→0.72, lean `[-0.26,1,-0.2]`; gallery at 0.9 H, g1+0.32; lantern 1.0 tall | same; `mortar(m, v, 16, 10)` coral/accent brick, cream band 0.74..0.8, three windows; the lantern is a glass wall bitten open with six mullions and a warm lamp |
| Gulls | gullsRound: rho 2.2+0.55i, height 0.9+0.45i, turn ±0.42/-0.33, flap 6.5+0.7i Hz, scatter after the slam | same equations, 3 gulls (see below) |

## Choices that are mine

- **Bones.** Measured with `loft check` before writing: `round_cone` fed moving endpoints derives L = inf, a hand
  rotation of the query derives L = 3, but a `map` with moving angles around a constant-endpoint `round_cone` derives
  L = 1. So every tapered limb (24 leg bones, 4 arm bones, 6 stalk bones, tower, dactyl, cutter horns) is a `bone`.
- **The flat hand** is ellipsoids, not a swept section: an ellipsoid with a moving centre keeps L = 1, and a capsule
  bound (`max`) restores far-field step length the min-radius ellipsoid bound throws away.
- **`unit()` instead of `normalize`** in every geometric path: the interval check cannot bound `normalize` of a
  moving vector that may pass through zero (E211 on `normalize(cross(UP, a))`).
- **Gallery rails.** The TS paints 18 black segments on a cream ring; the brief asked for 18 black rails, so they
  are geometry (posts under a top rail) above a cream deck ring.
- **Gull count.** TS `TOWER.gulls` is 5; the brief asks for 3 wheeling gulls, so 3.
- **Lantern.** TS: a black cage stub with a few cream panes. Ported as a thin amber glass wall with a bite out of
  one side, six black mullions and an emissive lamp, so the "broken-open lantern" reads lit at sunset.
- **No expression channel.** The contract has no face channel, so the face plays its rest cast (manic, bug-eyed,
  roaming) with the half-beat jitter; the TS triumph-in-a-taunt is not driven.

## Upgrades from woodblock to Meta Render Engine PBR

One lobe stack for every part, because Loft requires all material paths of a kind to use the same lobes (E405):
`skin(albedo, rough, coat_w, tilt, sss_col, sss_r, film_w, sheen_col, glow) =
wet(albedo, rough, coat_w, tilt) + sss + film + sheen + emit_lobe`. Each part sets the lobes it doesn't use to zero.

- Crab chitin: `chitin::wet` (ggx + clearcoat) on granules (`granules`, `limb_tilt`) laid on body-fitted
  coordinates (`carapace_dome_warp` for the pebble, `claw_arc_warp` for the crusher's m). The crusher coat is 0.85.
- Eyes: wet cornea coat over a faint cream sss. Teeth: sss.
- Rock: sea-spray coat.
- Lighthouse:
  - brick at roughness 0.82, with soot toward the top;
  - iron mullions and rails;
  - amber glass using film and emit;
  - the lamp as pure emit.
- Gulls: sheen.

## Lipschitz: how the bound got to 1.0

Bisected with subset copies of the trace (each `loft check` derive takes 70-95 s):

| Subset | Derived L |
|---|---|
| legs, pebble, arm, hand, dactyl | 1.0 |
| cutter, stalks, eyes | 1.0 |
| lids (lune wedge = max of dot products with time-varying plane normals) | 2.3648 |
| lighthouse (gallery deck + top rail as nested-`length` tori) | 1.4142 |

Fixes:
- **Lids.** Each lid is built in a map: `frame_ang` turns the eye's up onto +y and its side onto +z, and one more
  `rot_z` per wedge plane makes that plane's distance a single coordinate. The geometry is the same as before.
- **Rings.** The two tori are now 18 chord capsules each, between the rail posts. The sagitta is 0.016, which can't
  be seen at this scale.

Final result: `kind FiddlerCrab derived L 1.0000..1.0000` (derive 95 s, cached), `Sandbar 1.0`, exit 0.

## Compiler workarounds left in the source (each has a comment at its site)

- **E701.** `select(1u, 0u, c)` was emitted to WGSL without the `u` suffix, so `eye_of` uses
  `u32(select(1.0, 0.0, c))`.
- **E003.** Part ids are plain ints and `fiddler_part -> i`, because `0u` constants were typed `i`.
- **E211.** `normalize` of a moving vector has no interval bound, so `unit(v) = v / max(length(v), 1e-4)` is used.
  The CPU twin clamps the same way.

## Turnaround and visual self-critique

`renders/fiddler_turnaround.webp` (1280x960, four 640x480 panels) is rendered by `preview_fiddler.py`, the CPU
twin. It mirrors every SDF group and material term of `fiddler.loft`, plus the harness's sun_sky (sun and 12 sky
patches), ACES and sRGB. The four panels were rendered in parallel, one thread each, taking 64-87 s per panel.
Command: `preview_fiddler.py OUT.png --panel i`, then `OUT.webp --compose p0..p3`.

What reads:
- The silhouette is a fiddler: one huge claw, a low body and spider legs.
- The crusher's vermilion→cream gradient, ragged seam, engraved lines and black tips read in every view. The
  wet coat gives sharp sun highlights.
- The 3/4 panel shows the display wave with the scissor open (dactyl swung up from the pollex).
- The slam panel shows the claw cocked over the shoulder with the cutter lifted.
- The eyestalks are tall and tilted, and the big cream/black bug eyes look past each other, which gives the manic
  jitter look.
- The legs keep the TS banding (brick top, cream underside, cream and black rings at the knots, black tips), and
  all 8 feet land on the floor.
- Lighthouse: the mortar courses read on the tower, as do the cream gallery with the 18 black posts and the lit
  broken lantern. 3 gulls appear, two of them mid-flap.

Weaknesses (not fixed: each is either faithful to the TS or outside the crab):
- **The carapace reads plum more than oxblood.** BrickDark [0.16,0.09,0.11] under a blue-sky coat shifts purple.
  The TS ink is kept as given.
- **The lantern reads as a gold crown at distance.** The broken-open rim and warm glass give it a jagged
  battlement silhouette.
- **The sea-rock is mostly buried in the pebble's back.** It only shows as a dark collar in the back view, as in
  the TS, where the rock sits on the shell.
- **The slender cutter is small and mostly hidden behind the body in the hero views.** That is faithful
  (`cutter 0.75`).
- **The harness Sandbar's coated puddles mirror the sky strongly** (front and back panels) and pull the eye. This
  is a harness floor choice, not part of the crab.

---

<!-- Earlier NOTES.md content on this branch (another study), kept as it was. -->
