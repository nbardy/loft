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

### r02 result (12 tiles, 56 to 81 ms)
Frame times 56 to 81 ms (r01: 77 to 105): the march-bound fix cut roughly 20 ms, so Head L (7.4 to 3.5) was a real part
of the cost; the rest is the screen area of the traced kinds. Heads are no longer torn: the muzzle, nose and cheeks are
one piece in every view. Still wrong:
- The ears still float: the base skull put them at z = 0.079, outside the cranium, which narrows to z = 0.04 at that x. The
  base render never showed ears so nobody saw it. (The lumps the lead saw in r01 were ears, plus holes.) Fixed after the
  render by moving each ear onto the cranium surface (centre (-0.045, 0.012, +-0.066)); r03 shows it.
- With nod 0.3 the head looks up about 50 degrees; the muzzle is a long slab. Fixed: nod 0.10, muzzle shortened by 0.78
  (form 0), baked into the radii and centres like the other scales.
- The tail still reads as a second leg (same thickness, short, bent). Fixed: longer (to x = -0.47), thinner, tip curling up
  off the raft.
- Predictions: "no lump floats" was wrong (ears). "45 to 70 ms" was nearly right (56 to 81). "form 1 is the most otter-like at
  200 px, form 2 the slyest and toadlike, form 0 a rodent" held: form 1 reads cutest, form 2 grumpy, form 0 a flat rodent
  in clay. "whiskers alias" held (they read as grey bars).
r02/pin0_*: kept (the front view is a pear with the head on top).
r02/stage0_*: kept, main skeleton and head form (the flat skull the owner's votes liked; shorter muzzle next).
r02/stage1_*: kept as the alternative head (round and soft), not carried to the final unless the expression sheet needs it.
r02/stage2_*: rejected, because the heavy brows read as grumpy and the head is the slowest (4.7 L).

## r03: expression sheet, first beauty, cost diagnosis
New in the module since r02 (all checked, none rendered yet): the face as 11 named numbers (brow height and tilt, lid
closure, mouth-corner lift, jaw, cheek puff, ears) plus gaze, one preset table (mkface.py) with six expressions, and
`face_of(mood)` mapping a stdlib Mood to the expression index; materials as channels (mat.loft); belt things, toggles,
mast, lantern, lashings, water; dry-strand head fur and wet-strand tail fur (fur.loft, not rendered until r05).
Prediction (before the render):
- Ears attach in every tile; no part floats; head reads as an otter's from the 3/4 view.
- The six expressions: told apart at 200 px are laugh (open mouth, squeezed lids), threat (low inner-down brows, open jaw,
  chin down), defeat (head dropped, lids shut). Smirk, mock surprise and the sly look are the weak ones: surprise vs laugh
  differ mostly by the lids (wide vs squeezed), the sly look needs the turned head more than the gaze. The cheek bulge for
  the smirk is subtle.
- Beauty: oilskin reads matte tar-brown with the lighter patches and the mustard shoulder patch (small); fur reads flat
  chocolate with no fibre structure (that is r05); rope belt shows its twist; water is dark with rings; the lantern glows.
- Frame time: beauty 55 to 90 ms. Cost attribution from the four diagnostic tiles: the raft logs (Log + Water only) are the
  biggest single piece (about 20 to 30 ms, because they cover the screen), Head+Eye+Bit alone 25 to 35 ms, removing Coat
  and Belt saves 15 to 25 ms, and the cheap flat channel material (mode 5) saves under 15% (so shading is not the bulk).

### r03 result (12 tiles; GPU wait 20 min)
Frame times: beauty 64 to 70 ms; expression tiles 73 to 82; cost tiles: Log + Water only 7.6 ms, Head + Eye + Bit only 42.4 ms,
no Coat/Belt 69.9 (beauty_side 69.7), flat channel material 67.5. So the head is the cost: about 35 of the 70 ms, for a kind
that covers a few percent of the screen; the raft is nothing; removing Coat+Belt changes nothing; the lobe stack is not the
bulk. Next: test the shadow pass (the Head's SDF is the most expensive field, and the shadow map marches it too).
What the sheet showed:
- Ears now sit on the head (round bumps like a mouse's, low and apart) and the tail reads as a tail (long, curling up). Fixed.
- The expression sheet FAILED as a test: at 35 degrees the gaff pole crosses the face in every tile, so the six faces cannot be
  told apart. My predictions about which pairs would be confused cannot be scored. Camera moved to 80 degrees in r04.
- Beauty: the value study ("clay by own tone": nose, mouth, eyes read dark) works. The beauty light is wrong: the low sun's reflection
  floods the water with a bright road at q3 (overexposed), the sky band is too pale, and the figure is near black with no readable
  face or coat. The lantern glow is white. The channel sheet idea works: mode 5 (material mask) already shows fur brown, oilskin
  blue, rope yellow, wood green, eye magenta, skin pink.
- Predictions: "ears attach" held. "Expressions told apart" unscorable. "Beauty: patches visible, mustard small" wrong: everything is
  black. "Frame time 55 to 90" held (64 to 70). "Logs are the biggest piece" WRONG (7.6 ms). "Head alone 25 to 35" close (42).
  "Coat and Belt save 15 to 25 ms" WRONG (0). "Flat material saves under 15%" held (3.6%).
r03/expr*: rejected (camera), kept as the trail of the first expression attempt.
r03/beauty_*: kept as the first channel-material beauty; light wrong, fixed in r04.
r03/diag_*: kept, they located the cost.

## r04: expressions again, light fixed, shadow-cost test
Changes: expression camera at 80 degrees; kicker 0.55 to 1.5, sky fill up, background sky down, water roughness 0.92 and no coat (no sun
road), lantern emission down, eyes 0.0105 (were 0.0086), mustard patch radius 0.036. (A branch cannot early-out a trace: the engine
rejects point-dependent branches, E701, so the head cannot skip its details when far.)
Prediction (before the render):
- The six expressions are told apart at 200 px without labels in at least four pairs: laugh and threat (open mouth, but one
  with high rounded brows and squeezed lids, the other with low inner-down brows), defeat (head down, lids shut), smirk (one
  corner up). Mock surprise (wide eyes, brows up, small O mouth) is told from laugh by the lids; the sly look needs the turned head.
- Beauty: figure readable (face, mustard patch, cream chest in the V, rope belt), water dark without a bright road, the sky dim.
- Cost: the shadow pass is a large share of the head's cost: no shadow pass saves 20 to 30 ms; a 256 map saves 10 to 20; casting
  only Torso, Tail and Log saves 15 to 25. Head-only without shadows costs 5 to 15 ms.

### r04 result (12 tiles, 44 to 90 ms)
Cost: full figure 72 to 79 ms, no shadow pass 68.1, shadow 256 66.4, only Torso/Tail/Log casting 70.5, Head+Eye+Bit with no shadow pass
44.3. So the shadow pass is NOT the cost (5 to 10%), and my prediction (20 to 30 ms saved) was wrong. The Head + whiskers is about 44 of the
70 ms. From the generated WGSL: every traced kind marches with step 1/L, 24 + 4x42 steps, then 9 more field evaluations per shaded pixel
for the normal and the occlusion; the engine forbids a point-dependent branch in a trace (E701), so no early-out. The head's field has about 30
primitives and L 4 to 5, so it is the dearest field per pixel. Not yet separated: Head vs whiskers (r05 diag tiles).
What the sheet showed:
- The expression tiles are readable as a FACE problem, not an expression problem: from the front the base skull is a hippo's: a slab
  of muzzle 0.19 m wide under a flat brow, the eyes hidden behind the cheeks. I confirmed it with the numpy mirror (facepreview.py) before
  spending a round: no eye is visible from the front at all. The six expressions cannot be told apart because the face has no eyes.
  New head form 4 (mkforms.py, preview checked): a round cranium raised above the same muzzle, cheeks narrower, eyes forward on the face at
  (0.070, 0.046, +-0.050), mouse ears on top; the lower face (nose, mouth, jaw) is the base skull so the owner-liked muzzle stays.
- Beauty: still near black; the water is a warm brown wash (broad specular of the warm sun at a grazing angle: Fresnel is ~1 at 10 degrees); the
  gaff crosses the face in side and 3/4 views; the mustard patch is not visible from this side. Fixes: a spec scale in the layered lobe (water 0.3),
  albedos x1.4 to 1.6, the gaff now leans back over his shoulder (base (0.07, 0, 0.098), lean -0.30) so it clears the face.
- Predictions: "expressions told apart in four pairs" WRONG (no eyes). "figure readable, water dark without a road, sky dim": water road gone
  but brown; figure not readable. "shadow cost 20 to 30" WRONG.
r04/expr*: rejected (hippo face, no eyes), kept as the evidence.
r04/beauty_*: rejected (too dark, brown water, pole across face).
r04/cost_*: kept (they ruled the shadow pass out).

## r05: channel sheet, voted fur, cost split
Run with SHEET_AOVS=albedo,normal. The channel sheet is ch0 (beauty) and ch1..ch6 (base colour, roughness, normal detail, wetness, material mask,
fuzz) of one pose and camera; the renderer's own albedo and normal views sit beside each tile. Fur: fur1 dry strands over the head (fur.loft from
the round-4 library with the round-2 dry recipe: 35000 per m2, wet 0), fur2 adds wet strands along the tail (14500 per m2, wet 0.35 to 0.85);
fur2_q3 is the whole figure. Diag: Head+Eye alone, Bit alone.
Prediction (before the render):
- Channel sheet: ch1 shows cream muzzle and chest, mustard on the right shoulder, patched coat, two-tone rope; ch2 is mid grey (0.72 to 0.74) on fur,
  darker on nose, with the coat at 0.62, rope and bark light; ch3 is flat grey with fine speckle on fur and diagonal stripes on the rope, folds on
  the coat; ch4 is dark almost everywhere with white at the paws, the tail tip, the lower legs and the lantern frame is dark; ch5 is the palette
  (fur brown, skin pink, oilskin blue, rope yellow, wood green); ch6 is bright on fur, dark on skin, metal, wood. The renderer's albedo view matches ch1;
  its normal view lacks the tilt (as the coordinator said).
- Beauty: face readable at last: eyes at 600 px, cream muzzle, whiskers; the coat's mustard patch is not visible in this view (right shoulder faces away),
  to be settled in the last round with the camera on his right.
- Fur: head strands give the head a soft broken outline (no more clean sphere) and cost 10 to 25 ms; tail strands add 5 to 15 ms; the whole figure stays
  under 110 ms. Build time stays under the 20 s cap (the check took 5 s wall).
- Diag: Head + Eye only 25 to 35 ms (so the whiskers and the rest are the other 10 to 15); Bit only under 10 ms.

### r05 result (12 tiles + albedo and normal views; 2 to 165 ms)
Frame times: channel tiles 74 to 90 ms; fur2_q3 (full figure with head and tail strands) 91.9; face close-ups with strands 154 and 165 ms
(many strands in the frame); Head + Eye alone 47.0 ms; Bit alone 2.0 ms. So the whiskers and props are free and the Head alone is
the whole cost (47 of ~75 ms) for a kind covering a few thousand pixels in that tile: the cost is not its pixels. Probable cause: the
kind's derived box or the per-kind march setup; r07 has two tiles that vary the head's declared column ranges to test it. Not solved.
What the sheet showed:
- The voted fur works. fur1_face and fur2_face show a furred otter head: soft broken outline, combed strands, cream muzzle with whiskers, eyes with a
  catchlight, one-sided mouth line; fur2_q3 shows the whole figure readable for the first time: otter with a furred head, wet strands on the tail,
  gaff leaning back clear of the face, belt lures, lantern, dark water. This is the first picture that reads as a character.
- Faults, worst first: the face is GRUMPY, not amused (inner brows down, big dark brow pads); the coat is a glossy black blob with one big highlight
  (plastic: the wax coat lobe is too strong) and has no folds, hood or patches visible; the water is brown; the mustard patch is not visible (it was
  placed below the coat surface); frame time 92 ms for the figure and over 150 ms with strands close up.
- Channel sheet: all six channels render as designed. Base colour is dark because the flat film shows linear albedo through sRGB (honest: the albedos are
  0.05 to 0.15). Roughness reads mid-grey on fur (0.74) and coat. Normal detail is swamped by the water ripple: the water tilt is large; the figure's
  detail is too faint to read at this size (a fault of the sheet: the next sheet should scale the tilt per surface). Wetness is white on paws, tail tip,
  lower legs and nose, black elsewhere, as predicted. Mask palette is clean: fur brown, oilskin blue, rope yellow, wood green, skin pink, eyes magenta.
  Fuzz: white on head and chest fur, dark on coat, metal and wood. The renderer's albedo view matches ch1; its normal view shows only the geometry
  normals (no tilt), as the coordinator said.
- Predictions: channel sheet as predicted (normal detail excepted); "beauty readable": yes at q3; "mustard patch not visible": true but for the wrong
  reason (a bug); "fur adds 10 to 25 ms (head), 5 to 15 (tail)": close for the figure (92 ms vs ~75) and far off close up (154 to 165); "Head + Eye
  25 to 35 ms": wrong, 47; "Bit under 10": 2.
r05/ch*: kept (the channel sheet). r05/fur1_face, fur2_*: kept, the fur approach is carried to the end. r05/diag_*: kept.

## r06: expression sheet and the merged otter
Changes: smirk preset amused (brows up, inner ends up, right corner high, left slightly up, lids 0.25/0.05), brow pads smaller (0.018, 0.0085, 0.013),
oilskin roughness 0.75 and wax 0.04 to 0.20 with a 0.7 specular scale (no more plastic blob), geometric folds in the coat (0.0022 sin) beside the
tilt, water specular 0.06, less orange in the sky, the mustard patch moved up onto the coat's shoulder (it was 2 cm under the surface).
Tiles: six expressions, head and shoulders, one camera at 80 degrees, with dry head strands and a front key; then the merged otter in smirk (q3, side,
front, face close-up) and the 200 px silhouette masks (side, front).
Prediction (before the render):
- The six faces are told apart at 200 px without labels: laugh (mouth wide open, lids squeezed, ears up), threat (low brows, inner ends down, jaw open,
  ears flat), defeat (head down, lids shut, brows inner-up), mock surprise (round open mouth, brows high, eyes wide), the sly look (head turned away,
  eyes toward the camera, one corner up) and the smirk (shut mouth, one-sided). Hardest pair: surprise vs laugh; weakest: the smirk, whose cue is one cheek.
- The coat reads as matte oilskin with folds and a mustard patch on the right shoulder in the q3 and side views; the hood collar is visible.
- The silhouette masks read as an upright otter with a hooked pole, a curling tail and a hooded head at 200 px (pole and tail are the signature).
- Frame time: figure tiles 85 to 100 ms; expression tiles with strands 110 to 170 ms (marked slow).

### r06 result (12 tiles; 82 to 181 ms)
Frame times: figure tiles 82 to 94 ms (side 82.3, front 86.4, q3 94.0), masks 87 to 88, expression tiles 105 to 173 (sly look 172.5: strands
plus a turned head), face close-up 181. All above the 60 ms target; marked slow.
- The merged otter reads: furred otter head with a cream muzzle, whiskers and eyes, a mustard patch on the coat's right shoulder (visible in the close-up and
  q3), cream chest in the V, rope belt with lures, hooked gaff leaning back clear of the face, curling wet-stranded tail, raft, lantern, dark water.
  The side silhouette at 200 px is an upright otter with a hooked pole, a curling tail and a hooded head: it is this character. The front silhouette is
  weaker: the pole runs through the head and the foreshortened logs make a big triangle.
- The expression sheet still fails at sheet size: the face is 1/8 of the tile; the heads read as one fuzzy brown face; only the defeat (head dropped,
  lids shut) and the sly look (head turned) are told apart; laugh, surprise, threat and smirk look alike because the jaw barely opens (the jaw travel was
  0.022 m x 0.8 scale) and the brow shifts are small. Fixed in r07: camera at 0.40 m, jaw travel 0.034, brow travel 0.013 (+ tilt 0.010), cavity follows.
- The coat is no longer a black glossy blob but a smooth brown mass; folds do not show at this size; the arms spread like muffin wings in the front view
  (elbows out). Arms shortened (0.078 per bone) and the elbow poles made milder.
- Predictions: "six faces told apart at 200 px" WRONG (the face was too small and the jaw too shy). "Coat matte with folds and a mustard patch": the patch
  yes, folds no (too faint), matte mostly. "Silhouette masks read as upright otter with hooked pole, curling tail, hooded head": side yes, front partly.
  "Frame time 85 to 100 / 110 to 170": held.
r06/expr*: rejected (too small), kept as the trail. r06/hero_*: kept. r06/mask_*: kept.

## r07: expression sheet v2, merged otter v2, what the head costs
Prediction (before the render):
- The six expressions are told apart at 200 px without labels in at least five pairs now that the head fills half the tile and the jaw opens 3.4 cm:
  laugh (wide open mouth, squeezed lids, brows up), mock surprise (open O, brows high, lids wide), threat (open jaw, inner-down brows, ears back, chin down),
  defeat (head down, lids shut), sly (head turned, lids half), smirk (shut, one cheek). Laugh vs surprise remain the closest pair (lids are the cue).
- Cost diag, the head alone with the identical column values: wide ranges (the real kind) 45 to 50 ms, narrow ranges the same (the derived L and the box do not
  depend on the declared ranges: both give L 5.196 in `loft check`), a simple skull (L 3.46) about 55 to 70% of that. So the cost follows the field's
  complexity and L, not the declared ranges.
- hero_q3 stays 85 to 100 ms; the arms look like arms.

### r07 result (11 tiles; frame times 13 to 164 ms)
- The expression sheet now works. Told apart at sheet size without labels: laugh (mouth open, red interior, brows up), threat (brows low and inner-down,
  chin down, glowering), defeat (head dropped, lids shut), sly (head turned away, lids half, mouth corner up). Smirk and mock surprise look alike (surprise's
  jaw barely opened and the head did not tilt back); fixed for r08: jaw 1.0, head back 0.18, gaze up 0.2.
- Cost: Head alone, real kind 51.3 ms, same geometry with narrow declared ranges 53.2 ms, simple skull (cranium, cheek, muzzle) 13.4 ms. Declared ranges do not
  matter (derived L 5.196 either way, as `loft check` says); the cost is the number of face pieces (brows x4, lids x2, corners x2, jaw, mouth, ears x3, nose
  parts) which cost about 38 ms in a tile where the head covers a small area. That means each primitive costs about 1.5 ms whatever the pixel coverage, which
  points at the per-pixel evaluation of the whole field over the kind's box rather than over the visible head. Not fixed; a cheaper face (fewer pieces, or
  expression applied as a blend between two baked skulls) is the way, listed under engine gaps.
- hero_q3 84.0 ms, hero_back 87.5; expression tiles 148 to 164 ms (strands plus the full face field).
- Predictions: "told apart in five pairs": four told apart plus defeat (so 4 to 5 of 6): mostly held, the surprise/smirk pair is the miss as predicted for
  laugh/surprise (the other pair). "Narrow ranges the same": held (53.2 vs 51.3). "Simple skull 55 to 70% of that": WRONG, 26%.
r07/expr0..5: kept (the expression sheet). r07/diag_*: kept. r07/hero_*: kept.

## r08: the final merge
The chosen pose (stage skeleton, gaff leaning back), the acting face in its default smirk, costume and gaff, channel materials, the voted fur (dry head, wet tail),
raft on dark water, low back light; then the same otter in two more expressions (sly look, bow of defeat), one in the threat from `face_of(mood_ferocious())`, and
three 200 px silhouette masks.
Prediction (before the render): every tile reads as the same character; the three expressions are told apart at 200 px (sly: head turned away; bow: head
down and chest forward; threat: low brows, open jaw); the silhouette masks read as an upright otter with a hooked pole and a curled tail from the side
and q3, less so from the front (the pole runs through the head); frame times 80 to 100 ms for figure tiles. The mustard patch is the one accent colour.

### r08 result (10 tiles with albedo and normal views; 80 to 155 ms)
Frame times: hero_front 80.2, expr4 82.4, mask_q3 84.5, mask_front 86.6, mask_side 89.4, expr5 91.6, hero_q3 98.2, mood 117.0, hero_side 133.7, hero_face 155.2.
- Every tile is the same character. hero_face is the best picture of the project: a furred otter head with a cream muzzle, whiskers, an eye with a catchlight, a
  one-sided smirk line, and the mustard shoulder patch. The side and q3 silhouettes read at 200 px as an upright otter with a hooked pole, a hooded head and a
  curled tail; the front silhouette is weaker (the pole runs through the head, the raft is a wide triangle).
- Faults left: the full-figure tiles are dark (the low warm key from behind leaves the front of the coat and fur nearly black at this exposure: faces and the
  mustard patch read only where the kicker reaches them); the coat is a smooth mass (folds too faint); every figure tile is over the 60 ms target (80 to 155 ms);
  the head's expression pieces cost about 38 ms each frame whatever the head's size on screen; the surprise/smirk pair is still close; whiskers are grey bars
  at this distance.
- Predictions: "same character in every tile": held. "Three expressions told apart at 200 px": the sly look (head turned) and the bow (head down) are told
  apart from the smirk in q3; the threat tile (mood) is not obviously a threat at full-figure size. "Frame times 80 to 100": held for most tiles (hero_side 134 and
  hero_face 155 are higher because strands fill the frame).
r08/hero_face, hero_q3, hero_side, mask_side: kept as the final stills.

# Second pass (r09 on): the owner's fixes, in order: light, face details, coat, real timings

## r09: light
Why: the full-figure tiles of r08 are nearly black (low warm key from behind lights only edges; the fill is 0.5 x 1.5 from the view side and the sky
dome is dim; albedos 0.05 to 0.15). Keep the back light (owner-voted) and fan out the fill: six lighting functions (mklights.py): a camera-side
fill x3 cool; b bright overcast sky x2.4; c fixed front-right neutral fill; d warm lantern-side fill; e strong rim sun with moderate fill; f warm dusk
sky and a warm kicker. Each on hero q3 and side (12 tiles).
Prediction (before the render): the camera-side fill (a) makes the coat, belt and paws readable but flattens the back-light mood; the overcast sky (b)
gives the most even exposure but loses the rim; the fixed front-right fill (c) models the face best at q3 and keeps a rim; the lantern fill (d) is the
most atmospheric (warm cheek and coat on his left, a cool back) but lights the figure unevenly (the near side stays dark); the strong rim (e) alone
fails (front still dark); the warm dusk sky (f) reads warm brown overall, brown water. I expect c or a plus c to win; the mustard patch to read in
a, c and f at 600 px and the eye in c. Frame times unchanged (about 85 to 135 ms; the light function adds 1 sample, a negligible cost).

### r09 result (12 tiles; cold frames 87 to 130 ms)
Every variant is readable now (r08 was near black); the low back sun is kept in all of them. The mustard patch is found at once in every tile and the eye in all
but e. Ranking at 600 px: c (fixed front-right neutral fill) is the most even and models the face and the chest V best; d (warm lantern-side fill) is the most
atmospheric: warm brown fur and coat, orange glow, a cool back, and the lantern lights the figure from its own side (this is the one that looks like a scene,
not a test); f (warm dusk sky and kicker) is warm and flat; a (camera-side fill x3) reads but is flat and cold; b (overcast sky) lifts the water and sky as much
as the figure; e (strong rim) keeps the front dark: rejected, as predicted. Predictions: "c or a plus c wins" held (c, and d as the mood pick); "d lights
unevenly" wrong at q3 (it is the best); "e alone fails" held; "f reads warm brown overall" held. Frame times are unchanged by the light (87 to 130 ms cold, e and
f the slowest because more of the frame is bright).
Carried forward: light g = c's neutral front-right fill plus d's warm lantern-side fill (mklights.py), for r11 and the final.
r09/li_c_*, li_d_*: kept; li_a, li_b, li_e, li_f: rejected (flat, cold, dark front, warm flat).

## r10: face details
Brows: forms 5 and 6 replace the four fat brow pads by a ridge the fur covers: two broad pads sunk into the skull (x 0.064 instead of 0.080, radii 0.026 x
0.014 x 0.021) and blended with k 0.022 (form 6: low wide ridge, k 0.030). Nose: one satin pad (colour 0.040, roughness 0.58, wet 0.10, no gloss) with two
shallow wide pits (centre 0.164, radii 0.0062 x 0.0040 x 0.0052, blend 0.004; form 6 a little larger) and the pit colour matte black. Smirk and mock surprise
pushed apart: smirk asymmetric (left brow down 0.10, right brow up 0.65, lids 0.45 and 0.10, right corner 1.0 and left 0.0, head tilted 0.18 and turned 0.10, mouth
closed); surprise symmetric (brows 1.1, lids open, jaw 1.0, head back 0.22, ears 1.0, gaze up 0.25). The numpy mirror shows form 4 horns, form 5 a smooth
ridge, form 6 a low visor that partly covers the eyes.
Tiles: forms 4, 5, 6 x (smirk face close-up, smirk front, surprise front) and form 6 in laugh, threat and sly look, all with dry head strands.
Prediction (before the render): form 5 is the best of the three: the ridge reads as bone under fur with the eye clear under it; form 6 hides too much of the
eye (a visor) and gives a sullen look; form 4 keeps the horns. The satin nose pad with two shallow pits reads as one nose, not two eyes, in forms 5 and 6.
Smirk and surprise are told apart in the front tiles at 200 px: the smirk by the lopsided mouth and one brow, the surprise by the open round mouth and wide
eyes. Frame times 120 to 190 ms (strands, close-up).

Note on r10: the GPU queue was 47 jobs long, so face details and coat are in ONE round of 12 scenes (6 face, 6 coat), with SHEET_AOVS=albedo,normal. The face tiles
are forms 4, 5, 6 x (smirk front, mock surprise front); the laugh/threat/sly tiles of the first r10 plan were dropped (those expressions were already seen in r07).

Coat (new in this round): `coat` 0 smooth (r08), 1 mild folds (fk 0.6), 2 bold folds (fk 1.2), 3 bold plus a rolled hem and a rolled front edge (ek 1). Folds are
geometry: the coat gathers above and below the belt and pinches at it (cosine bumps 0.0045 and -0.004 m), diagonal drape across the back (0.0042 m, 46 per m),
and creases across each elbow (0.0045 m, 120 per m, within 6 cm of the elbow). The hem bead (r 0.0055) and the front-edge bead (r 0.0048) are tubes that follow the coat
surface along the hem line and the rim of the opening (the belt trick), worn lighter in the material. An `exp` falloff made the bound infinite (E212) and a narrow
smoothstep made L 12; cosine bumps of width 0.028 give L 5.46 for the whole coat (r08's coat: 3.27). Cost: that is the price of the folds; each part adds: beads +0.4
(L 3.68), creases +1.1 (4.75), pucker and drape +0.7 (5.46).
Prediction (before the render): coat 2 and 3 read as heavy cloth: a visible cinch with gathered cloth above and below the belt, folds fanning from the belt on the back,
creases at the elbow; coat 3 also shows the hem as a rolled lighter edge and the front opening as a rolled lapel, so the coat reads as cloth over a body (coat 1 is
too faint, coat 0 is the smooth lump). The normal view (renderer's) shows the folds as colour bands; the albedo view shows the lighter hem and edge. Frame times:
coat 3 about 5 to 15% slower than coat 0 (L 5.46 vs 3.27; the visibility pass is the cost), face tiles 130 to 190 ms.

### r10 result (12 scenes with albedo and normal views; cold frames 79 to 200 ms)
Frame times: coat 0 about 70 (r08 hero_q3 numbers; same scene), coat1 89.5, coat2 91.7, coat3 q3 97.6, side 90.8, back 79.3; face tiles 150 to 155 (forms 4 and 5), form 6 182 to 200
(its larger blend makes the head costlier). So the folds cost about 20 to 30% cold (coat L 3.27 to 5.46) at q3; the final scenes are profiled in r12.
- FACE: form 5 is the one. The brow ridge reads as bone under fur (no horns), the eye sits clear under it; form 4 keeps the horn pads (rejected); form 6 is a low visor
  and the slowest (rejected). The nose is now one satin pad with two soft shallow pits: no more "second pair of eyes". Smirk and mock surprise are told apart at 200 px in
  all three forms: surprise has the round open mouth with a red inside and wide eyes with big catchlights; the smirk has the shut lopsided mouth and a lowered left brow (it reads a
  little cross: the left brow is eased up in r11). Predictions: "form 5 best, form 6 a visor hiding the eye, form 4 horns, nose reads as one" all held; "130 to 190 ms": held (150 to 200).
- COAT: the folds are there but too timid: they read as lumps (a bulge at the left shoulder, a pinch at the belt, a ripple at the elbow) and not as heavy cloth; the rolled hem
  and front edge are almost invisible (the hem hides in the fur below it, the edge in shade). Coat 3 side shows the best of it (gathered cloth above the belt, creased
  sleeve). Fix in r11: amplitudes about 1.8x with longer wavelengths (pucker 0.0085 and 0.0075 m, drape 0.0085 m at 30 per m, crease 0.0075 m at 62 per m), beads 0.0078 and 0.0066 m, and
  a lighter worn tan (1.5x the patch colour) on the hem and edge. L is 6.28 for coat 3 (was 5.46; r08 coat 3.27); the head at L 5.2 rendered without holes, 6.3 is a risk to watch.
  The channel views: the normal view shows the folds as colour bands (a bulge at the shoulder and the cinch); the albedo view shows no worn hem or edge (the wear sits under the strand
  fur or is too narrow): fixed by widening the band.
- LIGHT g (neutral front-right plus warm lantern-side fill) used in all coat tiles: warm brown figure, readable face, yellow patch found at once, lantern glow: kept.
- Predictions: "coat 2 and 3 read as heavy cloth with a visible cinch ... coat 3 shows a rolled hem and edge": WRONG for the edges and half wrong for the cloth (reads as lumps).
r10/f5_*: kept (carried), r10/f4_*, f6_*: rejected. r10/coat0..2: rejected, coat3_*: kept as the trail's first folds.

## r11: final candidates
Form 5 head, coat 3 with the bigger folds and visible worn hem and edge (and coat 2 beside it), light g, voted fur, raft on dark water; the smirk's left brow eased. 10 scenes with albedo and normal views:
hero q3 (coat 3), q3 (coat 2), side, front, back, face close-up, sly look, bow, and two silhouette masks.
Prediction (before the render): coat 3 reads as heavy cloth in the back and side views (a cinch with gathered cloth above and below, drape folds across the back, creases at the
elbow, a lighter rolled hem line and front edge); coat 2 is the same without the edges and reads a little plain; no holes in the march at L 6.3 (a silhouette tear at the shoulder would
show as a notch); frame times 85 to 110 ms (q3), face close-up 150 to 160; the sly look and the bow read at q3 as before; the mustard patch and the eye are found at once at 600 px.

### r11 result (10 scenes; cold frames 82 to 170 ms)
Frame times: hero_q3 96.0, coat 2 q3 92.5, side 86.0, front 109.5, back 88.7, face 170.1, sly 89.7, bow 96.1, masks 81.7 and 91.1. (Profiled warm numbers in r12's section.)
- FACE (kept, done): the form 5 smirk close-up is the best picture so far: an amused, slightly cunning otter, the brow ridge under fur, one clear eye with a catchlight,
  a satin nose with two matte pits, the cream muzzle, the mouth line curling up on his right, the mustard patch found at once. Smirk and mock surprise are told apart (r10).
- LIGHT g (kept, done): warm readable figure with the low back sun, the lantern glow and the yellow patch at once at 600 px.
- COAT (still weak): the folds are in the geometry: the renderer's normal view of hero_back shows the diagonal drape across the back, the gathers either side of the belt, the sleeve
  creases and the rolled hem as a bead along the bottom edge. In the beauty they do not read: the smooth warm diffuse and the front-heavy light give no relief, so the coat still looks
  like a smooth lump. The albedo view shows no valley darkening at all. Fix in r12: cavity shading in the material from the same fold function (valleys 55% darker, ridges lighter and
  waxier), plus a raking-light tile. The trace is unchanged (an attempt to apply the folds to the whole coat field gave L 13).
- Predictions: "coat 3 reads as heavy cloth in back and side": WRONG (geometry present, shading flat); "no holes at L 6.3": held; "frame times 85 to 110 / face 150 to 160": held (face 170).
r11/hero_face, hero_q3, hero_side, mask_side: kept. r11/hero_q3_coat2: rejected (coat 2 and 3 look the same in beauty).

## r12: coat shading
4 scenes with fold cavity shading: hero q3, back, side, and the back with the strong rim sun (light e) as a raking light.
Prediction (before the render): the valleys of the drape across the back, the belt gathers and the elbow creases read as dark creases with lighter ridges in all views; the raking-light tile
shows them best; the rolled hem line reads as a lighter band. No change to frame time (the material only: +/- 1 ms).

### Real timings (r11 scenes, 960x720, 120 frames, `loft profile` in one agent-build GPU slot; `contended: true` on every run: the GPU is shared)
| scene | median ms | p95 ms | Vis ms | Shade ms |
| hero_q3 (coat 3) | 76.4 | 79.2 | 73.73 | 2.35 |
| hero_q3 coat 2 | 76.3 | 79.9 | 73.66 | 2.36 |
| hero_side | 72.1 | 73.4 | 69.51 | 2.45 |
| hero_front | 78.1 | 80.5 | 75.47 | 2.41 |
| hero_face (strands) | 190.3 | 195.1 | 186.69 | 3.31 |
Per-pass medians (all scenes): cull 0.01 to 0.02, shadow 0.00 (no shadow pass in these scenes), classify 0.04 to 0.05, present 0.09 to 0.20. The cold single frames the sheet prints (96, 86, 110, 170)
were 15 to 30% above the warm median. The visibility pass is 96 to 98% of the frame, as the lead found for r08 (105.7 of 108 ms there; here 73.7 of 76.4). I did not profile r08's scene myself, so I cannot say what moved the total from 108 to 76 (different load on the shared GPU, or the form 5 head and the shorter-armed figure); the lead's profile and mine are not the same scene. What each fix cost (warm median, hero_q3): coat 2 vs coat 3 (the rolled hem and edge, L 6.28 vs ~6.0) 0.1 ms;
coat folds vs the r08 smooth coat: only cold frames exist for coat 0 (70 ms) against 90 to 98 for coats 1 to 3 in r10, so the folds cost roughly 20 ms cold, unmeasured warm; form 5 vs the r08 head: equal; light g: Shade only +0.1 ms (a 17-sample loop). Not made worse: the character
was not restructured; the cost of this pass is the engine's bounding-box tracing that an engine worker is fixing.

### r12 result (4 scenes with albedo and normal views; cold frames 67.6 to 107.4 ms)
Frame times cold: hero_q3 101.3, back 107.4, back with the strong rim sun 106.7, side 67.6 (cold single frames, unreliable; the warm profile is above and was measured on the r11 scenes: the
cavity shading is material-only).
- The cavity shading helps but does not finish the job. In the raking-light tile the belt gather above the belt, the pinch at it and the creased sleeve now read as folded cloth; at q3 and
  side the left shoulder and the sleeve show darker valleys; the drape across the back and the rolled hem line are still too faint to read from the beauty (they are clear in the renderer's
  normal view). The coat now reads as a padded jacket with a cinch, not yet as heavy cloth over a body.
- Predictions: "valleys read as dark creases in all views": half held (belt and elbow yes, back drape no); "raking light shows them best": held; "no frame-time change": held (hero_q3 101 vs 96 cold is noise;
  side 67.6 vs 86.0 cold).
r12/hero_back_rake, hero_q3, hero_side, hero_back: kept as the final coat state. The coat remains the weakest part.

Second pass summary: light (r09, chosen: g = c + d), face (r10, form 5, satin nose, pits, smirk/surprise apart), coat (r10, r11, r12: geometry folds, hem and edge beads, cavity shading), timings (profile of r11 scenes).

# Third pass: back to r08, add body fur (the owner's votes)

The owner's votes: r08/hero_q3 beat r12/hero_q3, r08/hero_face beat r11/hero_face, side tied. The second pass's package lost (fill light, brow ridge, smaller eye, brown
folded coat). r09 to r12 stay in the repo as parked rounds. The base is r08 exactly: `v8/` is a copy of rounds/r08's modules (otter, parts, forms, face, mat, fur) rebuilt by
`mkv8.py`, plus additions that are all OFF unless a scene asks (so a scene that does not ask is r08): body fur (marrow `fur: 3`, `furp`), `Head4N` (second pass's satin nose and
shallow pits), `CoatF` (second pass's belt pucker only), face presets 6 and 7 (second pass's smirk and open-mouth mock surprise). `gen8.py` writes the scenes: r08's text, light,
cameras and pose; the camera lines are identical to r08's (diffed). Sheets r13 to r15.

## r13: body fur on the r08 otter
What I copied (from ~/git/_wt/boss-whiskers/scenes/characters/whiskers/lib, branch loft/boss-whiskers): `fibre.loft` -> `v8/furfibre.loft` (the `fibre` lobe with the soft knee; the spring
functions ring, bend and quill_point dropped, the coat is a still); `coat.loft` -> `v8/bodyfur.loft` (the clump hashes, strand frame, and the `Patch` kind: ONE ROW PER CHART CELL, visible
loops over the cell's at most 5 clumps with a capsule reject and solves the strands of the clumps the ray could hit, material finds the nearest strand; the b_patch settings: 4500 clumps per m2,
5 to 20 strands per clump, strand root radius 0.33 mm, tips toned 1.15 against roots 0.4). Changed: no time, no body fall, no kicks; the chart is made of the otter's own primitives (cones
for thighs, shins, forearms and the tail; ellipsoid caps for the feet, the paws, the chest in the open coat and the throat) instead of the ball's field; the comb direction, tint and tip scale
are columns of each row (the ball had one fixed comb direction); Patch casts no shadow (its trace is a bound sphere: on the ball the Shadow pass was 27 ms for that). Not carried over: the Pelt
skin (the otter's own Torso/Tail fur material is the dark undercoat), the clip motion.
Where: legs below the hip, feet (upper cap), forearms below the cuffs and the paws, the cream chest and the throat, the tail. The coat, belt, hood and gaff stay unfurred. 672 rows.
Comb: head to tail and down the limbs: along each cone's axis (hip to knee to ankle, elbow to hand, tail root to tip), toward the toes on the feet, down and back on chest and throat.
Match to the head: clump length 12 mm (the b_patch coat is 20 mm; the head's strands are 8 mm: a compromise so the neck join does not show), tint = the r08 fur dye x 1.7 (chocolate on
limbs and tail, cream on chest and throat), chosen by calibrating the fibre lobe's diffuse (0.26 x ...) against the head strands' hair lobe (0.29 x tint x 1.5). Two tint variants (x1.2, x2.4)
are on the sheet so the colour can be judged against the head.
Scenes (11): q3, side, face close-up, closer body shot, each as r08 original and with body fur (the pair differs only in fur: fur 2 vs 3), the flow channel alone at q3, and the two tint variants at q3.
Prediction (before the render):
- The furred figure reads as a soft pelt on legs, forearms, tail and throat with a fuzzy outline; the cream throat and chest tufts show against the dark chocolate undercoat as pale tips.
- Wrong things I expect: (1) at figure distance (strand radius 0.33 mm is a third of a pixel) the fur is a fuzzy halo plus pale dashes at the tips, like the ball: spots or dashes on the legs
  at q3 and side; (2) the feet and paws are bald in patches: a cell there is 0.5 to 1 cm2, so floor(4500 x area + hash) gives 0 clumps in about 3 cells of 4 (I will raise density there in r15 if so);
  (3) the neck join: the head strands are shorter and darker than the body tufts; tint x1.7 may be too bright; (4) the tail now has two furs (the wet strands and the patch coat) and may look shaggy;
  (5) holes: a Patch row's bound sphere has radius 0.014 + 1.1 x 12 mm = 27 mm, more than the strand reach for a lying-down clump, so there should be no clipping; the thigh and shin rows
  near the hem may poke through the coat (the coat is a separate kind and wins on depth where it is in front).
- Flow channel: the legs and forearms read as one colour running down (blue-ish dark green for -y, as the axis y is negative: (0.5, 0.1..0.3, 0.5)), the tail a different colour running back, the
  throat cream rows a mixed colour; the colour changes smoothly along each limb, no seams at the cone joins.
- Frame time (cold): 672 rows against the ball's ~700: the ball's patch coat cost 84 ms warmed alone (Vis 54, Shadow 27); here no shadow, but the rows' 5.4 cm bound spheres overlap about 3x, the
  covered area is 6 to 8% of the frame (the ball filled about 15%); I expect the furred q3 about 40 to 70 ms above the r08 original in cold frames (r08 q3 cold was 98 ms in r08, so 140 to 170).

### Profile prediction (written before the profile job is queued)
Four scenes of r13, warmed, 120 frames, 960x720, one GPU slot: q3_r08, q3_fur, face_r08, face_fur. Reference points: the lead profiled r08 hero_q3 at 108 ms (Vis 105.7, Shade 2.6); I measured r11 hero_q3 (form 5, brow ridge,
bigger coat folds, light g) at 76.4 ms median on another load, so r08's own warm number is 76 to 108 and I will take the measured one. The ball's patch coat (the same method, ~700 rows, a 20 cm ball filling
about 15% of the frame) cost 84 ms warmed alone (Vis 54, Shadow 27, Shade ~3). Mine has 672 rows, no shadow caster, and covers about 6 to 8% of the frame at q3 (legs, feet, forearms, throat, tail); each row's
visible loop costs the same wherever it is hit, so Vis scales with covered pixels times the loop (5 clumps, up to 20 strands each, a capsule reject first): half the ball's coverage -> about 27 ms for the same
per-pixel loop, plus the overlap of the 5.4 cm bound spheres (about 3x) which the ball also had. So I predict: q3_fur median = q3_r08 + 30 to 60 ms (Vis share stays above 95%, Shade +0.3 ms), i.e. about 110 to 170
ms if r08 is 80 to 110. The face close-up: the frame is mostly head strands (~3000 rows); body fur adds only the throat and chest rows in view (maybe 100 rows): face_fur = face_r08 + 5 to 20 ms (~190 to 210 against ~190).
Contended: yes (the GPU is shared; the flag was true on every run so far).

### r13 result (11 scenes, cold frames 88 to 124 ms, no failures)
Pairs (cold ms, original -> furred): q3 91.4 -> 96.4, side 93.6 -> 88.6, face 164.1 -> 174.0, body 116.0 -> 123.9; flow 99.8; tint x1.2 105.5, tint x2.4 93.9. The r13 originals are pixel-identical to r08/hero_q3
and hero_side (checked by eye: same camera lines, same module), so the pairs differ only in the fur.
What is WRONG, worst first:
1. The body fur does not read as fur at figure distance: it reads as dashes and speckle. At q3 and side the legs, the thighs and the tail show a few pale or amber specks and broken dashes over a
   near-black body; the legs look bald, the tail a sparkle. Cause: the strand root radius is 0.33 mm, a third of a pixel at q3 (1 px is about 1.1 mm there), so each strand is hit or missed at random; the
   ball was shot from 0.6 m, this is 1.12 m. It is exactly the defect the coordinator warned about (spots and dashes). The flow channel shows the same: a handful of coloured dots, no field.
2. The feet and paws are bald (a cell there is a third of a clump; predicted).
3. The tips are brighter than the head's strands (tint x1.7, tips x1.15 over a darker root): pale orange specks on the tail.
4. Cost was NOT what I predicted: the furred frames are only 5 to 10 ms above the originals cold, because so few pixels are covered by anything bright enough to show (I predicted +40 to +70 ms).
What is right: the join at the neck does not show in the face close-up (cream throat tufts continue the head's strands); no holes, no seams at the cone joins, no fur through the coat; the closer body shot
shows real fuzz on the lower legs and forearms; the flow of strands on the legs is down, on the tail toward the tip (visible in the body and side shots).
Predictions: "reads as a soft pelt with a fuzzy outline" WRONG (specks); "feet and paws bald" held; "tail shaggy with two furs" held (speckled); "neck join" held (fine); "+40 to +70 ms" WRONG (+5 to +10).
r13/*: kept (the pairs); the fur settings rejected.

## r14: single changes from the second pass, each alone on r08; plus the dashes fix
The GPU queue is the bottleneck, so the dashes fix rides on this sheet instead of waiting for a separate r15: the (d) trio (fur tips pale, base, dark) and a closer body shot use the fix, so they double as its test.
Fix: strand root radius 0.8 mm (was 0.33), 7000 clumps per m2 (was 4500), feet and paws x3, tint x1.5 (was 1.7), clump length 14 mm (was 12); `vr.z` and `vr.w` carry the density and radius.
Scenes (12): (a) nose: r08 face and Head4N (satin pad, two shallow pits); (b) expressions: r08 smirk vs the sly smirk (preset 6), r08 mock surprise vs the open-mouth surprise (preset 7), face close-up;
(c) coat: r08 from behind vs CoatF (folds at the belt), from behind; (d) tips base 1.15, pale 1.5, dark 0.85 at q3, and the body shot with the fix. Same camera and light as the r08 partner in every pair.
Prediction (before the render):
- (a): the satin pad reads as one nose with two soft pits, and the pair is told apart by the nostrils: the r08 nostrils are two glossy black beads (a second pair of eyes), the new ones are matte dimples.
- (b): the sly smirk differs from r08's by a lowered left brow and a tilted head with one corner high; the open-mouth surprise differs from r08's mostly by brows 1.1 and the head back (r08's already had the jaw open), so this pair
  is the weakest difference on the sheet.
- (c): the belt folds show as a cloth gather above and below the rope in the back view of a near-black coat; on the r08 dark coat the relief is hard to see (low contrast): I expect the owner cannot tell without raking light.
- (d) fix: at q3 the legs and the tail now show a continuous fuzz with a soft edge instead of specks; the feet and paws are no longer bald; tips pale reads as frosted, tips dark as a closed pelt; the difference between the three is small at q3.
  The thicker strands cover more pixels: cold frame +10 to +30 ms over the originals (about 100 to 120 ms at q3).

### r14 result (12 scenes; cold frames 116 to 278 ms: the first scenes of a sheet pay for shader compilation, so a_nose_r08 274 vs a_nose_satin 175 is noise, not a cost)
The singles, each against its r08 partner:
- (a) the satin nose pad with two shallow pits: the pair is told apart at once. r08's nostrils are two glossy black beads (a second pair of eyes beside the real ones); the new nose is one matte-to-satin pad
  with two dark dimples. Prediction held.
- (b) expressions: the open-mouth surprise (preset 7) reads clearly (head back, mouth open with a red inside, bulging eyes with big catchlights), and differs from r08's surprise more than I predicted; the sly smirk
  (preset 6) vs r08's smirk: a lowered left brow and a tilted head; subtle. Prediction: surprise pair weakest: WRONG (it is the strongest, the smirk pair is the weakest).
- (c) coat folds at the belt: from behind the cloth gathers above the rope and pinches at it; on the r08 coat the relief is faint (seen from behind the coat is warm brown, not near-black); prediction (hard to see) held.
- (d) fur, with the dashes fix: at q3 the tail and feet now read as fur, no longer as specks; the thighs are still sparse; the pale, base and dark tips differ by little at q3 (as predicted); the body shot shows dense
  fuzz on the lower legs, feet, forearms and at the cuffs. Cold +50 ms at q3 (96 -> 150 ms), +140 ms on the body shot (124 -> 263 ms).
  STILL WRONG: the tufts are amber-orange against the head's dark brown (tail like a bottlebrush, orange burrs on the feet): the tint is too high and the lobe's saturated second highlight ('rich') pushes the hue orange;
  the thigh fur is still sparse. So a third sheet is needed for the colour.
Predictions: "(d) fix reads as continuous fuzz" mostly held (tail and feet yes, thighs no); "cold +10 to +30 ms" WRONG (+50 at q3).
r14/a_nose_satin, b_surprise_new, b_smirk_new, c_coat_belt: kept as the singles for the vote; the r08 partners: kept; d_tips_*: kept.

## r15: the colour fix (sheet 3)
Candidates, all with the r14 geometry fix (0.8 mm, 7000 per m2, feet and paws x3, 14 mm): F tint 1.0 and tips 1.0 (r14 was 1.5 and 1.15), V1 tint 0.7, V2 tint 1.0 with tips 0.7. Scenes: q3 and face of r08 (the profile partners), q3 F V1 V2, side F, body F, face F (the neck join).
Profile prediction (replaces the one above, written before queueing, using r14's cold numbers): the warm figure q3_r08 about 78 ms (my r11 measurement of a similar scene was 76; the lead's r08 number was 108),
q3_F about 120 to 140 (+45 to +65: r14's +50 cold at q3, the covered area grows with the thicker strands); the face close-up r08 about 165 to 190, face_F +10 to +40 (throat and chest rows are now thicker); Vis share above 95% in all; contended true.
Prediction for the sheet: F is the first body fur that matches the head: dark brown tufts with paler tips on the tail and legs, no orange; V1 reads as nearly no fur at q3 (too dark against the near-black body); V2 reads as a frosted pelt (pale roots) and
is the odd one out; the face close-up shows no seam at the throat; the feet and thighs are fuller than r13 but thighs remain the sparsest area.

### r15 result (8 scenes, cold 80 to 166 ms)
Cold: q3_r08 79.6 -> q3_F 108.5 (+29), V1 101.9, V2 96.1, side_F 87.8, face_r08 150.9 -> face_F 166.1 (+15).
Candidate F (tint 1.0, tips 1.0) looks the same as r14's tint 1.5 and tips 1.15: the tail and feet tufts are still amber-orange against the head's dark brown, so the tint was NOT what made them orange. The orange is the fibre lobe's
back-light glow (body x 0.7 x back x (0.2 + 0.5 thin)) and its saturated second highlight: the sun is behind the figure and warm (3.4, 2.1, 1.15), and tufts on the tail point toward it. V1 (darker tint) only loses fur; V2 (tips
0.7) gives the same orange. Prediction "F is the first body fur that matches the head, no orange": WRONG; "V1 almost no fur": held; "V2 frosted": wrong (same as F). The face close-up shows no seam at the throat (cream tufts continue the
head's strands), no holes, no fur through the coat, no bald feet any more; the thighs are the sparsest area. I stopped at three sheets as asked; the next fix is a glow scale in `fibre` (a lobe parameter, not a tint).

### Warm profiles (r15 scenes: 960x720, 120 frames, one GPU slot)
| scene | median ms | p95 ms | Vis ms (share) | Shade ms | contended |
| q3_r08 (r08 three-quarter as it was) | 67.9 | 73.2 | 66.07 (97.4%) | 1.64 | false |
| q3_F (the same with body fur) | 85.1 | 91.2 | 83.08 (97.6%) | 1.92 | true |
| face_r08 | 155.5 | 159.3 | 152.98 (98.4%) | 2.30 | true |
| face_F | 197.7 | 229.8 | 194.55 (98.4%) | 2.72 | true |
Other passes: cull 0.01, shadow 0.00, classify 0.04, present 0.14. The body fur's Patch rows cast no shadow.
Against the prediction (q3_r08 about 78, q3_F +45 to +65, face +10 to +40, Vis above 95%): q3_r08 was lower (67.9; it was the only uncontended run, so the others are slightly inflated), the body fur cost +17.2 ms at q3 (+25%),
about a third of my estimate (the covered area is small and the rows were cheap: 672 rows, no shadow), and +42 ms on the face close-up at the top of my range (contended, p95 229.8, noisy). Vis share held (97 to 98%). The cold sheet
frames overstated the fur cost at q3 (+29) and understated nothing. The strands radius fix (0.33 -> 0.8 mm) and the density rise (4500 -> 7000) are what cost the 17 ms; r13's thin fur would have cost about nothing and showed nothing.

## r16: the body fur is the head's fur (fourth pass, sheet 1 of at most 2)
Cause named by the coordinator and confirmed in the source: the body strands were lit by the whisker study's `fibre` lobe (back-light glow x 0.7 x body, a saturated second highlight, soft knee), the head's by `hair`
(tint x (0.29 wrap + end x 0.16 back-scatter), a glint only on a wet strand in the sun). Two lobes, two colours; and the strands stood 0.55 to 0.9 off the hide at 12 to 14 mm, so a tuft, not a pelt.
What changed (all in v8/bodyfur.loft, mat.loft, otter.loft; head, face, coat and the r08 look untouched):
- ONE lobe. `Patch.material` calls the head's `hair` lobe (fur.loft, now `pub lobe`) with the head's dye formula: dye x 1.48 x (0.5 + 1.07 v) per strand, then hair(that x (0.7 + 0.65 end), axis, wet 0, end = position along the strand). No `fibre`,
  no glow, no tint scale, no tip scale; furfibre.loft is no longer in the round's modules. Dyes are the head's own: Choc on legs, forearms and tail, Cream x 0.72 on chest and throat (what head_dye gives the jaw), a step darker (x 0.75) on feet and paws.
  The flow channel stays (mix_bsdf with emit_lobe on chan, as `surface` does for its modes).
- A flat pelt, not tufts. Strands lie along the comb flattened onto the hide and stand off it by atan(0.36 x (0.7 to 1.3)); the droop is gravity along the hide only (its inward part removed), so a strand on top of a limb cannot sink.
  Numerically (python replica of strand_ab over surface normals from up to down, 400 strands each): median 19.5 degrees off the hide, p10 13, p90 26, the same on every orientation. Clump length 10 mm x (0.75 to 1.25) x strand factor, so strands run 4 to 14 mm, mean 8.5 mm
  (head 5.6 to 7.8). 15000 clumps per m2 (r15: 7000) of 5 to 20 strands, feet and paws x2 at 0.7 length. Rows 1132 (r15: 672): tail 6 x 16 cells a segment so no cell needs more than the five clumps a row holds.
  Tail strands shorten from 10 mm at the root to 5 mm at the tip (taper 0.5, in four steps).
- The hide under the pelt is the fur's root colour, matte: Torso and Tail materials take `furred` (1 only when the body fur is on): albedo 0.68 x the old base (the strands' root tint 1.08 dye x a fur shadow of 0.63), rough 1, no fuzz, no wet coat, no specular.
  The r08 originals have furred 0 and are byte-for-byte r08 in the shading. The wet tail strands (tail_fur) are off when the pelt is on (one fur on the tail).
Projected strand width at the q3 camera (distance 1.12 m, fov 38 degrees, 720 rows: one pixel is 1.07 mm): root radius 0.7 mm x (0.8 to 1.2), diameter 1.4 mm = 1.3 px at the root; the radius tapers to 0.1 of itself, so the mean width over a
strand is 0.55 x 1.4 = 0.77 mm = 0.72 px, at three quarters of the length 0.45 mm = 0.42 px, the tip 0.14 mm = 0.13 px. Strands are sub-pixel over their outer half: the pelt will read as a grain with a direction, not as countable hairs; only the tail
silhouette and the tips against the water show single strands. (The head's are 0.34 mm radius, 0.64 px at the root, so the body is 2x coarser than the head, as r15's 0.8 mm was.) Surface covered by strand area: 15000 x 12.5 strands x 8.5 mm x 0.77 mm = 1.2,
so about 70% of the hide is under at least one strand and the rest is the dark matte root colour, which is the depth.
Sheet prediction (r16 sheet, 13 scenes, each beside its r08 original, same camera and light):
- Tail colour (the point of the pass): on the camera side of the tail (the sun is behind the figure) the strands are the head's dark brown with paler tips: linear colour about dye x 1.5 x 0.29 x wrap with wrap 0 to 0.25 there, so (0.003 to 0.01, 0.002 to 0.006, 0.001 to 0.004)
  plus the back-scatter end x 0.16 x dye x 1.5 on tips: the same R:G:B ratio as Choc (1 : 0.62 : 0.38), no extra red. Only strands on the lit silhouette edge are warm, as on the head's. No orange burrs.
- Thighs and feet: no bare hide visible at q3; the thighs, which were the sparsest area in r15, read as a continuous dark coat with a grain along the leg; the feet and paws a short dense dark fuzz.
- Chest and throat: cream strands lying down and back, the seam to the head's throat strands invisible in the face close-up.
- Tail: a bushy-tapering tail, strands lying along it, shorter toward the tip; no bottlebrush.
- The shaggy alternative (14 mm, lift 0.55): more visible strand ends and a rougher silhouette; at q3 I expect it to look scruffier and to lose the clean pelt; I expect the flat one to win.
- Flow channel: the comb colour follows the limbs and the tail (red-green tints change smoothly along each limb), no swirl at cell edges.
- Cold frame times: q3_fur about +25 to +40 ms over q3_r08 (r15 was +29 cold with 672 rows, 0.8 mm, 7000/m2; now 1132 rows, 2.1x the clumps, 0.7x the clump length).
Warm profile prediction (written before queueing; q3_r08, q3_fur, face_r08, face_fur; 960x720, 120 frames): r15 measured +17.2 ms at q3 (67.9 -> 85.1) and +42 ms on the face close-up (the throat and chest rows fill the frame there).
What the denser, shorter coat adds: per ray the cost is (clumps whose capsule the ray hits) x (about 12 round-cone tests). Clump density rises x2.14; the capsule radius falls from 0.5 x 14 + 6 = 13 mm to 0.5 x 10 + 6 = 11 mm, so the capture
cross-section falls to 0.7x; clumps hit per ray rises about x1.5. Per-row capsule loops rise from 2.3 to 4.3 clumps a row (x1.9) but a bound sphere is smaller (25 mm against 29 mm) so fewer rows overlap a ray (x0.8): the per-ray capsule cost x1.5 as well.
So the Patch cost scales about x1.5 to 1.6: q3_fur +27 ms over q3_r08 (range +20 to +38), i.e. about 95 ms against 68; face_fur +65 ms (range +45 to +90) against face_r08 (about 155, about 220 total). Vis share 97 to 98%. If the q3 added cost is more than +38, the capsule
test (not the strand tests) dominates and the answer is a tighter capsule; if less than +20, the fur is cheaper than the hand-counted tests suggest and density can rise.

### r16 result (13 scenes; cold ms: q3_r08 94.1 -> q3_fur 103.6 (+9.5), side 80.4 -> 100.2, face 159.3 -> 182.4, body 110.2 -> 144.6, tail 98.8 -> 122.4, q3_shag 106.1, body_shag 167.9)
DEFECT, so sheet 2 (r17). Three things, worst first:
1. The pelt is not a pelt: strands show only in flecks, and the middle of the tail and the thighs are bare, smooth hide. Cause found in the tail close-up (the flecks sit on the sides of the tail, the face-on middle is bare):
   the chart cells lie on bare cones, and the hide is a smooth-min blend of them (pelvis over thigh, tail joints, 0.02 to 0.05 blends): inside a blend the true surface stands up to 7 mm out of the chart, so a strand lying
   20 degrees off the chart (3 mm high) is buried under the hide. r13 to r15's 12 to 14 mm upright tufts poked out of the blends and that is why only the thighs looked sparse. The old fault, hidden by tall tufts.
2. The strands that do show are bright orange-brown flecks on a dark hide: the strand colour is the head's (hair lobe, Choc dye) but the hide under them was 0.68 of the old base, much darker than the strands, so each strand is a bright fleck.
   (The head has no such contrast: its hide is the lit undercoat texture at the same brightness as the strands.) And the clusters: strands sat in 7 mm discs of 5 to 20, 8 mm apart: clumps, not an even coat.
3. Colour: with the sun behind, the lit strands read orange; so the first orange/brown is the same hue as the head's Choc, but 2x brighter than the hide.
Prediction check: "no bare hide at q3" WRONG; "tail colour is the head's dark brown with pale tips, only the lit edge warm" PARTLY (the hue is Choc's, but bright flecks on the camera side too: wrong on brightness); cost: q3 +9.5 ms cold (predicted +25 to +40): LOW, because most strands were buried and invisible.
## r17: the pelt on the true hide (sheet 2 of 2)
Changes, all in v8 (hide.loft new): (1) the hide's signed distance is now two plain functions (hide.loft: `torso_d`, `tail_d`, the kinds' own `trace` bodies moved out, same Lipschitz 3.742 and 2.2335); the pelt's chart cells are projected
onto them at build time (two steps of x - n d(x) along the chart normal, clamped to 2 cm), so every root sits on the visible surface. (2) strands of a clump scatter over a 7 mm disc (was 3.5) so 15000 clumps per m2 cover evenly; splay and length factor use
the normalised radius; the coarse capsule radius is 0.4 lc + 9 mm (13 mm, as before) and the bound sphere 22 mm + 1.2 lc. (3) hide albedo 0.9 of the old base (was 0.68) so the hide between strands is about the strands' root colour.
Prediction (r17, same 8 views, partners are r16's r08 originals): the tail and thighs now carry a continuous short grain along the limb with no smooth bare patches; at q3 the thighs read as a dark fur coat with strand tips catching the sun at the rim; the tail
camera side is dark brown (hide about the strand root colour) with the lit edge warm; no orange flecks on a dark ground. Remaining risk: hue shifts orange-brown at the lit tail edge (same as the head's fringe). Cost: strands are now visible, so cold +25 to +40 ms at q3 as predicted for r16.
Strand width, count and the warm-profile prediction above stand unchanged (the profile is of r17's q3_fur and face_fur, not r16's: r16's fur was mostly buried).

### r17 result (8 scenes, cold: q3_fur 103.3, side 162.0, face 191.7, body 167.0, tail 132.1, shag q3 110.7 and body 160.3)
The prediction held: the tail and the lower legs, feet, forearms and paws now carry a continuous short pelt lying along the limb, tapering shorter toward the tail tip; no smooth bare patches on the tail; no orange flecks on a dark ground; the flow
channel runs smoothly along tail and limbs (random colour per strand only because each strand has its own jitter). The face close-up has no seam: the cream throat strands continue the head's strands. The shaggy alternative (14 mm, lift 0.55) is rougher
at the silhouette and I would not pick it: the flat one is cleaner.
What is still wrong (worst first):
1. Colour: where the sun reaches the tail and feet the pelt is rust-orange, the head is dark brown. Same lobe and same dye formula now, so this is coverage, not lobe: the head's strands cover about 8% of its hide (the rest is the dark undercoat texture),
   the pelt covers about 70%, so the strands' own warm colour fills the tail. A darker dye (x0.6) on the body would match the head's average, but that is a dye change I did not make against the instruction to use the head's formula.
2. Banding: the tail shows darker cross-stripes (tabby bands) at the chart cell rows: clumps per cell are floor(15000 x area + hash), so cell rows with 3 clumps against 4 read as stripes. A hash that spreads sites over the whole row instead of the cell would remove it.
3. Upper thighs and hips at q3 and the body shot are still bare, smooth, near-black (the coat and the pelvis blend cover the chart there: nothing to project onto above the coat hem); the pelt starts at the knee.
4. Strands are sub-pixel over their outer half (1.3 px root, 0.4 px at three quarters): at q3 distance the pelt reads as a grain; the face and tail close-ups show strands.
### Warm profiles (r17: 960x720, 120 frames, one GPU slot; q3_r08 and face_r08 are the r16 copies of the r08 originals)
| scene | median ms | p95 ms | Vis ms (share) | Shade ms | contended |
| q3_r08 | 64.2 | 70.2 | 62.43 (97.2%) | 1.64 | false |
| q3_fur (the pelt) | 93.9 | 101.3 | 91.79 (97.8%) | 1.93 | true |
| face_r08 | 145.2 | 150.6 | 142.80 (98.4%) | 2.12 | true |
| face_fur | 203.1 | 233.7 | 200.24 (98.6%) | 2.78 | false |
Against the prediction (q3 +27, range +20 to +38; face +65, range +45 to +90; Vis share 97 to 98%): q3 +29.7 ms (+46%), face +57.9 ms (+40%): both inside the range, q3 within 10% of the point estimate. The Vis pass carries it all. r15's coat cost +17 at q3 with
buried-half-the-time strands; the visible pelt costs +30. The counted model (clumps hit per ray x about 12 strand tests) held: no tighter capsule is needed.

## r18: the fifth pass, speed on the new engine (sheet 1 of 2)
Coordinator's measurement (moving camera, 960x720, quiet, p50 / p95 ms), old engine (main binary) vs the new one (`loft/integrate-1125`, copied to `_t/loft-new`): r16 q3_r08 62.7/70.1 -> 12.4/14.5; r17 q3_fur 84.2/90.7 -> 36.0/41.2;
r16 face_r08 138.9/153.4 -> 27.8/30.6; r17 face_fur 190.4/221.5 -> 67.5/75.0. The pelt is now +23.6 ms (q3) and +39.7 ms (face) p50, more than the rest of the character. My reading of why, from the engine notes (README "Authoring a fast character", FRESH.md "tile lists"):
- The new engine bins the rows of a kind whose `visible` is a stock capsule or round-cone call into 32x32 pixel screen tiles (a gather kernel; every pixel of a tile then tests exactly the rows that touch that tile) and limits a kind's lists to 64 MiB (rows x 690 tiles x 4 B at 960x720: 24 300 rows).
  `Patch` has neither: its `visible` is my own double loop (MAXC x MAXK), so every proxy fragment of every patch box pays for it and `material` repeats the loop. Rows: 1132, each box about 68 mm, so about 19 boxes cover a pixel on the pelt.
- A pelt as one `Fur` row per strand: 38 145 rows at r17's sites (41 468 with the pelvis), over the 24 300 limit, so the rows go in two kinds (`Fur`, `FurT`, the same body, split by a hash; neither casts in the shadow map).
What I will build: `Fur` rows planted at exactly r17's sites, lengths, leans and radii (the same functions: `strand_ro` and `strand_ve` are now plain functions that Patch's frame also calls). The only changes are quantised shapes (as the head's `plant` does, to keep the shapes few): pitch to 1/16 of the sine,
length to 2 mm, root radius to three steps (0.8, 1.0, 1.2 x), tip radius 0.08 x the nominal; 449 shapes against 38 145 rows.
Prediction of the cost before I measure (the model: a pixel in a pelt tile tests every row in its tile's list; cost = sum over pelt tiles of 1024 x rows per tile x cost of one round-cone test):
- rows per tile on the pelt: 187 000 strands per m2 x a footprint of the tile (34 mm at three-quarter) plus the strand length each side (50 x 50 mm = 2500 mm2) = 470 at normal incidence, 700 to 900 where the tail turns away. Patch's equivalent was about 19 boxes x (5 capsule tests + about 1.2 clumps x 12 strand tests) = 380 tests.
  So the tests per pixel are the same order, the test is cheaper (one solver, no loops, no material search), the lists are exact. I expect NO big gain at full density: S1 (r17's pelt as strands) +15 to +35 ms p50 at q3 (point +22), +25 to +55 at the face (point +38).
- The cost is linear in rows per tile, so it falls with the density: lite (4000 clumps/m2 = 50 000 strands per m2, 11 071 rows, 1.1 mm root radius) +6 to +12 at q3 (point +8), face +9 to +18; head-like (35 000 per m2, 7 748 rows, 0.9 mm) +3 to +8 (point +5), face +6 to +14.
- Target (q3 p95 with pelt <= 16.7 when the base is 14.5): the pelt may add 2.2 ms: no variant reaches it on the unchanged base. The head-like pelt at about +5 p50 leaves p95 near 20. The base must come down too (step 3 below) or the pelt must go to a few thousand rows.
Pixel difference r17 vs the strand rows at the same camera (lossless frames from `clip`): the shapes differ by quantisation (pitch up to 1.8 degrees = 0.25 mm at the tip, length by up to 1 mm, radius by up to 20%), so strand edges move by up to a pixel on 30 to 100 thousand pelt pixels:
I expect 1 to 4% of all pixels to differ, the largest channel difference 40 to 120 of 255 (at a strand edge against the hide), and none outside the pelt (head, coat, raft identical).
Defects fixed in `new` (not in s1): strands on a Kronecker sequence over each cell (the count in a cell is the density x area to within one strand, no 3-and-4 stripes), the pelvis below the coat's hem furred (a cap of the pelvis ellipsoid below the hem plane).
Prediction for the stills: the tail shows no cross-stripes in `tail_new`; the hips and upper thighs below the hem are furred in `body_new` and `q3_new`; the lite pelt is a thinner, coarser grain; the head-like pelt reads as the head does (sparse strands over streaked hide) and the tail looks sparse against the full pelt;
`dark` (r17's pelt with the dye x 0.6) reads as dark brown with the lit edge slightly warm, closer to the head's.
