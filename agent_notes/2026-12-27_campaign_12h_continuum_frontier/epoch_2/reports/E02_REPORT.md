# E02 · Which photograph would resolve the jaw?

**Release stays OPEN.** All three 43,580-vertex candidates pass the neutral and closed geometry checks and the A02 neck seating rehearsal. I found **one independently sourced photograph per person**. The second-view study therefore predicts where to put a camera. There is no measured two-view improvement, untouched third photograph or blind identification result. Refitted PCA also wins the available contour and full shading comparisons. Keep these heads available to V01 as experimental sculpts.

[Full-size CPU comparison](e02_two_view_likeness_proof.webp) · [Numerical results](metrics_e02.json) · [V01 installation and formats](V01.md) · [Methods](METHODS.md) · [Pre-fit predictions](PROTOCOL.md)

![Reference, E01 and E02 from the front and at 35 degrees, with local details, jaw uncertainty and fitting errors](e02_two_view_likeness_proof.webp)

## What the photographs support

| Person | Verified original on disk | Visible evidence | Second view | Third photo |
|---|---|---|---|---|
| Idris Elba | [Portrait](../../../reference_board/ref_human_dark_skin.jpg) | Near frontal, G03 yaw +1.05°, pitch +8.79°. Beard obscures the jaw. | OPEN | OPEN |
| Chris Hemsworth (Fair) | [Portrait](../../../reference_board/ref_human_fair_beard_smile.jpg) | Near frontal, yaw −3.06°, pitch −1.48°. Lips parted and microphone over the chin. | OPEN | OPEN |
| Freckled Heroine | [Eye and cheek](../../../reference_board/ref_human_freckles_unsplash.jpg) | Monochrome crop, one eye, partial nose and lips. Absolute yaw, jaw contour, scale and chroma are unknown. | OPEN | OPEN |

The [search record](references.json) gives source hashes, exclusions and coverage. Earlier multi-angle studies are renders. A2, E01 and G03 repeatedly use the same photographs. The requested `assets/` path was absent. The survey cannot rule out anonymous images in opaque archives. Each comparison row starts with its one real exposure. The remaining views are ungroomed CPU mesh renders under matched lighting, including a fixed 35° presentation angle.

## Next camera

**Aim for an unobstructed jaw, with the nose pointing 30° toward image right for both men and 35° toward image left for the Heroine.** Keep both mouth corners and the lower chin in frame. The Heroine angle assumes a nominal frontal first crop. Its sign is particularly uncertain.

| Person | Proposed yaw | Jaw trace, one → prospective pair (mm²) | Predicted drop | Effective dimensions, one → pair / 81 | Drop with second camera at 0° |
|---|---:|---:|---:|---:|---:|
| Elba | +30° | 45.55 → 18.32 | 59.8% | 7.82 → 15.41 | 55.8% |
| Hemsworth | +30° | 53.27 → 18.37 | 65.5% | 5.91 → 13.89 | 58.7% |
| Heroine | −35° | 15.41 → 7.15 | 53.6% | 4.56 → 12.12 | 52.0% |

Much of the predicted reduction comes from adding an independently calibrated, unobstructed portrait at **any** useful yaw. Optimizing yaw adds 3.9, 6.8 and 1.5 percentage points over another frontal camera. For Elba, −30° trails +30° by only 0.06 percentage points. Halving the added information and choosing again gives 48.8%, 54.8% and 41.6% reductions at −45°, +30° and −35°. Only Hemsworth still clears 50% in that sensitivity test.

The [design code](e02_design.py) evaluates 35 signed yaws at 5° intervals. It eliminates 19 camera, expression and lighting parameters independently per view. The prior stays fixed during each sweep. The trace sums XYZ variances at seven jaw points. The verifier reproduces the marginal from a full inverse and checks every saved Schur block and optimum. The second block assumes 1.2 mm contour noise, 1.5 mm point noise and 0.15 relative shading noise. It uses visibility and local derivatives, with no synthetic second photograph or future DINO features. [E01](../../epoch_1/E01_identifiable_inverse_sculpting/REPORT.md) measured 8.04–9.74 effective dimensions under its own local prior and observation weights. The change of model precludes interpreting a difference between these baselines as new information.

## Sculpture and ablations

The [solver](e02_inverse_sculpt.py) uses 64 GNM decoder tangent coordinates, 16 smooth non-PCA fields and shared orbital scale. It starts at E01 with authored anatomical changes and fits a shared identity across the available view blocks. There was one block per subject. [G03](../G03_offline_photo_residuals/REPORT.md) contributed 69 Elba and 97 Hemsworth reciprocal DINOv2 ties, attached to A02 triangles. Confidence-weighted Huber residuals cover contour, landmarks and reprojection. Masked DINOv2-S/14 patch cosine and low-pass shading above 10 mm supply image evidence. Lateral midface accounts for 31.60% and 34.88% of macro energy, giving weights of 1.58 and 1.51 relative to area.

| Person | E01 → E02 on the neutral export |
|---|---|
| Elba | Central lid opening 10.32 → 7.71 mm. Brow projection 13.36 → 16.84 mm. Mean mouth corner height relative to the seam −1.06 → +1.48 mm. Right–left height difference 0.08 → 1.70 mm. The heavier lids can read as sleepy in the front view. |
| Hemsworth | Lower cheek width 134.35 → 129.28 mm. Cheek hollow behind the malar plane 15.47 → 18.62 mm. Jaw angle 139.94° → 136.70°. Retained a square base by widening the jaw angles from 119.84 to 124.61 mm. Brow height 8.23 → 7.08 mm and slope 6.88° → 2.77°. The ridge still reads sharply under the studio key. |
| Heroine | Jaw width 97.63 → 95.37 mm. Lower cheek width 120.73 → 117.28 mm. I halved the initial displacement over the unobserved jaw and anchored 676 primary melanin spots to the bridge and upper cheeks. |

**Fitting photograph only.** Lower RMS is better. Each frozen shape gets a fresh eight-step nuisance budget. Orbit-only varies orbital scale over B2. DINO-off removes the new ties, initialization and patch loss, retaining E01's inherited fit. The PCA control reoptimizes the A2 PCA seat within the decoder tangent. The models differ in their starting shapes and constraints.

| Person and residual | E01 | PCA-only | Orbit-only | DINO-off | E02 |
|---|---:|---:|---:|---:|---:|
| Elba contour (mm) | 1.490 | 0.916 | 1.488 | 1.116 | 1.481 |
| Elba macro shading | .10287 | .07957 | .10873 | .09812 | .10233 |
| Hemsworth contour (mm) | 1.110 | .931 | .669 | 1.915 | 1.663 |
| Hemsworth macro shading | .07668 | .05610 | .07421 | .08207 | .07683 |
| Heroine contour | outside crop | — | — | — | — |
| Heroine macro shading | .06728 | .05709 | .05673 | .04896 | .06232 |

The full fit's contour errors exceed refitted PCA by 61.6% and 78.6%. Its macro shading errors exceed PCA by 28.6%, 37.0% and 9.2%. The narrower result is stronger. Lateral shading RMS fell from .09239 to .08943, .07587 to .06442 and .09542 to .08622 versus E01. Adding DINO raises masked cosine from .7395 to .7898, .7496 to .7670 and .4845 to .5401 versus DINO-off. That gain alone does not establish identity.

**Landmark non-regression is unproven.** E01's published quarter-lid marks were reopened for regression checks after freezing the exports. The table uses the refitted PCA arm. Profiling removes local alignment and opening differences. The raw scores retain them.

| Person | Profiled lid RMS in mm, PCA / E01 / E02 | Raw lid RMS in mm, PCA / E01 / E02 |
|---|---:|---:|
| Elba | 1.621 / 1.827 / 1.706 | 3.987 / 3.925 / 4.183 |
| Hemsworth | 1.447 / 1.441 / 1.274 | 3.900 / 2.735 / 2.695 |
| Heroine | .872 / .683 / .655 | 2.924 / 2.919 / 2.940 |

All three profiled scores improve over E01. Elba regresses against refitted PCA after profiling. Elba and the Heroine regress against both controls in raw coordinates. The men also regress against refitted PCA on training landmark RMS in observation standard deviations. The older frozen A2 baseline appears separately under `historical_lids` in the metrics.

## Pigment under two synthetic lamps

The [color study](PIGMENT.md) uses signed local corrections on the frozen G03/A02 support. [View the close-ups and lamp comparison](pigment_proof.webp). Diffuse power was fitted to the target by construction. The next two columns retain the known gloss and use the same fields with no refit.

| Subject and reliable band | Diffuse RMS, initial → fit | Raw warm key | Raw cool key | Registered field error, initial → fit |
|---|---:|---:|---:|---:|
| Elba, 2.615–10 mm | .07262 → .05340 | .05709 | .06195 | .08464 → .05851 |
| Hemsworth, 2–10 mm | .03007 → .04869 | .04912 | .04965 | .05639 → .04610 |

Only Hemsworth remains within G03's amplitude floor of the target under both keys. Elba misses and the shortest wavelengths are unresolved. The calculation does not certify a dressed V01 render. The Heroine uses a thin absorbing layer with 1,671 footprint-filtered lobes and median primary width 0.481 mm. The photograph informs the size and density prior. Placement and color are authored. Specular and roughness stay unchanged.

## Geometry, scene and V01 handoff

The mesh has 43,580 vertices and 86,842 indexed triangles. Each linked neutral table is 697,280 bytes of little-endian float4 XYZ1 in millimetres. [Freckle transmission](tables/heroine_freckles.bin) has the same row count. For subvertex detail use the [analytic seeds](tables/heroine_seeds.bin) alone with E01 rest coordinates.

| Neutral head | Closed table | Peak gap (mm) | Reversed faces / eye pairs / lip pairs / new pairs, either endpoint | Fixed neck vertices |
|---|---|---:|---:|---:|
| [Elba](tables/elba_e02.bin) | [Blink](tables/elba_blink.bin) | .13282 | 0 / 0 / 0 / 0 | 206 |
| [Fair](tables/fair_e02.bin) | [Blink](tables/fair_blink.bin) | .13093 | 0 / 0 / 0 / 0 | 203 |
| [Heroine](tables/heroine_e02.bin) | [Blink](tables/heroine_blink.bin) | .12768 | 0 / 0 / 0 / 0 | 186 |

The [verifier](verify_e02_likeness.py) tests float32 exports against both E01 and B2 orientations. A [socket repair](e02_socket.py) moves 773 interior vertices per eye behind the globe while preserving the attachment. Existing teeth and tongue intersections with the inner oral liner remain. Counts at rest / closure are 1,069 / 1,072 for Elba, 826 / 829 for Fair and 1,137 / 1,136 for the Heroine. No such pair is new compared with the corresponding E01 pose. Fair's minimum closed oriented area ratio relative to E01 is 0.0125. Check intermediate poses before using a continuous blink.

The [A02 seating rehearsal](v01/manifest.json) preserved all 595 neck weld positions exactly. Both seated endpoints had zero flips relative to the free exports and zero new contact pairs relative to E01. The [handoff](V01.md) includes seated positions, globe records and blink offsets. The dressed rig still needs regenerated normals, attachments, transport and motion validation. All outputs stay in E02.

[Comparison scene](e02_likeness_compare.loft) · [WGSL](e02_likeness_compare.wgsl) · [Scene measurements](scene_check.json) · [Viewing notes](SCENE.md)

Both `wgsl-check --forbid-holes` and `loft check --offline --json` passed. Three passes bind 3, 6 and 1 storage buffers. The scanner found zero species tokens and zero double-slash comments in Loft. The proof uses CPU rasterization. No Loft render, profile or GPU benchmark was run.

## Evidence still required

Under the [H03 decision](../../consults/H03_MID_EPOCH2_CONSULT.md), every subject still needs a real second exposure and a frozen joint fit with measured jaw variance reduction ≥50% and a positive effective-dimension gain at fixed prior. Reserve a separate third exposure before any optimization. Require ≥15% improvement over refitted PCA on **both** contour and shading RMS there, plus no landmark or contact regression. The blind four-way threshold is ≥4/5 correct per person. **Zero raters participated.** The labelled plate must stay out of that test.

For reproducibility run [replay.sh](replay.sh) from this directory. It uses the required single-core [launcher](cpu.sh) for each stage. To audit existing files alone, run `./cpu.sh verify_e02_likeness.py`. The final [metrics](metrics_e02.json), [scene checks](scene_check.json) and [seating manifest](v01/manifest.json) identify the delivered binaries by SHA-256. Earlier development logs describe intermediate meshes.

