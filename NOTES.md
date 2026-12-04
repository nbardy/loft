# Granite Monolith study

## 2026-12-04 06:29 UTC · Match the published v1.2 study

**Hypothesis.** The 1,400 px portrait and its 560 px face crop already expose the failure. The source for the pair is the published v1.2 capture at `2747f5ab55f2907effa19272b147ae62ae19da31`, with 32 samples, seed 1, camera time 7.31, the live strokes table and Film Studio sphere/block specimens at 1,200 × 750. Reuse those settings for every AAA frame. Compare the same forehead rectangle (x 684–775, y 369–418 in the 1,400 px portrait, avoiding the large sculpted slash) and audit native HDR before tone mapping.

**Alternatives considered.** A tighter camera would give the material more samples per millimetre and spoil the vote. The uncached donor AOV is a useful diagnostic but differs from the published v1.2 wrapper.

**Observed.** The Half Dome photograph (686 × 515 px) shows isolated gray-black blades and dark brown books between pale tabular feldspar and gray quartz. The archived Coastal forehead is chalky and the shoulder reads as cloudy plaster at native 560 px, with mostly dark marks at the modeled cuts. The archived frame manifest records zero non-finite pixels at the matched hero and specimen resolutions.

## 2026-12-04 06:31 UTC · Separate mineral fabric from the weathered ledge

**Hypothesis.** Bake the study's interlocking grains at 0.16 mm/texel (40.96 mm inset) and keep their moments on the exposed face. Give Coastal 5.2 mm parent grains, Aji 3.4 mm grains and leave the point chisel's 12.8 mm courses in place. Borrow the existing crystal axis for gray hornblende blades and retain only dark book-shaped biotite as the glint phase. Keep quartz fracture and feldspar cleavage tied to the same grain identities as the pigment. Treat the broad donor as a limited, spatially registered joint residual so it cannot replace intact mineral contrast. Scale the existing 3D quarry sets by fitted boulder radius so cracks and runoff can read across the assembly. At matched portrait framing expect at least 40% more 1–6 px forehead contrast for Coastal, predominantly quiet 1,800 mm flats, and no non-finite audit pixels.

**Alternatives considered.** Global contrast would deepen the sky, silhouette and carved creases without restoring minerals. Full-resolution procedural re-evaluation at every bounce costs much more and cannot preserve the same finite-support filtering. A separate noise layer would uncouple flecks from relief.

**Observed.** The first 32-sample native portraits at `e2898e27` recovered grain on the forehead and shoulders and passed all 5,880,000 HDR audit pixels. The new joint crosses the original measurement rectangle, so the apparent 6.1× Coastal contrast gain there is contaminated by the seam. The narrower 0.6–1.8 px Gaussian band on an intact forehead area (x 704–774, y 418–445) measures 1.07× Coastal, 2.76× Aji, and 1.10× Quarry. The continuous arc at the top of the face still reads as a drawn line, and the dense blue Aji texture reads like a woven twill at 1:1.

## 2026-12-04 06:32 UTC · Treat mica as a dielectric surface mixture

**Hypothesis.** A mica book owns at most 14% local flake coverage before material minification. Sample and evaluate its GGX lobe in both direct and bounced transport with a 0.29 roughness. Share the host's visibility and the existing partition between light sampling and BSDF escape, so the glint disappears smoothly out of resolution. Raking light should show restrained pinpoint reflections amid a matte majority.

**Alternatives considered.** The v1.2 Monolith routes the wrapped mica mask to an additive glint lobe with a world-space chart. A brightness boost there would highlight unrelated directions, introduce path-energy drift and spend more work on mineral-free pixels.

**Observed.** The first portraits keep matte broad faces. The flake response is a small contribution at this footprint. The rake, close specimen, and scale checks remain the right places to judge it.

## 2026-12-04 06:44 UTC · Open fractures intermittently and separate grain from tooling

**Hypothesis.** Leave intact bridges between chipped openings of the same quarry plane, use the same aperture for depth and pigment, and let the oxide apron continue over partly healed sections. This should break the drawn forehead crescent without moving the quarry fault between zooms. Increase the Coastal and Quarry parent grains to 6.6 mm and widen their donor inset modestly to 46.08 mm so individual mafic crystals are more legible. Use 3.8 mm Aji grains and 64% of the existing tool-mark depth and color amplitude. Expect fewer evenly spaced marks in the portrait, Coastal forehead detail stronger than iteration 1, and quiet 1,800 mm interiors with no new low-frequency pigment field.

**Alternatives considered.** Rotating or hiding the forehead fault would relocate the problem. A contrast boost after mip filtering would amplify every chart and chisel mark equally. Keep the close-up steps in the registered donor and change geological size and mark strength before filtering.

**Observed.** At `5d7162e6` the native forehead probe measures 2.18× Coastal, 3.16× Aji and 2.18× Quarry relative to v1.2. The opening fades into short pockets, and the 96 mm slab has no hard tile seam. The hand specimen shows the intended hornblende shape, but the 1,800 mm slab repeats that blade in a regular cadence. The inset sampler had safe support yet lacked enough freedom to rotate and recenter the grain distribution.

The first 96 mm slab also revealed sharp square joins in the donor and overlong cleavage grooves. Reuse the inset sampler's overlapping interior charts so the physical tile edge stays out of the resolved footprint. Reduce the terrace amplitude from 74 µm to 36 µm and localize it within grain interiors. A partly polished feldspar face should show discrete cleavage terraces rather than full-field hatch marks. The first 1,800 mm Coastal slab was quiet between faults, with fine grain still visible on the native image.

## 2026-12-04 06:53 UTC · Randomize mineral observations inside the donor

**Hypothesis.** Use the existing equilateral interpolation lattice with local donor coordinates at each vertex. A 0.28-span lattice edge plus a per-vertex shift of at most 0.125 span on either chart axis fits inside 0.405 span from the center. Even mip 5's half texel is only 0.0625 span. Rotate and recenter each lookup, keep a tighter direction range for the Aji tool courses, and blend the raw slope tensors with the pigment. This should remove the wide blade cadence and keep the near donor edge closed. Expect the intact portrait probe to remain above 1.4× v1.2 for Coastal, with the 1,800 mm surfaces visually quiet between faults.

**Alternatives considered.** A blurred wide view would hide the cadence at the expense of the required mineral contrast. The old periodic triangle sampler randomizes its phase but wraps through crystal faces below a millimetre. Retain the variance filtering and use only safe interior observations.

**Observed.** The triangular interior charts dropped the previous 35 mm albedo repeat correlation from 0.229 to 0.010 for Coastal, 0.368 to 0.043 for Aji, and 0.218 to 0.010 for Quarry. The intact forehead contrast is 1.52×, 1.91× and 1.54× v1.2. The wide slabs read quiet at native size and 25%. The three published-size plates reveal two remaining issues: Coastal averages 0.738 display-linear luma versus 0.690 in v1.2, and the 12 mm views enlarge the baked donor past its useful sampling pitch.

## 2026-12-04 07:02 UTC · Recenter stone reflectance and restore the hand-lens residual

**Hypothesis.** Reduce the fine-donor reflectance offset in the three mineral beds, strongest on Coastal. Keep the existing light rig and crystal phase and preserve the quartz/feldspar-to-mafic contrast. The Coastal forehead should land between 0.67 and 0.71 display-linear luma with at least 1.4× the v1.2 detail band. At footprints below 64 µm evaluate the original analytic grain at the same donor coordinates, then pull back its moments with the same chart rotation. The 12 mm and anchored 6 mm panels should gain relief detail without changing the crystal identity or affecting the 1,800 mm frames.

**Alternatives considered.** Darkening the scene would break the comparison with both the gray floor and the archived camera. Altering the bed roughness or flake F₀ would dim highlights while leaving the raised diffuse mean. A new detail noise would float across the recorded crystal contacts.

**Observed.** The final Coastal forehead is 0.703 display-linear luminance versus 0.690 in the archived v1.2 frame and 0.738 in iteration 3. Fine-scale forehead contrast is 1.69× v1.2 for Coastal, 1.94× for Aji and 1.62× for Quarry. Native 12 mm and 6 mm reviews show finer contacts and short cleavage steps. The light still reads softly over the broad pale crystals. At 1,800 mm the former 35 mm repeat correlation is 0.012 / 0.043 / 0.010 for Coastal / Aji / Quarry. The grayscale quarter-size plates retain the geological joints and quiet intervening faces.

## 2026-12-04 07:12 UTC · Archive and verification

- Final shader revision `fd9ed5537f9a4cd73602cbfcc8ba097572731323`. The pair uses the published v1.2 capture at `2747f5ab55f2907effa19272b147ae62ae19da31` with matched camera, strokes, lens crop, light rig and 32 samples. The contrast probe decodes the v1.2 WebP and uses the corresponding native final PNG before plate encoding.
- Apple M4 Metal, with each GPU batch serialized by agent-build. The 39 final frames passed pre-display HDR mask readback on 38,280,000 pixels. The six matched v1.2 frames add 8,580,000 previously audited pixels. The specimen probe recorded 711,525 pixels with secondary surface hits.
- The two-donor bank is 3,495,240 bytes (3.33 MiB). Packed moment reconstruction and clean-frame reuse passed. The minimum flat triplanar normal dot was 0.99999994 and the wrap test error was zero.
- `loft check` passed the modified material library and both granite scenes. Both grammar recognizers accepted all three. Corpus provenance, core vocabulary and host pins passed individually. The repository-wide static job expired in the build queue. The standalone grammar wrapper also hit the unchanged baseline author-card limit of 1,400 tokens. The rollout diff for `crates/` is empty.
- Opened all three final WebPs and all three intermediate WebPs, the native forehead and specimen frames, the physical-window crops, and the wide color and grayscale quarter-size views. The archive holds the lossless frames, masks, final plate hashes, frozen source bundles, and the earlier candidates under `native/`.
