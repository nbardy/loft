# Sly Marrow: build log

Every round is `rounds/rNN/` (scenes plus the module copy it was rendered with). Pictures and programs of every
round are copied by the sheet tool to `~/git/loft/out/meta/boss/otter/rNN/`, and each render is a line of
`~/git/loft/out/meta/boss/otter/trail.jsonl`. Nothing is overwritten or deleted.

Working method: the geometry in `otter.loft` has a numpy mirror (`preview.py`, orthographic depth, no GPU) that I
used to fix proportions before queuing the GPU. It is a theory check, not a render; it does not replace a sheet.

## Inherited and mine

Inherited: the base otter skull (five blended ellipsoids with cheeks, whisker pads, nose lobe) from
`start/otter.loft`; smooth-min blending; the sheet/trail tooling. Mine: the pose as joint points computed once in
a build function, so each part kind only translates and the Lipschitz bound stays small; one kind per material
group (Head, Torso, Coat, Belt, Tail, Bit, Log) so each marches only its own box; a belt that follows the coat
surface instead of being placed; a head stretched 1.3 taller and 0.8 shorter than the swimming-otter skull so it
works upright.

## r01: blockout, four skeletons, clay

Prediction (written before the render):
- All 12 scenes render; none fails check or exceeds the 400 ms frame cap.
- Frame time: base otter under 40 ms; the figure tiles 25 to 70 ms (the Head kind's derived Lipschitz bound is
  7.4, the largest of the kinds, so it marches slowest). Any tile over 60 ms is marked slow.
- At 200 px: pin_side reads as an upright animal with a head clearly bigger than its chest, a thick low tail and a
  pole. stage has the strongest S (tail tip higher than the hips, head ahead of the chest). chunk is the most
  compact outline and the least sly.
- Faults I expect to see: (a) hood and head fuse into one lump in profile; (b) the head reads as a rodent, not an
  otter, because the muzzle is short and clay has no cream muzzle; (c) the belt reads as a hoop; (d) the V opening
  of the coat is not readable at 200 px.

### r01 result (12 tiles rendered, 42 min in the GPU queue)
Frame times: base otter 38 ms; figures 77 to 105 ms (chunk 105, pin 78, prowl 79 to 92, stage 77 to 83).
What the sheet showed, worst first:
- The head was torn: the nose lobe and tip floated free of the muzzle, a cheek/ear piece hung beside the skull,
  and in the front view the head looked pitched back with nostrils up. Cause (read from `loft show --plan`): the
  trace marches with step 1/L and gives up after 24 + 4x42 = 192 steps, then the pixel is DISCARDED. The Head's
  derived Lipschitz bound was 7.4. The map q / [hd*hl, hd*ky, hd] costs the Frobenius norm of the scale (about 1.8)
  and the turn costs sqrt(3), on top of the skull's 2.6, so grazing rays ran out of steps and the muzzle vanished.
  Prediction "hood and head fuse in profile" was wrong: the worse fault was holes. Prediction "frame time 25-70"
  was wrong too: 77-105 ms, and the head's L explains the cost (the cost of marching with 3x smaller steps).
- The tail reads as a second leg (thick root dropping from the hip, short, bent). The belt reads as a hoop.
  The V of the coat reads as a turtle belly. The raft fills the lower third. Silhouette: pin and stage read as a
  teddy-like upright animal with a stick; stage has the strongest S; chunk is the most compact; prowl has the
  best "sly bow" line, but its gaff hides the arm.
- Predictions held: all 12 rendered; stage has the strongest S; chunk least sly.

r01/a_base: kept as the trail's root, rejected as a character (a head in water).
r01/pin_*: kept (upright reference, front view reads as a pear with a big head).
r01/stage_*: kept, carried forward as the main skeleton (strongest S, tail up, head tilt).
r01/chunk_*: rejected, because compact and not sly, and the slowest tile (105 ms).
r01/prowl_*: rejected as the main pose (the gaff hides the arm) but kept in mind for the bow of defeat.

## r02: head forms with the march bound fixed; face, eyes, whiskers in clay
Fix in this round: skull stretch baked into the ellipsoid constants (mkforms.py generates forms.loft), the `stop`
and `chin` blends dropped (the `stop` carve alone doubled L), coat opening widened, tail thinner and longer, belt
thinner. Head L 7.4 (r01) to 3.5 (form 0), 4.8 (form 1).
Prediction (before the render):
- No lump floats free in any of the 12 tiles; the muzzle, nose and cheeks are one piece in side and 3/4 views.
- Frame times 45 to 70 ms (the Head's march cost roughly halves; Torso 3.7 and Coat 3.3 remain).
- Form 1 (round) is the most otter-like at 200 px but least sly; form 2 (heavy brows) is the slyest and reads
  toadlike; form 0 reads as a rodent from the side. Eyes show a catchlight in the face close-ups; whiskers show.
- Faults I expect: the tail still reads heavy; the coat opening still reads as a belly pocket; the whiskers alias.
