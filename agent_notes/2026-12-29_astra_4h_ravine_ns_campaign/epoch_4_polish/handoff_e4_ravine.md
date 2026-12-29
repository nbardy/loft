# Ravine Loft · Epoch 4

## Art direction and predictions

- The pale waterfall is the focal point. The river leads to it through the gap between the near wall and the stone pier.
- The dark group is wet limestone and emerald foliage along the left wall and under the bridge.
- Midtones belong to the river, banks and overlapping ferns. The light group is the falling water, broken sun on sand and a few leaf edges.
- Sun from high camera right should graze the wet western shelves and reach the sand through breaks between bamboo crowns.
- The shaded pool mirrors the green canopy. The white thread of the fall should lose contrast with distance across the ripples.
- Pale sage backs and warmer olive tips separate layers of green. Tawny dead fronds repeat the sand colour sparingly.
- Keep roughly 40% quiet in the broad pool, deep recesses and mist behind the arch. Reserve fine silhouettes for the banks and crown.
- Preserve the camera, brink and plunge centres. Replace the wide curtain with four unequal runs spanning roughly 0.95 m.
- Target cam 0 mean display luma 0.25–0.28, under 5% below 0.03, left shade 0.10–0.22 and under 0.3% sky in the upper third.
- Predict 767,048 botany triangles, 4,912 placements and 73.66 MiB at 1280×720. The frame p95 budget is 15 ms on uncontended M4 Metal.

## CPU verification

**Both checks exited 0 and returned `ok: true`.** [Offline f32 receipt](../../../out/astra_4h_ravine_ns/epoch_4/ravine/check_ravine_loft.json) · [Scene](../../../scenes/ravine_loft/ravine_loft.loft) · [Shared changes](handoff_e4_shared.md)

```sh
target/lab/loft wgsl-check --forbid-holes --json scenes/ravine_loft/ravine_loft.wgsl
target/lab/loft check scenes/ravine_loft/ravine_loft.loft --offline --json --precision f32 > out/astra_4h_ravine_ns/epoch_4/ravine/check_ravine_loft.json
```

- WGSL passed for all 18 entry points with zero holes and no required features. Final body hash `1a6b5073513d9ffe6fd43a0d607a1abeb29d50b9f437ae12afd07929add44b05`.
- All 17 passes report `det: true` and 0 B workgroup memory. Eight run on load and nine per frame. No diagnostics or spatial warnings. The maximum of two reflected storage buffers plus the two fixed group 0 slots gives four.
- Source review found zero scene constant arrays of structs. The only imported constant arrays hold integer vectors and matrices. Plant transforms explicitly build a `vec3f` from the packed position components before multiplication. Decoded axes and normals are ordinary vectors. No derivatives, atomics or sign tags in scene code.
- No GPU commands ran. Offline validation cannot certify MSL compilation, actual residency, repeat hashes, frame time or visual quality. The offline camera block is generic. The projection calculations below use the scene camera.

## What changed

**Light and colour.** The normalized sun points along (0.32, 0.84, 0.44). The east wall recedes above the low ledges to let rays reach both banks. The original 180 crown sprays remain. The receiver combines directional sky, gently compressed shared bounce and warm green fill calibrated to an 18% grey card. The factor of π is applied at the irradiance boundary. Exposure remains 1.08. The scene drops live-sign encoding, decoding and hue locking. The leaf shader retains its two-sided transmission, with species, age, underside and direct light controlling tint.

**Stone and plants.** Curvature from four neighbouring surface nodes, slope, wetness and multiscale noise shape the moss. Retention ranges from 0.25 to 0.92 before habitat and waterline masking. Steeper mineral joints and the shared filtered moss material break up the surfaces. The original world-space fork and culm geometry uses the same attachment stations as the instanced sprays. A single on-load dispatch stores 9,284 unique world-space pairs and 9,158 reusable prototype pairs. Both draws use the same wind deformation. The shadow draw stops before the small moss tufts.

| Geometry | Placements | Submitted colour triangles |
|---|---:|---:|
| Unique branches, culms, crown, litter and blossoms | — | 18,568 |
| Near and middle sword ferns | 64 + 256 | 239,616 |
| Bird’s-nest rosettes and taro clusters | 128 + 144 | 54,592 |
| Divided palms, including 24 dry fronds | 160 | 28,800 |
| Hanging vines | 192 | 46,080 |
| Broadleaf and bamboo sprays | 448 + 320 | 38,400 |
| Leafy and feather moss tufts | 2,048 + 1,152 | 340,992 |
| **Total** | **4,912** | **767,048** |

Checked the ten draw ranges against their prototype strides, placement offsets and capacities. The first 213,028 pairs cast shadows. At 720p, the scene submits 4,811,964 vertices across the frame, including 1,278,168 in shadow botany and 2,301,144 in colour botany. The most significant timing risks are vertex expansion, foliage overdraw and the additional shadow comparisons.

**Falls, mist and water.** Four 12×64 strips leave the sampled ledge with different widths and folds. The pool carries a raised aerated collar, an advected foam history and expanding rings. A drifting volume replaces the splash sprites. The reflected veil uses the same strand envelopes over a nominal ballistic intersection, with softer edges as travel grows. SSR confidence blends into an olive-green reflection driven by canopy opening and bounce. A depth- and medium-aware 3×3 filter smooths distant reflections and the integration distance. The 24 midpoint samples use soft projected apertures in place of per-sample binary leaf shadows. Surface shadows use a 1792² depth map and a world-rotated 12-tap Poisson disk with bilinear comparison filtering near the sand.

## Bounds and budgets

- Cam 0 projects the nominal brink at (595.08, 347.47) and the landing at (593.93, 465.19). Across ±0.15 m dolly, the upper third has a maximum vertical rise of 0.556 m per metre upstream. At wall column 21 (Z = −14.555 m), rays still inside the gorge lie between X = −3.80 and +3.82 m including 83 mm of relief. Extrapolating to the rearmost face keeps them within ±4.62 m of centre, inside its ±6 m span. Their maximum height there is 13.98 m versus a minimum crest of 14.39 m. This predicts no direct sky through the top third in ideal geometry.
- Sampling 256 heights along each sun ray against the east wall triangles with 83 mm clearance reserved gave minimum horizontal margins of 1.36 m at the plunge, 0.71 m at the lip, and 0.36 m from (2.25, 0.18, −1) on the sandbar. Other plants and the bridge still cast shadows.
- The 512×340 Rest atlas has 87,040 records. Geology occupies indices 0–86,184 and branch spans occupy 86,272–86,667. The last partial workgroup is guarded.

| Scope | Files | Raw lines | Nonblank | Unique trimmed nonblank |
|---|---:|---:|---:|---:|
| Scene | 7 | 1,368 | 1,332 | 1,158 |
| Transitive standard library | 13 | 3,734 | 3,382 | 2,898 |
| **Union including comments** | **20** | **5,102** | **4,714** | **4,052 / 4,065** |

At 1280×720 the scene targets use 45,146,112 B. Built-ins and one drawable add 29,491,212 B under the Epoch 3 convention. Flora uses 73,768 × 32 B and Instances uses 4,912 × 48 B. The offline table total is 2.48 MiB. All descriptors together use **77,233,676 B (73.656 MiB)**, leaving 1,409,524 B under 75 MiB. This counts retained scratch without aliasing savings and excludes driver, pipeline, staging, readback and allocator overhead.

## Remaining live checks

Inspect cam 0 for shade detail, sky, the gap under the arch and sand shadows. Check cam 1 for moss scale and near leaf intersections, and cam 2 for strand origins, impact, reflection continuity and mist. Grade against [approach.webp](../../../docs/ravine/figures/approach.webp). The 7.8–8.5 score, display luma targets, actual Metal memory and uncontended M4 p95 remain unmeasured. Match timing labels to the nine every-frame passes only.
