# Volume-carved obsidian

## 2026-12-04 06:29 UTC · Cut through the exterior before shading

The Wave 1 comparison shows a generous pinched pool on the v1.2 block, reduced to a hairline in study_01. The reference photograph has broad, nearly black glass between broken bright returns from a finite light. The stock Monolith has 65 support-plane blocks and one sculpted head. Both its interior-pixel tangent-plane shortcut and its convex departure shortcut would hide a real trough.

**Hypothesis.** Keep these exterior forms, the camera, the linear-moment donors and the finite studio panels. Add a positive, metre-scaled removal field H to the original signed field B. A warped tensile sheet intersects the stone obliquely. Two displaced flake beds spread the opening into lobes, with a shallow arrest ledge and an angular chipped bank. Where B+H=0, minus the original field measures recession in host-field metres. Sample it at the actual hit to expose glass and align its polish to the gradient of B+H. Narrow quenched margins, hackly steps and a fragment-bearing breccia collar should occupy different parts of the same opening. The silhouette should lose pixels, a visibility ray inside a trough should hit its own stone, and head and block depth maps should each exceed 10 mm. Expect zero invalid linear HDR pixels.

Use an orthonormal part frame and a fixed positive scale per part. Scaling both the domain and the output cancels in the gradient bound. Bound each cut profile before march, retain the exterior grid as an acceleration structure for the subset of stone that remains, and re-intersect all four primary strata. For the sampled head, bound trilinear interpolation from its actual cell corners and limit steps to the cell exit. Report the geometry proof and its numerical checks separately from the beauty verdict. Compare the archived, lossless 1,400 px heroes and 720 × 450 studio specimens under their original camera and crop.

**Alternatives considered.** Shading-only slopes already failed the outline and occlusion test. Baking all stones into a single 128³ atlas would spend roughly a voxel per centimetre-scale opening or worse. Per-rock analytic removal retains the full-resolution donors and the small stones' identities.

**Observed before editing.** The archived specimens have identical outlines. In v1.2 the block opening swells into two pools, while the later control pinches shut halfway across the front. A measured carved-depth layer should be identically zero for both controls.

**Observed after the first render, 06:40 UTC.** On the 720 × 450 camera the block has a 20.65 mm basin and two visible edge notches. On the 640 px hero the cut crosses the brow, shoulder and forearm, with dark pools and narrow strip returns. The depth and cause masks track those features. The block front reads as a flowing ribbon, but the sphere and shoulder repeat virtually the same pool and the margins are too clean. Angular rind fragments are hard to pick out. The 16-sample portrait also shows transport noise on the floor and a different, hotter eye from the archived amber controls. At least one hero depth sample saturates the 80 mm display scale. First images and the source revision are preserved under evidence/first and sources.

## 2026-12-04 06:41 UTC · Fracture the banks, preserve the floor

**Hypothesis.** Give the younger tensile sheet an arrest tip and an inclined daughter. Add centimetre-scale irregularity and offset the flake bed along strike per stone, keeping its smooth central reflector. Let fragments retain rough basalt inside the brecciated lip according to their local thickness, and keep the submillimetre pore and shared moment donors. Predict measurable coverage for all three boundaries on the block, an explicit same-stone shadow, and roughly 20 mm maximum block recession. Restore the historical eye emitter for this comparison and raise the depth scale to 96 mm, above the deepest possible 81.12 mm host-field cut. Use the full 32 samples for the final hero. Shift the anchored camera to a measured point on the tensile root; the five physical windows should inspect the same wall intersection.

**Alternatives considered.** Raising roughness across the glass would blur the pinched reflection that survived the first pass. Replacing the whole ribbon with scattered holes would sacrifice the causal plane. More high-frequency bump on the cavity boundary would recreate the owner's original complaint. Reserve the higher spatial frequencies for a shallow lip chip and analytically bound their geometry.

### Final march and sampling contract

For the analytic blocks, the original field B is 1-Lipschitz. Each rounded support-plane intersection uses a convex gradient blend. In an orthonormal part frame, the tensile height has slope at most 2.442, the ledge 2.479, the daughter 1.514 and the quadratic spall 2.817. The latter bound follows from the Frobenius norm of the two-row lens-coordinate Jacobian and the maximum radial derivative at the compact support. Maxima and minima, including the arrest plane and chip cap, retain the largest bound. For positive distances the marcher may take the larger of B/L and (B+H)/(L+2.90). Both lower-bound the distance to the retained solid. Removal preserves the original grid bounds and candidate masks. Air rays leaving a concave part continue to test that part. The depth readout samples max(0,−B) at the new surface and uses host-field metres. It is exact along a planar host normal, and gives an implicit-field measure through blended supports and the sampled head.

Inside the head grid, each trilinear partial is bounded by the maximum of its four parallel voxel-edge slopes. Their vector norm bounds the original field inside that voxel. The ray step stops at the voxel exit before using the next bound. The carved mode uses a 0.095 mm distance-bound hit tolerance on the hero and a 0.012 mm tolerance on the specimen. Real rims may have a discontinuous geometric normal. Four independently intersected subpixel samples integrate delivery coverage, and the block depth control at twice the resolution measures the residual against sixteen samples over the same footprint.

The two historical beauty columns reuse original lossless sources and their HDR masks at revisions 7d5cc9f4 and 454a136b. Both kept the exterior solid intact, so the two historical recession panels are exactly black by construction. The face is the original native 560 × 560 crop from a 1,400 × 1,400 portrait. The studio inset is the 360 × 360 block crop from the original 720 × 450 gate. The 3.33 MiB Continuum donors, the per-rock seeds, glass Fresnel and filtered vesicle evaluator are inherited. The traceable removal profiles, local head bounds, depth-driven glass interface and optical diagnostics are new here.

## 2026-12-04 06:49 UTC · Preserve the native portrait on the shared adapter

**Observed.** The complete studio batch rendered, including both depth resolutions. The 1,400², 32-SPP hero draw returned an unusable required Metal timestamp on all three identical attempts. The 640² pilot succeeded. No full-frame hero or valid timing was accepted from the failed run.

**Hypothesis.** Split only the costly transport draw into eight full-coordinate horizontal bands. Compute 20 extra rows on both sides, exceeding the film's ten-pixel bloom radius. Preserve pixel coordinates, sample hashes, eye, time, exposure and cone widths. Predict byte-identical central overlap rows for all seven seams and a native 1,400² frame at 32 SPP. Run the same stripe sequence for its linear HDR audit. The geometry-only hero depth pass remains a full-frame draw.

**Alternatives considered.** Dropping resolution would change the native 2.5× comparison and the projected material footprint. Dropping samples would change noise and optical contrast. Ignoring the timing errors would discard the renderer's validation signal.

**Observed at 06:54 UTC.** The upper five bands rendered and passed their overlap comparisons. Bands three and five needed timestamp retries, and band six exhausted all three attempts. The density of paths through the hands and dais makes a horizontal strip too expensive on this adapter under load.

**Refinement.** Divide each band into four columns, preserving the same 20-pixel film halo on each edge. This reduces the interior pixel work per submitted draw fourfold. Check horizontal and vertical seam overlaps on both beauty and audit images. Retain the successful band PNGs as independent full-width witnesses.

## 2026-12-04 07:02 UTC · Partition the path samples, then resolve linear HDR

**Observed.** Thirteen two-dimensional tiles passed before tile 14 returned the same stale end timestamp three times. Smaller screen rectangles reduce total work, but they still ask one fragment to integrate all 32 paths. Keep the accepted spatial images as independent witnesses.

**Hypothesis.** Render one of the original 32 path samples per pixel per submission. Reuse its original camera stratum, Monte Carlo index, pixel seed and footprint. Accumulate f32 linear RGB on the GPU and apply the original film and bloom to the completed 32-sample mean. A repeated request for the same sample must be idempotent. An out-of-order sample must fail the HDR audit. Expect the recovered portrait to agree with the validated band interiors to within one display code value, allowing for f32 addition order. Keep this accumulator in a capture-only entry point so ordinary scenes allocate no additional film storage.

**Alternatives considered.** Continuing to divide space would keep the per-fragment chain intact. Averaging display-mapped PNGs would bias bright returns and bloom. Lowering sample count or changing the lens would confound both controls.

**Observed at 07:13 UTC.** The progressive native film completed all 32 paths. Five direct band interiors independently cover 1,225,000 pixels. Exactly 20 RGB channel codes differ between the two methods, each by one 8-bit level. The 1,400 px face has a narrow reflected line over the brow, a glass pool on the shoulder and a readable amber eye. The forehead is more matte than the historical broad polished cap. The selected block reads as a fork opening into a deep pool on the right with a sharply missing corner.

## 2026-12-04 07:14 UTC · Keep the wide slab camera above the host plane

**Hypothesis.** The supplementary 10 m view has a black triangular corner. At this size the old .85 m orthographic ray origin lies behind the oblique slab for part of the frame. Translate the camera origins outward along their own rays by enough to cover the z excursion of the film plane. Predict identical output for every compact specimen and window up to 1.8 m, continuous basalt in the 10 m corner, and zero invalid HDR pixels.

**Alternatives considered.** Cropping the corner would change the stated 10 m field. Filling it in post would hide an incorrect ray intersection. Preserve the exact orthographic camera lines and correct their entry parameter.

**Observed after recapture.** The 10 m panel now has continuous basalt to the lower-right edge. The block still shows a pinched, reflective floor running through a chipped outer bank into a broad right-hand basin. The corresponding depth, normal and self-shadow images all terminate at the same two outline notches. Both final q95 WebPs were opened and visually inspected.

## Final measurements

| Measurement | Result |
|---|---:|
| Invalid linear HDR pixels in 30 selected beauty and diagnostic images | 0 / 17,236,000 |
| Maximum visible host-field recession, block / Monolith | 20.37 / 79.75 mm |
| Block pixels deeper than 10 mm | 2,167 |
| Block silhouette area removed, coverage-weighted | 679.82 px |
| Light-facing cavity area shadowed by the same block | 3,263.92 px |
| Quenched / hackly / breccia block area, coverage-weighted | 5,033 / 1,675 / 3,274 px |
| Depth discrepancy against 16-sample reference over 8,417 edge pixels, mean / p95 / max | 0.047 / 0.105 / 3.347 mm |
| Minimum flat triplanar normal dot / donor wrap error on Apple M4 Metal | 0.99999994 / 0 |

The remaining error is concentrated at partially covered rims. The measurement supports removal of the old shading-only cliff and quantifies finite-pixel coverage error. The full hero has less uninterrupted forehead gloss than v1.2, with mirror returns concentrated inside the brow and shoulder cuts. The farthest slab exposes one seeded event within a large expanse of matrix. The 6 mm camera sits inside a dark glass facet.

The warmed CLI checked all four changed Loft files and both shared bark/granite consumers. Both grammar recognizers accepted all four changed files. The repository grammar command separately failed its unchanged 1,400-token author card against a strictly-under-1,400 limit. The repository-wide static check expired after waiting 25 minutes for the heavy slot. No Cargo build was run. The diff against 93ae391b is empty under crates/. All GPU captures used a shared allocation. The archived timings are acquisition records, unsuitable for throughput comparisons.

## Reproduction

From the worktree root, set ARCH to this rollout archive. The original controls and their linear HDR masks are under evidence/controls. The selected hero source is f16a3a09 and the studio source is d778d339. The final source archive includes both changes.

```sh
agent-build --gpu-burst --gpu-util 50 --max-minutes 5 "Capture the 32-path portrait" uv run --script scenes/continuum_obsidian_sheet/capture_volume.py hero "$ARCH/evidence/final"
agent-build --gpu-burst --gpu-util 50 --max-minutes 5 "Capture the specimen and audit views" uv run --script scenes/continuum_obsidian_sheet/capture_volume.py studio "$ARCH/evidence/final"
uv run --script scenes/continuum_obsidian_sheet/compose_volume.py "$ARCH/evidence/controls" "$ARCH" /Users/nicholasbardy/git/loft/out/pairwise_continuum_2026_12_04/renders/ref_obsidian_real_photo.webp
```

For interactive use, set variant=2 and carve_volume=1 in the Monolith or specimen scene. The original single-frame route remains available. For the native 1,400² comparison, capture_volume.py uses capture_carved.loft and applies the original film to the mean of 32 linear path samples.
