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
