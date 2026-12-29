# North Shore v7 · Epoch 3 handoff

[Scene](../../../scenes/north_shore_v7/north_shore_v7.loft) · [World WGSL](../../../out/astra_4h_ravine_ns/epoch_3/north_shore/wgsl_world.json) · [Water WGSL](../../../out/astra_4h_ravine_ns/epoch_3/north_shore/wgsl_water.json) · [Offline f32](../../../out/astra_4h_ravine_ns/epoch_3/north_shore/check_ns_v7.json) · [Budget, hashes and geometry estimates](../../../out/astra_4h_ravine_ns/epoch_3/north_shore/audit_ns_v7.json)

Both `wgsl-check --forbid-holes --json` invocations and the scene’s `check --offline --json --precision f32` returned `ok: true` and exited 0. **17/17 passes have det=true**, zero diagnostics, zero spatial warnings and 0 B workgroup memory. The maximum is one reflected storage buffer per stage, three including Loft’s two fixed slots. No GPU commands ran. Zero changes to Rust, shared libraries, v6 or Ravine.

## Composition and contact

- Slots 3 and 4 hold `anim` and `cam`, both defaulting to zero. The authored camera equations put the wick at (0.62135, 0.40143) and (0.56559, 0.40013) in cams 0 and 1. The nearest front post clears the ray envelope by at least 29 mm in both views, allowing 51 mm for stone and 61 mm for flame and sway. The cam 0 roof spans about 190 px at 720p. These calculations cover the posts only. Loft’s offline spatial camera is generic.
- The cam 0 fern root projects to (0.151, 0.740) and sets the 8.7 m canopy opening. The curved log descends along the left bank to (−2.08, 0.224, −5.58), about 28 mm below mean water at its axis. Cam 2 looks upstream past the shrine.
- `Rest` caches 58,856 positions with cover, normals and cavity. The four 72×20 boles, sixteen 24×10 boles and 24×24 log have separate caps. Six 32×20 stones use 19 side bands and one paired cap band. The 96 cobbles share the banked bed triangles, with 50.06–61.94% axial burial.
- `Flora` has 184,792 rows for 46,198 pairs. Its 36 forks carry 144 cedar and 144 redwood sprays. Eight near and 20 mid ferns have seven fronds each, one spent. There are 80 salal canes on 20 shrubs, eight alders and 12 vines. Scalar equations predict 600 accepted moss groups out of 602, with 898 leafy and 302 feather shoots. Metal rounding can change acceptance. The tail also allocates 127 twigs, 166 curled leaves and 48 blooms.

## Schedule and cost

Eight load passes seed and filter pages, build Rest and Flora, inject occupancy from solids and actual crown tips, reduce, return light and gather. Each frame updates one 256×512 Wave field and submits **1,195,818 vertices** across eight draws, including clipped candidates. The 1536² shadow excludes 1,440 flame vertices and stops after the vines. Moss, litter and flowers receive shadows. Water uses 12+4 HDR SSR, a depth-checked wick sample on miss, two 0.24 m spills and spatial AA. The finish writes linear RGB to hardware sRGB.

| Draw | Vertices |
|---|---:|
| shadow_terrain | 312,816 |
| shadow_botany | 180,432 |
| sky | 3 |
| terrain_pass | 314,256 |
| botany_pass | 277,188 |
| water_pass | 110,160 |
| waterfall_pass | 960 |
| finish_pass | 3 |

At 1280×720 the images cost 70,344,716 B including bake scratch, idle built-ins and one native color target. Flora adds 5,913,344 B. **76,258,060 B (72.725 MiB)** leaves 2,385,140 B to 75 MiB. This descriptor count excludes auxiliary buffers, allocation overhead, pipeline caches, captures and extra drawables.

| Scope | Files | Raw | Nonblank | Unique nonblank |
|---|---:|---:|---:|---:|
| Scene | 5 | 1,335 | 1,298 | 1,118 |
| Shared | 14 | 3,727 | 3,374 | 2,888 |
| Full union | 19 | 5,062 | 4,672 | **3,999** |

Counted every reachable source in full, including comments. Trimmed nonblank lines are deduplicated once per scope. Epoch 1’s working v6 comparators were 2,253 unique scene lines and 5,726 across its wider lexical union.

**Controller checks still open.** On Apple M4 Metal, verify 720p p95 at ≤11–12 ms and terrain ≤2.9 ms, actual peak memory and repeat hashes. Inspect the creek opening in cam 2, the eaves and ≥85% flame visibility in both close views, wet contacts and reflections, 78–86° live foliage, 1.8–3.2× fern-to-bark luminance and the 7.8–8.5 visual target against stock v6.
