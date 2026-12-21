# The most expensive hug
## 2026-12-12 15:36:04 KST · Measure the original
Use 1.0, 3.8, 6.8 and 5.75 s (hero shot 1) from the supplied board.
Predict the 33 cm prize will occupy less than 5% of frame width in the wide.
Prefer director views over a static master where expressions would disappear.
The reference has a wonderfully clear grin but a vacant Robin, flat cream wall and detached palms.
Borrow Fable's warm practical lamps and its restraint around the catch.
Plan one focal event per picture, from stolen light to the embrace.
Dark ink architecture and boots, middle jade cloth and cedar, bright honey faces and green diodes.
Keep roughly 40% calm in floors, sky and walls. Cyan spill belongs to the racks.
Amber light should catch bevels and turn around cheeks.
Baseline source 43a12fca. Courtyard already exceeds target at 2.4142.

Observed on Apple M4, 1280×720 per panel. The stack is about 73 px in the lift (5.7%, wider than predicted), only ~35 px in the swing. Bright wall strips and the specular rack hotspot win instead. Robin's brim hides his one visible eye. Sam's shoulders look disconnected. The boots overlap midair like a seated commuter. The workshop reads as a flat painted grid, the mascot's face has white pinpricks, the cheeks and tongue are barely separated.

## 2026-12-12 15:37:27 KST · Sculpt and silhouette
Keep every camera fixed. Enlarge the two small heads by ~50%, give Robin a readable smirk, swept plume, and eye whites. Carry a strung bow on his back. Open up the boots at the bottom of the arc. Use rounded intersection of slab and radial field on the plinth to predict L <= 2 without scaling distances. Reject a zoom because it hides the actual change. Check neutral shape before lighting.

First check exposed a second bound at 2.15, matching the tapered pots (2 + 0.06/0.4). Replace capsule planters, which bury their bases, with flat-bottomed terracotta and a projecting lip. No render of the intermediate bound.
Clay result at 1 and 5.75 s. Shoulders now meet the sweater, the feather and forward eyes read. Both human mouths are still buried in the smooth union of cranium and jaw. The mascot's faceted eye arcs and the conical bush stand out. Courtyard now 2.0000.

## 2026-12-12 15:38:56 KST · Dusk at the workshop
Move smiles onto the jaw surface, soften the mascot eyes and give the planter individual leaves. Cut the large near-white surfaces before adding any accents. Aim for vault wall luminance below half its original display value. Use blue overhead light and a warm low key, a narrow edge light on cloth, directional grain and recessed copper-toned timber. Favor hanging lights with real sockets over more painted window rectangles. Avoid noise sprayed over skin or metal.
Dusk result. The joke reads at thumbnail size. Cool floor spill anchors the rack, both faces now have expressions and the gold mascot pops. Defects: no convincing foot shadows, a pendant touches the mascot, the GPU turns end-on and the rope hand merges with the hat. New generic vector operations on leaves and hanging fixtures raised courtyard L to 4.8718, so this is an intermediate version only.

## 2026-12-12 15:41:10 KST · Grounding and separation
Use rigid typed frames and primitive fields to preserve the same foliage and lamps with tight bounds. Apply a transmittance lobe from actual sole locations, with wider occlusion near the plinth. Prefer that to permanent dark paint on the deck or globally increasing contrast. Move the swing grip back, show the long side of the load, raise lamps above heads, and separate window frames from the cap. Expect 2.0 maximum again and visible green in all four panels.
Observed. Max L is back to 2.0000. The rope clears the face and both LED bars read across the gap. The raised lights separate from the head. Plinth sits better, but the dark workshop still reads as a painted flat and the cards are two nearly black slabs in the hero. A tiny patch of tights shows through the tunic. The original camera catches a sliver of Sam at the left of the hug.

## 2026-12-12 15:42:52 KST · Last close-up pass
Favor relief over another layer of grain. Add dimensional sills and framing, pool amber light on wood under the actual pendants, shape the shroud ends with narrow luminous corner returns. Give the raised glove a thumb and guard the tunic hem against the upper thigh. Keep the director cameras locked rather than cropping the comparison. Expect four distinct green stacks at thumbnail size.

## 2026-12-12 15:44:29 KST · Final review
The end lights survive the glove. At quarter-scale grayscale Robin's eyes separate from his hat and the grin carries the right side, though the bright windows compete with his feather. In color the aisle and shop separate immediately. A fixed wall patch in the lift fell from 208.82 to 63.24 on an 8-bit display luma scale. The original framing still crops the mascot at the right of the swing and catches part of Sam in the hug. The boot contact in the vault is subtle and there is some material blending where the thigh meets the skirt. These are stylized diorama stills. No continuous collision, animation, multibounce studio or HDR audit.

Checked both Loft files with target/lab/loft check, all seven kinds at or below 2.0000. Earley and llguidance accepted both files via check_file. The enclosing grammar script failed its independent author card length assertion (1605 tokens, requires fewer than 1400). Core diff empty. Inspected before, after, hero and side_by_side WebPs. All beauty pixels came from Metal loft still, no live server or CPU preview. Pillow arranged the images, added labels and encoded q95. Timing data in metrics.json is nonexclusive and includes process startup.

Reproduce with target/lab/loft still scenes/robinhood_gpu_heist/main.loft frame.png --size 1280x720 --t T --set sim_time=T --set shot=S under agent-build --gpu-burst. Use (T,S) = (1,0), (3.8,0), (6.8,0), (5.75,1). The baseline is 43a12fca, final scene e39913b4.

## Comparing the two stages

The four files from `b59fca8b` live together in [fable52](fable52/).
Its [metrics](fable52/metrics.json) and [camera notes](fable52/NOTES.md) describe
[that scene](fable52/main.loft). Keep them beside their own camera and geometry
when comparing against the current [main stage](main.loft).
