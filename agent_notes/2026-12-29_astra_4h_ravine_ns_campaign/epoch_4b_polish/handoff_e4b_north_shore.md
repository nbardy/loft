# North Shore v7 · Epoch 4B handoff

[Scene](../../../scenes/north_shore_v7/north_shore_v7.loft) · [Offline f32 receipt](../../../out/astra_4h_ravine_ns/epoch_4b/north_shore/check_ns_v7.json) · [Shared materials](handoff_e4b_shared.md) · [Epoch 4A audit](../epoch_4a_audit/opus_epoch4a_audit.md)

**Both CPU checks passed.** Both WGSL roots passed with holes forbidden and no required features. The linked scene returned `ok: true`, 18/18 deterministic passes, 0 B workgroup memory, zero diagnostics and zero spatial warnings. Peak reflected storage was two buffers per stage, four including the two reserved slots. Source review found no module-level constant arrays of structs containing vec3f. Matrix products use unpacked local vectors.

No GPU commands ran. Metal compilation, image quality, luminance, foliage coverage, peak allocation and timings remain unverified. The Epoch 4A profile was contended.

## Scene changes

- **Light.** Canopy cell opacity dropped from 0.295 to 0.19. Six maximally covered cells now transmit 28.2% of incoming light, up from 12.3%. The sun opening follows the riffle and extends to the right trunk. Fork headings, spray lengths and voxel cover use the same projected opening. A vertical opening admits diffuse sky. At 1 cm intervals along the mean creek centreline from z = −10 to −4 m, all 601 projected distances fall inside the 1.12 m clear region (maximum 1.073 m). This measures the canopy mask. Trunks, branches and stones still cast real shadows. Exposure stays at 1.42.
- **Plants.** Three staggered fans per original support vary their roll, droop and spread. Cedar and redwood tips transmit more light. Near salal, alder and fern blades shrink to 0.55× around their attachment points. The new bank plantings include 72 sword fern rosettes and 80 salal bushes, with roots on the bench, boulder 16 and the near stone shoulders. The 444 additional moss candidates favour the shrine and foreground rims. Failed habitat searches still collapse the whole tuft.
- **Shadows.** All in-map calls share nine depth comparisons weighted by a separable quadratic B-spline. The weights sum to one, including at a change of centre texel. Botany draws before terrain against the same depth buffer. The performance effect depends on early depth rejection.
- **Creek.** Five probes contribute colour and path length by confidence. The residual product of missed confidences weights the centre fallback. Hits must lie below the displaced water triangles. The old mean-level allowance could accept exposed rock, and the reflection search fades out at short range. The contact blend now returns to the already wet surface across at least 21 mm, including glints and foam. This diagnosis is based on source and the previous frames. No separate reflection or refraction images were captured.
- **Riffles and gravel.** Both foam layers advect at 0.43 m/s in creek coordinates. The primary lace stretches 6× downstream and scales foam alpha by at most 0.32. Bubble alpha peaks at 0.068. Sun and view extinction fall 22% through 0.36 m of vertical depth, about 13% at 0.45 m and return to the prior coefficients by 0.56 m. The scene uses a lighter slate multiplier on the darker shared granite to preserve wet cobble detail.
- **Lantern.** The warm granite base tone spans 0.26–0.34. The chamfers, flame integration, amber spill, reflection, aura and cameras are unchanged.

## Budget at 1280×720

| Source | Files | Raw lines | Nonblank | Unique nonblank |
|---|---:|---:|---:|---:|
| Scene | 5 | 1,806 | 1,769 | 1,537 |
| Reachable stdlib | 13 | 3,091 | 2,793 | 2,386 |
| Union | 18 | 4,897 | 4,562 | **3,916** |

The census follows every `use wgsl` and `//@import`, trims lines, removes blanks and deduplicates across complete sources including comments. The union leaves 149 lines below 4,065.

| Batch | First placement | Count | Quads each | First drawn quad |
|---|---:|---:|---:|---:|
| Cedar | 0 | 3,312 | 37 | 26,498 |
| Redwood | 3,312 | 2,568 | 25 | 149,042 |
| Sword fern | 5,880 | 1,536 | 36 | 213,242 |
| Salal | 7,416 | 1,232 | 45 | 268,538 |
| Moss | 8,648 | 1,852 | 44 | 323,978 |

The 136 prototypes still fit in 126,792 Flora rows with the unique geometry. Botany submits 405,466 quads (2,432,796 vertices). Its shadow draw stops before moss at 323,978 quads (1,943,868 vertices). All eight draws submit 5,126,670 vertices per frame.

**Estimated allocation is 76,749,260 B (73.194 MiB)** with 1,893,940 B free under 75 MiB. Authored images use 42,696,704 B and the [built-in inventory](../../../out/astra_4h_ravine_ns/epoch_3/north_shore/audit_ns_v7.json) adds 29,491,212 B. Flora uses 4,057,344 B. PlantInst uses 10,500 × 48 B, an increase of 264,000 B. The estimate includes bake scratch, idle built-ins and one native output. It excludes driver heaps, padding, pipeline caches, auxiliary buffers, captures and extra drawables.

## Verification

```sh
target/lab/loft wgsl-check --forbid-holes --json scenes/north_shore_v7/world_passes.wgsl scenes/north_shore_v7/water_and_finish.wgsl
target/lab/loft check scenes/north_shore_v7/north_shore_v7.loft --offline --json --precision f32 > out/astra_4h_ravine_ns/epoch_4b/north_shore/check_ns_v7.json
```

The visual targets remain 7.6–8.2 across the three views. Compare cam0 against 0.27 mean luma and 50–55% foliage, especially the right bank and creek at x 500–760, y 600–720. Check cam1 for an unobstructed firebox, carved edges and attached leaves. For cam2 aim for 0.21–0.24 mean luma with fewer than 5% of pixels below 0.03. Inspect the right trunk and the riffle at x 450–750, y 470–560. The main timing risks are the larger botany draws and nine shadow reads per illuminated mist sample.
