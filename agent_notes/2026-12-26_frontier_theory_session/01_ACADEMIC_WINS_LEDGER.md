# Ledger of Verified Academic Wins, Shipped Bugs Caught & Killed Dead Ends

**Date:** 2026-12-26  
**Standard of Evidence:** Every single entry below was verified by an independent `f64` Monte Carlo / spectral / raytraced oracle or live Apple M4 Metal GPU render + timing. Zero unverified LLM guesses are listed as wins.

---

## Part 1 — Genuine Mathematical & Algorithmic Wins (Verified `f64` / Metal)

### A. Microfacet Appearance, Glints & Multi-Scale Continuum Materials
1. **Singularity-Free PSD 1-Jet Unary Pushforward & Algebraic Cross-Term Cancellation (Cycle 1 Theorist + Oracle + Eng-4):**
   - For any unary $\phi(u)$, conditioning $S\mid U$ cancels all $1/\sigma_u^2$ singularities identically; Gaussian Poincaré/Hermite inequality guarantees $R_w \ge 0$ and $\Sigma_{w,\nabla w} \succeq 0$ at arbitrary nonlinear depth, with exact residual cancellation $Q_w = \mu_d^2 Q_u + R_d \bar{G}_u\bar{G}_u^\top + V_d C_u + c c^\top \succeq 0$.
   - Verified: **`0` PSD/negativity violations** across `262,144`-sample Sobol `f64` QMC tests (min eig `-3.71e-13`) and **`9/9` strict PSD** in Loft's live Rust compiler prototype (`469 LOC` in `crates/loft-eval/src/prefilter.rs`, Eng-4).
2. **Universal 4.51% Collapse of Anisotropic 2D Kac–Rice Curvature & 1-`f16` Bandwidth Fix (Math-1 + Adv-1):**
   - Proved $\nabla h \perp\!\!\!\perp \nabla^2 h$ universally for *all* stationary 2D Gaussian fields, and $K_4(\mathbf{m}_4) = c(\tau)\sqrt{H_4}$ with $c(\tau) \in [2/\pi, 2/3]$ (**only 4.51% total variation**; $c(1) \equiv 2/3$ identically for all isotropic *and* arbitrarily stretched brushed spectra!).
   - Storing **1 single `f16` scalar** $\tilde{\alpha}_{\text{BW}} = \frac{3}{2}c(\tau)\frac{m_0\sqrt{H_4/3}}{\det\mathbf{m}_2}$ fixes broadband 7-octave fBM glint count error from **`162×` undercount (`0.006×`) → `1.00×–1.05×`** (`0.11%–2.40%` across real FFT 2D GRFs!).
3. **Exact $\frac{4}{3}y^{-3}$ Caustic Twinkling Law & $O(1)$ Loop-Free Reciprocal Glint $\leftrightarrow$ GGX Estimator (Math-1):**
   - Derived exact closed-form single-glint intensity PDF $f_Y(y) \sim \frac{4}{3}y^{-3}$ (empirical Hill MLE `-2.955` vs `-3.000`) and finite-cone regularized variance $\operatorname{CV}^2 = \frac{1}{N}(\frac{4}{3}\ln(\sigma_s/\sigma_\theta) + C_0)$ (verified slope **`1.3336`** vs exact `4/3`, **`0.02%`** match).
   - Derived loop-free $O(1)$ zero-inflated log-normal & $C^\infty$ rate-split estimators holding **$\mathbb{E}[\hat{D}_N] \equiv D_{\text{GGX}}$ (`0.00%` white-furnace dip across $N \in [10^{-2}, 10^6]$)**, exact $e^{-N}$ Poisson sparsity, and **bit-exact `0.000e0` Helmholtz reciprocity** — replacing `glint_ggx.wgsl`'s `smoothstep(12,64)` hack and 64-sample loop.
   - Bonus: Derived exact **Student-$t$ (GGX) Scale-Mixture Kac–Rice tail law** $(1 + \mathbf{s}^\top \mathbf{A}^{-1}\mathbf{s})^{-1}$ (verified `5×` separation vs naive $(1+s^2/\alpha^2)^{-2}$ at $s = 2\alpha$).
4. **Closed-Form Blind 2-Component Impulse Micro-Atom Inversion & $C^0$ Dihedral Bevel Kac–Rice (T09):**
   - From just **2 linear-mip scalars** (Mardia kurtosis $M_4$ and $g_0 = \mathbb{E}[e^{-u/2}]$), inverted $(f_d, \eta_b, \eta_d)$ algebraically in zero iterations.
   - Verified on Adv-1's exact adversarial surfaces + `skin_pores`: `hammered_bronze` BRDF $L_1$ **`1.0469 → 0.0754` (`13.9×`)**, Peak Err **`98.2% → 10.8%`**; **`skin_pores` BRDF $L_1$ `1.0965 → 0.0628` (`17.5×`)**, Peak Err **`98.4% → 1.4%`**.
   - Fixed non-Gaussian glint counts (`3.6×–6.0×` error before) to **`0.96×` (bronze), `0.98×` (skin pores), `1.02×` (brushed metal), `1.01×` (fBM)**, and captured `388.3/443` $C^0$ Voronoi crease glints via 1D dihedral bevel Kac–Rice.
5. **Height-Stratified Volterra–Smith Microfacet Occlusion from 1 Extra `f16` Scalar (T09):**
   - Parameterized by $\operatorname{Corr}(h, \|\nabla h\|^2)$ (`~18` ALU ops), provably satisfying universal VNDF conservation $\int D_{\text{vis}}\,d\mathbf{h} \equiv 1$ (**`2.220e-16`**) and bit-exact Helmholtz reciprocity (**`0.000e0`**).
   - Over 30 steep/grazing ray-heightfield ground-truth cases: cuts `|G1|` error **`24.5×`** (`26.9% → 1.1%`), `|G2_retro|` **`41.5×`** (`45.6% → 1.1%`), flips opposing `G2(v,-v)` sign (`hammered_bronze 82°: -81.5% → -3.7%`, `skin_pores 82°: -78.7% → -1.6%`, `fbm 82°: +102.5% → +19.9%`), and reproduces **`1.94×` vs `1.92×` true** sebum-crown vs recessed-pore visibility segregation!
6. **Zero-Byte-Complement Albedo-Weighted Density (AWD) + Leptokurtic Gamma-Mixture AWD + 4-Moment Cubic 2-GMM (Math-2 + T03):**
   - Storing linear raw moments `(E[a], E[a·s], E[a·|s|²])` yields the `(1-a)` complement for **0 extra bytes**, fits Continuum's `< 5 MiB` budget (`4.67 MiB`), stays strictly in `[0,1]`, is reciprocal to **`5.55e-16`**, and cuts 80° grazing diffuse error **`30×` on leather** (`0.118 → 0.004`) and **`6.5×` on snow-on-rock** (`0.275 → 0.042`).
   - **Leptokurtic Zero-Byte AWD ($\nu = 0.11$, 4 ALU ops, 0 extra bytes, T03):** Cuts human pore specular peak error from **`-50.7% → +1.5%`** and full-lobe rel-$L_2$ from **`46.96% → 13.45%`**.
   - **8-Line 4-Moment Cubic 2-GMM (`2p³ + κ₄p − c₃² = 0`, Math-2):** Cuts V-groove NDF error **`91.6% → 0.3%`** (`2 pk`) with **`0.2%` (`1 pk`, zero false splits)** on unimodal controls.
7. **Empirical `1×` GGX Eigenvalue Scaling Rule & 1-Tap `DfgLut` Metal Speedup (Adv-1 + Eng-1 + Eng-3):**
   - Adv-1 proved `alpha_i² = alpha_0² + lambda_i` (`1×`) beats textbook Gaussian `2×` on heavy-tailed Voronoi & brushed metal (`0.313` vs `0.390` NDF $L_1$).
   - Eng-1 proved on live Apple M4 Metal (`800×500`): full 2×2 anisotropic Monge Continuum + 1-tap `DfgLut` produces dramatic brushed starbursts & moiré elimination (`32%–40%` linear RMS visual upgrade, `0` extra VRAM, `0 LOC` in `crates/`) for only **`+0.13 to +0.49 ms` (`+3.1%–5.2%`)** while matching stock `openpbr.wgsl`'s 128-sample `op_aniso_dfg` loop to **`0.22%–0.88%` RMS** (`2.02×–2.35×` faster!).
   - Eng-3 proved **`5.1×–34.3×` less dynamic ALU & `11×–51×` fewer transcendentals** once both `glint_ggx`'s 64-sample far-field loop and `openpbr`'s 128-sample aniso loop are replaced.

### B. Subsurface Scattering (SSS) & Volumetric Transport
8. **Exact $(d, \delta)$ Zero-$\epsilon$-Bias $\cosh/\sinh$ Robin Jump & $\frac{1}{1-F_{dr}}$ Flux Conservation Fix (Math-3):**
   - Caught that omitting $\frac{1}{1-C_1}$ in Fresnel-mismatched Robin BCs loses **`52.98%` energy** at $\eta = 1.40$; derived exact $(d,\delta)$ $\cosh/\sinh$ jump cutting WoS-Robin SDF queries **`12.4×`** (`224.9 → 18.1` steps) with `0.0033` PDE RMSE and zero boundary-snapping bias.
9. **Mesh-Free Hybrid RTE–WoS Shell Transport + Exact $P_1$/Milne Interface Matching (T01):**
   - Discovered that anisotropic $g=0.8$ skin loses **`-17.22%`** ($-6\sigma$) across the shell boundary without the exact $P_1$ entry shift ($x_{\text{diff}} = x_c + g\ell_t\omega_{\text{in}}$, weight $\frac{\kappa g\ell_t}{\sinh(\kappa g\ell_t)}$), and naive outward cosine $J_+$ overestimates **`+14.59%`** ($+5.3\sigma$) without the exact $\frac{2}{3}\ell_t$ Milne offset!
   - With exact interface matching: **`0.00%` error** on `1–3 mm` thin backlit ears (vs `-58% to -83%` Burley) and **`4.7×–7.5×` lower error + `4.7×–7.5×` step speedup** (`11.4×` at $\beta=1$) on `20–40 mm` high-albedo media ($\alpha' \in [0.972, 0.999]$) with **ZERO Robin BCs**. *(Note: T15 caught a curved-sphere $\beta=4$ drift bug that needs similarity-scaled inner sub-shell fix before paper submission!)*

### C. Human Face, Hair, Eyes, Teeth, Wrinkles, Lips & Story Biophysics
10. **Oriented-Cylinder Vellus Canopy ("Peach Fuzz") 2-Layer Adding–Doubling BRDF (T07):**
    - Zero fitted parameters, verified against **10,000 explicit 3D cylinders** in multi-bounce `f64` MC: **`6.6×` lower RGB RMSE** than bare skin, **`6.5×`** lower than Charlie (proved Charlie is identically **`0.00`** at exact backlit rim!), **`5.1×`** lower than Zeltner LTC (which over-brightens front-rim `3.0×`, under-predicts backlit rim `3.6×`, loses `1.53×` directional anisotropy, and violates reciprocity `80.8%` vs our **`1.21e-15`**!).
11. **6-Band Spectral 2-Layer BioSkin Basis & Forensic Chromophore Calibration (T03):**
    - **18 WGSL `vec3f` ALU ops, 0 textures, 0 branches:** matches 201-band 12-stream spectral Adding–Doubling to **`0.00521` RGB RMSE** and sub-JND **$\Delta E_{00} = 0.21\text{–}0.61$** across Fitzpatrick I–VI, lips, under-eye, and Orc biliverdin — solving both *"too orange R/G=2.2"* and *"orange lips on dark skin"*.
12. **Shift-Invariant `laplace_3b` / Adaptive `mboit_4pow` `K=8+Tail` Hair + Passive `PKM-DS` Dual Scattering + 1-Jet Frenet AA (T05):**
    - Proved Truncated `K=8` leaks `47.2` sRGB codes and TressFX ShortCut bleeds `58.3` codes on backlit rims; `laplace_3b` cuts that **`6.6×`** in 1 pass, `mboit_4pow` cuts it **`18×–37×`** (`0.02–2.05` codes).
    - **Exact `PKM-DS`** fixes Zinke (2008)'s **`+38%` neon silver flyaway halo** and `2–17×` dark-hair over-darkening to **`~0.001`** vs 100k MC with $T+R \le 1$ identically everywhere.
    - **1-Jet Frenet Curvature Broadening** cuts curved-strand specular error **`63×–133×`** (`207.5% → 1.56%`); isotropic Gaussian ribbon AA matches `erf` to **`9.4e-6`** with `0%` coverage noise at 1 spp; pure `@compute` tile-binned rasterizer cuts hair time **`28.3 ms → ~3.3–5.9 ms`** (`0 LOC` in `crates/`).
13. **Wave-Optics Audit: 14-ALU Airy Corneal Tear Lipid (`2.34×` Catchlight Boost) & 22-ALU Structural Rayleigh Iris (T13 + T08):**
    - Proved `80 nm` corneal tear lipid boosts catchlights **`2.34×`** (`2.50% → 5.87%`, **`18.24 ΔE_00`**) in 14 ALU ops; 22-ALU 1-parameter Rayleigh–melanin iris generates the entire blue→green→hazel→amber→brown human gamut (`0.43–1.75 ΔE_00` vs 201-band AD, zero blue pigment).
    - Verified 2-surface Gullstrand cornea–aqueous iris caustic (**`3.25×`** opposite-side brightening on raking Rig 1), closed-form upper-eyelid spherical-cap shadow (`0.0018` MC error), and red mucosal oral-cavity radiosity fixing back-teeth gray smear (`R/G: 1.10 → 4.54–6.96`).
14. **Elastic Bilayer Wrinkle Buckling + `768 KB` Muscle Green's Basis (T04):**
    - Scale-invariant 1-jet wrinkle slope covariance $\mathbf{C}_{\text{wrinkle}} = 2\max(0, -\varepsilon_{\min}-\varepsilon_c)\mathbf{k}\mathbf{k}^\top$ (`1e-15`), exact `1.89→4.80 mm` age 20→65 wavelengths, `0.0°–4.8°` crease alignment across all 4 facial zones (solving GNM's dead brow/forehead), wired straight into `continuum_pullback`.
15. **Active-Strain Log-Barrier Incompressible Lip Pucker & `0%`-Buried Kirchhoff–Cosserat Grooms (T10 + T06):**
    - Solved deep lip pucker (`-0.31%` vol error, **`0` inverted tets**, `+2.91 mm` anterior eversion, `0.000004 mm` Orc tusk overlap, `8.88e-16 mm` `DrapeBasis.bin` ABI round-trip).
    - Exact Kirchhoff–Cosserat $SO(3)$ curls (`0.00000 mm` head penetration, `1.093×` tip-to-root gravity curl recovery) + tarsal-frame lashes (`0.000%` buried across all 5 blink/squint poses vs `96.82%` before).
16. **Unified `385.5 KiB` Biophysical Story-State PDE Atlas & 4-Way Non-Average Identity Manifold (T11 + T12):**
    - Emergent `0.88°` radiating burn puckers, `1.98×` aligned scar collagen anisotropy, depth-graded follicle kill, `7.98e-16` mass-conserving 14-day bruise PDE working on Fitz II & V.
    - Proved monolithic Orc `88%` similarity law (`rho²/(rho²+1) = 0.8794`), 4-way Bone/Fat/$Z_2$-Asymmetry/13-Handle Orc factorization (`1.57×` stronger landmarks, intra-orc cosine `-0.198`), Hybrid $SE(3)/SO(3)$ expression transfer (`12.4×–15.8×` better than linear blendshapes), and missing-jaw Neumann Poisson masking (`4.17×` cleaner contralateral jaw).
17. **Differentiable Biophysical Inversion vs Pixel-Projection Cheating (T14):**
    - Beat pixel-projection by **`+21.94 dB`** on novel oblique daylight (`51.82` vs `29.88 dB`) and **`+14.70 dB`** on story edits (`55.33` vs `40.63 dB`).

---

## Part 2 — Real Shipped Bugs Caught & Verified in Loft / Vera GNM / Skyrim Max (19 Concrete Bugs!)

1. `stdlib/materials/glint_ggx.wgsl:45-48`: **`+32.66%`** expectation bias in `glint_count` (`1+(n-1)p` + lower clamp).
2. `stdlib/materials/glint_ggx.wgsl:96,181-185`: **`+78.8%` (gold) to `+225.9%` (white conductor)** brightness jump across `12→64` fade + **`57.55%` Helmholtz reciprocity violation**.
3. `stdlib/materials/glint_ggx.wgsl:152`: **64-iteration QMC loop runs on every far pixel to infinity**.
4. `stdlib/materials/openpbr.wgsl:147,262,300`: **128-iteration `op_aniso_dfg` QMC loop** fires whenever `alpha.x != alpha.y` (`2.12×–2.42×` real Metal slowdown!).
5. `stdlib/materials/continuum.wgsl:154,162,169`: Throws away already-stored `(s_u², s_u·s_v, s_v²)` anisotropy into isotropic scalar trace (`0.5*tr(C)` is `2×`–`4×` low on major axis = `28%` roughness error).
6. `stdlib/materials/continuum.wgsl:289-292`: `continuum_fast_far_brdf` overshoots white furnace by **`+47.21%`** at grazing (`+31.67%` at 89°).
7. `stdlib/materials/continuum_granite.wgsl:151,113`: Macro aplite vein explodes **`179.5×`** across zoom (`0.2 mm → 20 m`); runoff inflates **`4.37×`**.
8. `stdlib/materials/continuum_granite.wgsl:259,321,339-348`: Unfolded ledge variance, `fp.width_m` passed instead of `min_axis_m`, `12.30%` flake zoom drift, and **`17.97 sr⁻¹`** flake reciprocity violation.
9. `stdlib/materials/continuum_bronze.wgsl:364,426,400-423,428,328,369`: Double `(1-metalness)` makes cuprite **`-38.0%` too dark**, single-scatter loses **`-58.0%`** at `r=0.9`, non-reciprocal powder sheen, `5.72×` over-counted brush `micro_loss`, and `r_rub <= 0.48` far-field clamp.
10. `out/aaa_hero_unified/gnm_unified_rig.wgsl:403`: **`do_drape` gates on `has_tusks`**, silently disabling `DrapeBasis.bin` on all humans & elves! (T10)
11. `out/aaa_hero_unified/gnm_face_unified.wgsl:697` & `base_dermis`: Pre-baked orange dermis (`R/G=1.484`) + orange `epi_floor` (`R/G=1.68`) + `0.56×` lip melanin slash cause both fair-skin orange (`R/G=2.2`) and dark-skin neon orange lips (`ΔE_00 = 7.5–11.9`)! (T03)
12. `out/aaa_hero_unified/gnm_face_unified.wgsl:330,1066`: `rough * 0.92` blurs skin highlights `2×` too wide; fake `/ (1 + 2.5*r²)` energy norm. (T02)
13. `out/aaa_hero_unified/gnm_face_unified.wgsl:886-910,1117-1126`: Double-counted iris specular (`coat_weight=0.85` under cornea), unlit emissive white tear strip, and missing episcleral HbO2 + lid shadow → porcelain stare. (T08)
14. `out/aaa_hero_unified/gnm_face_unified.wgsl:976-990`: Achromatic scalar `cavity_att` turns back molars into dead cold gray (`a*=+0.27`) instead of warm mucosal burgundy-umber. (T08)
15. `out/aaa_hero_unified/build_grooms_v2.py`: `96.818%` of eyelashes buried (`-0.33 mm` median) because `build_eyelash_strands` skipped collision and hardcoded `fwd`, and `verify_groom` skipped `grp==5`. (T06)
16. `skyrim_max` `FaceAtlas_skin.bin`: **`190.25 MiB`** blows `128 MiB` cap due to `100% f32` + `53%` dead UV space, while scalar `S.w` throws away `3.40×` median / `14.02×` p90 skin slope anisotropy. (T02)
17. `skyrim_max` `e22.py` lip solver: Quadratic `(J-1)²` penalty finite at `J=0` causes `5–55` inverted tets (`J_min = -0.956`) + missing active-strain $\mathbf{F}_a(\gamma)$ breaks pucker. (T10)
18. `openpbr.wgsl` Burley flat-slab SSS: Loses **`-48%` to `-99.7%`** on backlit `0.5–15 mm` thin ears. (Math-3 / T01)
19. `crates/loft-check/src/`: Dimensional unit check (`E110`) was removed in `bf363272` and is currently dead in HEAD. (Cycle 1 Compiler Audit)

---

## Part 3 — Dead Ends & Math Theatre Honestly Killed (Do Not Resurrect)

| Dead End Killed | Why It Died (Measured Proof) |
|---|---|
| Generic compiler moment propagation through arbitrary `floor`/`xor` noise & branches | Blows `naga_fuse` 96-float register cap; noise still needs `@prefilter` companions (Cycle 1 + Adv-2). |
| Raw Cycle-1 $N_{\text{eff}} = \det(I + \Sigma_p C_h/R_h)^{1/2}$ without $\tilde{\alpha}_{\text{BW}}$ | Undercounts 7-octave fBM glints by **`162×`**; `+I` floor overcounts sparse micro pixels `8,407×` (Adv-1). |
| Linear albedo–slope covariance $\operatorname{Cov}(a, \nabla h)$ | Identically **`0.00%` gain** on symmetric snow/leather/granite/pores (Math-2 + Adv-2). |
| Logit-Gaussian albedo filtering | Catastrophic **`27×` darkening** from mipmap Jensen bias (Math-2). |
| Jacobi–Anger Bessel warp damping $J_0(A\omega)$ | Wrong by **`0.4285`** on real Perlin/fBM warps; CLT kills sign flip at 2 octaves (Math-2). |
| Pure Diffusion WoS SSS for thin ears + `online_nrc` HashGrid/ReLU PDE-residual CV | Quadruple 2022–2026 scooping; Dirac-delta Laplacian sheets blow up variance **`VRF = 0.3×`** & **`6×` bias**; `+18–22%` rim error vs `16–37` step exact RW-RTE (Adv-2 + Math-3). |
| Skin sebum thin-film interference (`n=1.48/1.53`) | **`0.00–0.04 ΔE_00`** chroma — Debye–Waller surface roughness destroys it completely (T13). |
| Hair cuticle diffraction grating (Xia '20/'23) in studio portraits | **`0.40–2.60 ΔE_00`** (`<0.8` composited) — softbox coherence & groom tilt wash it out (T13). |
| 7,491-param `Eq-MLP` as primary hair dual-scattering & `S_aniso` wrinkle MLP | `T05` `PKM-DS` (`15` ALU, exact `T+R<=1`) and `T04` (`768 KB` full-res Green's solver) beat both in speed, accuracy, OOD stability, and story editability (T15). |
| Naive `s > μ` 2-GMM splitting | Hallucinates fake double highlights (`23.4%` error on smooth surfaces) (Math-2). |
| Wikihuman Digital Emily / USC-HairSalon / DiffLocks / CT2Hair in shipping pipeline | Hard license / real-person likeness bans (T15 + `16_TRIPLE_A_MAP.md`). |
