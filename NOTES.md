# Gorilla stride and performance

## 2026-12-05 16:40 KST · Reference and movement prediction

Read the v3 specification at rollout base 25f1aa22 and started the study branch there. The supplied checkout initially pointed to the previous arm-vault study. Inspected both four-by-three reference sheets, the spectral comparison and a 3 Hz decode of the 25.025 s slow-motion clip. The hand stays on the floor while the shoulder passes from behind to ahead of it. The opposite hand curls under the wrist, overtakes the face and lands. The rear legs advance independently. The top line barely oscillates relative to the length of an arm. The existing rig pairs its fists within 32 ms and its previous audit measured ~44 cm of shoulder rise.

**Direction.** At 96 Hz schedule RH, RF, LH, LF on ticks 0, 24, 48, 72 of a one-second cycle. At 1.70 m/s a knuckle spans about one metre of torso travel during 60% stance. A ~2.2 m arm crossing a half-metre horizontal offset gains about 6 cm of shoulder height. Drive the hips 4.08 m in 2.4 s, then brake into the turn. Measure world-space terminal stones as well as joint pins, actual hip-to-shoulder pitch and actual solved elbow angles. Reserve evaluation of the anatomical match for the rendered profile. Predict <1 mm plant drift and zero angular jumps above the inherited 8 rad/s limit.

**Alternatives.** Slowing the old bounding cycle preserves paired catches. A tracking camera would also conceal how far the animal moves. Use two complete passes of the same walk, a fixed profile and a fixed three-quarter, over a world-space metre grid. Keep the skull entirely in frame during the close-up. Gate head heat through the acting score and use the carved orbital field for its spatial mask. Keep cold mineral highlights legible.

**Observation.** Pending the first native pose readback and exposure strip.

## 2026-12-05 16:45 KST · Resolve the last left catch

**Observed.** The first compiled bake, evaluated on the CPU while Metal waited for normal memory pressure, produced all ten scheduled touchdowns and a 29.98–30.43° back. The profile blocking strip shows forward passage across the shot and a nearly level withers line. Across the four complete hand supports the shoulder advanced 1.04 m over its hand and rose 6.4–6.6 cm. At tick 264, after braking, the last left catch missed by 35.86 mm. Its scapula jumped from the cruising liftoff height to the stopped landing height in one tick. The early yaw then continued to lengthen that arm. These are provisional figures from the compiled-shader interpreter; the archive uses native GPU readback.

**Direction.** Blend the pendulum's old liftoff and new touchdown offsets during recovery, and retain the walk's trunk line until that hand starts releasing. The head was stacked over the near shoulder in the profile block-in. Move it forward by 18 cm, retaining approximately 40 cm of fingertip lead at catch.

**Alternatives.** Raising the angular speed cap would hide the scapula discontinuity. Shortening the declared contact interval would leave the visible stone sliding. Correct the path and keep both measurements.

## 2026-12-05 16:47 KST · Register lava to the shared socket cut

**Observed.** The corrected compiled stride predicts 0.012 mm maximum terminal drift. The inherited preview's cheek line still uses its own segmented cut. The sibling material study has now committed a socket-anchored version of the spec's tensile split, flake bed and hackly shelf. Its two small WGSL sources are available at 89d0c2fe.

**Direction.** Use those exact source blobs for our moving skull. Evaluate the uncut skull at the traced hit for lava coverage. A surface with less than 1 mm recession cannot emit, regardless of its proximity to a drawn line. Use the measured audio bands inside the acting window, including a genuinely cold zero-band state. Predict zero non-eye warm sources at rest and a narrow irregular cheek/brow fissure on the close-up.

**Alternative.** The initial orbital segment mask and its growth gate can stop an orange flash on a limb, but do not reproduce the shared cavity cross-section.

## 2026-12-05 16:48 KST · Measure actual emissive pixels

**Direction.** Capture a lossless RGB mask from the surface pass at walk, intake, roar, chest strike and challenge exposures. Separate actual nonzero skull, body and eye emission after visibility. Also zero both audio bands at the held roar pose. Predict zero body pixels throughout, zero head-source pixels outside the vocal window and in the muted control, and a positive skull source during the audible roar. Test crown headroom on every close-up exposure with a second visibility mask.

**Alternative.** Reading the pose's vocal envelope alone confirms the score but cannot catch a material that adds emission elsewhere.
