# Light on the North Shore fern

[Compare the live shots](../out/studies/shore-light-20261228/index.html) · [Full image](../out/studies/shore-light-20261228/wide.webp) · [Measurements](../out/studies/shore-light-20261228/scores.json) · [Earlier diagnosis](2026-12-28_north_shore_diagnosis.md)

The fern left of the lantern is a useful test. The **scene** decides where sunlight can enter. The **renderer** estimates how much of that opening reaches the base and the tip. The **material** uses the leaf normal, thickness and absorption to decide how much reaches the eye. The original v6 frame loses information in the first two steps. The shader already had a thin-leaf model. Its pigment and tissue properties are unchanged in this revision.

| Previous live view | Revised live view |
|---|---|
| [![Creek before](../out/studies/shore-light-20261228/before.webp)](../out/studies/shore-light-20261228/before.webp) | [![Creek after](../out/studies/shore-light-20261228/after.webp)](../out/studies/shore-light-20261228/after.webp) |
| [![Orbit before](../out/studies/shore-light-20261228/beforeOrbit.webp)](../out/studies/shore-light-20261228/beforeOrbit.webp) | [![Orbit after](../out/studies/shore-light-20261228/orbit.webp)](../out/studies/shore-light-20261228/orbit.webp) |

## What the older scene got right

- [The showcase light bake](../stdlib/lighting/patch_irradiance.wgsl#L6) integrated 128 sphere directions and kept separate front and back irradiance, the dominant direction of brightness and the lantern's flux and direction. [Its raster shader](../scenes/north_shore_showcase/raster.wgsl#L89) let fine relief turn toward the bright side and used that direction for small shadows. The new v6 approximation retains four directional sky tests and evaluates both faces at the material normal. It does not reproduce the old full-color bounce or its 128-ray cost.
- [Reflections used the receiving triangle](../scenes/north_shore_showcase/raster.wgsl#L41). V6 now carries local triangle coordinates separately from texture coordinates, and camera, bed and probe hits use [one light evaluator](../scenes/north_shore_v6/cache.wgsl#L40). The two creek passes read completed lighting. The creek bed ignores the transparent boundary while searching for solid surfaces. In the previously missing strip along the bank, the fine soil sits above the coarse water sample, so the bake also searches upward there.
- The older renderer [lit the foam](../scenes/north_shore_showcase/raster.wgsl#L68), [sampled foam as a diffuse surface](../scenes/north_shore_showcase/transport.wgsl#L53) and [avoided applying contact shadows twice to clear water](../scenes/north_shore_showcase/present.wgsl#L20). Both v6 views now light foam. The live shader blends by foam coverage. Cinema chooses between foam and clear water and remaps the random variate inside the chosen interval.
- [The older path tracer](../scenes/north_shore_showcase/transport.wgsl#L8) explicitly sampled the bright sky as well as the lantern, combining those estimates with rays sampled from the material. That remains a useful idea for reducing Cinema noise. This change keeps v6's existing sky sampling strategy.

## What changed in the scene

I chose one warm opening over the rock and cooler fill on the banks. Its [position and size](../scenes/north_shore_v6/surfaces.wgsl#L35) live in world space. The sun direction is [shared](../scenes/north_shore_v6/types.wgsl#L8) by the shadow bake, the Cinema hint and the lighting calculation. The air uses six samples along each primary ray. It follows the creek and the broad opening. It approximates the shaft without tracing per-step shadows.

The [sprig cache](../scenes/north_shore_v6/bake_light.wgsl#L13) samples rings 1, 3, 5 and 7 on an eight-segment curved stem. Each leaf retains its attachment coordinate in the [prototype](../scenes/north_shore_v6/prototypes.wgsl), including when seen on a flat card or in reflection. Each [receiver](../scenes/north_shore_v6/incident.wgsl) decodes sky visibility **before** interpolation. Moss uses the triangle at its actual attachment. I also restored four-sided live branches and corrected the periodic selection of moss and litter candidates. Most detailed moss shoots still belong to the full scene only.

## What changed under controlled tests

Both columns below use the same new sun and exact first surfaces. The left column replays the prior rule of sampling 42 mm above the root. The right column interpolates four measurements along the stem. For each visible point the [diagnostic](../out/studies/shore-light-20261228/probes/measure.wgsl) calculates the fraction of the same four sun rays that escape. The table counts pixels where the cached fraction differs from that retest by at least 0.5. This isolates the lighting change from geometry and composition.

| View and visible group | At root | Along stem |
|---|---:|---:|
| Creek, fern | 40.88% | 10.91% |
| Creek, tree sprays | 25.27% | 13.10% |
| Creek, shrubs | 18.78% | 9.17% |
| Orbit, fern | 37.89% | 9.93% |
| Orbit, tree sprays | 27.08% | 14.42% |
| Orbit, shrubs | 21.05% | 10.03% |

The earlier 39.4% measurement used the previous sun direction. The comparable baseline with this sun is 40.88%. Mean absolute fern visibility error fell from 0.324 to 0.197 in the creek view. Accuracy remains limited by sampling four locations and four directions.

In the original [landmark crop](2026-12-28_north_shore_diagnosis.md) the fern-to-bark display luminance ratio changes from 0.80× to 4.35×. That measures the whole revision. The whole-frame mean fell from 0.0804 to 0.0571, so shaded banks are visibly darker. In the new [bank check](../out/studies/shore-light-20261228/probes/bed_check.wgsl) zero radiance samples fell from 1,094 in the initial revision to zero of 41,376 visible water pixels. The same check tested opposing leaf normals, an upward normal and the four sky channels' packing.

## Scope and verification

- Loft base `5bc5c4bb`, Apple M4, procedural materials, default 43° camera. Live 960 × 540 at 0 and 2.4 seconds plus a 1600 × 900 still. Rendered from the main checkout and verified byte-identical to the isolated change. Repeat and return-to-start frames also match. Cinema verified 8 samples at every pixel of a 640 × 360 frame. This is a smoke test and still noisy. Both entry points passed `loft check`.
- Existing four visibility slots and 32-byte raster vertex layout. No new live image targets or per-frame scene rays. At most 159,744 extra initial sun and sky tests for the plants plus nearby lamp tests. Four-sided branches add 6,720 quads and 0.82 MiB of stored vertices. One extra ordered dispatch for the bed. The scene now does more pixel work for sky weighting, card light lookup and mist.
- Shared GPU burst at 50%, two CPU cores and a 1.5 GiB reservation. No exclusive timing result. The workspace gate requires baseline binaries, pictures or a build log, and a timing margin. No frozen approvals were changed. The [scores](../out/studies/shore-light-20261228/scores.json), [scoring code](../out/studies/shore-light-20261228/score.py), [patch](../out/studies/shore-light-20261228/shore.patch), diagnostic entry points and captures are local workspace output.
- `tools/check.sh static` hit the machine's 10-minute job limit during the repository-wide grammar run. A separate run passed both parsers for all four North Shore v6 files. The scene WGSL preflight returned zero errors and 35 group-discipline warnings, the same count and category as the unmodified scene. Standard-library and strict template checks passed separately. The local comparison viewer was exercised at 390 and 1280 pixels wide.
