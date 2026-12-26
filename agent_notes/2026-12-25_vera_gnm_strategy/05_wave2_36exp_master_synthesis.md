# 05 — Wave 2 Master Synthesis: 12-Agent Swarm (36 Controlled Experiments) & 20-Lane Decision Matrix

**Date:** 2026-12-25  
**Roster:** 6 × Gemini Neon (High) (`lane01, 02, 05, 06, 09, 10`) + 6 × Gemini Helium (High) (`lane03, 04, 07, 08, 11, 12`)  
**Workspace:** All artifacts isolated under `/Users/nicholasbardy/git/loft/out/gnm_wave2/` (**0 LOC edited in `crates/`, `stdlib/`, `scenes/`, or `~/git/skyrim_max/`**).

---

## 1. Wave 2 Scorecard — All 12 Active Lanes (36 Experiments)

### Track I — Iterating Our #1 Winner (`exp06_loft_gpu`) to Hero Quality on Apple M4 Metal
| Lane | Model | Focus | Headline Verified Results | Key Visuals |
|---|---|---|---|---|
| **01** | Neon | **Hero Skin + 46-Region Zoning** | Live on M4 Metal @ 1024² at **`5.92 ms` p50 (169 FPS)**: 46-region tissue zoning (`3.10×` nose/forehead blood, `4.85×` pore gradient, `3.43 mm` thin cooler infraorbital under-eyes) + BioSkinRGB + **MRT diffuse/specular Burley SSS split** (sharp pores + smooth scatter) + battle-scarred Orc Hero. *(Visual critique: dial down vertical tooth craze-crack contrast ~60%.)* | [comparison_before_1a_1b_1c.webp](../../out/gnm_wave2/lane01_hero_gpu_skin/comparison_before_1a_1b_1c.webp) · [closeup_1to1_crops.webp](../../out/gnm_wave2/lane01_hero_gpu_skin/closeup_1to1_crops.webp) |
| **02** | Neon | **Live WGSL Contact & Rigid Stack** | Entire 3-pass contact stack (`rigid_se3` `0.020 ms` + `64-float` cornea eyelid LUT `0.045 ms` + rank-16 drape & analytic `sdRoundCone` tusk clamp `0.050 ms`) runs live on M4 Metal in **`0.116 ms` p50 (`0.071 ms` min!)** — verified via IEEE-754 GPU readback: **`0.0000 mm` tooth stretch, `1,666→0` cornea pokes (`0.11 mm` blink seal), `141→0` orc tusk pokes**! | [comparison_orc_snarl_closeup.webp](../../out/gnm_wave2/lane02_gpu_contact_stack/comparison_orc_snarl_closeup.webp) · [comparison_hero_sheet.webp](../../out/gnm_wave2/lane02_gpu_contact_stack/comparison_hero_sheet.webp) |
| **03** | Helium | **48k-Strand Groom on GNM** | **192k/192k roots & 1.34M/1.34M segments PASS** live Metal GPU audit across Human Neutral/Smile/Blink + Scarred Orc Snarl (`0/48,000` hairs inside scar core; eyelashes track blink `4.0 mm`!) at **`7.38 ms` p50 (~136 FPS @ 1024²; `5.14 ms` groom+shadows)**. *(Visual critique: soften orc temple braid stiffness & root patch.)* | [groom_hero_sheet.webp](../../out/gnm_wave2/lane03_gnm_groom/groom_hero_sheet.webp) |
| **04** | Helium | **`packed8` CSR & 100-Orc Live Crowd** | `packed8_005` (`3.68 MB`, `22.2×` compression) morphs 1 hero in **`0.110 ms` (3× faster, `41.2 dB` PSNR)**; morphs **100 unique 383-mode Orcs & Humans (`3.53M tris`) in 1 WebGPU dispatch in `3.45 ms` (`34.5 µs/head`; full shadowed 1600² frame `39.5 FPS`)**; entire 100-orc crowd + WASM+JS packs to **`5.79 MB` gz9** (`4.86 MB` single hero)! | [crowd_100_orcs.webp](../../out/gnm_wave2/lane04_100_orc_crowd/crowd_100_orcs.webp) |

### Track II — Nailing Image→Mesh → GNM Wrap → Detail Projection + BioSkin Inversion
| Lane | Model | Focus | Headline Verified Results | Key Visuals |
|---|---|---|---|---|
| **05** | Neon | **Differentiable GNM Invert + Protected ARAP Wrap** | Turned 3 messy dead AI statues (Orc Warlord, Goblin Shaman, High Elf; `678` non-manifold edges, fused mouths, unknown `(s,R,t)`) into clean GNM topology in `~7.7 s` (`1.8 s` Stage 1 Gauss-Newton + `5.9 s` Stage 2 Protected ARAP): **`0` non-manifold edges, `-48%` AI noise, open mouth/eyes intact, `2/2` rigid Orc tusks auto-fitted**, then animated all 3 (Snarl/Smile/Blink) with **`0.000°` tooth bend, `0.000 mm` cornea pokes, `0.000 mm` snarl/smile tusk overlap**! Confirms GNM human PCA loses `67.1%` facial / `77.8%` full-head non-human shape. | [pipeline_4col_clay_zebra.webp](../../out/gnm_wave2/lane05_diff_gnm_invert/pipeline_4col_clay_zebra.webp) |
| **06** | Neon | **Alt Math: Diffeomorphic ODE Flow (LDDMM/RK4)** | **Knockout math winner over ARAP & Biharmonic Cage:** **literally `0 / 35,324` flipped triangles** (`min det J ≥ +0.52`) across 32 mm Orc, **97 mm-eared Goblin**, and **86 mm-dome Alien** (ARAP flipped `2/9/15` tris with visible brow dimples & Alien crest spikes; tightened Biharmonic Cage inverted 3D space with `743` flips!). **Exact reverse-RK4 inverse `Φ⁻¹` hits `1.6e-8 mm`** (5th-order superconvergence!), transferring a 3D Orc scar cleanly to Human, Goblin, and Alien! | [diffeo_bakeoff_clay.webp](../../out/gnm_wave2/lane06_diffeo_flow_wrap/diffeo_bakeoff_clay.webp) · [exp6c_inverse_scar_transfer.webp](../../out/gnm_wave2/lane06_diffeo_flow_wrap/exp6c_inverse_scar_transfer.webp) |
| **07** | Helium | **Detail Projection & AI-Mush Denoising** | Wrapped GNM onto a messy 229k-tri AI orc (60 inverted self-intersecting defects + `1.5–4 mm` melted-clay mush + crisp brow/scar/warts) and ray-cast `1024²` UDIM 1001 maps (`7.9 s`). Blind **multi-scale anisotropic wavelet filter** cut face RMSE **`-51.3%`**, killed **`77.3%` of self-intersection spikes & `63.4%` of AI mush**, and boosted sculpt CNR **`2.7×`** (`9.37 dB`). | [proof_sheet_4panel.webp](../../out/gnm_wave2/lane07_detail_proj/proof_sheet_4panel.webp) |
| **08** | Helium | **Image→PBR → Editable BioSkin Tissue Space** | Residual-gated Gauss-Newton inverts `512²` UDIM 1001 RGB maps into `(melanin, blood, orc_chromo)` at `≤0.00001` RMSE (`0.55–1.13 s` CPU / `<2 ms` WGSL). Story edits (`burn`/`flush`/`cyanosis`/`aging`) beat naive RGB tinting across **all 16/16 skin×edit cases by `1.6×–245.1×` ΔE2000** (`dark_human | burn` `245×`, `olive_orc | burn` `18×`), with seamless `0.2 mm` close-up continuity. | [exp8b_story_edits_fair_vs_dark.webp](../../out/gnm_wave2/lane08_bioskin_inversion/exp8b_story_edits_fair_vs_dark.webp) · [exp8c_multiscale_continuity.webp](../../out/gnm_wave2/lane08_bioskin_inversion/exp8c_multiscale_continuity.webp) |

### Track III — Alternative Math, Hard Edge Cases & 20-Lane Triage
| Lane | Model | Focus | Headline Verified Results | Key Visuals |
|---|---|---|---|---|
| **09** | Neon | **Adaptive Lip-Collar Subdiv + Geodesic Parting** | **Closed the last Wave 1 geometric defect!** `+760` conformal tris (`+2.15%`, `0` non-manifold, `0` T-junctions, `0.00 mm` exact 383-mode inheritance) + intrinsic lip-crest geodesic parting across 9 orc×expression pairs (12/17/22 mm tusks): **flipped tris `7→0`, crumpled `0` (9/9 pairs!), dihedral p98 bend `52.25°→14.80°` (`-71.7%` drop!), max pen `0.008 mm`**. 2×2 ablation proved **both** subdiv and side-consistent parting are strictly required. | [exp9c_clay_zebra_comparison.webp](../../out/gnm_wave2/lane09_adaptive_lip_subdiv/exp9c_clay_zebra_comparison.webp) |
| **10** | Neon | **Alt Pipeline: Direct 2D-Concept Guided Search** | **Zero intermediate AI mesh!** From 3 concept views (Front, 3/4, Profile), **Hybrid Coarse → Analytical Gauss-Newton** recovers 32D Orc/Elf geometry in `4.3 s` to **`0.024–0.045 mm` 3D RMSE (`0.9995+` held-out `-55°` IoU — `38–72×` better than Coordinate search, `112–151×` better than CMA-ES!)** and jointly recovers BioSkin + scar (`0.4 mm / 0.15°`, `46.7 dB` held-out PSNR). | [hero_comparison_sheet.webp](../../out/gnm_wave2/lane10_2d_guided_search/hero_comparison_sheet.webp) |
| **11** | Helium | **Alt Skinning: LBS vs. DQS vs. CoR (WGSL)** | `loft wgsl-check`-verified all 3 Metal NaN-safe kernels (`<6e-5 mm` parity). At `65°` neck twist (`0` flips): **DQS** eliminates LBS’s `8.38 mm` (`15.6%`) candy-wrapper collapse down to **`-0.001 mm` (`100.1%` volume, `0 B/vert`, smaller `32 B/bone` palette!)**; CoR hits `99.6%` (`+0.80 mm`) at `12 B/vert`. **Winner: default `stdlib/` skinning to DQS.** | [twist_pos65_bakeoff.webp](../../out/gnm_wave2/lane11_cor_dqs_skinning/twist_pos65_bakeoff.webp) |
| **12** | Helium | **20-Lane Triage + MHR Neck Stitch + Auto-Match** | Verified MHR+GNM share `Y-up, +Z fwd` frames; Bram’s scarf hides a 40 mm C² collar cutting dynamic seam drift **`4.6×`** (`23.5→5.1 mm`). Zero-GPU geometric auto-correspondence runs in `0.39 s` (`14.6 mm` med overall, fails at `49–55 mm` on heavy orcs → exact bar DINOv2 must beat: `<10 mm` on heavy orcs). Produced full 20-lane rubric. | [exp12c_20lane_matrix.png](../../out/gnm_wave2/lane12_20lane_audit/exp12c_20lane_matrix.png) |

---

## 2. The Unified Winning Architecture (What Beat Everything Else)

Combining the clear winners across all **24 agents (48 experiments across Waves 1 + 2)** gives **one coherent, 0-LOC-in-`crates/` Loft Character & Creature Engine**:

1. **Two Complementary Ingestion Front-Ends (Zero Dead Statues):**
   - **Parametric / 2D Concept Art → Direct Guided Search (`lane10`):** Hybrid Coarse → Analytical Gauss-Newton recovers 32D shape + BioSkin + scar from 3 views in ~7 s to `0.04 mm` RMSE (zero messy mesh!).
   - **Bespoke / Wild Sculpt or Image→Mesh Statue → Diffeomorphic Flow Wrap (`lane05` + `lane06` + `lane07`):** Stage 1 GNM 253-PCA invert (`1.8 s`) → **Stage 2 Diffeomorphic RK4 Velocity-Field Wrap** (`0` flipped tris even on 97 mm Goblin ears & 86 mm Alien domes, with exact `1.6e-8 mm` inverse `Φ⁻¹`!) while protecting open mouth/eyes/teeth → ray-cast `1024²` UDIM 1001 displacement + **multi-scale anisotropic wavelet denoise** (`-77%` spikes, `-63%` AI mush, `2.7×` sculpt CNR).
2. **Offline Character Bake (Once per Character):**
   - Optional `+760`-tri **conformal lip-collar subdivision** (`lane09`) for tusked creatures (`0` flips, `-71.7%` dihedral bend!).
   - **Chronological Story Stack** (`exp09` + `exp05`): pure `face -> face` burns, slashes, horns (`0.000 mm` detach), and `BioSkin` tissue-space albedo inversion (`lane08`: `1.6×–245×` ΔE2000 over naive RGB!).
   - **Expression Transfer:** `v3` `expression_decoder_model.npz` directly on raw 383 v4 dims + Sumner–Popović Jacobian transfer + geodesic lip-parting repair residual (`exp03`, `exp04`, `lane09`) + `packed8_005` CSR (`3.68 MB`, `22.2×` compression).
3. **Real-Time Loft GPU Runtime (Native Metal/Vulkan + WebGPU/WASM — 0 LOC in `crates/`):**
   - `packed8` live 383-mode morph (`0.110 ms` hero / `3.45 ms` for **100 unique orcs** in 1 dispatch!)
   - **DQS skinning** (`lane11`: `0` neck collapse, `32 B/bone`)
   - **Live 3-Pass Contact Stack** (`lane02`: **`0.116 ms` total** — `SE(3)` rigid jaw/tusks `0.000 mm` bend + `64-float` cornea eyelid LUT `0` pokes + rank-16 elastic drape + analytic `sdRoundCone` tusk clamp `0` pokes!)
   - **46-Region BioSkinRGB + MRT Diffuse/Specular Burley SSS + Dual-Scale Pores/Gabor Langer Furrows** (`lane01`: `5.92 ms` / 169 FPS) + **48k-Strand Triangle-Bound Groom** (`lane03`: `+5.1 ms`, `0` hairs in scar!) + **Single-File WebGPU Bundle** (`4.86 MB` hero / `5.79 MB` 100-orc crowd gz9!).

---

## 3. Complete 20-Lane Final Verdicts

| Verdict | Lanes |
|---|---|
| **GO — Promote directly into `stdlib/` & `tools/loft-verify/`** | **L01** Hero 46-Region BioSkin+MRT Skin · **L02** `0.116 ms` WGSL Contact+Rigid Stack · **L03** 48k GNM Groom · **L04** `packed8` CSR & 100-Orc Crowd · **L06** Diffeomorphic RK4 Wrap (replaces ARAP for Stage 2!) · **L05** Stage-1 GNM Invert + Protected Oral/Eye Mask · **L08** BioSkin Tissue Inversion · **L09** `+760`-tri Lip-Collar Subdiv + Geodesic Parting · **L10** Direct 2D-Concept Hybrid GN Search · **L11** Default DQS Skinning · **L12A** Clothed MHR-Body + GNM-Head Neck Collar · **L16** Gzip `extras/loft-web/pack.py` (`4.86 MB` HTML!) |
| **ITERATE — High upside, polish 1 specific detail before promoting** | **L07** Wavelet Detail Projection (lower `hit_ndot` threshold `0.45 → 0.20` for steep nasal sidewalls) · **L12B** Auto-Landmark Init (add DINOv2/Diff3F to beat `49–55 mm` orc HKS failure down to `<10 mm`) · **L15** Audio → Raw-383 Speech Driver · **L19** Apache-2.0 Synthetic Face/Orc Dataset Generator |
| **DEFER — Wait for concrete scene demand** | **L13** Live GPU XPBD Soft-Tissue (keep offline `exp05` physics teacher for now) · **L14** FLAME↔GNM UV Transfer · **L17** GNM Head Prediction Temporal Video Pipeline |
| **KILL — Out of scope or dominated** | **L18** OpenRigLogic DNA Character Content (restrictive Epic license) · **L20** Full GNM Body Preview (wait for Google’s pose correctives or MHR-distill only when bare-skin full body is needed) · Biharmonic Cage Wrap (catastrophic 3D inversions) · Pure Global-Basis Tusk Distillation without analytic clamp |
