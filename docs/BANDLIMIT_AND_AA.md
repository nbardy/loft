# Bandlimiting and anti-aliasing

Filter material detail at its pixel footprint. Sample visibility separately at silhouettes, thin strands, and depth boundaries.

## AA selection matrix

| Pipeline | Pick | Cost and quality |
| --- | --- | --- |
| Realtime or interactive | **8× Halton-jittered TAA** | One jittered sample per pixel per frame (**1.0×** scene sampling before history resolve). The eight-phase resolve gave the cleanest thin strands and diagonals. Reproject history and validate depth. |
| SDF or raymarched stills | **Edge-aware 4-tap RGSS** | [`shade_edges.wgsl`](../stdlib/render/shade_edges.wgsl) traces four rotated-grid taps only at flagged boundaries and shades interiors at the center. The raster shootout’s stencil implementation reached **38.13 dB** in one frame. |
| Dense triangle raster stills | **2×2 SSAA** | Render at `view * 2` and resolve 2×2 in HDR. A single vertex pass per draw covers all four sample sites. **Over 2.16× as fast** as four-pass stencil raster in the shootout (18.56 s vs 40.19 s, **37.30 dB**). |
| Fast silhouette polish | **FXAA 3.11** | [`agx_postfx.wgsl`](../stdlib/post/agx_postfx.wgsl) smooths visible edges. Use where subpixel strand coverage is unimportant. The isolated post pass added **0.12%** of raw frame time (9.3 ms). |
| Debug, AOVs, NPR, pixel art | **`aa_none`** | Keep one centered sample and omit AA passes for raw native output (**1.0×** baseline). |

The Leafy Golem shootout (`aa_shootout_metrics.json`, `66d908d9`) rendered 512² on Chromium WebGPU with the SwiftShader software adapter on an Apple M4 host. RGB PSNR uses the static eight-phase TAA resolve as the reference. [Scene](../scenes/leafy_golem_hero/main.loft)

## High-frequency detail filtering

These recipes target the companion `stdlib/textures/bandlimit_lod.wgsl` module. Use full pixel width `w = 2z·tan(FoV_y/2)/H`, with forward depth `z`, vertical FoV and image height `H` in pixels. Use that camera scale in a raymarch and across sprigs. For directional detail on one continuous surface, use the two same-surface Jacobian columns (`dpdx`/`dpdy` of position or chart coordinates in fragment shading). Avoid differencing across occlusions.

- **Raymarched SDFs and procedural materials.** Fade noise octaves with `bl_octave_weight`, filter directional waves with `bl_wave_gain`, and use `bl_sdf_bevel_lod` for shading-scale bevels. Keep the certified march bound and preserve the mean of nonzero-mean noise. With independent octave phases, accumulate rejected tangent slope covariance `C = ½Σ(1 − |H_k|²) g_k g_kᵀ` from gain `H_k` and slope amplitude `g_k`. Fold it once into perceptual `openpbr` roughness, `(r_p^4 + tr(C)/2)^(1/4)` clamped to the material range. This GGX width fit keeps distant stone and bark rough as resolved bumps fade.
- **Dense microgeometry and foliage.** Use `bl_chart_keep(w, L_sprig)` with the physical sprig width. Fade fine pigment toward the linear colony mean and sprig normals and self-shadowing toward the macro dome response. Retain colony-scale variation and shadows from external casters. Sample porous outline coverage against the background, including misses. This lets 30k+ moss sprigs read as a quiet velvety cushion at distance and stay crisp up close.
- **Opt out.** Set `strength = 0.0` for exact identity through the bandlimit path. Choose AA independently.
- **Cost.** `fbm_lod` skips subpixel octaves, which can pay for the filter or make it faster. Budget roughly 10–15 ALU ops for surface folding (estimated <0.05 ms). The shootout measured AA timing.
