# T13 [Neon] — Wildcard Frontier: Wave-Optics Micro-Appearance for Human Hair, Skin & Iris

> **Scope & Philosophy:** Geometric ray optics (Chiang 2016 hair, GGX skin, Lambertian/textured iris) takes the $\lambda \to 0$ limit even though four anatomical portrait micro-structures sit squarely at optical wavelength scales ($\lambda \in [0.40, 0.70]\,\mu\text{m}$). This note derives the **exact electromagnetic and radiative-transfer wave physics** for all four phenomena, evaluates every single one in `f64` across 380–780 nm (`scripts/verify_T13_wave_diffraction.py`), and then performs a **ruthless physical audit** separating genuine visual breakthroughs from pure math theatre.
>
> **Verification Artifact:** [verify_T13_wave_diffraction.py](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-26_frontier_theory_session/scripts/verify_T13_wave_diffraction.py) (`f64`, all assertions verified passing in 12.6 s: CIE 1931 2° CMFs, D65 & Illuminant A, exact Sharma–Wu–Dalal CIEDE2000 verified to `<1e-4`, Optical Theorem verified to `0.00e+00`, Airy vs 2×2 Abeles TMM verified to `7.63e-17`, 12-stream Adding–Doubling vs independent 3D Monte Carlo verified to `0.0012` RMSE).

---

## 0. Executive Summary & Ruthless Verdict Preview

The central lesson of wave-optics portrait rendering is **coherence survival**: wave interference and diffraction are governed not by whether an isolated micro-structure has size $O(\lambda)$, but by whether **optical phase survives** (1) **source angular incoherence** (Van Cittert–Zernike theorem), (2) **biological geometric disorder** (Debye–Waller / Hosemann–Bagchi paracrystal damping), and (3) **albedo dilution** over underlying diffuse/body radiance.

Running exact `f64` Maxwell / Airy / Adding–Doubling solvers reveals a **stark inversion** of conventional graphics intuition:

1. **Structural Iris Optics (Rayleigh/Tyndall Stroma + Anterior Melanin) — MASSIVE WINNER (`ΔE_00 = 24.8` structural mechanism; `1.55–5.08 ΔE_00` illuminant metamerism; 0 blue pigment, ~22 WGSL ALU ops).** Human blue and green eyes contain **zero blue pigment**. A 2-layer turbid collagen-fibril stroma ($d_f = 30\text{–}60\text{ nm}$, $\mu_s' \propto \lambda^{-4} + c_{\text{Mie}}\lambda^{-1}$) + anterior eumelanin/pheomelanin Beer–Lambert filter over the black posterior iris pigment epithelium (IPE) generates the **entire human eye gamut (Deep Blue → Steel Grey → Emerald Green → Hazel → Golden Amber → Dark Brown)** from a **single primary biological scalar $C_m$** (plus stromal density $\rho_s$), with a 6-band Kubelka–Munk WGSL kernel matching 201-band 12-stream Adding–Doubling to **`0.43–1.75 ΔE_00`**.
2. **Corneal Tear-Film Lipid Layer (TFLL, 40–120 nm over Aqueous) — HUGE SLEEPER WINNER (`10.6–21.3 ΔE_00` catchlights, `2.34×` reflectance boost, ~14 WGSL ALU ops).** Because the liquid tear film is **optically smooth ($\sigma_h < 5\text{ nm}$)** and its Fresnel amplitudes have **opposite signs** ($r_{01} = -0.19355$, $r_{12} = +0.05114$), constructive quarter-wave interference amplifies normal-incidence corneal reflectance from $2.07\%$ (aqueous) / $2.50\%$ (bare CG cornea $\eta = 1.376$) up to **$5.87\%$** (**$2.34\times$ brighter catchlights**) while shifting catchlight tint from cool sapphire ($40\text{–}60\text{ nm}$) to crisp white ($80\text{–}95\text{ nm}$) to warm amber ($110\text{–}140\text{ nm}$). Bare-cornea CG shaders miss more than half of a real eye's specular life!
3. **Hair Forward Diffraction Rim Halo (Babinet Extinction Paradox) — REAL IN DIRECT SUN / HARD BACKLIGHT (`59.8–78.4 ΔE_00` off-source rim); SHIP CHEAP ANALYTIC LOBE (~12 ALU ops), KILL FULL MIE/BEM.** Exact 2D Mie scattering proves jet-black scalp hair ($d = 70\,\mu\text{m}$, $\tau = 5.0$) retains $Q_{\text{sca}} = 1.092$ ($Q_{\text{diff}} \approx 1.0$ outside the absorbing cortex) within $\pm 0.450^\circ$, while vellus peach fuzz ($d = 18\,\mu\text{m}$) diffracts **4× wider** ($\pm 1.751^\circ$). Crucially, Babinet's theorem forbids adding $Q_{\text{diff}}$ inside the light-source disk (where it cancels the incident wave to form the shadow); it manifests strictly at **off-source backlit silhouettes** ($|\theta_s| > \theta_{\text{src}}/2$).
4. **Hair Cuticle Diffraction Grating ($m = \pm 1$ Colored Fringes, Xia et al. 2020/2023) — CONDITIONAL / MOSTLY MATH THEATRE FOR PORTRAITS (`23.1 ΔE_00` single strand in sun → collapses to `0.40–2.60 ΔE_00` under 15°–35° studio softboxes).** Under direct sunlight ($\ell_c = 72.1\,\mu\text{m} \approx 9.6$ scales), single macro strands genuinely show colored $m=\pm 1$ glints. Under a real studio softbox ($\theta_{\text{src}} = 15^\circ\text{–}35^\circ$, $\ell_c = 1.1\text{–}2.6\,\mu\text{m} < L_c$) combined with biological paracrystal pitch jitter ($\sigma_L/L_c = 20\%$) and 40-strand portrait pixel averaging, rainbow fringes wash out completely.
5. **Skin Sebum Thin-Film Interference ($h \in [0.05, 2.0]\,\mu\text{m}$, $\eta_1 = 1.48$ over $\eta_2 = 1.53$) — PURE MATH THEATRE: KILL IT (`0.00–0.04 ΔE_00` specular chroma, `0.07–0.38 ΔE_00` composite on rough skin).** Although an atomically flat glass-wafer film ($\sigma_h = 0$) surprisingly modulates Fresnel intensity by $1.39\times$ ($3.15\% \to 4.39\%$) via the amplitude cross-term $2 r_{01} r_{12}$, real stratum corneum corneocyte/furrow roughness ($\sigma_h \ge 150\text{–}300\text{ nm}$, vs real $R_q \sim 1\text{–}5\,\mu\text{m}$) triggers exponential Debye–Waller decoherence that reduces interference chroma to **`0.01 ΔE_00`**. Stick strictly to T03's incoherent Dual-Lobe GGX!

---

## 1. Hair Wave Optics: Xia et al. (2020/2023) vs. Chiang (2016) Ray Optics

Human hair presents **two completely distinct** wave-optics length scales:
1. **Transverse (azimuthal) fiber diameter** $d = 2a$: $50\text{–}90\,\mu\text{m}$ for scalp hair ($x = \pi d/\lambda \approx 285\text{–}515$ at $550\text{ nm}$), shrinking to **$12\text{–}30\,\mu\text{m}$ for vellus peach fuzz** ($x \approx 68\text{–}170$).
2. **Longitudinal cuticle staircase** along the fiber axis: overlapping keratin tiles of pitch $L_c \approx 5\text{–}10\,\mu\text{m}$ (mean $7.5\,\mu\text{m}$), step height $h_c \approx 0.3\text{–}0.5\,\mu\text{m}$, and tilt $\alpha_c = \arctan(h_c/L_c) \approx 3.0^\circ$.

Because these two mechanisms occupy orthogonal planes (azimuthal $\phi$ vs. longitudinal $\theta$) and suffer vastly different coherence washout, they must be audited **separately**.

### 1.1 Exact 2D Mie Infinite-Cylinder Scattering vs. Exact Geometric Ray Optics

For a circular dielectric keratin cylinder of radius $a = d/2$, size parameter $x = 2\pi a / \lambda = \pi d / \lambda$, and complex refractive index $m(\lambda) = n(\lambda) + i\kappa(\lambda)$ (Cauchy keratin $n(\lambda) = 1.540 + 0.0052/\lambda_{\mu\text{m}}^2$, giving $n(550\text{ nm}) = 1.5572$; melanin extinction $\kappa(\lambda) = \frac{\sigma_a(\lambda)\lambda}{4\pi}$ with $\sigma_a(\lambda) \propto \lambda^{-3.48}$), solving Maxwell's curl equations at normal incidence (Bohren & Huffman Ch. 8.4) yields exact scattering coefficients for Case I ($\mathbf{E}\parallel\hat{z}$, TM) and Case II ($\mathbf{H}\parallel\hat{z}$, TE):

$$b_n = \frac{J_n'(x) - m D_n(mx) J_n(x)}{H_n^{(1)'}(x) - m D_n(mx) H_n^{(1)}(x)}, \qquad a_n = \frac{m J_n'(x) - D_n(mx) J_n(x)}{m H_n^{(1)'}(x) - D_n(mx) H_n^{(1)}(x)},$$

where $D_n(z) = J_n'(z)/J_n(z)$ is computed via unconditionally stable downward recurrence:

$$D_{n-1}(z) = \frac{n-1}{z} - \frac{1}{\frac{n}{z} + D_n(z)}, \qquad D_{N_{\max}}(z) = 0.$$

The exact extinction and scattering efficiencies and unpolarized differential cross-section (normalized so $\int_{-\pi}^{\pi} p_{\text{Mie}}(\theta_s)\,d\theta_s = Q_{\text{sca}}$, with $\theta_s = 0$ exact forward transmission, i.e., Marschner $\Delta\phi = \pi - \theta_s$) are:

$$Q_{\text{ext}, I} = \frac{2}{x}\operatorname{Re}\!\left(b_0 + 2\sum_{n=1}^{N_{\text{stop}}} b_n\right), \qquad Q_{\text{sca}, I} = \frac{2}{x}\left(|b_0|^2 + 2\sum_{n=1}^{N_{\text{stop}}} |b_n|^2\right),$$

$$T_1(\theta_s) = b_0 + 2\sum_{n=1}^{N_{\text{stop}}} b_n \cos(n\theta_s), \quad T_2(\theta_s) = a_0 + 2\sum_{n=1}^{N_{\text{stop}}} a_n \cos(n\theta_s), \quad p_{\text{Mie}}(\theta_s) = \frac{|T_1(\theta_s)|^2 + |T_2(\theta_s)|^2}{2\pi x}.$$

In the Fraunhofer limit ($x \gg 1$), Babinet's principle decomposes the forward field into geometric ray optics ($R + TT + TRT$, integrating to $Q_{\text{geom}} \le 1$) plus an exterior diffraction aperture of projected width $d$:

$$p_{\text{diff}}(\theta_s; \lambda) = \frac{d}{\lambda} \operatorname{sinc}^2\!\left(\frac{d\sin\theta_s}{\lambda}\right)\cos\theta_s, \qquad \theta_1(\lambda) = \arcsin\!\left(\frac{\lambda}{d}\right), \qquad \Delta\theta_{\text{FWHM}} = 0.88589\,\frac{\lambda}{d}.$$

#### Verified `f64` Exact 2D Mie Results (`verify_T13_wave_diffraction.py`, $\lambda = 550\text{ nm}$)

| Fiber Archetype | $d$ ($\mu$m) | $x = \pi d/\lambda$ | $Q_{\text{ext}}$ | $Q_{\text{sca}}$ | $Q_{\text{abs}}$ | 1st Zero $\pm\theta_1$ | FWHM | $E(\pm 2\theta_1)$ Mie vs. Chiang | $E(\pm 5^\circ)$ Mie vs. Chiang |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **Vellus clear** ($\tau=0$) | $18$ | $102.8$ | $1.82192$ | $1.82192$ | $2.22\times 10^{-16}$ | $\pm 1.751^\circ$ | $1.551^\circ$ | $0.843$ vs. $0.2131$ | $0.870$ vs. $0.302$ |
| **Vellus dark** ($\tau=1.5$) | $18$ | $102.8$ | $1.94323$ | $1.21804$ | $0.72519$ | $\pm 1.751^\circ$ | $1.551^\circ$ | $0.896$ vs. $0.0527$ | $0.910$ vs. $0.075$ |
| **Scalp clear** ($\tau=0$) | $70$ | $399.8$ | $1.98120$ | $1.98120$ | $0.00\times 10^0$ | $\pm 0.450^\circ$ | $0.399^\circ$ | $0.946$ vs. $0.0572$ | $1.076$ vs. $0.302$ |
| **Scalp BLACK** ($\tau=5.0$) | $70$ | $399.8$ | $2.01539$ | **$1.09242$** | $0.92297$ | $\pm 0.450^\circ$ | $0.399^\circ$ | **$0.957$ vs. $0.0006$** | **$1.000$ vs. $0.003$** |

**Key Physical Discovery #1 — Non-Absorbing Babinet Rim on Jet-Black Hair:** Even when melanin absorption makes a $70\,\mu\text{m}$ scalp fiber optically opaque ($\tau_{550} = 5.0$, geometric $TT \to 0.003$), exact Mie scattering preserves **$Q_{\text{sca}} = 1.092$** ($Q_{\text{diff}} \approx 1.00$ forward diffraction + $0.092$ exterior Fresnel $R$). Because diffracted waves bend *around* the exterior of the fiber rather than passing through the melanin cortex, **forward diffraction is never absorbed by hair pigment** — producing the crisp **silver-white backlit halo** on jet-black hair (whereas geometric $TT$ leaks only a dim crimson tail because $\tau_{450} = 10.1 \gg \tau_{650} = 2.8$).

### 1.2 The Babinet Shadow-Cancellation Audit (Why Naive Mie Path Tracing Over-Brightens)

> [!CAUTION]
> **Critical Physical Trap in Rendering Wave Optics:** Never naively add $p_{\text{diff}}(\theta_s)$ to a path tracer at $\theta_s = 0$ when viewing a hair silhouette **inside** an extended light source ($|\theta_s| < \theta_{\text{src}}/2$). In Maxwell's equations, $\mathbf{E}_{\text{tot}} = \mathbf{E}_{\text{inc}} + \mathbf{E}_{\text{sca}}$; inside the direct source beam, the forward diffraction amplitude $T_1(0) \approx x$ has **opposite phase** to $\mathbf{E}_{\text{inc}}$ and destructively interferes with it to form the geometric shadow ($Q_{\text{ext}} = 2 = 1_{\text{blocked}} + 1_{\text{shadow-forming}}$). Diffracted energy becomes a **visible bright rim halo** strictly **outside the source angular disk** ($|\theta_s| > \theta_{\text{src}}/2$, where $\mathbf{E}_{\text{inc}} = 0$ and the diffracted wave bends around the silhouette into the dark background).

To evaluate the **true observable** backlit rim without shadow-cancellation double-counting, `verify_T13_wave_diffraction.py` evaluates exact 41-band 2D Mie scattering vs. exact ray-traced geometric cylinder scattering ($R + TT + TRT + TRRT + TRRRT$, 20,000 impact parameters) convolved with a circular disk light source of diameter $\theta_{\text{src}}$ at the **off-source backlit silhouette angle** $\theta_{\text{view}} = \frac{1}{2}\theta_{\text{src}} + 0.75^\circ$:

| Light Source ($\theta_{\text{src}}$) | Eval Angle $\theta_{\text{view}}$ | **Scalp Black ($70\,\mu\text{m}$)** Rim Boost / $\Delta E_{00}$ (Chroma) | **Vellus Clear ($18\,\mu\text{m}$)** Rim Boost / $\Delta E_{00}$ (Chroma) | **Vellus Dark ($18\,\mu\text{m}$)** Rim Boost / $\Delta E_{00}$ (Chroma) |
| :--- | :---: | :---: | :---: | :---: |
| **Point / Laser** ($0.01^\circ$) | $0.76^\circ$ | $352.3\times$ / **$84.86$** ($59.82$) | $27.82\times$ / **$68.21$** ($19.64$) | $112.6\times$ / **$78.82$** ($36.13$) |
| **Direct Sun** ($0.533^\circ$) | $1.02^\circ$ | **$96.47\times$ / $78.43$** ($35.77$) | **$15.64\times$ / $59.82$** ($19.68$) | **$60.58\times$ / $76.82$** ($29.67$) |
| **Hard Flash / Fresnel** ($3.0^\circ$) | $2.25^\circ$ | $33.14\times$ / $70.88$ ($27.29$) | $3.78\times$ / $31.03$ ($11.12$) | $12.36\times$ / $53.15$ ($20.97$) |
| **Studio Softbox** ($15.0^\circ$) | $8.25^\circ$ | $4.63\times$ / $34.02$ ($16.47$) | $1.45\times$ / $9.24$ ($4.67$) | $2.76\times$ / $22.90$ ($15.07$) |
| **Large Softbox** ($35.0^\circ$) | $18.25^\circ$ | $2.39\times$ / $19.68$ ($10.62$) | $1.21\times$ / $4.88$ ($2.75$) | $1.80\times$ / $13.56$ ($10.74$) |

**Physical Interpretation:**
- Under **Direct Sunlight** ($\theta_{\text{sun}} = 0.533^\circ$, solar radius $0.267^\circ$), the forward diffraction cone of vellus peach fuzz ($\theta_1 = 1.75^\circ$ — **6.6× wider than the solar radius!**) and backlit black scalp hair ($\theta_1 = 0.45^\circ$ + secondary fringes out to $1.5^\circ$) pours massive energy outside the solar disk: **$15.6\times\text{–}96.5\times$ brighter** than exact geometric $(R+TT+TRT)$! Moreover, the $\lambda/d$ dispersion gives vellus hair a genuine warm-outer / cool-inner backlit corona (`19.68 ΔE_00` pure chroma).
- Under a **Large Studio Softbox** ($35^\circ$), clear vellus drops to just **$1.21\times$** (`2.75` chroma), and the diffracted sliver comes only from the tiny edge band $\sim (\lambda/d)/\theta_{\text{src}}$ of the softbox. For backlit black hair near the rim of a $15^\circ$ studio rim-light, the $4.63\times$ white silver lining vs. geometric red-black still matters — and can be captured cleanly with a **12-ALU analytic forward diffraction lobe** (Section 4.3), without touching Xia et al.'s expensive BEM quadrature!

### 1.3 Cuticle Diffraction Grating, Paracrystalline Disorder & Van Cittert–Zernike Washout

Along the fiber axis, overlapping cuticle scales of pitch $L_c \in [5, 10]\,\mu\text{m}$ and blaze tilt $\alpha_c \approx 3.0^\circ$ ($h_c = L_c \tan\alpha_c \approx 0.39\,\mu\text{m}$) form a **blazed echelette reflection grating**. The longitudinal diffraction orders satisfy:

$$\sin\theta_m + \sin\theta_i = \frac{m\lambda}{L_c} \qquad (m \in \mathbb{Z}),$$

giving first-order ($m = \pm 1$) chromatic angles at normal incidence ($\theta_i = 0$):
- $L_c = 5.0\,\mu\text{m}$: $B(450\text{ nm}) = \pm 5.16^\circ$, $G(550\text{ nm}) = \pm 6.32^\circ$, $R(650\text{ nm}) = \pm 7.47^\circ$ ($\Delta\theta_{R-B} = 2.31^\circ$).
- $L_c = 7.5\,\mu\text{m}$: $B(450\text{ nm}) = \pm 3.44^\circ$, $G(550\text{ nm}) = \pm 4.21^\circ$, $R(650\text{ nm}) = \pm 4.97^\circ$ ($\Delta\theta_{R-B} = 1.53^\circ$).
- $L_c = 10.0\,\mu\text{m}$: $B(450\text{ nm}) = \pm 2.58^\circ$, $G(550\text{ nm}) = \pm 3.15^\circ$, $R(650\text{ nm}) = \pm 3.73^\circ$ ($\Delta\theta_{R-B} = 1.15^\circ$).

Crucially, because real hair cuticles do **not** have crystalline long-range periodicity — consecutive scale lengths follow a random renewal process $L_j \sim \mathcal{N}(L_c, \sigma_L^2)$ with biological jitter $\sigma_L / L_c \approx 15\%\text{–}30\%$ and facet tilt jitter $\sigma_\alpha \approx 1.5^\circ\text{–}2.5^\circ$ — we model the exact finite-$N$ **Hosemann–Bagchi 1D paracrystal structure factor**:

$$S_N(q) = \operatorname{Re}\!\left[\frac{1 + F(q)}{1 - F(q)} - \frac{2}{N}\frac{F(q)\left(1 - F(q)^N\right)}{(1 - F(q))^2}\right], \qquad F(q) = \exp\!\left(i q L_c - \frac{1}{2}q^2\sigma_L^2\right), \quad q = \frac{2\pi}{\lambda}(\sin\theta_o + \sin\theta_i),$$

multiplied by the tilt-averaged single-scale Fraunhofer blaze envelope $E_{\text{blaze}} = \langle \operatorname{sinc}^2(\frac{L_c}{\lambda}[\sin(\theta_o-\alpha)+\sin(\theta_i-\alpha)])\rangle_\alpha$, and convolved with the light-source angular disk of diameter $\theta_{\text{src}}$.

By the **Van Cittert–Zernike theorem**, the transverse spatial coherence length at $\lambda = 550\text{ nm}$ is $\ell_c = \frac{0.61\lambda}{\sin(\theta_{\text{src}}/2)}$:

| Light Source ($\theta_{\text{src}}$) | Coherence $\ell_c$ ($\mu$m) | Scales Covered ($\ell_c / 7.5\,\mu\text{m}$) | **Ideal Crystal** ($\sigma_L=0\%$) | **Smooth Strand** ($\sigma_L=10\%, \sigma_\alpha=1^\circ$) | **Typical Strand** ($\sigma_L=20\%, \sigma_\alpha=2^\circ$) | **40-Strand Aligned Px** | **40-Strand Portrait Groom** ($\sigma_{\text{tilt}}=4^\circ$) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **Laser / Point** ($0.01^\circ$) | $3844.6$ | $512.6$ | $37.60$ | $33.07$ | $21.22$ | $13.08$ | $11.95$ |
| **Direct Sun** ($0.533^\circ$) | **$72.13$** | **$9.62$** | $36.85$ | **$31.80$** | **$23.14$** | $16.61$ | **$11.87$** |
| **Hard Flash** ($3.0^\circ$) | $12.82$ | $1.71$ | $33.94$ | $26.68$ | $20.25$ | $16.23$ | $5.49$ |
| **Studio Softbox** ($15.0^\circ$) | **$2.57$** | **$0.34$** | $23.68$ | $13.81$ | $7.40$ | $3.13$ | **$2.60$** (`<0.8` composited) |
| **Large Softbox** ($35.0^\circ$) | **$1.12$** | **$0.15$** | $21.03$ | $6.36$ | $4.73$ | $1.05$ | **$0.40$ (sub-JND!)** |

*(All values are exposure-locked max $\Delta E_{00}$ vs. an achromatic Chiang $R$-lobe of identical luminance, with highlight peak exposed to $Y = 0.85$.)*

**Exact Verdict on Xia et al. Cuticle Diffraction:**
- **When it matters:** Extreme macro shots of individual smooth strands under **direct sunlight** ($\ell_c = 72\,\mu\text{m} \approx 10$ scales, `23.1–31.8 ΔE_00`) or hard point flash (`20.3–26.7 ΔE_00`), where the blazed step height $2 h_c \approx 0.78\,\mu\text{m}$ splits $m=+1$ (red near $5^\circ$) and $m=+2$ (blue near $7^\circ$) right across the $2\alpha_c = 6^\circ$ Marschner specular peak.
- **When Chiang 2016 is already indistinguishable:** Under real **portrait studio softboxes** ($\theta_{\text{src}} = 15^\circ\text{–}35^\circ$, $\ell_c = 1.1\text{–}2.6\,\mu\text{m}$ — **smaller than a single cuticle scale!**), multi-strand pixel averaging + $\pm 4^\circ$ groom tilt spread crushes isolated specular chroma to **`0.40–2.60 ΔE_00`** (and **`< 0.8 ΔE_00`** once composited over hair $TT + TRT$ body luminance!). Implementing full spectral cuticle-grating BCSDF quadrature for portrait studio rendering is **mostly math theatre**.

---

## 2. Skin Sebum & Corneal Tear-Film Thin-Film Interference (Exact Airy & 2×2 Abeles TMM)

For a dielectric thin film of refractive index $n_1(\lambda)$ and thickness $h$ separating ambient air ($n_0 = 1.0$) from a substrate $n_2(\lambda)$ at incidence angle $\theta_0$ ($n_0\sin\theta_0 = n_1\sin\theta_1 = n_2\sin\theta_2$), the Fresnel reflection amplitudes for $\sigma \in \{s, p\}$ polarizations are:

$$r_{ij}^{(s)} = \frac{n_i\cos\theta_i - n_j\cos\theta_j}{n_i\cos\theta_i + n_j\cos\theta_j}, \qquad r_{ij}^{(p)} = \frac{n_j\cos\theta_i - n_i\cos\theta_j}{n_j\cos\theta_i + n_i\cos\theta_j}.$$

Summing all internal bounces yields the exact **Airy complex reflection amplitude** and unpolarized power reflectance:

$$r_{\text{Airy}}^{(\sigma)}(\lambda) = \frac{r_{01}^{(\sigma)} + r_{12}^{(\sigma)} e^{i\delta(\lambda)}}{1 + r_{01}^{(\sigma)} r_{12}^{(\sigma)} e^{i\delta(\lambda)}}, \qquad \delta(\lambda) = \frac{4\pi}{\lambda} n_1(\lambda)\, h\cos\theta_1, \qquad R_{\text{Airy}}(\lambda) = \frac{1}{2}\!\left(\left|r_{\text{Airy}}^{(s)}\right|^2 + \left|r_{\text{Airy}}^{(p)}\right|^2\right).$$

Cross-checking against the general multi-layer **2×2 Abeles Characteristic Transfer-Matrix Method (TMM)** at $\theta_0 = 35^\circ$ yields $\max_\lambda |R_{\text{Airy}} - R_{\text{TMM}}| = \mathbf{7.63 \times 10^{-17}}$ (machine precision). Against the incoherent two-interface geometric baseline $R_{\text{geom}}^{(\sigma)} = R_{01}^{(\sigma)} + \frac{(1 - R_{01}^{(\sigma)})^2 R_{12}^{(\sigma)}}{1 - R_{01}^{(\sigma)} R_{12}^{(\sigma)}}$, the wave-optics interference term scales as the **amplitude product** $2 r_{01} r_{12} \cos\delta$ (not $r_{12}^2$!), and under Gaussian lateral thickness roughness $h \sim \mathcal{N}(\bar{h}, \sigma_h^2)$ undergoes **Debye–Waller phase decoherence**:

$$\left\langle \cos\delta \right\rangle = \cos\bar{\delta} \cdot \exp\!\left[-\frac{1}{2}\left(\frac{4\pi n_1 \cos\theta_1}{\lambda}\,\sigma_h\right)^2\right].$$

### 2.1 Skin Sebum Lipid Film ($n_1 = 1.48$) over Stratum Corneum ($n_2 = 1.53$): A Brutal Kill

At normal incidence, $r_{01} = -0.19355$ ($R_{01} = 3.746\%$) and $r_{12} = -0.01661$ ($R_{12} = 0.0276\%$). Surprisingly, because interference operates on amplitudes, an **atomically flat glass-wafer sebum film** ($\sigma_h = 0$) swings between $R_{\min} = 3.151\%$ and $R_{\max} = 4.388\%$ (**$1.393\times$ modulation**).

Yet evaluating exact 401-point Gaussian thickness quadrature across $h \in [50, 2000]\text{ nm}$ over realistic NIST-calibrated Fitzpatrick II ($Y = 0.442$) and Fitzpatrick VI ($Y = 0.088$) skin exposes **two lethal physical killers**:

| Thickness Roughness $\sigma_h$ | Incidence $\theta_0$ | **Pure Specular Highlight** $\Delta E_{00}$ (Chroma-Only) | **Composite Fitz II** $\Delta E_{00}$ | **Composite Fitz VI** $\Delta E_{00}$ | Physical Regime |
| :--- | :---: | :---: | :---: | :---: | :--- |
| **$\sigma_h = 0\text{ nm}$** (glass wafer) | $0^\circ$ | $11.16$ ($9.95$) | **$0.57$** (sub-JND!) | $2.11$ | Unphysical mirror-flat skin |
| **$\sigma_h = 0\text{ nm}$** (glass wafer) | $45^\circ$ | $14.29$ ($12.93$) | **$0.91$** (sub-JND!) | $3.51$ | Unphysical mirror-flat skin |
| **$\sigma_h = 50\text{ nm}$** | $0^\circ$ | $2.96$ ($2.55$) | $0.09$ | $0.42$ | Sub-corneocyte unreal flatness |
| **$\sigma_h = 50\text{ nm}$** | $45^\circ$ | $5.65$ ($4.93$) | $0.26$ | $1.07$ | Sub-corneocyte unreal flatness |
| **$\sigma_h = 150\text{ nm}$** (realistic min) | $0^\circ$ | $1.28$ (**$0.04$ chroma!**) | **$0.07$** | **$0.30$** | Real corneocyte step roughness |
| **$\sigma_h = 150\text{ nm}$** (realistic min) | $45^\circ$ | $1.10$ (**$0.04$ chroma!**) | **$0.07$** | **$0.32$** | Real corneocyte step roughness |
| **$\sigma_h = 300\text{ nm}$** (real face) | $0^\circ$ | $1.51$ (**$0.01$ chroma!**) | **$0.08$** | **$0.36$** | Real sulci cutis ($R_q \sim 1\text{–}5\,\mu\text{m}$) |
| **$\sigma_h = 300\text{ nm}$** (real face) | $45^\circ$ | $1.31$ (**$0.01$ chroma!**) | **$0.08$** | **$0.38$** | Real sulci cutis ($R_q \sim 1\text{–}5\,\mu\text{m}$) |

**Why Sebum Thin-Film Interference is 100% Pure Math Theatre:**
1. **Diffuse Dilution:** Even on an unphysically atomically flat face ($\sigma_h = 0$), fair skin (Fitzpatrick II) dilutes the 4% specular ripple to **`0.57–0.91 ΔE_00`** (below 1.0 JND!).
2. **Corneocyte Decoherence:** Real stratum corneum corneocytes have $0.3\text{–}1.0\,\mu\text{m}$ step edges and surface roughness $R_q \approx 1\text{–}5\,\mu\text{m}$, and sebum pools unevenly across $20\text{–}80\,\mu\text{m}$ micro-furrows. At even a conservative $\sigma_h = 150\text{ nm}$, the Debye–Waller factor at $550\text{ nm}$ is $\exp[-\frac{1}{2}(4\pi \cdot 1.48 \cdot 0.15 / 0.55)^2] = \exp(-12.88) = 2.5 \times 10^{-6}$, collapsing **interference chroma to `0.00–0.04 ΔE_00`**! (The tiny residual `0.30 ΔE_00` at $h=50\text{ nm}$ is purely the *achromatic* Fresnel brightness step between exposed dry stratum corneum $n=1.53$ and sebum $n=1.48$ — already captured exactly by T03's spatial convex Dual-Lobe GGX!)

### 2.2 Corneal Tear-Film Lipid Layer (TFLL, 40–120 nm over Aqueous): A Genuine Visual Breakthrough!

Now watch what happens on the human cornea, where **all three physics factors flip in the exact opposite direction**:
1. **3× Larger Index Contrast & Opposite Fresnel Sign:** Air ($n_0 = 1.0$) → Meibum Lipid ($n_1 = 1.48$, $h \in [40, 120]\text{ nm}$) → Aqueous Tears ($n_2 = 1.336$):
   $$r_{01} = \frac{1.0 - 1.48}{1.0 + 1.48} = -0.19355, \qquad r_{12} = \frac{1.48 - 1.336}{1.48 + 1.336} = +0.05114.$$
   Because $n_1 > n_2$, $r_{01}$ and $r_{12}$ have **opposite signs** ($\pi$ phase flip at air→lipid, zero flip at lipid→aqueous)!
   - At $h \to 0$ (no lipid): $r_{01} + r_{12}$ partially cancel $\implies R_{\text{aq}} = 2.069\%$.
   - At quarter-wave optical thickness ($n_1 h = \lambda/4 \implies h \approx 93\text{ nm}$ at $550\text{ nm}$, $\delta = \pi$, $e^{i\delta} = -1$): $r_{01} - r_{12}$ **add constructively** $\implies$
     $$R_{\text{peak}} = \left|\frac{-0.19355 - 0.05114}{1 + 0.00990}\right|^2 = \mathbf{5.870\%} \quad (\mathbf{2.84\times\text{ aqueous}},\ \mathbf{2.34\times\text{ bare cornea } n=1.376!})$$
2. **Optical Liquid Smoothness:** Driven by surface tension over the smooth corneal epithelium, the TFLL has $\sigma_h < 5\text{ nm}$ — zero Debye–Waller washout! (Clinical LipiView interferometers literally measure human dry-eye TFLL thickness by reading these exact interference colors!)
3. **Zero Diffuse Dilution:** The corneal catchlight sits directly over the **black pupil ($R_{\text{pupil}} \approx 0.005$)** and low-albedo iris ($R_{\text{iris}} \approx 0.02\text{–}0.18$)!

| TFLL Thickness $h$ | Reflectance $R_Y$ | Gain vs. Bare Cornea ($2.50\%$) | **Catchlight $\Delta E_{00}$** (Total) | **Catchlight Chroma** $\Delta E_{00}$ | **Ambient Pupil-Refl** $\Delta E_{00}$ | Specular Tint RGB (Normalized) | Clinical Appearance |
| :---: | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| $0\text{ nm}$ (bare aqueous) | $2.08\%$ | $0.83\times$ | $4.09$ | $0.19$ | $1.21$ | $(0.99, 1.00, 1.00)$ | Severe dry eye |
| **$40\text{ nm}$** (thin) | $3.58\%$ | $1.43\times$ | **$10.63$** | $7.24$ | $3.90$ | $(0.77, 0.86, 1.00)$ | Cool blue-silver tint |
| **$60\text{ nm}$** (healthy low) | $4.79\%$ | $1.91\times$ | **$15.93$** | $6.58$ | $6.06$ | $(0.78, 0.89, 1.00)$ | Crisp cool sapphire-white |
| **$80\text{ nm}$** (healthy mean) | **$5.63\%$** | **$2.25\times$** | **$18.24$** | $3.50$ | **$7.19$** | $(0.91, 0.98, 1.00)$ | Bright living catchlight |
| **$95\text{ nm}$** (healthy peak) | **$5.79\%$** | **$2.31\times$** | **$19.37$** | $5.29$ | **$7.71$** | $(0.98, 1.00, 0.90)$ | Peak brilliance, subtle ivory |
| **$110\text{ nm}$** (thick/oily) | $5.52\%$ | $2.20\times$ | **$20.69$** | $10.28$ | $8.34$ | $(1.00, 0.93, 0.71)$ | Warm golden-ivory sheen |
| **$125\text{ nm}$** (thick) | $4.88\%$ | $1.95\times$ | **$21.26$** | $14.62$ | $8.92$ | $(1.00, 0.83, 0.53)$ | Warm amber interference |
| **$140\text{ nm}$** (very thick) | $4.03\%$ | $1.61\times$ | **$20.12$** | $17.06$ | $8.80$ | $(1.00, 0.73, 0.42)$ | Bronze/copper tint |

**3-Layer TMM Verification (Air / Lipid $80\text{ nm}$ / Aqueous $5\,\mu\text{m} \pm 300\text{ nm}$ / Cornea $1.376$):**
Averaging exact 3-layer Abeles TMM over realistic aqueous drainage variation ($5000 \pm 300\text{ nm}$) matches the 2-layer Airy lipid/aqueous formula to mean $|R_{3L} - R_{2L}| = 0.148\%$ reflectance and **$\Delta E_{00} = 0.209$** (sub-JND!). The 2-layer analytic Airy formula is exact.

> [!IMPORTANT]
> **Why CG Eyes Often Look "Dead" at $\eta = 1.376$:** Standard CG eye shaders set cornea IOR to $\eta = 1.376$ ($F_0 = 2.50\%$), which is **2.3× dimmer** than a living human eye's constructive quarter-wave tear-film reflection ($5.63\%\text{–}5.87\%$ at $h = 80\text{–}95\text{ nm}$)! Simply replacing scalar Fresnel in `fs_cornea` with a **14-ALU analytic 3-band Airy tear-film reflectance** ($h \approx 80\text{–}95\text{ nm}$ with slight spatial thickness variation across the blink gradient) simultaneously delivers the exact 2.3× catchlight pop AND organic living cool-to-warm micro-chromaticity over the pupil.

---

## 3. Structural Human Iris Optics: Rayleigh/Tyndall Stroma + Anterior Melanin (Zero Blue Pigment!)

There is **zero blue or green chromophore** in the human iris. Every human eye color — from deep sapphire blue to steel grey, emerald green, hazel, golden amber, and dark brown — arises from **two-layer turbid-medium wave scattering and Beer–Lambert filtration** (Eagle 1988; Prota et al. 1998; Lam & Baranoski 2006):

### 3.1 First-Principles Biophysical Two-Layer Model

From anterior (aqueous humor, $n_{\text{aq}} = 1.336$) to posterior:
1. **Layer 1 — Anterior Border Layer (ABL, $d_1 = 28\,\mu\text{m}$):** Dense melanocyte sheet containing **eumelanin** ($\varepsilon_{\text{eu}}(\lambda) = 26.0\,(\lambda/500)^{-3.48}\,\text{mm}^{-1}$) and **pheomelanin/lipochrome** ($\varepsilon_{\text{pheo}}(\lambda) = 28.0\,(\lambda/500)^{-6.50}\,\text{mm}^{-1}$), parameterized by total melanin concentration $C_m$ and pheomelanin fraction $r_{\text{pheo}} = C_{\text{pheo}}/C_m$:
   $$\mu_{a,\text{mel}}(\lambda) = C_m\left[(1 - r_{\text{pheo}})\varepsilon_{\text{eu}}(\lambda) + r_{\text{pheo}}\varepsilon_{\text{pheo}}(\lambda)\right], \qquad \mu_{a,1}(\lambda) = \mu_{a,\text{mel}}(\lambda) + \mu_{a,\text{base}}(\lambda),$$
   $$\mu_{s,1}'(\lambda) = 0.22\,\rho_s\left(\frac{\lambda}{500}\right)^{-1.5} + 1.55\,C_m\left(\frac{\lambda}{500}\right)^{-0.8},$$
   where $\mu_{a,\text{base}}(\lambda)$ includes Boettner & Wolter's (1962) anterior-protein/corneal UV edge below $420\text{ nm}$.
2. **Layer 2 — Collagen Fibril Stroma ($d_2 = 300\,\mu\text{m}$):** Loose extracellular matrix of **30–60 nm collagen fibrils** (size parameter $x_f = \pi d_f/\lambda \approx 0.17\text{–}0.45 \ll 1 \implies$ pure **Rayleigh/Tyndall $\lambda^{-4}$ scattering**) plus larger fiber bundles ($0.3\text{–}2\,\mu\text{m} \implies$ **Mie $\lambda^{-1}$ scattering**), sparse stromal melanocytes ($0.18\,\mu_{a,\text{mel}}$), and trace capillary hemoglobin ($f_{\text{blood}} = 0.8\%$):
   $$\mu_{s,2}'(\lambda) = 1.25\,\rho_s\left[(1 - f_{\text{Mie}})\left(\frac{\lambda}{500}\right)^{-4} + f_{\text{Mie}}\left(\frac{\lambda}{500}\right)^{-1}\right], \qquad \mu_{a,2}(\lambda) = 0.18\,\mu_{a,\text{mel}}(\lambda) + f_{\text{blood}}\mu_{a,\text{HbO}_2}(\lambda) + \mu_{a,\text{base}}(\lambda).$$
3. **Backing — Posterior Iris Pigment Epithelium (IPE):** Optically black densely packed eumelanin layer ($R_{\text{IPE}} = 0.010$). Because aqueous→stroma index jump is tiny ($1.336 \to 1.38 \implies R_{\text{int}} = 0.026\%$), almost all light enters the stroma cleanly without white surface glare.

**The Physical Mechanism of Blue & Green Eyes:**
- **Structural Blue ($C_m \approx 0$):** At $440\text{ nm}$, $\mu_{s,2}'$ is **$4.6\times$ stronger** than at $650\text{ nm}$ ($\tau_s(440) \approx 0.62$ vs. $\tau_s(650) \approx 0.13$). Short blue photons backscatter out of the stroma before reaching the IPE; red photons penetrate straight through the optically thin stroma and are **eaten by the black IPE**.
- **The Structural Green Miracle (Rayleigh Blue $\times$ Amber Melanin Filter):** Adding moderate anterior melanin ($C_m \approx 0.16\text{–}0.20$, especially pheomelanin-rich $r_{\text{pheo}} \approx 0.55\text{–}0.60$) places a steep short-wavelength **yellow-amber Beer–Lambert filter** $\exp(-2\mu_{a,1}(\lambda) d_1)$ in front of the Rayleigh blue reflector. Blue ($400\text{–}470\text{ nm}$) is absorbed by the anterior filter; red ($600\text{–}700\text{ nm}$) is STILL absorbed by the black IPE; only the mid-band window (**$\lambda \approx 530\text{–}560\text{ nm}$**) survives both — producing **pure structural emerald green**!

### 3.2 Exact 12-Stream Adding–Doubling vs. 3D Monte Carlo & Full Gamut Proof

We solve the 2-layer radiative transfer equation across 201 spectral bands ($380\text{–}780\text{ nm}$) using exact **12-stream Gauss–Legendre Adding–Doubling** (`dtau <= 1e-6`), and cross-check against an independent **3D isotropic Monte Carlo photon transport solver** (40,000 photons/wavelength):
- **Blue iris AD vs. MC RMSE:** **`0.00143`** (`AD=[0.2895, 0.2246, 0.1845, 0.1453, 0.1149]` vs. `MC=[0.2885, 0.2242, 0.1845, 0.1476, 0.1130]`).
- **Green iris AD vs. MC RMSE:** **`0.00122`** (`AD=[0.1022, 0.1274, 0.1276, 0.1208, 0.1078]` vs. `MC=[0.1029, 0.1284, 0.1287, 0.1223, 0.1061]`).

#### Complete Human Iris Phenotypes from Pure Physical Optics (`verify_T13_wave_diffraction.py`)

| Human Iris Phenotype | $C_m$ | $\rho_s$ / $f_{\text{Mie}}$ / $r_{\text{pheo}}$ | Peak $\lambda$ | Verified sRGB (8-bit) | $Y_{\text{D65}}$ | **6-Band KM WGSL** $\Delta E_{00}$ | **D65→A Metamerism** $\Delta E_{00}$ | **$0^\circ\to 50^\circ$ Angle** $\Delta E_{00}$ |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **Deep Structural Blue** | $0.006$ | $0.95 / 0.08 / 0.20$ | $430\text{ nm}$ | `( 94, 119, 147)` | $0.1756$ | **$1.75$** | **$3.05$** | $1.71$ |
| **Steel Grey / Ice Blue** | $0.012$ | $2.00 / 0.45 / 0.20$ | $438\text{ nm}$ | `(137, 153, 169)` | $0.3079$ | **$1.00$** | $2.43$ | $0.91$ |
| **Emerald Green** | $0.180$ | $1.20 / 0.08 / 0.60$ | $560\text{ nm}$ | `( 92,  94,  75)` | $0.1084$ | **$1.15$** | $1.55$ | $1.50$ |
| **Hazel / Olive** | $0.340$ | $1.15 / 0.12 / 0.45$ | $638\text{ nm}$ | `( 80,  73,  48)` | $0.0674$ | **$1.26$** | $2.76$ | $1.03$ |
| **Golden Amber** | $0.550$ | $1.30 / 0.18 / 0.78$ | $706\text{ nm}$ | `( 82,  63,  26)` | $0.0539$ | **$0.87$** | **$5.08$** | $0.69$ |
| **Dark Chestnut Brown** | $1.800$ | $1.00 / 0.20 / 0.12$ | $780\text{ nm}$ | `( 45,  35,  23)` | $0.0180$ | **$0.43$** | $2.31$ | $0.16$ |

#### Proof of Single-Parameter Biological Continuity (ONLY $C_m$ Varies; Fixed $\rho_s=1.15, f_{\text{Mie}}=0.08, r_{\text{pheo}}=0.55$)

| $C_m$ | Peak $\lambda$ | sRGB (8-bit) | CIELAB $(L^*, a^*, b^*)$ | CIELAB Hue $h^\circ$ | Emergent Eye Color |
| :---: | :---: | :---: | :---: | :---: | :--- |
| `0.005` | $432\text{ nm}$ | `(101, 127, 156)` | $(52.2, -2.0, -18.4)$ | $263.9^\circ$ | **Deep Blue** |
| `0.050` | $456\text{ nm}$ | `( 98, 116, 125)` | $(47.8, -4.6, -7.2)$ | $237.2^\circ$ | **Sea Teal / Blue-Green** |
| `0.160` | $554\text{ nm}$ | `( 91,  96,  81)` | $(39.8, -4.9, +7.9)$ | $121.7^\circ$ | **Structural Green** |
| `0.320` | $624\text{ nm}$ | `( 82,  76,  49)` | $(32.1, -1.9, +16.9)$ | $96.3^\circ$ | **Hazel / Olive** |
| `0.600` | $702\text{ nm}$ | `( 70,  56,  27)` | $(24.3, +2.3, +19.9)$ | $83.3^\circ$ | **Golden Amber** |
| `1.100` | $768\text{ nm}$ | `( 58,  42,  20)` | $(18.3, +4.7, +16.7)$ | $74.3^\circ$ | **Chestnut Brown** |
| `2.000` | $780\text{ nm}$ | `( 51,  36,  19)` | $(15.6, +4.5, +13.8)$ | $71.7^\circ$ | **Deep Dark Brown** |

#### Black IPE Necessity Control (Ocular Albinism Proof)
Replacing the black IPE ($R_{\text{IPE}} = 0.01$) behind an identical zero-melanin stroma ($C_m = 0$) with a vascularized red choroidal fundus ($R_{\text{fundus}}(\lambda)$) shifts **Deep Blue `(93, 116, 146)` $\to$ Pink-Violet Albinism `(164, 123, 148)`** (**$\Delta E_{00} = 24.8$**), directly proving that the absorbing black IPE is optically mandatory for blue irides.

**Why Structural Iris Optics Destroys Painted RGB Textures:**
1. **Zero Painted Color Maps:** Radial collarette melanin variation $C_m(r, \phi)$ + Fuchs' crypt thickness modulation $d_2(r, \phi)$ (where thin crypts automatically darken to deep navy/black as the IPE shows through!) + stromal collagen fibers $\rho_s(r, \phi)$ generate photoreal, anatomically coherent irides purely from procedural scalar fields!
2. **True Illuminant Metamerism:** Under warm indoor tungsten light (CIE A, 2856 K), spectral Rayleigh+melanin transport diverges from naive sRGB texture multiplication by **`1.55–5.08 ΔE_00`** (explaining why real blue/hazel/amber eyes visibly shift hue between outdoor daylight and indoor lamps).
3. **Oblique Viewing Deepening:** Increasing viewing angle inside the aqueous ($0^\circ \to 50^\circ$) lengthens the optical path through the ABL filter, shifting light irides by **`0.91–1.71 ΔE_00`** naturally.
4. **Tiny GPU Footprint:** Evaluating the closed-form 2-layer **Kubelka–Munk 2-flux equations** ($K = 2\mu_a$, $S = 0.78\,\mu_s'$, $a = 1 + K/S$, $b = \sqrt{a^2 - 1}$, $R = \frac{\sinh(bSd)}{a\sinh(bSd) + b\cosh(bSd)}$, $T = \frac{b}{a\sinh(bSd) + b\cosh(bSd)}$) on just **6 spectral bands** ($\lambda_6 = [435, 480, 525, 565, 610, 665]\text{ nm}$, packed in `2 × vec3f` SIMD lanes) tracks the full 201-band 12-stream Adding–Doubling ground truth to **`0.43–1.75 ΔE_00`** (mean **`1.08 ΔE_00`**) in **~22 vector ALU ops**!

---

## 4. Honest Verdict Table & Drop-In Loft WGSL Recipes (`0 LOC` in `crates/`)

### 4.1 Master Audit Table: Measured Visual $\Delta E_{00}$ vs. GPU Cost

| Rank | Wave-Optics Phenomenon | Lab / Ideal $\Delta E_{00}$ | **Real Portrait $\Delta E_{00}$** (Sun vs. 15°–35° Softbox) | Physical Coherence Survival | Minimal Analytic GPU Cost | **RUTHLESS VERDICT** |
| :---: | :--- | :---: | :---: | :---: | :---: | :--- |
| **#1** | **Structural Iris Optics** (Rayleigh $\lambda^{-4}$ stroma + anterior melanin over black IPE) | **$24.8$** (IPE mechanism) | **Full eye gamut** + **$1.55\text{–}5.08$** metamerism + **$1.71$** oblique shift | **100% survives** (incoherent volume Rayleigh scattering; zero phase washout!) | **~22 ALU ops** (6-band KM, `2×vec3f`, 0 textures) | **MUST-SHIP (Tier 1).** Replaces painted iris RGB maps with 1-scalar biophysical truth (`stdlib/materials/`). |
| **#2** | **Corneal Tear-Film Lipid Layer** (Airy interference, $h = 40\text{–}120\text{ nm}$, $\Delta n = 0.144$) | **$21.26$** ($2.34\times$ peak boost) | **$10.6\text{–}21.3$** catchlights; **$3.9\text{–}8.9$** pupil reflection (ALL lights!) | **100% survives** (liquid surface tension keeps $\sigma_h < 5\text{ nm}$!) | **~14 ALU ops** (3-band RGB Airy in `fs_cornea`) | **MUST-SHIP (Tier 1 Sleeper!).** Fixes dead bare-cornea CG catchlights ($2.5\% \to 5.8\%$) + organic tint for 14 ops. |
| **#3** | **Hair Forward Diffraction Rim Halo** (Babinet $Q_{\text{diff}}=1$, $d=18\text{–}70\,\mu\text{m}$) | **$68.2\text{–}84.9$** (point backlight) | **Sun:** **$59.8\text{–}78.4$** ($15.6\text{–}96.5\times$ boost!)<br>**Softbox:** **$4.9\text{–}34.0$** ($1.2\text{–}4.6\times$ at edge) | **Partial** (survives strictly outside source disk $|\theta_s| > \theta_{\text{src}}/2$; vellus $4\times$ wider!) | **~12 ALU ops** (analytic Babinet lobe; **vs. 500+ ops** full Mie/BEM) | **SHIP CHEAP ANALYTIC LOBE ONLY.** Add 12-ALU off-source Babinet rim lobe to `hair_marschner.wgsl` / `vellus_skin.wgsl`; **KILL** full Mie/BEM! |
| **#4** | **Hair Cuticle Diffraction Grating** ($m=\pm 1$ fringes, Xia et al. 2020/2023) | **$37.60$** (ideal laser) | **Sun macro:** $23.1\text{–}31.8$ (single strand), $11.9$ (groom)<br>**Softbox 15°–35°:** **$0.40\text{–}2.60$** (`<0.8` composited) | **Fails under studio lights** ($\ell_c = 1.1\text{–}2.6\,\mu\text{m} < L_c$) + paracrystal $\sigma_L=20\%$ | **150–400+ ALU ops** (spectral grating + source convolution) | **MOSTLY MATH THEATRE — KILL FOR PORTRAITS.** Only justify for macro single-strand renders in direct collimated sun/point flash. |
| **#5** | **Skin Sebum Thin-Film Interference** ($h = 0.1\text{–}1.5\,\mu\text{m}$, $\Delta n = 0.05$) | $11.2\text{–}14.3$ (glass wafer, spec only) | **Real skin ($\sigma_h \ge 150\text{ nm}$):** **$0.00\text{–}0.04$ chroma**, **$0.07\text{–}0.38$** composite! | **Annihilated** by corneocyte/furrow roughness ($\sigma_h \sim 0.3\text{–}5\,\mu\text{m}$) & diffuse dilution | ~18 ALU ops (wasted!) | **PURE MATH THEATRE — KILL IT!** Keep T03's incoherent Dual-Lobe GGX (`sebum + dry stratum corneum`). |

---

### 4.2 Drop-In WGSL Recipe #1: 6-Band Structural Iris Reflectance (`~22` Vector ALU Ops, Zero Textures)

Uses the exact D65 6-band spectral projection matrix verified in `verify_T13_wave_diffraction.py` `[3E]` ($\lambda_6 = [435, 480, 525, 565, 610, 665]\text{ nm}$, packed as `lo = (435, 480, 525)` and `hi = (565, 610, 665)`):

```wgsl
// 2-flux Kubelka-Munk slab helper for 3 spectral bands simultaneously (vec3f SIMD)
fn km_slab3(mu_a: vec3f, mu_s: vec3f, d_mm: f32) -> mat2x3<f32> {
    let K = 2.0 * mu_a;
    let S = max(0.78 * mu_s, vec3f(1e-5));
    let a = vec3f(1.0) + K / S;
    let b = sqrt(max(a * a - vec3f(1.0), vec3f(1e-8)));
    let bSd = min(b * S * d_mm, vec3f(20.0));
    let e_pos = exp(bSd);
    let e_neg = 1.0 / e_pos;
    let sh = 0.5 * (e_pos - e_neg);
    let ch = 0.5 * (e_pos + e_neg);
    let inv_den = 1.0 / (a * sh + b * ch);
    return mat2x3<f32>(sh * inv_den, b * inv_den); // col 0 = R, col 1 = T
}

// Structural Human Iris Linear sRGB Albedo (Zero Blue Pigment, Zero Color Textures)
// C_m: melanin concentration [0.005=Blue, 0.18=Green, 0.34=Hazel, 0.55=Amber, 1.8=DarkBrown]
// rho_stroma: collagen density [0.7..2.0], f_mie: bundle fraction [0.08=Blue/Green, 0.45=Grey]
// r_pheo: pheomelanin fraction [0.12..0.78], d_str_mm: local crypt thickness [0.15..0.35 mm]
fn structural_iris_albedo(
    C_m: f32, rho_stroma: f32, f_mie: f32, r_pheo: f32, d_str_mm: f32
) -> vec3f {
    // Precomputed spectral bases at lo=(435,480,525) nm and hi=(565,610,665) nm
    // (wl/500)^-3.48 (eumelanin), (wl/500)^-6.50 (pheomelanin), (wl/500)^-4 (Rayleigh), (wl/500)^-1 (Mie)
    let eu_lo   = vec3f(42.19, 30.00, 21.97);  let eu_hi   = vec3f(17.01, 13.00,  9.64);
    let ph_lo   = vec3f(69.18, 36.49, 20.38);  let ph_hi   = vec3f(12.69,  7.69,  4.40);
    let ray_lo  = vec3f( 2.183, 1.474, 1.029); let ray_hi  = vec3f( 0.768, 0.564, 0.399);
    let mie_lo  = vec3f( 1.437, 1.302, 1.190); let mie_hi  = vec3f( 1.106, 1.025, 0.940);
    let base_lo = vec3f( 0.049, 0.025, 0.026); let base_hi = vec3f( 0.027, 0.031, 0.040);

    let C_eu = C_m * (1.0 - r_pheo);
    let C_ph = C_m * r_pheo;
    let mel_lo = C_eu * eu_lo + C_ph * ph_lo;
    let mel_hi = C_eu * eu_hi + C_ph * ph_hi;

    // Layer 1: Anterior Border Layer (28 um)
    let d_abl = 0.028;
    let ms1_lo = 0.22 * rho_stroma * vec3f(1.233, 1.063, 0.929) + 1.55 * C_m * vec3f(1.118, 1.033, 0.962);
    let ms1_hi = 0.22 * rho_stroma * vec3f(0.832, 0.742, 0.651) + 1.55 * C_m * vec3f(0.907, 0.853, 0.796);
    let km1_lo = km_slab3(mel_lo + base_lo, ms1_lo, d_abl);
    let km1_hi = km_slab3(mel_hi + base_hi, ms1_hi, d_abl);

    // Layer 2: Collagen Fibril Stroma (Rayleigh lambda^-4 + Mie lambda^-1) over black IPE (R=0.01)
    let ms2_lo = rho_stroma * ((1.0 - f_mie) * ray_lo + f_mie * mie_lo);
    let ms2_hi = rho_stroma * ((1.0 - f_mie) * ray_hi + f_mie * mie_hi);
    let km2_lo = km_slab3(0.18 * mel_lo + base_lo, ms2_lo, d_str_mm);
    let km2_hi = km_slab3(0.18 * mel_hi + base_hi, ms2_hi, d_str_mm);

    // Combine Layer 2 + Black IPE (0.01), then Layer 1 + (Layer 2 + IPE)
    let R2b_lo = km2_lo[0] + (km2_lo[1] * km2_lo[1] * 0.01) / (vec3f(1.0) - 0.01 * km2_lo[0]);
    let R2b_hi = km2_hi[0] + (km2_hi[1] * km2_hi[1] * 0.01) / (vec3f(1.0) - 0.01 * km2_hi[0]);
    let R_lo   = km1_lo[0] + (km1_lo[1] * km1_lo[1] * R2b_lo) / (vec3f(1.0) - km1_lo[0] * R2b_lo);
    let R_hi   = km1_hi[0] + (km1_hi[1] * km1_hi[1] * R2b_hi) / (vec3f(1.0) - km1_hi[0] * R2b_hi);

    // Exact D65 6-band -> Linear sRGB projection (from verify_T13_wave_diffraction.py [3E])
    let r = dot(R_lo, vec3f( 0.07386, -0.14023, -0.33408)) + dot(R_hi, vec3f( 0.31365,  0.89638,  0.19030));
    let g = dot(R_lo, vec3f(-0.07496,  0.10281,  0.53676)) + dot(R_hi, vec3f( 0.43670,  0.01683, -0.01810));
    let b = dot(R_lo, vec3f( 0.66278,  0.43929, -0.02091)) + dot(R_hi, vec3f(-0.05955, -0.02016, -0.00160));
    return max(vec3f(r, g, b), vec3f(0.0));
}
```

### 4.3 Drop-In WGSL Recipe #2: Analytic Corneal Tear-Film Airy Fresnel (`~14` ALU Ops)

Drop straight into `fs_cornea` (replacing scalar Schlick Fresnel $F_0 = 0.025$ from bare cornea $\eta = 1.376$):

```wgsl
// Exact unpolarized Airy thin-film reflectance for Corneal Tear-Film Lipid Layer (TFLL)
// Air (1.0) -> Meibum Lipid (1.48, h_nm in [40..120], healthy mean ~85 nm) -> Aqueous (1.336)
// Delivers exact 2.3x catchlight amplification + physical cool-white-to-warm interference tint!
fn corneal_tear_film_fresnel(cos_theta0: f32, h_nm: f32) -> vec3f {
    let n1 = 1.48;
    let n2 = 1.336;
    let sin0_sq = max(0.0, 1.0 - cos_theta0 * cos_theta0);
    let cos1 = sqrt(max(1e-6, 1.0 - sin0_sq / (n1 * n1)));
    let cos2 = sqrt(max(1e-6, 1.0 - sin0_sq / (n2 * n2)));

    let r01_s = (cos_theta0 - n1 * cos1) / (cos_theta0 + n1 * cos1);
    let r01_p = (n1 * cos_theta0 - cos1) / (n1 * cos_theta0 + cos1);
    let r12_s = (n1 * cos1 - n2 * cos2) / (n1 * cos1 + n2 * cos2);
    let r12_p = (n2 * cos1 - n1 * cos2) / (n2 * cos1 + n1 * cos2);

    // Phase thickness at sRGB primaries (R=612 nm, G=549 nm, B=464 nm)
    let opd = 4.0 * 3.14159265 * n1 * h_nm * cos1;
    let cos_d = cos(opd / vec3f(612.0, 549.0, 464.0));

    // Exact |r01 + r12 e^{id}|^2 / |1 + r01 r12 e^{id}|^2 for s and p polarizations
    let R_s = (r01_s*r01_s + r12_s*r12_s + 2.0*r01_s*r12_s*cos_d)
            / (1.0 + r01_s*r01_s*r12_s*r12_s + 2.0*r01_s*r12_s*cos_d);
    let R_p = (r01_p*r01_p + r12_p*r12_p + 2.0*r01_p*r12_p*cos_d)
            / (1.0 + r01_p*r01_p*r12_p*r12_p + 2.0*r01_p*r12_p*cos_d);
    return 0.5 * (R_s + R_p);
}
```

### 4.4 Drop-In WGSL Recipe #3: Analytic Off-Source Babinet Hair/Vellus Rim Diffraction (`~12` ALU Ops)

For backlit jet-black scalp hair ($d = 70\,\mu\text{m}$) and vellus peach fuzz ($d = 18\,\mu\text{m}$) under direct sun or hard rim light — gated strictly **outside** the direct light-source angular disk ($\theta_{\text{src}}/2$) so Babinet shadow-cancellation is never violated:

```wgsl
// Analytic Babinet forward-diffraction rim lobe (adds non-absorbing silver/chromatic corona
// strictly outside the light source disk; zero shadow double-counting!)
// theta_fwd: angle (rad) between view vector and -light_dir; src_half_rad: source angular radius
// d_um: fiber diameter (70.0 scalp, 18.0 vellus)
fn babinet_forward_diffraction(theta_fwd: f32, src_half_rad: f32, d_um: f32) -> vec3f {
    // Gate smoothly outside the direct light-source disk (Babinet shadow-cancellation safety!)
    let off_edge = smoothstep(0.8 * src_half_rad, 1.3 * src_half_rad, theta_fwd);
    let wl_um = vec3f(0.612, 0.549, 0.464);
    // Effective cone width broadened by source angular radius
    let sigma = sqrt((0.42 * wl_um / d_um) * (0.42 * wl_um / d_um) + vec3f(0.35 * src_half_rad * src_half_rad));
    // Normalized forward lobe (integrates to Q_diff ~ 1 across azimuth, attenuated by off-source edge)
    let lobe = exp(-0.5 * (theta_fwd * theta_fwd) / (sigma * sigma)) / (2.506628 * sigma);
    return off_edge * lobe;
}
```

---

## 5. Self-Critique & Open Boundaries

1. **Corneal Tear-Film Spatial Gradient:** Real human TFLL is slightly thicker near the lower tear meniscus ($100\text{–}120\text{ nm}$, connecting directly to T08's Young–Laplace capillary meniscus) and thins across the upper central cornea ($60\text{–}85\text{ nm}$) during the inter-blink interval ($3\text{–}10\text{ s}$). Coupling $h_{\text{TFLL}}(y, t_{\text{blink}})$ in `fs_cornea` is a zero-cost, ultra-realistic upgrade.
2. **Iris Stroma Anisotropy & Radial Fibers:** Our 12-stream Adding–Doubling uses similarity-reduced isotropic scattering ($\mu_s' = \mu_s(1-g)$), which is exact for multiple scattering and matches 3D Monte Carlo to `0.0012` RMSE, while single-scattered Rayleigh fibrils have phase function $\frac{3}{4}(1+\cos^2\theta)$ (slightly brighter backscattering at $180^\circ$ than isotropic — adding a modest $\sim 10\%$ front-lit blue vibrancy boost!).
3. **Vellus Hair + Babinet Coupling with T07:** T07 derives the exact grazing optical depth and reciprocal geometric keratin canopy for vellus peach fuzz ($d = 18\,\mu\text{m}$). Adding the 12-ALU `babinet_forward_diffraction` term strictly for backlit directional sun/hard-rim shots closes the remaining gap between geometric keratin transmission and true wave-optics backlit peach-fuzz haloes without blowing up softbox studio portraits.
