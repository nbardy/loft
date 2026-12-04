# Monolith motion study

## 2026-12-04 06:30 UTC · One continuous take

Wave 1's walk feedback (5.5/10) credits the still silhouettes and reports violent elbow snaps. Its upper-arm pole can approach the chord, and a hard maximum reach drives the triangle altitude to zero. The acting feedback (6/10) credits the timing and open silhouette but reports stiff movement. Its opening holds both hands stationary.

**Hypothesis.** Carry the last bend plane through collinearity, softly round both reach boundaries, and cap the per-tick chord displacement of each unit bone. At 96 Hz and 8 rad/s even a discontinuous command cannot turn either link more than 4.78° per tick or 19.10° per delivery frame. The change in hinge position relative to the socket is bounded by upper length times the angular step. Root motion is separately authored and measured. Only valid unit bind frames and positive bone lengths enter this recurrence.

Walk on four latched pins with asymmetric diagonal timing. Integrate horizontal COM/velocity with DCM feedback, use predicted capture at liftoff and keep landings in world coordinates. Drive chest compression with discrete contact impulses. Wind the torso against the loaded fist, lead with the head, hold the mouth open through recoil, alternate three rib strikes, then throw the hands out on different upward arcs. Follow the same 96 Hz spring state through all five beats.

**Alternatives.** A smooth radial clamp alone leaves the pole singularity. A filtered time curve alone cannot identify a landing or carry its momentum into a later pose. Reuse the Wave 1 Vis64 projected-part engine, 65 bind slabs and sculpted head. Bake the fixed score into a GPU table for repeatable seeks. Read the actual joint columns back through a lossless audit pass. Expect submillimetre pin drift on ordinary walk holds, and report excursions explicitly. Inspect the 24 fps film, chart joint angles at both rates, and inspect the 12-panel plate. Budget one serial bake for 769 samples, followed by 68 parallel part transforms per sampled frame.

**Observed before implementation.** The existing static checkout contains the approved lava material changes. The previous acting branch contains the desired renderer and articulable face. Port only its relevant changes so the static hero keeps its current material.

## 2026-12-04 06:33 UTC · Bind the planner to the original preview

The 65 rows have different left and right forearm lengths. Measure each chain from its own bind joints. Keep wrist and ankle attachments upright on contact, with a rest-height adjustment for their lowest stone. Use the prior acting renderer's traced proxies, face cut and shadow path. The motion pass will publish one shared pose history for those passes and the instrument. A host-side duplicate solver could drift from the image, so decode the GPU words directly.

**First check.** The warmed checker rejected a reserved WGSL variable name and the missing native declaration for Loft's record return. Added the two-line SoftLimb ABI include used by the scene and documented it beside the solver recipe. The full preview now lowers through nine modules. The main hero and all three library sources also pass the warmed checker.
