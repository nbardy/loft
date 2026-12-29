# Lane B · Voxel canopy transport

CPU checks passed. No GPU commands ran. The two new modules use the frozen §2.2 ABI and call the unchanged `ravine_merge_octant_12path`.

| WGSL source | Raw | Nonblank | Unique nonblank after trimming |
|---|---:|---:|---:|
| `stdlib/lighting/canopy_grid.wgsl` | 82 | 72 | 63 |
| `stdlib/lighting/canopy_bake.wgsl` | 113 | 105 | 91 |
| Deduplicated union | 195 | 177 | 151 |

## Integration

- Import the pure grid in the site shader. Bind the bake separately. After injection, dispatch `cg_reduce` at 24×15, then `cg_return` and `cg_gather` at 48×60 each, all on load. Five RGBA16F targets use 6,082,560 bytes. The reader uses four level-zero bilinear taps inside and none outside.
- Inject premultiplied linear RGB and opacity. The ABI has no separate emission channel. Per channel, excess above alpha passes through as emission. Values up to alpha receive the mean of eight upper rays and the zenith proxy. The caller applies receiver albedo once.
- The prescribed eight directions average (0.04884446, 0.5, 0.01890360). A fully clear dome uses the analytic moment (0, 0.5, 0) to match the exterior. Partial openings retain the raw mean of T·d. DDA skips self and zero-length crossings, with 184 fine or 92 coarse crossings at most.

## Reproduce from the repository root

```sh
target/lab/loft wgsl-check --forbid-holes --json stdlib/lighting/canopy_bake.wgsl
target/lab/loft check out/astra_4h_ravine_ns/epoch_2/lane_b/test_lane_b.loft --offline --json --precision f32
uv run --offline --no-project --no-cache python -B out/astra_4h_ravine_ns/epoch_2/lane_b/verify_lane_b.py
```

All exited 0. WGSL reported `ok=true`, 1 checked, 0 failed, all three entries, no required features.

- ABI hash `6671b0b48e37a4a497fd04b2549bb46556565714bfbfb7af14eb09e51f694482`
- Body hash `3c6ee0d3432de541183dd7e65e3ba34055231715029816782e5cf53494cd1246`
- Loft offline f32 reported `ok=true`, 5 modules, no diagnostics or spatial warnings. The four on-load compute passes (`inject`, `reduce`, `return_light`, `gather`) and the every-frame `receiver` draw all reported `det=true`, `shmem_bytes=0`, `storage_buffers=0`. Loft validated active resources and aliases. Python also verified group 3 slots 0–6 in order, `Vox, CoarseOut, Coarse, ExitantOut, Exitant, BounceOut, OpeningOut`.
- The CPU reference passed 184,320 fine and 23,040 coarse address round trips, every child offset and 2,368 tiled ramp samples. All 256 octants passed with maximum RGBA16F error 0.000162761. Slab and checker alpha were 0.66650390625 and 1.
- Empty gave Bounce (0,0,0,1), Opening (0,0.5,0,1) and sky +Y/−Y of 1/0. Closed gave zeros. Moving the roof below raised opening from 0 to 1. Green and equal-luminance grey walls gave identical Opening bytes `d3b05835802ec038` and visibility 0.57861328125. Green excess G−(R+B)/2 changed from 0 to 0.1317291259765625. Emission, donor cutoff, transmittance cutoff and tied faces also passed.
