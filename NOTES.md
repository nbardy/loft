# Volume-carved Western red cedar

## $(date -Iseconds) · Clay and bounded cuts

**Hypothesis / direction.** Show the lower bole of an old Western red cedar with the crown beyond the frame. A lit, upward-sawn branch collar is the focal point. Five unequal buttresses turn the vertical grain outward into the forest floor, and a low cut stump at the left supplies a second end-grain view. Use the established Film Studio cards and matched Grazing Rake. Plan three value groups: dark-green backdrop and deep seams, warm bark and muted moss at mid-value, pale sapwood and occasional weathered edges in the light group. Keep the upper backdrop, the foreground around the plinth, and broad rind faces quiet.

**Physical model.** Inherit B + H and the independent conservative base-field step from the obsidian study. Inherit the existing cedar material's baked donor, periodic hash and Continuum moment ledger. This study adds an asymmetric, depth-dependent cut with staggered ends, a finer interleaved cut, bent stem and buttress geometry, and recession-driven exposure. The branch and stump use independent axial charts and their actual sawn planes expose ring-centred heartwood and sapwood. Reuse the stock three-vertex multi-bounce estimator. Budget 0–38 mm across the relief field, with primary furrow cores authored at 12–38 mm. A 720 mm bark close-up at 800 px should put a 20–46 mm furrow opening across roughly 22–51 px facing the camera. Expect positive same-surface shadow and changed silhouette counts, no cap bark bleed, a full-turn closure error below 0.001, and zero non-finite pixels in the final audit masks. GPU captures use shared allocation, so their timings only describe individual captures.

**Alternatives considered.** The wrapped flat sheet preserved the donor's fine fibres but had no geometric shadow or silhouette evidence. A single height-displaced tube would omit the branch collar and root architecture. Full stretched 3D noise would add anonymous surface activity and a worse stepping bound. A tightly fitted camera assesses the timber at the visible scale without inventing a small crown.

**Reference.** Inspected the archived pairwise cedar sheet and its linked Wright Park Arboretum photograph of *Thuja plicata* before authoring. Native bark around (1810, 550)–(2510, 1250) has broken grey ribbons above burgundy crevices and exposed copper fibres. The camera orientation in the JPEG is sideways relative to the trunk; the final comparison will rotate a registered crop upright. The pairwise archive contains its assembled plate; the original JPEG still resolves at the source path used by the existing capture script.

**Observed result after rendering.** Pending first clay capture.

## $(date -Iseconds) · Preflight the ray budget

**Hypothesis / direction.** Four rotated-grid primary rays can share their intersections and projected footprints across the 32 transported samples without changing which paths are evaluated. Reuse the same stem sites for B and B + H. The primary geometry cost goes from 32 traces to four per pixel, and each distance query constructs three stem sites instead of six. Keep every step at or below the proved bound even in the last fraction of a millimetre.

**Alternatives considered.** Disabling indirect transport would remove the cavity-fill evidence. Bumping the hit tolerance would swallow the fine carving. Both reductions would affect the study's subject.

**Observed result after rendering.** Pending GPU admission. Prebuilt Loft validated the authored schedule. The shared GPU gate is currently waiting on macOS memory pressure from overlapping jobs.

**CPU preflight.** Sampled 30,000 float32 chart points per stem across axial position, turn and recession. Raw height ceiling was 37.69 mm on the bole and 37.80 mm on either limb chart before applying the limb scale. Worst full-turn height difference was 2.20 µm (bole), 0.57 µm (branch) and 1.09 µm (stump). This scores the cut formula only. The GPU threshold mask also measures donor albedo, shading normal and roughness across one full turn.

**Continuity check.** An event reaches at most 63.4 mm about its 128 mm normalized lane centre. A dropped axial neighbour is at least 639 mm from its shifted centre while the longest event has 550 mm support. The slip and staggered lanes therefore close through max/min without exposing a bin edge. The 2.60 m/m wall limit times the normalized lane scale bounds the horizontal profile. Axial wall position drifts at most .77 m/m including chip terms and shared lean. Radial slip contributes at most .78 times the slope of the base. The padded bounds in the shader include those contributions and the chart radius over the smallest active shell radius.

**Static checks.** The prebuilt CLI accepted `scenes/continuum_cedar_tree/main.loft`. Earley and llguidance each accepted the scene directly. The wrapper's author-card check stopped at exactly 1,400 tokens against its strict `<1400` threshold. The card matches the base commit byte for byte.

## $(date -Iseconds) · Correct silhouette convergence and open the camera

**Observed in the numerical clay probe.** A 180 × 200 CPU geometry probe showed the intended buttress flare and a readable low stump. The long, narrow branch stub resembled a spigot, and the soil edge ran into both sides of the picture. The carved probe removed 52 wood silhouette pixels but gained six because the conservative march exhausted its 450 steps at grazing boundaries. The base and carved probes had 56 and 70 exhausted rays respectively. These are diagnostic projections of the geometry. The Metal beauty queue has not reached admission yet.

**Hypothesis / direction.** Increase the tip diameter about 18%, shorten the stub 7%, and frame the whole plinth in a 4.48 m gate. Keep the camera crop through the living bole so the object still reads at tree scale. Outside the stem cores, use a tighter bound limited by the distance to the boundary of its valid region. Allow 1,100 steps near difficult contacts. The sampled silhouette should keep a clearly positive removal count with fewer apparent additions and a lower exhaustion count. Preserve the original blade widths and donor until the HDR rake shows how much texture is needed.

**Alternatives considered.** Enlarging the ray step or epsilon would hide unresolved pixels by missing near-tangent wood. Increasing the iteration cap alone would preserve geometry but leave ordinary flank rays paying for derivatives in the unused core. The new bound conservatively limits both cost and silhouette error.

**Observed in the second geometry probe.** The wider view held both soil edges and gave the sawed branch a thicker arris. Both 180 × 200 runs reached their bounds or a surface, with zero exhausted rays. The carved mask removed 20 sampled wood pixels and added none. That establishes that the resurfacing can alter the projected outline while preserving the nested solid in this sampled camera. It remains a geometry-only result. The first Metal booking exited 69 after its 10-minute admission window because macOS memory pressure stayed at warning. A 35-minute burst booking is queued with the normal pressure and hardware-utilization gates.

**Close geometry control.** A 140 × 140 reference calculation in the 780 mm detail camera reached 35.34 mm at a visible hit. It sampled 5,831 hits at or beyond 12 mm and 3,090 local wood shadow hits within 115 mm, versus zero on base geometry. This ray test does not sample radiance. The registered donor now shares the prior cedar wrap's positive-turn alignment, which keeps float32 drift from being amplified in narrow fibre stencils. The GPU seam probe explicitly treats non-finite channels as failures.

## $(date -Iseconds) · Use one admitted batch to score a complete candidate

**Hypothesis / direction.** Admission remains intermittent. Keep the clay check first and collect the full comparison and audit at preview resolution before deciding whether the full-resolution pass is warranted. At 560 px across the 780 mm detail camera the projected pitch is 1.39 mm/px. A front-facing 20–46 mm opening should still span 14–33 px. Keep the same cameras, seed, curves, rigs and physical thresholds. Capture each audit beside its matching image so that completed evidence survives a burst limit.

**Alternatives considered.** A beauty-only preview would leave the physical comparisons and finite HDR result unavailable until a second GPU admission. A sustained or exclusive booking cannot start while the current jobs hold all the slots. The checkpointed preview uses the approved short batch and preserves a complete measurement candidate if it fits.

**Observed result after rendering.** Waiting for GPU admission.

## $(date -Iseconds) · Keep each Metal draw below the command-buffer limit

**Observed result after rendering.** The 510 × 568 base clay capture loaded the new scene on Apple M4 Metal and produced a complete image plus a black HDR audit. The lower bole has mass, the stump reads as cut wood in silhouette, and the branch face is visibly distinct from the collar. The foremost root protrudes beyond the plinth and shows a blunt basal termination. The initial carved draw was rejected before any pixels were read. macOS logged `kIOGPUCommandBufferCallbackErrorHang`, and the native renderer rejected its stale end timestamp three times. The first two bookings had expired at the pressure gate before this admitted batch.

**Hypothesis / direction.** Split the identical full-image ray grid into tiles with a maximum edge of 112 px. Hold pixel footprint, film coordinates, random seed and audit mask fixed by passing the parent image size and integer origin. At 510 × 568 this caps individual tiles at 4.4% of full-frame pixel work and should stay well inside the command-buffer window. Shorten the forward root by 190 mm of radial reach and widen the soil front by about 100 mm so the root dies into the duff.

**Alternatives considered.** Accepting rejected timestamps could hide missing renders. Reducing ray steps would undo the silhouette convergence fix. Tiling bounds each submission while preserving the SDF, coverage, sampling and radiance audit.

## $(date -Iseconds) · Bake the cut once per seed

**Observed result after rendering.** The tiled native base and audit ran successfully. With carving enabled, Metal still aborted a tiled command buffer. The timing validator rejected the stale end timestamp and preserved only the completed base evidence. Tiling alone did not remove enough repeated work from the expensive SDF ray path.

**Hypothesis / direction.** A 1024 × 1024 periodic metric atlas stores three cut charts in one 16 MiB table. The axial step is 5.13 mm and the bole's transverse step is 3.90 mm. Thus a 20–46 mm opening spans 5–12 samples before interpolation. The expensive stagger and lip functions are baked a quarter atlas at a time when the seed changes. Four bilinear reads at the radially slipped chart coordinate replace the lane loops at each ray step. An interpolated scalar remains in its sample range, and each partial derivative is a convex average of the corresponding analytic secants. This preserves the established bounds and maximum depth. All ray types still trace B + H and material shading still reads the actual geometric recession.

**Alternatives considered.** Reducing the SDF iteration budget would alter the silhouette. Replacing recesses with bump or parallax would remove the shadow control. Suppressing GPU timing errors would leave unverified pixels. A cut atlas reduces work while preserving the same physical representation and native checks.

**Observed atlas preflight.** On 50,000 sampled points per chart, interpolation changed the analytic bole by 0.36 mm RMS and 0.94 mm at p95. The reconstructed bole peak was 37.69 mm, with 1.61 µm maximum full-turn height difference in the sample. The limb chart errors were smaller.

## $(date -Iseconds) · Reduce the carved tile workload at the roots

**Observed result after rendering.** The atlas-backed native capture completed the base and its audit and rendered carved tiles into the lower root region. The last accepted tile shows the recessed charcoal lines continuing into the buttress. A later carved tile still failed the native timestamp gate before the full frame could be written. The base pass confirms that the widened plinth surrounds the root's visible foot, although its contour still pinches at the front.

**Hypothesis / direction.** Limit transported draws to 64 × 64. Relative to 112 × 112 this is at most 32.7% of the work per submission at unchanged 12 spp and preserves the parent ray grid. Keep the larger tile for single-ray data and seam probes. Add the parent origin to any failed tile report so a residual issue can be tied to the exact part of the sculpt.

**Alternatives considered.** The 112 px tile is sufficient for base clay but the root entails slow grazing and repeated bounce/shadow tests. A smaller native draw retains the same depth, shadow and Monte Carlo estimator and can use the existing five-minute booking.

## $(date -Iseconds) · Checkpoint the native tile grid

**Observed result after rendering.** At 64 px, Metal completed the matched base beauty. It rejected the base HDR audit at parent origin (320, 384), even though the previous larger base audit completed. That narrows the remaining problem to native tile execution or readback as well as carved geometry cost. The rejected tile returned a stale end timestamp and provided no valid pixels.

**Hypothesis / direction.** Use four transported paths per preview pixel, one at each rotated grid offset, and keep the full three-vertex transport and all single-ray data channels. Save the completed tiles before moving to the next native submission. Per-draw transport work decreases by another factor of three. If Metal still rejects a tile, relaunch with the next pending tile from the exact matching film, seed and revision.

**Alternatives considered.** Filling a failed tile from its neighbours or zeroing an audit tile would invalidate the study. The preview can trade noise for a shorter native command while the 32-spp capture remains available through the normal entry point.

## $(date -Iseconds) · Make the sawn rings readable at the branch

**Observed result after rendering.** Tile continuation completed after two restart points in the branch audit. Inspection of both WebP sheets confirmed the matched Film Studio and Grazing Rake poses, dark cut pockets with raised shoulders, bark breaking the branch outline, and moss collecting between the feet. The field reached 35.32 mm visible recession with 93,241 hits at or beyond 12 mm. Carving removed 230 wood pixels and added none in the matched silhouette masks. The detail showed 44,926 near-field self-shadow pixels versus zero on the base. All 4,874,080 HDR audit pixels were finite. All 256,000 full-turn probes passed cut, finish and normal thresholds.

**Visual critique.** The photograph contains torn laminae and stronger directional turns around the knot, while the rendered bark still organizes into longer, cleaner strips. The 4-spp capture shows visible grain on the studio sweep. The branch reads as sawn, with a scalloped bark edge, drying rays and sapwood, but the annual rings largely disappear in the native beauty.

**Hypothesis / direction.** Open the mean annual growth spacing from 4.5 mm to 6.2 mm, increase latewood contrast, and tighten only the cut-face camera from 910 mm to 750 mm. The projected centre spacing should be about 4–5 px at 560 px across. Keep narrower growth runs inside the chronologically nested bands. Give this camera eight transported samples. The closure, bark recession and geometric silhouettes should stay at their previous counts. Preserve the complete prior plate and its metrics as a matched trial.

**Alternatives considered.** Painting thick circles over the end grain would obscure the saw face and imply uniform growth. Enlarging the whole branch again would change the sculpt and compromise the established geometry comparisons. A tighter detail camera and footprint-filtered latewood pigment can reveal the existing transverse anatomy.

**Observed transport limit.** Two sessions rejected the same eight-spp branch tile at parent origin (0, 64). Keep the new growth pigment and camera, and return this comparison to four paths so it can run through the same verified native budget as the first complete candidate. Render that comparison immediately after the clay pair to review the rings before the rest of the batch.

**Observed cut face at four spp.** The native branch image now shows narrow concentric latewood lines, slow changes in spacing, and radial drying checks crossing sapwood and heartwood. The tighter shot preserves the bark arris. Its 64 px audit tile at parent origin (64, 0) was rejected twice, despite the matching beauty completing. The renderer's still endpoint accepts smaller actual extents. Those same 64 parent pixels can be scored in each axis as four 32 × 32 raster submissions with unchanged pixel positions, seed and audit value. This limits the failing audit work to a quarter while retaining each successful native readback.

**Final observed result.** The 32 px branch audit submissions completed, followed by the four beauty plates and all matched data audits at seed 17. The sawn close-up shows nested annual rings around a single pith, weaker radial drying checks and a scalloped bark edge. The four-path frames retain visible Monte Carlo grain, particularly on the studio sweep. The rendered bark has cleaner, more axial laminae than the arboretum photograph. The final geometry masks (depth, silhouette, local shadow and geometric normal, including controls) matched the earlier complete candidate byte for byte.

**Final measurements.** The four-path native captures were 510 × 568 for each hero camera and 560 × 560 for the bark and end grain. All 4,874,080 audited pixels were finite. Across 256,000 full-turn probes the cut and finish remained below the 0.001 thresholds and the shading-normal dot exceeded 0.99999. Visible recession peaked at 35.32 mm. There were 93,241 pixels at or beyond 12 mm, 230 removed wood silhouette pixels with none added, and 44,926 local same-wood shadow pixels against zero on the uncarved control. The q95 WebP sheets were inspected at full size and at 25% in colour and grayscale. The archive preserves the rejected/accepted checkpoints and both complete versions.

**Provenance.** The final native render revision is `1a163a80` at `pair/cedar-volume-rings`. The follow-up capture script defaults to the validated 32 px window for branch audits directly. Shared-admission timestamps describe individual draws and were not used as a performance comparison. The documented whole-repo grammar wrapper still encounters the unchanged author-card token limit. The cedar scene itself passed the prebuilt Loft check and both recognizers.
