# T12 [Helium] — Non-Average Facial Identity Manifold, Skull–Flesh Anatomy & Beyond-Human Morphing Theory

**Session:** 2026-12-26 Frontier Graphics Theory Session  
**Role:** Non-Average Facial Identity Manifold, Skull–Flesh Anatomy & Beyond-Human Morphing Theorist  
**Companion Verification:** [verify_T12_identity_manifold.py](../scripts/verify_T12_identity_manifold.py) (pure `numpy` `float64`, **6/6 test suites passing**, reproducible seed `42`)  
**Constraint:** Zero edits to `crates/`; 100% compatible with `google/GNM` v4 (Apache 2.0), Loft's `lane02`/`lane04`/`lane06`/`lane09`/`lane11` GPU stack, and `skyrim_max/frontier/`'s cause-driven story engine.

---

## Executive Summary

Across both `skyrim_max/frontier/` and Loft's Wave 2 GNM experiments, four concrete geometric failure modes block unmistakable characters past human:

1. **Generic "average" faces** ([17_HANDOFF.md](../../../../../skyrim_max/frontier/17_HANDOFF.md): *"Shape 6: test person is too average; people must tell 3 faces apart"*).
2. **"Six copies of one orc"** ([PROGRESS.md](../../../../../skyrim_max/frontier/PROGRESS.md), [09_NOTES.md](../../../../../skyrim_max/frontier/09_NOTES.md): monolithic orc delta yielded **88% shared similarity**; even scalar-scaling *"a bit more, a bit less"* left **83% shared**!).
3. **Human PCA collapse on non-human shapes** ([05_wave2_36exp_master_synthesis.md](../../2026-12-25_vera_gnm_strategy/05_wave2_36exp_master_synthesis.md) `lane05`: **67.1% facial / 77.8% full-head** energy lost; `09_NOTES.md`: **62%** lost).
4. **Expression breakage past human** (tilted/prognathic orc jaws, tusks, and missing jaws where linear blendshape addition bends lower teeth by `1.8 mm` in GNM, misaligns lip/brow lift axes, and drags severed tissue across missing bone — [13_COPY_THEN_REPAIR.md](../../../../../skyrim_max/frontier/13_COPY_THEN_REPAIR.md), [16_TRIPLE_A_MAP.md](../../../../../skyrim_max/frontier/16_TRIPLE_A_MAP.md)).

This note develops a unified, first-principles differential-geometry theory addressing all four failures:

- **Spectral Diagnosis (§1):** High-dimensional Gaussian shell concentration ($d=253$ in GNM Head v4), truncated/clipped box-clamping variance collapse (**44.8% variance lost** under rejection truncation $|z_j|\le 1.5$, **effective rank $r_{\text{eff}} = 5.14/253$** under power-law decay $\lambda_j \propto j^{-1.5}$), and the exact **Monolithic Orc Dominance Law** $\mathbb{E}[\cos] = \rho^2/(\rho^2+1)$ (**0.8794** predicted vs. **0.8750** measured at $\rho=2.70$).
- **4-Way Orthogonal Anatomical Factorization (§2):** Decoupling **regionalized biharmonic craniofacial bone handles** (`mean |off-diag| = 0.0134`, `1.57×` stronger bony landmark RMS than clamped PCA), a **scalar subcutaneous fat-pad & age-ptosis field** (`0.0000 mm` skull drift, exact malar-to-jowl gravitational descent), **$\mathbb{Z}_2$-equivariant natural asymmetry** ($\langle \mathbf{x}_{\text{sym}}, \mathbf{x}_{\text{anti}}\rangle_{\mathbf{M}} = 9.55\times 10^{-19}$ with exact removal of 6-DoF rigid roll/yaw leakage), and a **compositional multi-handle non-human feature algebra** (species-centered cosine drops from `+0.875` to **`-0.198`**, pure feature diversity jumps `0.0 → 87.9 mm`, RK4 story composition gives `0` flipped triangles and **`6.62e-9 mm`** reverse-RK4 inverse accuracy).
- **Hybrid Expression Transfer Past Human (§3):** **Lie-group $SO(3)$ parallel-transport conjugation** $\widetilde{\mathbf{F}}_f^{\text{expr}} = \mathbf{R}_f^{\text{id}}\mathbf{F}_f^{\text{expr}}(\mathbf{R}_f^{\text{id}})^\top$ achieves **exact rotational equivariance** (`0.980 mm` flat RMSE across $0^\circ\text{–}45^\circ$ tilt — **12.4×–15.8× better than linear addition** and **12.8×–16.3× better than raw Sumner–Popović**!), and **15.5× lower error** under $1.45\times$ isotropic scale! We also prove an **anisotropic hinge-shear theorem**: under strongly anisotropic prognathism $\operatorname{diag}(1.05,1.05,1.45)$, pure Jacobian transport leaves a `12.486 mm` hinge-shear residual — justifying **Hybrid `SE(3)` mandibular articulation + `SO(3)` parallel-transport soft-tissue residual**, cutting error to **`5.366 mm` (`2.94×` vs. linear, `3.24×` vs. raw SP, `0` flips)** while Loft's `lane02` rigid $SE(3)$ snap eliminates tooth/tusk stretch from `14.56 mm` to **`2.13e-14 mm`**. For **missing jaws**, an analytic SDF boolean cut with **homogeneous Neumann free-boundary Poisson + Lie-log denervation ramp** cuts intact contralateral error **4.17×** (`15.282 → 3.669 mm`) with **`min det(F) = 1.0000`**, `0` flipped alive triangles, and no excess edge stretch (`2.397×` vs. intact baseline `2.632×`).

---

## 1. Spectral Geometry Diagnosis: Why PCA Faces Look "Average" and Monolithic Orcs Look Identical

In Google **GNM Head v4** ([02_gnm_mhr_openriglogic_integration.md](../../2026-12-25_vera_gnm_strategy/02_gnm_mhr_openriglogic_integration.md)), an identity mesh is parameterized linearly over $V = 17{,}821$ vertices (with $d = 253$ identity PCA modes; $d = 352$ in GNM Body Preview):
$$\mathbf{x}(\mathbf{z}) = \bar{\mathbf{x}} + \mathbf{U}\,\boldsymbol{\Lambda}^{1/2}\mathbf{z}, \qquad \mathbf{z} \sim \mathcal{N}(\mathbf{0}, \mathbf{I}_d), \qquad \boldsymbol{\Lambda} = \operatorname{diag}(\lambda_1, \dots, \lambda_d).$$
Four interacting mathematical mechanisms erase individuality when sampling or fitting this manifold naively.

### 1.1 High-Dimensional Gaussian Shell Concentration

For $\mathbf{z} \sim \mathcal{N}(\mathbf{0}, \mathbf{I}_d)$, the squared Euclidean norm follows $\chi^2_d$, yielding (Laurent–Massart tail bound):
$$\mathbb{E}\!\left[\|\mathbf{z}\|_2\right] \approx \sqrt{d - \tfrac{1}{2}}, \qquad \operatorname{Std}\!\left(\|\mathbf{z}\|_2\right) \approx \frac{1}{\sqrt{2}}.$$
At $d = 253$:
- Theory: $\mathbb{E}[\|\mathbf{z}\|_2] = \mathbf{15.8902} \pm \mathbf{0.7071}$ (relative shell thickness only $\pm 4.45\%$).
- Monte Carlo (`verify_T12`, $N = 20{,}000$): $\mathbf{15.8854} \pm \mathbf{0.7051}$ (**95.46%** of draws lie inside the thin shell $|r - 15.89| < 1.41$).

Every standard Gaussian draw spends nearly all its coordinate budget in **diffuse, low-amplitude noise across 253 orthogonal directions**, never producing the rare, high-amplitude local bony signatures (pronounced nasal dorsal hump, deep-set supraorbital brow, steep gonial jaw corner, cleft chin) that occur in real human genetics with leptokurtic ($\kappa > 3$), skewed, or multimodal marginals.

### 1.2 Box-Clamping Variance Collapse ($L_\infty$ Truncation vs. Hard Clipping)

Practitioners routinely avoid grotesque PCA outliers by enforcing $\|\mathbf{z}\|_\infty \le c$ (commonly $c = 1.5$ or $2.0$). This collapses per-coordinate variance under **both** variants:

- **Rejection truncation** ($z_j \sim \mathcal{N}(0,1)$ conditioned on $|z_j| \le c$):
  $$\eta_{\text{trunc}}(c) = \operatorname{Var}[Z \mid |Z| \le c] = 1 - \frac{2c\,\phi(c)}{2\Phi(c) - 1},$$
  where $\phi$ and $\Phi$ are the standard normal PDF and CDF.
- **Hard clipping** ($\tilde{z}_j = \operatorname{clip}(z_j, -c, c)$): retains slightly more mass at the boundary $\pm c$, yet still attenuates every tail excursion.

Verified values from [verify_T12_identity_manifold.py](../scripts/verify_T12_identity_manifold.py):

| Clamp $c$ | $\eta_{\text{trunc}}(c)$ Theory | $\eta_{\text{trunc}}(c)$ MC | Variance Lost | RMS Scale $\sqrt{\eta}$ |
|---:|---:|---:|---:|---:|
| `1.0` | `0.2911` | `0.2911` | **70.9%** | `0.5396` |
| `1.5` | `0.5515` | `0.5507` | **44.8%** | `0.7426` |
| `2.0` | `0.7737` | `0.7743` | `22.6%` | `0.8796` |
| `2.5` | `0.9113` | `0.9094` | `8.9%` | `0.9546` |
| `3.0` | `0.9733` | `0.9739` | `2.7%` | `0.9866` |

At $c = 1.5$, rejection truncation wipes out **44.8% of total identity variance** (hard clipping wipes out **22.2%** of high-frequency variance in Test 1), shrinking every distinct face 26% closer to the mean mannequin $\bar{\mathbf{x}}$.

### 1.3 Anisotropic Power-Law Spectral Shrinkage & Effective Rank Collapse

Real craniofacial covariance spectra decay sharply as a power law $\lambda_j \propto j^{-\alpha}$ ($\alpha \in [1.2, 1.8]$). The **participation ratio (effective rank)** measures how many modes actually carry perceptual variance:
$$r_{\text{eff}}(\boldsymbol{\lambda}) = \frac{\left(\sum_{j=1}^{d} \lambda_j\right)^2}{\sum_{j=1}^{d} \lambda_j^2}.$$
For $d = 253$ and $\alpha = 1.5$ (verified in Test 1):
- **Effective rank collapses to $r_{\text{eff}} = 5.14 / 253$** — only **~5 global modes** (head width, height, gross cheek fullness, jaw length) dominate the Euclidean norm!
- High-frequency bony landmark modes ($j \ge 40$: nasal dorsal hump, orbital rim bevel, gonial sharpness, ear helix contour, natural asymmetry) hold only **7.75%** of raw variance.
- Under **MAP / L2 ridge regression** (used when fitting monocular photos or regularizing samplers), mode $j$ suffers shrinkage factor:
  $$s_j = \frac{\lambda_j}{\lambda_j + \sigma^2}.$$
  At $\sigma^2 = 5\times 10^{-4}$ (Test 1): mode 1 retains **`0.999`**, mode 80 shrinks to **`0.529`**, and mode 200 collapses to **`0.221`** — systematically erasing the exact bony cues the human fusiform face area uses to tell two people apart!

### 1.4 Theorem: Monolithic Orc Delta Dominance ("Six Copies of One Face")

Suppose a species is authored as one finished delta $\Delta_{\text{orc}}$ added to distinct human identity deltas $\Delta_i^{\text{hum}}$ (which are approximately zero-mean, isotropic, and orthogonal to $\Delta_{\text{orc}}$ in expectation), with magnitude ratio $\rho \triangleq \|\Delta_{\text{orc}}\|_2 / \|\Delta_i^{\text{hum}}\|_2$:
$$\mathbf{x}_i^{\text{orc}} - \bar{\mathbf{x}} = \Delta_{\text{orc}} + \Delta_i^{\text{hum}}, \qquad \mathbb{E}\!\left[\langle \Delta_i^{\text{hum}}, \Delta_j^{\text{hum}}\rangle\right] = 0 \; (i \neq j).$$
**Proof (pairwise cosine similarity):**
$$\mathbb{E}\!\left[\cos\!\left(\mathbf{x}_i^{\text{orc}} - \bar{\mathbf{x}},\; \mathbf{x}_j^{\text{orc}} - \bar{\mathbf{x}}\right)\right] = \frac{\|\Delta_{\text{orc}}\|_2^2}{\sqrt{\|\Delta_{\text{orc}}\|_2^2 + \|\Delta_i^{\text{hum}}\|_2^2}\;\sqrt{\|\Delta_{\text{orc}}\|_2^2 + \|\Delta_j^{\text{hum}}\|_2^2}} = \frac{\rho^2}{\rho^2 + 1}. \qquad \square$$

**Corollary (why scalar strength scaling fails too):** Replacing $\Delta_{\text{orc}}$ with $\alpha_i \Delta_{\text{orc}}$ (*"a bit more, a bit less of the same orc nose"*, `09_NOTES.md`) leaves the direction **strictly collinear**: $\cos(\alpha_i \Delta_{\text{orc}}, \alpha_j \Delta_{\text{orc}}) \equiv 1$ for all $\alpha_i, \alpha_j > 0$! Only the tiny residual $\Delta_i^{\text{hum}}$ breaks symmetry.

| $\rho = \|\Delta_{\text{orc}}\| / \|\Delta_{\text{hum}}\|$ | Predicted $\frac{\rho^2}{\rho^2+1}$ | Measured (`verify_T12` Test 2) | Repo Observation |
|---:|---:|---:|---|
| `1.5` | `0.692` | — | Mild orc (weak species read) |
| `2.0` | `0.800` | — | Clearly repetitive |
| **`2.70`** | **`0.8794`** | **`0.8750` (max `0.9207`)** | **`skyrim_max` `09_NOTES.md`: `88%` shared!** |
| Scalar-scaled ($\alpha_i \in [0.65, 1.35]$) | $\approx 0.87$ | **`0.8648` (max `0.9290`)** | **`skyrim_max` `09_NOTES.md`: `83%` shared!** |

And the converse projection fails equally badly: fitting a real non-human orc back into GNM's 253-D human PCA loses **62%** (`09_NOTES.md`) to **67.1% facial / 77.8% full-head** (`lane05`) of the non-human geometry. **Global human PCA can neither generate unmistakable humans nor represent species past human.**

---

## 2. Four-Way Orthogonal Anatomical Factorization

To match `08_ENGINE.md` Fact 4 (*"every change takes a face and returns a face, of exactly the same form"*), we factor any character's rest surface $\mathbf{x}(\mathbf{u}) \in \mathbb{R}^3$ ($\mathbf{u} \in \mathcal{M}$, canonical GNM `UDIM 1001` topology) into **four structurally decoupled, semantically editable subspaces**:
$$\mathbf{x}(\mathbf{u}) = \Phi_{\text{story}}\!\Big(\underbrace{\mathbf{x}_{\text{bone}}(\mathbf{u}; \boldsymbol{\beta}_{\text{skull}})}_{\text{(1) Regionalized skeleton}} + \underbrace{h_{\text{fat}}(\mathbf{u}; \boldsymbol{\beta}_{\text{fat}}, \text{age})\,\tilde{\mathbf{n}}_{\text{bone}}(\mathbf{u})}_{\text{(2) Soft-tissue fat & ptosis}} + \underbrace{\delta_{\text{asym}}(\mathbf{u}; \boldsymbol{\beta}_{\text{asym}})}_{\text{(3) }\mathbb{Z}_2\text{ natural asymmetry}}\Big),$$
where $\Phi_{\text{story}} = \Phi_{t_n} \circ \dots \circ \Phi_{t_1}$ is the ordered monoid of **(4) compositional non-human feature handles & story diffeomorphisms**.

### 2.1 Subspace 1: Regionalized Craniofacial Bone Scaffold $\mathbf{x}_{\text{bone}}(\boldsymbol{\beta}_{\text{skull}})$

Global PCA entangles unrelated regions (changing nose projection moves ears and jaw). Following localized sparse deformation components (Neumann et al. 2013), we learn/author modes under a **geodesic support penalty** with respect to the surface **mass-matrix inner product** $\langle \mathbf{a}, \mathbf{b}\rangle_{\mathbf{M}} = \operatorname{tr}(\mathbf{a}^\top \mathbf{M} \mathbf{b})$:
$$\min_{\mathbf{B}, \mathbf{W}} \; \|\mathbf{X}_{\text{skull}} - \mathbf{W}\mathbf{B}\|_F^2 + \sum_{k=1}^{K} \sum_{i=1}^{V} \Omega_k(d_g(i, c_k))\,\|\mathbf{B}_{k,i}\|_2, \qquad \Omega_k(d) = \operatorname{clamp}\!\left(\frac{d - r_{\min}}{r_{\max} - r_{\min}}, 0, 1\right).$$

**Canonical 10–12 Region Bone Handle Partition** (each $\mathbf{B}_k$ symmetric, unit $\mathbf{M}$-norm, low cross-region leakage):
1. `cranial_vault` (frontal bossing, vault height/width)
2. `brow_ridge` (supraorbital torus height, glabella dip, lateral flare)
3. `orbital_rim` (interpupillary spacing, canthal tilt, rim depth)
4. `nasal_hump` (radix depth, dorsal hump sharpness/convexity)
5. `nasal_tip` (projection, rotation/upturn, bifid cleft)
6. `nasal_alae` (alar flare width, nostril sill)
7. `zygoma` (malar prominence, zygomatic arch angle/width)
8. `maxilla` (midface projection, alveolar fullness)
9. `gonial_angle` (mandibular ramus height, jaw width, gonial sharpness)
10. `chin_proj` & `chin_width` (mental prominence, pogonion height, cleft)
11. `ear_pinna` (helix taper, sweep angle, lobe attachment)

**Replacing Gaussian Box-Clamping with Heavy-Tailed Regional Sampling:**  
Instead of $z \sim \mathcal{N}(0, I_{253})$ clamped at $1.5$, sample per-region coefficients from a **variance-normalized heavy-tailed Student-$t$ ($\nu = 4$)** distribution with an explicit **per-face Mahalanobis norm floor** $r_{\min} = \sqrt{0.65\,K}$:
$$\mathbf{t} \sim t_{\nu=4}(K) \cdot \sqrt{\frac{\nu-2}{\nu}}, \qquad \mathbf{t} \leftarrow \max\!\left(1, \frac{r_{\min}}{\|\mathbf{t}\|_2}\right)\mathbf{t}.$$
Verified gains (`verify_T12` Tests 1–3):
- Effective rank doubles from $r_{\text{eff}} = 5.14$ to **$r_{\text{eff}} = 10.0$** with **100% high-frequency bony energy preserved** (vs. `55.1%` truncated / `77.8%` clipped PCA).
- Regional bone Gram matrix leakage: **mean $|\mathbf{G}_{ab}| = 0.0134$** (`max = 0.2294`, strictly localized to adjacent nasal sub-handles).
- High-frequency bony landmark RMS jumps **`1.356 mm → 2.132 mm` (`1.57×` stronger identity cue)**, with intra-human cosine **`-0.104`** (well separated vs. clamped PCA `+0.175`).

### 2.2 Subspace 2: Subcutaneous Fat-Pad & Age-Ptosis Thickness Field $h_{\text{fat}}(\mathbf{u}; \boldsymbol{\beta}_{\text{fat}}, a)$

Starting from the explicit underlying skull $\mathbf{x}_{\text{skull}}(\mathbf{u}) = \mathbf{x}_0(\mathbf{u}) - h_{\text{ref}}(\mathbf{u})\mathbf{n}_0(\mathbf{u})$ (extending [08_ENGINE.md](../../../../../skyrim_max/frontier/08_ENGINE.md)'s `2 mm` nasal bridge → `18 mm` cheek thickness field with per-region anatomical profiles), soft tissue is **strictly a positive scalar field displaced along the smoothed skeletal outward normal** $\tilde{\mathbf{n}}_{\text{bone}}(\mathbf{u})$:
$$h_{\text{fat}}(\mathbf{u}; \mathbf{w}, a) = \max\!\left(h_{\min}(\mathbf{u}),\; h_0(\mathbf{u}) + \sum_{c \in \mathcal{C}} \Big[w_c\,\psi_c(\mathbf{u} - \boldsymbol{\tau}_c(a)) - \alpha_c(a)\,\psi_c(\mathbf{u}) + \delta_c(a)\,\psi_c(\mathbf{u} - \boldsymbol{\tau}_c(a))\Big]\right).$$
Here $\mathcal{C} = \{\text{malar\_medial}, \text{malar\_lateral}, \text{buccal}, \text{jowl}, \text{submental}, \text{infraorbital}\}$, and age $a > a_0$ ($a_0 = 25$) drives **tangential gravitational descent (ptosis)**:
$$\boldsymbol{\tau}_c(a) = -\gamma_c\,\max(0, a - a_0)\,\mathbf{g}_{\text{tang}}(\mathbf{u}), \qquad \mathbf{g}_{\text{tang}} = (\mathbf{I} - \tilde{\mathbf{n}}\tilde{\mathbf{n}}^\top)\hat{\mathbf{g}},$$
simultaneously hollowing infraorbital/malar compartments ($\alpha_c > 0$) and migrating volume into the jowl & submental pads ($\delta_c > 0$).

**Verified Properties (`verify_T12` Test 3):**
- Aging from `22 → 62 yr`: infraorbital $\Delta h = \mathbf{-4.58\text{ mm}}$ (gaunt tear-trough hollowing), jowl $\Delta h = \mathbf{+5.25\text{ mm}}$ (visible mandibular descent).
- **Exact skeletal invariance:** Recovering $\mathbf{x}_{\text{bone}}$ after arbitrary fat/age changes yields **`1.46e-14 mm` max drift** — weight gain, starvation, or aging **never** mutates skull identity, eye sockets, or bite geometry!
- Directly feeds Loft's `BioSkin` thickness atlas and T04's lifetime plastic wrinkle-memory field $p_{\text{age}}(\mathbf{u})$.

### 2.3 Subspace 3: Exact $\mathbb{Z}_2$-Equivariant Natural Asymmetry $\delta_{\text{asym}}(\mathbf{u})$

Perfectly bilateral CGI faces trigger immediate "mannequin" detection. Define the canonical bilateral vertex involution $\pi: \mathcal{M} \to \mathcal{M}$ ($\pi^2 = \mathrm{id}$) and midsagittal reflection matrix $\mathbf{S} = \operatorname{diag}(-1, 1, 1)$, giving the linear reflection operator:
$$(\mathcal{P}\mathbf{x})_i \triangleq \mathbf{S}\,\mathbf{x}_{\pi(i)}, \qquad \mathcal{P}^2 = \mathbf{I}, \qquad \mathcal{P}^\top \mathbf{M} \mathcal{P} = \mathbf{M}.$$
The second condition holds to machine precision on a $\mathbb{Z}_2$-symmetric triangulation (mirrored cell diagonals across $x = 0$; in `verify_T12` Test 3, metric invariance error is **`3.24e-16`**). Therefore **every** facial field decomposes orthogonally:
$$\mathbf{x}_{\text{sym}} = \tfrac{1}{2}(\mathbf{x} + \mathcal{P}\mathbf{x}), \qquad \mathbf{x}_{\text{anti}} = \tfrac{1}{2}(\mathbf{x} - \mathcal{P}\mathbf{x}), \qquad \langle \mathbf{x}_{\text{sym}}, \mathbf{x}_{\text{anti}}\rangle_{\mathbf{M}} = 0.$$

**Crucial Anti-Leakage Step (Rigid Mode Projection):** A face slightly rolled around $z$, yawed around $y$, or shifted in $x$ contaminates $\mathbf{x}_{\text{anti}}$ with fake global asymmetry. We Gram–Schmidt-project out the 3 antisymmetric infinitesimal rigid modes $\mathfrak{se}(3)_{\text{anti}} = \operatorname{span}\{\mathbf{e}_x,\; \mathbf{e}_y \times \mathbf{p},\; \mathbf{e}_z \times \mathbf{p}\}$ under $\langle \cdot, \cdot \rangle_{\mathbf{M}}$:
$$\delta_{\text{asym}} = \Pi_{\mathfrak{se}(3)_{\text{anti}}^\perp}\!\left(\mathbf{x}_{\text{anti}}\right),$$
retaining only **smooth intrinsic fluctuating asymmetry** (low-order Laplacian eigenmodes calibrated to **`1–3 mm` peak** across brow apex height, orbital cant, nasal septal deviation, oral commissure tilt, and gonial flare).

**Verified (`verify_T12` Test 3):**
- Exact orthogonality: $|\langle \mathbf{x}_{\text{sym}}, \mathbf{x}_{\text{anti}}\rangle_{\mathbf{M}}| / (\|\mathbf{x}_{\text{sym}}\|\|\mathbf{x}_{\text{anti}}\|) = \mathbf{9.55\times 10^{-19}}$.
- Injecting a spurious $5^\circ$ rigid head roll (`5.714 mm` RMS contamination) is removed to **`0.000 mm` residual**!
- Unilateral story trauma (broken nose, scar contracture, hemifacial curse, missing jaw half) lives cleanly in $\mathbf{x}_{\text{anti}}$ without corrupting the symmetric skull prior.

### 2.4 Subspace 4: Compositional Non-Human Feature Algebra (Orcs, Elves, Curses)

Replace the monolithic species vector $\Delta_{\text{orc}}$ with a **library of $K_{\text{feat}}$ regional multi-DoF handle operators** $\{\phi_k(\mathbf{u}; \boldsymbol{\theta}_k)\}$ where **each feature has $p_k \ge 3\text{–}5$ geometric shape handles** (never a 1D strength slider!):

| Feature Operator | Region $\Omega_k$ | Multi-DoF Shape Handles $\boldsymbol{\theta}_k$ | Solid / Coupling |
|---|---|---|---|
| `supraorbital_torus` | Upper orbit / brow | `height`, `forward_bossing`, `glabella_dip`, `lateral_sweep`, `sharpness` | Feeds T04 wrinkle pre-tension |
| `prognathism` | Maxilla + mandible | `maxilla_fwd`, `mandible_fwd`, `mandible_drop`, `chin_angle`, `symphysis_w` | Updates TMJ hinge + lever arm $\kappa$ |
| `gonial_flare` | Posterior jaw | `lateral_flare`, `ramus_height`, `squareness`, `masseter_bulge` | Drives jaw silhouette |
| `nasal_orc` / `elf` | Nasal pyramid | `dorsal_flat/convex`, `alar_flare`, `tip_drop/upturn`, `bridge_width` | Preserves nostril rim normal |
| `tusk_alveolar` | Lower canines | `side_mask`, `canine_shift`, `protrusion`, `flare_deg`, `root_bulge` | Pairs with rigid `sdRoundCone` tusk (`lane02`) |
| `elfin_pinna` | Ear helix | `tip_length`, `sweep_back`, `elevation_deg`, `helix_taper`, `lobe_attach` | Diffeomorphic flow (`0` flips!) |
| `missing_jaw_cut` | Mandible SDF | `cut_plane/box SDF`, `denervation_ramp_mm`, `bone_cap_roughness` | Neumann mask (§3.3) + SDF cross-section |

**Why Multi-Handle Features Break "Six Copies of One Orc" (`verify_T12` Test 2):**  
When 6 Orcs independently draw across 13 geometric handles spanning 6 regions (combined with their distinct human bone/fat/asymmetry scaffolds):

| Regime (6 Humans + 6 Orcs) | Raw Intra-Orc Cos (mean / max) | Species-Centered Cos | Intra-Orc Dist (Total) | Pure Feature Dist | Human–Orc Silhouette |
|---|---:|---:|---:|---:|---:|
| (b) Monolithic Orc ($\rho=2.70$) | **`0.8750`** / `0.9207` | — | `121.6 mm` | **`0.0 mm`** | `0.507` |
| (c) Scalar-scaled Orc ($\alpha_i\in[0.65,1.35]$) | **`0.8648`** / `0.9290` | — | `140.4 mm` | collinear | — |
| **(d) Compositional 13-Handle Orcs** | **`0.6493`** / `0.8032` | **`-0.1982`** | **`152.1 mm` (`1.25×`)** | **`87.9 mm`** | **`0.281` (distinct species & individuals!)** |

Notice the crucial interpretation: raw cosine `0.649` remains positive *precisely because* all 6 Orcs share a recognizable **species silhouette** (`Silhouette = 0.281`), while their **species-centered cosine is `-0.198`** (even more mutually orthogonal than distinct humans at `-0.104`!) and pure feature-only pairwise distance jumps from **`0.0 mm` → `87.9 mm`**!

**Non-Commuting Diffeomorphic Story Composition (`lane06` + `verify_T12` Test 6):**  
Large species warps and story edits integrate smooth velocity fields $\frac{d\Phi}{dt} = v(\Phi, t)$ via **4th-order Runge–Kutta (RK4)** (matching Loft `lane06`, which achieved `0 / 35,324` flipped triangles on 32 mm Orcs, 97 mm Goblin ears, and 86 mm Alien domes). Verified in Test 6 (`steps = 12`):
- `orc → burn`: **`0` flipped tris**, `min(n · n0) = 0.9561`, `min area ratio = 0.6259`.
- `burn → orc`: **`0` flipped tris**, `min(n · n0) = 0.9638`.
- **Reverse-RK4 exact inverse:** `RMS = 1.01e-9 mm`, **`max = 6.62e-9 mm`** (enabling exact undo / scar transport between species!).
- **Non-commutativity** $\|(\Phi_{\text{burn}} \circ \Phi_{\text{orc}}) - (\Phi_{\text{orc}} \circ \Phi_{\text{burn}})\|$: `RMS = 0.895 mm`, **`max = 3.205 mm`** — proving that chronological story order (*"orc then burn ≠ burn then orc"*, `08_ENGINE.md` §5) is preserved cleanly as a diffeomorphism monoid.

---

## 3. Expression Transfer Past Human: $SO(3)$ Parallel Transport, Hybrid $SE(3)$, and Missing-Jaw Masking

### 3.1 Why Linear Blendshape Addition Fails Beyond Human

World-space linear addition $\mathbf{x}' = \mathbf{x}_{\text{tgt}} + \sum_j w_j \mathbf{b}_j$ commits three distinct geometric errors:

1. **Frame Misalignment Error:** If a target patch (tilted jaw, heavy supraorbital torus, swept elf ear) is rotated by $\Delta\theta$ relative to the human template, adding a source-frame displacement $\mathbf{b}_j$ creates an exact chordal error:
   $$\|(\mathbf{R}_{\text{id}} - \mathbf{I})\,\mathbf{b}_j\|_2 = 2\sin\!\left(\frac{\Delta\theta}{2}\right)\|\mathbf{b}_j^\perp\|_2.$$
   At $\Delta\theta = 35^\circ$, this is **60.14%** of the displacement magnitude — driving lip curls *into* tusks instead of *over* them!
2. **Jaw Lever-Arm Linearization Error:** Approximating a hinge rotation about the TMJ condyle $\mathbf{p}_{\text{TMJ}}$ linearly produces radial secant stretch $r(\sec\theta - 1) \approx \frac{1}{2}r\theta^2$ (GNM bends lower teeth by up to `1.8 mm`, `13_COPY_THEN_REPAIR.md`). On a prognathic Orc mandible ($\kappa = r_{\text{orc}}/r_{\text{hum}} \approx 1.45$), the tip falls short by $(\kappa - 1) \approx 45\%$ and stretches rigid teeth/tusks by **`14.25 mm`** at extreme pose (Test 4)!
3. **Topological Void Error (Missing Jaw):** Animating unmasked triangles over a removed mandible pulls severed skin across empty space or drags intact contralateral jaw muscles backward.

### 3.2 Sumner–Popović Deformation Transfer + $SO(3)$ Parallel-Transport Conjugation

For each triangle $f = (v_0, v_1, v_2)$ with rest frame $\mathbf{V}_f = [\mathbf{v}_1 - \mathbf{v}_0,\; \mathbf{v}_2 - \mathbf{v}_0,\; \hat{\mathbf{n}}_f] \in \mathbb{R}^{3\times 3}$, define the source expression Jacobian and identity Jacobian:
$$\mathbf{F}_f^{\text{expr}} = \mathbf{V}_f^{\text{src,expr}}(\mathbf{V}_f^{\text{src,rest}})^{-1}, \qquad \mathbf{F}_f^{\text{id}} = \mathbf{V}_f^{\text{tgt,rest}}(\mathbf{V}_f^{\text{src,rest}})^{-1}.$$
Extract the closest proper local rotation via polar decomposition (SVD with $\det \mathbf{R} = +1$):
$$\mathbf{F}_f^{\text{id}} = \mathbf{R}_f^{\text{id}}\,\mathbf{S}_f^{\text{id}}, \qquad \mathbf{R}_f^{\text{id}} \in SO(3).$$
Instead of raw Sumner–Popović (2004), which leaves $\mathbf{F}_f^{\text{expr}}$ in the **source** coordinate frame, **conjugate into the target's local frame**:
$$\widetilde{\mathbf{F}}_f^{\text{expr}} = \mathbf{R}_f^{\text{id}}\,\mathbf{F}_f^{\text{expr}}\,(\mathbf{R}_f^{\text{id}})^\top.$$

**Three Exact Geometric Invariances:**
1. **Rigid Rotation Equivariance:** Under any target patch rotation $\mathbf{Q} \in SO(3)$, both the rotation axis $\hat{\boldsymbol{\omega}} \mapsto \mathbf{Q}\hat{\boldsymbol{\omega}}$ and the principal stretch tensor $\mathbf{S}_e \mapsto \mathbf{Q}\mathbf{S}_e\mathbf{Q}^\top$ rotate covariantly.
2. **Identity Preservation:** $\mathbf{F}_f^{\text{expr}} = \mathbf{I} \implies \widetilde{\mathbf{F}}_f^{\text{expr}} = \mathbf{I}$.
3. **Volume / Area Determinant Preservation:** $\det(\widetilde{\mathbf{F}}_f^{\text{expr}}) = \det(\mathbf{F}_f^{\text{expr}})$ (verified to **`2.22e-16`** in Test 4).

Target vertex positions $\mathbf{X}$ solve the **Screened Poisson** SPD system (factored **once per identity** via Cholesky/LDLT, solved per expression):
$$\min_{\mathbf{X}} \sum_{f \in \mathcal{F}} w_f A_f \left\|\nabla_f^{\text{tgt}}\mathbf{X} - \widetilde{\mathbf{F}}_f^{\text{expr}}\right\|_F^2 + \sum_{i \in \mathcal{A}} \gamma_i \|\mathbf{X}_i - \mathbf{X}_i^{\text{anchor}}\|_2^2,$$
yielding $(\mathbf{G}^\top \mathbf{W}\mathbf{G} + \boldsymbol{\Gamma})\mathbf{X} = \mathbf{G}^\top \mathbf{W}\widetilde{\mathbf{F}} + \boldsymbol{\Gamma}\mathbf{X}^{\text{anchor}}$.

**Verified Results (`verify_T12` Test 4 — 28° jaw open + 9 mm local lip curl):**

**(A) Pure $SO(3)$ Tilt Sweep ($S = \mathbf{I}$):**

| Tilt $\Delta\theta$ | Theory $2\sin(\Delta\theta/2)$ | Linear Addition | Raw Sumner–Popović | **$SO(3)$ Parallel Transport** | PT / Linear |
|---:|---:|---:|---:|---:|---:|
| `0°` | `0.0000` | `0.000 mm` | `0.980 mm` | **`0.980 mm`** | — |
| `15°` | `0.2611` | `5.287 mm` | `5.406 mm` | **`0.980 mm`** | **`0.185` (5.4× better)** |
| `25°` | `0.4329` | `8.768 mm` | `9.050 mm` | **`0.980 mm`** | **`0.112` (8.9× better)** |
| `35°` | `0.6014` | `12.181 mm` | `12.580 mm` | **`0.980 mm`** | **`0.080` (12.4× better)** |
| `45°` | `0.7654` | `15.502 mm` | `15.942 mm` | **`0.980 mm`** | **`0.063` (15.8× better)** |

$SO(3)$ parallel transport hits an **exact flat `0.980 mm` floor across every angle** (the tiny constant floor is solely the normal-direction component of curved-surface curl lost when projecting onto triangle tangent gradients).

**(B) Scale & Anisotropic Prognathism Discovery at $\Delta\theta = 35^\circ$:**

| Target Regime | Linear | Raw SP | Pure $SO(3)$ PT | **Hybrid (`SE(3)` hinge + `SO(3)` PT curl)** | Flips |
|---|---:|---:|---:|---:|---:|
| Isotropic scale `1.45·I` | `21.317 mm` | `18.773 mm` | **`1.372 mm` (15.5×!)** | — | `0` |
| **Anisotropic `diag(1.05, 1.05, 1.45)`** | `15.790 mm` | `17.403 mm` | `12.486 mm` | **`5.366 mm` (2.94× Lin / 3.24× SP)** | `0` |

> **Anisotropic Hinge-Shear Theorem (Why Rigid $SE(3)$ Must Be Split Out):** Across a smooth hinge transition band $\theta(y)$, $\partial_y(\mathbf{R}_x(\theta(y))(\mathbf{p}-\mathbf{p}_{\text{TMJ}}))$ contains the lever-arm shear term $\theta'(y)\,\mathbf{R}_x(\theta)(0, -(z-z_0), y-y_0)^\top$. When prognathism stretches $z$ by $\kappa = 1.45$ *without* stretching $y$ identically, pure Jacobian transport cannot synthesize the extra $\Delta\kappa \cdot \theta'(y)(z-z_0)$ shear! Factorizing the **exact rigid mandibular hinge $SE(3)$** first, then transporting only the **soft lip/cheek/brow residual** via $SO(3)$ parallel transport, solves both regimes cleanly with `0` flipped triangles.

### 3.3 Missing-Jaw Topological Masking (Homogeneous Neumann Free Boundary + Lie-Log Denervation)

When an analytic SDF boolean cut $\phi_{\text{cut}}(\mathbf{x}) < 0$ removes part of the mandible (e.g., shattered right hemibody), let $\mathcal{F}_{\text{alive}} = \{f : \min_{v \in f} \phi_{\text{cut}}(\mathbf{x}_v) \ge 0\}$.

1. **Zeroed energy on removed faces ($w_f = 0$ for $f \notin \mathcal{F}_{\text{alive}}$):** Imposes the exact **natural homogeneous Neumann boundary condition** $\partial_n \mathbf{X}\big|_{\partial\Omega_{\text{cut}}} = 0$, so severed skin moves stress-free instead of being ripped across empty space.
2. **Lie-log denervation attenuation across the severed rim:** Rather than linear matrix blending $(1-m)\mathbf{I} + m\mathbf{F}$ (which shrinks $\det$ and inverts elements), interpolate in polar + Lie-algebra space over a ramp $d_{\text{cut}} \in [0, 14\text{ mm}]$ ($m_f = \operatorname{smoothstep}(d_{\text{cut}} / 14)$):
   $$\mathbf{F}_f = \mathbf{R}_f \mathbf{S}_f \;\longmapsto\; \mathbf{F}_f^{\text{masked}} = \exp\!\big(m_f \log\mathbf{R}_f\big)\,\mathbf{V}_f \operatorname{diag}\!\big(\mathbf{s}_f^{m_f}\big)\mathbf{V}_f^\top, \qquad \det \mathbf{F}_f^{\text{masked}} > 0\text{ guaranteed.}$$
3. **Drop removed-bone anchors** (retaining only intact cranium/maxilla anchors) and render the exposed anatomical cross-section with a **capped SDF boolean volume** (skin rim → fat/muscle layer → severed trabecular bone/void), replacing triangle-hiding (*"Makes a hole, not a wound"*, `PROGRESS.md`).

**Verified (`verify_T12` Test 5 — 36/117 verts, 71/192 faces removed):**
- **Intact contralateral left jaw RMSE vs. healthy expression:** ghost-pinned `15.282 mm` → **Neumann masked `3.669 mm` (`4.17×` cleaner!)**.
- **Max edge stretch ratio on alive mesh:** intact ground-truth baseline `2.632×`, Neumann masked **`2.397×`** (zero excess rim tearing!).
- **Lie-log Jacobian health:** **`min det(F) = 1.0000`**, **`0` flipped alive triangles**, SPD condition number `6.3e3`.

### 3.4 Exact Coupling with Loft `lane02` Rigid $SE(3)$ Contact Stack (`0.116 ms` Live WGSL)

Because Poisson + hybrid transport bakes straight into standard `packed8` CSR expression deltas ([05_wave2_36exp_master_synthesis.md](../../2026-12-25_vera_gnm_strategy/05_wave2_36exp_master_synthesis.md) `lane04`: **`0.110 ms`/hero**, **`3.45 ms` for 100 unique orcs**), the entire non-human expression path runs at full framerate through Loft's unchanged `0.116 ms` live WGSL contact stack (`lane02`):

1. **Stage A — Exact `rigid_se3` Kabsch/Procrustes Snap (`0.020 ms`):** Fit $(\mathbf{R}_{\text{jaw}}, \mathbf{t}_{\text{jaw}}) \in SE(3)$ to lower mandibular anchors (teeth/gums/tusks) and upper maxilla / eyeballs. Verified in Test 4: tooth/tusk stretch drops from `14.25 mm` (linear) / `14.56 mm` (soft PT) to **`2.13e-14 mm` (`0.0000 mm` in `f32` GPU readback)**.
2. **Stage B — Cornea Eyelid Sliding LUT (`0.045 ms`):** Project eyelids onto the 64-float $R_{\text{ext}}(\theta)$ eyeball profile → `0` cornea pokes, `0.11 mm` blink seal.
3. **Stage C — Rank-16 Elastic Drape + Analytic `sdRoundCone` Tusk Clamp (`0.050 ms`):** Combine `lane09` geodesic lip-crest parting with analytic tusk clamping → **`0.0000 mm` tusk overlap** across neutral/snarl/smile/pucker!

---

## 4. Integration Blueprint for GNM + Loft + `skyrim_max` (`0 LOC in crates/`)

```mermaid
flowchart LR
    A["4-Way Identity<br/>(1) Regional Bone (Student-t)<br/>(2) Fat-Pad + Age Ptosis<br/>(3) Z2 Intrinsic Asymmetry<br/>(4) Compositional Feature Handles"] --> B["Diffeomorphic RK4 Story Stack<br/>(lane06: 0 flips, 6.6e-9 mm inv)<br/>+ Optional Missing-Jaw SDF Cut"]
    B --> C["Offline Expression Bake<br/>Hybrid SE(3) Jaw Hinge +<br/>SO(3) Parallel-Transport Poisson<br/>+ Lie-Log Neumann Mask"]
    C --> D["packed8_005 CSR Export<br/>(lane04: 3.68 MB/hero,<br/>3.45 ms for 100 unique orcs)"]
    D --> E["Live Loft GPU Runtime (0 LOC crates/)<br/>DQS Skin (lane11) + lane02 0.116 ms SE(3) Contact<br/>+ T04 Buckling Wrinkles + BioSkin"]
```

### Concrete Implementation Targets & Acceptance Gates

| Stage | Target Path (0 LOC `crates/`) | Quantitative Acceptance Gate |
|---|---|---|
| **1. Non-Average Human Sampler** (`skyrim_max` Shape 6) | `tools/loft-verify/gnm/identity_factors.py` (regional bone + fat/age + $\mathbb{Z}_2$ asym) | Landmark RMS **`≥ 1.5×`** clamped PCA; rigid-roll leakage **`< 0.01 mm`**; **blind 3-face ID check ≥ 90%** |
| **2. Compositional Orc/Elf Library** | `skyrim_max/frontier/features/{orc,elf,curse}.py` (multi-DoF handles, RK4) | Intra-orc species-centered cos **`≤ 0.0`**; pure feature pairwise dist **`> 60 mm`**; **`0` flipped tris** |
| **3. Hybrid Expression Baker** | `tools/loft-verify/gnm/transport_expr.py` (`SE(3)` + `SO(3)` PT + Neumann) | Tilt-sweep flatness **`< 1.5 mm`** ($0^\circ\text{–}45^\circ$); tooth/tusk stretch **`0.0000 mm`** post-`lane02`; intact side err **`< 4 mm`** on missing jaw |
| **4. Live Runtime & Crowd** | Existing `stdlib/motion/` + `lane02` + `lane04` + `lane09` + T04 | **`≤ 0.23 ms`** morph + contact total/hero (`packed8` + `lane02`); **`0`** cornea/tusk pokes |

---

## 5. Summary of Verified `float64` Suite ([verify_T12_identity_manifold.py](../scripts/verify_T12_identity_manifold.py))

| Test | Claim Verified | Key Quantitative Result | Status |
|---|---|---|---|
| **T1** | Concentration of measure, clamping & spectral decay ($d=253$) | $\|\mathbf{z}\|_2 = 15.885\pm 0.705$ (th: `15.890`); `44.8%` var lost at $c=1.5$; $r_{\text{eff}} = 5.14 \to 10.0$ | **PASS** |
| **T2** | Monolithic Orc dominance vs. 13-handle compositional features | Mono cos `0.8750` (th: `0.8794`), scalar `0.8648`, comp centered **`-0.1982`**, feat dist `0.0 → 87.9 mm` | **PASS** |
| **T3** | Regional Gram, $\mathbb{Z}_2$ orthogonality & fat/age independence | Gram off-diag `0.0134`; $\langle\mathbf{x}_s,\mathbf{x}_a\rangle_{\mathbf{M}} = 9.55\times 10^{-19}$; roll cleanup `0.000 mm`; skull drift `1.46e-14 mm` | **PASS** |
| **T4** | $SO(3)$ PT vs. Linear vs. Raw SP + Hybrid $SE(3)$ snap | Pure tilt flat `0.980 mm` (**12.4×–15.8×**); iso `1.45×`: `1.372 mm` (**15.5×**); aniso hybrid `5.366 mm`; tooth snap `2.13e-14 mm` | **PASS** |
| **T5** | Missing-jaw SDF cut + Neumann Poisson + Lie-log ramp | Left jaw RMSE `15.282 → 3.669 mm` (**4.17×**); `min det(F) = 1.0000`; `0` flips; no excess stretch (`2.397× ≤ 2.632×`) | **PASS** |
| **T6** | Compositional diffeomorphic RK4 story monoid | `0` flips both orders; reverse-RK4 inverse max **`6.62e-9 mm`**; non-commutativity max `3.205 mm` | **PASS** |

*Run command:* `uv run --no-project --with numpy python3 agent_notes/2026-12-26_frontier_theory_session/scripts/verify_T12_identity_manifold.py`

---

## References

- Sumner, R. W., & Popović, J. (2004). *Deformation Transfer for Triangle Meshes*. ACM TOG (SIGGRAPH).
- Neumann, T., Varanasi, K., Wenger, S., Wacker, M., Magnor, M., & Theobalt, C. (2013). *Sparse Localized Deformation Components*. ACM TOG (SIGGRAPH Asia).
- Google GNM v4 (2026). *Generative aNthropometric Model*, arXiv:2607.23687 (Apache 2.0).
- Loft internal reports: [02_gnm_mhr_openriglogic_integration.md](../../2026-12-25_vera_gnm_strategy/02_gnm_mhr_openriglogic_integration.md), [05_wave2_36exp_master_synthesis.md](../../2026-12-25_vera_gnm_strategy/05_wave2_36exp_master_synthesis.md), [T04_dynamic_wrinkles_bilayer_buckling.md](./T04_dynamic_wrinkles_bilayer_buckling.md).
- `skyrim_max` frontier notes: [08_ENGINE.md](../../../../../skyrim_max/frontier/08_ENGINE.md), [09_NOTES.md](../../../../../skyrim_max/frontier/09_NOTES.md), [13_COPY_THEN_REPAIR.md](../../../../../skyrim_max/frontier/13_COPY_THEN_REPAIR.md), [16_TRIPLE_A_MAP.md](../../../../../skyrim_max/frontier/16_TRIPLE_A_MAP.md), [17_HANDOFF.md](../../../../../skyrim_max/frontier/17_HANDOFF.md), [PROGRESS.md](../../../../../skyrim_max/frontier/PROGRESS.md).
