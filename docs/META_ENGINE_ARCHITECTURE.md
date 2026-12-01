# Loft's three-stage meta-engine architecture

A scene chooses the cost of transport in its schedule. A bark atlas, branch radius or patch of wet stone has the same meaning under either renderer. A shadow decision, history sample or filtered highlight belongs to the engine that computed it.

```text
Stage 0   build / emit, on-load LUTs, retained atlas and geometry bakes
                               |
Stage 1   materials  +  textures  +  botany  +  ecology
                               |
Stage 2       realtime_aaa              cinema_pathtrace
              geometry buffers          world-space ray queries
              frame history             stationary HDR exposure
```

## Stage 0 · Bake camera-independent work

Loft evaluates `build` and `emit` into scene rows. An `on load` bake such as the 64 × 64 `DfgLut` tabulates view cosine and roughness once per load. The atlas baker runs GPU passes that erode a substrate, deposit pigment and relief, then derive tangent normals. Its readiness table retains the result across frames. These are different execution mechanisms within the same preparation stage. An atlas can be reused across shots while its material recipe, scale and seed match. Edits to those inputs require a fresh bake. [Texture baker package](../stdlib/textures/atlas_baker.loft) · [DFG bake](../stdlib/materials/dfg_lut.loft)

## Stage 1 · Share scene data and optical laws

The following matrix gives the producer, the reusable unit and the actual point of consumption. Package paths refer to the combined meta-engine tree. **Scene-bound** means that a scene adapter must bind the resource. Neither smoke scene implicitly loads a forest or material atlas.

| Producer and contract | Realtime AAA | Cinema path tracer |
| --- | --- | --- |
| `materials/openpbr` plus `DfgLut`. Linear parameters, prepared BSDF, solid-angle PDF and sampled throughput | Scene-bound. Geometry shading can use the evaluator and directional-albedo lookup. The realtime recipe accepts the resulting direct radiance and surface parameters. | Scene-bound for a custom transport pass. The supplied transport evaluates diffuse and isotropic GGX and uses the existing `materials/layers.wgsl` basis, Smith terms and VNDF sampler. Full OpenPBR transmission, sheen and coat require its evaluator **and** matching sampler/PDF. |
| `textures/atlas_baker`. `AtlasAlbedoAO` packs linear pigment + AO. `AtlasNormalRT` packs encoded tangent normal XY, roughness and thickness. `AtlasRelief` contains height, roughness and thickness. | Scene-bound at raster surface UVs. Material shading may use the AO channel. | Scene-bound at ray-hit UVs, using the same tangent convention and material channels. Visibility comes from traced rays. |
| `botany/colonization`, `pipe_model`, `branch_weld`, `frond_cards`, `micro_sprigs`. Crown topology, branch radii, seams, frond positions and sprig placement | Scene-bound. Draw the generated branches/cards and retain world normals and motion. | Scene-bound. Intersect the same geometry, or build an acceleration structure from it. The scene owns its two-sided and leaf-cutout intersection rules. |
| `ecology/surface_fields`. Wet film, pore water, sky openness, biomass, scour and tannin stain | Scene-bound inputs to pigment, roughness and placement. | Scene-bound inputs to the same material or density functions. Bounced and shadow rays evaluate the material at the point they hit. |
| Authored light position, intensity, environment and extinction field | Geometry pass supplies direct light. Octahedral IBL and froxel integration approximate environment and volume lighting. | Samples local lights in world space. Evaluates sky at ray escape. The supplied medium uses scalar extinction, RGB scattering albedo and an isotropic phase function. |
| Camera and display | Camera projects geometry. Reprojection, half-resolution lighting, SVGF and bloom are private to realtime. | Camera launches thin-lens rays. Sample count, linear lobe moments and five à-trous strides are private to cinema. Tone mapping follows reconstruction. |

A useful existing example of binding shared geometry is North Shore, whose raster and path scenes consume the same patch, hierarchy and habitat rows. [Raster scene](../scenes/north_shore_showcase/main.loft) · [Path scene](../scenes/north_shore_showcase/main_4k.loft)

## Stage 2 · Choose a transport schedule

**Realtime.** The geometry callback writes `AaaGuide` (world normal and ray distance), `AaaSurface`, `AaaDirect` and `AaaMotion`. XeGTAO derives visibility, octahedral IBL supplies environment lighting, SVGF reprojects indirect light and filters at strides 1, 2 and 4. The opaque resolve feeds froxel fog and Kawase bloom. Reprojection needs a valid previous camera and surface correspondence. [Realtime schedule](../stdlib/engines/realtime_aaa.loft)

**Cinema.** The camera intersects the focus plane and samples a disk in its lens plane. Each sample traces a bounded path through world geometry. At a surface, next-event estimation evaluates both diffuse and GGX for the selected point light. Continuation samples a lobe and divides by its selection probability. Subsequent emission, environment and scattering follow the first lobe into the film. The integrator uses Russian roulette for surface continuations starting at the third vertex and the scene supplies the maximum vertex count. [Cinema schedule and integrator](../stdlib/engines/cinema_pathtrace.loft)

The default scene supplies `scene_hit(origin, unit_direction, limit, shadow)`, `scene_material(id, point)`, `scene_sky(direction)`, `scene_light(index)` and `scene_extinction(point)`. A hit contains distance in metres, a world-space normal and a material ID. ID zero is a miss at `limit`. Light intensities multiply inverse squared distance. `scene_far` bounds a segment, `scene_light_count` is positive, and `scene_majorant` bounds extinction everywhere. A scene with bound geometry or atlases supplies its own `sample_pass` and declares those resources in `reads`. It can reuse the transport template and the film schedule. [Smoke scene](../scenes/smoke_cinema_pathtrace.loft) · [Scene contract in use](../scenes/smoke_cinema_pathtrace.wgsl)

### Samples and fog

- The sampler computes a 32-bit Sobol (0,2) pair and performs a nested Owen scramble on the 23 output digits used for a float. Pair 0 jitters the pixel and pair 1 samples the lens. Each vertex owns a block of four pair indices for light/distance, direction, lobe/roulette and a spare. A tiled void-and-cluster rank image supplies the two Cranley–Patterson translations. Exact dyadic stratification holds before translation. Each pixel resumes at its stored absolute index. [Sampler](../stdlib/sampling/pmj02.wgsl)
- For axial light projection `a`, perpendicular distance `D` and segment length `L`, sample the angle uniformly from `atan2(-a,D)` to `atan2(L-a,D)`. The density per metre is `D / (Δθ · (D² + (t-a)²))`. The shader evaluates the angular span with one two-argument arctangent. An exterior collinear light has a reciprocal-square inverse CDF. For an on-segment point singularity it declares a uniform proposal. [Distance sampler](../stdlib/lighting/vol_equiangular.loft)
- Equiangular next-event estimation multiplies local scattering by transmittance on both legs and checks world-space occlusion. Ratio tracking estimates transmittance with a Poisson process at rate `M` and factors `1 − σt(x)/M`. Delta tracking accepts real collisions with probability `σt(x)/M` for path continuation. The variable-length tracking stream is independent of the fixed dimension layout. A zero majorant denotes vacuum. [Volume transport](../stdlib/lighting/vol_equiangular.wgsl)

### Film, denoising and print output

Five persistent float4 rows per pixel hold diffuse RGB and its second luminance moment, glossy RGB and its second moment, base reflectance and roughness, specular reflectance and the bit-preserved unsigned sample count, and mean first-hit normal and distance. The film adds sample-weighted batch means. Camera or projection changes invalidate the exposure. Start a new exposure when changing geometry, lighting or the lens. A still accumulates successive dispatches at a fixed time on one loaded scene.

The denoiser divides each lobe by its own reflectance guide, floors small divisors, estimates variance of the mean, and suppresses isolated high-variance outliers. Each of five 5 × 5 B-spline passes writes both lobes at strides 1, 2, 4, 8 and 16. Depth, normal, reflectance and luminance control weights. Glossy support also narrows with roughness. `film(raw, filtered)` receives two linear HDR values after remodulation. The raw path estimate stays available for comparison. At 4K UHD the five film tables plus four RGBA32F wavelet targets occupy about 1.11 GiB before scene and runner resources. [Filter schedule](../stdlib/render/atrous_split.loft) · [Filter equations](../stdlib/render/atrous_split.wgsl)

For an OIDN print, read the film tables from the host after the last batch. Export three matching float RGB PFMs in bottom-up row order. Use `CinemaDiffuse.rgb + CinemaGlossy.rgb` for beauty, `CinemaAlbedo.rgb` for albedo, and `CinemaGeometry.xyz` for signed world-space normals. The swapchain holds display-graded pixels. The adapter accepts the linear files directly and reports which backend produced the output. When OIDN is unavailable it copies the HDR beauty exactly. [Host buffer export](../crates/loft-runner/src/interop.rs) · [OIDN bridge](../tools/loft-verify/oidn_denoise.py)

```sh
uv run --no-project python tools/loft-verify/oidn_denoise.py beauty.pfm albedo.pfm normal.pfm print.pfm
```

### Reproduce the lantern exposure

From the checkout root, place the prebuilt `loft` and `loft-tools` on `PATH`. Each graph step below adds eight paths at the same camera and writes the current exposure. Separate compile-time display overrides keep the raw and filtered runs on identical sample prefixes. At 3840 × 2160 set `film_pixels` to 8294400 for both display overrides.

```sh
loft check scenes/smoke_cinema_pathtrace.loft
work=$(mktemp -d)
uv run --no-project python - "$work" <<'PY'
import json, sys
from pathlib import Path
work = Path(sys.argv[1])
scene = Path("scenes/smoke_cinema_pathtrace.loft").resolve()
steps = []
for name, raw in (("raw", 1), ("denoised", 0)):
    for batch in range(8):
        steps.append(dict(id=f"{name}_{batch}", tool="render",
                          after=[steps[-1]["id"]] if steps else [],
                          args=dict(t=0, size="768x496", set={"raw_film": raw},
                                    out=f"{name}.png")))
(work / "graph.json").write_text(json.dumps(dict(scene=str(scene), out_dir=str(work), steps=steps)))
PY
loft-tools run "$work/graph.json"
cwebp -q 95 -m 6 "$work/denoised.png" -o "$work/denoised.webp"
```

The scene models a visible wick and a point-light proxy. Side shutters shape the shafts, the wet floor reflects the lamp, and distant emissive geometry produces the bokeh. Filtered stills are biased reconstructions. Numerical comparisons of transport use the raw film. [Licenses and research credits](../stdlib/THIRD_PARTY_LICENSES.md)

### Verification on Apple M4 Metal

| Check | Observation |
| --- | --- |
| 64-spp lantern proof | Two 768 × 496 views at one camera and exposure. The raw and filtered panels each integrate eight batches of eight camera paths, with five vertex slots per path. |
| Progressive indexing | At 240 × 160, one 64-path dispatch and eight 8-path dispatches produced byte-identical raw display pixels. Moving the camera after 512 spp produced the same next frame as a fresh exposure at the new camera. |
| Reconstruction | Against a 512-spp raw reference at 240 × 160, RGB RMSE on the 0–255 display scale was 16.44 for the raw 64-spp image and 13.15 after filtering. The reference includes the tested 64-spp prefix. |
| Sampler and tracking math | A CPU check found one sample per dyadic elementary interval at 4, 16, 64 and 256 points for four dimension pairs, including an offset of 65,536. For a sinusoidal extinction field with analytic transmission 0.43171, 100,000 trials gave 0.43183 with ratio tracking and 0.43017 with delta tracking. |
| Offline bridge | On a noisy float fixture with mean radiance 3.00, OIDN CLI 2.5.1 and Python `oidn` 0.2.1 both preserved HDR range and reduced standard deviation. With neither installed, the output matched the input beauty byte for byte. |
