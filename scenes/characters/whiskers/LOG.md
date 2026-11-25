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
