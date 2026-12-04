# Granite Monolith study

## 2026-12-04 06:29 UTC · Match the published v1.2 study

**Hypothesis.** The 1,400 px portrait and its 560 px face crop already expose the failure. The source for the pair is the published v1.2 capture at `2747f5ab55f2907effa19272b147ae62ae19da31`, with 32 samples, seed 1, camera time 7.31, the live strokes table and Film Studio sphere/block specimens at 1,200 × 750. Reuse those settings for every AAA frame. Compare the same forehead rectangle (x 684–775, y 369–418 in the 1,400 px portrait, avoiding the large sculpted slash) and audit native HDR before tone mapping.

**Alternatives considered.** A tighter camera would give the material more samples per millimetre and spoil the vote. The uncached donor AOV is a useful diagnostic but differs from the published v1.2 wrapper.

**Observed.** The Half Dome photograph (686 × 515 px) shows isolated gray-black blades and dark brown books between pale tabular feldspar and gray quartz. The archived Coastal forehead is chalky and the shoulder reads as cloudy plaster at native 560 px, with mostly dark marks at the modeled cuts. The archived frame manifest records zero non-finite pixels at the matched hero and specimen resolutions.

## 2026-12-04 06:31 UTC · Separate mineral fabric from the weathered ledge

**Hypothesis.** Bake the study's interlocking grains at 0.16 mm/texel (40.96 mm inset) and keep their moments on the exposed face. Give Coastal 5.2 mm parent grains, Aji 3.4 mm grains and leave the point chisel's 12.8 mm courses in place. Borrow the existing crystal axis for gray hornblende blades and retain only dark book-shaped biotite as the glint phase. Keep quartz fracture and feldspar cleavage tied to the same grain identities as the pigment. Treat the broad donor as a limited, spatially registered joint residual so it cannot replace intact mineral contrast. Scale the existing 3D quarry sets by fitted boulder radius so cracks and runoff can read across the assembly. At matched portrait framing expect at least 40% more 1–6 px forehead contrast for Coastal, predominantly quiet 1,800 mm flats, and no non-finite audit pixels.

**Alternatives considered.** Global contrast would deepen the sky, silhouette and carved creases without restoring minerals. Full-resolution procedural re-evaluation at every bounce costs much more and cannot preserve the same finite-support filtering. A separate noise layer would uncouple flecks from relief.

**Observed.** Pending the first multi-bounce HDR captures.

## 2026-12-04 06:32 UTC · Treat mica as a dielectric surface mixture

**Hypothesis.** A mica book owns at most 14% local flake coverage before material minification. Sample and evaluate its GGX lobe in both direct and bounced transport with a 0.29 roughness. Share the host's visibility and the existing partition between light sampling and BSDF escape, so the glint disappears smoothly out of resolution. Raking light should show restrained pinpoint reflections amid a matte majority.

**Alternatives considered.** The v1.2 Monolith routes the wrapped mica mask to an additive glint lobe with a world-space chart. A brightness boost there would highlight unrelated directions, introduce path-energy drift and spend more work on mineral-free pixels.

**Observed.** Pending the first multi-bounce HDR captures.
