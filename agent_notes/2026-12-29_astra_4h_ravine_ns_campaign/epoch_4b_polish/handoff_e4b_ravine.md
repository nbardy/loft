# Ravine Loft · Epoch 4B

**Both CPU checks passed.** The [offline f32 receipt](../../../out/astra_4h_ravine_ns/epoch_4b/ravine/check_ravine_loft.json) reports 18/18 deterministic passes and no diagnostics or spatial warnings. At 1280×720 the resource inventory totals **77,307,404 B (73.726 MiB)**. The complete source union has **4,063 / 4,065 unique nonblank lines**.

No GPU commands ran. The score of 7.4–8.2, gorge median ≤3.0 ms and frame p95 ≤11.5 ms remain targets. The [4A measurements](../../../out/astra_4h_ravine_ns/epoch_4a/plates/GOAL_SCORECARD.md) were 4.46 ms for the gorge and 11.36 / 13.76 ms for the frame on uncontended M4 Metal. Compare the sum of mist and finish against the previous 1.58 ms finish, and compare botany and gorge together because reordering shifts work between them.

## Changes and CPU evidence

1. [Lighting](../../../scenes/ravine_loft/ravine_common.wgsl#L8) now scales fill by `0.28 * (0.40 + 0.60 * g.opening)` and lowers sky and recirculated donor contributions. Closed fill has 40% of the open amplitude. Exposure remains 1.08. The new stone colour and nap come from the [shared material revision](handoff_e4b_shared.md). There is no local rock brightening.
2. [Shadow filtering](../../../scenes/ravine_loft/ravine_common.wgsl#L93) takes nine depth comparisons per interior receiver on either bank. The separable quadratic spline preserved unit mass and first moments at all 257² subtexel phases tested in CPU arithmetic. [Botany draws first](../../../scenes/ravine_loft/ravine_loft.loft#L66) into the same depth attachment. [Moss coverage](../../../scenes/ravine_loft/ravine_gorge.wgsl#L260) uses rest retention, colony noise and moss height. Mixing reaches pure moss at 0.97, so skipping the mineral fetch above that threshold preserves the wetness input too.
3. [Foreground planting](../../../scenes/ravine_loft/understory.wgsl#L32) moves 32 sword ferns, 12 Asplenium rosettes and 12 vines onto the upper and lower boulders, charts 7 and 5. It redirects 800 and 640 moss tufts respectively and scales them 2.2×. The instance count stays at 4,912. The obtrusive rosette 322 now has scale 0.323 and a projected cam0 root near (135, 360). In a CPU projection of the rest triangles, 50 of 56 fern, rosette and vine roots landed inside the requested crop before occlusion, root burial and wind.
4. [The waterfall](../../../scenes/ravine_loft/ravine_water_and_post.wgsl#L177) is one 32×64 sheet sharing the rock's curved lip, discharge and reflected edge. A CPU sweep of 13 animation times × 33 fall ages × 641 horizontal positions gave a mean width of **0.949 m** at half the edge mask, with zero contribution at both mesh edges. The moving collar and advected foam cover the landing. The [mist pass](../../../scenes/ravine_loft/ravine_water_and_post.wgsl#L222) stores sun and sky coefficients, transmittance and metric range in Air. Its 24-step ceiling falls from 22,118,400 to 5,529,600 samples per frame. Finish reconstructs them with a depth-aware 3×3 spline. An isolated silhouette with no compatible sample keeps clear air.
5. [Water](../../../scenes/ravine_loft/ravine_water_and_post.wgsl#L89) reflects the same veil, a darker canopy and a single estimate of the golden shaft along the reflected ray. Shallow water preserves more red through the sand path. Stronger green transmission at depth, gentler wave slopes and a depth-gated four-neighbour filter keep the pool smooth without averaging across the banks.

## Verification and budget

```sh
target/lab/loft wgsl-check --forbid-holes --json scenes/ravine_loft/ravine_loft.wgsl
target/lab/loft check scenes/ravine_loft/ravine_loft.loft --offline --json --precision f32 > out/astra_4h_ravine_ns/epoch_4b/ravine/check_ravine_loft.json
```

Both exited 0 with `ok: true`. WGSL covered 19 entry points with zero holes and no required features. Body hash `f07438d0d64e99b3ded28cd4a347c4c14b8b57241d0e625a5f70c658f51949b1`. The schedule has eight on-load and ten per-frame passes, 0 B workgroup memory and at most two reflected storage buffers per stage, four including the two reserved slots. Source inspection found no constant arrays of structs, derivatives or atomics. The only constant arrays contain integer vectors and matrices. Native MSL compilation remains untested.

| Scope | Files | Raw | Nonblank | Unique trimmed nonblank |
|---|---:|---:|---:|---:|
| Ravine | 7 | 1,377 | 1,341 | 1,167 |
| Transitive library | 13 | 3,736 | 3,384 | 2,900 |
| Union including comments | 20 | 5,113 | 4,725 | 4,063 |

| Descriptor payload at 1280×720 | Bytes |
|---|---:|
| Built-ins, idle shadow pair and one drawable | 29,491,212 |
| Scene targets excluding SunShadow and Air | 32,301,056 |
| SunShadow 1664² depth32f | 11,075,584 |
| Air 640×360 rgba16f | 1,843,200 |
| Flora, 73,768 × 32 B | 2,360,576 |
| Instances, 4,912 × 48 B | 235,776 |
| **Total** | **77,307,404** |
| **Spare under 75 MiB** | **1,335,796** |

Air costs 1.758 MiB. Reducing SunShadow from 1792² saves 1,769,472 B, leaving a net increase of 73,728 B. The offline 2.48 MiB figure covers tables alone. The [campaign inventory](../../../out/astra_4h_ravine_ns/epoch_3/ravine/budget.json) counts all retained image scratch with no aliasing savings and excludes driver allocations, pipelines, uniforms, staging, queries and readback. Physical peak residency requires live measurement.

## Live acceptance checks

- **Cam0** — Compare with [approach.webp](../../../docs/ravine/figures/approach.webp). Target mean display luma 0.26–0.28 and p05 0.04–0.06. Inspect the two rock faces and frond silhouettes at x 0–460, y 290–720.
- **Cam1** — Check the near moss and sand for grid edges, shadow bias and leaf intersections during the dolly.
- **Cam2** — Check the lip, spray, mirrored streaks and whitewater at the waterline. Inspect the shaft for halos around fine leaves. A 24-step cam0 ray estimate above the lip at x 550–639, y 277–346 gave display luma 0.439 assuming a wall at z −17.3 m with 70% of the neutral background radiance fitted to 4A's 0.31. At 50% it gave 0.413. This excludes intervening geometry and is a sensitivity estimate only.
