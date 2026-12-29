# Helium-H27 Receipt: SIGGRAPH Tracks A & B CPU Golden Verification

**Script:** [verify_siggraph_ab.py](file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/verify_siggraph_ab.py) (pure Python stdlib, `0` external deps, `0 LOC` touched in `crates/`, `stdlib/`, `scenes/`)  
**Audit Spec:** [05_audit_siggraph_tracks_ab.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/05_audit_siggraph_tracks_ab.md)  
**Command:** `python3 out/expedition_8h_heads/verify_siggraph_ab.py`  
**Result:** **`PASS` in `0.104 s` (`0` NaN/Inf across all checks)**

---

## 1. Track A — Cook #1 (`micro_cavity_transport.wgsl`, `136 B` `f16` `u32[34]`)

- **Test Vector 0 (4-patch analytic pilot):** exact connectivity split `26.910299 pp` (`< 1e-15` vs analytic `0.18*0.72/(1-0.72²)`).
- **Exact `Grooves_0_2D` `136 B` `f16` unpack & Lane 7 `project()` roundtrip:**
  - `34/34` `u32` words match the audit literal bit-for-bit (`136 B`, all 68 unpacked binary16 finite & `>= 0`, all 8 `A[i] > 0`, graph connected to all 4 ports).
  - Unprojected raw `f16` defect confirmed on group 7: `A[7]` raw `0x3132` → `g[7,7] = -3.242493e-05` (**negative**).
  - Lane 7 `project()` fix confirmed: `A[7]` projected `0x3133` → `g[7,7] = +8.964539e-05`, global `min_diag = +7.629395e-06` (`0` negative diagonals).
- **Exact `f32`-faithful port of `micro_cavity_136b.wgsl` (cancellation-free diagonal, one-pass Cholesky `L U = Z`, `S = U^T U`) vs `f64`:**
  - Independent dense `f64` solve vs Cholesky: `< 1e-15`.
  - 4 published edits (`0` white, `4` `0.65`, `8` `0.02`, `9` ramp): `max_f32_vs_f64 = 4.561e-06 pp`, `max_row0_diff = 1.021e-08`, white-furnace residual `1.043e-07` (`f32`) / `2.220e-16` (`f64`).
- **Live recoloring across Fitzpatrick I–VI melanin & Orc olive-ochre albedos (uniform + cavity-depth gradient):**
  - Energy conservation: `max_port_sum = 0.765235 <= 1.0`, `min_port_sum = 0.020419`.
  - Parity vs `f64`: `max_raw_diff = 2.210e-08`, `max_pp_diff = 8.839e-06 <= 1e-4`.
  - Strict monotonicity: **PASS** across Fitzpatrick I → VI (all 3 channels, all 4 port sums, all 16 entries), uniform sweep `[0.02..1.0]`, cavity-depth darkening, and Orc `pale_ochre > olive_ochre > deep_moss`. Orc olive-ochre mid preserves non-human hue order (`G > R > B`).

| Palette | Input Linear RGB | Port 0 Out (Uniform) | Port 0 Out (Depth Gradient) |
|---|---|---|---|
| `Fitzpatrick_I_porcelain` | `[0.790, 0.575, 0.455]` | `[0.729699, 0.492382, 0.374284]` | `[0.551926, 0.377260, 0.288614]` |
| `Fitzpatrick_II_fair_age58` | `[0.660, 0.440, 0.320]` | `[0.581988, 0.360166, 0.251996]` | `[0.443752, 0.277941, 0.195608]` |
| `Fitzpatrick_III_olive_light` | `[0.520, 0.330, 0.220]` | `[0.437087, 0.260698, 0.167901]` | `[0.335898, 0.202267, 0.130925]` |
| `Fitzpatrick_IV_med_brown` | `[0.360, 0.215, 0.135]` | `[0.287137, 0.163831, 0.100381]` | `[0.222462, 0.127780, 0.078561]` |
| `Fitzpatrick_V_dark_brown` | `[0.205, 0.118, 0.072]` | `[0.155729, 0.087289, 0.052530]` | `[0.121514, 0.068364, 0.041219]` |
| `Fitzpatrick_VI_deep_melanin` | `[0.095, 0.056, 0.036]` | `[0.069790, 0.040662, 0.025985]` | `[0.054711, 0.031927, 0.020419]` |
| `Orc_pale_ochre_highlight` | `[0.450, 0.435, 0.205]` | `[0.369563, 0.355491, 0.155729]` | `[0.285047, 0.274402, 0.121514]` |
| `Orc_olive_ochre_mid` | `[0.285, 0.315, 0.135]` | `[0.221965, 0.247666, 0.100381]` | `[0.172577, 0.192291, 0.078561]` |
| `Orc_deep_moss_shadow` | `[0.165, 0.205, 0.088]` | `[0.123813, 0.155729, 0.064512]` | `[0.096777, 0.121514, 0.050587]` |
| `Orc_scar_collagen` | `[0.410, 0.355, 0.295]` | `[0.332340, 0.282696, 0.230479]` | `[0.256853, 0.219073, 0.179113]` |

---

## 2. Track B — Cook #3 (`kac_rice_glints.wgsl` + `glint_ggx.wgsl` Convergence)

*Attribution & scope note per audit:* deterministic Gaussian reference kernel only (Gardashov 2011 prior-art, `doi:10.2478/s13533-011-0016-4`); no killed non-Gaussian/universal-tail claims invoked.

- **Exact `(H4, Delta4, eta)` invariants (7 named spectra + 16 random affine maps + degenerate guards):**
  - Named spectra (`isotropic`, `separable`, `near_separable`, `stretched_isotropic`, `strongly_anisotropic`, `rotated`, `bimodal`): `max_rel_err = 2.220e-16`, `max_trace = 0.000e+00`, `max_var_rel = 2.420e-14`.
  - Affine invariance: raw unwhitened `max_err = 4.129e-08` (expected cancellation at `66.7:1 * 100:1` aspect ratio); after offline `Sigma_g^{-1/2}` whitening `max_whitened_err = 2.043e-14`.
  - Rank-1 / zero degenerate guard returns `0.0` (`0` NaN/Inf).
  - Slope-plane integral `∫ rho(s) ds` vs `sqrt(H4) * c(eta)`: `rel_err = 1.076e-06`.
- **21-node rationalized cancellation-free `c(eta) ∈ [2/π, 2/3]`:**
  - Quadrature substitution `u = s² / (1 - s)²` matches all 21 nodes: `max_c_err = 2.354e-14`, `max_cp_rel_err = 1.949e-14` (19/19 interior `c'(eta) > 0`), exact endpoints `2/π = 0.636619772367581` and `2/3 = 0.666666666666667`, strict monotonicity across all 20 adjacent pairs.
  - `f32` LUT in `t = sqrt(eta)` (501-point sweep): strictly bounded in `[2/π, 2/3]`, monotone, `max_err = 5.523e-05`.
- **8-point Palm tail reference table (`y ∈ [1, 1e6]`) + overflow/underflow guards:**
  - `max_rel_err = 4.075e-08`; extreme `iso_pdf_d(±1e4)` and `bessel_k0(1e-30, 1e3)` all finite.
- **Smooth convergence: discrete close-up lipid glints → analytic GGX at portrait distance (`alpha = 0.28`, `micro_r = 0.075`, `density = 2.0e11 /m²`, 8×8 tile + extreme `1e-12..10 m` guards):**

| Footprint | `fp (m)` | Aspect | `fade` | Mean / GGX | Sparkle `CV` | Max Rel Err vs GGX |
|---|---:|---:|---:|---:|---:|---:|
| `closeup_5um` | `5.0e-6` | `1.0` | `0.0000` | `0.85703` | `2.51701` | `11.396218` |
| `closeup_15um` | `1.5e-5` | `1.0` | `0.0000` | `1.04746` | `1.16781` | `3.527276` |
| `closeup_40um` | `4.0e-5` | `1.0` | `0.0000` | `0.92509` | `0.36705` | `0.944119` |
| `blend_120um` | `1.2e-4` | `1.0` | `0.0185` | `1.00579` | `0.14654` | `0.359121` |
| `blend_180um` | `1.8e-4` | `1.0` | `0.4553` | `0.99686` | `0.05577` | `0.175596` |
| `blend_220um` | `2.2e-4` | `1.0` | `0.9112` | `0.99906` | `0.00801` | `0.020573` |
| `portrait_309um` | `3.09e-4` | `1.0` | `1.0000` | `1.00000` | `0.00000` | `0.000000` |
| `portrait_309um_aniso4` | `3.09e-4` | `4.0` | `1.0000` | `1.00000` | `0.00000` | `0.000000` |
| `wide_1mm` | `1.0e-3` | `1.0` | `1.0000` | `1.00000` | `0.00000` | `0.000000` |
| `wide_2mm_aniso8` | `2.0e-3` | `8.0` | `1.0000` | `1.00000` | `0.00000` | `0.000000` |

## 3. Scope Guardrail

- Only created:
  - `out/expedition_8h_heads/verify_siggraph_ab.py`
  - `agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/27_siggraph_ab_verify_receipt.md`
- `0 LOC` edited in `crates/`, `stdlib/`, `scenes/`.
- Ready to gate downstream WGSL ports of `stdlib/materials/micro_cavity_transport.wgsl` and `stdlib/materials/kac_rice_glints.wgsl`.
