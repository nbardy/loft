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

### r05 outcome (view/r05.webp; frame times 150 to 173 ms)
1. Frame time: wrong on both sides of my 65/35 bet. Splitting halved the cost (350 to 150-173 ms) but did not reach 40 to 90.
   The cost is the same for the wide tiles, the close-ups and the masks (no water, post, snags): so it does not scale with pixels
   covered by the figure and is not the environment. Suspect: the 1024 shadow map (a constant number of rays through the figure's
   kinds). r06 measures it.
2. Face: reads in the close-up but the iris radius 0.0125 sits proud like headphones: reduced to 0.0105 and sunk in r06.
3. Rim light: yes on the beak, neck and plumes in the low-sun tiles; the sun-behind tile (w07) gives a halo and a lit water patch.
   The front faces are dark blue-grey, as predicted. The cloak is too dark at 400 px to read its folds.
4. Highlights: none above 0.8 on the figure; the water has a bright sun streak in the front tile (w01) and a bright gradient
   where the low sun meets it, more than 30 px above 0.8: the water must be roughened or darkened (ggx 0.45 is too glossy for black water).
5. Neck curl 1.6: the S still does not read (the neck is hidden behind the beak and cowl); silhouette h:w fell from 2.52 to 2.46.
6. Masks with the bell removed from the measurement: S1 2.52, neck variant 2.46 (predicted 2.9 and 2.7): the CPU scan overstated by
   about 15%. At 200 px it is a stork with a hammer head, not an exclamation mark. Only the more upright T2 (CPU 4.3, expect about 3.6) can pass.
6b. New: the snags are flat pale slabs (a fog emission of 0.55 times 0.55 swamps the wood): darker, tapered, jagged tops in r06.
Wanted but not yet: felt folds are not visible at this distance; the stole reads (red) in every front tile; the bell and cord read.

r05/w00..w02 lit S1: kept as the first lit look (parent of T2). w03 close head: kept as the face check (eyes too big). w04 close hem: kept (weights,
tatters, leg and bell read; the post top is a flat cap, wants splinters). w05, w06, w07 sun variants: w05 (low sun behind-left) kept as the best
light; w06 (key from the front) rejected: flat, no rim; w07 (behind) kept as an option for the final hero. w08, w09 neck variants: rejected, no gain.
w10, w11 masks: kept as measurement.

## r06: frame-time again (shadow map) and the upright T2

Perf tiles on one pose: x00 shadow 1024, x01 512, x02 256, x03 none, x04 only the cloak casts (512), x05 figure without stole, bell,
weights (512). Design tiles: T2 upright (sweep 0.2, stoop 0.3, beak 77 deg, neck rise 0.15, squeeze 0.7), eye sunk, flatter cowl,
snags darker and tapered, as lit side, front, three quarter, head close-up and two masks.
Prediction:
1. If the shadow map is the constant cost: x03 (none) under 70 ms, x01 about half of x00 minus the base, x02 near x03. If not, all six
   within 10% of 165 ms and the cost is the kinds' own march (then L and the thin details are the lever, next round).
2. x05 saves little (under 15 ms) because the stole, bell and weights have tiny bounds now.
3. Masks h:w: T2 side about 3.6, front about 3.8 (CPU 4.3 and 3.9 scaled by 0.84 and 0.97). Both over 3.
4. The head close-up shows the eye as a bead with a pupil, not headphones.

### r06 outcome (view/r06.webp)
Frame times: shadow map 1024: 146 ms; 512: 102; 256: 103; none: 85; only the cloak casts (512): 100; figure without stole, bell, weights
(512): 102; the T2 design tiles 100 to 106; masks 125 (side) and 91 (front).
1. Shadow map: right that it is a constant cost, wrong about its size: 1024 costs 44 ms more than 512, but 512 and 256 are the same, and
   the figure without a shadow map still takes 85 ms. Use 512.
2. x05 (no stole, bell, weights) saved 0 ms (predicted under 15): right, and it confirms the remaining cost is the cloak, head, leg kinds' own
   march, not the small parts. The only lever left is the Lipschitz bound: the derived L was 2.9 (cloak), 2.15 (head: round cones), and
   every extra step is a multiple of it. r07 replaces every round cone and ellipsoid with exact capsules and spheres (L 1.0 to 1.05 for every kind
   except none above 1.06 apart from the snags 1.5) and moves the sawtooth hem out of the cloak field into 16 separate torn strips.
3. Masks h:w with the bell excluded: T2 side 3.18, front 3.29 (predicted 3.6 and 3.8, CPU 4.3 and 3.9: it is 12 to 25% under the CPU scan again).
   Both pass 3 for the first time. At 200 px it is a pillar with a long bill and ribbons: the exclamation mark, though the head is a white tube.
4. The eye is a bead in the close-up (headphones fixed). Looking at x09: the top-hat cowl and a very long white head+neck tube with a bone bill
   read better as "judge" than r05, but the cowl is a chimney pot: replaced by a conical collar in r07.
5. Snags are now dark grey tapered slabs: still flat, wanting broken tops (r07 gives a V cut) and more mist between them and the camera.
6. The wide-sun water streak in x07 (front) is gone from 400 px view only because the water roughness went from 0.45 to 0.78 after this round was
   made? No: r06's module still has 0.45 (the change came after the snapshot). The streak persists in x07; r07 has 0.78.

r06/x00..x05: measurement, kept as the numbers. r06/x06 T2 side, x07 front, x08 q3: kept as the pose to carry (T2) while S1 is retired.
r06/x09 head: kept. r06/x10, x11 masks: kept.

## r07: channel sheet (T2, capsule-only field)

T2 shown four ways: side, three quarter, head close-up, hem close-up; each as the final picture, as flat roughness (view 1) and as the flat
part mask (view 2). The sheet runs with SHEET_AOVS=albedo,normal, so the renderer's base colour and normal appear beside every tile; the
roughness and mask tiles are my own flat emitted colours, built from the same channel functions as the lit material (`rough_of`, `mask_color`),
which feed ggx (albedo, rough, metal) and sheen (albedo * fuzz).
Other changes in this snapshot: every field part is a capsule, sphere or box (derived L 1.0 to 1.05 per kind, snags 1.5), the hem is a straight
line with 16 `HeronTatter` strip rows, a conical felt collar replaces the donut cowl, water roughness 0.78, snag tops cut in a V.
Prediction:
1. Frame time 25 to 55 ms per tile (L from 2.2 to 1.05 means roughly half the marching steps; the shadow map and the fixed passes keep a floor near 20 ms).
2. The part mask shows felt (grey), feather (blue, only in the side openings), leg (green), beak (yellow), lead (white dots on the hem),
   bronze (orange bell), stole (red), iris (cyan) and plumes (violet), neck and face feathers pink; the 16 tatter strips are grey like the felt.
3. Roughness: felt and stole near white (0.95), feathers mid grey, beak and bell darker, with the beak's top edge line visibly darker (0.30).
4. In the normal view the tabard shell shows the cylindrical shading and the slots; the hem is now straight with strips hanging from it.
5. The final picture has no highlight above 0.8 on the figure; the water is duller than r05's.

### r07 outcome (view/r07.webp is long: three images per tile; use r07/yNN_*.webp, .albedo.webp, .normal.webp; frame times 53 to 73 ms)
1. Frame time: 53 to 73 ms against a predicted 25 to 55. Down from 100 (r06), 150-173 (r05), 340-370 (r03). Every field kind now has a
   derived Lipschitz bound of 1.0 to 1.05, so what is left (about 55 ms) is the fixed passes plus the shadow map; the close-ups on the hem
   cost the most (67 to 73 ms, more figure pixels). Just above the 60 ms line on the close-ups.
2. Part mask: right in every listed colour. The mask view shows felt grey (and the 16 tatter strips), feather blue only in the side openings,
   leg green, beak yellow, bronze bell yellow-orange (the bell is orange in the table but reads yellow: the flat emit is tonemapped),
   stole red, iris cyan, plumes violet, neck and face pink. The white lead weights vanish against the pale sky in the mask view.
3. Roughness: felt, stole and tatters near white, beak and bell darker, the beak's top edge visibly darker; the neck mid grey: right.
4. Normal channel: the renderer's normal shows the cylindrical shell, the slots and the hem strips; the head shows the S neck's tube.
5. No highlight above 0.8 on the figure; the water is duller: right.
6. New problems: the bell is a bead stack (gold nuggets), not a bell; the bill reads as a wide yellow slab in the close-up; the neck is a white tube down
   to the cowl; the felt and feather textures read at 640 px only as grain; the snags are still flat grey slabs.
r07/y00..y11: kept as the channel record (final, roughness, mask for side, three quarter, head, hem).

## r08: hero set

Changes: bill radii 0.0098 to 0.0026 (was 0.0115 to 0.0030); a dark eye stripe running from the eye back toward the plumes; the neck is
blue-grey at the shoulders and pale only near the head; closer camera (0.62), low sun behind-left at elevation 0.14; shadow map 512.
Tiles: hero side, front, three quarter, from behind-left, sun straight behind, two head close-ups, hem close-up, three masks, a roughness channel.
Prediction:
1. Frame 50 to 75 ms, the hem close-up the slowest.
2. The side and three-quarter hero tiles read at 600 px: black cap and pale face with the iris, the long bone bill, the red stole, the hem
   strips with the bronze bell. The back view shows a plain felt cloak with the folded-wing mass bulging behind the shoulders.
3. Masks h:w with the bell excluded: side 3.0, front 3.3, three quarter 3.3 (all within 10% of r06's 3.18 and 3.29, the bill is thinner).
4. The eye stripe reads in the head close-ups as a dark line toward the plumes.

### r08 outcome (view/r08.webp; frame times 52 to 77 ms, hero tiles 55 to 67)
1. Frame 50 to 75: right (the three-quarter mask is the outlier at 77 ms).
2. WRONG framing: closer camera (0.62) with the target at y = 0.34 cut the head off in five hero tiles. The tiles that show the hem, tatters, weights, red
   stole, slate feathers in the side openings and the bell read well; the head reads in the two close-ups (black cap, pale face, eye stripe visible
   as a dark line, bone bill) but the eye is on the far side in z05.
3. Masks (bell excluded): side 3.17 (predicted 3.0), front 3.31 (3.3), three quarter 4.41 (3.3: the three quarter view is end-on, a narrow pillar).
4. Back view: a plain slate-and-felt cloak with the folded wing mass bulging behind the shoulders, as predicted. The sun-behind tile gives the best
   mood of the set: a warm halo, the figure dark against it, a lit patch on the water.
5. Still weak: the figure reads as a cloaked knight with a bird head more than a heron: a tube neck, a slab body, the bill is still thick, no throat fringe,
   no hood; the snags are flat; felt folds are not visible below close-up distance.
r08/z02..z04 and z07: kept as the strongest pictures. z00, z01: kept (head cropped). z05, z06: kept. z11 roughness: kept as a channel record.

## r09: the hero set again, head in frame

Changes: hero cameras at distance 0.74 aimed at y 0.37 (head in frame); the bell is five blended capsules (a flared bell, not a bead stack); a low
three-quarter camera. Same pose T2, same light. Prediction: frame 50 to 75 ms; head and stole and hem all visible in every hero tile; the low camera
tile (h05) is the most imposing because the bill points at the camera; masks the same as r08 (3.17, 3.31, 4.41).

### r09 outcome (view/r09.webp; frame times 52 to 90 ms, hero tiles 52 to 68; the low and back cameras are 86 and 90)
1. Head in frame in every hero tile: right. Head, red stole, slate openings, hem strips, weights, leg, cord and the flared bell all read in h00, h02 and
   h04 (the halo tile is the best picture of the set: the dark figure against a warm glow and a lit patch of water).
2. Frame times: 52 to 68 ms for the hero tiles (predicted 50 to 75), but the back view (86 ms) and the low camera (90 ms) were over: larger share of the
   frame is figure and post.
3. Masks: unchanged at 3.17, 3.31, 4.41. Caveat found while reading the tiles: the mask camera (distance 0.70, target 0.30) cuts the plume tips off at
   the top, so these ratios are a little low, not high.
4. The low camera does NOT make her imposing: with the field of view 38 degrees the figure is small; she needs the camera lower and closer.
Weak (final list): she reads as a cloaked figure with a bird's head, not a heron: the neck is a stiff white tube, the body a slab with scale rows that look like
armour at distance, the bill is a thick bone-yellow board, no throat fringe or hood, the snags are flat grey slabs, felt folds invisible at hero distance,
the eye is rarely facing the camera, and the post is a plain dark pedestal.
r09/h02, h04, h06, h08: the best four stills (q3 hero, halo, head close up, hem). r09/h00, h01, h03, h05, h07: kept. h09 to h11: masks, kept.

# SECOND PASS: rebuild from the silhouette (coordinator's brief after the owner's vote: walrus, otter, heron last)

What was wrong with r09, in the coordinator's order of weight, and my own reading of it:
1. No pose: a straight vertical tube, bill flat on the chest, no shoulders. 2. Cloak a smooth capsule shell with blocks, not cloth.
3. No face: a small ball, no eye under a hood. 4. Staging: figure a sixth of the frame, flat brown wall, a grey slab.
I agree with all four, and with one more of mine: r09's mask h:w of 3.2 was a straight pillar, so passing the 3:1 test said nothing about pose.

## r10: silhouette only (black on white, no light, no detail)

New module (the old one is kept as `heron_v5_before_rebuild.loft.bak`): `heron(pose, look, pitch, hunch, legs, mask)`. One number, hunch
(0 to 1.5), raises and widens the shoulders and pushes the head forward and down. Shapes (all capsules and spheres, derived L 1.0 to 1.05):
wedge of cloak as four bands laid along z (round in side view, wide in front) plus a back hump; a hood dome with a peak that droops back and
a collar; a three-plume crest in the head's heading frame; a folded-S neck (cubic: up and back over the shoulders, then forward and down); a flat
skull and a thin tall bill; twelve separate hem strips of different lengths (30 to 80 mm); thin legs (r 5.8 mm) and big feet (toes 52 mm).
Variants: A upright executioner (hunch 0, bill 60 deg, ONE leg, as in the brief), B deep hunch (hunch 1.4, bill 49 deg, two legs),
C head turned toward the camera (hunch 0.8, look 1.0), D mid hunch (hunch 0.8, bill 54 deg). Each from side, front, three quarter.
A CPU scan of this exact field (`sil2.py`) was done first to catch blunders; it showed the wedge, the crest, a gap between bill and chest in B and D,
and the strips and legs below the hem.
The mask must show (checked against the sheet):
 1. a wedge: widest at the shoulders (front width about 0.19 m at y 0.30), narrowing to about 0.12 m at the hem;
 2. the hood peak and the crest above the head: the highest point of the outline is the crest, at least 3 cm above the head;
 3. side and three quarter: the bill is a separate spike with white visible between it and the chest, in B and D clearly, in A and C narrower;
 4. below the hem: the strips with gaps between them at 200 px, then thin legs and the feet (one leg in A, two in B, C, D);
 5. in the side view the head is forward of the shoulder line (head centre x 0.045 in A, 0.095 in B, 0.085 in C and D; the front of the shoulder is at x 0.024).
Numbers: h:w from the masks, bill gap in pixels at 200 px. Prediction: front h:w 3.1 (B 2.9, A 3.5); side h:w 2.0 to 2.4 (the hunch and the hump make
it wide: that is the pose, not a defect); bill gap clearly visible in B and D (more than 15 px at 960), marginal in A (about 8 px). At 200 px the strips
read as a fringe, not as separate strips, since a strip is 14 mm and 200 px is about 5 mm per pixel (about 3 px wide, 1.5 px gaps).

### r10 outcome (view/r10.webp; masks bbox from maskinfo; frame times 27 to 48 ms cold; strip r10/masks_200.webp)
h:w side / front / three quarter: A 2.18 / 3.14 / 3.27; B 1.22 / 2.63 / 1.59; C 1.74 / 2.42 / 2.66; D 1.53 / 2.84 / 2.14 (predicted: front 3.1 (B 2.9, A 3.5), side 2.0 to 2.4).
Right: A front 3.14 and the side widths of B, C, D come out wider than 2.4 (1.2 to 1.7): the hunch is much deeper than I predicted, which is the
pose and which I want. Right: in B, C and D the bill is a separate spike with a wide white gap to the chest; in A it is parallel to and close to
the chest. Right: the head is forward of the shoulder line in B, C, D side views, the crest breaks the outline, the hood peak droops back.
WRONG, and the main finding: the cloak is a stack of beads. The four capsule bands separated by smin read in the front view as a snowman or
bowling pin (shoulder bulb, waist, belly bulb, hem bulb), not a wedge. "Widest at the shoulders" is true but the outline is lumpy. The hood dome
sits on the shoulders on a thin neck: a ball on a pin. Also wrong: the feet and the legs run off the bottom of the frame (my extent factor was 0.59 of
the distance; it is 0.50), so "thin legs and feet visible" cannot be judged; and the 12 hem strips merge with the two legs below the hem: no gaps
read, because the strips were as long as the legs were tall (hem at 0.088, strips to 0.08). At 200 px the A upright is a tall pawn: rejected.
B (deep hunch) and C (turned) have the best gesture: the hunched back, S neck and dagger bill read as a heron in the side view.
r10/m00..m02 A upright: rejected (a pawn; the beak lies on the chest). m03..m05 B deep hunch: kept (best side view). m06..m08 C turned: kept
(the face toward the camera). m09..m11 D mid: rejected (B and C bracket it).

## r11: cloth, face, staging on B and C (with the silhouette repaired in the same sheet)

Repairs to the silhouette (checked in two mask pairs on this sheet, a05, a06, a10, a11): the cloak wedge is two long edge capsules from the
shoulder tips to the hem corners with bands between them (a straight taper, not beads); a neck cowl blends the hood dome into the shoulders; the hem is
raised from 0.088 to 0.120 and the strips are 34 to 78 mm long, so about 4.5 cm of leg shows below the shortest strip... more exactly the legs show
from y 0.046 (the longest strip tip) down to the feet; the camera is 0.86 from the figure so the frame is 0.86 m high and the figure fills 65%.
Cloth: the cloak is a 7 mm hollow shell with vertical folds as geometry: two sums of sines (one across z for front and back, one across x for the
sides), amplitude 3 mm at the shoulders growing to 12 mm at the hem. Derived bound of the cloak kind: 3.35 (it was 1.0; limit 5). Albedo is dark
river-green-black lighter on fold ridges (same phase), fine grain, lighter and frayed toward the hem; rough 0.95 with a sheen nap.
Hood: a hollow dome opened toward the front so the face sits in its shadow, a drooping peak, a collar; hood 1 up (hood 0 thrown back is for r12).
Face: pale skull and throat plume (five strips), dark eye stripe, satin bone bill (rough 0.35), two small emissive amber eyes.
Staging: cold moon (sun colour 1.4, 1.8, 2.6 at 40 degrees behind-left, elevation 0.18, a dark cool Sky), a moon-glow sky; water that fades to the mist
colour with distance (so the horizon vanishes) and three tapered background posts at fog 0.5 to 0.9; post radius 0.044. No grey slab.
Prediction (before the sheet):
1. Masks (a05, a06, a10, a11): B front h:w about 3.0 with a smooth wedge outline (no waist); legs and feet in frame; strips visible as a fringe with
   2 to 4 gaps at 960 px, merged at 200 px.
2. The normal channel (a04_B_folds.normal.webp) shows 3 to 4 vertical ridges on the front panel and the sides, deeper near the hem. If it
   does not, the folds are not in the picture.
3. The amber eyes are found within a second at 600 px in a03 and a09 only as two warm points under the hood rim; the beak is a pale satin streak.
4. Frame time 40 to 75 ms (cloak L 3.35 means more steps than the figure of r09: expected about 1.5 times its cost).
5. The fog: the water at the horizon is the same colour as the sky, the far posts are faint shapes; the figure is the only high-contrast thing.
6. Weak, predicted: the head close-up is still a pale tube; no feather detail on the neck; the felt looks like a smooth dark cloth, not wool.

### r11 outcome (view/r11.webp; AOVs in r11/aNN_*.albedo.webp and .normal.webp; cold frame times 58 to 79 ms; strip r11/masks_200.webp)
Masks h:w: B side 1.32, front 2.67; C side 1.92, front 2.60 (predicted B front about 3.0).
1. Staging worked, and is the biggest improvement of the second pass: the figure is about 65% of the frame, the water fades into the mist so the horizon is gone,
   three posts rise out of the fog as faint slabs, the cold light is quiet and the figure is the only dark shape. The grey wall and the slab are gone.
2. Silhouette: B side is now a hunched bird with a dagger bill clear of the chest; the wedge is no longer a stack of beads. Legs and feet are in frame, thin, with big feet;
   the hem strips hang over them and the legs show between and below. At 200 px the strips merge into a fringe (predicted), the legs read as two thin lines.
   WRONG: the front outline is still a rectangular slab with a flat top (h:w 2.67, not 3.0): the taper from 0.056 to 0.044 half width is too small and the
   hem is a straight horizontal cut. It reads as a tablet or a cape on a coat hanger, not a hanging cloak.
3. Folds: the normal view (a04) shows the folds only as faint vertical banding: WRONG, they are close to invisible. Cause: the amplitude was measured from y 0.10 but the hem is at
   0.12, so it was about 6 mm at mid body and 11 mm at the hem. Not in the normal view means not in the picture, as the coordinator warned.
4. Eyes: found at once at 600 px in a03 and a09: one amber point, with the hood rim above it. RIGHT. Only one eye is visible per view (the other is round the skull).
5. Face problems found: the bill is four beads ("bamboo"); the hood peak droops back as a duck-bill-like lump that reads as a second beak; the S neck bulges out
   behind the hood as a pale blue slug; the throat plume reads as pale strings (acceptable). The crest reads as three antennae.
6. Frame time 58 to 79 ms cold; the cloak's derived L went to 3.35 as predicted; close-ups cost most.
7. Cloth: dark river-green-black, lighter at the hem; it looks like smooth rubber at this distance, no nap, since the grain is only in albedo.
r11/a00..a04 B: kept (a01 side and a03 face are the best of the sheet). a05, a06 masks B: kept. a07..a09 C: kept. a10, a11 masks C: kept.

## r12: finals and choices (one change per pair)

Fixes first (shared by every tile of r12; the pairs differ in one thing only):
- folds: amplitude 5 mm at the shoulders to 18 mm at the hem measured from the real hem (0.12), spatial frequencies 95 and 110 rad/m (periods 66 and 57 mm); the
  cloak's derived bound is 3.83 (limit 5; 4.6 with 21 mm, which I cut); the hem is a ragged line (8 mm sine), the strips start on it.
- wedge: hem half-width 0.038 (was 0.044) against shoulders 0.056 to 0.067, so the taper is stronger.
- bill: six capsules of falling radius blended (no beads); hood peak slimmer and longer, pointing up and back, tip 4.5 mm; crest plumes longer and curling; neck S pulled
  inside the hood (control points 0.022 and 0.012 behind, not 0.04); face and neck white (0.70).
Pairs: LIGHT (f00 moon, f01 moon_hard; face f06, f07); HOOD (f00 up, f02 back; face f06, f08); POSE (f00 C turned, f03 B deep hunch). Views of C: q3, side, front, face;
views of B: q3, side, front, face. The sheet runs with the normal channel so the folds can be checked.
Prediction (before the sheet):
1. In f00's normal channel the front panel shows 3 to 4 vertical ridges and the sides 2 to 3, clearly deeper in the lower third. If the normal view stays flat, the folds fail again
   and the fault is the lobe-less shading, not the geometry.
2. Masks are not on this sheet; the outline in f04 (side) and f05 (front) shows a tapered wedge (hem about 70% of shoulder width) with a ragged lower edge and visible gaps between strips.
3. Of the lights, moon_hard has the stronger pale rim on the hood and bill and a darker front; I expect it to be more dramatic and to read better in the face close-up: the amber eye
   is the brightest thing in the frame. The soft moon keeps more detail in the cloth.
4. Hood back (f02, f08): the head is exposed, white face, dark cap and the eye stripe read; she loses the shadow under the hood so the amber eye is less striking. I expect the hood-up
   versions to be preferred for the face and the hood-back version to be a more readable silhouette.
5. Frame time 55 to 90 ms cold (cloak L 3.83); to be profiled warmed in the next job.

### r12 outcome (view/r12.webp, normal channel beside each tile; cold frame times 64 to 96 ms)
Frame times cold: f00 77, f01 86, f02 80, f03 79, f04 75, f05 72, f06 83, f07 83, f08 96 (hood back, face), f09 75, f10 64, f11 87 ms. Over my 55 to 90 prediction only at f08.
1. FOLDS FAILED AGAIN, in the normal view too: the cloak is smooth in the normal channel (r12/f00..f11 `.normal.webp`). I did not predict that, and the cause is not the
   geometry: a CPU scan of the cloak field (`cloak_d`, `loft check` as a point probe) gives an outer surface that ripples by about 14 mm peak to peak with a period of about 66 mm
   (x = 36, 22, 36 mm at z = -0.020, +0.008, +0.036 at y 0.14; 31, 17, 32 mm at y 0.24). So the folds are in the field and not in the picture. My hypothesis, untested (no sheet left): with a derived
   bound of 3.83 the march takes steps of d/3.83 and runs out of steps or stops at its hit tolerance on a surface with folds of this slope, so the picture is the envelope of the ripples.
   The r09 figure (bound 1.0) did show 4 mm tatters. The honest conclusion: folds that the marcher cannot resolve are not worth their bound; the next try would lower the slope (a few
   deeper, wider folds: amplitude times frequency under 0.5) so the bound stays near 2, and read the normal view first.
2. Pairs. LIGHT: moon (f00, f06) versus moon_hard (f01, f07): the hard moon is only slightly darker on the figure and the water becomes a flat grey slab with a visible horizon line
   (f01 shows a hard edge where the water meets the sky: the fog does not hide it when the sky is darker than the mist). I expected a stronger rim; there is almost none, because
   the sun is behind the hood and the cloak is black. The soft moon (f00) is the better picture. HOOD: up (f00, f06) versus back (f02, f08): back exposes a white head with a dark cap
   and an eye stripe, as predicted, but the thrown-back hood becomes a lump behind the head; the amber eye is less striking than under the hood, as predicted. POSE: B (f03) versus C (f00):
   B is the stronger gesture (a real heron's hunch, dagger bill clear of the chest); C turns its face to the camera and reads as a bird in a sack.
3. Wedge: in f05 (front) the outline now tapers visibly and the hem is ragged; in f04 and f03 the strips hang over legs and big feet. It is still a plain smooth cloak, much closer to a
   Victorian mourning cape than the reference's tattered one. No highlight above 0.8 over 30 px on the figure (a few eye and fog pixels exceed it: 113 to 291 pixels over the whole frame, the sky).
4. Faces: the amber eye is found at once (a warm point under the hood) in f06, f07 and f11. The bill is still a ribbed rope (six capsules of falling radius leave bumps); the hood peak still reads as
   a duck's bill; the crest as three antennae; the throat plume as pale strings. These were named in r11 and my r12 fixes did not remove them.
r12/f00 kept (hero: C three quarter, moon); f03 kept (B, the best pose); f06, f11 kept (faces); f04, f05, f09, f10 kept (views); f01, f07 rejected (hard moon: no rim, hard horizon);
f02, f08 kept as the hood choice (a clear alternative, not the better one).

## Warmed profiles (one GPU job, 120 frames, 960x720, Apple M4 Metal; `profile.sh`; numbers in out/meta/boss/heron/profile/summary.txt)
Prediction (written before the job): cold frames 64 to 96 ms overstate; warmed medians 55 to 70 ms; the visibility (march) pass is over 90% of the frame because the cloak's derived bound is 3.83.
Result: f00 C three quarter: median 62.1 ms, p95 66.8 (min 48.1, max 69.7), visibility 59.0 ms = 95% of the frame, shade 1.7 ms, CONTENDED (the harness's control probe flagged another job on the GPU);
f03 B three quarter: median 58.2, p95 67.3, visibility 55.6 ms = 96%, not contended; f06 C face close-up: median 69.0, p95 74.0, visibility 65.0 ms = 94%, not contended.
Right on the range, right on the visibility share. The shadow pass reads 0.0 ms in every row (the shadow map is static and cached; it appeared as a constant cost in the cold sheet frames of r06).
None is under 60 ms at p95; the close-up is the slowest, as in every earlier round. The lever, as r07 showed, is the cloak's bound.
