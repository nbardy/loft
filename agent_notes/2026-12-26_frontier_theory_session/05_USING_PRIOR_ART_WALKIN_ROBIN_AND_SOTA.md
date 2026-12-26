# Using Published SOTA (*Walkin' Robin* '24, Alpay–Başaran '26 & Friends) + License/Patent Hygiene

**Date:** 2026-12-26  
Direct answer to: *"Instead of worrying about being scooped by Walkin' Robin '24 or Alpay–Başaran '26, can we USE their stuff? Is it useful?"*

---

## 1. Short Answer: **YES — Being "Scooped" at SIGGRAPH Is an Engineering Gift!**

Separate two completely different goals:
* **Publishing at SIGGRAPH:** Requires proving something *neither* Miller et al. (*Walkin' Robin*, SIGGRAPH 2024 Best Paper) *nor* Alpay & Başaran (arXiv:2606.29387, June 2026) already did (hence our **Hybrid RTE–WoS Shell Transport** pivot in [T01](notes/T01_using_walkin_robin_and_hybrid_sss.md)).
* **Shipping Photoreal Graphics in Loft / Vera GNM / Skyrim Max:** You want the **fastest, cleanest, most physically accurate math available** — published papers are free mathematical blueprints with `0 LOC` in `crates/`!

---

## 2. Exact Port / Adapt / Skip Guide for *Walkin' Robin* '24, Alpay–Başaran '26 & Related SOTA

| Paper / Method | What It Gives Us | Verdict for Loft / Vera GNM | Exact Engineering Action |
|---|---|---|---|
| **Miller et al., *Walkin' Robin* (SIGGRAPH 2024 Best Paper)** | Proves why standard WoS breaks on Robin (Fresnel-mismatched) BCs via the $L^1$ Markov weight sign problem ($W_1(R) > 1$ on human skin red $\beta/\kappa = 1.74 > 1$) and introduces star-shaped silhouette queries for polygonal meshes. | **ADAPT the math; SKIP closest-silhouette queries on SDFs.** | On smooth Loft SDFs, closest-silhouette queries are expensive/messy. Use **Math-3's exact $(d,\delta)$ $\cosh/\sinh$ Robin jump** (`18.1` steps/walk at $\delta=0.5\text{ mm}$, `0.0033` RMSE, zero silhouette queries) + exact $\frac{4}{1-C_1}$ Fresnel flux conservation (**saves `52.98%` energy at $\eta=1.40$!**) — OR eliminate Robin BCs entirely via **T01 Hybrid RTE–WoS Shell**. |
| **Alpay & Başaran (arXiv:2606.29387, June 2026)** | Derives exact **optical-thickness error laws** $\tau' = L/\ell_t$ quantifying where flat-slab dipole/Burley SSS breaks vs. 3D grid-free WoS on thin geometry. | **USE DIRECTLY as our routing law!** | Vera GNM's `FaceAtlas` Slice 0 (`gnm_face_unified.wgsl:643`) **already bakes `anat.x = thickness_mm`!** Use $\tau' = \text{thickness\_mm} / \ell_t$ to route thin backlit zones (`< 6 mm`: ears, nostrils, eyelids — `< 8%` pixels) cleanly without brittle `is_ear` coordinate hacks. |
| **3-MRT Irradiance-Only Cycles Burley (`gnm_face_unified.wgsl`, `0.75 ms`)** | Ultra-fast screen-space diffusion preserving razor-sharp freckles, pores, and scars. | **KEEP on thick front-lit zones!** | Cheeks, forehead, chin, lips stay at `0.75 ms`. Add short-radius (`1.2 mm`) 3-MRT Burley to sclera (masked off iris). **Kill** on thin backlit ears/nostrils (where Burley loses `-58%` to `-83%`!). |
| **Chiang (2016) / Wrenninge (2017) Similarity-Scaled 3D RW-RTE** | Exact 3D radiative transport on SDFs/meshes with zero diffusion rim error and zero Fresnel/anisotropy bias. | **USE DIRECTLY on `< 8%` thin/backlit facial pixels!** | On `1–3 mm` backlit ears, nostrils, eyelids, and translucent tooth tips, similarity-scaled 3D RW-RTE takes only **`16–37` steps (`~0.15–0.30 ms` on M4)** — *fewer* steps than WoS-Robin and **zero** `+18–22%` rim overprediction! |
| **T01 Hybrid RTE–WoS Shell Transport** | Exact RW-RTE inside boundary shell $d_{\text{shell}} = \beta\ell_t$ + pure Dirichlet WoS deep-core teleportation (`R = |d| - d_shell`). | **USE for thick high-albedo props ($\tau' > 20$: marble, jade, milk, wax, snow, deep limbs)** + **SIGGRAPH Paper #4**. | Collapses $O(\tau'^2)$ bounces `4.7×–11.4×` with **zero Robin BC**; fix T01's 3D curved-sphere $\beta=4$ drift via isotropic inner sub-shell before shipping/publishing. |
| **AMD TressFX (`ShortCut` / `PPLL`) + Münstermann '18 (`MBOIT`) + Lipp '26 (`arXiv:2607.04230`)** | Sorted hair transparency + compute-driven sub-pixel strand rasterization. | **ADAPT into Loft `@compute` tile rasterizer (`T05`).** | Skip plain `TressFX ShortCut` (bleeds `58.3` sRGB codes on backlit rims) and skip fragment UAVs (not in Loft). Use **T05's `@compute` tile-binned `K=8 + laplace_3b / mboit_4pow`** (`0 LOC` in `crates/`, `3.3–5.9 ms` vs `28.3 ms`!). |
| **Zinke et al. (SIGGRAPH 2008) Dual Scattering** | Fast multi-bounce hair light transport. | **UPGRADE to T05's Passive `PKM-DS`.** | Naive Zinke creates `+38%` neon silver flyaway halos and over-darkens black hair `2–17×`; T05's closed-form Poisson–Kubelka–Munk `PKM-DS` fixes both to `~0.001` vs 100k MC at 15 ALU ops. |
| **Bertails et al. (SIGGRAPH 2006) *Super-Helices*** | Kirchhoff–Cosserat $SO(3)$ elastic hair curls under gravity. | **USE DIRECTLY via `stdlib/motion/cosserat.loft` (`T06`).** | Generates full Type 1→4A curl spectrum (`0.00000 mm` head penetration, `1.093×` gravity curl recovery) with **zero restricted hair datasets**. |
| **Olano & Baker (2010 LEAN) / Dupuy (2013 LEADR) / Deliot–Belcour (2023)** | Linear-moment slope filtering & stochastic glints. | **UPGRADE via `T09` + `Math-1` + `T03`.** | Replace isotropic trace with 2×2 Monge aniso + `1×/2×` calibrated GGX/Beckmann + 1-`f16` $\tilde{\alpha}_{\text{BW}}$ $O(1)$ glints + 1-`f16` Volterra–Smith height occlusion + 0-byte Leptokurtic AWD. |
| **Donner & Jensen (2006) / Jacques (2013) / Nagano (2015)** | 2-layer spectral skin chromophores + strain-dependent pore stretch. | **USE DIRECTLY via `T03` 6-band KM & `T04` `continuum_pullback`.** | 18 ALU ops (`0` textures) solves orange skin/lips across Fitz I–VI; `continuum_pullback(j = F^{-1})` gives Nagano pore stretch algebraically. |

---

## 3. Hard License, IP & Patent Hygiene Checklist (Verified Across Both Repos)

| Item | Status | Exact Rule for Loft & Skyrim Max |
|---|---|---|
| **Google GNM** (`google/GNM`), **OpenPBR**, **pbrt-v4 / Chiang '16**, **AMD TressFX** | **GREEN (Apache-2.0 / MIT)** | Safe to port/use directly with standard attribution. |
| **Iryoku `separable-sss`** | **GREEN (BSD-style)** | Safe to reference/use with required BSD credit. |
| **USC-HairSalon, Hair20k, DiffLocks, CT2Hair** | **RED (BANNED in product)** | Non-commercial research / unclear provenance / commercial-only license. **DO NOT ship** — use T06 Kirchhoff–Cosserat procedural grooms + artist Blender curves! |
| **Wikihuman Digital Emily** | **RED (BANNED real-person likeness)** | **HARD KILLED** (T15 caught and purged T14 §6 P2's accidental mention). Never use Digital Emily in Loft or Skyrim Max! |
| **Unreal Hair / NVIDIA RTXCR / Unity Hair** | **RED (Code banned)** | Proprietary SDK/engine licenses. Study public talks/papers only; never copy code. |
| **Epic MetaHuman EULA (Oct 30, 2026 update)** | **YELLOW (Pending owner verification)** | Blocked automated reader; do **not** measure MetaHuman images until owner confirms EULA text. |
| **Patent `US 12,367,635 B2` (EA animated fine skin texture filtering)** | **YELLOW (Technical mechanism distinction)** | Covers separable 1D directional filtered texture-tile convolution banks driven by strain. Our T04 design uses **isotropic LEAN mipmaps + exact algebraic covariance congruence pullback (`continuum_pullback`) + analytical bilayer buckling variance** (distinct mechanism; still keep clean-room & consult counsel before commercial shipping). |
| **Mathematical papers (`Walkin' Robin`, `Alpay–Başaran`, `Zinke`, `Bertails`, `Biot`, `Kac–Rice`, `Abeles`)** | **GREEN (Open math/science)** | Implement cleanly from first principles in `stdlib/` with proper citations. |
