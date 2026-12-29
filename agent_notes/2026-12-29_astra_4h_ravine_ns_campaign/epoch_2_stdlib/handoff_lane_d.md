# Lane D · shoreline and water resolve

Frozen §2.4 checked against all 3 structs and 17 signatures. The fixture calls all 17. No GPU commands or scene changes. The numerical results below come from CPU equations, with half-rounded Wave coefficients and double-precision arithmetic. GPU imagery and timing remain unmeasured.

## Final CPU receipts

```sh
target/lab/loft wgsl-check --forbid-holes --json out/astra_4h_ravine_ns/epoch_2/lane_d/test_lane_d.wgsl
target/lab/loft check out/astra_4h_ravine_ns/epoch_2/lane_d/test_lane_d.loft --offline --json --precision f32
target/lab/loft wgsl-check --forbid-holes --json stdlib/materials/river_interface.wgsl stdlib/render/shore_resolve.wgsl
uv run --offline --no-project --no-cache python -B out/astra_4h_ravine_ns/epoch_2/lane_d/verify_lane_d.py
```

- Fixture WGSL passed 1/1, entries `seed`, `probe`, `screen`, no required features. Both standalone libraries passed 2/2 with zero entries.
- Fixture ABI `55190ace4d6ad0e46d81d317d1b42bd91e417b112ee591423afdfa194519feb3`
- Fixture body `54bc5a6ba787959606f3668779add1d9ac5f6080b5bf11e6a2a43ac1ea242a37`
- Offline f32 returned `ok: true`, exit 0, 26.75 ms, no diagnostics or warnings. Both `seed` (compute) and `probe` (render) reported `det: true` (2/2), 0 B shmem and 0 storage buffers. The new libraries contain no bindings, atomics, holes, screen derivatives, implicit LOD reads, reversed smoothsteps or unguarded normalizations.
- Python passed. Across 240 lens radii at 0°, 45°, 75°, 89° and 90°, maximum relative error was 1.88e−9. Across 10,000 even-node triangle queries, maximum error was 2.22e−16 m. Sampled coarse and conditional fine cover were 0.527120 and 0.482389, with roughness⁴ increments 0.003713 and 0.001958.
- Flat bed and lit vertical flank gave K=1, backlit K=0. Maximum absolute Jacobian error was 5.94e−7 over 4,608 entries, two sun directions, three depths and grades 0 and −0.022. F(1, 0.1, 0) was (0.02037273, 0.53984087, 1). For H=0.25, d=1, r=3, apparent Y was −0.14734100 m.
- The 3.14 m fall landed at 0.77898152 s. Reflected sheet age recovered at 0.47517873 s. Filtered ring pair error against 128 angles was 5.29e−18 and radial slope error was 1.54e−9.

| WGSL scope | Raw lines | Unique trimmed nonblank, including comments |
|---|---:|---:|
| river_interface | 243 | 208 |
| shore_resolve | 152 | 130 |
| New union | 395 | 334 |
| Union including unchanged creek_waterfall | 888 | 722 |

## Integration

- Use Wave origin at sample (0,0), pitch 0.05 m and even nodes for the 0.10 m mesh. Pass the local mean at the query point, interpolated on the mesh for `ri_level`. Caustic entry uses the local affine grade at the receiver. The scalar K leaves shadow visibility, foam transmission and receiver cosine to the scene.
- Bank gain is +0.14/−0.07 of the minor radius with a 22 mm crest cap. AO radius includes its entire penumbra. Apply `1 − 0.58 W` once. Meniscus slope is signed along increasing distance into the water.
- The 5 cm low-pass leaves ten nonzero M17 modes. Ten angular midpoints replace 128 over this band. The ABI supplies air and cover, so excitation is one with no separate young term. The signed cavity and jet use the local §4.2 profile. The lip spans world X. SSR alpha is confidence, waterfall Z is travel. Use the same physical range convention at every opaque writer.
