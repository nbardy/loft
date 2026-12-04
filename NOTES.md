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

## 2026-12-04 06:43 UTC · Inspect the loaded silhouette and physical clearance

**Observed.** The GPU readback covered 769 ticks including 8.000 s. All eight links and the discontinuous test target stayed within 4.775°/tick. Worst ordinary pin drift was 1.26 mm at the right knuckle. Both hind legs held within 0.001 mm. COM travelled 2.04 m, chest compression spanned 0.166 m, and the last wrist span was 5.24 m. The first plate shows a low diagonal approach, direct gaze before the turn finishes, an unmistakable mouth opening, alternating impacts and asymmetric raised hands. At native size the belly looks close to the ground, the open chin nearly detaches, and the far hand blends into the platform. The dais fracture line cuts through the contact area.

**Direction.** Measure the floor against all 65 posed stones. Transform the bind block planes by the same rigid rotations as the renderer and bracket the minimum Y using enclosing polytope vertices and interior SDF witnesses. Locate any actual intersection before adjusting hip or chest height. Keep the planted tips and bend cap. Allow the head to look forward a few degrees farther during the roar and preserve more stone at the jaw corners. A globally higher COM would shorten every extension reserve. A camera-only change could conceal an intersection.

**Geometry result and adjustment.** The interior witness belongs to the projecting left knee cap (row 34), 10.0 cm inside the dais at 1.677 s. The belly clears it. The packed knee plate rides below a nearly vertical thigh at that instant. Seat both knee plates 0.15 m up their own thigh toward the socket. The two knuckle residual peaks both lie 16–17 mm inside the soft reach shoulder. Hang the shoulder girdle 35 mm lower through the pivot plant. Place each upright sole at the actual dais top of −2 mm and tighten the support-plane bound there. Keep the DCM trajectory and angular rate limit.

## 2026-12-04 06:45 UTC · Delivery capture

With the 0.15 m patella correction applied to the first history, the conservative lower bound for every body stone is above the old floor. The new bake also lowers the upright contact targets to the actual dais. Capture both movies from the revised source. Use a modest optical push as the gaze locks and pull back for the wide palm silhouette. The second camera gives the walk a more lateral view of the loaded arms. Rescore the new GPU history before judging the movies.

## 2026-12-04 06:47 UTC · Strike depth at the scored ticks

The front view conceals strike depth. Transforming inner hand-surface witnesses into the middle rib and sternum fields found intersections of 0.22–0.24 m on the original score. A depth sweep puts near contact 0.25–0.26 m farther toward camera. Move the strike destination outward on the chest-local Z axis. Keep the spring, wind-up, lateral sweep, impact ticks and recoil. Predict fingertip/rib overlap of centimetres or less at the apex. A frontal wrist-to-sternum distance alone would miss this.

**Delivery readback.** Worst planted drift is now 0.00058 mm and the conservative rounded-block floor margin is +0.090 mm. All 192 acting frames and 58 lateral walk frames decoded. The vertex witnesses reach the two left strikes. The right-hand closest vertex witness has +5 mm field value, leaving its contact unresolved by that sparse sample. Test edge and face witnesses on the same rendered poses, since the curled hand can meet a rib between two rounded corners.

## 2026-12-04 06:52 UTC · Confirm both fists at their scheduled impacts

The expanded surface samples put the nearest right-hand witness at +3.02 mm one tick after its cue. Both left contacts also arrive one tick after their cues. Advance the surface contact through target depth: move the left destination back 6 mm and the right back 11 mm. The measured field sensitivity is about 0.9 m/m, predicting a negative witness at each impulse tick and less than 1 cm at the deepest sampled witness. Preserve the existing clips until the revised checks complete.
