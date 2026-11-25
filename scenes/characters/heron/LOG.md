# The Long Verdict: heron log

Module: `heron.loft` (copied into every `rounds/rNN/` so each round carries the module it was rendered with).
Pictures and the trail: `~/git/loft/out/meta/boss/heron/` (`rNN/`, `view/rNN.webp`, `trail.jsonl`).
Tools here: `gen.py`/`rNN.py` write a round; `evalsdf.py`/`ascii.py` evaluate the SDF on the CPU through `loft check`
(a check returns held(margin)/missed(by), so a check is a point probe: that is how the geometry is tested before a
queued GPU sheet; no Rust built, no GPU used).

Facts learned before round 1 (all from `loft check`, no render):
- `move(v)` in a map ADDS v to the point (the frame's origin moves to -v). Head frame is
  `q |> move(-hc) |> rot_y(look) |> rot_z(-pitch)`: positive look turns the beak toward +z, positive pitch lowers it.
- The derived Lipschitz bound is printed per kind. Rotating by a column with sin/cos by hand gave L 2 to 3.7; maps give
  L 1 (rigid). Dividing by a non-constant gave 8954 and E212. A hem `sin` and a sharp `smoothstep` on a splintered
  post top gave 16 to 25. Final: Heron 2.2 to 2.5, Post 3.0.
- A branch on the point is E701: no early-out bounding sphere. Parts are min/smin, culling is the kind's job.

## r01: blockout, three skeletons x three views, plus the original heron.loft

Decision on the starting point: render `scenes/heron.loft` unchanged as `s0_orig`, but build clean. Its body is
horizontal (a hunting bird, 0.85 m hip, neck solved with an S IK); the brief needs a vertical column with a folded
neck and a beak held down, which share almost nothing but the S. The neck there is a chain of capsules driven by
`solve_s_neck_ik`; I use a cubic Bezier whose control points make the S, since I want the head to rest on the shoulders.

Skeletons (flat clay, one light, sky white-grey so the black-on-light mask can be thresholded):
- A column: narrow straight tabard (half width 0.055 at the hem), tight S, beak 78 deg down.
- B sweep: hem dragged 3 cm backward (cloak trails as in inspo 02), head forward of the shoulders, beak 66 deg down.
- C wall: wide square shoulders (half width 0.085), head sunk 3.4 cm, beak 86 deg down.

Prediction (written before the sheet):
1. Frame fit: figure plus post about 0.6 m in a 1.25 m camera at fov 40: 50 to 65% of the tile height.
2. Front silhouette height:width, measured on the black mask at the widest row: A about 3.5, B about 3.1, C about 2.3.
   Only A meets "three times as tall as wide". Side silhouette width:height about 0.4 for A, 0.5 for B (cloak plus beak).
3. Beak reads as a blade standing 3 cm ahead of the chest in side and three quarter views; in the front view it is a
   thin vertical line on the centre line (foreshortened), strongest on C (beak 86 deg).
4. Weak, predicted: the head is too big and tall (skull long axis is vertical when the beak points down), so the S neck
   is NOT readable in any tile; it is one lump from shoulders to crown. Plumes are thin and barely seen at 200 px.
5. Frame time 12 to 40 ms per tile (L about 2.2 to 2.5, about 45 primitives); the original heron under 10 ms.
6. The original heron reads as a generic wading bird (long horizontal body), and is rejected as the base.
7. Best pick before looking: B for the side (cloak sweep breaks the rectangle), A for the front.

### r01 outcome (sheet: view/r01.webp; frame times 32 to 52 ms, original heron 7.4 ms)
Scored against the prediction:
1. Frame fit: right. Figure plus post is 65% of the tile height. But the figure is narrow, so the tile looks empty:
   closer camera next (0.78 of the distance).
2. Ratios: CPU silhouette (same SDF, `sil.py`) gave front A 3.7 (predicted 3.5). Side B 2.2 wide (predicted 0.5 width:height = 2.0). Right.
3. Beak: B side reads as a long blade (right). A and C: the near-vertical beak is flush with the chest, no silhouette; and
   in the front view clay on clay hides it (right for C, wrong for A: it is hidden too).
4. WRONG: I predicted the head too big. It is too small and too thin: a bead on a thin stalk. The plumes stand up
   from the occiput as two vertical rods like antennae, because the occiput points up when the beak points down and I
   started them upward. The S neck is not readable: the neck is a thin straight tube between a bell and a bead.
5. Frame time 32 to 52 ms against a predicted 12 to 40: high by about a quarter.
6. Original: a robot (ball, capsule neck, box stage), 7.4 ms. Rejected as predicted.
7. Best pick B for side: right (only skeleton where the beak reads).
New findings: the post reads as a bucket with a crown of cones (too fat, shards ring the rim); the tabard reads as a
dress/bell (scalloped hem, round shoulders, nothing at the neck); the front views are all "bell with a pin". None of
the three is yet the character.

r01/s0_orig: rejected, a robot not a column; used only as the record of the start.
r01/s1_A_column_side: rejected as a character, kept as the parent of V1 (narrow column and tight S).
r01/s2_A_column_front: rejected, beak invisible against the column.
r01/s3_A_column_q3: rejected, same.
r01/s4_B_sweep_side: kept, parent of V2 (beak reads, swept cloak breaks the rectangle).
r01/s5_B_sweep_front: rejected, wide bell.
r01/s6_B_sweep_q3: kept as reference for the sweep.
r01/s7_C_wall_side: rejected, the column hides everything.
r01/s8_C_wall_front: rejected, a block; the wide shoulders read as a hunched wall, parent of V3 for its cowl idea only.
r01/s9_C_wall_q3: rejected.

## r02: three different heads on three different necks and cloaks, plus masks

Changes (all in the module): head 0.031 x 0.018 x 0.019 skull and 0.0125 beak base (bigger); plumes now start at the
occiput and run back then droop (no rods); neck 0.020 to 0.0135 thick with `rise` controlling how much neck shows;
tabard raised hem at 0.088 and made narrower and taller with a folded-wing mass behind the shoulders; a cowl ring whose
size is `cowl`; post thinner (r 0.050), widening toward the water, three back splinters; iris, beak and plume colours
(still clay everywhere else) so the face can be read; mask: 1 gives a black figure for the silhouette test.
Builds: V1 hood (cowl 1.3, hooded skull, beak 72 deg), V2 heron (neck rise 0.11, sweep 1.0, beak 57 deg), V3 judge
(head sunk in cowl 1.5, stern brow, beak 80 deg). 9 clay tiles (side, front, three quarter) and 3 black masks (side).

Prediction (before the sheet):
1. Side silhouette h:w from the CPU scan of the new SDF: V1 3.0, V2 2.5, V3 3.1 (plumes included). The 200 px masks should
   agree within 0.2. V2's beak is a clear forward spike, V1's a thin one, V3's invisible against the chest.
2. The three read as three different characters from the side: V1 a hooded monk, V2 a heron in a cloak, V3 a squat
   judge. At 200 px V2 is the most heron, V1 the tallest.
3. The eye (yellow iris, black pupil) is found at 600 px in side and three quarter tiles of V2 and V1 and not in V3
   (sunk under its brow) and is NOT seen in the front tiles because the head turns 0.6 rad away.
4. Still weak: no tatters, felt and feathers are one clay; the neck S reads only in V2.
5. Frame times 40 to 65 ms (L 2.9 now; plume radius fix lowered it from 3.6).

### r02 outcome (view/r02.webp; frame times 46 to 71 ms, mean 57; masks: r02/masks_200.webp)
1. Mask h:w (bbox on the rendered black figure, post removed, plumes and beak included): V1 2.62 (predicted 3.0), V2 1.92
   (predicted 2.5: the forward beak and swept hem make it wide), V3 3.06 (predicted 3.1). Only V3 is "three times as tall as wide".
2. The three differ as hoped from the side. V2 is the most bird; V1 a stork in a sack; V3 a blob. At 200 px NONE is the character:
   each reads "short fat bird in a sack with its head bowed". The neck does not read in any of them (lump from shoulders to
   head), the hooded skull is a pale egg, the plumes are thin wires.
3. WRONG: the eye is not found in any tile. And a bug I did not predict: the beak and plume colours were applied by
   head-frame x alone, so the whole body is bone yellow and its far side dark (plume mask). Fixed in the module (proximity).
4. Right: no tatters (hem is a straight line; scallops are below one pixel), felt and feathers are one clay.
5. Frame times 46 to 71 ms against a predicted 40 to 65: right, though the front of V1 (71 ms) is above the 60 ms target.
Other: the post is a fat vase as wide as the figure and the three splinters read as a crown; it must be narrower than the feet.

r02/t00..t02 V1_hood: rejected (egg head, stork). Its cowl idea kept.
r02/t03..t05 V2_heron: kept as the best silhouette family; its swept cloak and forward beak, made slimmer and taller, is r03 S1.
r02/t06..t08 V3_judge: rejected, a blob; kept only as the extreme for the straight-down beak (S3).
r02/t09..t11 masks: kept as the measurement.

## r03: slimmer, taller, longer neck; costume parts on; three builds

Changes: neck rise up to 0.15 so the S shows; plumes thicker; pale throat/neck; costume geometry added (open-sided
tabard shell with two panels, body and folded wings visible in the openings, red stole on the left shoulder, ten lead
weights, bronze bell on a cord that touches the water); flat colours (paint 1): iron-grey felt, blue-grey feathers,
bone beak, yellow iris with pupil, black crown cap; post narrower than the feet; face colour bug fixed.
Builds: S1 verdict (heron-first, rise 0.13, beak 69 deg, sweep 0.6), S2 hooded (rise 0.09, cowl 1.4, hooded skull, beak 77 deg),
S3 sentinel (rise 0.15, straighter neck, stern head, beak 80 deg, no sweep).

Prediction for r03 (before the sheet; CPU silhouette scans of this exact SDF gave the numbers):
1. Mask h:w (bbox, plumes and beak in, post out): S1 2.9 side / 3.6 front, S2 3.6 / 3.1, S3 4.3 / 4.1. All three above 2.8, so all pass
   "tall"; S3 is so thin it may read as a stick (h/w above 4).
2. At 200 px the neck S shows in S1 only; the head+beak is a clear "hammer" shape; the cloak reads as a column with a hem gap.
3. The red stole is the first thing found at 600 px in the front tiles (the only saturated colour), the bone beak second; the eye
   (yellow iris, black pupil on a pale skull with a black cap) is found in S1 and S2 side/three-quarter tiles and not in S3 front.
4. The open tabard sides show a blue-grey body in the side tiles; the bell hangs beside the post and touches the water in side views
   (lip at y = 0); weights are 10 grey dots on the hem.
5. Frame time 50 to 75 ms (L 2.83, more primitives, but material work is per pixel after the march).
6. Still weak: the felt is flat colour, no folds; the hem is straight; the cowl and hood do not read as cloth.

### r03 outcome (view/r03.webp; masks r03/masks_200.webp)
The face finally reads at full size: black cap, pale face, yellow iris with pupil, bone beak (but iris radius 0.0095 is about 3 px at
200 px; it is not found at the sheet's 400 px tile size). Scored:
1. Masks (bbox includes the hanging bell and cord, so the ratios are inflated): S1 3.43, S2 4.31, S3 5.03 (predicted 2.9 / 3.6 / 4.3).
   Without the bell the CPU scan said 2.86, 3.58, 4.31, so the prediction was right and the mask measurement was wrong: masks must
   leave the bell out (or measure above y = 0).
2. Neck S: it reads in none. The neck is a white tube, straight in the side view, between a white donut (the cowl, which painted white
   because paint_color did not know it is felt) and the head. The head+beak is a hammer, as predicted.
3. Red stole is found first at 400 px in all front tiles (right), bone beak second (right). Eye NOT found (wrong, size).
4. Open sides show the blue-grey body, but too much: the slot is wider than the panels, so the body is a blue egg and the tabard is two
   thin grey plates. The bell and cord read; the bell lip touches the water.
5. FRAME TIME WRONG BY 5 TO 7 TIMES: 341 to 373 ms per tile, including the mask tiles (no water, no post). r02 was 57 ms with the same
   L (2.83 vs 2.88), so it is the new costume geometry or the new material, not the bound. Round 4 is an ablation to find it.
6. Weak, as predicted: flat felt, no folds, straight hem (the torn hem was added after this snapshot).
7. New: the clay water has a bright vertical streak in front/three-quarter views (the sun's shadow edge on a lambert floor with only the
   figure casting), and the post is still a pale pedestal as wide as the cloak.

r03/u00..u02 S1_verdict: kept (best read: stork-heron with ribbons, stole, bell).
r03/u03..u05 S2_hooded: rejected: same body, the hooded skull is a bald egg; cowl idea dropped.
r03/u06..u08 S3_sentinel: rejected: too thin (h/w 5), head floats high.
r03/u09..u11 masks: kept as measurement (with the bell caveat).

## r04: frame-time ablation (one pose: S1 side; twelve module copies)

The sheet prints each tile's GPU time, so one pose with one change per tile is a measurement. Variants: a control, b constant material,
c solid tabard (no shell/slots/tears/torn hem), d no weights, e no bell, f no stole, g no body, h straight hem and no tears, i all
costume parts removed, j weights as ten literal spheres (no sin/cos), k bell without the lip torus, m paint by two distances plus position rules.
Prediction: control 340 ms again. The thin hollow shell is the main cost: c drops it below 150 ms and i below 90 ms. b (material) saves under
40 ms. d and j save about 20 ms each. e, f, g, h, k each under 20 ms. m saves under 40 ms.

### r04 outcome (ablation, S1 side; view/r04.webp)
a control 366.9 ms | b flat material 356.9 | c solid tabard 350.9 | d no weights 253.6 | e no bell 350.9 | f no stole 349.2 |
g no body 374.5 | h straight hem and no tears 305.5 | i all costume parts off (hollow tabard and torn hem kept) 207.2 |
j literal weights 282.6 | k bell without lip 352.5 | m cheap paint 369.3.
Scored: control 340 predicted, 367 got (right). WRONG: the hollow shell is not the main cost (c = 351). WRONG: material is not the cost
(b and m within 10 ms of the control). RIGHT: weights are the largest single saving (d: -113 ms; the sin/cos loop costs 84 ms
more than ten literal spheres) and the straight hem helps (-62). The costs are NOT additive: removing one thing at a time
saves little until all the thin, near-parallel details are gone (i: 207 ms, still 3.6 times r02). Reading: one kind bounds the
whole figure, bell and plumes included, so every pixel in that big box marches the full field; a warp is as slow as its slowest ray,
and thin shells, tears, tatters and 5 mm spheres make grazing rays take many steps.
Decision: split the figure into small kinds with their own tight bounds (cloak, head and neck, leg, stole, bell, ten weight rows),
emitted by one build fn `heron(...)`. A ray then pays only for the parts whose bound it enters. Joints between kinds are hard
unions instead of smooth blends (cloak/cowl vs neck, neck vs head: the neck+head stay one kind).
Not kept: r04 was a measurement; no picture of it is a design.
r04/v00..v11: all rejected as designs; v03 (no weights) and v08 (bare costume) kept as the numbers.

## r05: split kinds, lit and textured, first look at the face and the hem

Module rewritten: `heron(...)` build fn + six kinds; material channels as named functions on stdlib lobes (albedo_of, rough_of,
metal_of, fuzz_of, mask_color, one `shade` that stacks ggx + sheen; view 1 and 2 return roughness and part mask as flat emitted
colour). S1' changes: slots narrower (0.031) so the body is a sliver not an egg, cowl is felt, skull 0.034 x 0.021 x 0.022, iris
radius 0.0125 (was 0.0095), post r 0.034. Lighting: low warm sun (3.2, 2.5, 1.7) 35 deg to one side behind the figure, mist sky, a
cool Sky for fill, dusk sky with the sun's glow, wooden post, dark water, two fogged snags. Tiles: lit side/front/q3, head and hem
close-ups, four sun directions, two neck variants (curl 1.6), two masks.
Prediction (before the sheet):
1. Frame time: if per-kind bounds cull rays, 40 to 90 ms per tile (the cloak L 2.9 is the worst kind); if not, 350 again. I put 65% on
   the first. Close-ups cost more than full views (more pixels on the figure).
2. The face reads in the close-up (iris, pupil, black cap, bone beak, plume ribbons); at 400 px in the side tile the iris is a dot.
3. Back light gives a bright edge on the beak, neck and left side of the cloak; the front faces are dark blue-grey (only the sky
   fills them); the water carries a soft shadow of the figure and the bell's lip touches it.
4. No surface exceeds 0.8 display luma over 30 px except possibly the water's sun streak (ggx 0.45); the felt looks dull and the
   feathers show tile rows only in the close-up.
5. Neck curl 1.6 reads as an S in the side view at the cost of a wider silhouette: h:w drops from about 3.4 to 3.1.
6. Mask h:w with the bell excluded: S1 about 2.9, neck variant about 2.7.
