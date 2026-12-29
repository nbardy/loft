# Lane C · Correlated material pages

Frozen §2.3 signatures and bindings. CPU validation passed. GPU readback, appearance and timing remain for integration.

| WGSL source | Raw lines | Nonblank | Unique nonblank |
|---|---:|---:|---:|
| `stdlib/materials/habitat_pages.wgsl` | 124 | 112 | 101 |
| `stdlib/materials/habitat_bake.wgsl` | 243 | 223 | 190 |
| Union, trimmed and deduplicated including comments | 367 | 335 | 289 |

## Integration

- Import `habitat_pages.wgsl` in the consumer. It imports the unchanged `wet_habitat.wgsl`. Bind the bake separately with group 3 slots 0–3 in order `RawOut, Raw, PigmentOut, ReliefOut`. Both on-load entries use 8×8×1 workgroups. Dispatch `hp_seed` at 160×32×1 and `hp_filter` at 250×34×1. The three RGBA16F targets total 11,325,440 bytes.
- Each 400×272 slot starts at (400·kind, 0). Sides 256, 128, 64, 32, 16, 8 have padded origins (0,0), (260,0), (260,130), (260,196), (260,230), (260,248). The filter reads Raw directly. M2 uses normalized heights and β=.59 for karst and moss, 2 elsewhere. Each texel stores the residual slope energy once in roughness⁴.
- Use a linear clamp sampler. Both maps together cost 2/4 bilinear taps per chart on a plateau/transition, 4/8 for two planes and 6/12 near a three-way tie. Use the shorter period for bark LOD. Slopes fade over 32–64 base texels per pixel. For wood, repeat a whole number of 0.512 m widths around the trunk with 1.024 m along the rest arc. Avoid applying analytic fibres again.
- `hp_habitat` follows `rs_moss_edge(...).x` with signed height above mean water. Supply unit directions, visibility-weighted incident sun, indirect irradiance and `ri_wet_shelf(...)` to `hp_lit`. Only indirect diffuse receives cavity AO. The coat uses a quarter of the substrate normal deviation.

## CPU receipts

```sh
target/lab/loft wgsl-check --forbid-holes --json stdlib/materials/habitat_bake.wgsl
target/lab/loft check out/astra_4h_ravine_ns/epoch_2/lane_c/test_lane_c.loft --offline --json --precision f32
uv run --offline --no-project --no-cache python -B out/astra_4h_ravine_ns/epoch_2/lane_c/verify_lane_c.py
```

All exited 0. Bake WGSL reported `ok=true`, checked 1, failed 0, entries `hp_filter` and `hp_seed`, no required features. The same WGSL check passed separately on the pure module and fixture draw root.

- Bake ABI hash `d1cf3d2ab34a35697ff4649eff179672842da5e1a6f0137df0ba3f0380f1dfae`
- Bake body hash `8f713cb1eca2644e571dd801de6fc3fcc3b0b07cd81861d9e83f6b8ae987dc8d`
- Offline f32 reported `ok=true`, 3 modules, no diagnostics or spatial warnings. Both on-load passes and the every-frame receiver reported `det=true`, `shmem_bytes=0`, `storage_buffers=0`.
- All 30 padded rectangles passed with 447,000 occupied texels per atlas, 10,200 exact gutter copies including corners, 97,000 unused texels, zero overlaps and zero out-of-bounds writes.
- CPU half-storage reference gave zero flat tilt and variance, maximum flat roughness error 0.00001659 and maximum sinusoid M2 error 0.00194720. Opposing four-texel stripes raised variance from 0 to 0.03971809 and roughness from 0.4000166 to 0.4617789 at levels 1–5. Unlit moss hues spanned 78.53°–85.41° across linear and sRGB samples. Opposing rakes passed. The normal-incidence coat reference peaked at 125.07663 for r=.06 and saturated wet albedo was 0.42× dry.
