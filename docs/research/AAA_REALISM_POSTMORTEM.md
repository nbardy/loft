# Loft v1.0 → AAA Realism Post-Mortem & Craft Principles

This document records the hard-won engineering and visual lessons from our multi-engine, multi-model benchmarks (Golem/Heron sculpt loops, 4-way Filament/MaterialX/PBRT/Apex shootout, Blind Blender Cycles vs. Loft v1–v4 forest showdown, and 8-lane stdlib expansion). **Every future Loft scene or `stdlib/` author MUST follow these rules.**

## 1. What We Proved With Hard Evidence

1. **BSDF equations are no longer the bottleneck.**
   Our 4-way side-by-side shootout (`scenes/meta_engine_shootout.loft`) proved `stdlib/materials/openpbr` and `stdlib/engines/loft_apex_merged` (white-furnace peak `1.0057`) already match upstream **Google Filament**, **MaterialX/OpenPBR**, and **PBRT-v4** on identical geometry. Do not spend hours tweaking GGX formulas when geometry, lighting, or micro-texture is the bottleneck.
2. **Real reference photos + domain algorithms/papers beat blind freestyling 10×.**
   Every major quality breakthrough came directly from studying real reference photographs and domain literature *before* writing WGSL (`LEAF_RENDERING_PAPER_STUDY.md`, `PROCEDURAL_NOISE_AND_MICROTEXTURE_STUDY.md`, Palubicki Space Colonization + Da Vinci Pipe Model + Lagae Gabor + IQ `noised`/curl/warp). Blind 1-shot `medium` runs without references consistently reverted to amateur toy geometry and 2003 PS2 lighting.
3. **Never ship `medium`-effort 1-shot lookdev or 1-directional-light debug shaders.**
   Even strong underlying geometry or acceleration structures (`tlas_blas` over 106k instances) look like 2003 debug renders under a raw 1-light shader with no soft sky IBL, multi-bounce GI, or AO. Always light showcases through our production engines (`realtime_aaa`, `cinema_pathtrace`, `studio_lookdev`).
4. **Why Blender Cycles beat Loft v4 on North Shore (5 exact, reproducible causes):**
   - **Subdivided & physically displaced 3D surfaces** (`21×21` displaced cedar bark with 10 cm ridges / 2 cm grooves, `8×8` displaced lantern, `5×5` displaced boulders + welded smooth normals) instead of coarse flat quads.
   - **3D folded, cambered, serrated, twisted leaf meshes** instead of flat 1-quad alpha cards.
   - **High-frequency micro-detail (4 seamless de-lit detail swatches + 4 chained micro-bump maps + wet dielectric coat)** resolving down to 1:1 pixel pitch, instead of blurry `4 mm/texel` macro bakes smoothed by low-spp denoising.
   - **Fine 3–5 mm multi-species 3D moss rosettes** (emerald + ochre-tipped) breaking every rock silhouette.
   - **True volumetric `IOR 1.333` amber-tannin glass water + 128 adaptive spp multi-bounce GI** (bouncing warm amber lantern light cleanly under rough stone eaves).
5. **The Universal Micro-Texture Rule (`0.2–5 mm` Scale):**
   - **NEVER stamp isotropic geometric primitives** (uniform round Voronoi dots, flat 2D Voronoi moss tiles, regular diamond bark hatching) onto a smooth base surface.
   - Real micro-structure (vesicles, cracks, fibers, pits) is **deformed by the exact same macro shear/stress/flow field** and continues smoothly down to sub-pixel Nyquist-filtered micro-normal and roughness contrast (`stdlib/noise/ridged_spectra`, `grad_deriv`, `curl_flow`, `tile_untile`).

## 2. Standard-Library Architecture (`0 LOC` in `crates/`)

- **Stage-0 Precompute Bakers (`stdlib/textures/`, `stdlib/materials/dfg_lut`, `stdlib/lighting/ibl_octa`, `stdlib/ecology/`):** Run expensive multi-pass physical simulations ONCE at startup (`< 20 ms`) into dense mipmapped channel packs, keeping warm frames `< 1 ms`.
- **Shared Core (`stdlib/materials/`, `stdlib/noise/`, `stdlib/botany/`, `stdlib/render/tlas_blas`):** Consumed identically by both engines.
- **Specialized Engines (only reuse what makes sense):**
  - **Real-Time AAA (`stdlib/engines/realtime_aaa.loft`):** Prefiltered octahedral IBL, Intel XeGTAO + bent normals, froxeled 3D shadowed fog, Dual-Kawase bloom, temporal SVGF (`< 16 ms`).
  - **Slow Cinema (`stdlib/engines/cinema_pathtrace.loft`):** PMJ02/Sobol, equiangular + ratio-tracking volumetrics, MIS multi-bounce path tracing, 5-pass split À-Trous + optional OIDN (`tools/loft-verify/oidn_denoise.py`), zero screen-space hacks.

## 3. Mandatory Visual Gate Before Merging Any Showcase
1. Inspect **both** wide framing AND a **1:1 native pixel crop** against real reference photographs.
2. Verify `loft check`, `0 LOC` in `crates/`, clean `git status`, and zero uninspected claims.
