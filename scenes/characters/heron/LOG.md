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
