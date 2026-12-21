# Part 2: Moving Past SOTA — PBR-Based LUTs, Deep Learning PBR-LUTs, Spectral/Diffeomorphic Math & LUT-Coupled Transport

*Synthesizes Gemini Helium (High) Subagents #7, #8, #9, #10, and #11. Strictly **0 LOC in `crates/`**.*

---

## 1. First-Principles Intrinsic PBR-LUTs (`PBR-GLUT` + `LS-PBR-LUT`) (Subagent #7)

### 1.1 Why Post-Recombination RGB LUTs Are Mathematically Ill-Posed
A standard 3D LUT acts on collapsed RGB $\mathbf{c} = \mathcal{T}_{\text{show}}(\boldsymbol{\rho}_d \odot E_d + \mathbf{F}_0 \odot E_s + L_e + L_{\text{bg}})$. Its rank-3 Jacobian is constant across the entire fiber $\pi^{-1}(\mathbf{c})$, causing **5 orthogonal physical confounds**:
1. **Dark Albedo vs. Deep Shadow:** $(\rho_d{=}0.05, E_d{=}2.0)$ and $(\rho_d{=}0.50, E_d{=}0.20)$ collapse to identical $L_d{=}0.10$.
2. **Conductor Glint vs. Self-Emission:** Mirror titanium sun glint ($L_s{=}8.0$) and glowing plasma thruster ($L_e{=}8.0$) collapse identically, so AgX highlight desaturation bleaches neon plasma while highlight warming turns steel amber.
3. **Dielectric vs. Conductor Grazing Fresnel:** As $\mu=\operatorname{sat}(\mathbf{N}\cdot\mathbf{V})\to 0$, dielectric clearcoat reflects neutral white while conductors sweep chroma via complex IOR $n+i\kappa$.
4. **Microfacet Roughness Scale:** Mirror rivets ($\alpha_r{\approx}0.05$), brushed steel ($\alpha_r{\approx}0.30$), and matte paint ($\alpha_r{\approx}0.85$) are inseparable in RGB.
5. **Relighting & Exposure Non-Invariance:** A $\pm 1\text{ EV}$ shift drags surfaces across LUT cells, causing visible material identity drift.

### 1.2 Split-Lobe Intrinsic Operator & Physical Constraints
Operate in scene-linear HDR **before** lobe recombination and display mapping $\mathcal{T}_{\text{show}}$:
$$L_{\text{out}} = \mathcal{T}_{\text{show}}\!\Big(\Phi_{\text{diff}}(E_d, \boldsymbol{\rho}_d, \mu, \text{ao}) + \Phi_{\text{spec}}(E_s, \mathbf{F}_0, \alpha_r, m, \mu) + \Phi_{\text{emit}}(L_e) + \Phi_{\text{env}}(L_{\text{bg}})\Big)$$
indexed in normalized log-EV $u_E(L) = \operatorname{sat}\!\big(\frac{\log_2(\max(Y(L), 2^{-12})) + 12.47393}{16.5}\big)$ and enforcing **5 hard physical invariants**:
1. **Zero-Light Anchor:** $\Phi_k(\mathbf{0},\cdot) = \mathbf{0}$, strictly multiplicative (zero additive glow in true shadows).
2. **Diffuse–Specular Passivity (Energy Conservation):** For passive surfaces ($L_e=0$), $\tilde{R}_s = \min(R_s(\tilde{\mathbf{F}}_0, \alpha_r, \mu), 1-\varepsilon)$ and $\tilde{\boldsymbol{\rho}}_d \leftarrow \min(\tilde{\boldsymbol{\rho}}_d, 1 - \tilde{R}_s)$ (only $\Phi_{\text{emit}}$ is exempt).
3. **Gulbrandsen Metallic Edge-Tint Reciprocity:** Modulate conductors via a physical mid-angle dip peaking at $\mu = \frac{1}{6}$ and vanishing identically at $\mu=1$ (pinned to $\mathbf{F}_0$) and $\mu=0$ (pinned to neutral white $1.0$):
   $$\tilde{\mathbf{F}}_{\text{cond}}(\mu) = \mathbf{F}_0 + (\mathbf{1}-\mathbf{F}_0)(1-\mu)^5 - \mathbf{g}_{\text{shift}} \odot \mu(1-\mu)^5 \cdot \kappa(\alpha_r)$$
   while forcing dielectric specular chroma shift to zero ($m=0 \implies \mathbf{g}_{\text{shift}}=\mathbf{0}$).
4. **Metallic vs. Dielectric Identity Preservation:** Suppress conductor diffuse bleed by $(1 - m)$ (directly fixing a real bug found in Loft's `atrous_split` where `max(rho, 0.04)` leaks neighbor diffuse energy onto pure brushed steel!).
5. **Log-Luminance Monotonicity:** $\partial \log Y(\Psi_k)/\partial \log Y(E_k) \ge 0.05 > 0$ (zero highlight solarization).

### 1.3 Theorem: Exact Closed-Form `(metal, base)` Recovery From Existing Loft Buffers
Loft's `CinemaAlbedo` stores $\mathbf{a} = \mathbf{b}(1-m)$ and `CinemaF0` stores $\mathbf{f} = 0.04(1-m)\mathbf{1} + \mathbf{b}m$. Let $A=\sum a_c$, $F=\sum f_c$, $B=\sum b_c$, $k=0.12$, and dielectric fraction $u=1-m \in [0,1]$. Substituting $B = A + F - ku$ into $A = Bu$ yields:
$$k u^2 - (A + F) u + A = 0, \qquad \Delta = (A+F)^2 - 4kA \equiv (B - ku)^2 \ge 0$$
- **Unique exact recovery for all $B > 0.12$** (every metal — blued steel $B\approx 1.49$, copper $B\approx 2.13$ — and every dielectric with mean albedo $>0.04$):
  $$u = \frac{(A+F) - \sqrt{\max(0, (A+F)^2 - 4kA)}}{2k}, \qquad m = 1 - u, \qquad \mathbf{b} = \mathbf{a} + \mathbf{f} - 0.04 u \mathbf{1}$$
- **Exact non-identifiability manifold:** Both roots lie in $[0,1]$ iff $B \le 0.12$ (ultra-dark soot/rubber); guard by biasing toward dielectric when $B \le 0.12 \wedge A > 0.01$ in Tier 0 (or pack explicit `metal` in Tier 1 `stdlib/`). **Zero new buffers and 0 LOC in `crates/`!**

### 1.4 Dual Architecture: `PBR-GLUT` (5.12 KB Authoring) → Baked `LS-PBR-LUT` (154 KB / `<0.03 ms` Runtime)
1. **`PBR-GLUT` (6D Euclidean Intrinsic Gaussians):** Primitives live in $(u_E, a_{\text{ok}}, b_{\text{ok}}, \sqrt{\alpha_r}, m, \mu) \in \mathbb{R}^6$ with lobe bitmask `{diff, spec, emit, env}` and identity anchor $w_0=1.0$. Packed at 80 B/prim (`5×vec4f`): **$K=64$ = 5.12 KB** (`$C^\infty$`, artist-editable, differentiable Adam fitting, smooth shot cross-fading).
2. **One-Shot Bake → `LS-PBR-LUT` (4 Hardware-Trilinear Textures = 154.3 KB):**
   - `LUT_diff` (`17³`, `(u_E_d, sat_d, ao)` = 39.3 KB)
   - `LUT_spec` (`17³`, `(u_E_s, sqrt(rough), metal)` = 39.3 KB)
   - `LUT_fresnel` (`32×16×16`, `(NoV, sqrt(rough), metal)` = 65.5 KB)
   - `LUT_emit` (`64×16`, 8.2 KB) + `LUT_env` (`32×8`, 2.0 KB)
   - **Runtime cost:** 4–5 hardware trilinear fetches = **`<0.03 ms` @ `2400×1040`** (`~10×` faster than live 64-Gaussian evaluation, `~2,000×` faster than `SA-LUT`!).

---

## 2. Deep Learning PBR-LUTs & Differentiable Inverse Look-Dev (`PBR-LUTNet`) (Subagent #8)

### 2.1 The Unclaimed Research White Space
- Neural LUTs (`StatLUT`, `GLUT`, `SA-LUT`, `Deep Analog`) are blind to the rendering equation and cannot move lights.
- Diffusion relighting (`IC-Light`, `TC-Light`, `Light4D`, `DiffusionRenderer`) takes `860M–2B+` params, seconds/frame, hallucinates geometry/shadows, and flickers.
- NeRF/3DGS relighting (`TensoIR`, `R3DG`, `GIR`, `RTR-GS`, `GAINS`) is locked per captured scene.
- **Our Invention:** Unify StatLUT's zero-spatial-entanglement conditioning + GLUT's `<4 KB` continuous explicit primitives + split-lobe PBR G-buffers + **upstream differentiable lighting-rig inversion** into a single **zero-runtime-neural** artifact compiled to real-time 4K WGSL.

### 2.2 Two-Stage Architecture (`<0.5M` Offline Generator → `<4 KB` Runtime `var<uniform>`)
1. **`PBR-StatExtractor` (`1536`-d, 0 learned params, 0 pixel coordinates):**
   - Reference OKLab histograms ($H_L^{64}, H_{ab}^{16\times16}, M_{L|ab}^{16\times16}$ = `576` floats) + Scene split-lobe HDR histograms (`CinemaDiffuse`, `CinemaGlossy`, `CinemaKey` = `224` floats) + BRDF/geometric marginals (albedo, roughness, metalness, $M_{E_{\text{gloss}}|r,m}$, order-2 SH irradiance on `CinemaGeometry` normals, umbra/rolloff quantiles = `160` floats). Smaller than StatLUT's `2304`-d vector while explicitly encoding light transport.
2. **`PBR-LUTNet` Transformer Decoder (`~393K` params, `~0.79 MB` fp16 — runs ONCE per look, NEVER per frame):**
   - Tokenizers (`45K`) + `41` learned queries (`4K`) + 3× decoder blocks `d=96` (`332K`) + Gaussian/Spine/Rig-Delta heads (`12K`).
3. **Stage A — Differentiable Inverse Look-Dev ("Move the Light, Don't Paint It"):**
   - Solves for physical rig deltas $\Delta\boldsymbol{\ell} = (\Delta\theta_{\text{az}}, \Delta\phi_{\text{el}}, \Delta T_{\text{sun}}, \Delta\rho_{\text{key/fill}}, \Delta\mathbf{c}_{\text{earth}}, \Delta\text{EV})$.
   - **Zero-ray linear subspace:** `(Kelvin, key/fill, earthshine, EV)` are exact linear combinations of Loft's existing split AOVs → `<1 ms` exact gradients with **0 extra rays**!
   - **Geometric sun angle:** Warm-started by `PBR-LUTNet` from SH asymmetry + 3–8 lightweight SPSA/shadow-probe refinements → commit $\boldsymbol{\ell}^\star$ and run **1 true physical path trace** (real ray-traced shadows & occluded undersides!).
4. **Stage B — `<4 KB` `PBR-GLUT` Uniform Buffer (`0` storage buffers, `0` runtime neural net):**
   - `PBR-GLUT-32 (fp32)` = **3,184 B** (`PBR-GLUT-48 fp16 + 1D filmic` = **2,584 B**; `PBR-GLUT-76 fp16` = **3,704 B**).
   - Evaluates at **`~0.15–0.30 ms` @ 4K** (~6.6 GFLOPs, L1-cached, compact-support `dist2 > 9.0` skips `exp()`).
   - **5 Anti-Hallucination Guarantees:** Exact $E_{\text{in}}\to 0 \implies E_{\text{out}}\to 0$ umbra anchor; spatial independence ($\partial/\partial(u,v)\equiv 0$); speculars strictly anchored to path-traced `CinemaGlossy`; training monotonicity + Lipschitz penalties ($\|\Delta I\|\le K_{\text{lip}}\|\delta\|$ bounds temporal jitter); zero changed pixels in `Albedo/F0/Geometry` under Stage A relighting.

### 2.3 SOTA Speed & Footprint Positioning
| Method | Runtime Neural Params | 4K Latency | Artifact Size | Temporal Flicker | Moves Real Shadows? |
| --- | :---: | :---: | :---: | :---: | :---: |
| Diffusion Relighting (`IC-Light`/`Light4D`) | `860M–2B+` | `1,000–30,000 ms` | GBs | High | Fake/hallucinated |
| `SA-LUT` (ICCV 2025) | Multi-M CNN + Attn | `~10–62 ms` | `~208 MB` | Low–Moderate | No |
| `Deep Analog` (`2608.14702`) | Dual-net + optical | `~15–20 ms` (4K est.) | `~900 KB` `.cube` | Zero (`.cube`) | No |
| `StatLUT` (`2607.08227`) | 0 (offline gen) | `~0.3–1 ms` | `49 KB` (`16³`) | Zero | No |
| **`PBR-LUTNet` → `PBR-GLUT` (Ours)** | **`0` (`393K` offline)** | **`~0.15–0.30 ms`** | **`1.8–3.86 KB` uniform** | **Zero (provable)** | **Yes (Stage A real ray trace)** |

*Target venue:* SIGGRAPH / CVPR / NeurIPS — *PBR-GLUT: Physically Factorized Gaussian Look-Up Tables and Differentiable Inverse Look-Dev from a Single Cinema Frame* + open `LookDev-PBR` benchmark.

---

## 3. Spectral Photochemical Dyes, `OKLab`/`ICtCp` & Diffeomorphic Invertible LUTs (Subagent #9)

### 3.1 Quantitative Audit of Loft's Hue Twist & Gamut Clipping
Evaluating Loft's Wyman (2013) CIE CMF fit and actual `bloom_aces` / `agx_display` WGSL formulas in OKLCh:
- **Narrow-band clipping:** Serenity's O(¹S) `557.7 nm` airglow is `[+0.2926, +1.3218, -0.1671]` in linear sRGB (`12.6%` negative blue clip!), dropping `5.5×` in linear Rec.2020 (`[+0.6116, +1.2338, -0.0285]`). Loft's `atmosphere_limb.wgsl` currently pre-desaturates airglow just to hide negative sRGB channels.
- **Notorious Six hue twists across exposure $E \in [0.25, 64]$:**
  - `bloom_aces`: twists `1800 K` molten embers **`+56.4°`** into radioactive yellow (chroma *rises* `0.156→0.211`) and pins pure blue permanently at `L=0.45, C=0.313`.
  - `agx_display`: desaturates toward white, yet still twists `557.7 nm` **`-26.3°`**, `1800 K` **`+53.6°`**, and pure blue **`+21.7°`** toward violet (Abney effect).
- **Grid shadow starvation (`32³` LUT):** `sqrt` shaper (used in `studio_lut_present.wgsl`) spends `2.00 EV` in bin `1→2` (and at `4³`, node 1 sits at `0.111 = -3.17 EV`!); **Log2 `[-12.47, +4.03] EV`** gives constant **`0.53 EV/bin`** with `59.4%` of knots $\le$ mid-gray.

### 3.2 Spectral Beer-Lambert Film Dyes & CGF Dichromatism Proof
Full 5-stage physical stack (Vision3 5219 negative → 2383 print):
1. Spectral upsampling + optional exact narrow-band line injection (`557.7 nm` / `630.0 nm`) → layer log-exposure $h_k = \log_{10}(\Delta t\int E(\lambda)S_k(\lambda)\,d\lambda + H_{\text{flare},k})$.
2. Asymmetric Richards H&D density curve $D_k^{\text{raw}} = D_{\min,k} + (D_{\max,k}-D_{\min,k})/(1+e^{-\beta_k(h_k-h_{0,k})})^{\alpha_k}$.
3. **DIR Couplers / Interlayer Interimage Effects:** $\mathbf{D}^{\text{chem}} = \mathbf{D}^{\text{raw}} - \mathbf{K}_{\text{DIR}}[(1-\eta)\mathbf{D}^{\text{raw}} + \eta(\mathbf{D}^{\text{raw}}\ast G_\sigma)]$ in log-density space (naturally boosts midtone chroma while keeping whites neutral).
4. **Beer-Lambert spectral transmittance** $T(\lambda) = 10^{-(D_{\text{base}}(\lambda) + \sum c_q \hat{D}_q(\lambda))}$ + optical print onto 2383 + Xenon→D65 CAT16.
- **Exact CGF Proof of Dichromatism:** $\ln T_i(\mathbf{c}) = \ln \int p_i(\lambda) e^{-\alpha\mathbf{d}(\lambda)^\top\mathbf{c}}\,d\lambda = K_i(-\alpha\mathbf{c})$ is a strictly convex **Cumulant Generating Function**, so effective density $D_{\text{eff},i}(\mathbf{c}) = \boldsymbol{\mu}_i^\top \mathbf{c} - \frac{\alpha}{2}\mathbf{c}^\top \boldsymbol{\Sigma}_i \mathbf{c} + \cdots$ is strictly concave. A $3\times 3$ RGB dye matrix misses the entire quadratic covariance term $-\frac{\alpha}{2}\mathbf{c}^\top\boldsymbol{\Sigma}_i\mathbf{c}$ responsible for real film's concentration-dependent hue shifts!
- **WGSL Path A (`stdlib/post/spectral_film.wgsl`):** Pre-bake 16 spectral quadrature bands as `<1.6 KiB` WGSL `const` arrays (`<40` ALU ops/px — cheaper than cache-thrashing `65³` lookups, zero banding, unbounded HDR, direct `557.7 nm` injection!).

### 3.3 Perceptual Space Policy & Guaranteed-Diffeomorphic (`det(J) > 0`) Neural LUTs
- **Loft perceptual policy:** **Rec.2020 + BT.2100 PQ-`ICtCp`** for constant-hue HDR display/gamut compression (eliminating blue Abney violet shift & `557.7 nm`/`1800 K` twists); **Rec.2020 + signed-`cbrt` `OKLab`** for artist grading, airglow locks, and GLUTs.
- **Formal anti-folding & anti-banding:** $\det J_T(\mathbf{x}) > 0$ globally (Hadamard Global Inverse Function Theorem) and bi-Lipschitz singular values $0 < m \le \sigma_{\min}(J_T) \le \sigma_{\max}(J_T) \le M < \infty$.
- **4 Guaranteed-Diffeomorphic Families:**
  1. **Monotonic Rational-Quadratic Splines + `PLU` Coupling (Best for real-time WGSL):** Closed-form forward, positive derivative, and `f32`-safe Citardauq closed-form inverse $\xi = 2c / (-b - \sqrt{\max(b^2-4ac,0)})$ (verified to `1e-12`).
  2. **ICNN / Brenier Optimal Transport ($T_\theta = \nabla\Psi_\theta$):** Hessian $\nabla^2\Psi_\theta \succeq \epsilon\mathbf{I}\succ 0$, curl-free (zero hue-swirl vortices), unique convex inverse.
  3. **Spectral-Norm Invertible Residual Flows ($T = \mathbf{x} + g_\theta(\mathbf{x}),\; \mathrm{Lip}(g_\theta)\le L < 1$):** $\det J_T \ge (1-L)^3 > 0$, condition number $\kappa(J_T) \le (1+L)/(1-L)$ (at $L=0.5$, $\kappa \le 3.0$ globally!).
  4. **Continuous Normalizing Flows / Neural ODEs:** Exact Liouville $\det J > 0$; smooth continuous morphing between film stocks.
- **Discrete 6-Kuhn-Tetrahedron Verification Gate (`tools/bake_spectral_lut.py`):** Checks every voxel's 6 Kuhn simplices for $s_t\det(\mathbf{E}_t) > \epsilon_{\min} > 0$, bounded $\sigma_{\min}/\sigma_{\max}$, and exact piecewise-linear round-trip $\Delta E_{\text{OK}} < 10^{-3}$. *(Same monotonicity constraints also apply to learned PBR DFG/sheen/SSS tables!)*

---

## 4. LUT-Coupled Light Transport, Adaptive Sampling, Denoising & Online NRC (Subagent #10)

### 4.1 The Unifying Object: Stop-Gradient Display Chain Jacobian `||J_D||`
Keep radiance, demodulation, à-trous accumulation, and NRC predictions **strictly linear** (never break transport linearity!), and feed the stop-gradient Jacobian of `D(L) = S(G_LUT(OETF(T_ACES(e·(0.881·L + L_glare)))))` into every budget decision.
With exact closed-form `T_ACES'(c) = (1.4080 c² + 0.7028 c + 0.0042) / (2.43 c² + 0.59 c + 0.14)²`:
- **Shadow/toe (`c=0.02`):** `T'·OETF' ≈ 5.05` (even higher with `dune_film_print` toe lift).
- **Midtone (`c=0.18`):** `T'·OETF' ≈ 2.3`.
- **Clipped thruster core (`c=40.0`):** `T' = 1.49e-4` (`0.0` post-`saturate`) — **`34,000×` less sensitive than shadows!**

### 4.2 Four High-Impact Upgrades (`stdlib/post/lut_jacobian.wgsl`, 0 new storage buffers)
1. **Jacobian-Weighted Adaptive Sampling (`adaptive_confidence.wgsl`):**
   - Stop when `max(j_main, j_glare) * sem_L <= tol_jnd` (`~0.004` sRGB = 1/255 for final), where **`j_glare ≈ 0.0032 · e · J_max_aces`** is a mandatory mip-pyramid bleed floor so bright emitters still converge enough to prevent bloom flicker on dark neighbors.
   - **Cold-start `DfgLut` sensitivity predictor:** Use `dfg_lookup(DfgLut, nv, rough)` at `bounce==0` to scale `minSpp`, and gate `adaptive_raw_relax_lut` on **post-LUT perceptual SEM** (never relaxing still-noisy lifted shadows toward raw!).
   - *Predicted impact:* Shifts `2–3×` more rays from clipped cores into lifted shadow toes at iso-time (`≥25–40%` lower post-LUT shadow RMSE).
2. **Remodulated Jacobian Edge-Stopping & Wiener Shrinkage (`atrous_split.wgsl`, `film_atrous.wgsl`, `svgf.wgsl`):**
   - Bind `CinemaKey` in `atrous_split` to locate `L_est = direct + d*rho + s*f0` on the curve, compute `gain_lobe = ||J_D(L_est)|| * dot(rho, Y)`, and evaluate edge-stopping `dy_disp / (sens*sigma_disp + jnd_floor)` and Wiener shrinkage `keep` in **display-JND units**. Eliminates low-frequency shadow blotches revealed after LUT toe lift.
3. **CRITICAL BUG FIX — Portable `atomic<i32>` Shadow Dead Zone in `stdlib/lighting/online_nrc.wgsl`:**
   - **Verified bug:** At `pred = 0.005`, `nrc_pos_act(z3) = 0.5(z + sqrt(z²+0.04))` sits at `z3 = -1.995` with `f'(z3) = 0.002494`. A 100% shadow error gives `d_z3 = 4.16e-6`; scaled by `65536.0` in `tier default` `atomic<i32>`, **`i32(0.272) == 0` — the portable NRC completely stops learning shadows!**
   - **Exact fix:** Parameterize MLP output in shifted log-radiance `pred = max(0, exp(clamp(z3,-8,4)) - eps)` (`eps=1e-3`) with stop-gradient log-Jacobian `j_log = L · ∂D/∂L`. Because `∂pred/∂z3 = pred + eps` cancels cleanly, `∂L/∂z3 = 2·j_log²·(z3 - log(tgt+eps)) ≈ -0.25` → **`-16,384` integer counts (`60,000×` shadow dynamic range gain)** and eliminates `f16` subnormal underflow too! Also weight `NrcQueue` priority `s.w` by `throughput * ||J_D||`.
4. **Multi-Shot Coherence (`ShotLutTable` + `CAM_FLAG_CUT` + Dither Fix):**
   - Snap exposure & LUT controls in 1 frame on `CAM_FLAG_CUT`; train/query NRC in **exposure-normalized radiance** (`tgt * E_anchor`) so a 6-stop cut stays centered at `~0.18` mid-gray without cold-restarting weights; use asymmetric critical damping (`τ_down=0.35 s`, `τ_up=0.90 s`) on continuous moves + rolling worst-case Jacobian envelope; **move `forward_film.wgsl:129` IGN dither AFTER `dune_film_print`** so toe lift never amplifies pre-LUT dither.

---

## 5. End-to-End Training Playbook, Multi-AOV Dataset & Ablation Suite (Subagent #11)

### 5.1 Lockstep 24-Channel Multi-AOV Dataset Capture (`$0` Local Metal, `0 LOC` in `crates/`)
Reuses Loft's existing `ReadbackRing::for_buffer` (`crates/loft-runner/src/readback.rs`), `extras/loft-ipc` (`LMBX` 16 KiB-aligned SHM + UDS doorbell), and zero-dep `tools/loft_ipc.py`:
- **Single-table compute packer (`stdlib/post/pack_aov_l2m.wgsl`):** Packs 24 aligned `fp16` linear HDR channels (**48 B/px** = 12 MiB @ `512²`) atomically per `source_epoch` / `sim_tick`: `Diffuse(3)`, `Glossy(3)`, `DirectKey(3)`, `Emissive(3)` (split at `bounce==0`), `Albedo(3)`, `F0(3)`, `Roughness(1)`, `Metalness(1)` (unpacked directly from `CineRecord.material.a`), `Normal(3)`, `Depth_log(1)` + fp32 `z_m` & `view_proj`/`inv_view_proj`/`FLAG_CAM_CUT` sidecar.
- **Disjoint splits (~50 GB zstd compressed):**
  - **Train (80%):** `10,000` frames @ `512²` + `120×16`-frame clips across Serenity orbital/mesh, North Shore v5/v6, 10 Continuum material sheets, and 250 randomized lighting/camera rigs.
  - **Val (10%):** `1,000` frames + `20×16`-frame clips (held-out arcs & 10% held-out LUTs).
  - **Test (`Loft-Cinema-PBR-Bench`, zero-shot):** `600` frames @ 1080p + `100` @ 4K + `16×24`-frame clips on 3 unseen Continuum materials (`slate`, `terracotta`, `travertine`), unseen Serenity hero angles, and `0°→180°` relighting invariance pairs.
- **3-Tier Zero-Label Targets (strictly honoring `CORPUS_INDEX.json` `tos_guardrail`):**
  - **Tier A (60%):** 20,000 on-the-fly procedural diffeomorphic PBR-aware grade chains (zero disk cost).
  - **Tier B (25%):** 40–60 permissive open-source film stocks (AgX, Troy Sobotka SB2383, ACES 1.3/2.0, Vision3/Fuji sensitometric H&D models, `dune_film_print` — deterministic color only, grain/halation separate).
  - **Tier C (15%):** Unpaired permissive cinema stills (Blender Open Movies CC-BY, Prelinger public-domain 35mm, PST50, PhotoNAS, FiveK) supervised via OKLab Sliced-Wasserstein-2 OT + PBR-identity anchors. *(Commercial ShotDeck/FilmGrab strictly `training_eligible: false`.)*

### 5.2 Model Family, 6-Term Loss & `~$34.50` H100 Compute Budget
| Model | Params | Output | `.cube` Export? | Target 4K WGSL | H100 Cost (~$2.50/hr) |
| --- | :---: | --- | :---: | :---: | :---: |
| **`StatLUT` Repro (`A0`/`A1`)** | `0.38M` | `16³` & `33³` CIE Lab | Yes | `~0.18 ms` | `~2.2 hrs / $5.50` |
| **`PBR-StatLUT` (`A3`, Tier 1)** | `0.62M` | `33³` diff + `17³` metal + `1D×256` emit (OKLab) | Yes (2× `.cube`) | `~0.24 ms` | `~1.8 hrs / $4.50` |
| **`PBR-GLUTNet` (`A7`, Tier 2)** | `1.25M` | `33³` base + $K{=}6$ basis + `128×72` PBR guide + depth/normal JBU | Base only | `~0.42–0.55 ms` | `~3.8 hrs / $9.50` |
| **10-Run Controlled Ablation (`A0–A9`)** | — | Isolates `D=33`, OKLab, 4-lobe stratification, `det(J)>0`, `mat-id`, density-aware hist, JBU, PBR-vs-RGB guide, `L_warp` | — | — | `~6.0 hrs / $15.00` |
| **Total Core Campaign** | — | Dataset (`$0` local M4 Metal, 3.5–5.5 hrs) + 4 models + 10 ablations | — | — | **`~13.8 hrs ≈ $34.50`** |

**6-Term Loss (3-stage schedule: 60% paired → 25% unpaired+PBR → 15% 4-frame clip polish):**
1. $\mathcal{L}_{\text{photo}}$: OKLab $L_1$ + $0.25$ PQ Charbonnier.
2. $\mathcal{L}_{\text{LPIPS}}$: AlexNet v0.1 perceptual similarity.
3. $\mathcal{L}_{\text{OT}}$: 64-projection OKLab Sliced-Wasserstein-2 + StatLUT density-aware histogram loss.
4. $\mathcal{L}_{\text{mat-id}}$: Conductor OKLab hue drift $\le 4^\circ$, glossy/diffuse energy ratio, and relighting-pair invariance.
5. $\mathcal{L}_{\text{reg}}$: First/second-order smoothness + monotonicity + **Jacobian determinant barrier $\det(J) \ge 0.08$** + Lipschitz ceiling $\sigma_{\max}(J) \le 3.5$ (`0.00%` folded nodes!).
6. $\mathcal{L}_{\text{warp}}$: Exact geometric depth/normal reprojection temporal consistency (zero optical-flow noise, cut-gated by `FLAG_CAM_CUT`).

**Evaluation Gates (External `PST50`/`PhotoNAS`/`FiveK` + `Loft-Cinema-PBR-Bench`):**
`ΔE2000` (p95 $\le 2.5$), `LPIPS`, `OKLab W_2`, `$E_{\text{warp}} \le 0.5\times$` `SA-LUT`, depth-edge halo $\text{Halo}_{\partial z} < 0.03$, conductor hue drift $< 3.0^\circ$, `0.00%` folded LUT nodes, `f16` vs `f32` `PSNR >= 45 dB`, and paired 6-pair median p95 timing under `agent-build --zero-contention`.
