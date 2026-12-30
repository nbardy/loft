# Adaptive sampling for procedural fields

The test scene combines brushed metal, tiny struts and engine light against a moving planet. A primary ray through open space and a coated surface have very different costs. The latter can execute a 218-step march, normal probes, two visibility queries, contact probes and a second march. Counting rays is useful for checking allocation. It cannot establish speed on a GPU.

## What is shared

[Field stills](../../stdlib/render/field_study.wgsl) and [flight](../../scenes/orbital_burn/flight.wgsl) now use the same [sampling code](../../stdlib/sampling/adaptive_film.wgsl) and [lighting](../../stdlib/render/field_transport.wgsl). The artist still supplies the shapes, pigment, world and any local radiance. The orbital camera owns the shutter, edits, wake and animated emitter. [North Shore](../ENGINE_SELECTION.md) has patch geometry, cutout queries, water transport, multi-bounce paths and accumulated exposures. Its running sums have different semantics from the estimates here. Substituting one camera's transport for the other requires an actual scene query adapter.

The optical response is evaluated on linear light, before bloom and display. Lookdev checks whether a clear key or rim path can carry across a small change of receiver. It measures the slack along each cone, accounts for changing light direction and blocker displacement, and tests material, both normals, view and local contact. It never chains reuse. These are estimates on an authored distance field. Film uses independent visibility, traces longer shadows on sharp reflected surfaces and calls the scene's local lighting at a reflected hit. That lets the visible reflection pick up the orbital bake. The bake still excludes the moving tail. Neither path recursively traces a five-bounce forest path.

## Sampling and error

A fixed cap of eight at 1440 × 624 issues 7,188,480 full camera samples. A two-sample minimum with fractions f4 and f8 receiving at least four and eight samples costs 2 + 2 f4 + 4 f8 per pixel. If both fractions are 0.2, the prediction is 3.2 samples per pixel. The flight camera also evaluates cheap star points at the remaining offsets on unobstructed sky. These do not repeat the march, surface lighting or weather. A fully covered disk, ring or moon disables that shortcut.

We tested layouts of eight opposite pairs in x, y and shutter time. A prefix of 2, 4, 8 or 16 fills every one-dimensional stratum. All 16 points also fill the 4 × 4 image cells. Pixel-dependent signs and axis exchange remain stable through motion. Opposite pairs integrate a linear gradient exactly before clipping a shutter at a cut. This lets refinement reuse every probe, with a single call site for a potentially large scene shader. A previous layout gave 0.13447 RMS error for a straight edge moving one pixel during the shutter at four samples. The revised layout scores 0.11297. Both preserve the first moment, so that invariant alone is insufficient.

The decision checks RGB range relative to local light, material changes, normal and depth jumps, grazing hits and increasing distance after a close approach. A step-only acceleration region never counts as a surface. Flight also flags the moving shock and raises the minimum for polished moving panels. An unobserved reflection can still escape the estimator. Data-dependent stopping may bias energy, especially for sparse events. Compare the pre-bloom energy, peak errors and consecutive frames against a fixed exposure. For animation, exercise each side of an edit separately.

## Isolated coverage experiment

Run `node tools/loft-verify/film-pattern.cjs`. For a straight edge, project the unit pixel and shutter onto the edge normal. The fraction covered is the CDF of three scaled independent uniform variables. Truncated simplex volumes give the exact answer, even at zero velocity. The sweep uses 64 angles, 128 offsets per angle, five speeds and all 16 permutations. The numbers are root mean square error in coverage on partially covered pixels. This tests the fixed prefixes, independently of the adaptive stopping rule.

| Travel in pixels per shutter | Previous rotated grid 4 | New 4 | New 8 | New 16 |
| ---: | ---: | ---: | ---: | ---: |
| 0 | 0.09099 | 0.08943 | 0.05990 | 0.03383 |
| 0.25 | 0.09139 | 0.08939 | 0.06147 | 0.04028 |
| 1 | **0.10537** | 0.11297 | 0.05923 | 0.04140 |
| 2 | 0.10102 | 0.09582 | 0.06258 | 0.03780 |
| 4 | 0.08781 | 0.08711 | 0.05433 | 0.03748 |

The original four-sample grid still wins near one pixel of travel. Retain that control. In film, refine hard material and coverage changes through the cap. The [browser study](../../scenes/orbital_burn/study.cjs) includes the previous orbital eight-sample renderer, lookdev, matched fixed and adaptive film settings. It measures error on uncompressed display pixels and reports the mean signed change in summed pre-bloom luminance. A fixed 16-sample control shares the prefix and can hide correlated errors. Review against an independently sampled control before extrapolating to other cameras.

## Moving chrome and wire

![A moving studio scene above a map of relative sample counts for eight settings](ADAPTIVE_FIELD_FILM.webp)

The upper row shows an emissive wire and two spheres under a moving camera. The lower row shows full sample count as white, scaled to each column's cap. The isolated [WebGPU study](../../tools/loft-verify/film-study.wgsl) calls the shipped sampler and field transport. Its distance function increments a counter for each actual query, including contact, shadow, normal and reflected rays. Chrome's SwiftShader CPU adapter evaluated one 160 × 80 frame with one pixel of travel per shutter. Run the following from the repo with Playwright and Chrome available.

```sh
agent-build --light --cpu-cores 2 node tools/loft-verify/film-study.cjs
```

| Mode | Mean full samples | Field evaluations | Linear RGB RMS error |
| --- | ---: | ---: | ---: |
| Independent 4 × 4 × 4 integration | 64 | 17,252,873 | reference |
| Lookdev, cap 4 | 2.220 | 705,418 | 0.04139 |
| Fixed 4 | 4 | 1,077,816 | 0.04002 |
| Adaptive film, cap 4 | 2.298 | 762,858 | 0.04020 |
| Fixed 8 | 8 | 2,157,570 | 0.01890 |
| Adaptive film, cap 8 | 2.717 | 1,078,139 | 0.02004 |
| Adaptive film, cap 16 | 3.775 | 1,869,875 | 0.01719 |
| Fixed 16 | 16 | 4,313,242 | 0.01598 |

At nearly identical field counts, adaptive eight halves the RMS error of fixed four. Fixed eight still wins on accuracy by about 6%. Adaptive sixteen improves on fixed eight with 13.3% fewer field queries. The reference is a finite product grid. It estimates coverage independently of the nested test sequence. The fixture uses a small analytic field and no weather or baked light volume. Its field counts cannot predict hardware time for a large sculpt.

The first version stopped after two centered samples when both hit the same thin emitter. The worst absolute channel error occurred at (78,25) and reached 1.556. The initial probe now checks a point 0.85 footprint widths behind the surface, reusing the ambient occlusion loop. An inconsistent region or insufficient interior depth requests full coverage. With an eight-sample cap this increased the work by 4,821 field queries and reduced peak error to 0.950 and RMS error from 0.02574 to 0.02004. Bright highlights on the metal still dominate the worst errors.

The [follow-up lighting study](ORBITAL_LIGHT.md) isolates light transport at fixed sampling and renders the actual flight background independently of the hull.

## What remains unverified

Chrome with SwiftShader created all ten WebGPU pipelines in the final orbital player. Earlier attempts to render the full procedural still and moving hull on that software adapter lost the device during the first buffer readback. The hardware job timed out in the queue before rendering. Full-hull image quality, temporal stability and GPU speed remain unmeasured. The Play button uses a separate mesh preview and cannot validate the procedural path. Use the [same-shot study](../../scenes/orbital_burn/README.md#compare-the-same-shot) on a hardware adapter to check glints, thin coverage, exposure and motion before choosing a production cap.

## Orbit-specific work

The fixed hull bake evaluates possible gather sites inside a box. The old dispatch launched 2,097,152 threads. Integer bounds from the cell pitch and center offsets select 282,720 possible sites. Rounding outward to 4 × 4 × 4 workgroups now launches 307,200 threads. All eligible cell indices and radiance packing survive. Outside the dispatch, an uninitialized zero and an empty flag of one both contribute no light. This change saves empty work on the initial bake only.

The sky and weather also have different frequency content. The weather detail chart repeats seven times in longitude. Its mip now uses that factor before clamping. On clear sky a quiet pixel can stop full shading at two probes and still integrate the sparse star term at the remaining offsets. This guards against dimming a star whose brightest contribution falls outside the pilot pair.

## Research choices

- [Hachisuka et al.](https://cs.dartmouth.edu/~wjarosz/publications/hachisuka08multidimensional.html) and [Meister and Hachisuka](https://jcgt.org/published/0011/03/03/) treat motion and other sampling dimensions explicitly. We kept the time coordinate and used a fixed-size local estimator to avoid rebuilding a global sampling structure on every camera cut.
- [Progressive Multi-Jittered Sample Sequences](https://graphics.pixar.com/library/ProgressiveMultiJitteredSampling/paper.pdf) motivates checking useful prefixes. The short, signed integer table here was selected against moving planar coverage. It is separate from Loft's scrambled Sobol implementation.
- [Adaptive Temporal Antialiasing](https://research.nvidia.com/publication/2018-08_Adaptive-Temporal-Antialiasing) uses selective rays with temporal history. The field cameras support independent frames and random seeks, so they make a fresh decision every frame. Use history where a renderer supplies validated motion and depth.
- [Enhanced Sphere Tracing](https://diglib.eg.org/items/8ea5fa60-fe2f-4fef-8fd0-3783cb3200f0) describes screen-space candidate selection. Here, the ratio of distance to projected footprint is used only to request another sample. It cannot manufacture a hit or change march step length.
- [Filtering Distributions of Normals for Shading Antialiasing](https://research.nvidia.com/publication/2016-06_filtering-distributions-normals-shading-antialiasing) motivates handling specular aliasing at the material level. For textures, preserve slope moments through minification. The orbital weather fix applies the chart repetition factor before clamping its mip level.
