# whiskers: log

r01 prediction. Probe for how motion enters a kind. (a) p_static: control, three rods at y 0.06, 0.10, 0.14, each in two
segments. (b) p_time: the displacement is a function of `time` inside visible/trace; I expect either a bound error
or, if it builds, rods clipped to their rest boxes (cut off where the 3 cm shift leaves the rest box). (c) p_law: a law
writes a column and the kind adds it; I expect the engine re-derives the box from the column each frame, so the rods
appear whole, 3 cm up from control (the three rods at y 0.09, 0.13, 0.17), frame time equal to control.

r01 result. Sheet frame 0 of p_law equals p_static: a law does not tick in a one-frame clip, and the engine says law
writes must be scalar f32. p_time (time inside a shape) fails E212 (no finite bound). With a box intersected in
trace it passes (p_time_box, rendered in r02). Frame time of the probe: static 7.5 ms, law 12.3 ms (law kind carries
an extra column read). Consequences: (1) motion is a closed form of `time` inside `visible`, with `trace` a cheap
sphere bound (a time-dependent trace takes 40 s to bound, a sphere 5 s); (2) a still at any t is one frame, so
sheet tiles can show the motion by adding a time offset t0 column. r01/p_law: rejected (does nothing at frame 0).
r01/p_static: kept as control. r01/p_time: rejected (E212), fixed in r02/p_time_box.

r02 prediction. Muzzle with 384 quills (1536 segments). (1) rest: no tile reads as a brush: lengths run 18 to 80 mm,
longest at the sides, hanging in a droop, tip radius below a fifth of root, pale highlights near the tips; warm back
light from the left gives a rim and an amber glow on the quills facing away from the camera. Frame time 15 to 40 ms
cold (1536 boxes of about 2 to 5 cm). (2) snort at 0.33 s: head 2.2 cm up and 1.2 cm back; long quills lag by about
2 cm, short ones stay close to the pad. (3) settle at 0.60 s: long quills visibly bent against the short ones.
(4) p_time_box: three rods 3 cm above the control, whole, not clipped by their rest boxes. Failure case: if boxes
follow only the rest columns the moving quills will be cut off at their rest segment bounds.

r02 result (sheet 0 of the GPU queue took 50 min: a cleanup job held every slot). p_time_box: rods whole and 3 cm above
the control (31 px up on the sheet), so time-driven shapes bound by a box in trace work. rest: 381 ms cold (limit 400);
snort and settle exceeded the 400 ms cap and failed, so no motion frame yet. Picture, wrong things first: the quills
are far too thin and too long (up to 80 mm at 0.3 to 0.9 mm), pale cream and almost one colour, so they read as cat hair
or grass and not as walrus bristles; the pad reads as a bulb with a dog's nose on top, its lobes hidden under the
fall of quills; one hot white patch on the left whiskers; a lattice of pore dots is visible at the cleft (good). Right:
nobody would call this a brush of straws; quills taper, curve, fan out and break up against the backdrop, the long
ones are soft, and their shadow falls thin on the floor. Cause of 381 ms: each segment's bound sphere had radius
0.15 L + 0.35 L bend + 0.04 (head slack), so about 10 cm boxes, 1536 of them over one patch of screen. Also found:
the frequency formula was in the wrong units (r/L^2 in metres is 0.14 to 1, I divided by 160), so every quill was
clamped at 3.5 Hz in r02. r02/rest: rejected (too thin and slow). r02/snort, r02/settle: failed (over 400 ms), refixed
in r03. r02/p_time_box: kept as the proof.

r03 prediction. Changes: quills 22 to 65 mm long, 0.6 to 1.3 mm root radius, deeper amber with more spread in colour, a
puffier pad with two nostril slits instead of the nose blob, frequency in the right units (longest 4 Hz, shortest
about 10), a per-row `mv` flag so a still scene bounds a segment by 0.15 L + 3 mm (about 1.3 cm) and only a scene with
motion pays for the swing. Predicted cold frame times: rest 20 to 50 ms (bounds 4 times smaller in each direction,
about 15 times less area); snort 120 to 300 ms (bounds still 3 to 4 cm); looped (one row, one loop over 310 quills,
same picture as snort) 20 to 80 ms if the loop of about 300 capsule tests per pixel costs 100 flops each, more if
Loft does not hoist the hash work. Pair: a measurement scene, no prediction. Ball: ball_a 3.6k strands at rest 60 to
150 ms, ball_b 7k strands about twice that. Picture predictions: whiskers read as thick bristles, no more than 3 of
8 rows of the pad hidden, roots at the pad darker than tips, at least one clear row of pale tips.

r03 result (sheet waited 1 h 9 min for the GPU). Cold frame times: rest 166 ms, snort 381 ms, looped 136 ms, pair 6 ms, ball_a
(3.6k strands) 109 ms, ball_b (7.2k) 185 ms. Warmed profile of r03/snort (120 frames, 960x720, contended): median 602 ms,
p95 689 ms; passes Vis 317 ms, Shadow 281 ms, Shade 3 ms. So the shadow map (2048, whiskers as casters) costs as much as
primary visibility, and the sheet's cold single frame understated the cost. Predictions: rest 20 to 50 ms missed (166:
the tight bound did not buy 15 times); snort 120 to 300 ms missed (381 cold, 602 warm); looped 20 to 80 ms missed
(136, but 2.8 times faster than the rows at the same picture); ball_a 60 to 150 ok (109); ball_b about twice ok (185).
Picture, wrong things first. Muzzle: the quills now read as thick tapered bristles, but too stiff and straight, nearly
white (porcupine quills, not amber walrus whiskers), the pad is a smooth potato with two dots on top, the lattice rows are
almost invisible, the highlight on the left bundle is a blown patch. Right: not a brush; tapered, varied lengths, soft
silhouette. Ball: wrong: the undercoat is a high-contrast leopard print (the d_dry texture at full strength: the fur lane
had already found this and muted it), and the strands are sparse dark brooms with white sun glints, so no fluff and no
soft edge; right: clumps are readable as clumps, they lean along the flow, tips thin out. r03/rest: kept as the baseline
(structure), rejected as a look. r03/snort: rejected (381 ms, 600 ms warmed). r03/looped: kept as a result (the single-kind
loop builds in Loft, renders the same quills at 0.36 of the rows' cold time). r03/ball_a, ball_b: rejected as looks, kept
as the cost baseline. r03/pair: kept as the measurement scene (6 ms).

r04 prediction (written at submission, before the sheet runs). Muzzle only, on the r03 structure with a new look:
215 to 240 quills, 22 to 58 mm, deeper amber (0.60, 0.38, 0.15) with a bigger spread and a few dark ones, twice the
curl, directions jittered, a weaker sun glint, a smaller head behind the pad. Expect: the bundle no longer reads as
white porcupine quills (most tips between amber and straw, none above 0.8 display luma in a patch over 30 px); the
quills curve and cross, no bundle looks combed straight; the pad still reads as a smooth bulb, with its lattice dots
faintly visible. Material variants (rest pose, same geometry): m_flip (pale highlight toward the root) changes the
colour of the rim highlight only, small; m_sat makes the lit sides warmer and the shaded sides less grey; m_depth darkens
the lower half more than r03 (roots nearly black); m_core makes each quill darker on its axis and lighter at its edges, a
visible change only on the thickest quills (over 8 px). Channels: m_flow shows smooth colour along each quill (axis
mapped to RGB), m_clump shows one colour per quill. Cold frame times: rest 120 to 170 ms (same row count as r03 minus a
fifth), snort 250 to 380 ms, looped 80 to 140 ms, snort_s1k (1024 shadow map) at least 100 ms less than snort.
