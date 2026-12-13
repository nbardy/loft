# Bandlimiting and anti-aliasing

Filter material detail at its pixel footprint. Sample visibility separately at silhouettes, thin strands, and depth boundaries.

## AA selection matrix

| Pipeline | Pick | Cost and quality |
| --- | --- | --- |
| Realtime or interactive | **8× Halton-jittered TAA** | One jittered sample per pixel per frame (**1.0×** scene sampling before history resolve). The eight-phase resolve gave the cleanest thin strands and diagonals. Reproject history and validate depth. |
| Procedural fields with custom lighting or motion | **Adaptive space-time pairs** | Use `field_cinema` with `quality=1` for lookdev or `2` for film. Set a sample cap. See the field recipes below. |
| SDF or raymarched stills with visibility IDs | **Edge-aware 4-tap RGSS** | [`shade_edges.wgsl`](../stdlib/render/shade_edges.wgsl) traces four rotated-grid taps only at flagged boundaries and shades interiors at the center. The raster shootout’s stencil implementation reached **38.13 dB** in one frame. |
| Dense triangle raster stills | **2×2 SSAA** | Render at `view * 2` and resolve 2×2 in HDR. A single vertex pass per draw covers all four sample sites. **Over 2.16× as fast** as four-pass stencil raster in the shootout (18.56 s vs 40.19 s, **37.30 dB**). |
| Fast silhouette polish | **FXAA 3.11** | [`agx_postfx.wgsl`](../stdlib/post/agx_postfx.wgsl) smooths visible edges. Use where subpixel strand coverage is unimportant. The isolated post pass added **0.12%** of raw frame time (9.3 ms). |
| Debug, AOVs, NPR, pixel art | **`aa_none`** | Keep one centered sample and omit AA passes for raw native output (**1.0×** baseline). |

The Leafy Golem shootout (`aa_shootout_metrics.json`, `66d908d9`) rendered 512² on Chromium WebGPU with the SwiftShader software adapter on an Apple M4 host. RGB PSNR uses the static eight-phase TAA resolve as the reference. [Scene](../scenes/leafy_golem_hero/main.loft)

## Field cameras and motion

In [Serenity](../scenes/serenity/main.loft), [the portrait](../scenes/uruk_hai/main.loft) and [orbital flight](../scenes/orbital_burn/main.loft), change the live controls together. In a new scene pass a zero-argument function returning the quality number as the last argument to [field_cinema](../stdlib/render/field_study.loft). Omitting it keeps the original policy. See [renderer selection](ENGINE_SELECTION.md) for other geometry contracts.

| Intent | quality | samples | What runs |
| --- | ---: | ---: | --- |
| Existing captures | 0 | original setting | Fixed original camera pattern and lighting. |
| Inspect a light edit | 1 | 4 | Two probes, up to four. Keep the material, soft shadows, environment and reflected hit. Reuse clear cones only on compatible receivers. |
| Film | 2 | 8 or 16 | Two probes, then refine in pairs up to the cap. Recompute visibility and shade reflected surfaces with their local light response. |
| Matched control | 3 | 4, 8 or 16 | Same film lighting and sample locations as quality 2. Evaluate the full cap everywhere. |

The cap includes the probes. At one sample every mode uses the center. Prefer powers of two. A 16-sample control is useful for checking a change but can still miss highlights. Compare quality 2 and 3 at the same cap to isolate stopping error. Quality 1 also changes transport. A count reduction measures camera rays. It says little about time when a few pixels keep a whole GPU group busy.

### Writing another camera

Include [pmj02.wgsl](../stdlib/sampling/pmj02.wgsl) and [adaptive_film.wgsl](../stdlib/sampling/adaptive_film.wgsl). See [flight.wgsl](../scenes/orbital_burn/flight.wgsl) for the callbacks and the frame entry point.

- `filmSample(uv, seconds)` returns linear RGB, geometric normal, region, depth, footprint in the same units as depth and a refinement hint. Misses have zero depth and normal. A hint of one requests the cap. Pass only real surfaces to `filmPass`. Its near-miss test affects sampling alone.
- `legacyOffset(pixel, index, count)` defines the original fixed baseline. `filmIntegrate` takes a centered, Y-up coordinate in frame heights, inverse image height, time and shutter length in seconds, cut limits, cap (1–16) and quality. RGB is averaged in linear light. Alpha records the sample count before post processing.
- Keep visibility, subpixel material filtering and camera time separate. A camera cut clips the shutter. Animated geometry using lookdev reuse needs a conservative displacement coordinate in `fieldMotion`. Use quality 2 if a scene cannot supply one. Only set `opaqueKey` if a back-facing normal never needs direct visibility for transmission or subsurface shading.

The sampler checks differences in RGB, normal, material and depth. A ray that passes close to a surface before hitting another can also request refinement. The tests are heuristic. Two samples can miss a small highlight, and reusing the samples that decide when to stop can bias estimates. For final approval inspect bright tails, glints and silhouette crops against the fixed control. Keep history-based AA for a renderer with validated motion vectors.

See the [moving-edge study](research/ADAPTIVE_FIELD_FILM.md) for the exact coverage experiment, literature and limitations.

## High-frequency detail filtering

These recipes target the companion `stdlib/textures/bandlimit_lod.wgsl` module. Use full pixel width `w = 2z·tan(FoV_y/2)/H`, with forward depth `z`, vertical FoV and image height `H` in pixels. Use that camera scale in a raymarch and across sprigs. For directional detail on one continuous surface, use the two same-surface Jacobian columns (`dpdx`/`dpdy` of position or chart coordinates in fragment shading). Avoid differencing across occlusions.

- **Raymarched SDFs and procedural materials.** Fade noise octaves with `bl_octave_weight`, filter directional waves with `bl_wave_gain`, and use `bl_sdf_bevel_lod` for shading-scale bevels. Keep the certified march bound and preserve the mean of nonzero-mean noise. With independent octave phases, accumulate rejected tangent slope covariance `C = ½Σ(1 − |H_k|²) g_k g_kᵀ` from gain `H_k` and slope amplitude `g_k`. Fold it once into perceptual `openpbr` roughness, `(r_p^4 + tr(C)/2)^(1/4)` clamped to the material range. This GGX width fit keeps distant stone and bark rough as resolved bumps fade.
- **Rasterized SDFs, alpha-cutouts, and micro-relief (`stdlib/textures/micro_filter.wgsl`).** Never use hard binary `discard` (`alpha < cutoff`) on thin leaves, twigs, decals, or procedural edges. Divide signed field/alpha distance by its screen-space gradient via `mc_edge(x, bevel, scale)` (`smoothstep(-w, +w, x)` with `w = max(bevel, 0.5 * scale * fwidth(x))`) and output smooth premultiplied coverage or alpha-to-coverage. Measure surface pitch with `mc_pitch`, evaluate bandlimited relief with `mc_microrelief`, and fold rejected slope variance into roughness via `mc_fold_roughness`.
- **Periodic grids, chain-link fences, and vertical siding.** Avoid bare 1D box integrals (`iq_filtered_stripes`) past `0.5` cycles/px: a box filter has `sinc(f w)` sidelobes (`-21%` ringing around `0.7–1.8` cycles/px) that beat against the pixel grid as diagonal moiré. Attenuate periodic harmonics with the zero-sidelobe Gaussian kernel `bl_wave_gain(cycles, 1.0)` — or smoothly converge coverage to the exact mean duty cycle `fill` past Nyquist — so wires and battens stay crisp up close and dissolve smoothly at grazing distance.
- **3D raymarched detail volumes and baked textures.** Never sample a high-frequency 3D detail volume at hardcoded `textureSampleLevel(..., 0.)` across all distances, and never pass un-bandlimited noise through a fixed-width nonlinear `smoothstep` pore/density threshold. Build a Gaussian/Kaiser-filtered mip pyramid (avoiding box-mip ringing on sharp step stripes like barn battens) and sample at `lod = log2(footprint * texel_freq)`. Where a procedural detail layer stays analytic, damp sub-pixel fluctuations **100%** toward their exact mean (not partially), widen pore/density cutoffs by the ray-cone footprint (`bl_sdf_bevel_lod`), and converge sprig normals and roughness with `bl_canopy_converge`.
- **Dense microgeometry and foliage.** Use `bl_chart_keep(w, L_sprig)` with the physical sprig width. Fade fine pigment toward the linear colony mean and sprig normals and self-shadowing toward the macro dome response. Retain colony-scale variation and shadows from external casters. Sample porous outline coverage against the background, including misses. This lets 30k+ moss sprigs read as a quiet velvety cushion at distance and stay crisp up close.
- **Opt out.** Set `strength = 0.0` for exact identity through the bandlimit path. Choose AA independently.
- **Cost.** `fbm_lod` skips subpixel octaves, which can pay for the filter or make it faster. Budget roughly 10–15 ALU ops for surface folding (estimated <0.05 ms). The shootout measured AA timing.
