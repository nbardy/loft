# 18 — Dual-Style Photoreal ↔ Stylized/Anime Portrait Adapter Spec (`stdlib/post/stylized_portrait.wgsl`)

**Role:** Helium-H18 — Dual-Style Photoreal ↔ Stylized/Anime Portrait Adapter Architect  
**Status:** Specification only (**READ-ONLY on code**; `0 LOC` edited in `crates/` or `stdlib/`)  
**Target module:** `stdlib/post/stylized_portrait.wgsl`  
**Hard constraints:** `0 LOC` in `crates/` · `0` WGSL `override`s · `100% det: true` (`0` `dpdx`/`dpdy`/`fwidth`, `0` clock reads, `0` non-deterministic atomics) · **Same rigged Continuum Shape + Dual-Groom mesh** (`--set style=0` Photoreal ↔ `--set style=1` Stylized/Anime)

---

## 0. Architectural Contract & Bypass Guarantee

A single runtime storage row `StylizedPortraitParams` (`6 × vec4f = 96 B`, matching [pipeline.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/post/pipeline.wgsl)'s `PostPipelineRow`) switches the **exact same** rigged mesh, pose, gaze, expressions, and groom between photoreal and stylized/anime output with zero mesh swaps, zero shader recompilation, and zero `override` specialization constants:

| CLI Flag | `style_mix` | Output |
|---|---:|---|
| `--set style=0` | `0.0` | **Bit-identical photoreal bypass** — returns `HdrBase` untouched on line 1 (`if p.ctrl.x <= 0.0 { return base; }`) |
| `--set style=1` | `1.0` | **Crisp Anime / Cel Portrait** — planar lighting, coral SSS band, angel-ring hair, jewel eye highlight, chromatic variable-weight ink |
| `--set style=2` | `0.85` | **Arcane / Painterly Semi-Real** — wider terminator feather, subtle raw-form bleed, softer contour, painterly gouache warmth |
| Continuous | `(0, 1)` | Smooth art-directed blend from the identical rigged frame |

### Placement in the Existing Pipeline
Insert `stylized_portrait` in linear scene-referred HDR **immediately after** hair composite & cornea layer assembly and **before** final display tonemap (`OpenDRT` / `AgX` / `Khronos PBR Neutral`), matching [gnm_unified_post.wgsl](file:///Users/nicholasbardy/git/loft/scenes/vera_hero/gnm_unified_post.wgsl) (`expose`) and [grade_aov.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/post/grade_aov.wgsl) (Stage A linear HDR grading).

- **Compute budget target (`1024²`, Apple M4 Metal):** `<= 0.45 ms` p50 (1 full-screen pass, zero extra geometry/shadow passes, integer `textureLoad` only).

---

## 1. Exact Binding ABI & Input/Fallback Contract

All textures are sampled via integer `textureLoad` with clamped pixel coordinates (`0` sampler state, `0` derivatives, `100% det: true`).

| Slot | Name | Type | Existing Source / Notes |
|---|---|---|---|
| `@group(0) @binding(0)` | `frame` | `var<uniform> Frame` | [frame_uniform.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/core/frame_uniform.wgsl) (`eye.xyz`, `sun.xyz`, `size.xy`, `inv_view_proj`; **never** read `eye.w`) |
| `@group(1) @binding(0)` | `StyleBuf` | `array<StylizedPortraitParams>` | `96 B` runtime params (`style=0` sets `ctrl.x = 0.0`) |
| `@group(3) @binding(0)` | `HdrBase` | `texture_2d<f32>` | Photoreal linear HDR post-Burley, pre-tonemap (`rgba16f`) |
| `@group(3) @binding(1)` | `DiffIrrad` | `texture_2d<f32>` | Existing `Plate` (`rgb = irradiance`, `w = sss_weight`) from `gnm_unified_post.wgsl` |
| `@group(3) @binding(2)` | `AlbedoMat` | `texture_2d<f32>` | Existing `AlbedoPlate` (`rgb = unblurred linear albedo`, `w = encoded mat_id`) |
| `@group(3) @binding(3)` | `DepthTex` | `texture_depth_2d` | Existing `Z` (decoded via `linear_depth_mm(z)` from [gnm_shared_scene.wgsl](file:///Users/nicholasbardy/git/loft/scenes/vera_hero/gnm_shared_scene.wgsl): `10*(Z_NEAR + z*(Z_FAR - Z_NEAR))`) |
| `@group(3) @binding(4)` | `MacroNormalTex` | `texture_2d<f32>` | `xyz = n_macro` from `csm_eval_macro_anatomy`, `w = skin_mask ∈ [0,1]` *(interface contract below)* |
| `@group(3) @binding(5)` | `CorneaLayer` | `texture_2d<f32>` | Existing `CorneaLayer` (`rgb = wet cornea/catchlight`, `a = coverage`) |
| `@group(3) @binding(6)` | `HairResolved` | `texture_2d<f32>` | Existing `HairResolved` from [tile.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/groom/tile.wgsl) (`rgb = premult HDR`, `a = opacity`) |
| `@group(3) @binding(7)` | `HairTangentTex` | `texture_2d<f32>` | *Optional additive sidecar from `tile.wgsl`* (`xy = unit screen tangent`, `z = dz_norm`, `w = coherence * alpha`); falls back to structure tensor on `HairResolved` when `w <= 0` |

> **Symbol status — `csm_eval_macro_anatomy` (NOT yet in repo):** Checked via `rg` across `stdlib/` and `crates/`; `csm_eval_macro_anatomy` is the planned sibling Continuum Shape macro evaluator returning clean bony facial-plane normals stripped of high-frequency pores, vellus, and wrinkle micro-normals. This post-pass depends **only** on its written `MacroNormalTex` contract: `(n_macro.xyz, plane_conf)`. When running against legacy `vera_hero` before `csm_eval_macro_anatomy` lands, bind the smooth vertex normal from `Normals[0..17820]`.

> **Tissue ID encoding (`mat_id` from `AlbedoMat.w`):** `0` = sky/bg (`z >= 0.9999`), `1` = skin/lips/brows (`tile 1001`), `2` = eye sclera/iris (`tile 1002 || 1004`), `3` = teeth/tusks (`tile 1006`), `4` = tongue (`tile 1007`), `5` = hair (overridden directly whenever `HairResolved.a > 0.12`).

---

## 2. Pillar 1 — Smooth Anatomical Facial-Plane Lighting Simplification

### 2.1 Edge-Preserving Bony-Plane Normal Filter
Starting from `csm_eval_macro_anatomy`'s clean bony normal $\mathbf{n}_0(\mathbf{x})$, apply an optional 5-tap deterministic cross filter (`x`, `x±(s,0)`, `x±(0,s)` with integer stride $s \in \{0, 2\}$) gated strictly by depth and normal similarity so cheeks simplify into crisp painterly planes without smearing across the nasal bridge, eyelid shelf, or lip border:

$$w_k = \bigl(1 - \operatorname{smoothstep}(1.5,\; 4.5,\; |z_k - z_c|)\bigr) \cdot \operatorname{smoothstep}(0.72,\; 0.92,\; \mathbf{n}_0 \cdot \mathbf{n}_k)$$
$$\mathbf{n}_b = \operatorname{normalize}\!\left(\mathbf{n}_0 + \beta_{\text{plane}} \sum_{k=1}^{4} w_k\, \mathbf{n}_k\right)$$

where $\beta_{\text{plane}} = 0.0$ for crisp raw bony normals (`style=1`) and `0.55–0.85` for Arcane painterly gouache facets (`style=2`).

### 2.2 Shadow-Aware Soft-Quantized 3-Band Facial Ramp
Let $\mathbf{l}_k = \operatorname{normalize}(\text{key\_dir})$ and $m = \mathbf{n}_b \cdot \mathbf{l}_k \in [-1, 1]$. Recover cast-shadow visibility $v_k \in [0, 1]$ from the ratio of `DiffIrrad` luminance to expected unshadowed diffuse energy (zero extra shadow-map binding required; guarded against zero-irradiance darkness):

$$v_k = \operatorname{saturate}\!\left(\frac{Y(\text{DiffIrrad})}{\max(0.28 + 1.15 \max(m, 0.0),\; 0.08)}\right), \qquad m_{\text{eff}} = \operatorname{mix}\!\bigl(\min(m, t_0 - 0.18),\; m,\; \operatorname{smoothstep}(0.18,\; 0.68,\; v_k)\bigr)$$

Map $m_{\text{eff}}$ through a **piecewise-smooth 3-band cel ramp** (shadow $s_{\text{sh}}$, midtone $s_{\text{mid}}$, lit key plane $1.0$) with split thresholds $t_0 < t_1$ and feather width $w_b$:

$$b_1 = \operatorname{smoothstep}(t_0 - w_b,\; t_0 + w_b,\; m_{\text{eff}}), \qquad b_2 = \operatorname{smoothstep}(t_1 - w_b,\; t_1 + w_b,\; m_{\text{eff}})$$
$$R_k(m_{\text{eff}}) = s_{\text{sh}} + (s_{\text{mid}} - s_{\text{sh}})\, b_1 + (1.0 - s_{\text{mid}})\, b_2$$

For Arcane semi-real (`leak > 0`), mix a small amount of continuous plane shading back inside each band so cheekbones still breathe:
$$R_{\text{final}} = \operatorname{mix}\!\bigl(R_k,\; s_{\text{sh}} + (1 - s_{\text{sh}})\operatorname{saturate}(0.5 + 0.5\, m_{\text{eff}}),\; \lambda_{\text{leak}}\bigr)$$

### 2.3 Stylized Warm Coral Subsurface Terminator Band (Melanin-Safe!)
Real skin exhibits a narrow, highly saturated warm hemoglobin band hugging the shadow terminator. Rather than washing the face in muddy grey or uniform wrap diffuse, place an **asymmetric Gaussian coral ribbon** centered exactly at the shadow/midtone transition $t_0$ (tight $\sigma_{\text{out}} = 0.055$ on the lit side, slightly wider $\sigma_{\text{in}} = 0.115$ bleeding into shadow):

$$\sigma(m) = \operatorname{select}(\sigma_{\text{in}},\; \sigma_{\text{out}},\; m \ge t_0), \qquad T_{\text{sss}}(m) = \exp\!\left(-\frac{(m - t_0)^2}{2\,\sigma(m)^2}\right)$$

**Dark-skin anti-ashy adaptation** (borrowing the anti-ashy melanin lesson from Inés's `sideLight` study): shift the coral anchor smoothly from peach-coral on fair skin to warm ember-red on deep melanin skin, and enforce a chromatic floor so low-luminance skin still glows warmly at the terminator instead of turning chalky or muddy:

$$Y_a = Y(\mathbf{a}), \qquad \mu_{\text{skin}} = \operatorname{smoothstep}(0.06,\; 0.42,\; Y_a)$$
$$\mathbf{c}_{\text{coral}} = \operatorname{mix}\!\bigl((0.95,\, 0.24,\, 0.10),\; (1.00,\, 0.34,\, 0.22),\; \mu_{\text{skin}}\bigr)$$
$$\mathbf{c}_{\text{sh\_tint}} = \operatorname{mix}\!\bigl((0.46,\, 0.44,\, 0.72),\; (0.58,\, 0.56,\, 0.82),\; \mu_{\text{skin}}\bigr)$$

Combined stylized skin diffuse radiance (warm key vs. cool indigo-lavender shadow split + coral SSS band + optional key-side crisp Fresnel rim):

$$\mathbf{a}_{\text{glow}} = \mathbf{a} \cdot \frac{\max(Y_a,\, 0.18)}{\max(Y_a,\, 10^{-4})}$$
$$\mathbf{L}_{\text{skin}} = \mathbf{a} \odot \operatorname{mix}\!\bigl(\mathbf{c}_{\text{sh\_tint}} \cdot s_{\text{sh}},\; \mathbf{c}_{\text{key}},\; R_{\text{final}}\bigr) + \mathbf{a}_{\text{glow}} \odot \mathbf{c}_{\text{coral}} \cdot k_{\text{sss}} \cdot T_{\text{sss}}(m_{\text{eff}}) \cdot w_{\text{sss}} + \mathbf{c}_{\text{rim}} \cdot \operatorname{rim}_{\text{cel}}$$

where the cel silhouette rim stays strictly on the lit hemisphere:
$$\operatorname{rim}_{\text{cel}} = \operatorname{smoothstep}(0.62,\; 0.70,\; 1 - \max(\mathbf{n}_b \cdot \mathbf{v},\, 0)) \cdot \operatorname{smoothstep}(0.02,\; 0.36,\; \mathbf{n}_b \cdot \mathbf{l}_{\text{rim}})$$

---

## 3. Pillar 2 — Angel-Ring Hair Specular Band (`tile.wgsl` `K=8`) & Glossy Eye Iris Highlight

### 3.1 Reusing `stdlib/groom/tile.wgsl` `K=8` Tangents (Two Zero-`crates/` Modes)

In [tile.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/groom/tile.wgsl) (`store_main_soa`, lines 232–237), `tile_raster` **already computes** the exact unit 2D screen tangent $\mathbf{t}_{\text{2D}} = (\mathbf{b}_{xy} - \mathbf{a}_{xy}) \cdot \|\mathbf{b}_{xy} - \mathbf{a}_{xy}\|^{-1}$ in `seg_line[j].zw` and depth slope $\Delta z = b_z - a_z$ in `seg_zw[j].y` for every segment entering the `K=8` sorted buffer `f0..f7`.

1. **Mode A — Additive `tile.wgsl` Sidecar (Exact `K=8` tangent, preferred):**  
   Track the transmittance-weighted **nematic double-angle orientation** across the existing front-`K=8` loop (`f0..f7`, lines 383–390) so axial tangents ($\mathbf{t}$ and $-\mathbf{t}$) reinforce instead of cancelling:
   $$\mathbf{q} = \sum_{i=0}^{7} w_i \begin{pmatrix} t_{i,x}^2 - t_{i,y}^2 \\ 2\, t_{i,x}\, t_{i,y} \end{pmatrix}, \qquad W = \sum_{i=0}^{7} w_i, \qquad \theta = \tfrac{1}{2} \operatorname{atan2}(q_y,\, q_x)$$
   $$\bar{\mathbf{t}}_{\text{2D}} = (\cos\theta,\, \sin\theta), \qquad \kappa = \frac{\|\mathbf{q}\|}{\max(W,\, 10^{-5})} \in [0, 1]$$
   Write `HairTangentTex = vec4f(t_2d.x, t_2d.y, dz_norm, kappa * hair_a)` once per pixel in `tile_raster`.  
   > **Portable half-pack trap (`curve.wgsl:L72`):** `fiber::pack_half2(v)` clamps `v` to **`[0.0, 65504.0]`** (`SHADER_FLOAT16_IN_FLOAT32`-safe codec). If storing `t_2d` inside `Hit` (adding 1 `u32` word per `f0..f7`), **always** encode `fiber::pack_half2(t_2d * 0.5 + 0.5)` and decode `fiber::unpack_half2(w) * 2.0 - 1.0`, or negative tangent components silently clamp to `0.0`.

2. **Mode B — Zero-Touch `tile.wgsl` Fallback (Coiled `HairVol` / unmodified `tile.wgsl`):**  
   When `HairTangentTex.w <= 0.0`, estimate $(\bar{\mathbf{t}}_{\text{2D}}, \kappa)$ directly from the 3×3 Sobel **axial structure tensor** on `HairResolved` luminance $Y_h$ (integer `textureLoad`, zero `dpdx`):
   $$J = \begin{pmatrix} \sum g_x^2 & \sum g_x g_y \\ \sum g_x g_y & \sum g_y^2 \end{pmatrix}, \qquad \theta = \tfrac{1}{2}\operatorname{atan2}(2 J_{xy},\, J_{xx} - J_{yy}) + \tfrac{\pi}{2}, \qquad \kappa = \frac{\sqrt{(J_{xx}-J_{yy})^2 + 4 J_{xy}^2}}{J_{xx}+J_{yy}+10^{-4}}$$
   Coherence $\kappa$ automatically **sharpens** the ring on silky aligned bangs/crown locks ($\kappa \to 1$) and **softens** it on chaotic curls/coils ($\kappa \to 0$) — preventing temporal shimmer!

### 3.2 Dual-Lobe Angel-Ring Band (Head-Locked Zig-Zag + Parting Gaps)
Lift $\bar{\mathbf{t}}_{\text{2D}}$ into world space via the camera basis $(\mathbf{r}_{\text{cam}}, \mathbf{u}_{\text{cam}}, \mathbf{f}_{\text{cam}})$ derived from `frame.inv_view_proj` (and clamped depth slope $t_z \in [-0.55, 0.55]$):

$$\mathbf{t} = \operatorname{normalize}\!\bigl(\bar{t}_x \mathbf{r}_{\text{cam}} + \bar{t}_y \mathbf{u}_{\text{cam}} + t_z \mathbf{f}_{\text{cam}}\bigr)$$

Evaluate the head-locked cross-strand azimuth $u_h = \operatorname{dot}(\mathbf{n}_h, \mathbf{r}_{\text{cam}})$ to create the iconic **anime crown chevron/zig-zag** and subtle strand-gap breaks that remain rock-steady under camera rotation:

$$\operatorname{tri}(x) = 2\bigl|2\operatorname{fract}(x) - 1\bigr| - 1 \in [-1, 1], \qquad z_{\text{zig}}(u_h) = a_{\text{zig}} \cdot \operatorname{tri}(3.5\, u_h) \cdot \bigl(0.65 + 0.35\sin(11.0\, u_h + 1.3)\bigr)$$
$$g_{\text{gap}}(u_h) = \operatorname{smoothstep}(0.14,\; 0.38,\; 0.5 + 0.5\sin(19.0\, u_h + 0.7\, z_{\text{zig}}))$$

Reuse the shifted longitudinal tangent formulation from [hair_marschner.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/hair_marschner.wgsl) and [mara_v3_hair.wgsl:L396-L404](file:///Users/nicholasbardy/git/loft/scenes/mara_v3_hair.wgsl#L396-L404), quantized into a crisp primary $R$ band + warm inner $TRT$ halo:

$$\mathbf{t}_1 = \operatorname{normalize}(\mathbf{t} + (-0.09 + z_{\text{zig}})\,\mathbf{n}_h), \qquad \mathbf{t}_2 = \operatorname{normalize}(\mathbf{t} + (0.14 + 0.6\,z_{\text{zig}})\,\mathbf{n}_h)$$
$$\sin\theta_1 = \sqrt{\max(1 - (\mathbf{t}_1 \cdot \mathbf{h})^2,\, 10^{-5})}, \qquad \sin\theta_2 = \sqrt{\max(1 - (\mathbf{t}_2 \cdot \mathbf{h})^2,\, 10^{-5})}$$
$$A_R = \operatorname{smoothstep}(0.82,\; 0.89,\; (\sin\theta_1)^{p_1}) \cdot (0.35 + 0.65\, g_{\text{gap}}) \cdot \operatorname{smoothstep}(0.18,\; 0.65,\; \kappa)$$
$$A_{TRT} = \operatorname{smoothstep}(0.40,\; 0.72,\; (\sin\theta_2)^{p_2}) \cdot (0.45 + 0.55\,\kappa)$$

Quantize underlying hair diffuse luminance into 2–3 cohesive cel tiers (lifting ultra-dark hair shadows to rich slate-indigo so black hair never collapses to flat `#000000`), then add the dual-lobe angel-ring:

$$\mathbf{L}_{\text{hair}} = \mathbf{h}_{\text{cel}} + \mathbf{c}_{\text{ring}} \cdot (k_R\, A_R) + \mathbf{c}_{\text{trt}} \cdot \mathbf{a}_{\text{hair}} \cdot (k_{TRT}\, A_{TRT})$$

*(Defaults: $p_1 = 56.0$, $p_2 = 16.0$, $k_R = 0.85$, $k_{TRT} = 0.42$, $\mathbf{c}_{\text{ring}} = (1.15, 1.08, 1.02)$, $\mathbf{c}_{\text{trt}} = (1.35, 0.92, 0.62)$.)*

### 3.3 Expressive Glossy Eye Iris Highlight (`mat_id == 2`)
Preserves **exact** gaze, parallax cornea refraction, and upper-lid blink flagging from the rigged mesh + [pixar_eye.loft](file:///Users/nicholasbardy/git/loft/stdlib/lighting/pixar_eye.loft):

1. **Clean Sclera Cel Split:** Separate sclera (`low chroma`: $S < 0.22$) from iris (`higher chroma` or dark pupil) without hardcoded actor UVs:
   - Lit sclera → clean warm ivory $(0.95, 0.94, 0.96)$; shadowed upper-lid sclera → crisp cool lavender-blue $(0.66, 0.69, 0.86)$ using $R_k$ (eliminates muddy grey/veiny eyeball shading in stylized mode).
2. **Jewel-Boosted Iris & Crisp Dark Limbal Ring:** Boost iris chroma saturation by `1.45×` with a smooth contrast S-curve on iris luminance so the pupil stays velvety dark (`>= 0.008` linear, plum-black), the lower-opposite caustic crescent glows warmly/brightly (`+0.55 * jewel_crescent`), and the outer limbal ring reads cleanly even in wide shots.
3. **Sharpened Rigged Catchlights (`CorneaLayer`):** Keep the exact projected corneal reflection positions from `CorneaLayer` so catchlights track eye rotation and vanish under blinking lids automatically — convert soft HDR falloff into crisp anime glossy highlights:
   $$p_c = \max(\text{CorneaLayer.r},\; \max(\text{CorneaLayer.g},\; \text{CorneaLayer.b}))$$
   $$C_{\text{gloss}} = \operatorname{smoothstep}(0.28,\; 0.36,\; p_c), \qquad C_{\text{sub}} = \operatorname{smoothstep}(0.08,\; 0.16,\; p_c) \cdot (1 - C_{\text{gloss}})$$
   $$\mathbf{L}_{\text{eye}} = \mathbf{L}_{\text{iris/sclera}} + (1.45,\, 1.42,\, 1.38)\, C_{\text{gloss}} + (0.65,\, 0.78,\, 0.95)\, C_{\text{sub}}$$
   *(Suppress contour ink strictly over $C_{\text{gloss}} > 0.25$ so outlines never slice across an eye sparkle!)*

---

## 4. Pillar 3 — Depth + Normal-Discontinuity Variable-Weight Ink Contour

### 4.1 Why Pure Black `#000000` Fails & Exact Geometric Signal-to-Noise
Constant-width `#000000` Sobel outlines crush skin tones into muddy soot, flicker across cheeks, and bloat close-ups. Instead, compute **three clean geometric discontinuities** on the `3×3` integer neighborhood (`textureLoad`, zero `dpdx`):

1. **Foreground-biased relative linear-depth contour (`e_z`):**
   $$g_z = \frac{\sqrt{(S_x \star z)^2 + (S_y \star z)^2}}{4 \max(z_c,\, 10.0)}, \qquad d_{\text{fg}} = \frac{\max_{k \in \mathcal{N}_8}(z_k - z_c)}{\max(z_c,\, 10.0)}$$
   $$e_z = \operatorname{saturate}\!\left(0.65\, \frac{g_z}{\tau_z} + 0.55\, \frac{\max(d_{\text{fg}},\, 0.0)}{\tau_z}\right) \cdot \mathbb{1}[z_c < 0.9999]$$
   Biasing toward $d_{\text{fg}} > 0$ pulls the ink line **inside the foreground silhouette** (hugging jaw/hair cleanly instead of painting a thick halo onto the sky/background!).

2. **Macro-normal crease discontinuity (`e_n`):**  
   Evaluated strictly on `n_macro` (from `csm_eval_macro_anatomy`) using squared chordal distance (monotonic, branchless, zero `acos`):
   $$g_n = \max_{k \in \mathcal{N}_4} \bigl(1 - \operatorname{clamp}(\mathbf{n}_c \cdot \mathbf{n}_k,\, -1,\, 1)\bigr)$$
   - *Curvature SNR check (portrait `0.309 mm/px`, head radius `90 mm`):* smooth cheek dome step is $\Delta\theta \approx 0.20^\circ \Rightarrow g_n \approx 6\times 10^{-6}$ (even at $\cos\theta = 0.15$ grazing, $g_n \approx 2.6\times 10^{-4}$). Eyelid shelf / alar groove / lip seam jumps $25^\circ\text{–}70^\circ \Rightarrow g_n \in [0.09, 0.66]$ (**>300× SNR gap!**). Thresholding at $\tau_{n,\text{lo}} = 0.085$ ($\approx 23.8^\circ$), $\tau_{n,\text{hi}} = 0.28$ ($\approx 43.9^\circ$) keeps cheeks completely ink-free while crisply picking out lids, nostrils, ears, and lips.

3. **Material / hair-boundary step (`e_m`):**  
   $e_m = 1.0$ if any 4-neighbor changes `mat_id` across key graphic pairs (`skin ↔ eye`, `skin ↔ hair`, `skin ↔ bg`, `lip/skin ↔ teeth`), `0.0` otherwise. Gives razor-sharp upper-lid lash accents and clean bangs separation.

### 4.2 Variable-Weight Pen Pressure Modulation
Modulate threshold sensitivity & optional 4-tap neighbor dilation (for `> 1 px` shadow-side lines in a single pass!) by distance, key-light side, and vertical facing:

$$w_{\text{dist}} = \operatorname{clamp}\!\left(\frac{z_{\text{ref}}}{\max(z_c,\, 10.0)},\; 0.55,\; 1.35\right) \qquad (z_{\text{ref}} = 950\text{ mm})$$
$$w_{\text{light}} = \operatorname{mix}\!\bigl(1.38,\; 0.36,\; \operatorname{smoothstep}(0.05,\; 0.72,\; m_{\text{eff}})\bigr) \cdot \operatorname{mix}\!\bigl(1.22,\; 0.84,\; 0.5 + 0.5\, n_{b,y}\bigr)$$
$$w_{\text{ink}} = \operatorname{clamp}(w_{\text{dist}} \cdot w_{\text{light}} \cdot w_{\text{zone}},\; 0.25,\; 1.85)$$
$$e_{\text{raw}} = \max\!\bigl(e_z,\; 0.82\, e_n,\; 0.88\, e_m\bigr)$$
$$\alpha_{\text{ink}} = \operatorname{smoothstep}\!\left(\frac{0.34}{w_{\text{ink}}},\; \frac{0.72}{w_{\text{ink}}},\; e_{\text{raw}}\right) \cdot \alpha_{\text{max}} \cdot (1 - \operatorname{smoothstep}(0.20,\; 0.45,\; C_{\text{gloss}}))$$

*(Thick `1.3–1.8 px` bold strokes along chin shadow, jaw underside, and upper lash line; delicate broken `0.4 px` whispers on the sunlit cheek & nose bridge!)*

### 4.3 Chromatic Warm Umber / Crimson Ink Palette (Never Muddy Black!)
Compute ink pigment strictly from tissue class + local albedo luminance $Y_a$ so **every** skin tone (fair peach, olive, deep melanin, Orc green, Elf pale blue) stays luminous and harmonious:

| Surface (`mat_id`) | Linear Ink Anchor (Fair ↔ Dark) | Approx. sRGB Feel | Max Opacity |
|---|---|---|---|
| **Skin / Lips / Ears (`1`)** | `(0.200, 0.055, 0.038)` ↔ `(0.085, 0.024, 0.019)` + crimson push on `sss_weight > 0.6` | Rich warm umber-crimson / burgundy-espresso (`#7C4337` ↔ `#522B26`) | `0.86` |
| **Eye / Lash Line (`2`)** | `(0.032, 0.020, 0.034)` | Velvety deep plum-sepia (`#322633`) | `0.94` |
| **Teeth / Tongue (`3, 4`)** | `(0.240, 0.110, 0.100)` | Soft warm rose-taupe (no black-grid teeth!) | `0.55` |
| **Hair (`5`)** | `0.24 * a_hair * (0.72, 0.68, 1.05)` | Rich cool indigo-plum / deep chestnut-umber | `0.90` |

Composite linearly: $\mathbf{c}_{\text{out}} = \operatorname{mix}(\mathbf{c}_{\text{stylized}},\; \mathbf{c}_{\text{ink}},\; \alpha_{\text{ink}} \cdot \text{style\_mix})$.

---

## 5. Preset Table & Reference WGSL Listing (`stdlib/post/stylized_portrait.wgsl`)

### Preset Values (`StylizedPortraitParams`)
| Preset | `ctrl` `(mix, plane_β, raw_leak, mode)` | `ramp` `(t0, t1, feather, s_sh)` | `sss` `(k_sss, σ_in, σ_out, s_mid)` | `hair` `(k_R, k_TRT, p1, zig_amp)` | `ink` `(τ_z, α_max, z_ref_mm, dilation)` |
|---|---|---|---|---|---|
| `style=0` Bypass | `(0.00, 0.00, 0.00, 0)` | — | — | — | — |
| `style=1` Crisp Anime | `(1.00, 0.15, 0.00, 1)` | `(0.08, 0.58, 0.035, 0.42)` | `(0.52, 0.115, 0.055, 0.72)` | `(0.90, 0.44, 56.0, 0.075)` | `(0.022, 0.88, 950.0, 1.0)` |
| `style=2` Arcane Painterly | `(0.85, 0.68, 0.14, 2)` | `(0.04, 0.52, 0.125, 0.36)` | `(0.44, 0.145, 0.075, 0.70)` | `(0.62, 0.52, 34.0, 0.045)` | `(0.028, 0.68, 950.0, 0.0)` |
| `style=3` Dark-Melanin Hero | `(0.95, 0.25, 0.06, 1)` | `(0.06, 0.54, 0.055, 0.38)` | `(0.58, 0.125, 0.060, 0.74)` | `(0.85, 0.48, 48.0, 0.065)` | `(0.024, 0.84, 950.0, 1.0)` |

### Reference WGSL (`0` `override`s · `0` `dpdx`/`dpdy`/`fwidth` · `100% det: true`)

```wgsl
// SPDX-License-Identifier: Apache-2.0
// Dual-Style Photoreal <-> Stylized/Anime Portrait Post-Pass (0 LOC crates/, 0 overrides, 100% det: true).
//@import "../core/frame_uniform.wgsl" as sys

const SP_Z_NEAR_CM: f32 = 25.0;
const SP_Z_FAR_CM: f32 = 220.0;
const SP_LUMA_W: vec3f = vec3f(0.2126, 0.7152, 0.0722);

struct StylizedPortraitParams {
    ctrl: vec4f, // (style_mix, plane_smooth, raw_leak, mode)
    ramp: vec4f, // (t0, t1, feather, s_sh)
    sss:  vec4f, // (k_sss, sigma_in, sigma_out, s_mid)
    hair: vec4f, // (k_r, k_trt, p1, zig_amp)
    ink:  vec4f, // (tau_z, alpha_max, z_ref_mm, enable_dilation)
    rim:  vec4f, // (rim_gain, eye_gloss_boost, iris_sat_boost, spare)
}

@group(1) @binding(0) var<storage, read> StyleBuf: array<StylizedPortraitParams>;
@group(3) @binding(0) var HdrBase: texture_2d<f32>;
@group(3) @binding(1) var DiffIrrad: texture_2d<f32>;
@group(3) @binding(2) var AlbedoMat: texture_2d<f32>;
@group(3) @binding(3) var DepthTex: texture_depth_2d;
@group(3) @binding(4) var MacroNormalTex: texture_2d<f32>;
@group(3) @binding(5) var CorneaLayer: texture_2d<f32>;
@group(3) @binding(6) var HairResolved: texture_2d<f32>;
@group(3) @binding(7) var HairTangentTex: texture_2d<f32>;

fn sp_clamp_px(px: vec2i, dims: vec2i) -> vec2i {
    return clamp(px, vec2i(0), max(dims - vec2i(1), vec2i(0)));
}

fn sp_luma(c: vec3f) -> f32 { return dot(max(c, vec3f(0.0)), SP_LUMA_W); }

fn sp_z_mm(z_ndc: f32) -> f32 {
    return 10.0 * (SP_Z_NEAR_CM + clamp(z_ndc, 0.0, 1.0) * (SP_Z_FAR_CM - SP_Z_NEAR_CM));
}

fn sp_unit3(v: vec3f, fb: vec3f) -> vec3f {
    let d = dot(v, v);
    return select(fb, v * inverseSqrt(max(d, 1e-12)), d > 1e-12);
}

fn sp_mat_id(px: vec2i, dims: vec2i) -> u32 {
    let c = sp_clamp_px(px, dims);
    let z = textureLoad(DepthTex, c, 0);
    if z >= 0.9999 { return 0u; }
    if textureLoad(HairResolved, c, 0).a > 0.12 { return 5u; }
    return u32(round(clamp(textureLoad(AlbedoMat, c, 0).w, 0.0, 7.0)));
}

fn sp_smooth_macro_normal(px: vec2i, dims: vec2i, beta: f32, z_c_mm: f32) -> vec3f {
    let n0 = sp_unit3(textureLoad(MacroNormalTex, sp_clamp_px(px, dims), 0).xyz, vec3f(0.0, 0.0, 1.0));
    if beta <= 0.001 { return n0; }
    var acc = n0;
    let offs = array<vec2i, 4>(vec2i(-2, 0), vec2i(2, 0), vec2i(0, -2), vec2i(0, 2));
    for (var i = 0; i < 4; i++) {
        let q = sp_clamp_px(px + offs[i], dims);
        let zq = sp_z_mm(textureLoad(DepthTex, q, 0));
        let nq = sp_unit3(textureLoad(MacroNormalTex, q, 0).xyz, n0);
        let w = (1.0 - smoothstep(1.5, 4.5, abs(zq - z_c_mm))) * smoothstep(0.72, 0.92, dot(n0, nq));
        acc += nq * (w * beta);
    }
    return sp_unit3(acc, n0);
}

// Pillar 1: Bony-plane cel ramp + warm coral SSS terminator band (melanin-safe).
fn sp_eval_facial_planes(
    albedo: vec3f, irrad: vec3f, sss_w: f32, n_b: vec3f, v: vec3f,
    l_key: vec3f, l_rim: vec3f, p: StylizedPortraitParams
) -> vec3f {
    let m = dot(n_b, l_key);
    let vis_k = saturate(sp_luma(irrad) / max(0.28 + 1.15 * max(m, 0.0), 0.08));
    let m_eff = mix(min(m, p.ramp.x - 0.18), m, smoothstep(0.18, 0.68, vis_k));
    let w = max(p.ramp.z, 0.005);
    let b1 = smoothstep(p.ramp.x - w, p.ramp.x + w, m_eff);
    let b2 = smoothstep(p.ramp.y - w, p.ramp.y + w, m_eff);
    let r_cel = p.ramp.w + (p.sss.w - p.ramp.w) * b1 + (1.0 - p.sss.w) * b2;
    let r_lin = p.ramp.w + (1.0 - p.ramp.w) * saturate(0.5 + 0.5 * m_eff);
    let r_fin = mix(r_cel, r_lin, saturate(p.ctrl.z));

    let sig = select(max(p.sss.y, 0.02), max(p.sss.z, 0.02), m_eff >= p.ramp.x);
    let dm = (m_eff - p.ramp.x) / sig;
    let t_sss = exp(-0.5 * dm * dm);

    let y_a = sp_luma(albedo);
    let mu_skin = smoothstep(0.06, 0.42, y_a);
    let c_coral = mix(vec3f(0.95, 0.24, 0.10), vec3f(1.00, 0.34, 0.22), mu_skin);
    let c_sh = mix(vec3f(0.46, 0.44, 0.72), vec3f(0.58, 0.56, 0.82), mu_skin) * p.ramp.w;
    let a_glow = albedo * (max(y_a, 0.18) / max(y_a, 1e-4));

    let ndv = max(dot(n_b, v), 0.0);
    let rim_cel = smoothstep(0.62, 0.70, 1.0 - ndv) * smoothstep(0.02, 0.36, dot(n_b, l_rim));
    return albedo * mix(c_sh, vec3f(1.06, 1.00, 0.94), r_fin)
         + a_glow * c_coral * (p.sss.x * t_sss * saturate(sss_w))
         + vec3f(1.05, 0.84, 0.72) * (rim_cel * p.rim.x);
}

// Pillar 2A: Hair tangent from tile.wgsl K=8 sidecar (or 3x3 Sobel structure tensor fallback).
fn sp_hair_tangent(px: vec2i, dims: vec2i) -> vec4f {
    let ht = textureLoad(HairTangentTex, sp_clamp_px(px, dims), 0);
    if ht.w > 0.01 { return vec4f(normalize(ht.xy + vec2f(1e-6, 0.0)), clamp(ht.z, -0.55, 0.55), saturate(ht.w)); }
    var jxx = 0.0; var jyy = 0.0; var jxy = 0.0;
    for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
            let l_xp = sp_luma(textureLoad(HairResolved, sp_clamp_px(px + vec2i(dx + 1, dy), dims), 0).rgb);
            let l_xm = sp_luma(textureLoad(HairResolved, sp_clamp_px(px + vec2i(dx - 1, dy), dims), 0).rgb);
            let l_yp = sp_luma(textureLoad(HairResolved, sp_clamp_px(px + vec2i(dx, dy + 1), dims), 0).rgb);
            let l_ym = sp_luma(textureLoad(HairResolved, sp_clamp_px(px + vec2i(dx, dy - 1), dims), 0).rgb);
            let gx = l_xp - l_xm; let gy = l_yp - l_ym;
            jxx += gx * gx; jyy += gy * gy; jxy += gx * gy;
        }
    }
    let th = 0.5 * atan2(2.0 * jxy, jxx - jyy) + 1.5707963;
    let diff = jxx - jyy;
    let coh = sqrt(max(diff * diff + 4.0 * jxy * jxy, 0.0)) / max(jxx + jyy + 1e-4, 1e-4);
    return vec4f(cos(th), sin(th), 0.0, saturate(coh));
}

fn sp_eval_angel_ring(
    hr_rgb: vec3f, hr_a: f32, n_h: vec3f, v: vec3f, l_key: vec3f,
    r_cam: vec3f, u_cam: vec3f, f_cam: vec3f, t_pack: vec4f, p: StylizedPortraitParams
) -> vec3f {
    let base_h = hr_rgb / max(hr_a, 1e-4);
    let y_h = sp_luma(base_h);
    let y_cel = mix(max(y_h, 0.03) * 0.62, max(y_h, 0.05) * 1.18, smoothstep(0.08, 0.24, y_h));
    let hair_cel = base_h * (y_cel / max(y_h, 1e-4))
                 + vec3f(0.020, 0.024, 0.048) * (1.0 - smoothstep(0.02, 0.14, y_h));

    let t = sp_unit3(t_pack.x * r_cam + t_pack.y * u_cam + t_pack.z * f_cam, u_cam);
    let h = sp_unit3(l_key + v, v);
    let u_h = dot(n_h, r_cam);
    let tri = 2.0 * abs(2.0 * fract(3.5 * u_h) - 1.0) - 1.0;
    let zig = p.hair.w * tri * (0.65 + 0.35 * sin(11.0 * u_h + 1.3));
    let gap = smoothstep(0.14, 0.38, 0.5 + 0.5 * sin(19.0 * u_h + 0.7 * zig));

    let t1 = sp_unit3(t + n_h * (-0.09 + zig), t);
    let t2 = sp_unit3(t + n_h * (0.14 + 0.6 * zig), t);
    let s1 = sqrt(max(1.0 - dot(t1, h) * dot(t1, h), 1e-5));
    let s2 = sqrt(max(1.0 - dot(t2, h) * dot(t2, h), 1e-5));
    let coh = t_pack.w;
    let a_r = smoothstep(0.82, 0.89, pow(s1, max(p.hair.z, 8.0))) * (0.35 + 0.65 * gap) * smoothstep(0.18, 0.65, coh);
    let a_trt = smoothstep(0.40, 0.72, pow(s2, 16.0)) * (0.45 + 0.55 * coh);
    return hair_cel + vec3f(1.15, 1.08, 1.02) * (p.hair.x * a_r)
         + base_h * vec3f(1.35, 0.92, 0.62) * (p.hair.y * a_trt);
}

// Pillar 2B: Expressive glossy eye sclera/iris/catchlight (tracks rigged CorneaLayer).
fn sp_eval_eye(hdr: vec3f, albedo: vec3f, cornea: vec3f, n_b: vec3f, l_key: vec3f, p: StylizedPortraitParams) -> vec4f {
    let hi = max(albedo.r, max(albedo.g, albedo.b));
    let lo = min(albedo.r, min(albedo.g, albedo.b));
    let sat = (hi - lo) / max(hi, 1e-4);
    let is_sclera = smoothstep(0.24, 0.14, sat) * smoothstep(0.32, 0.52, sp_luma(albedo));
    let y_i = sp_luma(hdr);
    let lit_e = smoothstep(0.02, 0.22, dot(n_b, l_key));
    let sclera = mix(vec3f(0.66, 0.69, 0.86), vec3f(0.95, 0.94, 0.96), lit_e);
    let iris_sat = max(mix(vec3f(y_i), hdr, p.rim.z), vec3f(0.0));
    let iris_jewel = mix(iris_sat * 0.78, iris_sat * 1.48, smoothstep(0.04, 0.28, y_i));
    let p_c = max(cornea.r, max(cornea.g, cornea.b));
    let c_gloss = smoothstep(0.28, 0.36, p_c) * p.rim.y;
    let c_sub = smoothstep(0.08, 0.16, p_c) * (1.0 - smoothstep(0.28, 0.36, p_c));
    let col = mix(iris_jewel, sclera, is_sclera)
            + vec3f(1.45, 1.42, 1.38) * c_gloss + vec3f(0.65, 0.78, 0.95) * c_sub;
    return vec4f(col, c_gloss);
}

// Pillar 3: Depth + normal-discontinuity variable-weight chromatic ink contour (zero #000000 soot!).
fn sp_ink_edge(px: vec2i, dims: vec2i, z_c_mm: f32, n_c: vec3f, m_c: u32, tau_z: f32) -> f32 {
    if m_c == 0u { return 0.0; }
    var gz_x = 0.0; var gz_y = 0.0; var d_fg = 0.0; var g_n = 0.0; var e_m = 0.0;
    let offs = array<vec2i, 4>(vec2i(-1, 0), vec2i(1, 0), vec2i(0, -1), vec2i(0, 1));
    let zs = array<f32, 4>(
        sp_z_mm(textureLoad(DepthTex, sp_clamp_px(px + offs[0], dims), 0)),
        sp_z_mm(textureLoad(DepthTex, sp_clamp_px(px + offs[1], dims), 0)),
        sp_z_mm(textureLoad(DepthTex, sp_clamp_px(px + offs[2], dims), 0)),
        sp_z_mm(textureLoad(DepthTex, sp_clamp_px(px + offs[3], dims), 0))
    );
    gz_x = abs(zs[1] - zs[0]); gz_y = abs(zs[3] - zs[2]);
    let inv_z = 1.0 / max(z_c_mm, 10.0);
    for (var i = 0; i < 4; i++) {
        let q = sp_clamp_px(px + offs[i], dims);
        d_fg = max(d_fg, (zs[i] - z_c_mm) * inv_z);
        let nq = sp_unit3(textureLoad(MacroNormalTex, q, 0).xyz, n_c);
        g_n = max(g_n, 1.0 - clamp(dot(n_c, nq), -1.0, 1.0));
        if sp_mat_id(q, dims) != m_c { e_m = 1.0; }
    }
    let e_z = saturate(0.65 * (sqrt(gz_x * gz_x + gz_y * gz_y) * inv_z / max(tau_z, 1e-4))
                     + 0.55 * (max(d_fg, 0.0) / max(tau_z, 1e-4)));
    let e_n = smoothstep(0.085, 0.28, g_n);
    return max(e_z, max(0.82 * e_n, 0.88 * e_m));
}

fn sp_ink_color(m_c: u32, albedo: vec3f, sss_w: f32) -> vec3f {
    if m_c == 2u { return vec3f(0.032, 0.020, 0.034); } // velvety plum-sepia lash/eye
    if m_c == 3u || m_c == 4u { return vec3f(0.240, 0.110, 0.100); } // warm rose-taupe teeth/tongue
    if m_c == 5u { return max(albedo, vec3f(0.05)) * vec3f(0.17, 0.16, 0.25); } // indigo-plum/umber hair
    let y_a = sp_luma(albedo);
    let base = mix(vec3f(0.085, 0.024, 0.019), vec3f(0.200, 0.055, 0.038), smoothstep(0.06, 0.42, y_a));
    return mix(base, vec3f(0.26, 0.052, 0.042), saturate(sss_w - 0.55) * 0.65); // warm umber/crimson skin
}

fn sp_apply_stylized_portrait(px: vec2i, dims: vec2i) -> vec3f {
    let base = textureLoad(HdrBase, sp_clamp_px(px, dims), 0).rgb;
    if arrayLength(&StyleBuf) == 0u { return base; }
    let p = StyleBuf[0];
    if p.ctrl.x <= 0.0 { return base; } // Bit-exact photoreal bypass (--set style=0)

    let c = sp_clamp_px(px, dims);
    let z_ndc = textureLoad(DepthTex, c, 0);
    if z_ndc >= 0.9999 { return base; }

    let z_mm = sp_z_mm(z_ndc);
    let m_c = sp_mat_id(c, dims);
    let diff_p = textureLoad(DiffIrrad, c, 0);
    let alb = textureLoad(AlbedoMat, c, 0).rgb;
    let cornea = textureLoad(CorneaLayer, c, 0).rgb;
    let hr = textureLoad(HairResolved, c, 0);
    let n_b = sp_smooth_macro_normal(c, dims, p.ctrl.y, z_mm);
    let uv = (vec2f(c) + 0.5) / max(vec2f(dims), vec2f(1.0));
    let v = -sys::loft_ray(vec2f(c) + 0.5);
    let r_cam = sp_unit3(cross(-v, vec3f(0.0, 1.0, 0.0)), vec3f(1.0, 0.0, 0.0));
    let u_cam = sp_unit3(cross(r_cam, -v), vec3f(0.0, 1.0, 0.0));
    let f_cam = -v;
    let l_key = sp_unit3(sys::frame.sun.xyz, vec3f(-0.56, 0.46, 0.69));
    let l_rim = sp_unit3(vec3f(-l_key.x, 0.42, -l_key.z), vec3f(0.44, 0.36, -0.82));

    var stylized = base;
    var eye_gloss = 0.0;
    if m_c == 1u || m_c == 3u || m_c == 4u {
        stylized = sp_eval_facial_planes(alb, diff_p.rgb, diff_p.w, n_b, v, l_key, l_rim, p);
    } else if m_c == 2u {
        let er = sp_eval_eye(base, alb, cornea, n_b, l_key, p);
        stylized = er.rgb; eye_gloss = er.w;
    }

    if hr.a > 0.01 {
        let tp = sp_hair_tangent(c, dims);
        let h_col = sp_eval_angel_ring(hr.rgb, hr.a, n_b, v, l_key, r_cam, u_cam, f_cam, tp, p);
        stylized = h_col * hr.a + stylized * (1.0 - hr.a);
    }

    var e_raw = sp_ink_edge(c, dims, z_mm, n_b, m_c, p.ink.x);
    if p.ink.w > 0.5 {
        e_raw = max(e_raw, 0.85 * sp_ink_edge(c + vec2i(0, -1), dims, z_mm, n_b, m_c, p.ink.x));
    }
    let w_dist = clamp(p.ink.z / max(z_mm, 10.0), 0.55, 1.35);
    let m_eff = dot(n_b, l_key);
    let w_light = mix(1.38, 0.36, smoothstep(0.05, 0.72, m_eff)) * mix(1.22, 0.84, 0.5 + 0.5 * n_b.y);
    let w_zone = select(1.0, 0.55, m_c == 3u || m_c == 4u);
    let w_ink = clamp(w_dist * w_light * w_zone, 0.25, 1.85);
    let alpha_max = p.ink.y * select(1.0, 0.62, m_c == 3u || m_c == 4u);
    let ink_a = smoothstep(0.34 / w_ink, 0.72 / w_ink, e_raw) * alpha_max * (1.0 - smoothstep(0.20, 0.45, eye_gloss));
    let ink_c = sp_ink_color(m_c, select(alb, hr.rgb / max(hr.a, 1e-4), m_c == 5u), diff_p.w);

    let out_c = mix(stylized, ink_c, ink_a);
    return mix(base, max(out_c, vec3f(0.0)), saturate(p.ctrl.x));
}
```

---

## 6. Verification & Acceptance Gates

| Gate | Check | Pass Criterion |
|---|---|---|
| **G1 — Bit-Exact Bypass** | `SHA256(style=0)` vs. baseline photoreal render | Exact match (`0` pixel diff) |
| **G2 — Determinism** | 2× consecutive renders at `style=1` & `style=2` | `det: true`, bit-identical RGBA hashes (`0` `dpdx`/`fwidth`/`eye.w`) |
| **G3 — No Muddy Black Ink** | Min linear luminance across `ink_a > 0.5` on `mat_id == 1` | `Y_ink > 0.015` linear (warm umber/crimson/espresso; `0` `#000000` soot pixels) |
| **G4 — Multi-Race + Pose** | Fair, dark melanin, Orc; neutral, smile, blink, `±35°` yaw | Coral SSS terminator glows cleanly on **both** fair & dark skin; eye catchlight tracks blink |
| **G5 — Angel-Ring Stability** | `±15°` smooth yaw sequence on straight (`tile.wgsl` `K=8`) & coiled hair | `< 1.5%` frame-to-frame shimmer; zero `pack_half2` clamp artifacts |
| **G6 — Budget & Red Lines** | Apple M4 Metal `1024²` profile + `git diff --stat` | `<= 0.45 ms` p50 · `0 LOC` in `crates/` · `0` WGSL `override`s |
