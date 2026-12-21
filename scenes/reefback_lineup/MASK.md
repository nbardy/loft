# crab_02_mask_samurai — the Heikegani samurai mask crab, ported 1-to-1

Spec: `reefback_lineup_faithful_port` (`meta_render_pbr_lacquer`). Source of truth: the Reefback Titan's
`mask` variant (`examples/bosses/reefback_titan.ts`: carapace kabuto, face mask, legs armoured, claws
gauntlet, back keep) and its numbers (`titan/numbers.ts`).

Files:

| File | What |
|---|---|
| `scenes/reefback_lineup/mask.loft` | the crab: `mask_sdf(p, t, pose_y, lean_z, roll, yaw, claw_lift, claw_out, small_lift, slam_phase, click_phase) -> f` and `mask_mat(p, n, …same…) -> Bsdf` |
| `scenes/reefback_lineup/test_mask.loft` | standalone harness: Vis64 + ShadowMap + `sun_sky` + `tonemap_aces` on a sandbar at the sea floor (-1.7), a 120 BPM demo dance driving every channel |
| `scenes/reefback_lineup/preview_mask.py` | an exact CPU mirror (numba) of `mask.loft` and the harness's light, for the turnaround |

`crates/` is untouched (0 LOC).

## Sculptural approach

**Everything is a stdlib primitive under an isometric map.** The first attempt carved the mask's relief
as a displacement of the sphere in its angular coordinates (atan2/asin of p): derived L = 4009.
Lames stepped with `fract` along a bone fail the derive outright (no finite bound), and a hand-written
capsule formula derives 2.45. So the distance is built only from `sphere`, `capsule`, `ellipsoid`,
`round_cone`, `round_box` and constant-coefficient planes, joined by min / max / smin / smax / ssub with
constant k. Every frame is a rotation (`map … |> rot_y |> rot_x |> rot_z`), so each derives at L = 1.
Angular coordinates (atan2, asin, fract) appear only in `mask_mat`.

Frames: the ground frame `Crab` (legs, feet planted on the sea floor) → `CrabBody` (the body's ride
1.35 + pose_y, lean, yaw, roll, Claw Crush pitch) → `MaskFace` (the mask's sphere centre (0.85, 0.1, 0)
tilted 0.4 + nod; x the mask's normal, y its up, z the crab's right).

- **The war mask** (face/mask.ts): the sphere R 4.2, cut by the square-to-disc window (two elliptic
  cylinders along the normal, smin'd at the middle line), and a rim 0.16 proud. The relief is ellipsoids
  seated on the sphere in its tangent frame (`mk_fell`): the nose, its wings, cheekbones and muzzle are
  smin'd at 0.22; the sockets are ssub'd 0.3 deep. The gape is ssub'd along the grim mouth line
  (-1 - grim s²), and opens with the lips' parting and the jaw's drop. Thick lips are capsule chains on
  the line, the lower one riding the jaw. The flat cream eyes are flattened balls (r 0.8, half-depth
  0.24) seated on the sphere, and their ink (lids, lash, the crossing nirami pupils) is painted on that
  flat front. The two V brow plates are capsule chains 0.3 off the sphere, clipped to a 0.52 slab. The
  cream teeth come in two rows, with upper fangs at |s| 0.6 and two lower-jaw tusks (capsule chains
  0.19 → 0.06, rising out of the corners). The brim is a lacquer band standing 0.42 proud over the brow.
- **The kabuto** (carapace/kabuto.ts: from -2.6 to 4.3, half-width 3.9, half-height 2.5): one ellipsoid
  bowl in glossy urushi (lacquer, coat 0.9, rough 0.16), its suji ribs gilded brass, and a red band laced
  cream below. Each sode hangs on its flank as six lamellar rows: tilted round_boxes, each stepped 0.13
  out at its lower edge. They flare 0.42 at rest, sway with the walk and fling 0.3 after the slam. Two
  agemaki tassels hang at the back.
- **Legs** (legs/armoured.ts): 8 two-bone IK legs from legRoots (0.85 of the half-width out) to legFeet
  on the sea floor, bones 4.0 and 3.8. Each bone is aligned to +y by its map and carries five round-cone
  lames, narrow (0.9 r) at the upper edge and flared 26% at the lower edge, where the next lame overlaps
  it. The dactyl is red to a cream point, and cord bindings sit at the knee and ankle.
- **Gauntlet claws** (claws/gauntlet.ts on claws/base.ts): a lamed arm (25% flare) whose IK is clamped
  inside its span so bone lengths stay exact. The lacquer palm is three smin'd ellipsoids in a
  rotation-only palm frame. Two curled horn fingers are four-capsule chains opening in the palm's plane;
  the crusher (1.4×) gapes 0.28 → 1.13 with the click and the wind-up.
- **The keep** (back/keep.ts, K 1.0 at (-0.7, 0), mound top 3.0): a moss mound smin'd onto the bowl, and
  a battered stone base (stone [0.70, 0.63, 0.50]) built as three frusta. Above it rise three cream
  plaster wall tiers with black skirts and window bands, and three concave red roofs. Each roof is the
  keep.ts sweep g(m) = top + (1-m)^p (eave - top) as three frusta, which gives the upturned eave and the
  steep crown. Gilt eave tips, a finial and a pair of shachihoko cap it. Two crooked pines (14 round-cone
  trunk and limb segments, bark with cracks) carry 7 layered needle pads (moss over mossDeep, with sheen
  and subsurface).

Expression follows face/mask.ts CAST. The moods are triumphant = claw_lift (the taunt's mie, eyes
crossed), furious = Claw Crush's wind-up (V brows, jaw dropped, nirami), and wincing = the slam. Each
face channel goes through `mk_pose(base, tri, fur, win, w)`.

## Soundness: how the derived L went from 4009 to 1.0

`./target/lab/loft check scenes/reefback_lineup/test_mask.loft`: **MaskCrab derived L 1.0000**, Sandbar 1.0000.
The MaskCrab derive takes 37 s with 11,805 bound evaluations, and is cached until the trace changes.
`loft check scenes/reefback_lineup/mask.loft` passes on its own. `git diff --stat crates/` is empty.

| Step | Derived L | What fixed it |
|---|---|---|
| relief as angular displacement of the sphere | 4009 | rebuilt from seated ellipsoids |
| first all-primitive build | 2.39 | rotations written out in arithmetic: the derive cannot see cos² + sin² = 1, so it charges `|c| + |s|` per stage. Rewrote the face's tangent frame (`mk_fell_at`), the pine pads' yaw and the sode rows' 0.3 tilt as `rot_y`/`rot_z` map stages |
| | 1.41 | a battered side `(|x| - w0 + k y) / sqrt(1 + k²)` costs `(1 + k)/sqrt(1 + k²)` (probe: k 0 gives 1.000, k 0.3 gives 1.245, the roofs' k near 1 gives about √2). Each side became a `mirror_x` stage followed by a `rot_z(atan k)` stage |
| final | **1.0000** | |

Two more fixes from the check:
- The gape ellipsoids' radii are floored with `max(.., 0.1)` and `max(.., 0.08)`. These are identities, since bare and drop are ≥ 0, but without them the derive cannot prove the radii stay off zero (E211 Unbounded).
- The chosen leg index is carried as an `f`: a `var` assigned from the loop counter is typed `i`, while the leg functions take `u`.

Rough primitive count per distance evaluation is about 270. Legs take 112 (8 × 14) and the face about 44. The keep and pines take about 50, the claws 44, and the kabuto and sode 18.

## Renders (CPU mirror)

The GPU was held by a long training run, so the renders come from `preview_mask.py`. It is a numba mirror of
every `mk_*` function and of the lobe stack (`ggx_bump`, `sss`, `sheen`, `coat_bump`, evaluated
bottom-to-top). It also mirrors `sun_sky`, with the 12 Fibonacci sky patches and, because the harness
emits no Sky or Sun kind, the stdlib default sun [2.2, 2.0, 1.7] and dome colours, then applies ACES.
Where it is not exact:
- `ggx_energy` is a fit;
- the shadow map is a soft-shadow march and AO is a 5-tap estimate;
- a far haze fades the sandbar.

I checked the mirror against `mask.loft` line by line. `loft-tools slice` could not be used as a numeric check, because it clips to a fixed window inside the hull.

- `renders/mask_turnaround.webp` (1600×900, 4× AA, 148 s on 8 threads). The four panels are:
  - the front hero at rest (stern);
  - the 3/4 hero;
  - the back, showing the kabuto, sode, tassels, keep and pines;
  - the dance, at the top of Claw Crush's wind-up (furious nirami, jaw dropped, great claw high).
- `renders/mask_face_closeup.webp`: the stern rest face beside the furious nirami.

## Self-critique (from the renders)

What reads:
- The mask carries the character. From the front you see the vermilion relief, flat cream eyes in black rims, the two black V brow plates, the grim downturned lips over the cream tooth row, and the tusks.
- The furious pose deepens the V, drops the jaw to a black gape with both tooth rows and the long upper fangs, and crosses the pupils toward the nose.
- The keep reads at the lineup's distance: stone batter, three cream tiers with black skirts and windows, red upturned roofs, a gilt finial and shachihoko. The two crooked pines carry layered moss pads.
- The legs read as segmented lacquer armour, with a red edge on every lame, cord at the knee, and red dactyls.

What is weaker:
- **The kabuto's black urushi barely shows from the front.** The mask covers the bow, and what remains is mostly the red laced band, so the lacquer bowl reads only from the back and above. Raising `bowl`'s threshold or narrowing the band would put more black in the hero shots. I left it at the TS paint's proportions.
- The gauntlet fingers are fat brick-red horns. They read as a claw, but at a distance they look soft; a sharper taper on the last capsule would help.
- In the dance pose the raised crusher's arm runs almost straight up, so the fingers are foreshortened to a sliver. A camera further left, or a little claw_out, would show the open gape.
- The sode are small from the 3/4 view, and the gilt brim lip is strong against the sky. Both are matters of taste.

Inherited from the TS: every number and paint rule listed above. Added in this port: brass ridges, eave tips and shachihoko (the TS prints no metal); the lacquer coat values given in the brief; and the derive-friendly construction (map-stage rotations, round-cone lames instead of `fract`-stepped ones).
