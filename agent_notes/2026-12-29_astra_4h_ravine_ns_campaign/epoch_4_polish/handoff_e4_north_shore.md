# North Shore v7 · Epoch 4 handoff

[Scene](../../../scenes/north_shore_v7/north_shore_v7.loft) · [Offline f32 receipt](../../../out/astra_4h_ravine_ns/epoch_4/north_shore/check_ns_v7.json) · [Shared shader revision](handoff_e4_shared.md)

**CPU checks passed.** Both WGSL roots passed with holes forbidden. The linked scene returned `ok: true`, 18/18 deterministic passes, zero diagnostics, zero spatial warnings and 0 B workgroup memory. Peak storage is two reflected buffers plus two reserved group 0 slots. No GPU commands ran. Metal compilation, peak allocation, images and p95 remain unverified.

## Changes and evidence

- **Creek.** The cam 0 crater projects to boulder 4 at approximately (571,649). Its old crown was 7.1 cm above mean water. Moving the centre to −0.28 m puts the sampled crown about 10 cm below it. The old list had 12 positive radii. Removing this bow leaves 11 flat wake records. The smaller downstream toe deflects flow without foam. The 256×512 grid gives roughly 42,588 wet texels, 468,468 cheap bounds checks and 40,309 wake evaluations by scalar enumeration. The frame loop constructs no boulder arrays.
- **Riffles.** Wave stores moving foam, fresh foam and entrained air along the grade and wake shoulders. The two bubble meshes follow the same water triangles, at most 3 mm above them, with alpha at most 0.19. Refraction blends colour and optical path by hit confidence. A submerged centre hit shortens the fallback path. The shared wet shelf, pebble and SSR changes are linked.
- **Lighting.** Only the canopy field receives the π conversion. A scene-specific two-sided leaf model replaces the large legacy gorge shader import and its display hue tagging. It uses separate reflectance, transmission and cuticle response by species, age and tissue, with positive linear HDR throughout. The shared return includes solar bounce. Exposure and cameras are unchanged.
- **Forest.** Sixty mature forks and 32 young conifers support 1,104 cedar sprays and 856 redwood boughs. Eight near and 120 bank ferns give 128 rosettes. There are 96 seven-cane salal bushes, 24 alders, 12 vines and 80 fallen branches over needle duff. Rounded alder blades attach to tubular arms. Crown placements inherit the wind amplitude at their graft.
- **Granite.** Stronger fracture planes, mixed facet normals and damp pockets expose the flanks. An approximate area-weighted scalar sample of the upward, exposed chart nodes of stones 0–3 predicts 38%, 37%, 38% and 42% moss, rising to 60–68% on their upper faces. This estimate uses the chart geometry and habitat response with neutral page height. Screen coverage depends on projection and filtered materials. The rock and nurse-log rims have 1,408 candidate rooted tufts of three leafy shoots and one feather shoot each. Invalid seats collapse as a whole.
- **Shrine.** Four raised hips, stepped octagonal mouldings and chamfered square posts use faceted normals and warm granite with a 0.24–0.32 base tone. The wick has a 12-sample emissive core and depth-tested aura. Red source strength rises from 0.324 to 0.810 with finite-radius attenuation, soft post shadows and return from the lip onto the pedestal and surrounding moss.
- **Mist.** The 640×360 Air pass integrates 24 strata with no pixel hash. Finish reconstructs the two scattering terms with a depth-aware 3×3 filter. Thin silhouettes without a compatible sample get a full-resolution march.

## Budget at 1280×720

| Source scope | Files | Raw | Nonblank | Unique nonblank |
|---|---:|---:|---:|---:|
| Scene | 5 | 1,675 | 1,639 | 1,424 |
| Reachable stdlib | 13 | 3,089 | 2,791 | 2,384 |
| Union | 18 | 4,764 | 4,430 | **3,802** |

Trimmed nonblank lines were deduplicated across complete source files, including comments. The union leaves 263 lines under 4,065.

The [Epoch 3 descriptor inventory](../../../out/astra_4h_ravine_ns/epoch_3/north_shore/audit_ns_v7.json) contributes 70,344,716 image bytes. Air adds 1,843,200 B. Flora uses 126,792 × 32 B and PlantInst uses 5,000 × 48 B (0.229 MiB). Total **76,485,260 B or 72.942 MiB**, leaving 2,157,940 B below 75 MiB. This includes scratch, idle built-ins and one output. Driver heaps, pipeline caches, padding, captures, auxiliary buffers and extra drawables are outside this estimate.

The first 26,498 quads are unique. Another 5,200 stored quads form 136 prototypes. The five placement ranges and draw endpoints match the capacities. Beauty submits 215,498 botany quads (4.66× Epoch 3), shadows stop before moss at 153,546. Eight draws submit 2,964,270 vertices per frame.

## Verification and live review

```sh
target/lab/loft wgsl-check --forbid-holes --json scenes/north_shore_v7/world_passes.wgsl scenes/north_shore_v7/water_and_finish.wgsl
target/lab/loft check scenes/north_shore_v7/north_shore_v7.loft --offline --json --precision f32 > out/astra_4h_ravine_ns/epoch_4/north_shore/check_ns_v7.json
```

Match timestamps only to the ten `every_frame` labels in receipt order, starting with `waves` after eight load passes. On a clean M4 run check waves <0.25 ms, botany ≤2.2 ms and frame p95 ≤10–12 ms. Review all three cameras against the Epoch 3 plates and stock v6 for the 7.8–8.3 target. Check the cam 0 left trunk near 0.13 display luma and <2% black pixels below 3%, the submerged stone and creek transitions, cam 1 firebox visibility and leaf attachments, and cam 2 hill coverage, moving riffles and mist. Offline checks cannot establish these outcomes.
