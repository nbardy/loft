# Key Learnings & First-Principles Graphics Laws

**Date:** 2026-12-26  
Distilled from 28 specialist agents (Cycle 1 + 10-agent Wave + 15-agent Wave). Read this before writing a single line of material, hair, skin, SSS, or character-rig shader code in Loft or Skyrim Max.

---

## 1. Rendering & Appearance Laws

1. **Always check what your stdlib is actually looping over before claiming a speedup.**
   - Shipped `openpbr.wgsl:300` silently executes a **128-sample QMC loop (`op_aniso_dfg`)** whenever `alpha.x != alpha.y` (`2.12×–2.42×` real Metal slowdown!).
   - Shipped `glint_ggx.wgsl:152` executes a **64-sample QMC loop on every far pixel to infinity**.
   - Swapping `op_aniso_dfg` for a **1-tap `DfgLut`** matches to `0.22%–0.88%` linear RMS at `2.02×–2.35×` faster Metal frame time; swapping `glint_ggx` for $O(1)$ reciprocal Kac–Rice cuts dynamic ALU **`5.1×–34.3×`**.
2. **Never collapse a stored 2×2 slope covariance matrix `(s_u², s_u·s_v, s_v²)` into a scalar trace.**
   - Continuum's 3.33 MiB bank *already* stores the full tensor; throwing it away into `0.5*(c.x+c.z)` destroyed brushed-metal starbursts, lost `2.18×–2.60×` BRDF accuracy on anisotropic fBM, and threw away `3.40×` median / `14.02×` p90 anisotropy in Claude's skin maps — all while restoring full 2×2 Monge eigendecomposition costs only **`+0.13 to +0.49 ms` (`+3%–5%`)** and **`0` extra VRAM**.
3. **Zero-mean odd moments vanish on symmetric geometry — always check parity before proposing a cross-moment!**
   - Linear $\operatorname{Cov}(a, \nabla h) \equiv 0$ identically on snow-on-plateaus, polished leather crowns, granite cracks, and skin pores because $a(\mathbf{s}) = a(-\mathbf{s})$.
   - Storing **even / 2nd-order weighted moments** (`E[a], E[a·s], E[a·|s|²]` — Zero-Byte-Complement AWD) or **Leptokurtic Gamma-mixture AWD** ($\nu = 0.11$, `0` extra bytes for pores) captures symmetric coupling cleanly while keeping albedo strictly in `[0,1]` and reciprocal to `1e-15`.
4. **Gaussian closure dies on real materials that mix flat crowns with steep defects (`corr(h, s²) < 0`).**
   - Hammered bronze, brushed scratches, Voronoi cracks, and human skin pores are **leptokurtic & bimodal** (`exKurt` up to `+18.9`; unimodal GGX misses peaks by `89%–98%`!).
   - At steep grazing angles ($\theta_v \ge 75^\circ$), flat crowns stay `98%–100%` visible while deep pits hide at `21%` — **Smith `G2` fails by `-81.5%` to `+102.5%`**. Adding just **1 extra `f16` scalar** $\operatorname{Corr}(h, \|\nabla h\|^2)$ via **Height-Stratified Volterra–Smith** cuts `G1/G2` error **`24.5×–41.5×`** with `2.22e-16` VNDF conservation and `0.0` reciprocity.
5. **For microfacet glints, height variance $R_h$ + slope covariance $\mathbf{C}_h$ alone undercount broadband spectra by `162×`.**
   - Narrowband $N_{\text{eff}} = \det(I + \Sigma_p \mathbf{C}_h/R_h)^{1/2}$ misses the Longuet-Higgins bandwidth ratio $\alpha_{\text{BW}} = m_0 m_4 / m_2^2$.
   - Because anisotropic 2D Kac–Rice collapses within **4.51%** ($c \in [2/\pi, 2/3]$), storing **1 `f16` scalar** $\tilde{\alpha}_{\text{BW}}$ makes Gaussian glint counts exact (`1.00×–1.05×`), and pairing with blind 2-component impulse moments fixes non-Gaussian defects (`0.96×–1.02×`).
6. **Never use `1 + (n-1)*p` or fade-gated Turquin `1/E(wo)` in stochastic BRDFs.**
   - Conditioning on `hit` requires exact conditional mean `n*p / hit` (not `1+(n-1)*p`, which creates `+32.7%` energy bias!), and always-on symmetric Kulla–Conty multi-scatter prevents `+79%–226%` zoom brightness jumps and `57.6%` reciprocity violations.

---

## 2. Human Skin, Eyes, Teeth & Hair Laws

7. **Never use naive 3-channel RGB Beer–Lambert for biological skin or dark-skin lips.**
   - Polychromatic Jensen curvature across HbO2's 542/577 nm Q-bands over-attenuates green by `1.37×`, turning fair skin orange (`R/G = 2.2`) and dark-skin lips neon terracotta.
   - A **6-band spectral 2-layer Saunderson KM basis** takes just **18 `vec3f` ALU ops (0 textures)** and hits sub-JND $\Delta E_{00} = 0.21\text{–}0.61$ across Fitzpatrick I–VI, lips (cool-neutral dark epidermal backscatter!), and Orc biliverdin.
8. **Skin is a spatial convex mixture of wet sebum + dry stratum corneum — NOT a uniform clearcoat or blurred single lobe.**
   - Sebum–SC internal Fresnel is only `0.028%`; keep dual-lobe spatial mixing ($r_1 \approx 0.14\text{–}0.24$, $r_2 \approx 0.45\text{–}0.65$) with `1.3·α_dir` softbox convolution (never `rough * 0.92`) + Leptokurtic Zero-Byte AWD + T09 Volterra–Smith pore occlusion.
9. **Cloth sheen (Charlie / Zeltner LTC) is physically wrong for human peach fuzz (vellus hair).**
   - Charlie is **identically `0.00`** at exact backlit rim ($\mathbf{h} = \mathbf{n}$) while over-brightening front-lit grazing `2.7×`; Zeltner LTC breaks reciprocity by `80.8%` and under-predicts backlit rim `3.6×`.
   - Use **2-Layer Adding–Doubling Oriented Micro-Cylinder Scattering** (unpigmented keratin puts `73%–81%` of energy into forward `TT`!), cutting RMSE `5.1×–6.5×` with `1.2e-15` reciprocity.
10. **Wave-optics sanity rule: Check Debye–Waller roughness and source coherence before implementing interference/diffraction!**
    - **SHIP:** Corneal tear-film lipid layer (`80 nm`, liquid-smooth $\sigma_h < 5\text{ nm}$ → **`2.34×` catchlight boost, `18.2 ΔE_00` in 14 ALU ops**), 22-ALU structural Rayleigh–melanin iris (zero blue pigment!), and 12-ALU saturated off-source Babinet rim halo.
    - **KILL:** Skin sebum thin-film (`0.01 ΔE_00` crushed by roughness) & studio hair cuticle grating (`< 0.8 ΔE_00` washed out by softbox coherence).
11. **Living eyes & teeth need physical light transport, not hand-darkened scalar multipliers.**
    - Eye whites look bright/uncanny from missing baseline episcleral HbO2, missing upper-eyelid spherical-cap shadow (`0.57×` cheek luminance on Fitz I), double-counted iris coat, and missing 2-surface cornea–aqueous opposite-side iris caustic (`3.25×` brightening on raking Rig 1).
    - Back teeth turn "dead gray" whenever you multiply ivory by an achromatic scalar AO — **warm red mucosal oral-cavity radiosity** (`1/(1 - ρ_mucosa·F_bar)` = `+38.3%` red bounce) turns them into natural dark burgundy-umber.
12. **Truncated `K=8` hair leaks skull (`47.2` codes) AND TressFX ShortCut bleeds backlit rims (`58.3` codes) — use shift-invariant tail moments + `PKM-DS` inside `@compute` tiles.**
    - Naive Zinke (2008) creates `+38%` neon flyaway halos on silver/blonde wisps (`13.5×` excess backscatter); closed-form **`PKM-DS`** respects Poisson free-flight gaps $e^{-\tau}$ (`~0.001` error vs 100k MC, $T+R \le 1$).
    - Pure `@compute` tile-binning + `K=8 + laplace_3b / mboit_4pow` + Gaussian cylindrical AA + 1-jet Frenet curvature broadening runs in `0 LOC in crates/`, cuts hair time **`28.3 ms → ~3.3–5.9 ms`**, and kills the `4096px` supersampling requirement!
13. **Never bake `100% f32` into static skin atlases with `53%` dead UV space.**
    - `u8/s8` + `sqrt-s8` (`+8.5 dB` SNR on `brown_d`, `+6–7 dB` on slopes) + `6×f16` aniso moments + live procedural `micro_rough_var` shrinks `FaceAtlas_skin.bin` from **`190.25 MiB → 37.00 MiB` (`5.14×` smaller!)** while *gaining* full anisotropic skin slopes!

---

## 3. Subsurface Scattering, Mechanics & Neural-Analytic Laws

14. **Never plug a $C^0$ trilinear HashGrid + ReLU MLP (`online_nrc.wgsl`) into a PDE-residual control variate.**
    - Its Laplacian is zero a.e. inside cells with Dirac-delta sheets on grid faces → blows up variance (`VRF = 0.3×`, `3.3×` worse than no CV) and injects `6×` bias.
15. **Match the SSS solver to optical thickness $\tau' = L / \ell_t$ — never use one solver everywhere.**
    - Thick front-lit cheeks: keep 3-MRT irradiance-only Cycles Burley (`0.75 ms`, sharp pores/freckles).
    - Thin backlit ears/nostrils/eyelids (`thickness < 6 mm`, `< 8%` pixels): use **3D similarity-scaled RW-RTE** (`16–37` steps, `~0.28 ms` on M4, `0%` diffusion rim error, vs `-58% to -83%` Burley loss).
    - Thick ultra-high-albedo volumes ($\tau' > 20$: marble/jade/milk/wax): use **Hybrid RTE–WoS Shell Transport** (exact RW-RTE boundary shell + pure Dirichlet WoS deep core, **zero Robin BC**).
16. **Never compute facial wrinkles solely from coarse blendshape edge-shortening, and never use quadratic `(J-1)²` penalties for lip compression.**
    - Coarse GNM blendshapes miss forehead/brow motion; a `768 KB` 12-muscle Green's-function membrane + Biot/Cerda–Mahadevan bilayer buckling gives `0.0°–4.8°` crease alignment across all 4 zones, and feeds `continuum_pullback` directly.
    - Quadratic `(J-1)²` is finite at $J=0$ (causing `34+` inverted tets under lip pucker); $-\mu \ln J$ log-barrier + isochoric active-strain $\mathbf{F}_a(\gamma)$ gives `0` inversions and `-0.31%` volume error.
17. **Ben Mildenhall’s equilibrium favors *parameter-space biophysical inversion* over *screen-space pixel hacks*.**
    - Inverting reference portraits into BioSkin/Continuum/Cosserat parameters beats pixel-projection by **`+21.94 dB`** on novel lighting and **`+14.70 dB`** on story edits, while preserving 100% 3D consistency and clean IP. Where analytic closed-form physics already hits `15` ALU (`PKM-DS`, `T04` Green's basis), **always prefer physics over a tiny MLP**.
18. **The Bold → Autistic Peer-Review → `f64` Oracle cycle works.**
    - Allowing bold ideation first uncovered Zero-Byte AWD, Leptokurtic AWD, Volterra–Smith Height Occlusion, `PKM-DS`, Airy Corneal Tear Lipid, and Hybrid RTE–WoS Shell; ruthless peer review + `f64` oracles then immediately caught T01's 3D curvature drift, T14's Digital Emily leak, Adv-1's `162×` bandwidth bug, and T13's sebum/cuticle dead ends before writing a single line of production Rust/WGSL.
