# Directional light under the cedars

[Compare live and Cinema](../out/studies/shore-rgb-20261228/index.html) · [Production still](../out/studies/shore-rgb-20261228/wide.webp) · [Linear measurements](../out/studies/shore-rgb-20261228/scores.json) · [Experiment and replay](../out/studies/shore-rgb-20261228/README.md)

## What a leaf sees

A patch of sky on the creek side, a piece of red cedar on the opposite bank and a green frond overhead can all contribute light at one point. A four-bit visibility mask could tell a leaf that one of four sky rays was open. It discarded the colors of the three surfaces blocking the other directions. The earlier [North Shore showcase](../stdlib/lighting/patch_irradiance.wgsl) retained the RGB incident energy on either side and a first moment. The [previous live revision](2026-12-28_north_shore_light.md) recovered spatial variation along the plant.

The new live path keeps the sun and lantern separate. It measures skylight and one colored return from the actual forest, in world space.

1. [Direct light](../scenes/north_shore_v6/bake_direct.wgsl) measures visibility of the sun disk and nearby lantern. Twelve upper directions measure the sky. The first four RGB spherical harmonic coefficients approximate how much skylight reaches a surface that could return light to another point.
2. [Gather](../scenes/north_shore_v6/bake_light.wgsl) traces up to 48 directions from a shared chart vertex or a point along a curved stem. Solid surfaces skip the inward hemisphere. Leaf stations sample both sides. A miss uses Cinema's sky function. The nearest solid hit uses its material, chart coordinates, filtered pigment, transmission and interpolated direct light. The return is diffuse. Higher bounces and sharp caustics are outside this estimate.
3. [Shading](../scenes/north_shore_v6/cache.wgsl) interpolates signed coefficients on the receiving triangle and evaluates diffuse light separately at the detailed normal and its opposite. The coat and wet film filter a second set of 24 RGB9E5 sectors around their respective reflection directions. Directional sun and flame still go through the angle-dependent material evaluator. The stream bed and water reflection probes see the completed bake. Applying another contact multiplier on the bed would darken the same blocked directions twice.

The [generic quadrature and projection](../stdlib/lighting/directional_irradiance.wgsl) use the usual Lambertian SH convolution. Given a sample direction w, a unit normal n and t = dot(n,w), the normalized irradiance kernel through degree two is 1 + 2t + 15/8 (t² − 1/3). Its constant, linear and quadratic gains are 1, 2/3 and 1/4. The 48 directions use all signed permutations of three components with squared sum 1 and fourth-power sum 3/5. By symmetry they integrate all basis products through degree four exactly. A GPU check exercises those gains, both normal orientations and HDR packing. To run with the workspace GPU reservation use `tools/gpu_lock.sh tests/directional_irradiance.sh`.

## Two corrections after the first render

The [first version](../out/studies/shore-rgb-20261228/first/scores.json) measured shaded rock beneath moss shoots even where the live material represents the tops. The [measurement point](../scenes/north_shore_v6/stations.wgsl) now follows the coverage mask up to 14 mm above the substrate. This is the midpoint of the modeled 6–22 mm tuft range. The smaller tufts on the shrine use the same 47% scale as the geometry. The rock itself stays put.

The first render also showed an unusually bright creek bed. It accounted for absorption on the way to the eye and missed absorption on the way to the bed. With the same [32-sample reference](../out/studies/shore-rgb-20261228/32spp/scores.json), the creek-view water mean fell from 0.0669 to 0.0562 against Cinema's 0.0593. The stone mean rose from 0.0458 to 0.0671 against 0.0654. This compares live material masks. The path tracer can see a different object at a given pixel.

## Budget and limits

The [grid lookup](../scenes/north_shore_v6/incident.wgsl) counts 301,753 vertices across 18 chart families. The [address check](../out/studies/shore-rgb-20261228/addresses.py) verifies that every one of 1,046,136 corner references maps back to the expected chart. Another 26,624 locations follow the plants. Each of the 328,377 slots uses 64 bytes for direct illumination and 256 for the interpolated field, including alignment. Total allocated lighting storage is 100.2 MiB, up from 16.4 MiB. A conservative bound is 21,344,505 initial ray tests before skipping inactive sites, inward directions and distant lamp tests. A submerged ray that reaches the boundary adds one more traversal. The [raster vertices](../scenes/north_shore_v6/bake_vertices.wgsl) still occupy 32 bytes. Camera movement adds no scene rays. The coefficients, angular weights and radiance lookups add work at shading time.

The bake assumes fixed geometry, materials and lighting. Reload the scene when they change. The flame volume and water ripples still animate. The wet film can resolve broad changes with view direction. A narrow reflection can blur across sectors. Water keeps its higher-resolution probe maps. A submerged gather ray can bend at one water boundary or reflect internally. Its path through water absorbs light on the way in. The bed lookup also accounts for the return to the eye. The receiver keeps the original underwater direction for projection.

## Comparison with Cinema

The baseline is the four-direction version with the same canopy opening and four stations per sprig. Both live cameras and Cinema use the same procedural atlas, scene authoring, exposure and 43° projection. The [capture](../out/studies/shore-rgb-20261228/capture.py) reads scene-linear half-float RGB before display processing. Cinema accumulates 128 paths per pixel. Both 640 × 360 views have 230,400 verified sample counts and zero changes to live material ID or half-float depth. The live production frame matches the instrumented display byte for byte. Immediate repeats and a return from the 18° orbit also match exactly.

| Mean absolute error against Cinema | Earlier live | Directional RGB | Reduction |
| --- | ---: | ---: | ---: |
| Creek, individual pixels | 0.05172 | 0.04648 | 10.1% |
| Orbit, individual pixels | 0.05310 | 0.04741 | 10.7% |
| Creek, RGB averaged over 8 × 8 blocks | 0.03210 | 0.01980 | 38.3% |
| Orbit, RGB averaged over 8 × 8 blocks | 0.02903 | 0.01619 | 44.2% |

The [scorer](../out/studies/shore-rgb-20261228/score.py) averages each linear channel before taking absolute differences in the block comparison. This reduces the influence of path noise, aperture sampling, differences in silhouettes and small misalignments. The gain appears in 3,009 and 3,057 of the 3,600 blocks respectively. In the creek view, lantern pixel error drops 39%, stone 22%, timber 14% and fern 13%. Water improves by just 1%. The 32-sample comparison had water slightly worse. The sign changes as that noisy reference converges, so treat water as close to even. The live moss, beard and turf group is still dark. Its 0.0269 mean luminance compares with 0.1082 at the same Cinema pixels. The live path draws fewer individual shoots and those two cameras can hit different surfaces.

The [isolated controls](../out/studies/shore-rgb-20261228/controls.json) show what the colored bounce contributes. Keeping visibility and sky unchanged, zeroing the return from other surfaces raises the creek block error from 0.01980 to 0.02116. Turning that return back on adds a mean linear RGB of (0.00371, 0.00548, 0.00133). Rotating only the mirror direction by 18° at the same wet stone samples changes the reflected luminance by more than 0.001 at 2,826 of 3,109 points. The [analytic GPU test](../out/studies/shore-rgb-20261228/gpu-test.json) passes within 4.77 × 10⁻⁷ on Apple M4 Metal.

The two scene entry points pass Loft checks. Earley and llguidance both accept all four scene files. Scene WGSL validation reports zero errors and the same 35 binding-group advisories as the baseline. Standard-library and strict template checks pass separately. The repository-wide static check reached its ten-minute machine limit during the full grammar sweep. Full workspace gates and exclusive timing were not verified. These are shared GPU captures with a 50% reservation, two CPU cores and 1.2 GiB reserved. No FPS claim or frozen image approval is implied.
