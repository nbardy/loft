# Key Research & Engineering Threads — Continuation Playbook

**Date:** 2026-12-26  
Every surviving thread from our 28-agent expedition is logged below with its **exact current state**, **live files/worktrees**, **next 2 concrete steps**, and **hard kill-gate** so future sessions can pick up any thread cold with zero rediscovery.

---

## Thread 1 — Scale-Consistent Non-Gaussian Continuum Appearance (SIGGRAPH Paper #1 + Immediate Loft Stdlib Upgrade)
* **Core Assets:**
  * Theory & `f64` oracles: [T09](notes/T09_impulse_glints_and_height_occlusion.md) (`verify_T09_impulse_occlusion.py`), `scratch/math1_kac_rice/KAC_RICE_THEORY.md`, `scratch/math2_nongaussian/DERIVATIONS.md`, [T03](notes/T03_bioskin_chromophores_and_awd_sebum.md), `scratch/adv1_destroyer/`, `scratch/adv3_energy_audit/`.
  * Live Metal prototypes in isolated `share` worktrees (0 LOC in `crates/`):
    * Eng-1: `subagent-Continuum-Anisotropic-1-Jet-Engineer-self-ac9dcc9e` (`stdlib/materials/continuum_aniso_1jet.wgsl` — `+0.13 to +0.49 ms`, `0` extra VRAM).
    * Eng-2: `subagent-Geometry-Driven-Glint-Engineer-self-9648f70c` (`stdlib/materials/glint_geom.wgsl`).
    * Eng-3: `subagent-GPU-Cost---Speed-Benchmarker-self-4dedaa79` (`stdlib/materials/continuum_fast_glint.wgsl` — `5.1×–34.3×` dynamic ALU speedup).
* **Next Concrete Moves:**
  1. **Land the stdlib upgrade (`0 LOC` in `crates/`):** Fix Adv-3's 16 bugs in `glint_ggx.wgsl`, `continuum.wgsl`, `continuum_granite.wgsl`, `continuum_bronze.wgsl`; swap `openpbr.wgsl:300` 128-sample `op_aniso_dfg` for 1-tap `DfgLut`; add 1-`f16` $\tilde{\alpha}_{\text{BW}}$ + 1-`f16` $\operatorname{Corr}(h,\|\nabla h\|^2)$ + Math-1's $O(1)$ reciprocal glint multiplier + T09's Volterra–Smith `G1/G2` & blind 2-component inversion.
  2. **For Paper #1 Strong Accept:** Add multi-bounce cavity interreflection ($R_{\text{multi}}$) to T09's Volterra–Smith $G_2$ so white-furnace holds at `rms > 0.7`, and render a `0.2 mm → 20 m` animated Metal zoom comparison vs. 4096-spp microgeometry GT, Deliot–Belcour '23, Chermain '21, and Wu '19.
* **Kill Gate:** Must hold `< 1%` linear dome drift across `0.2 mm → 20 m`, `0.000` reciprocity, `≤ 1.05×` Metal ms vs current Continuum, and beat 16× aniso LEADR + Deliot–Belcour on both visual error and frame time.

---

## Thread 2 — Real-Time Silky Hair Engine (`K=8+Tail` + `PKM-DS` + Cosserat Grooms) (HPG/I3D Paper #3 + Vera GNM #1 Blocker)
* **Core Assets:** [T05](notes/T05_hair_kbuffer_tail_and_dual_scattering.md) (`verify_T05_hair_tail_closure.py`), [T06](notes/T06_procedural_grooms_cosserat_and_fields.md) (`verify_T06_cosserat_curl.py`), `stdlib/materials/hair_marschner.wgsl`, `stdlib/motion/cosserat.loft`, `stdlib/groom/curve.wgsl`.
* **Next Concrete Moves:**
  1. **First (Claude's diagnostic check in `16_TRIPLE_A_MAP.md`):** Render ONE slow reference portrait of current `Groom_human_v2.bin` thinned to `0.07 mm` with exact sorted `over` to isolate shape vs. renderer faults.
  2. **Build `stdlib/groom/` (`0 LOC` in `crates/`):** Implement T05's 7-pass `@compute` tile-binned `K=8 + laplace_3b / mboit_4pow` rasterizer + `64³` `HairVox` `PKM-DS` dual scattering + Gaussian ribbon AA + 1-jet Frenet curvature broadening (`3.3–5.9 ms` target vs `28.3 ms`!).
  3. **Replace `build_grooms_v2.py` with T06:** Poincaré–Hopf scalp flow + Kirchhoff–Cosserat $SO(3)$ curls (`cosserat_step_frame` GPU rollout for Type 3B–4A curls!) + log-normal `0.07 mm` widths + `2 mm` root emergence + tarsal-frame `0%`-buried lashes.
* **Kill Gate:** `0.07 mm` strands 100% solid (zero ghost skull, zero backlit rim bleed `> 3` sRGB codes), `0.00%` buried lashes across blinks, `< 6 ms` on Apple M4 Metal at `1024²`.

---

## Thread 3 — Portrait Micro-Optics: 6-Band BioSkin + `37 MiB` Atlas + Vellus Fuzz + Living Eyes & Oral Teeth (EGSR/SIGGRAPH Paper #2)
* **Core Assets:** [T02](notes/T02_way1_direct_ports_and_128mb_diet.md), [T03](notes/T03_bioskin_chromophores_and_awd_sebum.md), [T07](notes/T07_vellus_fuzz_and_micro_skin_glints.md), [T08](notes/T08_eyes_tear_meniscus_and_teeth_optics.md), [T13](notes/T13_wildcard_wave_optics_hair_and_skin.md) + all 4 `f64` verification scripts.
* **Cross-Note Unifications Mandatory Before Coding (from T15):**
  * **Atlas Diet (`190.25 → 37.00 MiB`):** Drop T02's `2.66 MiB` `SkinAwdRow` (replaced by T03's 0-byte Leptokurtic AWD $\nu=0.11$), and pack 1 `s8` byte for T09's height-stratified pore occlusion!
  * **Eye `F0` Unification:** Use T13's 14-ALU Airy tear-film lipid Fresnel (`5.6–5.9%`) on cornea & tear meniscus, keep T08's `coat_weight = 0` on submerged iris, replace T08's analytic caustic fit with a `1 KiB` 2-surface LUT, and align T03 + T13 to ONE shared 6-band wavelength grid.
  * **Vellus + Babinet Saturation:** Saturate T13's 12-ALU off-source Babinet halo with T07's Lommel–Seeliger canopy transmittance and disable it in IBL/white furnace; add T07's analytic 2nd-order `TT → TT` term to close the `-9%` $85^\circ$ backlit gap; replace T07's Gaussian pore-glint count with T09's Morse `2*rho_pore` (`0.98×`).
* **Kill Gate:** Blind A/B portrait jump from `6 → 8+` across Fitzpatrick I, III, VI & Orcs under Studio, Raking 75°, and Backlit rigs, with `measure.py` hitting T03/T08 physical targets and total face atlas `< 45 MiB`.

---

## Thread 4 — Mesh-Free Hybrid RTE–WoS Shell SSS (SIGGRAPH/EGSR Paper #4 + Thin-Zone Vera GNM Upgrade)
* **Core Assets:** [T01](notes/T01_using_walkin_robin_and_hybrid_sss.md) (`verify_T01_hybrid_shell_sss.py`), `scratch/math3_wos_sss/MATH3_WOS_SSS_REPORT.md`, `scratch/adv2_reviewer/REVIEWER2_DOSSIER.md`.
* **Next Concrete Moves:**
  1. **Immediate Vera GNM Shipping Win:** Keep `0.75 ms` 3-MRT Cycles Burley on thick cheeks; route `< 8%` thin pixels (`thickness_mm / l_t < 6` from `FaceAtlas` Slice 0: ears, nostrils, eyelids) to `16–37` step 3D similarity-scaled RW-RTE (`~0.28 ms` on M4).
  2. **Fix T01's 3D Curved-Sphere Bug for Paper #4 (T15 Catch!):** Transition the inner shell coupling sub-layer to similarity-scaled isotropic RTE ($g = 0 \implies$ zero planar $g\ell_t\omega_{\text{in}}$ curvature shift!) and verify monotonic $O(e^{-\beta})$ convergence on curved 3D spheres & tapered ear/dragon SDFs for $\beta \in \{1, 2, 4, 6\}$.
  3. **GPU Benchmark:** Equal-time 3D SDF comparison vs. RW-SSS + Dwivedi guiding, Burley '15, and *Walkin' Robin* '24 on thin ears + thick $\alpha = 0.999$ marble/jade.
* **Kill Gate:** Monotonic error decay with $\beta$ on curved 3D SDFs (`< 2%` error at $\beta=2.5$) AND `≥ 4×` speedup over Dwivedi-guided RW-SSS on thick high-albedo volumes.

---

## Thread 5 — Dynamic Wrinkles, Volumetric Lip Pucker, Story-State PDEs & Non-Average Identity (SCA/SIGGRAPH Paper #5)
* **Core Assets:** [T04](notes/T04_dynamic_wrinkles_bilayer_buckling.md), [T10](notes/T10_volumetric_lips_and_pucker_mechanics.md), [T11](notes/T11_story_biophysics_scars_burns_aging.md), [T12](notes/T12_identity_manifold_and_nonhuman_anatomy.md) + all 4 `f64` verification scripts.
* **Next Concrete Moves:**
  1. **Immediate 1-Line Bugfix:** Decouple `do_drape` from `has_tusks` at `out/aaa_hero_unified/gnm_unified_rig.wgsl:403` so `DrapeBasis.bin` activates on humans/elves too!
  2. **Skyrim Max Partner Handoff (`~/git/skyrim_max`):** Upgrade `e22.py` with T10's $-\mu\ln J$ log-barrier + isochoric active-strain $\mathbf{F}_a(\gamma)$ + outer-AL dental arch contact to fix pucker (`0` inversions, `-0.31%` vol error) and export packs into `DrapeBasis.bin`.
  3. **Unified `128×128` Membrane Pass (T04 + T11):** Share ONE tangential RBGS membrane solver for both muscle-driven expression wrinkles (`768 KB` Green's basis) and burn/scar contracture (`385.5 KiB` Story-State Atlas), wired into `continuum_pullback` + T03 6-band spectral chromophores (with fragment-SDF crisp edges for `< 1 mm` slashes and unified 4-heme `BILIV_LO/HI`!).
  4. **Identity & Non-Human Morphs (T12):** Factor GNM into 4-way Bone/Fat/$Z_2$-Asymmetry/13-Handle Orc features + Hybrid $SE(3)$ mandibular hinge / $SO(3)$ parallel-transport expressions.
* **Kill Gate:** Live animation on real 17.8k GNM head (Humans + Elves + 6 visually distinct Orcs + missing jaw) with `0` tet inversions, `0.000 mm` tusk/tooth/cornea pokes, anatomically right forehead/crow's-feet wrinkles, and clean blind votes.

---

## Thread 6 — Differentiable Biophysical Inversion & Minimal Compiler 1-Jet Lifting (Optional Track)
* **Core Assets:** [T14](notes/T14_wildcard_neural_analytic_face_equilibrium.md), `scratch/eng4_compiler/report.md`, Eng-4 worktree (`crates/loft-eval/src/prefilter.rs`).
* **Next Concrete Moves:**
  * Keep T14 **strictly focused on Differentiable Biophysical Inversion** (fitting real public-domain / CC0 / synthetic faces into BioSkin + AWD + Cosserat parameters — **NEVER Digital Emily or restricted scans!**), while dropping T14's `C1/C2` MLPs (beaten by T05 `PKM-DS` and T04 Green's basis).
  * Keep Eng-4's `469-LOC` `prefilter.rs` parked in its worktree until procedural `.loft` materials migrate off raw `.wgsl` (and restore `E110` dimensional unit checks in `crates/loft-check` first).

---

## Quick Reproducibility Commands (Verify Every `f64` Script in Seconds)
```sh
for s in /Users/nicholasbardy/git/loft/agent_notes/2026-12-26_frontier_theory_session/scripts/verify_T*.py; do
  echo "=== $(basename "$s") ==="
  uv run --no-project --with numpy --with scipy python3 "$s" || exit 1
done
```
