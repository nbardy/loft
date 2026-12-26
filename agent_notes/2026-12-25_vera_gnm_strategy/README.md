# VERA / `glslViewer` Audit, Google GNM Analysis & Character Frontier Strategy

> **Superseded as Master Entry Point:** See the newly organized, categorized master hub at **[`../2026-12-26_character_engine_master/README.md`](../2026-12-26_character_engine_master/README.md)** (Keep/Kill/Inspire Catalog, `stdlib/` vs. `experimental_lib/` Architecture, E0–E4 Engineering Execution Plan, and R1–R3 Frontier Research & SIGGRAPH Paper Plan). All 12 chronological documents below remain intact as the full primary archive.

**Date:** 2026-12-25  
**Scope:** Architectural audit of Patricio Gonzalez Vivo’s VERA / `glslViewer` MCP work vs. Loft, evaluation of Google’s Apache 2.0 **GNM** (Head, Body Preview, Prediction) vs. Meta **MHR** and Epic **OpenRigLogic**, and concrete integration + frontier research roadmaps.

---

## Documents in This Folder

1. **[01_vera_glslviewer_and_loft_tools.md](01_vera_glslviewer_and_loft_tools.md)**  
   Source-level comparison of VERA / `glslViewer` MCP vs. Loft (`loft-tools`, `loft profile`, `loft-web` WASM+WebGPU, Three.js shared-device interop), Codex 6.3 Astra adversarial review findings, and the tightened ~100 LOC tooling polish plan.
2. **[02_gnm_mhr_openriglogic_integration.md](02_gnm_mhr_openriglogic_integration.md)**  
   Technical breakdown of Google **GNM** vs. Meta **MHR v1 LOD1** vs. Epic **OpenRigLogic / MetaHuman DNA**, why GNM faces look dramatically better, what “Preview” means on GNM Body, and direct 0-LOC-in-`crates/` integration tracks into Loft.
3. **[03_frontier_research_training_and_inference.md](03_frontier_research_training_and_inference.md)**  
   Data reality (private scans vs. Apache 2.0 weights), MHR→GNM cross-model pose-corrective distillation, zero-scanner physics-distilled ML deformers, **non-human / orc / fantasy character transfer** using GNM’s 383-dim anatomical prior + Loft `VolField` sculpting + Continuum Materials, and batched native/WebGPU inference pipelines.
4. **[04_12_agent_experiment_results.md](04_12_agent_experiment_results.md)**  
   Wave 1 results (12 Neon+Helium experiments: live 249 FPS Loft Metal GPU GNM, empirical Jacobian failure order, 88% human-biomechanics proof, Kolmogorov $n$-width distillation finding, v3→v4 bridge, cheek-burn conflict physics, zebra harness, GNM X-Ray) + ready-to-send reply to Claude.
5. **[05_wave2_36exp_master_synthesis.md](05_wave2_36exp_master_synthesis.md)**  
   Wave 2 results (12 Neon+Helium lanes × 3 controlled experiments = 36 experiments + full 20-lane decision matrix): `0.116 ms` WGSL contact stack, 100-orc single-dispatch crowd (`3.45 ms`, `5.79 MB` gz9), Diffeomorphic RK4 wrap (`0` flips, `1.6e-8 mm` inverse), `+760`-tri lip subdiv (`-71.7%` bend, `0` flips), BioSkin tissue inversion (`1.6×–245×` ΔE2000), and direct 2D-concept guided search (`0.04 mm` RMSE).
6. **[06_next_sprint_aaa_skin_and_hair.md](06_next_sprint_aaa_skin_and_hair.md)**  
   **Owner direction & merge manifest:** Locked shape/engine stack from Waves 1 & 2, permanent GNM data traps, and prioritized AAA Skin / AAA Hair / Volumetric Lip objectives.
7. **[07_aaa_skin_hair_and_lip_plan.md](07_aaa_skin_hair_and_lip_plan.md)**  
   **Complete master execution plan (Phases A–E):** Plain-English BioSkin Inversion explainer, dedicated AAA Face Shader architecture (the 6 optical upgrades beyond Cycles Burley), two-stage skin pattern pipeline, AAA hair groom upgrade, Claude’s offline volumetric lip flesh physics, and strict visual/performance exit gates (`< 8 ms` / `≥ 125 FPS` @ 1024²).
8. **[08_PARTNER_HANDOFF_TO_CLAUDE.md](08_PARTNER_HANDOFF_TO_CLAUDE.md)**  
   **Complete Partner Handoff to Claude:** Everything built & profiled through the bald AAA skin sprint, exact index of all strategy & lane MDs, every verified side-by-side comparison sheet, exact GPU binary ABIs (`Rest`, `TissueZone`, `FaceAtlas`, `DrapeBasis`), and clean split for Claude’s offline volumetric lip flesh solver.
9. **[09_UNIFIED_HERO_AND_HAIR_ENGINE_HANDOFF.md](09_UNIFIED_HERO_AND_HAIR_ENGINE_HANDOFF.md)**  
   **Latest State-of-Work Handoff (Post-6-Helium-Agent Unified Hero + All 33 Claude Opus Review Fixes):** Verified metrics, post-review `2048² → 1024²` linear-SSAA renders & true 1:1 crops, honest diagnosis of why hair still looks wirey (`stdlib/groom/` is only 31 lines of additive OIT), and the concrete blueprint for porting a real Hair Engine.
10. **[10_ASTRA_ULTRA_ENGINEERING_REVIEW.md](10_ASTRA_ULTRA_ENGINEERING_REVIEW.md)**  
    **GPT-6.3-Astra (`--effort ultra`, 447k tokens) Chief Graphics Architect Review:** Brutal visual + engineering audit across all 4 renders & 13 source files — catches incompatible expression/jaw/Orc bakes (`5.09–9.52 mm` mismatch!), 96.8% buried lash roots, Python descending `smooth()` bug, 12-node Chiang grazing error (`-44.9%`), 1.379 furnace energy leak, and delivers a complete **20-pass, `<= 8` storage buffers, `9.48 ms` target** `stdlib/groom/` hybrid lock-interior + tiled deterministic K4 + Deep Opacity Shadow architecture (`0 LOC` in `crates/`).
11. **[11_ASTRA_ULTRA_FRONTIER_MATH_IDEAS.md](11_ASTRA_ULTRA_FRONTIER_MATH_IDEAS.md)**  
    **GPT-6.3-Astra (`--effort ultra`, 260k tokens) Eight Frontier Mathematics Bets:** Runs 901k-sample subpixel hair diagnostics, audits partner volumetric lip logs (10/15 cases had all-4-vertices-held inverted tets!), measures dark-skin BioSkin conditioning (`4,126×`), and derives 8 SIGGRAPH/TOG-grade math ideas with WGSL sketches and 48-hour falsifiers — led by **Analytic Projected Lock Visibility**, **Moving Incompressible Piola-Transported Contact Kernels**, **Exact Wrinkle Arclength + Arcsine Quadrature**, and **Directional Determinant-Constrained Finite-Strain Flesh**.
12. **[12_FINAL_OPUS_MERGE_GATE_REVIEW.md](12_FINAL_OPUS_MERGE_GATE_REVIEW.md)**  
    **Claude Opus Final 5-Lane Merge Gate Verdict:** Per-lane SHIP / SHIP WITH FIXES / HOLD verdicts across Astra `xhigh` Lanes A–C + Helium Lanes D–E, 7 P0 + 11 P1 exact line-level code/math bugs caught before integration, exact 7-buffer single-baker integration plan (`<= 8` storage buffers, `9.6 ms` target), and exact handoff instructions for sending Lane B’s Directional Determinant Flesh (`0` inversions, `15/15` volume) to `~/git/skyrim_max/`.

---

## Executive Summary (Headline Conclusions)

| Question | Verdict |
|---|---|
| **Integrate `glslViewer` into Loft?** | **NO.** Wrong stack (OpenGL GLSL vs. Loft’s `.loft` → WGSL/`wgpu`/compute/ray-query). Loft’s own `loft-tools serve` + `loft profile` is already further ahead. |
| **Adopt VERA’s MCP / `gsplat` / media layers?** | **NO** to `gsplat`, media/OSC/XR, `POST /benchmark`, standalone `POST /diff`, and in-process MCP. **YES** only to `changed_bbox` + metrics-only live `compare` on `POST /render` (~100 LOC in `tools/loft-tools/`), a 1-line unrounded `max_mae` fix in `diff.rs`, and documenting existing `gpu_ms`/`pass_ms` + `loft-web` WASM/WebGPU capabilities. |
| **Is Loft’s meta-engine ahead of VERA?** | **Yes—decisively** on compiler analysis, modern GPU compute/ray-queries, verification (`--blame-nan`, CPU twins, contention-guarded profiling), physics/motion/3D-audio `stdlib/`, and even browser WebGPU (`extras/loft-web` + single-file `pack.py` + shared-device Three.js interop). VERA only wins on legacy WebGL2/Raspberry Pi DRM reach and live media/installation I/O. |
| **Are agents actively using `loft-tools`?** | **Yes.** It underpins 5+ core skills (`loft-fanout`, `visual-studies`, `continuum-pbr-craft`, `multi-scale-material-study`, `sdf-character-craft`) and major pipelines (`fit_silhouette.py`, `ablation_runner.py`, `aaa_sculpt_loop.py`, `salt_maw/`, `audio_qa/`). |
| **What is Google GNM, and should Loft integrate it?** | **YES (high-ROI).** Apache 2.0 statistical 3D head (17.8k verts, 383 expressions, teeth/gums/tongue/multi-layer eyes, 7 UDIMs) + Body Preview (37.1k verts, linear PCA+LBS) + monocular video Prediction. Directly solves Bram’s biggest portrait gap (*face density + mouth interior*) with zero MetaHuman content-license restrictions and **0 LOC in `crates/`**. |
| **Can we beat Google/Meta individually without their private scans?** | **Yes, in targeted ways:** distill MHR’s Apache 2.0 body pose correctives onto GNM Body’s topology, train zero-scanner physics (FEM/XPBD) soft-tissue correctives, and use GNM’s 383-dim facial anatomy as a **transferable prior for orcs, elves, trolls, and stylized non-humans** paired with Loft’s procedural Continuum Materials and 48k-strand grooms. |
