# Portfolio of Potential Academic Papers (Consolidated Across All 28 Agents)

**Date:** 2026-12-26  
**Peer-Review Calibration:** Brutal SIGGRAPH / TOG / EGSR / HPG Area Chair standard (synthesizing Adv-2 & T15). **Zero** papers are ready to submit *as-is today* (`0/5` submitted-ready); **5 distinct, non-overlapping papers** (plus 1 optional systems track) have clear, verifiable paths to **Strong Accept (`4.5 / 5.0`)**.

---

## Executive Portfolio Map

| Rank | Paper Title (Working) | Target Venue | Contributing Work | Current Score | Strong-Accept (`4.5`) Gate |
|---:|---|---|---|---:|---|
| **#1** | **Non-Gaussian Impulse Micro-Atoms, 1-`f16` Kac–Rice Glints & Height-Stratified Volterra–Smith Occlusion** | **SIGGRAPH / TOG** | `T09`, `Math-1`, `Math-2`, `T03`, `Adv-1/3`, `Eng-1/2/3` | **3.6 / 5.0** | 3D Metal zoom video (`0.2 mm→20 m`) beating Deliot–Belcour '23, Chermain '21, Wu '19, Weier '23 + multi-bounce $G_2$ validation on real granite/bronze/skin. |
| **#2** | **Reciprocal Adding–Doubling Optics for Oriented Vellus Canopies & Real-Time Spectral Portrait Micro-Structures** | **EGSR → SIGGRAPH** | `T07`, `T13`, `T03`, `T08` | **3.5 / 5.0** | Full 3D portrait validation vs explicit 500k-hair / 2-surface-eye spectral path-traced GT (quantifying `TT→TT` 2nd-bounce term & 6-band spectral Fitz I–VI + iris/TFLL). |
| **#3** | **Compute Tile-Binned `K=8` + Shift-Invariant Tail Closures & Passive `PKM-DS` Hair Rendering** | **HPG / I3D** | `T05`, `T06` | **3.1 / 5.0** | Live Apple M4 Metal `@compute` benchmark (`< 6 ms` at 100k `0.07 mm` strands) vs TressFX ShortCut, WBOIT, Zinke '08, Lipp '26 & Cycles path-traced hair GT. |
| **#4** | **Mesh-Free Hybrid RTE–WoS Shell Transport on SDFs for High-Albedo Subsurface Scattering** | **SIGGRAPH / EGSR** | `T01`, `Math-3`, `Adv-2` | **3.0 / 5.0** | **Fix T01's 3D curved-core $\beta=4$ `-17.3%` bug** (similarity-scaled isotropic inner sub-shell), then equal-time 3D GPU benchmark vs RW-SSS + Dwivedi, Burley '15, *Walkin' Robin* '24. |
| **#5** | **A Unified Continuum Story-State Manifold: Coupled Scars, Burns, Aging, Dynamic Buckling & Identity Past Human** | **SCA / EG → SIGGRAPH** | `T11`, `T04`, `T10`, `T12` | **3.1 / 5.0** | Move from toy patches to full live 17.8k GNM head (Humans + Orcs), render dynamic animation & 14-day bruise/scar sequences, and run blind human perceptual evaluation. |
| *(#6)* | *Meta-Engine Compiler-Verified 1-Jet Prefiltering & Zero-Bloat GPU Shader Graphs* | *HPG / I3D / OOPSLA* | `Cycle 1`, `Eng-4`, `Loft Core` | *2.6 / 5.0* | Demonstrate full procedural `.loft` materials (with `@prefilter` companions) outperforming raw WGSL/Blender on authoring token density + equal-time visual error. |

---

## Detailed Paper-by-Paper Breakdown

### Paper #1 — Scale-Consistent Non-Gaussian Continuum Appearance (SIGGRAPH / TOG Headliner)
* **1-Sentence Novelty vs. 2010–2025 Prior Art:** While LEAN/LEADR (2010/2013) assume unimodal Gaussian height-uncorrelated slopes and Deliot–Belcour (2023) / Chermain (2020/2021) use disconnected synthetic glint densities with non-reciprocal energy jumps, we unify **(i) algebraic blind 2-component impulse inversion from 2 linear-mip scalars**, **(ii) 1-`f16` $\tilde{\alpha}_{\text{BW}}$ universal Kac–Rice + $C^0$ dihedral bevel $O(1)$ reciprocal glints (`0.00%` white-furnace dip across $N \in [10^{-2}, 10^6]$)**, **(iii) 1-`f16` $\operatorname{Corr}(h,\|\nabla h\|^2)$ Height-Stratified Volterra–Smith occlusion (`2.22e-16` VNDF conservation, `0.0` reciprocity, `24.5×–41.5×` lower `G1/G2` error)**, and **(iv) Zero-Byte-Complement Leptokurtic AWD (`30×` better grazing leather, `17.5×` lower skin-pore BRDF $L_1$)** inside a single `< 5 MiB` linear-mip pyramid.
* **Exact Closest Prior Art:** Olano & Baker (I3D 2010), Dupuy et al. (SA 2013), Yan et al. (SIGGRAPH 2014/2016), Wu et al. (SIGGRAPH 2019), Chermain et al. (PG 2020/I3D 2021), Deliot & Belcour (HPG 2023), Weier et al. (SIGGRAPH 2023), Seyb et al. (SIGGRAPH 2024).
* **Killer Experiments to Hit 4.5 / 5.0:**
  1. Continuous `0.2 mm → 20 m` animated zoom video on real 3D hammered bronze, fractured granite, brushed steel, and human skin vs. 4096-spp microgeometry path-traced GT (`< 1%` mean drift, matched pixel variance/kurtosis).
  2. Equal-time Metal GPU comparison vs. 16× aniso LEADR, Deliot–Belcour '23, Chermain '21, Wu '19, and Weier '23 neural prefiltering.
  3. Extend Volterra–Smith $G_2$ with multi-bounce cavity interreflection ($R_{\text{multi}}$) so steep rough valleys (`rms > 0.7`) don't over-darken under white furnace.

### Paper #2 — Reciprocal Adding–Doubling Portrait Micro-Optics: Vellus Canopies, Tear-Film Airy & 6-Band BioSkin (EGSR / SIGGRAPH)
* **1-Sentence Novelty vs. Prior Art:** Existing portrait shaders fake peach fuzz with non-reciprocal cloth sheen (Charlie vanishes identically at exact backlit rim; Zeltner LTC '22 violates reciprocity `80.8%` and over-brightens front rims `3.0×`), ignore corneal tear-film interference (`2.34×` catchlight boost), and use biased RGB Beer–Lambert skin. We present a **zero-fitted-parameter, strictly reciprocal (`1.2e-15`) 2-layer Adding–Doubling Oriented Vellus Canopy BRDF (`5.1×–6.5×` lower RMSE vs 10k-cylinder 3D MC)** unified with **14-ALU Airy Corneal Tear-Film Lipid Optics (`18.2 ΔE_00`)**, **22-ALU 1-parameter Structural Rayleigh–Melanin Iris**, **18-ALU 6-band Spectral 2-Layer BioSkin (`0.21–0.61 ΔE_00` across Fitzpatrick I–VI)**, and **warm red mucosal oral-cavity radiosity**.
* **Exact Closest Prior Art:** Donner & Jensen (2006), Zeltner et al. (SIGGRAPH 2022 LTC sheen), Chiang et al. (2016), Xia et al. (SIGGRAPH 2020/2023), Iglesias-Guitian et al. (BioSkin).
* **Killer Experiments to Hit 4.5 / 5.0:**
  1. Full 3D head ground-truth comparison against explicit 500k-vellus-hair + 2-surface-eye + spectral path-traced portrait across backlit, raking, and front lighting + Fitzpatrick I, III, VI.
  2. Add analytic 2nd-order `TT → TT` forward-scattering correction (closing T07's remaining `-9%` $85^\circ$ backlit residual) + verify Lommel–Seeliger saturation of T13's Babinet rim halo.

### Paper #3 — Compute Tile-Binned `K=8+Tail` & Passive `PKM-DS` Hair Rendering (HPG / I3D)
* **1-Sentence Novelty vs. Prior Art:** Combines **Shift-Invariant 3-Rate Laplace (`laplace_3b`, 1-pass, `6.6×` better than TressFX ShortCut on backlit rims)** and **Adaptive 4-Moment MBOIT (`18×–37×` better, `0.02–2.05` sRGB codes)** inside a **`0 LOC in crates/` `@compute` tile-binned hair rasterizer**, paired with **Passive Poisson–Kubelka–Munk Dual Scattering (`PKM-DS`)** (eliminating Zinke 2008's `+38%` neon flyaway halo and `2–17×` dark-hair over-darkening to `~0.001` vs 100k MC) + **1-Jet Frenet Curvature Roughness Broadening (`63×–133×` less highlight error)** + **GPU Kirchhoff–Cosserat Darboux curve rollout**.
* **Exact Closest Prior Art:** Zinke et al. (SIGGRAPH 2008), AMD TressFX ShortCut, Münstermann et al. (I3D 2018 MBOIT), Lipp et al. (2026, arXiv:2607.04230), Bertails et al. (SIGGRAPH 2006 Super-Helices).
* **Killer Experiments to Hit 4.5 / 5.0:**
  1. Live Apple M4 Metal `@compute` execution at `1024²` on 100k `0.07 mm` strands (curly, wavy, blonde/silver/black, backlit) confirming `< 6 ms` frame time.
  2. Visual & RMSE parity vs. Cycles/PBRT-v4 path-traced micro-cylinder ground truth, TressFX ShortCut, WBOIT, and Zinke '08.

### Paper #4 — Mesh-Free Hybrid RTE–WoS Shell Transport on SDFs (SIGGRAPH / EGSR)
* **1-Sentence Novelty vs. Prior Art:** Pure Walk-on-Spheres diffusion (Sawhney '22, *Walkin' Robin* '24, Alpay–Başaran '26) fails on optically thin geometry ($L \lesssim 3\ell_t$) & forward anisotropy ($g \approx 0.8$) and requires expensive Robin silhouette queries, while pure Random-Walk RTE scales as $O(\tau'^2)$ in thick high-albedo cores. Our **Hybrid RTE–WoS Shell Transport** runs 100% exact RW-RTE inside a boundary shell $d_{\text{shell}} = \beta\ell_t$ (exact thin ears, exact Fresnel, **zero Robin BC**) and teleports deep-core walks via **pure Dirichlet screened-Poisson WoS spheres** (`R = |d(x)| - d_shell`) with **exact $P_1$ entry shift + $\frac{2}{3}\ell_t$ Milne interface matching** (`4.7×–7.5×` lower error & `4.7×–7.5×` fewer steps on `20–40 mm` high-albedo media).
* **Exact Closest Prior Art:** Sawhney et al. (SIGGRAPH 2022), Miller et al. (*Walkin' Robin*, SIGGRAPH 2024 Best Paper), Alpay & Başaran (arXiv:2606.29387, 2026), Chiang (2016) / Křivánek & d'Eon (2014 Dwivedi guiding).
* **Mandatory Fix + Killer Experiments to Hit 4.5 / 5.0:**
  1. **MUST FIX FIRST (T15 Catch):** On T01's 3D curved $g=0.8$ sphere, antipodal error grew `-1.76% → -17.30%` as $\beta: 1 \to 4$ due to repeated planar $g\ell_t\omega_{\text{in}}$ shifts on a shrinking curved core. Fix by transitioning the inner coupling sub-shell to similarity-scaled isotropic RTE ($g=0 \implies$ zero entry shift!) and prove monotonic $O(e^{-\beta})$ convergence on curved 3D SDFs.
  2. Equal-time 3D GPU benchmark vs. RW-SSS + Dwivedi guiding, Burley '15, and *Walkin' Robin* '24 across thin ear (`1 mm`), thick marble/jade dragon (`α = 0.999`), and heterogeneous SDFs.

### Paper #5 — Unified Continuum Story-State Manifold for Living Characters (SCA / EG / SIGGRAPH)
* **1-Sentence Novelty vs. Prior Art:** Unifies **morphoelastic scar/burn contracture (emergent radiating puckers + aligned Type-I collagen specular + depth-graded follicle kill)**, **14-day stoichiometric bruise reaction–diffusion–gravity PDE**, **UV/chronological elastin-buckling dynamic wrinkles (`768 KB` muscle Green's basis + Nagano `continuum_pullback`)**, **active-strain log-barrier volumetric lip pucker**, and **4-way Bone/Fat/$Z_2$-Asymmetry/Feature-Handle identity with Hybrid $SE(3)/SO(3)$ expression transfer** in a single `385.5 KiB` GPU story-state atlas.
* **Killer Experiments to Hit 4.5 / 5.0:**
  1. Run the entire pipeline live on the real 17.8k GNM head (Humans across Fitz I–VI + Elves + 6 distinct Orcs + missing-jaw curse), NOT synthetic 2D UV patches.
  2. Demonstrate real-time story-event animation (slash/burn healing over 2 years, 14-day bruise, aging 20→75, deep pucker + snarl) + blind perceptual study vs. MetaHuman/traditional rigged blendshapes.
