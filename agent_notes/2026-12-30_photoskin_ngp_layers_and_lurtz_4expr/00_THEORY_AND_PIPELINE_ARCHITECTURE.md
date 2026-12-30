# PhotoSkin++, Decoupled PBR Layers, 3×3 Anchor Grids & Lurtz 4-Expression Tables

**Date:** 2026-12-30  
**Scope:** First-principles theoretical synthesis and verified systems architecture for Loft's character pipeline (`0 LOC` in `crates/`).  
**Primary evidence:** `tools/render_9view_anchor_grid.py`, `tools/photoskin_basis.py`, `tools/photoskin_delight.py`, `tools/photoskin_pack.py`, `tools/run_photoskin_s0.py`, `tools/run_photoskin_lurtz.py`, `tools/blind_part_swap.py`, `tools/blind_ab_judge.py`, `stdlib/skin/km_lut.wgsl`, `stdlib/skin/photoskin_splat.wgsl`, `stdlib/rig/skin_wrap.wgsl`, `scenes/head_hero_v2/`, `scenes/lurtz_hero/`, and live RTX 4080S / RTX 5080 Vulkan receipts in `out/expedition_8h_heads/spurts/`.

---

## Executive Summary

Monolithic RGB radiance fields (**Instant-NGP**, **3DGS**) optimize observed pixel color directly under baked illumination. That representation collapses geometry, diffuse albedo, subsurface transport, specular film, and shadow occlusion into view-specific coefficients that break under relighting and resist clean skeletal articulation.

Loft's PhotoSkin++ architecture separates the inverse problem into **two physically orthogonal stages** anchored to a single canonical mesh topology (`17,821` cage / `70,956` refined GNM vertices for humans; `18,203` vertices for Lurtz):

1. **Stage A (`Clay → 3D Morphology`):** Recover neutral skull, orbital shelf, lid margin, nostril cavity, ear cartilage, and cheek volume from matte bald gray clay alone—zero pigment, zero eye glare, zero hair occlusion.
2. **Stage B (`Photo → Physical PBR Skin Layers`):** Freeze decoded geometry, remove known studio lighting **without dividing by irradiance**, and project residuals into **chromophore delta fields (`104²×6`)** plus **discrete 6-byte vector creases and pigment marks** (`≤ 506,000 B` = `494.14 KiB < 500 KiB`).

Combined with the **3×3 pixel-locked clay anchor grid**, the **Distilled Basis synthesizer**, **Dropsit GPU Skin Wrap**, and **Lurtz's 4-expression compact tables (`54.6 KB` zlib `ExprDeltas.bin`, `3.30 ms` / `302 FPS` RTX 5080)**, Loft achieves deterministic relighting, animation, and cross-identity synthesis inside `0 LOC` in `crates/`.

---

## 1. Why Decoupled Two-Stage Optimization Beats Monolithic RGB Instant-NGP / 3DGS

### 1.1 Comparative Landscape

| Dimension | Instant-NGP (RGB) | 3D Gaussian Splatting (3DGS) | Nobody (`EddizEge/nobody`) | Inés 3D (`track4.coils.1`) | Humanoit (`azakhary/humanoit`) | **Loft PhotoSkin++** |
|---|---|---|---|---|---|---|
| **Primary representation** | Hash-grid MLP $\sigma(\mathbf{x}), \mathbf{c}(\mathbf{x},\mathbf{d})$ | Unstructured anisotropic Gaussians + SH | GNM + binary shape tables + `104²` delta field + `12k/17k` ASCII marks | GNM + multiview rest offsets + 4K baked PNGs + `142k` hair splats + `46.7k` coils | Procedural/GLB head + 51 actions + spectral tone tint + hybrid strand/card locks | Canonical GNM / creature cage + `LPSKPP01` (`≤ 506,000 B`): shape + `104²×6` delta field + `≤12k/17.2k` 6B vector marks |
| **Per-hero footprint** | ~16–64 MB hash table + MLP | ~10–150 MB (SH2/3 cov + opacity) | ~425 KB TS/Base64 tables (age-58 master) | ~113 MiB portrait assets (incl. two 4K PNGs, `3.48 MiB` `.spz`) | Multi-MB GLB + baked groom/maps | **`506,000 B`** (`494.14 KiB < 500 KiB`) per human hero; Lurtz tables **`54.6 KB` + `147.7 KB` zlib** |
| **Albedo–geometry decoupling** | Coupled (view-dep color compensates wrong $\sigma$) | Coupled (floaters & SH absorb normal/shadow error) | **Decoupled** (bald clay → shape, then delight → marks) | Partially coupled (`skin_dc_4k.png` carries baked diffuse lighting) | Analytic/authored (no multi-view inverse fit) | **Strictly decoupled** (`Clay → Mesh` frozen before `Photo → PBR Layers`) |
| **Universal relighting** | Fails (shadows & specular baked in SH/MLP) | Fails (needs separate BRDF inverse pass) | **Yes** (KM + Burley SSS + studio rig) | Limited (baked diffuse + SH tissue gain) | **Yes** (analytic shaders) | **Yes** (31-band KM LUT + dual-lobe GGX + live shadow/GI) |
| **Articulation & expression** | Hard (needs cage/deform MLP; tears on jaw gape) | Hard (cov shearing/popping on deep folds) | Fixed head rig + age/expression terms | Strong (68 OpenXR channels + 6→12→3 tissue net) | Strong (51 actions + live 33-pt lid shell + strain) | **Strong** (GNM rig + `Dropsit` polar-rot wrap + `ExprDeltas.bin` zero-flip jaw hinge) |
| **Warm runtime mark cost** | Per-ray MLP eval | Sorting + α-blend splats | Load-time additive `R16F`/`RG16F` splat | Continuous splat + coil render | Fixed draw layers | **`0.0 ms` warm mark cost** (single-writer tile splat `on dirty`: `0.559–0.602 ms` load once) |
| **Multi-identity synthesis** | Blending hash weights blurs/collapses | Cannot average unordered point sets | Single-hero master tables | Single subject | Parametric sliders | **Non-blurring Distilled Basis** (`tools/photoskin_basis.py`) |

> **Core architectural thesis:** *Nobody* proved the compact parametric + vector-mark decomposition; *Inés* proved separate bulk/fiber/film representations for opacity and motion; *Humanoit* proved boundary coherence (one posed lid/lip contour driving shadow, tear meniscus, and lash root). Loft merges all three into a single deterministic, fixed-budget GPU pipeline—while avoiding the baked-lighting trap of `3DGS` / `Instant-NGP` and `Inés`'s `skin_dc_4k.png`.

### 1.2 The Albedo–Geometry Ambiguity

Under direct linear radiance $I(\mathbf{x}, \boldsymbol{\omega}_o)$ from known lights $\{(\mathbf{l}_k, L_k, V_k)\}$, a lambertian-plus-film pixel obeys:

$$
I(\mathbf{x}, \boldsymbol{\omega}_o) = e_v \mathbf{w}_v \odot \left[ \frac{\boldsymbol{\rho}(\mathbf{x})}{\pi} \sum_{k} V_k(\mathbf{x})\, L_k\, \max\!\big(\mathbf{n}(\mathbf{x}) \cdot \mathbf{l}_k, 0\big) + f_{\text{spec}}(\mathbf{n}, \boldsymbol{\omega}_o, \mathbf{l}_k; o, r) \right].
$$

For a single image (or view-inconsistent radiance field), infinitesimal perturbations $(\delta \boldsymbol{\rho}, \delta \mathbf{n})$ sit in a **rank-deficient nullspace**:

$$
\frac{\delta \boldsymbol{\rho}}{\pi} E(\mathbf{x}) + \frac{\boldsymbol{\rho}}{\pi} \sum_k V_k L_k \big(\delta \mathbf{n} \cdot \mathbf{l}_k\big) \approx 0.
$$

- A depressed **malar groove** or **wrong nostril slope** lowers $\mathbf{n}\cdot\mathbf{l}_k$. Monolithic RGB optimizers (Instant-NGP, 3DGS, naive photometric fitting) absorb the missing shadow as **darker albedo** or view-dependent SH sheen—leaving the geometry flat and causing the dark patch to stay painted on when the light reverses.
- Conversely, matte neutral bald clay fixes $\boldsymbol{\rho}(\mathbf{x}) \equiv \rho_0$ (constant scalar albedo, e.g., `0.50` human / `0.48` Lurtz), $o = 0$, and removes hair/lash/iris confounders. Every residual pixel gradient now constrains **surface orientation $\mathbf{n}(\mathbf{x})$ and silhouette contour** exclusively:

$$
\mathcal{L}_{\text{clay}}(\Delta \mathbf{c}, h, \Delta_{\text{local}}) = \mathcal{L}_{\text{lmk}} + \mathcal{L}_{\text{sil}} + \sum_v \psi_{\text{Huber}}\!\big(I_v^{\text{clay}} - \hat{I}_v^{\text{clay}}(\mathbf{X})\big) + \mathcal{L}_{\nabla I} + \lambda_L \|L \Delta\|_2^2 + \lambda_R \mathcal{R}_{\text{rigid}} + \mathcal{B}_{\text{barrier}},
$$

parameterized directly through the shipping subdivision decoder $\mathbf{X} = S(\mathbf{X}_0 + \Delta \mathbf{c}) + \mathbf{N}\cdot h + \Delta_{\text{local}}$ with zero-flip triangle, eye-clearance, and nostril-opening barriers (`tools/photoskin_clay_fit.py`). Once Stage A converges and quantizes, geometry is **frozen** for Stage B.

### 1.3 Irradiance-Division Blowup vs. Regularized Forward Transport

Naive intrinsic decomposition estimates diffuse albedo by dividing linear image intensity by rendered irradiance:

$$
\hat{\boldsymbol{\rho}}_{\text{div}}(\mathbf{x}) = \frac{I(\mathbf{x})}{\max\!\big(E(\mathbf{x}), \epsilon\big)}.
$$

With additive sensor/diffusion noise $\eta$ ($\operatorname{Var}(\eta) = \sigma_\eta^2$), error variance explodes quadratically inside deep cavities (nostrils, orbital folds, nasolabial undercuts, grazing jawlines):

$$
\operatorname{Var}\!\big(\hat{\boldsymbol{\rho}}_{\text{div}}\big) = \frac{\sigma_\eta^2}{\max(E(\mathbf{x}), \epsilon)^2} \xrightarrow{E \to 0.01} 10^4\,\sigma_\eta^2.
$$

Any 1-pixel normal mismatch near a shadow terminator triggers division-by-near-zero ringing, creating bright "haloed" alar wings and blown-out socket bruises.

Loft's delighter (`tools/photoskin_delight.py`) **never divides by irradiance**. Instead it solves a damped Gauss–Newton / matrix-free CG problem directly in **forward linear radiance space** with Huber weighting ($\delta = 1.5\sigma$), shadow-visibility gating, prior anchoring, and Laplacian smoothness on the `104×104×6` material field $\mathbf{m} = (\ln M, \ln \mathrm{Hb}, \mathrm{O}_2, \mathrm{Bili}, o, r)$:

$$
\min_{\mathbf{m},\, \{e_v, \mathbf{w}_v\}} \sum_{v,\mathbf{x} \in \Omega_{\text{clean}}} w_{v,\mathbf{x}}\, \psi_{\text{Huber}}\!\Big(I_{v,\mathbf{x}} - e_v \mathbf{w}_v \odot \hat{I}_{\text{fwd}}(\mathbf{m}(\mathbf{u}); \mathbf{n}, \mathbf{v}, \mathbf{L}, V)\Big) + \|\Lambda_p(\mathbf{m} - \mathbf{m}_0)\|_2^2 + \|\Lambda_s \nabla \mathbf{m}\|_2^2.
$$

When $E(\mathbf{x}) \to 0$, the forward Jacobian $\partial \hat{I}_{\text{fwd}} / \partial \mathbf{m} \propto E(\mathbf{x}) \to 0$ **naturally vanishes**: shadowed pixels contribute zero destabilizing gradient, and unobserved cavities smoothly relax to the prior $\mathbf{m}_0$ instead of exploding to $\infty$.

### 1.4 Optical-Depth Calibration: Beer–Lambert Inverse Proxy vs. 31-Band Kubelka–Munk

At **runtime**, Loft shades skin using a **31-band (400–700 nm, 10 nm step) two-layer Kubelka–Munk LUT** (`stdlib/skin/km_lut.wgsl`, adapted from Nobody's `cizici/renk.ts` and calibrated to BioSkin/Jacques baseline, Prahl $\mathrm{Hb}/\mathrm{HbO}_2$, and PhotochemCAD 119 bilirubin):

- Scattering coefficient: $S(\lambda) = 2.3\,(\lambda / 500)^{-1.421}\;\mathrm{mm}^{-1}$, epidermal path $0.06\,\mathrm{mm}$.
- Multi-bounce internal reflection inside dielectric epidermis ($\mathrm{IOR} \approx 1.4$): $R_{\text{eff}}(\lambda) = \frac{0.47\,R(\lambda)}{1 - 0.53\,R(\lambda)}$ (nonlinear saturation with chromophore load).
- Spatially coupled Burley SSS diffusion radius (`d₀ = 0.36 mm` red baseline driven by local blood, eliminating the earlier `57×` excess 4 mm red blur caused by `d₀ = 0.643 mm`).

During **offline delighting**, `tools/photoskin_delight.py` uses a smooth, analytically differentiable 2-pass **Beer–Lambert optical-depth proxy** over RGB proxy bands `(620, 540, 460 nm)`:

$$
\boldsymbol{\tau}(\mathbf{m}) = e^{\ln M}\boldsymbol{\alpha}_{\text{mel}} + e^{\ln \mathrm{Hb}}\big(\mathrm{O}_2 \boldsymbol{\alpha}_{\mathrm{HbO}_2} + (1-\mathrm{O}_2)\boldsymbol{\alpha}_{\mathrm{Hb}}\big) + \mathrm{Bili}\,\boldsymbol{\alpha}_{\text{bili}}, \qquad \boldsymbol{\rho}_{\text{BL}} = \boldsymbol{\rho}_0 \odot e^{-\boldsymbol{\tau}(\mathbf{m})}.
$$

Its Jacobian wrt log chromophores stays strictly finite and well-conditioned everywhere ($\partial \boldsymbol{\rho}_{\text{BL}} / \partial (\ln M) = -\boldsymbol{\rho}_{\text{BL}} \odot M\boldsymbol{\alpha}_{\text{mel}}$). Crucially, however, raw Beer–Lambert log levels differ systematically from 31-band KM's nonlinear internal-reflection curve. Writing raw BL values straight into KM causes "sunburn" and "black-eye bruise" shifts.

Commit `04b0b1df` (`tools/run_photoskin_s0.py:1182–1205`, `scenes/head_hero_v2/pass_bake.wgsl:225–265`) resolves this by converting channels `0..3` into **Nobody-style bounded relative deltas centered at the exposed cheek/forehead median**:

$$
\Delta m_c(\mathbf{u}) = \operatorname{clip}\!\Big(s_c \cdot w_{\text{conf}}(\mathbf{u}) \cdot \big(m_c^{\text{BL}}(\mathbf{u}) - \operatorname{median}_{\Omega_{\text{clean}}}(m_c^{\text{BL}})\big),\; [l_c, h_c]\Big),
$$

with conservative KM-to-BL gains $s = (0.58, 0.55, 0.60, 0.50)$, bounds $\Delta \ln M, \Delta \ln \mathrm{Hb} \in [-0.55, +0.55]$, $\Delta \mathrm{O}_2 \in [-0.18, +0.18]$, $\Delta \mathrm{Bili} \in [-0.12, +0.20]$ (and GPU guards suppressing lip/ear/lid bleed via `ps_skin_guard = (1 - 0.85·lip)(1 - ear)` and `ps_pig_guard = ps_skin_guard·(1 - 0.75·lid)`), while channels `4..5` (`oil`, `roughness`) stay physical. This preserves Loft's calibrated KM baseline exactly while transferring real per-subject cheek flush, temple tanning, and vascular mottling.

### 1.5 Canonical UV/Topology Anchoring & The `≤ 506,000 B` (`LPSKPP01`) Contract

Every learned detail is stored in **canonical GNM UV / rest coordinates** rather than world-space voxels or camera-bound Gaussians. The shipping `LPSKPP01` container (`tools/photoskin_pack.py`) enforces 16-byte section alignment, CRC32 checksums, template/UV hashes, and a hard **`506,000 B` (`494.14 KiB < 500 KiB`)** cap (`6,000 B` headroom to `512,000 B`):

| Offset | Section | Budget (B) | Payload |
|---:|---|---:|---|
| `0` | Header + directory + codebooks | `4,096` | Magic `LPSKPP01`, hashes, scales, bounds, CRCs |
| `4,096` | Cage deltas (`LFTD1`) | `84,368` | `17,821 × 3` int8 mm deltas + header |
| `88,464` | Refined normal heights | `70,960` | `70,956` int8 heights (`0.02 mm` nominal step) |
| `159,424` | Sparse local XYZ | `16,384` | Up to `2,048 × 8 B` (`17b` vid, `3×15b` @ `0.001 mm`, `2b` flags) |
| `175,808` | Material delta field | `64,896` | `104 × 104 × 6` uint8 (box `[0.20, 0.27, 0.60, 0.60]`) |
| `240,704` | Relief creases (`kab`) | `72,000` | Up to `12,000 × 6 B` (48-bit oriented even/odd crease atoms) |
| `312,704` | Pigment marks (`renk`) | `103,184` | Up to `17,196 × 6 B` (48-bit spot/capillary atoms) |
| `415,888` | Groom guides + scalp field | `65,536` | Rooted guides + `64²×4 B` scalp variation |
| `481,424` | Wrap/eye/oral/tissue meta | `24,576` | Action calibration, wrap anchors, lid/oral params |
| — | **Total** | **`506,000`** | **No external compression assumed** |

Each discrete **6-byte (48-bit) vector mark** bit-packs `[0..12) U`, `[12..24) V`, `[24..30) θ₆ ∈ [0, π)`, `[30..34) size₄ = (iv << 2 | ib)`, `[34..40) g₀`, `[40..46) g₁`, `[46..48) cls₂`. At bake/dirty time, `stdlib/skin/photoskin_splat.wgsl` executes a deterministic **single-writer-per-texel, zero-atomic** tiled gather (`16×16` workgroups, CSR sorted tile lists, local UV-to-mm metric Jacobian $J$, anti-aliased cross-stroke width $s_e = \sqrt{\sigma^2 + \|J^T \mathbf{e}_\perp\|^2 / (12 D^2)}$) emitting exact even/odd crease heights, analytic UV gradients $\mathbf{g}_{uv} = J^T \mathbf{g}_{\text{mm}}$, slope moments $(g_u^2, g_u g_v, g_v^2)/64$, and cubic B-spline `104²` field values into stacked `rgba16f` sheets (`1024×3072`, `0.559–0.602 ms` load once; **`0.0 ms` warm per-frame mark cost**).

Because every mark and field texel rides **inside rest UV space**, two capabilities fall out for free:
- **Universal relighting:** Reversing a key lamp flips the bright/dark sides of every crease while stains remain pinned to skin (`BasePigment` and `BaseRelief` carry zero baked illumination).
- **Articulated animation:**
  - *Humans:* Expression morphs deform vertices and normals; slope moments remain energy-conserving via variance filtering; `on dirty` caches static rest maps separate from live expression.
  - *Arbitrary creatures (`Dropsit` GPU Skin Wrap, `stdlib/rig/skin_wrap.wgsl`):* Bind any compatible sculpt to the GNM driver via 53 landmarks + biharmonic warp, then transport full rest offsets tangentially using the barycentric anchor $\mathbf{q}$ and polar frame rotation $R$: $\mathbf{x}' = \mathbf{x} + w\big[(\mathbf{q}' - \mathbf{q}) + (R - I)(\mathbf{x} - \mathbf{q})\big]$, extracting compressive strain $\max(0, 1 - \sigma_{\min})$ to deepen aligned folds and perfuse blood while keeping armor/horns rigid ($w=0$).
  - *Lurtz (`scenes/lurtz_hero/pass_rig.wgsl`):* Zero-flip anatomical jaw hinge layered cleanly with `ExprDeltas.bin` (§3).

---

## 2. The `3×3` Pixel-Locked Anchor-Grid Breakthrough (`tools/render_9view_anchor_grid.py`)

### 2.1 Why Per-View Diffusion Fails Without a Spatial Anchor

Generating target views one prompt at a time lets diffusion image generators silently resample **focal length, head scale, inter-canthal ratio, brow height, and identity** independently across views. Our own live alignment telemetry from `out/photoskin/s0_distill_stats.json` and `out/photoskin/s1_distill_stats.json` exposes the severity under the strict `1 px` median / `2 px` p95 similarity gate (4-DOF translation + uniform scale + roll, **no dense warping**):

| Hero & Pair | Median anchor err (px) | p95 anchor err (px) | Scale / IoU note | Strict 2 px gate |
|---|---:|---:|---|---:|
| `s0` · `front_clay` | `1.057` | `3.031` | IoU `0.957` | Reject |
| `s0` · `34_clay` | `1.352` | `6.559` | IoU `0.931` | Reject |
| `s0` · `front_photo` | `1.404` | `5.764` | IoU `0.981` | Reject |
| `s0` · `34_photo` | **`20.470`** | **`31.664`** | IoU `0.888` (`42°/+1°`) | **Reject** |
| `s1` · `front_clay` | `1.697` | `3.962` | IoU `0.952` | Reject |
| `s1` · `34_clay` | `0.812` | `6.094` | IoU `0.941` | Reject |
| `s1` · `front_photo` | **`16.522`** | **`57.080`** | IoU `0.898` | **Reject** |
| `s1` · `34_photo` | **`23.938`** | **`94.117`** | Scale `0.9018` (`-9.8%` drift!), IoU `0.831` | **Reject** |

Even on `s0` (where front IoU was `0.981`), independent `3/4` generation slipped by `20.5 px` median (`31.7 px` p95); on `s1`, `front_photo` and `34_photo` drifted by `57–94 px` p95 with nearly `10%` scale mismatch—destroying cross-view mark registration unless rejected.

### 2.2 Single-Pass `3×3` Pixel-Locked Clay Conditioning

`tools/render_9view_anchor_grid.py` eliminates per-view drift at the source by rasterizing all 9 canonical `plens_camera_at` viewpoints into a single borderless **`1536×1536`** grid (`3×3` tiles of `512×512`) matching Loft's exact projection (`85 mm` lens, `24 mm` vertical sensor; human `1500 mm` pivot `(0,278,68)` key-only matte clay albedo `0.50`; Lurtz `1260 mm` pivot `(0,264,60)` albedo `0.48`):

```text
+-----------------------+-----------------------+-----------------------+
| [0] (-90°,   0°)      | [1] (-45°,   0°)      | [2] (  0°,   0°)      |
| Left Profile  [train] | Left 3/4      [train] | Front Anchor  [train] |
+-----------------------+-----------------------+-----------------------+
| [3] (+45°,   0°)      | [4] (+90°,   0°)      | [5] (  0°, +25°)      |
| Right 3/4     [train] | Right Profile [train] | High Crown    [train] |
+-----------------------+-----------------------+-----------------------+
| [6] (  0°, -25°)      | [7] (-30°,   0°)      | [8] (+30°,   0°)      |
| Low Nostril   [train] | Held-out Left [SEALED]| Held-out Right[SEALED]|
+-----------------------+-----------------------+-----------------------+
```

Passing this single `3×3` clay sheet into Nano Banana / `$imagegen` forces the diffusion model's **self-attention to attend across all 9 tiles simultaneously**, locking:
- **Identical identity, age, asymmetries, scars, and cranial proportions** across all 9 angles in one draw.
- **Exact focal-length & framing parity** per tile (verified JSON metadata saved alongside: `out/photoskin_s0/targets/s0_anchor_3x3.json`, `out/photoskin_lurtz/targets/lurtz_anchor_3x3.json`).
- **Clean train / validation split in one pass:** 7 views (`0°, ±45°, ±90°, +25°, -25°`) drive fitting; **`±30°` tiles (`[7]`, `[8]`) remain sealed** as strict held-out interpolation checks.

### 2.3 Scaling to an Infinite Distilled Basis (`tools/photoskin_basis.py`)

Because every distilled hero shares identical GNM topology (`17,821` cage / `70,956` refined vertices), `template_hash`, `field_dim = 104`, and `field_box = [0.20, 0.27, 0.60, 0.60]`, $K$ distilled archives form a **generative character basis** synthesizing novel `≤ 506,000 B` `LPSKPP01` heroes with **zero runtime diffusion and zero runtime PNGs**:

1. **Regional shape blending** across 7 anatomical regions (`neck_scalp`, `forehead`, `orbital_hood_bags`, `cheekbones`, `nose_nasolabial`, `lips_chin`, `ears`): blends $\Delta \mathbf{c}$, $h_{\text{ref}}$, and unioned top-`2,048` sparse $\Delta_{\text{local}}$ vectors using per-region weights $w_{r,k}$ (avoiding global linear-average "clones").
2. **Additive log-optical-depth field blending:** combines `104×104×6` delta fields in log-chromophore space per UV region, scaling chromophores `0..3` by `field_gain` while clamping oil/roughness `4..5` to physical bounds `[lo, hi]`.
3. **Non-blurring stochastic mark-pool sampling:** Averaging 2D spot/wrinkle bitmaps across $K$ identities destroys micro-contrast ($\operatorname{Var}(\frac{1}{K}\sum_k X_k) = \frac{1}{K}\operatorname{Var}(X)$, producing smooth "porcelain soup"). Instead, `_sample_mark_pool` preserves **every individual mark's exact sharpness (`size4`, `g0_6`, `g1_6`, `cls2`)** and draws discrete 6-byte vector marks from the regionally weighted union pool with:
   - deterministic PRNG seeding (`seed`),
   - slight oversampling (`1.35 × target_n`) followed by greedy spatial **Poisson-disk cell-hash clash suppression** (`min_mark_spacing_mm = 0.55 mm`),
   - micro-jitter (`mark_jitter_mm = 0.65 mm`, `±1` `theta6` bin ≈ `±2.8°`) so synthesized characters never share cloned freckle coordinates yet retain full photorealistic high-frequency variance.

---

## 3. Lurtz: `Screengrabs → Studio Turnaround + 4-Expression Sheets → Compact GPU Tables`

### 3.1 End-to-End Architecture

```mermaid
flowchart LR
  S["Film / Ref Screengrabs"] --> A["3x3 Clay Anchor Grid<br/>render_9view_anchor_grid.py"]
  A --> T["Studio Turnaround<br/>front, 45°, profile (clay + photo)"]
  A --> E["2x2 4-Expression Sheets<br/>neutral, snarl, howl, yell (clay + photo)"]
  T --> D["run_photoskin_lurtz.py<br/>(61.93 s CPU distill)"]
  E --> D
  D --> ED["ExprDeltas.bin<br/>291,312 B raw / 54,562 B zlib"]
  D --> LS["LurtzSkin104.bin<br/>173,056 B raw / 147,717 B zlib"]
  ED --> G["scenes/lurtz_hero/main.loft<br/>0 LOC in crates/"]
  LS --> G
  G --> R["RTX 5080 Vulkan 1024^2<br/>3.307 ms med p95 (302 FPS)"]
```

### 3.2 Exact Table & Byte Budget (`out/lurtz_hero/tables/`, `0 LOC` in `crates/`)

| Table | Raw bytes | zlib-9 bytes | Layout & role |
|---|---:|---:|---|
| **`ExprDeltas.bin`** | `291,312` | **`54,562` (`54.6 KB`)** | `16×u32` header (`4` slots × `(gape_mm, brow_frown_gain, scale_mm=0.20, wrinkle_boost)`) + `4 × 18,203 u32` (`dx, dy, dz` i8 at `0.20 mm` step → `±25.4 mm` range + `u8` edge-compression wrinkle tension) |
| **`LurtzSkin104.bin`** | `173,056` | `147,717` (`147.7 KB`) | `104 × 104` `vec4f` in rest box `[-92, 180, 184, 212] mm`: `(White Hand coverage, hide d_mel, hide d_red, clay relief)` — shipped in `main.loft:47` |
| *Upgrade path: `LurtzSkin256`* | *`1,048,576` (`rgba32f`)* / *`524,288` (`rgba16f`)* / *`262,144` (`rgba8`)* | — | *Planned high-res paint/scar upgrade (`2.46×` texel pitch vs `104²`); **not yet wired** in `main.loft`* |
| `HeadGeom.bin` | `291,248` | `171,597` | `18,203` packed cage verts, tissue/lip/nasal flags, jaw weights |
| `HeadTopo.bin` | `144,352` | `96,601` | `18,044` quads |
| `HeadRing.bin` | `144,352` | `90,106` | 1-ring connectivity for `ur_normals_cs` |
| `LidCurves.bin` | `128` | `116` | Eyelid curve parameters |

> **Red-line audit:** `git diff --stat 6480f7b2~1..f6d2177c -- crates/` is **empty (`0 LOC` in `crates/`)** across the entire Stage 0 + PhotoSkin++ + 3×3 anchor + Distilled Basis + Lurtz 4-expression sprint.

### 3.3 Zero-Flip Jaw-Hinge Layering & 4-Expression Telemetry

Wide-open roaring expressions tear naive linear vertex blendshapes inside the cheek/lip pocket. In `scenes/lurtz_hero/pass_rig.wgsl:76–93`, Loft separates **large rigid rotation** from **non-rigid sculptural acting**:

1. Interpolate header parameters `(gape_mm, brow_frown_gain, scale_mm, wrinkle_boost)` smoothly across `expr_mode ∈ [0, 3]` and blend by `expr_weight ∈ [0, 1]`.
2. Drive the `0..23.5 mm` jaw opening via Loft's analytic zero-flip hinge `uruk_skin_position(p, jaw, exterior, snarl_eff, UR_SHAPE)`.
3. Layer the packed `ExprDeltas` vector (`ew * d_expr.xyz`: brow crush, glabellar pinch, flared nostrils, howl/yell corners, platysma neck cords, and clay-refined offsets) *on top* of the posed hinge surface, followed by `ural_contact(q + ural_roll(...))` lip-roll contact.

Measured distillation results (`out/photoskin_lurtz/lurtz_distill_stats.json`, `61.93 s`, `18,203` verts):

| Slot | Expression | `gape_mm` | `brow_frown_gain` | `wrinkle_boost` | `disp_p95_mm` | `disp_max_mm` | `clay_refined_max_mm` | Flipped tris |
|---:|---|---:|---:|---:|---:|---:|---:|---:|
| `0` | `neutral` | `0.0` | `0.65` | `0.55` | `0.32` | `1.30` | `0.86` | **`0`** |
| `1` | `snarl` | `6.2` | `1.25` | `1.15` | `2.46` | `5.27` | `1.09` | **`0`** |
| `2` | `howl` | `22.5` | `1.15` | `1.35` | `3.94` | `7.37` | `1.37` | **`0`** |
| `3` | `yell` | `18.5` | `1.55` | `1.55` | `4.24` | `7.69` | `0.00` | **`0`** |

Paint/hide statistics from `LurtzSkin104.bin`: `paint_coverage_mean = 0.206`, `max = 1.000`, `hide_d_mel ∈ [-0.449, +0.447]`, `hide_d_red ∈ [-0.363, +0.433]`. Note `pass_head.wgsl:513–514, 610–611` fuses `LurtzSkinField` strictly into KM chromophores and warpaint pressure while keeping procedural hide crack lighting-invariant and decoupling firelight sweat gleam onto specular oil/roughness.

### 3.4 Verified RTX 5080 Timings (`lurtz_expr_v5_1k`, Vulkan, `1024²`, `contended=False`)

From `out/expedition_8h_heads/spurts/lurtz_expr_v5_1k/spurt_receipt.json` (`18/18` jobs OK, `$0.01562` total):

| View / Expression | `p50` (ms) | `p95` (ms) | Effective FPS (`1000/p95`) |
|---|---:|---:|---:|
| `clay_front` | `0.591` | `0.601` | `1,663.1` |
| `daylight_profile` | `2.447` | `2.485` | `402.4` |
| `daylight_45` | `2.950` | `2.976` | `336.1` |
| `lurtz_expr_howl_front` | `3.279` | **`3.303`** | **`302.8`** |
| `lurtz_expr_yell_front` | `3.289` | **`3.312`** | **`302.0`** |
| `daylight_front` | `3.282` | **`3.319`** | **`301.3`** |
| `forest_shade_front` | `3.345` | `3.364` | `297.3` |
| `firelight_whitehand` (worst) | `3.426` | `3.450` | `289.9` |
| **Median across 8 profiles** | **`3.280`** | **`3.307`** | **`302.4`** |

Warm per-frame pass breakdown on `daylight_front` (`6` warm passes; `key` & `rim` are `on dirty`, `load_control = 0.054 ms`): `portrait = 2.837 / 2.858 ms`, `bounce = 0.266 / 0.269 ms`, `flyaways = 0.080 / 0.082 ms`, `develop = 0.059 / 0.060 ms`, `clear_frizz = 0.022 ms`, `glow = 0.020 ms`. (For reference, pre-`ExprDeltas` `lurtz_v4_vbrow` ran `2.478 ms` max p95 / `403.5 FPS` on RTX 5080; the `~0.83 ms` delta reflects the added `LurtzSkin104` sampling + live expression path.)

---

## 4. Live Hardware Telemetry & Falsification Discipline

### 4.1 Cross-GPU Groom Divergence: RTX 4080S (`photoskin_s0_v2`) vs. RTX 5080 (`photoskin_s0_s1_v3`)

Decoding the exact `DG_BinMeta[0..15]` bitfield embedded by `scenes/head_hero_v2/pass_finish.wgsl:116–135` into the top-left `32×16` red pixels of `s0_groom.png` (and the blue fail flag on pixel `(0,0)`) uncovered a **critical silent cross-architecture regression**:

| Metric / `DG_BinMeta` slot | Meaning (`dual_groom_v2.wgsl`) | RTX 4080 SUPER (`photoskin_s0_v2`) | RTX 5080 (`photoskin_s0_s1_v3`) | Status |
|---|---|---:|---:|---|
| Spurt receipt | Jobs OK / exit / cost | `29/33` (exit `1`, `$0.0368`)\* | `33/33` (exit `0`, `$0.01903`) | \*4 `*_shuffled` table-size fail fixed in `v3` |
| `BinMeta[0]` | Total screen segs | `69,072` | `17,636` (`2×8,818` vellus only) | Strands absent on 5080 |
| `BinMeta[4]` | Replay tiles | `144` | `0` | Zero heavy tile replay |
| `BinMeta[5]` | Missing requested roots | `0` | **`12,200`** | **100% of strand roots lost** |
| `BinMeta[6]` | Kept vellus tris | `8,686` | `8,818` | Vellus still ran |
| `BinMeta[7]` | Max strand segment idx | `51,700` | **`0`** | Zero strand geometry emitted |
| **`BinMeta[8]`** | Bound strand roots (`DG_ROOT_COUNT`) | **`12,200 / 12,200`** | **`0 / 12,200`** | **Critical failure** |
| `BinMeta[9]` | Deposit lanes (`DG_DEPOSIT_LANES`) | `91,947` | `91,945` | Volume deposition ran |
| `BinMeta[11]` / `[12]` | `DG_JAW_OK` / `DG_JAW_BAD` (exp `24`) | `24` / `0` | **`0` / `24`** | All jaw binds failed |
| **`BinMeta[13]`** | `dg_failures(0)` bitmask | **`0`** | **`126` (`0b0111_1110`)** | **All 6 `s0` families (bits 1–6) failed** |
| `BinMeta[14]` | `DG_JAW_ERROR` (limit `≤12,000`) | `2,086` | `0` | — |
| `B(0,0)` fail flag | `pass_finish.wgsl:123–126` | `0` (**PASS**) | **`255` (FAIL)** | Caught by audit bit |
| `repeat_render` hash | Same-GPU determinism | `True` (all 29 OK jobs) | `True` (all 33 jobs) | Deterministic *per GPU* |
| `s0_front` `p50` / `p95` | `1024²` Vulkan frame ms | `7.330` / **`7.443 ms`** | `5.824` / **`5.872 ms`** | **Confounded speedup!** |
| `load bake and mips` | One-time PhotoSkin++ GPU splat | `0.602 ms` (`1` dispatch) | `0.559 ms` (`1` dispatch) | `0.0 ms` warm cost |

The six failed bits (`0b0111_1110 = 126`) match `s0`'s exact six `DG_FAMILIES` entries in `stdlib/groom/dual_groom_v2.wgsl:240–247`: `1300 (DG_BABY) + 2000 (DG_BEARD) + 900 (DG_MOUSTACHE) + 4700 (DG_STUBBLE) + 1500 (DG_BROW) + 1800 (DG_SCALP) = 12,200`.

> **Two hard engineering lessons from this finding:**
> 1. **Never celebrate cross-GPU frame-time wins before checking `DG_BinMeta`:** RTX 5080's apparent `1.57 ms` drop on `s0_front` (`7.443 → 5.872 ms`) is partly *missing work* (`51,700` dropped strand segments), not pure Blackwell speedup.
> 2. **Same-GPU repeatability cannot detect cross-architecture shader divergence:** Every `photoskin_s0_s1_v3` job exited `0` and matched its repeat SHA-256 identically. **CI must assert `s0_groom.png` `BinMeta[8] == expected`, `BinMeta[13] == 0`, and `B(0,0) == 0` as hard gates** on every new GPU family (root cause investigation owned by H5).

On RTX 4080S across the full 20-view sweep (where all strands bound), wiring the live GPU PhotoSkin++ splatter incurred **zero warm overhead**: `stage0_overhaul_v1` `s0_front p95 = 7.633 ms` → `photoskin_s0_live_v1` `7.549 ms` → `photoskin_s0_v2` `7.443 ms` (`contended=False`).

### 4.2 Blind Part-Swap & Region-Shuffled Falsification Gates

Quantitative residuals (L2, SSIM, RMS clay error) cannot distinguish a real anatomical breakthrough from overfitting or uncalibrated variance. Loft gates promotion with **three falsification protocols**:

1. **Blind Part-Swap Ablations (`tools/blind_part_swap.py`):**
   - Inspired by Nobody's finding that swapping target parts into the render exposed **mid-face (`+53 pts`)**, **hair (`+26`)**, **eyes (`+26`)**, and **ears (`+12`)** as the dominant error budget (*baseline `10` → whole target `91`*, `how_nobody_was_made.md:328–354`).
   - Composites frozen semantic masks (`ears`, `hair`, `eyes`, `midface`, `lower_face`) in **linear sRGB light** (`feather_px = 12.288`), pairs every region with an **equal-area control mask** (preventing huge mid-face masks from winning by area alone), includes a **`sham_loft`** resample control and **reverse swaps**, strips all PNG metadata/EXIF, and binds votes to an **immutable SHA-256 escrow key**. (Live artifact: `out/photoskin_s0/blind_part_swap_v2_key.json`, `23` anonymized items, `key_sha256 = 39769fbe...`.)
2. **Region-Shuffled Mark & Field Controls (`tools/photoskin_delight.py`):**
   - Generates a companion `*_photoskin_shuffled.bin` (`506,000 B`) that permutes fitted mark positions and orientations **within `20.0 mm` local patches** (and `8×8` field blocks) while preserving **exact counts, widths, gains, and patch power** (`shuffle_preserves_counts_widths_gains: true` verified in `s0_distill_stats.json` and `s1_distill_stats.json`).
   - **Falsification rule:** Under held-out views and reversed lighting, the *registered* hero must beat the *region-shuffled* control. If they tie, the mark bytes only supplied isotropic variance and must be reassigned to shape or groom.
3. **Blind 25-Pair A/B Regression Veto (`tools/blind_ab_judge.py`):**
   - Pre-registers 25 matched pairs (5 subjects × 5 conditions: held-out left, held-out right, low nostril, relit close-up, expression turn), randomized A/B order with reversals, unseen real/synthetic/degraded controls, isolated image-only judge sessions, and 5 independent ballots per cell with explicit ties.
   - **Hard veto rule:** **Any majority loss blocks promotion (`verdict = "VETO"`)**, even if every scalar error improved—mirroring the Nobody `25–0` defeat that drove reverts to reach `20` wins / `4` ties.

---

## 5. Architectural Invariants Checklist

- **`0 LOC` in `crates/`:** All PhotoSkin++, `3×3` anchoring, Distilled Basis, Dropsit wrap, Lurtz `ExprDeltas`, and blind QA live exclusively in `stdlib/`, `scenes/`, `tools/`, and `tests/`.
- **Fixed compact memory:** Human hero `≤ 506,000 B` (`LPSKPP01`); Lurtz `ExprDeltas.bin` = `54.6 KB` zlib (`291 KB` raw), `LurtzSkin104.bin` = `147.7 KB` zlib (`173 KB` raw).
- **Zero runtime diffusion / zero runtime PNGs / zero warm mark draws:** Static `LPSKPP01` splat runs deterministically once `on dirty` (`0.56–0.60 ms`); warm mark cost is `0.0 ms`.
- **Single source of truth for validation:** Always enforce (a) strict 4-DOF similarity alignment (`≤ 1 px` med / `≤ 2 px` p95, no dense warps), (b) `0` flipped exterior triangles across all expression slots, (c) `DG_BinMeta[8] == expected`, `BinMeta[13] == 0`, `B(0,0) == 0` across every GPU architecture, and (d) blind part-swap + region-shuffled + 25-pair majority-loss veto before shipping.
