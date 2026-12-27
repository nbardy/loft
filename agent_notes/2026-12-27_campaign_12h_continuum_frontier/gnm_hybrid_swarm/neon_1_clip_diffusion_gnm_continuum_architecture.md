# CLIP & Diffusion-Guided Parametric GNM + Continuum Architecture
## Replacing Unconstrained 3D Diffusion with a Lipschitz-Certified Procedural Continuum Manifold

**Author:** Neon #1 (`CLIP & Diffusion-Guided Parametric GNM+Continuum Optimizer Architect`)  
**Date:** 2026-12-27  
**Baseline Anchor:** Overnight 3×4 Program & Opus M12.5 Ship-Gate Audit (`6.8/10` overall character roster; `7.3` Idris Elba @ `15.82 ms` min / `17.27 ms` p50 uncontended M4 Metal; `6.4` Fair Hero; `6.8` Uruk-hai; `6.6` Mordor Orc; `6.5` Cave Troll; `7.0` Wave C3 6-Domain Universe @ `8.30 ms` min / `9.85 ms` p50 M4 Metal; `33.3 dB` Metal–CPU parity)  
**Architectural Red-Line Invariant:** Strictly **`0 LOC` in `crates/`**. Every compiler contract, `wgpu` runner invariant (`≤ 7` storage buffers/stage, deterministic passes), `@Space`/reach/Lipschitz certificate, and passive BRDF bound remains untouched.

---

## Executive Thesis

The core failure of modern generative 3D pipelines (DreamFusion/SDS, Magic3D, ProlificDreamer, 3DGS-from-diffusion) is **not** that CLIP, DINOv2, or 2D diffusion teachers lack visual knowledge—it is that they backpropagate that knowledge into an **unstructured, unconstrained, $10^7$-DoF representation** (NeRFs, dense SDF grids, soup-of-Gaussians, raw tetrahedra). Conversely, our overnight 3×4 program proved that Loft's **GNM + Continuum Shape + Continuum Surface + Groom v5** stack already delivers mathematically certified, instantaneously animatable, passive multi-bounce rendering at **60 FPS on Apple M4 Metal**, yet manual/landmark-only authoring stalled at `6.8/10` because 22 sparse 2D keypoints cannot see interior shading planes, brow/lid folds, beard-occluded jawlines, or multi-scale optical coupling.

**The unifying architecture:** Keep CLIP, SigLIP, DINOv2, and multi-view diffusion models strictly as **multi-scale differentiable semantic & geometric critics**, and **swap out the free-form neural 3D generator for Loft's Lipschitz-Certified Parametric Continuum Manifold**
$$\mathcal{M} = \bigl\{\, G(\beta_{\text{GNM}}, \psi_{\text{GNM}}, \theta_{\text{Shape}}, \theta_{\text{Surface}}, \theta_{\text{Groom}}, z_{\text{Groom}}) \,\bigr\}, \qquad \dim(\text{continuous}) \approx 360\text{–}485.$$

Restricting inverse optimization to $\mathcal{M}$ projects noisy vision gradients onto a low-dimensional, anatomically valid, diffeomorphic, energy-conserving tangent space. Every intermediate iterate and every converged solution is **guaranteed by construction** to be:
1. **Riggable and expression-transportable** via finite pushforward $F(x_i + d_i)$ with certified $\det DF > 0$ and $\le 0.25\text{ mm}$ blink/lip seals;
2. **Free of Janus artifacts, floating geometry, and baked-in lighting** via exact tubular reach bounds ($|h| \le 0.2\,\text{reach}$, $|\nabla h| \le 0.4$, $1 \le |\nabla \Phi| \le \sqrt{1.25}$) and physically passive BRDFs (white furnace $\le 1.0$, zero reciprocity error);
3. **Real-time on Apple M4 Metal (`< 16.67 ms` @ $1024^2$)** with `< 2 KiB` per-asset genomic payloads, zero meshes/textures required for surface transport, and universal transfer from faces to full bodies, trees, spaceships, and armored creatures.

---

## 1. The "Swap Diffusion for GNM + Continuum" Paradigm

### 1.1 Mathematical Diagnosis: Why Standard 3D Diffusion / DreamFusion-SDS Structurally Fails

In Score Distillation Sampling (SDS), a 3D scene parameterized by $\phi \in \mathbb{R}^D$ is rendered through a differentiable renderer $g(\phi, c)$ from camera $c$ and updated via a pretrained 2D text-to-image diffusion model $\hat{\epsilon}_\omega(x_t; y, t)$:
$$\nabla_\phi \mathcal{L}_{\text{SDS}}(\phi) = \mathbb{E}_{t, \epsilon, c}\!\left[ w(t)\,\bigl(\hat{\epsilon}_\omega(\alpha_t g(\phi, c) + \sigma_t \epsilon; y, t) - \epsilon\bigr)\,\frac{\partial g(\phi, c)}{\partial \phi} \right].$$
When $\phi$ is a free-form NeRF, DMTet grid, or 3D Gaussian Splat ($D \sim 10^6\text{–}10^8$), four mathematically structural failures emerge that no amount of prompt engineering fixes:

| Failure Mode | Mathematical Root Cause | Operational Consequence |
|---|---|---|
| **1. Ill-Posed Nullspace & Janus Artifacts** | The Jacobian $J_g = \partial g/\partial \phi$ has a massive nullspace across unseen views, and 2D diffusion score fields $\hat{\epsilon}_\omega$ are view-agnostic (canonical frontal-face mode dominates the prior). Minimizing view-averaged $\mathcal{L}_{\text{SDS}}$ places frontal features on multiple azimuths. | Two-faced / multi-nose skulls, sunken back-of-head cavities, non-manifold floaters. |
| **2. High-CFG Mode-Seeking & Albedo–Light Entanglement** | SDS requires extreme Classifier-Free Guidance ($\omega \in [50, 100]$) so the score variance does not blur geometry into fog. High $\omega$ pushes pixels into the extreme tails of the 2D image density, saturating chroma and baking view-dependent specular/shadow cues directly into diffuse albedo $\rho(x)$ because the 3D generator has no passive BRDF constraint. | "Fried/cartoon" oversaturated skin, painted-on shadows that break the instant a light moves. |
| **3. Kinematic & Topological Amnesia** | Free-form fields carry no canonical material coordinates $x_i \in \Omega_0$, no correspondence to an anatomical skull/eyeball/dental arch, and no diffeomorphic expression map $F(x_i + d_i)$. Even if remeshed post-hoc, eyelid folds and oral cavities fuse into a single topological manifold. | **Cannot blink, smile, or speak** without severe self-intersection; cannot attach rigid eyes/teeth or contact seals. |
| **4. Frame-Budget & Memory Collapse on M4 Metal** | Unstructured volumetric raymarching or millions of unpruned triangles/Gaussians violate memory bandwidth and deterministic pass contracts; there is no analytic mip/bandwidth control (`shape_band_gain`, Clamped Hermite buckling) to prevent subpixel aliasing. | `< 10 FPS`, shimmering micro-detail in motion, impossible to combine with deep-opacity hair (`2.79 ms`) inside a `16.67 ms` 60 FPS frame budget. |

### 1.2 Formal Definition of the Certified Parametric Manifold $G(z)$

We replace $\phi \in \mathbb{R}^{10^7}$ with a structured, physically grounded genome $z = (\beta_{\text{GNM}}, \psi_{\text{GNM}}, \theta_{\text{Shape}}, \theta_{\text{Surface}}, \theta_{\text{Groom}}, z_{\text{Groom}})$ whose forward evaluation is a composition of five certified maps already verified in our Wave A–C codebase:

$$G(z) = \mathcal{R}_{\text{Metal/Diff}} \!\Bigl( \underbrace{\mathcal{G}_{\text{v5}}\!\bigl(\mathcal{S}_{\text{Loop}}(\Pi_{\text{contact}}(X));\, \theta_{\text{Groom}}, z_{\text{Groom}}\bigr)}_{\text{Groom v5 strands on child barycentrics}},\; \underbrace{\Phi_{\text{tube}}\!\bigl(\mathcal{S}_{\text{Loop}}(\Pi_{\text{contact}}(X));\, \theta_{\text{bands}}\bigr)}_{\text{Continuum Shape SDF + Silhouette Shell}},\; \underbrace{f_r\!\bigl(\cdot;\, \theta_{\text{Surface}}, H, K, r_{34}\bigr)}_{\text{Passive Continuum Surface v2}} \Bigr).$$

Each stage enforces hard mathematical invariants **before** any image loss is evaluated:

1. **GNM Canonical Identity & Expression Basis ($\beta_{\text{GNM}}, \psi_{\text{GNM}}$):**
   On the canonical `17,821`-vertex GNM carrier (head + rigid eye/teeth arches), rest and posed material coordinates are
   $$X_0(\beta_{\text{GNM}}) = \bar{X} + B_{\text{id}}\beta_{\text{GNM}}, \qquad d(\psi_{\text{GNM}}) = B_{\text{exp}}\psi_{\text{GNM}},$$
   with $\beta_{\text{GNM}} \in \mathbb{R}^{170}$ (head PCA modes, optionally $+3$ eye offset modes; top $64$ capture macro cranial/facial variance) and $\psi_{\text{GNM}} \in \mathbb{R}^{k_{\text{exp}}}$ drawn from the $383$-mode expression basis (`basis.npz`), with $7$ production reversible rays (smile/Duchenne, blink, $1.25\times$ roar/snarl, and paired combinations). During photo-fitting, $\psi_{\text{GNM}}$ explicitly absorbs reference-photo smiles/squints (eliminating Lane 24's `~10 mm` smile-induced mouth-width contamination) and is zeroed at canonical character export.

2. **Globally Invertible Diffeomorphic Transport & Active-Set Contact Seal ($\theta_{\text{flow}}$):**
   To capture non-Gaussian identity extremes (Idris Elba's lean zygomatic/jawline taper, Chris Hemsworth's elongated brow/mandible, Cave Troll's supraorbital shelf, Mordor Orc's asymmetric snarl) beyond the linear GNM span without creating a single triangle inversion, we apply an exact time-one diffeomorphic map $F_{\theta_{\text{flow}}} : \mathbb{R}^3 \to \mathbb{R}^3$:
   $$F_{\theta_{\text{flow}}}(x) = \bigl(\mathcal{T}_z \circ \mathcal{T}_y \circ \mathcal{T}_x\bigr)(A x + b) + \Delta_{\text{SDF}}^{(1\text{--}2)}(x; \theta_{\text{anat}}),$$
   where:
   - $(A, b) \in \mathbb{R}^{3\times 3} \times \mathbb{R}^3$ is an invertible affine transform constrained by $\det A \ge 0.05$;
   - Each coordinate shear stage $\mathcal{T}_k$ ($k \in \{x, y, z\}$) updates *only* coordinate $k$ as a sum of $12$ Gaussian kernels depending strictly on the *other two* coordinates $r_{\setminus k}$:
     $$u_k \mapsto u_k + \sum_{m=1}^{12} w_{k,m}\exp\!\bigl(-\lambda_{k,m}\|r_{\setminus k} - c_{k,m}\|^2\bigr),$$
     which has exact Jacobian determinant $\det D\mathcal{T}_k \equiv 1$ everywhere on $\mathbb{R}^3$, exact inverse by subtraction in reverse order, and global Lipschitz constant $\le 1 + \sum_m |w_{k,m}|\sqrt{2\lambda_{k,m}/e}$;
   - $\Delta_{\text{SDF}}^{(1\text{--}2)}$ comprises the $26$ structured anatomical Band 1–3 warps (`9` cranial/skeletal, `5` soft-tissue pad/hollow, `12` meso brow/nasal/lip fields from Lane 24), bounded so $1 + \partial h/\partial u \ge m > 0$ globally;
   - Expression transport evaluates the **finite pushforward** $X = F_{\theta_{\text{flow}}}(X_0(\beta) + d(\psi))$ (crushing Troll blink depth split from `24.89 mm → 0.120 mm` and roar lip crossings `63 → 0` across `49.45M` CCD intervals in `0.021 ms` GPU transport), followed by unilateral active-set contact projection $\Pi_{\text{contact}}$ (enforcing all 9 vertex-pair separating inequalities per active triangle pair, $\le 0.25\text{ mm}$ seal distance) and independent rigid Kabsch seating for eyes and dental arches.

3. **Pinned Adaptive Loop Carrier + Certified Tubular Continuum Shape ($\theta_{\text{bands}}$):**
   The posed carrier maps linearly via a fixed sparse Loop stencil matrix $S_{\text{Loop}}$ to `43,580` vertices. Fine Bands 3–4 (forehead rhytids, eyelid sulcus folds, nasolabial creases, muscle-following orc furrows, connected troll fissures) are evaluated as a height graph $h(u, v; \theta_{\text{bands}})$ inside the principal geodesic frame (`ShapeTube` with principal curvatures $\mathbf{k}$, covariant derivatives $d\mathbf{k}$, and certified tubular reach $r_{\text{reach}} > 0$ from `shape_sdf.wgsl`):
   $$\Phi(p, d) = d - g \cdot h(u, v), \qquad g = \text{shape\_gain}(r_{\text{reach}}, B_h, B_\nabla) = \min\!\left(1,\; \frac{0.2\,r_{\text{reach}}}{B_h},\; \frac{0.4}{B_\nabla}\right).$$
   Inside the certified tube $|d| \le 0.2\,r_{\text{reach}}$, this guarantees exact non-inversion and exact Lipschitz step bounds:
   $$1 \;\le\; \|\nabla \Phi\| \;\le\; \sqrt{1 + \left(\frac{0.4}{1 - 0.2}\right)^2} = \sqrt{1.25} \approx 1.118034 \quad\Longrightarrow\quad \text{shape\_step}(\Phi) = \frac{|\Phi|}{1.118035}.$$
   Crucially, `shape_compose` exports exact physical mean curvature $H$, Gaussian curvature $K$, and inward Band 3–4 residual $r_{34}$ evaluated at each prefix's own zero set—feeding directly into Continuum Surface deposit physics—while the GPU Silhouette Shell (`0.031 ms` gather, `0.000328 px` p95) expands each projected facet by the exact displacement bound so macro/meso reliefs appear on the *true silhouette*, not just as bump-mapped shading.

4. **Physically Passive Continuum Surface v2 ($\theta_{\text{Surface}}$):**
   Parameterized by the `40` physical scalars of `recipes.csv` (chromophores: melanin, pheomelanin, hemoglobin, oxygen; RGB scatter; mineral ash; roughness/anisotropy; pore/fold/fissure/slack relief; freckles/grime/chalk/wetness/abrasion/bruise/scar/marbling; conductor/rivets/scoring/oxide/clay) plus `24` regional anatomical modulation deltas (T-zone oil, cheek/brow hemoglobin, beard-shadow melanin, lip/lid roughness) and `3` immutable `228 B` micro-cavity port-exchange records. Per frame, `9×9` Cholesky solves $M = \operatorname{diag}(A/\rho) - Q$, returning $S = T + Z^\top M^{-1} Z$ with mathematically guaranteed:
   - **Symmetry / Reciprocity:** $S = S^\top$ (`0` endpoint-swap error across `68,160` pairs);
   - **Passivity / White-Furnace Bound:** $M \mathbf{1} \ge Z\mathbf{1} \implies S\mathbf{1} \le W$ (max single-channel furnace `0.6928` in A3, `0.7536` in C3, strictly $\le 1.0$);
   - **Anisotropic Micro-Buckling:** Clamped two-node signed Hermite quadrature (`0.00231%` opposed $\pm 75^\circ$ grazing drift, `99.998%` RMSE win over Gaussian slopes), with unresolved sub-pixel slope variance folded into the Continuum roughness fourth-moment budget exactly once.

5. **Dynamic Groom v5 ($\theta_{\text{Groom}}, z_{\text{Groom}}$):**
   Roots attach to pinned adaptive child barycentrics (moving continuously under expression without re-simulation). Tile/strip bitmask binning + deep opacity + prelight + resolve runs in `2.79–3.30 ms` on M4 Metal. Upgrading strand shading from opaque slivers to translucent **Marschner $R / TT / TRT$ fiber scattering** + graded hairline feathering adds only continuous optical/geometric scalars $\theta_{\text{Groom}} \in \mathbb{R}^{28}$ plus discrete style/mask classes $z_{\text{Groom}}$.

#### Canonical Parameter Budget Table (Total Genome $< 2\text{ KiB}$)

| Block | Symbol | Dim | Type | Physical Role & Hard Invariant |
|---|---|---:|---|---|
| GNM Identity PCA | $\beta_{\text{GNM}}$ | `170` (+`3` eye) | Continuous | Skull/face proportions; Mahalanobis prior $\|\beta_{\text{GNM}}\|_{\Sigma^{-1}}^2$ |
| GNM Expression (fit-only) | $\psi_{\text{GNM}}$ | `16`–`32` | Continuous | Absorbs photo smile/squint during fitting; zeroed at neutral export |
| Diffeomorphic + SDF Shape | $\theta_{\text{Shape}}$ | `90` (`12` affine + `36` shear + `26` anat SDF + `16` Band 3–4) | Continuous | Beyond-PCA macro/meso sculpture + rhytids; $\det A \ge 0.05$, $\det D\mathcal{T}_k \equiv 1$, $|h| \le 0.2 r_{\text{reach}}$, $|\nabla h| \le 0.4$ |
| Continuum Surface v2 | $\theta_{\text{Surface}}$ | `64` (`40` global recipe + `24` anatomical zone deltas) | Continuous | Chromophores, cavities, buckling, deposits; passive $S\mathbf{1} \le W$, furnace $\le 1$ |
| Groom v5 (Continuous) | $\theta_{\text{Groom}}$ | `28` | Continuous | Length, density, beard thickness, curl/wave, hairline fade, Marschner $R/TT/TRT$ |
| Groom v5 (Discrete) | $z_{\text{Groom}}$ | `6` categorical | Discrete | Hairline class, parting topology, beard coverage mask, brow arch, curl kernel |
| **Canonical Asset Genome** | **$z$** | **`~360–390` cont. + `6` disc.** | **Hybrid** | **`< 2 KiB` serialized; `0` meshes, `0` textures, `60 FPS` on M4 Metal** |
| *Nuisance (Fit-only)* | $\theta_{\text{nuis}}$ | `31` (`6` pose + `1` scale + `24` 6-lobe SG IBL) | Continuous | Camera/lighting disentanglement during inverse fitting; replaced by scene rig at runtime |

### 1.3 Theorem: Manifold-Pullback Regularization Eliminates Generative Pathologies by Construction

Let $\mathcal{I} \subset \mathbb{R}^{H\times W\times 3}$ be image space, $\mathcal{L}_{\text{vis}}(I)$ any vision/CLIP/diffusion objective, and $g : \mathcal{Z} \to \mathcal{I}$ our certified forward map restricted to the compact admissible set $\mathcal{Z} \subset \mathbb{R}^{d}$ ($d \approx 380$) enforcing $\det DF \ge m > 0$, $|h| \le 0.2\,r_{\text{reach}}$, $|\nabla h| \le 0.4$, and $0 < \rho \le 1$.

**Proposition (Tangent-Bundle Gradient Filtering).** *At any interior point $z \in \mathcal{Z}$, the parameter gradient $\nabla_z \mathcal{L}_{\text{vis}}(g(z)) = J_g(z)^\top \nabla_I \mathcal{L}_{\text{vis}}$ has rank at most $d \ll HW$, projecting the image-space adversarial noise component $\nabla_I^{\perp} \mathcal{L}_{\text{vis}} \in \ker(J_g(z)^\top)$ identically to zero. Furthermore, because the feasible set $\mathcal{Z}$ is invariant under the projected proximal update $z^{(k+1)} = \Pi_{\mathcal{Z}}(z^{(k)} - \eta_k \nabla_z \mathcal{L})$:*
1. *Every iterate has global anatomical correspondence $x_i \in \Omega_0$, excluding Janus duplication since $B_{\text{id}}$ and $F_{\theta_{\text{flow}}}$ preserve the single-face topological atlas of GNM.*
2. *Every iterate is passive ($\int_{\Omega^+} f_r \cos\theta_i\,d\omega_i \le 1$), excluding SDS albedo over-saturation and emissive lighting bake-in.*
3. *Every iterate inherits exact finite expression transport $F_{\theta_{\text{flow}}}(X_0(\beta) + d(\psi))$ and bounded displacement shells, guaranteeing blink/smile animatability and deterministic `< 16.67 ms` M4 Metal execution with zero post-processing or retopology.*

In short: **free-form SDS tries to enforce physics and anatomy via fragile soft penalties; Loft enforces them via the manifold itself.**

---

## 2. Guidance Signal Analysis & Exact Derivation of $\mathcal{L}_{\text{total}}$

### 2.1 Rigorous Three-Way Comparison of Guidance Signals

Why not just optimize $z \in \mathcal{Z}$ with CLIP alone? Or with 2D landmarks alone? Or with a diffusion teacher alone? Each signal has a distinct **observability kernel** (which directions in $T_z\mathcal{M}$ produce non-zero gradient) and a distinct **blind spot (nullspace)**:

| Property / Mode | Signal A: CLIP / SigLIP / DINOv2 | Signal B: Multi-View Diffusion Teacher | Signal C: Differentiable Photometric + Normal + Silhouette |
|---|---|---|---|
| **Primary Observability** | Global & mid-scale identity gestalt, semantic age/ethnicity/species, facial-hair/surface style, cross-illumination correspondence (especially DINOv2 patch tokens + ArcFace for humans). | Plausible 3D geometry in **unobserved views** (3/4, profile, occipital/jaw depth), multi-view silhouette & coarse shading consistency. | **Exact interior 3D shading planes** ($n(u,v)\cdot l$), local surface curvature (brow ridge overhang, malar break, upper-lid sulcus, forehead rhytids), exact pixel-aligned silhouette & calibrated skin reflectance. |
| **Mathematical Nullspace / Failure Mode Alone** | **1. Adversarial Texture Hacking:** Even on $\mathcal{Z}$, CLIP strongly prefers shifting `melanin`/`freckles`/`grime`/`roughness` over moving `β_GNM` jaw width because $\left\|\partial \mathcal{L}_{\text{CLIP}}/\partial \theta_{\text{Surface}}\right\| \gg \left\|\partial \mathcal{L}_{\text{CLIP}}/\partial \theta_{\text{Shape}}\right\|$.<br>**2. Depth/Bas-Relief Flatness:** Trained on 2D captioned photos, CLIP `[CLS]` is largely invariant to moderate depth scaling $(x,y,\lambda z)$ and collapses fine eyelid/nostril relief.<br>**3. Global Crop Blindness:** Single global crop under-weights periocular and lip geometry (`< 8%` of pixels). | **1. Identity Drift:** Generic diffusion priors pull distinctive actors (Elba, Hemsworth) and stylized creatures (Mordor Orc, Cave Troll) toward an average stock face.<br>**2. Raw SDS Saturation & Variance:** High CFG ($\omega \ge 50$) injects high-variance, oversaturated gradients that fight Continuum Surface's passive melanin/hemoglobin curves.<br>**3. Inner-Loop Latency:** Running a UNet/DiT forward-backward pass every optimization step costs `150–400 ms/step`, bottlenecking M4 throughput. | **1. Albedo–Normal–Light Ambiguity (Single View):** Lambertian shading $I \propto \rho\,(n\cdot l)$ has a continuous invariance under simultaneous brightening of $\rho$ and tilting of $n$; unmodeled cast shadows corrupt both.<br>**2. Occlusion Bias:** Beard, eyebrows, and specular catchlights break raw RGB photometric loss if unmasked.<br>**3. No Unseen-View Prior:** Cannot constrain profile jaw projection or ear/cranium depth from a frontal photo alone. |
| **Why Wave A2 Landmarks Alone Failed** | *(Not used in Wave A2)* | *(Not used in Wave A2)* | Lane 24 minimized `22` 2D landmark ratios + `48` outer contour samples (`97.12%` Elba, `96.98%` Hemsworth weighted landmark SSE capture), yet Opus M12.5 still scored Fair `6.4/10` (*"wide, puffy-jawed stranger"*) and noted Elba missed *"forehead lines, heavier lids and angled brows"*. **Exact mathematical cause:** `22` sparse points + outer contour leave the entire **interior normal field $n(u,v)$** (malar plane, submalar hollow, brow slope, upper-lid crease) strictly in the measurement nullspace, while beard silhouette and studio smiles biased the 2D outer contour! |
| **Role in Our Unified Architecture** | **Multi-Crop Semantic & Identity Anchor:** DINOv2 dense patch cosine + SigLIP/CLIP multi-crop + ArcFace (human-only toggle) breaks texture/style/likeness ambiguity across scales without needing pixel-exact alignment. | **Offline Distilled Multi-View Teacher Bank (NOT raw inner-loop SDS!):** Run *once* upfront (or once per outer round) to synthesize consistent $0^\circ, \pm 30^\circ, \pm 60^\circ$ views + dense predicted normals $N_{\text{pred}}^{(v)}$ via ControlNet/Zero123++/Lotus/DSINE. Zero inner-loop UNet cost, zero CFG oversaturation! | **Primary High-Precision Geometric & Optical Driver:** Pixel-level relit photometric shading (masked for skin vs. groom) + dense normal supervision $N_{\text{pred}}^{(v)}$ + signed-distance silhouette loss directly kills the interior-plane nullspace and calibrates true passive Continuum albedo. |

### 2.2 Exact Derivation of the Multi-Signal Guided Objective $\mathcal{L}_{\text{total}}$

Let $v \in \mathcal{V} = \{0\}$ (calibrated reference view) $\cup\, \mathcal{V}_{\text{syn}}$ (distilled multi-view teacher views at $\pm 30^\circ, \pm 60^\circ$ yaw with confidence weights $\omega_v \in (0, 1]$, $\omega_0 = 1$). Let $M_{\text{skin}}^{(v)}, M_{\text{hair}}^{(v)}, M_{\text{beard}}^{(v)}, M_{\text{eye}}^{(v)}, M_{\text{shadow}}^{(v)} \in [0,1]^{H\times W}$ be soft semantic and cast-shadow validity masks extracted once in Stage 0, and let $\hat{I}^{(v)}(z, \theta_{\text{nuis}}), \hat{N}^{(v)}(z), \hat{S}_{\text{skin}}^{(v)}(z), \hat{S}_{\text{full}}^{(v)}(z)$ denote the rendered linear HDR image, camera-space normal map, bare-skin occupancy, and skin+groom occupancy.

We minimize the **five-term composite objective**:
$$\mathcal{L}_{\text{total}}(z, \theta_{\text{nuis}}) = \lambda_{\text{photo}}\,\mathcal{L}_{\text{shading\_relit}} + \lambda_{\text{sil}}\,\mathcal{L}_{\text{silhouette\_SDF}} + \lambda_{\text{feat}}\,\mathcal{L}_{\text{CLIP\_DINO\_multi\_crop}} + \lambda_{\text{norm}}\,\mathcal{L}_{\text{predicted\_normals}} + \lambda_{\text{reg}}\,\mathcal{R}_{\text{reach\_PCA\_prior}}.$$

#### Term 1: Relighting-Invariant Masked Photometric & Shading Loss ($\mathcal{L}_{\text{shading\_relit}}$)
Raw sRGB L2 loss fails catastrophically under shadow crush or mismatched studio lighting (the exact M12 hazy $\leftrightarrow$ M12.5 crushed oscillation). We compute losses in **perceptually compressed linear radiance** $\tau(I) = \log(1 + \gamma I)/\log(1+\gamma)$ ($\gamma = 10$, matching display shoulder sensitivity without blowing up dark shadows) and explicitly separate **valid unoccluded skin**, **chromaticity (albedo ratio)**, and **spatial shading gradients (illumination-normalized irradiance)**:
$$\mathcal{L}_{\text{shading\_relit}} = \sum_{v \in \mathcal{V}} \omega_v \left[ \frac{1}{|W_v|} \sum_{p} W_v(p)\,\rho_\delta\!\bigl(\tau(\hat{I}^{(v)}(p)) - \tau(I_{\text{ref}}^{(v)}(p))\bigr) + \alpha_{\text{grad}} \frac{1}{|W_v|} \sum_{p} W_v(p)\,\bigl\|\nabla \log(\hat{Y}^{(v)}(p) + \epsilon) - \nabla \log(Y_{\text{ref}}^{(v)}(p) + \epsilon)\bigr\|_1 + \alpha_{\text{chroma}} \frac{1}{|W_v|} \sum_{p} W_v(p)\,\bigl\|\hat{c}^{(v)}(p) - c_{\text{ref}}^{(v)}(p)\bigr\|_2^2 \right],$$
where:
- $\rho_\delta(e) = \sqrt{e^2 + \delta^2} - \delta$ is the Charbonnier robust loss ($\delta = 0.01$);
- $W_v(p) = M_{\text{skin}}^{(v)}(p)\cdot(1 - M_{\text{beard}}^{(v)}(p))\cdot(1 - M_{\text{shadow}}^{(v)}(p))$ excludes beard-occluded skin and hard cast-shadow holes during Stage 1–3 skin fitting (and switches to $M_{\text{skin}} \cup M_{\text{hair}} \cup M_{\text{beard}}$ in Stage 4–5 once Groom v5 is active!);
- $\nabla \log(Y + \epsilon)$ cancels global exposure and low-frequency bounce bias, isolating **local shading curvature** (malar falloff, nasolabial trough, lid crease);
- $c = I / (I_R + I_G + I_B + \epsilon)$ isolates normalized chromophore chromaticity (melanin / pheomelanin / hemoglobin / Uruk crimson vs. salmon shift, directly preventing the M12.5 Uruk salmon regression!).
- **M12.5 Shadow-Floor & Dynamic-Range Hinge (embedded in $\mathcal{L}_{\text{shading\_relit}}$):** To prevent the exact M12.5 overcorrection (`14.6%` of Elba's face at luma $\le 8$), we add a smooth differentiable quantile hinge on display sRGB luma $\hat{Y}_{\text{sRGB}} \in [0, 255]$ over the face mask $M_{\text{face}}$:
  $$\mathcal{L}_{\text{shadow\_gate}} = \beta_{\text{crush}}\,\max\!\Bigl(0,\; \frac{1}{|M_{\text{face}}|}\sum_{p \in M_{\text{face}}} \sigma\!\bigl(\tfrac{8.5 - \hat{Y}_{\text{sRGB}}(p)}{1.5}\bigr) - \tau_{\text{crush}}\Bigr)^2 + \beta_{p_1}\!\Bigl(\max(0, 3 - \hat{p}_1)^2 + \max(0, \hat{p}_1 - 20)^2\Bigr),$$
  with $\tau_{\text{crush}} = 0.02$ for humans/orcs (`0.10` for Cave Troll).

#### Term 2: Dual-Layer Signed-Distance Silhouette Loss ($\mathcal{L}_{\text{silhouette\_SDF}}$)
Standard IoU / BCE silhouette losses have zero gradient when rendered and target boundaries are $> 2\text{ px}$ apart and cannot distinguish **jaw bone** from **beard hull**. We compute the exact 2D signed distance transform $D_{\text{ref}}^{(v)}(p)$ of the reference boundary (negative inside, positive outside) and supervise **both** the bare-skin contour (on non-bearded segments) and the full skin+groom contour:
$$\mathcal{L}_{\text{silhouette\_SDF}} = \sum_{v \in \mathcal{V}} \omega_v \left[ \underbrace{\frac{1}{|\Omega|} \sum_{p} \bigl(1 - M_{\text{beard\_ext}}^{(v)}(p)\bigr)\, \bigl(\hat{S}_{\text{skin}}^{(v)}(p) - S_{\text{ref,skin}}^{(v)}(p)\bigr)^2 \bigl(1 + \gamma_{\text{sdf}} |D_{\text{ref,skin}}^{(v)}(p)|\bigr)}_{\text{Bare-skin contour (cranium, cheeks, neck, clean jaw)}} + \underbrace{\frac{1}{|\Omega|} \sum_{p} \bigl(\hat{S}_{\text{full}}^{(v)}(p) - S_{\text{ref,full}}^{(v)}(p)\bigr)^2 \bigl(1 + \gamma_{\text{sdf}} |D_{\text{ref,full}}^{(v)}(p)|\bigr)}_{\text{Coupled skin + hair/beard silhouette}} \right] + \lambda_{\text{lmk}} \mathcal{L}_{\text{lmk\_anchor}},$$
where $\mathcal{L}_{\text{lmk\_anchor}}$ retains Lane 24's IPD-normalized pupil/canthus/nose-base anchors (low weight, strictly preventing global drift) and $\hat{S}_{\text{skin}}^{(v)}$ includes the differentiable Silhouette Shell expansion so Band 1–3 macro/meso displacements directly receive silhouette gradients.

#### Term 3: Hierarchical Multi-Crop CLIP / SigLIP + DINOv2 Patch Feature Loss ($\mathcal{L}_{\text{CLIP\_DINO\_multi\_crop}}$)
To eliminate single-crop blindness and adversarial texture hacking, we sample a deterministic **5-region anatomical crop pyramid** $\mathcal{C} = \{\text{full portrait}, \text{periocular+brow}, \text{nose+malar}, \text{mouth+jaw}, \text{1:1 macro skin/eye patch}\}$ (rendered via differentiable ROI-align / native high-res crop from $\hat{I}^{(v)}$):
$$\mathcal{L}_{\text{CLIP\_DINO\_multi\_crop}} = \sum_{v \in \mathcal{V}} \omega_v \sum_{c \in \mathcal{C}} \alpha_c \left[ w_{\text{DINO}}\,\mathcal{L}_{\text{DINO-patch}}\!\bigl(\hat{I}^{(v)}_c, I_{\text{ref},c}^{(v)}\bigr) + w_{\text{SigLIP}}\!\Bigl(1 - \cos\!\bigl(\phi_{\text{SigLIP}}(\hat{I}^{(v)}_c),\, \phi_{\text{SigLIP}}(I_{\text{ref},c}^{(v)})\bigr)\Bigr) + w_{\text{text}}\!\Bigl(1 - \cos\!\bigl(\phi_{\text{SigLIP}}(\hat{I}^{(v)}_c),\, \psi_{\text{text}}(y_c)\bigr)\Bigr) \right] + w_{\text{id}}\,\mathbb{1}_{\text{human}}\!\Bigl(1 - \cos\!\bigl(\phi_{\text{ArcFace}}(\hat{I}^{(0)}),\, \phi_{\text{ArcFace}}(I_{\text{ref}}^{(0)})\bigr)\Bigr),$$
where the **DINOv2 spatially aligned patch loss**
$$\mathcal{L}_{\text{DINO-patch}}(\hat{I}_c, I_c) = \frac{1}{|\mathcal{P}_c|} \sum_{i \in \mathcal{P}_c} \bigl(1 - \cos(F_{\text{DINO}}^{(i)}(\hat{I}_c),\, F_{\text{DINO}}^{(i)}(I_c))\bigr)$$
is crucial: unlike CLIP `[CLS]` which pools away spatial layout, DINOv2 ViT-L/14 dense patch tokens encode **part-level 3D geometry, fold sharpness, and material class** with strong invariance to studio lighting! Note also that $w_{\text{text}}$ enables **pure text-to-Continuum** or **hybrid image+text editing** (e.g., *"deep muscle-following folds, irregular flaking chalk"* when no exact photo exists).

#### Term 4: Dense Predicted Surface Normal & Curvature-Gradient Loss ($\mathcal{L}_{\text{predicted\_normals}}$)
This is the missing link that closes Wave A2's interior-plane nullspace. From each view $v \in \mathcal{V}$, an offline monocular normal predictor (DSINE / Lotus / StableNormal) produces a camera-space unit normal map $N_{\text{pred}}^{(v)}$ with per-pixel epistemic uncertainty $\sigma_N^{(v)}(p)$ (estimated via horizontal-flip consistency + multi-seed ensemble variance). We supervise both **first-order orientation** and **second-order normal gradients** (which directly capture crease sharpness—eyelid folds, brow shelf, forehead lines, nasolabial trough—even if the normal predictor has a slight low-frequency global tilt bias!):
$$\mathcal{L}_{\text{predicted\_normals}} = \sum_{v \in \mathcal{V}} \omega_v \frac{1}{|M_{\text{skin}}^{(v)}|} \sum_{p \in M_{\text{skin}}^{(v)}} \frac{1 - M_{\text{beard}}^{(v)}(p)}{(\sigma_N^{(v)}(p))^2 + \epsilon_\sigma} \left[ \bigl(1 - \hat{N}^{(v)}(p) \cdot N_{\text{pred}}^{(v)}(p)\bigr) + \alpha_{\nabla N}\,\bigl\|\nabla \hat{N}^{(v)}(p) - \nabla N_{\text{pred}}^{(v)}(p)\bigr\|_1 \right].$$
Notice the physical synergy: $\hat{N}^{(v)}$ is the **true analytical Continuum Shape normal** returned by `shape_material(graph)` (combining GNM PCA + diffeomorphic shears + Band 1–4 `ShapeJet` derivatives $\nabla h$), so $\mathcal{L}_{\text{predicted\_normals}}$ backpropagates *directly* into $\beta_{\text{GNM}}$, $F_{\theta_{\text{flow}}}$, and Band 3–4 micro-sculpture without touching albedo!

#### Term 5: Certified Geometry, Reach, Passivity & PCA Prior ($\mathcal{R}_{\text{reach\_PCA\_prior}}$)
$$\mathcal{R}_{\text{reach\_PCA\_prior}} = \underbrace{\frac{1}{2}\beta_{\text{GNM}}^\top \Sigma_{\text{GNM}}^{-1} \beta_{\text{GNM}} + \gamma_\psi \|\psi_{\text{GNM}}\|_2^2}_{\text{Anatomical PCA & expression shrinkage}} + \underbrace{\gamma_{\text{flow}}\!\Bigl(\|A - I\|_F^2 + \sum_{k,m} w_{k,m}^2\Bigr) + \gamma_{\text{det}}\,\phi_{\log}\!\bigl(\det A - 0.05\bigr)}_{\text{Diffeomorphic flow regularity}} + \underbrace{\gamma_{\text{reach}}\!\Bigl(\max(0, B_h - 0.19\,r_{\text{reach}})^2 + \max(0, B_\nabla - 0.38)^2\Bigr)}_{\text{Soft interior margin inside hard } \text{shape\_gain} \text{ certificate}} + \underbrace{\gamma_{\text{sym}}\|\theta_{\text{Shape}}^{\text{asym}}\|_2^2 + \gamma_{\text{surf}} \mathcal{R}_{\text{phys}}(\theta_{\text{Surface}})}_{\text{Bilateral regularity & optical bounds}},$$
where $\phi_{\log}(u) = -\log(\max(u, \varepsilon))$ keeps the affine determinant strictly away from the $0.05$ rejection wall, the reach margin penalty keeps the optimizer in the smooth interior of `shape_gain` (preventing saturated clipping gradients while the hard `shape_gain` clamp remains active as a safety floor), and $\mathcal{R}_{\text{phys}}(\theta_{\text{Surface}})$ keeps melanin/hemoglobin/scatter/roughness within measured biological/material manifolds (with zero hardcoding of species tokens!).

### 2.3 Hybrid Continuous + Discrete Optimization Architecture (PyTorch/MLX Surrogate + Live Metal Polish)

A central engineering question is: **how do we backpropagate exact gradients through Loft's WGSL pipeline without adding `1 LOC` to `crates/`?**

We use a **Two-Tier Differentiable Surrogate + Live Metal Verification Loop** (`tools/` or campaign Python/MLX scripts, `0 LOC` in `crates/`):

1. **Tier 1 — Exact Mathematical Differentiable Surrogate $\tilde{G}_{\text{diff}}$ (PyTorch / MLX on Apple M4 MPS/MLX):**
   Every continuous component of our WGSL stack is small, algebraic, and natively differentiable:
   - **GNM + Diffeomorphic Shear Flow + Pinned Loop Subdiv:** Pure tensor ops! $X_0 = \bar{X} + B_{\text{id}}\beta$, exact 3-stage Gaussian shear flow $\mathcal{T}_z \circ \mathcal{T}_y \circ \mathcal{T}_x$, and fixed sparse CSR matrix multiply $V_{\text{sub}} = S_{\text{Loop}} X$ (`43,580` verts takes `< 0.8 ms` on M4).
   - **Continuum Shape SDF (`shape_sdf.wgsl`):** Exact port of `shape_min`, `shape_blend`, `shape_wave`, `shape_gain`, and analytic normal/curvature pushforward `ShapeSurface`—all $C^1$ piecewise polynomial/rational ops with exact autograd!
   - **Continuum Surface v2 (`surface_v2.wgsl`):**
     - *Micro-cavity `9×9` Cholesky recolor:* Differentiable *implicitly* via exact linear-system adjoint! For $M(\rho) U = Z$ with $M = \operatorname{diag}(A/\rho) - Q$ and $S = T + Z^\top U$, the exact gradient w.r.t. wall reflectance $\rho$ requires **zero unrolling through Cholesky**:
       $$\frac{\partial \mathcal{L}}{\partial \rho_i} = -\frac{A_i}{\rho_i^2} \left(U \frac{\partial \mathcal{L}}{\partial S} U^\top\right)_{ii} \quad\text{(exact, } O(9^2) \text{ per recipe!)}.$$
     - *Clamped Two-Node Hermite Buckling:* Smooth analytic rational/harmonic formula, directly differentiable in MLX/PyTorch.
     - *6-Lobe SG HDR IBL (`hdr_ibl_6lobe.wgsl`):* Closed-form spherical Gaussian inner product + fourth-root narrow-specular interpolation, natively differentiable.
   - **Differentiable Rasterizer + Silhouette Shell:** Soft-edge antialiasing rasterizer (`nvdiffrast` / analytic barycentric soft-rasterizer in MLX) with explicit silhouette-boundary vertex-displacement gradient (`dr.antialias`), giving clean $\partial \hat{S}/\partial X$ and $\partial \hat{N}/\partial X$.
   - **Parity Contract:** Before accepting any surrogate gradient step schedule, we verify $\text{PSNR}(\tilde{G}_{\text{diff}}(z), G_{\text{Metal}}(z)) \ge 33.0\text{ dB}$ on linear radiance (matching Wave C3's proven `33.3 dB` CPU–Metal parity).

2. **Tier 2 — Discrete & Stochastic Groom v5 Optimization (`z_Groom`, $\theta_{\text{Groom}}$) + Live Metal Residual Polish:**
   Groom v5 involves discrete strand topology (hairline mask class, beard mask, clump/parting graph) and bitmask-binned deep opacity with hundreds of thousands of thin segments—noisy to differentiate through exact rasterization, yet tiny in parameter dimension (`6` discrete + `28` continuous) and **blazing fast on M4 Metal** (`~16 ms` per full $1024^2$ render, `< 4 ms` at $512^2$!).
   - **Discrete Structure Selection ($z_{\text{Groom}}$):** Maintain a library of $K = 24\text{–}32$ parametric groom archetypes (hairline fade patterns, beard coverage masks, brow arch templates, curl/wave kernels). Run a single **1-second Metal batch sweep** (`32 × 4 ms` at $512^2$ + DINOv2/SigLIP hair-crop scoring) to select top-$B$ ($B = 3$) discrete templates via **Successive Halving**.
   - **Continuous Groom Geometry & Marschner Fiber Optics ($\theta_{\text{Groom}} \in \mathbb{R}^{28}$):**
     - *Coarse pass:* Differentiable translucent elliptical-tube splat surrogate drives continuous beard thickness shell $t_{\text{beard}}$, brow height/slope, and Marschner $R/TT/TRT$ melanin/roughness jointly with skin shape (so $\partial \mathcal{L}/\partial \theta_{\text{Shape}}$ sees beard occlusion!).
     - *Fine pass (Zero-Order Live Metal Polish):* Run **Separable CMA-ES (Sep-CMA-ES)** directly on live M4 Metal renders (`popsize = 16`, `25` generations = `400` renders at $512^2$ $\approx 6\text{ s}$ wall-clock!) optimizing $\theta_{\text{Groom}}$ + the `6`-lobe shadow fill/penumbra parameters against exact deep-opacity hair self-shadowing and hairline translucency. This completely eliminates any surrogate-to-Metal gap!

---

## 3. Co-Optimizing GNM Shape + Continuum Surface + Groom Jointly

### 3.1 Mathematical Proof of the Separability Gap

Suppose we partition the character genome into three physical blocks: Shape $s = (\beta_{\text{GNM}}, \theta_{\text{Shape}})$, Surface $m = \theta_{\text{Surface}}$, and Groom $g = \theta_{\text{Groom}}$. Let $z^* = (s^*, m^*, g^*)$ be the true joint minimizer of $\mathcal{L}_{\text{total}}$, and consider the local Gauss–Newton Hessian at $z^*$:
$$H = \begin{pmatrix} H_{ss} & H_{sm} & H_{sg} \\ H_{ms} & H_{mm} & H_{mg} \\ H_{gs} & H_{gm} & H_{gg} \end{pmatrix}, \qquad H_{ab} = J_a^\top W J_b + \delta_{ab} R_a.$$

If an engineering pipeline solves **sequentially**—first fitting shape $s$ while holding surface and groom fixed at nominal defaults $(m_0, g_0) = (m^* + \Delta m, g^* + \Delta g)$—the first-order optimality condition $\nabla_s \mathcal{L}(s_{\text{seq}}, m_0, g_0) = 0$ yields an **irreducible shape bias**:
$$s_{\text{seq}} - s^* \;=\; -H_{ss}^{-1}\!\bigl( H_{sm}\,\Delta m \;+\; H_{sg}\,\Delta g \bigr) \;+\; O(\|\Delta\|^2).$$
Subsequent passes optimizing $m$ and $g$ with $s_{\text{seq}}$ frozen then **lock in compensating errors**:
$$m_{\text{seq}} - m^* = -H_{mm}^{-1} H_{ms}(s_{\text{seq}} - s^*), \qquad g_{\text{seq}} - g^* = -H_{gg}^{-1} H_{gs}(s_{\text{seq}} - s^*).$$

Why are the off-diagonal cross-blocks $H_{sm}$ and $H_{sg}$ strictly $O(1)$ (not small perturbations) in our exact portraits and creatures? Four concrete physical mechanisms:

1. **Groom–Jaw & Brow Silhouette Coupling ($H_{sg} = O(1)$):**
   In any bearded reference (Chris Hemsworth / Fair Hero, Idris Elba), the observed outer mandibular contour in image space is the Minkowski sum of the skin surface and the beard strand envelope:
   $$C_{\text{obs}}(y) \;=\; x_{\text{jaw}}(y;\, s) \;+\; t_{\text{beard}}(y;\, g)\cdot \mathbf{n}_{\text{jaw}}(y) \cdot \hat{e}_x.$$
   A sequential shape fitter with $t_{\text{beard}} = 0$ sees the outer edge of a `4–7 mm` beard as bare mandible and expands $\beta_{\text{GNM}}$ / $\theta_{\text{Shape}}$ laterally by $+4\text{ to }+7\text{ mm}$ per side (`+8 to +14 mm` total width!). **This is a direct mathematical explanation of Opus M12.5's verdict that Fair Hero is still a *"wide, puffy-jawed stranger"* despite `96.98%` landmark capture!** The exact same coupling holds at the eyebrow: a dense lower-edged brow shifts apparent supraorbital height by `2–4 mm`.

2. **Shape–Specular & Melanin Perceived Thinness Coupling ($H_{sm} = O(1)$):**
   The perceived sharpness of a cheekbone and submalar hollow is determined by the spatial derivative of radiance across the malar ridge:
   $$\frac{\partial I}{\partial u} = \underbrace{\rho(m)\, \frac{\partial (n(s)\cdot l)}{\partial u} + \frac{\partial f_{\text{spec}}(n(s), h; \alpha(m))}{\partial u}}_{\text{Geometric curvature term}} + \underbrace{(n(s)\cdot l)\,\frac{\partial \rho(m)}{\partial u}}_{\text{Chromophore / shadow-tint term}}.$$
   Because $\partial f_{\text{spec}}/\partial u \propto \kappa_{\text{malar}}(s) / \alpha(m)^2$, a **flatter zygoma** (smaller $\kappa_{\text{malar}}$) paired with **lower roughness $\alpha$** or **darker submalar melanin/grime** produces a nearly identical frontal-view intensity gradient! Under sequential fitting, an overly glossy or over-shadowed initial surface tricks the shape fitter into leaving the cheek puffy; only **joint optimization under multi-view normals + relit shading** makes $H$ well-conditioned across $(s, m)$.

3. **Explicit Curvature–Deposit Chain Rule in Continuum v2 ($H_{sm}^{\text{phys}} \neq 0$):**
   In Loft's `shape_sdf.wgsl` $\to$ `surface_v2.wgsl` pipeline, surface deposits (flaking Uruk chalk, Troll crevice wetness/grime, Orc furrow ash, worn lip/ridge polish) are **explicit analytical functions** of shape mean curvature $H(s)$, Gaussian curvature $K(s)$, and Band 3–4 inward residual $r_{34}(s)$:
   $$I(s, m) = f_r\!\bigl(n(s),\, m,\, \underbrace{D(H(s), K(s), r_{34}(s);\, m)}_{\text{Exposure-driven deposits}}\bigr).$$
   Differentiating w.r.t. shape $s$ produces a **direct cross-gradient**:
   $$\frac{d\mathcal{L}}{ds} = \frac{\partial \mathcal{L}}{\partial I} \left[ \frac{\partial f_r}{\partial n}\frac{\partial n}{\partial s} + \underbrace{\frac{\partial f_r}{\partial D}\!\left(\frac{\partial D}{\partial H}\frac{\partial H}{\partial s} + \frac{\partial D}{\partial K}\frac{\partial K}{\partial s} + \frac{\partial D}{\partial r_{34}}\frac{\partial r_{34}}{\partial s}\right)}_{\text{Zeroed out in sequential optimization!}} \right].$$
   For the Uruk-hai (chalk flaking on convex ridges and breaking out of pores/creases) and Cave Troll (connected fissure networks catching wet dark grime), optimizing Band 3–4 shape *with* this curvature–deposit gradient lets the optimizer sculpt ridges/fissures *specifically* where the reference chalk fractures or wet crevices sit—eliminating the "blocky straight-edge chalk" and "disconnected bird-track Y-cracks" flagged in M12.5!

4. **Lighting–Penumbra–Albedo Coupling ($H_{m,\text{light}} = O(1)$):**
   As M12.5 proved empirically, changing key penumbra and bounce fill immediately swung Elba's shadow crush from `0% → 14.6%` and Uruk's median skin luma from `72 → 114` (turning crimson-brown hide into salmon). Jointly optimizing the 6-lobe SG HDR IBL + bounce fill with $\theta_{\text{Surface}}$ under $\mathcal{L}_{\text{shadow\_gate}}$ prevents lighting errors from corrupting physical melanin/hemoglobin estimates.

### 3.2 Exact 5-Stage Coarse-to-Fine Alternating & Joint Optimization Schedule

To obtain the global convergence stability of coarse-to-fine block updates **without** paying the separability gap, we use a **5-stage progressive unfreezing schedule** ending in a **fully coupled joint pass** (total wall-clock: **~2.3 minutes per character on Apple M4**):

| Stage | Active Variables | Frozen Variables | Dominant Loss Terms | Optimizer & Budget (M4) | Hard Exit Gate |
|---|---|---|---|---|---|
| **0. Pre-Pass** | Reference decomposition & teacher bank | All $z$ | Offline segmentation ($M_{\text{skin}}, M_{\text{hair}}, M_{\text{beard}}, M_{\text{eye}}$), DSINE/Lotus normal map $N_{\text{pred}}^{(0)}$, 4–6 view teacher synthesis ($\pm 30^\circ, \pm 60^\circ$) + normals $N_{\text{pred}}^{(v)}$, initial 6-lobe SG light fit | `1×` inference (`~10 s`) | Normal flip-consistency $\sigma_N < 12^\circ$ on $M_{\text{skin}}$; IPD ruler locked |
| **1. Coarse GNM + Expr Disentangle** | $\beta_{\text{GNM}}^{(1:64)}$, $\psi_{\text{GNM}}$, $\theta_{\text{Cam}}$, coarse $\theta_{\text{Light}}$ | $\theta_{\text{Shape}}, \theta_{\text{Surface}}, \theta_{\text{Groom}}$ | $\mathcal{L}_{\text{sil}}$ (bare-skin mask $1-M_{\text{beard}}$) + $\mathcal{L}_{\text{lmk}}$ + coarse $\mathcal{L}_{\text{norm}}$ + strong $\mathcal{R}_{\text{PCA}}$ | AdamW, `120` steps (`~15 s`) | IPD-normalized landmark RMS $\le 2.5\text{ mm}$; smile/squint cleanly separated into $\psi_{\text{GNM}}$ |
| **2. Macro/Meso Diffeomorphic Shape + Groom Hull** | Full $\beta_{\text{GNM}}^{(1:170)}$, $\theta_{\text{Shape}}^{\text{Band 1–2}}$ (`12` affine + `36` shear + `26` anat SDF), coarse beard/brow thickness shell $t_{\text{Groom}}$ | Band 3–4, $\theta_{\text{Surface}}$ (held at clay/neutral diffuse) | $\mathcal{L}_{\text{norm}}$ (multi-view!) + $\mathcal{L}_{\text{sil}}$ (both bare-skin AND coupled skin+groom hull) + $\mathcal{L}_{\text{DINO-patch}}$ + $\mathcal{R}_{\text{reach/det}}$ | AdamW + L-BFGS warm finish, `180` steps (`~25 s`) | Normal MAE $\le 9.5^\circ$ on $M_{\text{skin}}$; $\det A \ge 0.05$; zero triangle inversions |
| **3. Continuum Surface + Relighting** | $\theta_{\text{Surface}}$ (`40` global + `24` regional deltas), $\theta_{\text{Light}}$ (`6`-lobe SG + sky/shirt bounce) | $\beta_{\text{GNM}}, \theta_{\text{Shape}}, \theta_{\text{Groom}}$ | $\mathcal{L}_{\text{shading\_relit}}$ (chromaticity + $\nabla \log Y$ + $\mathcal{L}_{\text{shadow\_gate}}$) + $\mathcal{L}_{\text{CLIP/SigLIP/DINO}}$ (skin/eye crops) | AdamW w/ implicit Cholesky adjoint, `150` steps (`~25 s`) | Face crushed pixels ($\le 8$ luma) $\le 2.0\%$; $p_1 \in [3, 20]$; white furnace $\le 0.90$; Uruk/skin median within $\pm 5$ luma of ref |
| **4. Groom v5 Topology + Marschner Fiber Fit** | Discrete $z_{\text{Groom}}$, continuous $\theta_{\text{Groom}}$ (`28` dims: length, density, curl, hairline feather, Marschner $R/TT/TRT$) | $\beta_{\text{GNM}}, \theta_{\text{Shape}}, \theta_{\text{Surface}}$ | $\mathcal{L}_{\text{sil}}$ ($M_{\text{hair}} \cup M_{\text{beard}}$) + $\mathcal{L}_{\text{DINO/SigLIP}}$ (hair/brow/beard crops) + shading match | Top-32 Metal beam search (`1 s`) + Sep-CMA-ES (`25` gen on live Metal, `~25 s`) | Hairline transition width $\ge 3\text{ mm}$; zero "glued-on" step discontinuity; hair-crop DINOv2 sim $\ge 0.78$ |
| **5. Joint Coupled End-to-End + Band 3–4 Micro-Sculpture** | **ALL continuous blocks simultaneously:** $\beta_{\text{GNM}}, \theta_{\text{Shape}}^{\text{Band 1–4}}, \theta_{\text{Surface}}, \theta_{\text{Groom}}^{\text{cont}}, \theta_{\text{Light}}$ | Discrete $z_{\text{Groom}}$ | **Full $\mathcal{L}_{\text{total}}$** with **curvature–deposit chain rule active** + Band 3–4 micro-normal gradients ($\nabla \hat{N}$) + 1:1 macro crop loss + `shape_gain(reach)` barrier | Block-preconditioned AdamW (`120` steps surrogate, `~25 s`) + `2`-step live Metal residual polish (`~10 s`) | `PSNR(Surr, Metal) ≥ 33 dB`; $\det DF > 0$; $\le 0.25\text{ mm}$ blink/lip seal (`0` CCD crossings); uncontended M4 Metal $\le 16.67\text{ ms}$ |

```python
# Pseudocode: Stage 5 Coupled Joint Step (highlighting zero-separability-gap gradient flow)
for step in range(N_joint):
    # 1. Certified forward geometry (GNM + diffeomorphic shears + pinned Loop + Band 1-4 ShapeTube)
    X_rest = gnm_rest(beta_gnm)
    X_posed = apply_diffeo_flow(X_rest + gnm_expr(psi_gnm), theta_flow)   # det DF > 0 guaranteed
    V_sub, tube = pinned_loop_and_tube(contact_seal(X_posed))             # 43,580 verts, certified reach
    graph = shape_compose(tube, eval_bands_1_to_4(V_sub, theta_bands))    # hard shape_gain(reach) clamp

    # 2. Curvature-coupled passive Continuum Surface (implicit 9x9 Cholesky adjoint)
    S_port = recolor_micro_cavities(theta_surface.lining, cavity_228B_bank)  # exact S = S^T, S1 <= W
    site = shape_material_with_deposits(graph, theta_surface, S_port)        # H, K, r_34 -> deposits!

    # 3. Coupled multi-view render (skin + Silhouette Shell + differentiable groom envelope)
    I_hat, N_hat, S_skin, S_full = render_surrogate_multiview(V_sub, graph, site, theta_groom, theta_light)

    # 4. Composite multi-signal objective (gradients flow across ALL off-diagonal H_sm, H_sg blocks!)
    loss = (lam_photo * L_shading_relit(I_hat, I_ref, masks, shadow_gate=True)
          + lam_sil   * L_silhouette_SDF(S_skin, S_full, D_ref, masks)
          + lam_feat  * L_CLIP_DINO_multicrop(I_hat, I_ref, text_prompts)
          + lam_norm  * L_predicted_normals(N_hat, N_pred, sigma_N, masks)
          + lam_reg   * R_reach_PCA_prior(beta_gnm, psi_gnm, theta_flow, graph, theta_surface))
    loss.backward()
    step_block_preconditioned_adamw(params, lr_per_block)
    project_hard_certificates(params)  # det A >= 0.05, passive reflectance bounds, reach envelope
```

---

## 4. Beyond Faces: Generalizing to a Universal Procedural Continuum World Engine (`0 LOC` in `crates/`)

Wave C3 already proved that **one single domain-agnostic WGSL module (`surface_v2.wgsl`) + one `6 KiB` numeric table** renders Tree Bark (`7.8`), Basalt Rock, Spaceship Titanium/Ceramic Bulkheads, White Rhino Hide (`7.8`), Uruk-hai Hide (`7.5`), and Human Skin live on M4 Metal in `8.30 ms` min / `9.85 ms` p50 with **zero species or domain tokens**.

By lifting the same abstraction to the **carrier + guidance** level, Loft becomes a **Universal CLIP/VLM/Diffusion-Guided Procedural Continuum Engine** with strictly `0 LOC` added to `crates/`.

### 4.1 The Universal Carrier–Continuum–Guidance Factorization

Every 3D asset in any domain implements one narrow geometric interface—`Carrier(θ_Carrier) → (Footpoint p, Principal Frame, Curvatures k/dk, Certified Reach r_reach, Rest/Strain Covectors)`—which plugs verbatim into `stdlib/continuum/shape_sdf.wgsl`, `stdlib/continuum/surface_v2.wgsl`, `stdlib/continuum/silhouette_shell.wgsl`, `stdlib/groom/groom_v5.wgsl`, and the exact same multi-signal optimizer $\mathcal{L}_{\text{total}}$:

```mermaid
flowchart LR
    subgraph Input["Reference / Concept / Prompt"]
        R1["Photo / Concept Art / Text"] --> T0["Stage 0: Masks + Multi-View Teacher + Dense Normals + DINO/SigLIP"]
    end

    subgraph Carrier["Swappable Parametric Carrier (stdlib/ or experimental_lib/)"]
        C1["GNM Head (beta, psi)"]
        C2["GNM / MHR Body (pose, beta_body)"]
        C3["Tree Spline Graph (L-system)"]
        C4["Spaceship Hull CSG / Panels"]
        C5["Quadruped / Rhino Subdiv Cage"]
    end

    subgraph Core["Universal Certified Continuum Stack (0 LOC in crates/)"]
        U1["shape_sdf.wgsl (Bands 1-4, shape_gain reach cert, H, K, r34)"]
        U2["silhouette_shell.wgsl (Conservative boundary expansion)"]
        U3["surface_v2.wgsl (228B Cavities, Hermite Buckling, Curvature Deposits)"]
        U4["groom_v5.wgsl (Hair / Foliage / Bristles / Greebles)"]
        U5["hdr_ibl_6lobe.wgsl (6-Lobe SG Lighting)"]
    end

    subgraph Loop["Universal Multi-Signal Optimizer"]
        L1["L_shading_relit + L_sil_SDF + L_CLIP_DINO + L_norm + R_reach"]
        L2["Backprop (MLX/PyTorch Surrogate) + Sep-CMA-ES (Live M4 Metal)"]
    end

    C1 & C2 & C3 & C4 & C5 -->|"ShapeTube (p, k, dk, reach, strain)"| U1
    U1 --> U2 & U3
    U2 & U3 & U4 & U5 -->|"Live M4 Metal / Diff Surrogate"| L1
    T0 --> L1
    L1 --> L2
    L2 -->|"Updates (theta_Carrier, theta_Shape, theta_Surface, theta_Groom)"| Carrier
    L2 -->|"Updates"| Core
```

### 4.2 Exact Domain Instantiations Across Four Non-Face Worlds

| Domain | Parametric Carrier $\theta_{\text{Carrier}}$ (~Dim) | Exact Reach Certificate $r_{\text{reach}}$ | Continuum Shape Bands 1–4 ($\theta_{\text{Shape}}$) | Continuum Surface v2 ($\theta_{\text{Surface}}$) | Groom v5 / Scatter Analogue | Domain-Specific Guidance Nuance in $\mathcal{L}_{\text{total}}$ |
|---|---|---|---|---|---|---|
| **(a) GNM / MHR Full Humanoid Body** *(Merging Google's Humanoid Model + Loft Continuum Surfaces)* | Articulated skeleton joint angles $\theta_{\text{pose}} \in SO(3)^{J}$ + body-shape PCA $\beta_{\text{body}} \in \mathbb{R}^{64}$ + garment/armor ring seats (`≥ 95%` within `0–3 mm`) | Precomputed minimum distance to medial axis / inter-limb clearance per bone capsule, updated dynamically across joint articulation (axilla, groin, inner elbow) | Band 1–2: Deltoid/trapezius/abdominal muscle-volume diffeomorphisms driven by pose activation; Band 3–4: joint flexion creases (knuckles, elbows, neck platysma) | **Direct muscle-strain covector feed** into Hermite buckling (`surface_v2.wgsl`); vascular hemoglobin/flush modulation under exertion; forged iron/leather armor seats (`recipes.csv` row 5) | Body hair, cloth seam fuzz, cape/fur trim via barycentric Groom v5 | Disable ArcFace on torso crops; add kinematic joint-limit prior $\mathcal{R}_{\text{pose}}$; multi-view DINOv2+normal supervision from $0^\circ, 90^\circ, 180^\circ, 270^\circ$ prevents limb collapse |
| **(b) Parametric Tree Skeleton** *(Scale: `1,040 mm` bark proven `7.8/10` in C3)* | Hierarchical spline/L-system branch graph: per-order length, taper radius $r_i(s)$, branch angle, tropism, bifurcation twist (`~60–120` scalars) | **Analytic tube radius!** $r_{\text{reach}}(s) = \min\bigl(r_i(s),\; \tfrac{1}{2} d_{\text{sibling}}(s)\bigr)$ — exact closed-form guarantee against self-intersecting bark | Band 1–2: Buttress root flare, gnarled burls, twist shear flows ($\det \equiv 1$); Band 3–4: deep longitudinal bark plates & transverse lenticels (`shape_wave` + `shape_min`) | High-mineral/organic scatter, deep `fissure_mm` micro-cavities, **exposure-driven green moss & lichen deposits** (`grime`/`chalk` slots driven by upward normal $n_y$ + negative curvature $H < 0$ + inward residual $r_{34}$) | **Foliage & twigs** binned/resolved through Groom v5's dynamic tile/strip bitmask & deep-opacity pass (canopy self-shadowing in `< 3 ms`!) | Replace landmark anchor with skeleton-medial-axis silhouette loss; multi-crop DINOv2 + SigLIP species prompt (*"ancient gnarled oak with crevice moss"*) guides bark plate pitch & moss coverage |
| **(c) Parametric Spaceship Hull Primitives** *(Scale: `1,720 mm` bulkhead proven in C3)* | Analytic lofted CSG / superquadric fuselage + structural ribs + chamfered panel-layout partition (`~80–150` scalars: camber, chine radius, panel grid pitch, engine nacelle radii) | Analytic minimum of chamfer radius, wall thickness, and nearest neighboring bulkhead clearance | Band 1–2: Aerodynamic hull camber, armor plate step-offs, recessed intake bays (via `shape_min` with certified smoothing width); Band 3–4: crisp panel seam grooves, weld beads, impact dents | `metal=1`, `conductor_r/g/b` (titanium/ceramic), `band`, `rivets`, `scoring`, `oxide`; **curvature-driven edge-wear & thermal ablation** (convex corners expose bright conductor; recessed seams trap carbon soot & oxide) | Micro-antennas, cabling harnesses, & surface greebles anchored to panel barycentrics | Strong normal-gradient loss $\nabla \hat{N}$ preserves crisp hard-surface bevels and panel seams (preventing organic blobbiness); multi-view concept-art CLIP/DINOv2 enforces industrial design language |
| **(d) Quadruped / Armored Rhino Cage** *(Scale: `364 mm` hide proven `7.8/10` in C3)* | Articulated low-poly quadruped subdiv control cage (`~200` control verts → pinned Loop carrier) + horn/ear/shoulder-hump SDF primitives (`~120` active modes) | Cage medial-axis lower bound per limb/plate + inter-fold clearance certificate (directly generalizing our Cave Troll shoulder hump & neck crease solution!) | Band 1–2: Dermal armor plate folds, shoulder hump, rib-cage volume; Band 3–4: **polygonal connected dermal crack networks** (Voronoi/geodesic `shape_min` ridges) + neck flexion folds | Low-pigment mineral slate scatter (`recipes.csv` row 4/Rhino C3), deep high-relief `fissures`, **savanna ochre dust & wet mud deposits** driven by downward gravity exposure + deep-crack occlusion | Tail brush, ear bristles, mane/back hair via Groom v5 barycentric strands | Multi-view 3/4 + side profile normals + DINOv2 texture crops force **connected polygonal crack graphs** rather than disconnected Y-marks; pose-driven strain covectors test wrinkle buckling in motion |

**Zero-Crate-LOC Guarantee:** Notice that `crates/` sees **nothing** of GNM, MHR, trees, spaceships, or rhinos. Every domain is a pure `.loft` schedule + `.wgsl` carrier module in `stdlib/` (or `experimental_lib/`) outputting the exact same `ShapeTube` struct and `≤ 7` storage buffers per pass.

---

## 5. Five Concrete Falsifiable Experiments for the 12-Hour Campaign

Every experiment below is designed to execute within our 12-hour campaign window on Apple M4, directly attacks the specific M12.5 Opus audit blockers (`6.8/10` overall, `6.4` Fair, `7.3` Elba, `14.6%` Elba shadow crush, `7.0` C3), and defines exact quantitative **PASS / FALSIFY** criteria.

### Experiment 1: Fair Hero & Idris Elba Multi-Signal Likeness + Shadow-Gate Rescue
- **Hypothesis:** Replacing Wave A2's landmark-only fit with our Stage 1–3+5 **Dense Normal + Relit Photometric + Beard-Coupled Silhouette + Shadow-Floor Gate** (`L_total`) eliminates Fair Hero's "wide, puffy-jawed stranger" failure (`6.4 → ≥ 7.8`), restores Elba's forehead rhytids, heavier lids, and angled brows (`7.3 → ≥ 8.2`), and eliminates M12.5 shadow crush (`14.6% → ≤ 2.0%`) without re-introducing M12's milky haze.
- **Protocol:** Run our 5-stage optimizer (PyTorch/MLX surrogate $\to$ live M4 Metal render) on the exact Fair Hero (Hemsworth) and Dark Hero (Elba) reference sets. Compare directly against M12.5 baseline under identical camera and blind/calibrated Opus audit + automated identity/geometry metrics.
- **Compute Budget:** `~1.5 h` total (including surrogate verification + `2` characters × `~3 min` optimization + ablations + live M4 Metal renders).
- **Pass Thresholds (Beat M12.5):**
  1. **Shadow/Tonal Gate:** Face pixels at sRGB luma $\le 8$: Elba `14.6% → ≤ 2.0%`, Fair `3.2% → ≤ 2.0%`; frame $p_1 \in [3, 20]$ on both (zero banding dashes on Fair mustache).
  2. **Geometry & Likeness:** Withheld 3/4-view normal MAE $\le 8.5^\circ$ (vs. Wave A2 baseline); jaw-to-bizygomatic width ratio error $\le 2.5\%$ on Fair; ArcFace cosine similarity $\ge +0.10$ over M12.5 on Fair and $\ge +0.05$ on Elba; periocular DINOv2 patch similarity $\ge 0.82$.
  3. **Opus Ship-Gate Score:** Fair `6.4 → ≥ 7.5/10`; Elba `7.3 → ≥ 8.0/10`.
- **Falsification Condition:** If Fair's jaw width error drops $\le 2.5\%$ and normal MAE drops $\le 8.5^\circ$ yet blind Opus score remains $< 7.0$, our hypothesis that shape+shadow dominated Fair's gap is falsified and the bottleneck is proven to be **hair/groom or expression micro-asymmetry** (triggering immediate priority shift to Exp 4).

### Experiment 2: Four-Arm Guidance Signal Ablation (CLIP-Only vs. Landmarks-Only vs. Normal+Photo vs. Full $\mathcal{L}_{\text{total}}$)
- **Hypothesis:** No single guidance signal achieves both geometric accuracy and perceptual likeness; **Full $\mathcal{L}_{\text{total}}$ strictly Pareto-dominates** CLIP-only, Landmarks-only (Wave A2), and Normal+Photometric-only across Elba, Fair, and Mordor Orc.
- **Protocol:** Hold the certified manifold $\mathcal{M}$ and optimization budget (`300` total steps) strictly identical across 4 arms:
  - *Arm A (Wave A2 Control):* 22 landmarks + 48 outer contours only.
  - *Arm B (CLIP/SigLIP-Only):* $\mathcal{L}_{\text{CLIP\_DINO\_multi\_crop}} + \mathcal{R}_{\text{prior}}$ only.
  - *Arm C (Geometric/Photometric-Only):* $\mathcal{L}_{\text{shading\_relit}} + \mathcal{L}_{\text{sil}} + \mathcal{L}_{\text{norm}} + \mathcal{R}_{\text{prior}}$ (no CLIP/DINO/ArcFace).
  - *Arm D (Full Unified $\mathcal{L}_{\text{total}}$):* All 5 terms + multi-view distilled teacher.
- **Compute Budget:** `~1.5 h` (`3` identities × `4` arms = `12` runs × `~3 min` + metrics/sheets).
- **Pass Thresholds:**
  1. Confirm **Arm B (CLIP-only) failure mode:** Normal MAE $> 14^\circ$ (flat/hacked geometry) and/or albedo-variance inflation $\ge 1.5\times$ vs. Arm D despite high CLIP score.
  2. Confirm **Arm A (Landmarks-only) failure mode:** Interior cheek/brow normal MAE $> 12^\circ$ despite $> 95\%$ landmark SSE capture.
  3. Confirm **Arm D Pareto dominance:** Arm D beats Arm A, B, and C simultaneously on a withheld 3/4-view composite score: Normal MAE $\le 8.5^\circ$, DINOv2 patch similarity $\ge 0.80$, `0` reach/furnace/inversion violations, and Mordor Orc muscle-following fold depth $\ge 2\times$ M12.5.
- **Falsification Condition:** If Arm C (Normal+Photo without CLIP/DINO) matches or beats Arm D on both held-out views and Opus audit across all 3 subjects (including non-human Mordor Orc), then CLIP/DINO adds unnecessary overhead for photo-referenced fitting and should be reserved strictly for text/concept-art generation.

### Experiment 3: Direct Test of the Separability Theorem (Joint vs. Sequential Co-Optimization on Beard–Jaw & Curvature–Deposit Coupling)
- **Hypothesis:** Joint optimization with (a) coupled beard-thickness silhouette $C_{\text{obs}} = C_{\text{skin}} + t_{\text{beard}}\mathbf{n}$ and (b) active **curvature–deposit chain-rule gradients** ($\partial D/\partial(H,K,r_{34})$) significantly outperforms sequential Shape $\to$ Surface $\to$ Groom optimization on both bearded human jaws (Fair/Elba) and deposit-heavy creatures (Uruk-hai chalk + Cave Troll connected fissures).
- **Protocol:** Run paired matched trials (`Sequential: freeze each stage after convergence` vs. `Joint Stage 5: unfreeze all + curvature-deposit chain rule + coupled beard hull`) on Fair Hero, Uruk-hai, and Cave Troll.
- **Compute Budget:** `~2.0 h` (`3` subjects × `2` schedules + curvature/deposit diagnostics + live Metal renders).
- **Pass Thresholds:**
  1. **Beard–Jaw Decoupling (Fair):** Coupled beard hull reduces jaw-width overestimation by $\ge 40\%$ (`≥ 3.5 mm` narrower true mandible) relative to sequential bare-skin fitting.
  2. **Uruk-hai Calibration:** Restores skin median luma from M12.5's salmon `114` back to `69 ± 5` (matching reference `69`), and replaces straight-edge blocky chalk with curvature-coupled flaking chalk (Opus Uruk score `6.8 → ≥ 7.5`).
  3. **Cave Troll Connected Fissures:** Curvature–deposit joint Band 3–4 optimization increases connected fissure network component length by $\ge 3\times$ over M12.5's disconnected Y-tracks and adds shoulder-hump silhouette mass (Opus Troll score `6.5 → ≥ 7.4`).
- **Falsification Condition:** If Sequential matches Joint within `< 5%` on jaw error, Uruk chalk irregularity, and Troll fissure connectivity, then off-diagonal Hessian coupling $H_{sm}, H_{sg}$ is empirically weak enough that cheaper modular stage-wise pipelines suffice.

### Experiment 4: Hybrid Surrogate + Sep-CMA-ES Groom v5 Marschner Fiber Upgrade & Real-Time Metal Parity Gate
- **Hypothesis:** Replacing opaque sliver shading in Groom v5 with continuous **Marschner $R/TT/TRT$ scattering + graded hairline feathering**, optimized via Top-32 beam search + Sep-CMA-ES directly on live M4 Metal renders, raises hair realism (`+0.5` Opus gain) while preserving `≤ 16.67 ms` uncontended 60 FPS performance and `0` CCD contact regressions.
- **Protocol:** Upgrade Groom v5 shading shader (`0 LOC` in `crates/`), run hybrid optimization on Elba (short fade + beard), Fair (swept hair + mustache + beard), and Uruk-hai (coarse locks). Execute formal uncontended timing (`3 × 300` frames via `tools/gpu_lock.sh --zero-contention` when host slot is free, plus surrogate-vs-Metal PSNR check and full `49.45M`-interval blink/roar CCD replay).
- **Compute Budget:** `~2.0 h` (shader upgrade + `3` characters × Sep-CMA-ES live Metal polish + `3 × 300` timing qualification + CCD replay).
- **Pass Thresholds:**
  1. **Surrogate–Metal Parity:** $\text{PSNR}(\tilde{G}_{\text{diff}}, G_{\text{Metal}}) \ge 33.0\text{ dB}$ on linear radiance across all 3 characters.
  2. **Visual & Hairline Metrics:** Hair/beard crop DINOv2 similarity improves by $\ge +0.08$ over M12.5; hairline alpha gradient spans $\ge 3.0\text{ mm}$ (zero glued-on step edge); zero dark vertical shadow-map banding dashes on Fair mustache.
  3. **Real-Time & Safety Gates:** Uncontended M4 Metal `p50 ≤ 16.67 ms` on Elba (`hair resolve ≤ 3.5 ms`); `0` lip/blink CCD crossings; `0` negative cavity diagonals; white furnace $\le 1.0$.
- **Falsification Condition:** If Marschner $R/TT/TRT$ + deep-opacity resolve pushes uncontended Elba `p50 > 18.5 ms` (`> 10%` over 60 FPS budget), we falsify full per-sample dual-scattering in resolve and must compress $TT/TRT$ into pre-integrated prelight LUTs inside `groom_v5.wgsl`.

### Experiment 5: Cross-Domain Zero-Mesh Semantic Guidance Proof (C3 Universe Upgrade: Skin, Columnar Basalt, Spaceship Bulkhead & White Rhino)
- **Hypothesis:** The **exact same** `L_total` optimization engine (zero domain-specific branches, `0 LOC` in `crates/`) can upgrade Wave C3's two weakest Opus-flagged panels (the "clay mask" curved skin panel and the "non-columnar" basalt panel) and fit novel concept-art Spaceship Bulkhead and Armored White Rhino targets strictly via `θ_Carrier + θ_Shape + θ_Surface` optimization, lifting C3 overall visual score from `7.0 → ≥ 8.0/10` at `< 10 ms` live Metal latency.
- **Protocol:** Plug four non-GNM carriers (curved skin patch w/ Band 3–4 micro-pores+rhytids, hexagonal prismatic columnar basalt carrier, chamfered titanium spaceship bulkhead carrier, armored rhino fold plate carrier) into the identical `L_total` loop using reference photos + SigLIP/DINOv2 multi-crop prompts. Render the upgraded 6-panel $1536\times 1024$ plate live on M4 Metal.
- **Compute Budget:** `~2.0 h` (`4` domains × `~5 min` optimization + live M4 Metal capture + verification).
- **Pass Thresholds:**
  1. **Domain-Agnostic Contract:** Strictly `0` species/domain tokens in shaders/schedules, `0 LOC` in `crates/`, `≤ 7` storage buffers/stage, `100%` of `228 B` micro-cavity solves $\le 2.5\text{ pp}$ error, `0` reciprocity error, white furnace $\le 0.90$.
  2. **Visual Quality Lift:** C3 overall Opus score `7.0 → ≥ 8.0/10` (specifically resolving the "clay mask" skin critique with realistic micro-pore/melanin/buckle variation and achieving crisp hexagonal columnar jointing on basalt).
  3. **Live M4 Metal Performance & Parity:** Uncontended `1536×1024` 6-panel plate `p50 ≤ 10.0 ms`, live Metal–CPU `PSNR ≥ 33.0 dB`.
- **Falsification Condition:** If optimizing the hexagonal columnar basalt or spaceship bulkhead requires domain-specific shading branches inside `surface_v2.wgsl` (violating `0` domain tokens) or fails to beat `7.3/10`, we falsify universality of the single `40`-scalar recipe and identify the minimal orthogonal physical parameters missing from `surface_v2.wgsl` (e.g., sharp crystalline cleavage facet anisotropy).

---

### Summary Scorecard: Projected Impact on the 12-Hour Campaign

| Target | M12.5 Baseline | Projected Post-Exp 1–5 | Key Mechanism Unlocked |
|---|---:|---:|---|
| **Idris Elba** | `7.3` (`14.6%` crush) | **`8.2+`** (`≤ 2.0%` crush) | Shadow-floor gate + Band 3–4 forehead/lid normal-gradient fit + Marschner hair |
| **Fair Hero (Hemsworth)** | `6.4` (puffy jaw) | **`7.8+`** | Beard-coupled silhouette + multi-view normal fit + shadow banding fix + Marschner hair |
| **Uruk-hai / Mordor / Troll** | `6.8 / 6.6 / 6.5` | **`7.6 / 7.5 / 7.5`** | Curvature–deposit chain rule (chalk/fissures) + muscle-following Band 3–4 folds + chromaticity lock |
| **Overall Character Roster** | **`6.8 / 10`** | **`7.8–8.2 / 10`** | Joint multi-signal optimization on certified `~380`-DoF manifold (`< 16.67 ms` M4 Metal) |
| **C3 Multi-Domain Universe** | **`7.0 / 10`** (`8.30 ms`) | **`8.0+ / 10`** (`≤ 10 ms`) | Universal Carrier–Continuum–Guidance loop (`0` domain tokens, `0 LOC` in `crates/`) |
