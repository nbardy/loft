# Epoch 3 · Ravine Loft

**Both CPU checks passed.** All 17 passes are deterministic, with 0 B workgroup memory, zero diagnostics and zero spatial warnings. The maximum is one reflected storage buffer per stage, three including Loft’s two fixed slots. No GPU commands ran. Scene changes are confined to [ravine_loft](../../../scenes/ravine_loft/), with zero changes to Rust or shared libraries.

## Staging and evidence

- The default camera aims at (.71, 2.63, −14.8). Slots 3, 4 and 5 hold anim, cam and lateral dolly, all defaulting to zero. The 3.14 m brink projects to (595.08, 347.47) and impact to (593.93, 465.19) at 720p. Launch speeds are −0.21 m/s vertically and +1.604659 m/s along Z for a 1.25 m throw in 0.778982 s.
- [Crown projection](../../../out/astra_4h_ravine_ns/epoch_3/ravine/crown.json) gives 9,780 sky samples behind the walls alone. Adding 180 sprays leaves 160 at anim 0. The conservative continuous wind bound is **280 / 307,200 (0.0912%)** with at least 160.30 px clearance above the fall envelope. The calculation uses ideal pixel centers and omits other occluders.
- [Bridge projection](../../../out/astra_4h_ravine_ns/epoch_3/ravine/aperture.json) finds a 24×16 rear-bank patch starting at (722,437) and passes both ±0.15 m dolly endpoints. Minimum pier separation is 1.63 m. Direct rays clear geology and 180 sprays. Other vegetation, PCF and water still need a rendered check.
- [Plant and contact replay](../../../out/astra_4h_ravine_ns/epoch_3/ravine/plants.json) predicts 1,188 of 1,228 moss shoots across 892 groups, including 196 feather shoots. All 72 cobbles use the exact banked triangle with 50.17–61.83% axial burial. Dry palms are 4/24, dry sword fronds 36/240. Inspect the pendant near (821,101) through (787,231). Counts use scalar CPU equations and can vary with f32 rounding.

## Schedule and budget

Eight on-load passes bake material pages, cache 86,185 solid records and 396 branch spans, inject donors, reduce, return light, gather and grow opaque flora. Crown opacity uses porous volumes at the branch tips. Four corners per pair allow 120 crown sprays, 128 rim sprays and 36 extra sprays on the six raised tips. All 198,632 rows are initialized, including rejected sites. The per-frame Wave dispatch uses 32×64 groups of 8×8. The other eight frame passes submit **1,739,724 vertices**.

| Draw | Vertices |
|---|---:|
| shadow_terrain | 509,952 |
| shadow_botany | 199,812 |
| sky | 3 |
| gorge_pass | 509,952 |
| botany_pass | 297,948 |
| water_pass | 194,310 |
| waterfall_pass | 27,744 |
| finish_pass | 3 |

[Budget and source hashes](../../../out/astra_4h_ravine_ns/epoch_3/ravine/budget.json) count every reachable file in full, including comments, with trimmed nonempty lines deduplicated once per scope.

| Scope | Files | Raw | Nonblank | Unique nonblank |
|---|---:|---:|---:|---:|
| Scene | 7 | 1,314 | 1,271 | 1,093 |
| Shared | 13 | 3,679 | 3,328 | 2,845 |
| Union | 20 | 4,993 | 4,599 | **3,934** |

At 1280×720, images including built-ins, one drawable and 1536² shadow cost 71,589,900 B. Flora costs 6,356,224 B. **77,946,124 B (74.335 MiB)** leaves 697,076 B to 75 MiB before allocator, staging, pipeline and auxiliary overhead.

## Reproduction and live gates

[WGSL receipt](../../../out/astra_4h_ravine_ns/epoch_3/ravine/wgsl_ravine_loft.json) and [offline f32 receipt](../../../out/astra_4h_ravine_ns/epoch_3/ravine/check_ravine_loft.json) both returned ok and exited 0. The four analytic receipts include their Python source.

```sh
target/lab/loft wgsl-check --forbid-holes --json scenes/ravine_loft/ravine_loft.wgsl
target/lab/loft check scenes/ravine_loft/ravine_loft.loft --offline --json --precision f32
```

The orchestrator still needs M4 Metal measurements for frame p95 ≤15 ms, gorge p95 ≤3.5 ms, physical residency, repeat hashes and the independent visual score. Check actual top-third sky and neutral pixels, signed HDR tags and final sRGB hues. The integer model gives 80–85.71° in shade and 78–85.71° in sun for chromatic living samples. Inspect cam 2 transmission and waterfall shimmer. Reflection traces the nominal ballistic strip while the visible three layers clip against Wave. Foam history starts at the mean-level landing.
