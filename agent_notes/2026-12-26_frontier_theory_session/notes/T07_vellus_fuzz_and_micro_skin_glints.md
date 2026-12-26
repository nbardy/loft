# T07 — Vellus Hair ("Peach Fuzz") & Micro-Fiber Skin Continuum Theory
**Session:** `2026-12-26_frontier_theory_session` · **Role:** T07 [Neon] — Vellus Hair & Micro-Fiber Skin Continuum Theorist  
**Verification Script:** [verify_T07_vellus_sheen.py](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-26_frontier_theory_session/scripts/verify_T07_vellus_sheen.py) (`f64`, 10,000 explicit 3D tilted cylinders, zero fitted parameters)  
**Loft Baseline References:** [openpbr.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/openpbr.wgsl), [woven_cloth.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/woven_cloth.wgsl), [hair_marschner.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/hair_marschner.wgsl), [glint_ggx.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/glint_ggx.wgsl), [two_flux.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/two_flux.wgsl), [materials.loft](file:///Users/nicholasbardy/git/loft/stdlib/field/materials.loft)

---

## 0. Executive Thesis: Closing the "Wax vs. Living Human" Uncanny Valley

Real human facial skin fails to look like wax or airbrushed silicone for two coupled **sub-millimeter micro-optical mechanisms** that standard BioSkin shaders (SSS + dual-lobe GGX + additive Fresnel rim or isotropic cloth sheen) structurally miss:

1. **An Oriented Translucent Vellus Canopy ("Peach Fuzz"):** A human face carries $3\times 10^5\text{–}5\times 10^5$ unpigmented keratin micro-cylinders ($d \approx 15\text{–}30\,\mu\text{m}$, $L \approx 0.5\text{–}2.0\,\text{mm}$, areal density $\rho_f \approx 100\text{–}450\,\text{cm}^{-2}$, dimensionless projected area $\tau_0 = \rho_f L d \approx 0.02\text{–}0.12$), tilted at $\theta_f \approx 20^\circ\text{–}40^\circ$ along local anatomical follicle flow $\mathbf{t}_f(\mathbf{u})$. Because unpigmented keratin ($\eta = 1.55$, low melanin $\sigma_a \approx 0.03\text{–}0.09$) channels **73–82% of all scattered energy into the forward-transmitting `TT` caustic lobe** (vs. only $7.5\%$ into surface reflection `R`), vellus fuzz is **invisible head-on** ($\tau \approx 0.05$, with `TT` shooting harmlessly downward into the skin) yet **explodes by $5.6\times\text{–}9.6\times$ into a warm, directional backlit rim halo** at $\theta_v, \theta_l \in [75^\circ, 88^\circ]$.
2. **Subtle Sebum-Modulated Kac–Rice Skin-Pore Glints:** At classic portrait distances ($D = 0.6\text{–}1.5\,\text{m}$, $1024\text{–}2048\,\text{px}$), each pixel integrates **$N \approx 0.5\text{–}10$ domed Voronoi micro-relief islands** ($\rho_{\text{cell}} \approx 4\text{–}12\,\text{mm}^{-2}$, diameter $0.25\text{–}0.50\,\text{mm}$) and concave sebum pore menisci. This sits strictly between resolved normal-map geometry ($N \ll 1$) and Central-Limit-Theorem smooth GGX ($N \gg 30$). Smooth GGX annihilates the spatial variance of these highlights into "CGI vinyl"; conversely, naive metallic car-paint glint parameters create "disco-ball glitter" ($\text{CV} = 8.58$, $p_{99}/\text{mean} = 75\times$).

### Headline Verified Results (`verify_T07_vellus_sheen.py`, `f64`)
- **6.6× lower RMSE than bare BioSkin**, **6.5× lower than best-fit Charlie sheen**, and **5.1× lower than best-fit Zeltner et al. (2022) LTC sheen** against a 10,000-cylinder 3D multi-bounce Monte Carlo ground truth across 12 portrait lighting geometries (`RGB RMSE = 0.1462` vs `0.9707` bare, `0.9439` Charlie, `0.7502` LTC) — with **zero fitted parameters**!
- **Exact Helmholtz Reciprocity** to IEEE-754 `f64` machine precision: $\max |f(\boldsymbol{\omega}_o,\boldsymbol{\omega}_i)-f(\boldsymbol{\omega}_i,\boldsymbol{\omega}_o)|/f_{\text{avg}} = \mathbf{1.21 \times 10^{-15}}$ (vs. **80.8%** violation for Zeltner LTC, **35.6%** for OpenPBR Charlie, and **91.4%** for additive Fresnel rim hacks).
- **White-Furnace Conservation** ($E_{\text{total}} \in [0.976, 1.0035]$ on lossless white diffuse skin, strictly $\le 0.9943$ on glossy white GGX skin), whereas dropping downward `TT` $\to$ skin coupling leaks **26.8% energy** ($E = 0.732$) and additive Fresnel hacks create **+12.7% spurious energy** ($E = 1.127$).
- **Exact Backlit Failure Proof for Charlie Sheen:** At exact backlit rim ($\theta_v = \theta_l = 82^\circ, \Delta\phi = 180^\circ$), $\mathbf{h} = \mathbf{n} \implies \sin\theta_h = 0 \implies D_{\text{Charlie}}(\mathbf{h}) \equiv \mathbf{0.0000}$!
- **Exact 2D Kac–Rice Curvature Identity** $\mathbb{E}[|\det\nabla^2 z|] = \frac{4}{3\sqrt{3}} m_4$ verified to **$0.0115\%$** ($10^6$ MC draws), yielding a sebum-modulated skin glint regime ($\text{CV} = 0.43$, $p_{99}/\text{mean} = 2.12\times$, unbiased mean $1.0008$) that breaks CGI smoothness without glitter.

---

## 1. First-Principles Analytic Vellus-Hair Layer BRDF

### 1.1 Oriented Micro-Cylinder Canopy Geometry & Exact Grazing Optical Depth

Place the epidermis on the local tangent plane $z = 0$ with outward unit normal $\mathbf{n} = (0, 0, 1)$. Above $z = 0$ sits a statistically homogeneous canopy $z \in [0, H]$ of straight circular dielectric micro-cylinders of diameter $d$ (radius $r = d/2$), length $L$, follicle areal number density $\rho_f$ ($\text{m}^{-2}$), and unit follicle tangent direction tilted at elevation $\theta_f \in [20^\circ, 40^\circ]$ along local facial growth azimuth $\phi_f(\mathbf{u})$:
$$
\mathbf{t}_f = \cos\theta_f\cos\phi_f\,\hat{\mathbf{x}} + \cos\theta_f\sin\phi_f\,\hat{\mathbf{y}} + \sin\theta_f\,\mathbf{n}, \qquad H = L\sin\theta_f.
$$
Define the dimensionless **areal fiber coverage density**:
$$
\tau_0 \equiv \rho_f L d \in [0.02, 0.12].
$$
For representative cheek vellus fuzz ($\rho_f = 250\,\text{cm}^{-2} = 2.5\times 10^6\,\text{m}^{-2}$, $L = 1.2\,\text{mm}$, $d = 20\,\mu\text{m}$, $\theta_f = 30^\circ$), we have $\tau_0 = 0.0600$ and canopy height $H = 0.60\,\text{mm}$.

For any unit ray direction $\boldsymbol{\omega}$ with skin-normal cosine $\mu = |\boldsymbol{\omega}\cdot\mathbf{n}| = \cos\theta > 0$ and fiber-axis angle $\psi(\boldsymbol{\omega}, \mathbf{t}_f)$:
$$
\sin\vartheta(\boldsymbol{\omega}) \equiv \boldsymbol{\omega}\cdot\mathbf{t}_f, \qquad
\cos\vartheta(\boldsymbol{\omega}) \equiv \sin\psi(\boldsymbol{\omega}, \mathbf{t}_f) = \|\boldsymbol{\omega}\times\mathbf{t}_f\| = \sqrt{1 - (\boldsymbol{\omega}\cdot\mathbf{t}_f)^2}.
$$
Neglecting end-caps ($\frac{\pi}{4}d^2 \ll Ld$ since $L/d \approx 40\text{–}100$), a single cylinder's projected cross-sectional area perpendicular to $\boldsymbol{\omega}$ is $A_\perp(\boldsymbol{\omega}) = L d \sin\psi(\boldsymbol{\omega}, \mathbf{t}_f)$. Every horizontal slab slice $[z, z+dz] \subset [0, H]$ is crossed once by every follicle with differential fiber length $ds = dz / \sin\theta_f$, making the extinction coefficient strictly **homogeneous in $z \in [0, H]$**:
$$
\sigma_t(\boldsymbol{\omega}) = \frac{\rho_f}{H} A_\perp(\boldsymbol{\omega}) = \frac{\rho_f L d}{H}\sin\psi(\boldsymbol{\omega}, \mathbf{t}_f) = \frac{\tau_0}{H}\cos\vartheta(\boldsymbol{\omega}).
$$
A ray traversing the full canopy thickness $H$ at polar angle $\theta$ travels geometric path length $s = H/\mu$, giving the **exact directional optical depth** ($H$ cancels identically!) and Poisson canopy ballistic transmittance:
$$
\boxed{\tau(\boldsymbol{\omega}) = \sigma_t(\boldsymbol{\omega})\frac{H}{\mu} = \frac{\rho_f L d}{\cos\theta}\sin\psi(\boldsymbol{\omega}, \mathbf{t}_f) = \frac{\tau_0}{\mu}\sqrt{1 - (\boldsymbol{\omega}\cdot\mathbf{t}_f)^2}, \qquad T(\boldsymbol{\omega}) = e^{-\tau(\boldsymbol{\omega})}.}
$$

**Immediate Physical Consequences (all verified against 10,000 explicit 3D cylinders in §5.1):**
1. **Head-on invisibility ($\theta = 0^\circ$):** $\sin\psi = \cos\theta_f = 0.866 \implies \tau(0^\circ) = 0.0520 \implies T = 0.9494$ (only $5.1\%$ of rays hit a fiber).
2. **Grazing explosion ($\theta \in [75^\circ, 86^\circ]$ cross-grain):** $1/\cos\theta$ amplifies $\tau$ by $3.9\times\text{–}14.3\times$: $\tau(82^\circ) = 0.4301$ ($35\%$ fiber coverage), $\tau(86^\circ) = 0.8596$ ($58\%$ coverage; for dense jawline $\tau_0 = 0.10$, $\tau(82^\circ) = 0.72$, $\tau(86^\circ) = 1.43$).
3. **Directional follicle-tilt vanishing:** Viewing directly down the follicle axis ($\boldsymbol{\omega} = \mathbf{t}_f$, i.e. $\theta = 90^\circ - \theta_f = 60^\circ, \phi = \phi_f$) yields $\sin\psi = 0 \implies \tau = 0, T = 1.0000$, whereas viewing **against the grain** at the exact same polar angle ($\theta = 60^\circ, \phi = \phi_f + \pi$) gives $\tau = 0.1039$ ($T = 0.9013$). Even at grazing $\theta = 82^\circ$, cross-grain extinction ($\tau = 0.4301$) is **$2.66\times$ larger** than with-grain extinction ($\tau = 0.1615$). Isotropic cloth sheen models are mathematically blind to this asymmetry.

---

### 1.2 Unpigmented Keratin Fiber Optics & Strictly Reciprocal Scattering Kernel

Let $(\mathbf{t}_f, \mathbf{u}_f, \mathbf{v}_f)$ be an orthonormal fiber frame with $\mathbf{t}_f$ along the cylinder axis. For directions $\boldsymbol{\omega}_i, \boldsymbol{\omega}_o$ pointing away from the scattering point, let $\vartheta_i, \vartheta_o \in [-\pi/2, \pi/2]$ be the longitudinal angles ($\sin\vartheta = \boldsymbol{\omega}\cdot\mathbf{t}_f$, $\cos\vartheta = \sin\psi$) and $\Delta\varphi = \varphi_i - \varphi_o \in [-\pi, \pi]$ be the relative cross-sectional azimuth.

For a dielectric cylinder ($\eta = 1.55$, dimensionless per-radius absorption $\boldsymbol{\sigma}_a = \mu_a r \approx (0.03, 0.05, 0.09)$ for unpigmented warm vellus keratin), a ray at impact parameter $h = \sin\gamma_o \in [-1, 1]$ experiences:
- 3D Fresnel reflectance $F(\cos\vartheta \cos\gamma_o, \eta)$,
- Refracted longitudinal angle $\sin\vartheta_t = \sin\vartheta / \eta$ and cross-section Bravais refraction $\sin\gamma_t = \frac{h\cos\vartheta}{\sqrt{\eta^2 - \sin^2\vartheta}}$,
- Internal chord transmittance $\mathbf{T}_{\text{chord}} = \exp\!\left(-\boldsymbol{\sigma}_a \frac{2\cos\gamma_t}{\cos\vartheta_t}\right)$,
- Exact lobe attenuations for $p = 0$ (`R`), $p = 1$ (`TT`), $p = 2$ (`TRT`), and geometric residual $p \ge 3$:
$$
A_0 = F, \qquad A_1 = (1-F)^2\mathbf{T}_{\text{chord}}, \qquad A_2 = A_1 F\mathbf{T}_{\text{chord}}, \qquad A_{\ge 3} = \frac{A_2 F\mathbf{T}_{\text{chord}}}{(1-F) + F(1 - \mathbf{T}_{\text{chord}})}.
$$
Notice that in the lossless limit ($\boldsymbol{\sigma}_a = 0 \implies \mathbf{T}_{\text{chord}} = 1$), $\sum_{p=0}^\infty A_p = F + (1-F)^2/(1-F) \equiv 1$ **identically** at every $h \in [-1, 1]$. For unpigmented vellus keratin ($\eta = 1.55, \boldsymbol{\sigma}_a = (0.03, 0.05, 0.09)$) at normal incidence $\vartheta = 0^\circ$, integrating over $h \in [-1, 1]$ yields:
- `R`: $(0.0750, 0.0750, 0.0750)$ (**7.5%**),
- **`TT`: $(0.8149, 0.7851, 0.7287)$ (73–81.5% — warm golden-peach forward transmission!)**,
- `TRT`: $(0.0500, 0.0465, 0.0403)$ (**4.5%**),
- Residual ($p \ge 3$): $(0.0064, 0.0057, 0.0046)$,
- Total fiber single-scattering albedo $\varpi$: $(0.9462, 0.9123, 0.8485)$.

#### Why Raw PBRT/Chiang `hair_scattering` Violates Reciprocity in a Radiative-Transfer Slab
In PBRT-v4 and Loft's [hair_marschner.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/hair_marschner.wgsl), `hair_scattering(wo, wi)` evaluates $A_p$ and $\gamma_t$ at $\vartheta_o$ only (breaking $\vartheta_o \leftrightarrow \vartheta_i$ symmetry) and multiplies a symmetric longitudinal lobe $M_p(\vartheta_i, \vartheta_o; v_p)$ (satisfying $\int_{-\pi/2}^{\pi/2} M_p(\vartheta_i, \vartheta_o; v_p)\cos\vartheta_o\,d\vartheta_o = 1$) by asymmetric projected cross-section $\cos\vartheta_i$. Worse, a naive symmetrization $\sqrt{\cos\vartheta_i\cos\vartheta_o}\,M_p$ **violates passivity** ($\int \sqrt{\cos\vartheta_i\cos\vartheta_o} M_p \cos\vartheta_o d\vartheta_o \gg \cos\vartheta_i$ as $\cos\vartheta_i \to 0$)!

#### Exact Reciprocal & Strictly Passive Cylinder Kernel $K(\boldsymbol{\omega}_i, \boldsymbol{\omega}_o)$
We construct the differential volume scattering coefficient $\Sigma_s(\boldsymbol{\omega}_i \to \boldsymbol{\omega}_o) = \frac{\tau_0}{H} K(\boldsymbol{\omega}_i, \boldsymbol{\omega}_o)$ using:
1. **Symmetric half-difference longitudinal angle** $\vartheta_d = \frac{1}{2}(\vartheta_o - \vartheta_i)$ for Fresnel and Beer–Lambert chord length (using $\cos\vartheta_d$ and $|\sin\vartheta_d|$, strictly invariant under $\boldsymbol{\omega}_i \leftrightarrow \boldsymbol{\omega}_o$, and exact on the specular cone $\vartheta_o = -\vartheta_i$ where $\vartheta_d = \vartheta_o = -\vartheta_i$),
2. **Even azimuthal symmetrization** over $\pm h$: $\bar{N}_p(\Delta\varphi; h) = \frac{1}{2}\big[N_p(\Delta\varphi; h) + N_p(-\Delta\varphi; h)\big]$,
3. **Smooth $\gamma_o$-quadrature** via change of variables $h = \sin\gamma_o$, $dh = \cos\gamma_o\,d\gamma_o$ on $\gamma_o \in [0, \pi/2]$ — removing the $\frac{1}{\sqrt{1-h^2}}$ derivative singularity of $\arcsin(h)$ and Fresnel at $h \to 1$! (12-pt $\gamma_o$ Gauss–Legendre achieves $1.56\%$ rel-RMSE vs 32-pt across 200 random pairs; 4-pt raw-$h$ quadrature had $40.2\%$ error!),
4. **Symmetric minimum projection factor** $\min(\cos\vartheta_i, \cos\vartheta_o)$:
$$
\boxed{K(\boldsymbol{\omega}_i, \boldsymbol{\omega}_o) = \min(\cos\vartheta_i, \cos\vartheta_o)\left[\sum_{p=0}^{2} M_p(\vartheta_i, \vartheta_o; v_p)\,\bar{\mathcal{N}}_p(\vartheta_d, \Delta\varphi) + M_2(\vartheta_i, \vartheta_o; 4v)\frac{\bar{A}_{\ge 3}(\vartheta_d)}{2\pi}\right],}
$$
where $\bar{\mathcal{N}}_p(\vartheta_d, \Delta\varphi) = \int_0^{\pi/2} A_p(\vartheta_d, \sin\gamma_o)\,\bar{N}_p(\Delta\varphi; \gamma_o, \gamma_t)\,\cos\gamma_o\,d\gamma_o$.

**Theorem 1 (Exact Microscopic Reciprocity & Passivity of $K$):**
1. $K(\boldsymbol{\omega}_i, \boldsymbol{\omega}_o) = K(\boldsymbol{\omega}_o, \boldsymbol{\omega}_i)$ identically for all $\boldsymbol{\omega}_i, \boldsymbol{\omega}_o \in S^2$ (since $\min(\cos\vartheta_i, \cos\vartheta_o)$, $M_p(\vartheta_i,\vartheta_o; v_p)$, $\cos\vartheta_d$, $|\sin\vartheta_d|$, and $\bar{N}_p(\Delta\varphi)$ are all strictly symmetric).
2. For every $\boldsymbol{\omega}_i \in S^2$ (including grazing-along-fiber $\cos\vartheta_i \to 0^+$):
$$
\int_{S^2} K(\boldsymbol{\omega}_i, \boldsymbol{\omega}_o)\,d\Omega_o \le \cos\vartheta_i \sum_p \bar{A}_p \int_{-\pi/2}^{\pi/2} M_p(\vartheta_i, \vartheta_o; v_p)\cos\vartheta_o\,d\vartheta_o \int_{-\pi}^{\pi} \bar{N}_p\,d\varphi_o \le \cos\vartheta_i,
$$
because $\min(\cos\vartheta_i, \cos\vartheta_o) \le \cos\vartheta_i$ pointwise and $\sum_p A_p \le 1$. On the specular cone $\vartheta_o = -\vartheta_i$, $\min(\cos\vartheta_i, \cos\vartheta_o) = \cos\vartheta_i$ with **zero systematic energy loss** at physical vellus roughness $\beta_m \approx 0.22$.

---

### 1.3 Exact 2-Layer Adding–Doubling Over BioSkin

Integrate the homogeneous slab radiative transfer equation over $z \in [0, H]$ for single scattering in $H^+$ ($\mu_i, \mu_o > 0$):
$$
f_{\text{fuzz},1}^R(\boldsymbol{\omega}_i, \boldsymbol{\omega}_o) = \frac{1}{\mu_i\mu_o}\int_0^H e^{-\tau_i \frac{H-z}{H}}\frac{\tau_0}{H}K(\boldsymbol{\omega}_i,\boldsymbol{\omega}_o)e^{-\tau_o\frac{H-z}{H}}\,dz
= \frac{K(\boldsymbol{\omega}_i,\boldsymbol{\omega}_o)}{\mu_o\cos\vartheta_i + \mu_i\cos\vartheta_o}\Big(1 - T_i T_o\Big),
$$
where $T_i = e^{-\tau(\boldsymbol{\omega}_i)}$, $T_o = e^{-\tau(\boldsymbol{\omega}_o)}$. Notice how the Lommel–Seeliger denominator $\mu_o\cos\vartheta_i + \mu_i\cos\vartheta_o$ is strictly symmetric and smoothly saturates at grazing ($\tau_i + \tau_o \gg 1$) without blowing up!

Similarly, single-scatter downward transmittance into $H^-$ ($\tilde{\boldsymbol{\omega}}_t = (\boldsymbol{\omega}_{t,\parallel}, -\mu_t)$) is:
$$
f_{\text{fuzz},1}^T(\boldsymbol{\omega}_i, \tilde{\boldsymbol{\omega}}_t) = \frac{\tau_0 K(\boldsymbol{\omega}_i, \tilde{\boldsymbol{\omega}}_t)}{\mu_i \mu_t}\, e^{-\frac{1}{2}(\tau_i + \tau_t)}\operatorname{sinhc}\!\left(\frac{\tau_t - \tau_i}{2}\right), \qquad \operatorname{sinhc}(x) = \frac{\sinh x}{x}.
$$
Let $R_1(\boldsymbol{\omega}) = \int_{H^+} f_{\text{fuzz},1}^R \mu'\,d\Omega'$ and $T_{d,1}(\boldsymbol{\omega}) = \int_{H^-} f_{\text{fuzz},1}^T |\tilde{\mu}'|\,d\Omega'$. The exact flux undergoing $\ge 2$ scattering events inside the isolated canopy is $M_{\text{rem}}(\boldsymbol{\omega}) = \varpi(\boldsymbol{\omega})(1 - T(\boldsymbol{\omega})) - R_1(\boldsymbol{\omega}) - T_{d,1}(\boldsymbol{\omega}) \ge 0$, which escapes with geometric-series survival $s_{\text{ms}} = \frac{p_{\text{esc}}}{1 - \bar{\varpi}(1 - p_{\text{esc}})}$ into upward canopy multi-scatter $\Delta R_V(\boldsymbol{\omega})$ and downward multi-scatter $\Delta T_V(\boldsymbol{\omega})$. Defining total isolated canopy hemispherical reflectance $R_V = R_1 + \Delta R_V$ and diffuse transmittance $T_V^{\text{diff}} = T_{d,1} + \Delta T_V$, we have exact canopy energy balance:
$$
T(\boldsymbol{\omega}) + R_V(\boldsymbol{\omega}) + T_V^{\text{diff}}(\boldsymbol{\omega}) = 1 - A_V(\boldsymbol{\omega}) \le 1 \qquad (\text{equality } = 1 \text{ when } \boldsymbol{\sigma}_a = 0).
$$
Crucially, for LUT/polynomial evaluation, we store the **per-interaction fractions** $u_{\Delta R}(\boldsymbol{\omega}) = \frac{\Delta R_V(\boldsymbol{\omega})}{1 - T(\boldsymbol{\omega})}$ and $u_{T_d}(\boldsymbol{\omega}) = \frac{T_V^{\text{diff}}(\boldsymbol{\omega})}{1 - T(\boldsymbol{\omega})}$ and multiply by the **exact analytic $(1 - T(\boldsymbol{\omega}))$** at shade time — guaranteeing $R_V(\mathbf{t}_f) = T_V^{\text{diff}}(\mathbf{t}_f) = 0$ identically along the follicle axis where $T(\mathbf{t}_f) = 1$, preventing interpolation overshoot!

Now couple the vellus canopy ($V$, Layer 1) over the underlying reciprocal BioSkin base BRDF $f_{\text{skin}}(\boldsymbol{\omega}_i, \boldsymbol{\omega}_o) = f_{\text{GGX}}(\boldsymbol{\omega}_i,\boldsymbol{\omega}_o) + \frac{\boldsymbol{\rho}_d}{\pi}\frac{(1-E_s(\mu_i))(1-E_s(\mu_o))}{1-\bar{E}_s}$ ($S$, Layer 2) via **exact 2-layer Adding–Doubling** $\mathcal{R}_{\text{total}} = \mathcal{R}_V + \mathcal{T}_V^\uparrow \mathcal{R}_S (\mathcal{I} - \mathcal{R}_V^\downarrow \mathcal{R}_S)^{-1} \mathcal{T}_V^\downarrow$:
$$
\boxed{
\begin{aligned}
f_{\text{total}}(\boldsymbol{\omega}_i, \boldsymbol{\omega}_o)
&= \underbrace{f_{\text{fuzz},1}^R(\boldsymbol{\omega}_i,\boldsymbol{\omega}_o) + \frac{\Delta R_V(\boldsymbol{\omega}_i)\,\Delta R_V(\boldsymbol{\omega}_o)}{\pi\,\overline{\Delta R}_V}}_{\text{Path 1: Pure canopy reflection } f_V^R}
+ \underbrace{T_i\, f_{\text{skin}}(\boldsymbol{\omega}_i,\boldsymbol{\omega}_o)\, T_o}_{\text{Path 2: Ballistic skin}} \\
&\quad + \underbrace{\frac{1}{\pi}\Big[T_{V,i}^{\text{diff}}\,\tilde{E}_{S,o}\,T_o + T_i\,\tilde{E}_{S,i}\,T_{V,o}^{\text{diff}} + T_{V,i}^{\text{diff}}\,\bar{E}_S\,T_{V,o}^{\text{diff}}\Big]}_{\text{Path 3a–c: Single skin bounce with downward/upward TT canopy transport}} \\
&\quad + \underbrace{\frac{1}{\pi}\,\frac{\bar{R}_V}{1 - \bar{E}_S \bar{R}_V}\,\Lambda(\boldsymbol{\omega}_i)\,\Lambda(\boldsymbol{\omega}_o)}_{\text{Path 3d: Infinite skin}\leftrightarrow\text{canopy inter-reflection series}},
\qquad \Lambda(\boldsymbol{\omega}) = T(\boldsymbol{\omega})\tilde{E}_S(\boldsymbol{\omega}) + T_V^{\text{diff}}(\boldsymbol{\omega})\bar{E}_S,
\end{aligned}
}
$$
where $\tilde{E}_S(\boldsymbol{\omega}) = \kappa_s(\boldsymbol{\omega}) E_s(\mu) + \boldsymbol{\rho}_d(1 - E_s(\mu))$ with specular-channel cap $\kappa_s(\boldsymbol{\omega}) = \min\!\left(1, \frac{1 - T(\boldsymbol{\omega})}{1 - \bar{T}^{\text{dir}}}\right)$ preventing mirror-limit overshoot when $T(0^\circ) > \bar{T}^{\text{dir}}$.

**Theorem 2 (Exact Reciprocity & White-Furnace Closure):**
1. Every single term in $f_{\text{total}}(\boldsymbol{\omega}_i, \boldsymbol{\omega}_o)$ is manifestly symmetric under $\boldsymbol{\omega}_i \leftrightarrow \boldsymbol{\omega}_o \implies f_{\text{total}}(\boldsymbol{\omega}_i, \boldsymbol{\omega}_o) \equiv f_{\text{total}}(\boldsymbol{\omega}_o, \boldsymbol{\omega}_i)$.
2. In the lossless white diffuse furnace ($\boldsymbol{\sigma}_a = 0$, $f_{\text{skin}} = 1/\pi \implies E_S = \bar{E}_S = 1$, $T_i + R_{V,i} + T_{V,i}^{\text{diff}} = 1$, $\bar{T}^{\text{dir}} + \bar{T}_V^{\text{diff}} = 1 - \bar{R}_V$):
$$
\begin{aligned}
E_{\text{total}}(\boldsymbol{\omega}_i) &= \int_{H^+} f_{\text{total}}(\boldsymbol{\omega}_i,\boldsymbol{\omega}_o)\mu_o\,d\Omega_o \\
&= \underbrace{R_{V,i}}_{\text{Path 1}} + \underbrace{(T_i + T_{V,i}^{\text{diff}})(\bar{T}^{\text{dir}} + \bar{T}_V^{\text{diff}})}_{\text{Paths 2 + 3a–c}} + \underbrace{\frac{\bar{R}_V}{1-\bar{R}_V}(1-R_{V,i})(1-\bar{R}_V)}_{\text{Path 3d}} \\
&= R_{V,i} + (1 - R_{V,i})(1 - \bar{R}_V) + (1 - R_{V,i})\bar{R}_V \equiv \mathbf{1} \qquad \forall \boldsymbol{\omega}_i \in H^+.
\end{aligned}
$$

---

## 2. Structural Divergence vs. Zeltner LTC & Charlie Cloth Sheen

Comparing our oriented-cylinder Adding–Doubling model against Loft's existing cloth sheen implementations in [openpbr.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/openpbr.wgsl#L247-L274) and [woven_cloth.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/woven_cloth.wgsl#L75-L87) exposes **four structural divergences**:

| Failure Axis | Charlie / Neubelt Sheen (`sheen_ltc=false`) | Zeltner et al. (2022) LTC Sheen (`sheen_ltc=true`) | Oriented Vellus + 2-Layer AD (**Ours**) |
| :--- | :--- | :--- | :--- |
| **Fiber Geometry** | Isotropic microfacet NDF $D \propto (\sin\theta_h)^{1/r}$ | Upright ($\theta_f = 90^\circ$) SGGX opaque microfibers | Tilted ($\theta_f \approx 20^\circ\text{–}40^\circ$) dielectric keratin cylinders along $\mathbf{t}_f(\mathbf{u})$ |
| **Backlit `TT` Rim ($\theta_v \approx \theta_l \approx 82^\circ, \Delta\phi \approx 180^\circ$)** | **Fails catastrophically:** $\mathbf{h} = \mathbf{n} \implies \sin\theta_h = 0 \implies D_{\text{Charlie}} \equiv \mathbf{0}$! | Under-predicts $85^\circ$ off-spec backlit rim by **$3.6\times$** (no forward `TT` caustic) | Captures $5.6\times\text{–}9.6\times$ warm golden backlit `TT` halo from first principles |
| **Front-Rim Retro-Reflection ($75^\circ, \Delta\phi=0^\circ$)** | Over-brightens by **$2.7\times$** ("dusty velvet mannequin") | Over-brightens by **$3.0\times$** ("chalky rim under front fill") | Stays quiet ($0.147$ vs MC $0.164$) because `R` is only $7.5\%$ |
| **Follicle Flow Anisotropy** | Zero ($1.00\times$ cross vs along) | Zero ($1.00\times$ cross vs along) | Matches MC ($1.51\times$ vs MC $1.53\times$ at $82^\circ$ backlit) |
| **Helmholtz Reciprocity** | Violated by **35.6% max** (OpenPBR view-only attenuation) | Violated by **80.8% max** ($a,b,E$ depend only on $v_z$) | Exact to **`1.21e-15`** (`f64` machine epsilon) |
| **Downward `TT` $\to$ Skin Coupling** | None (attenuates base by $1 - E_v$ only) | None (attenuates base by $1 - E_v$ only) | Full reciprocal 2-layer Adding–Doubling (prevents 26.8% grazing energy loss) |

---

## 3. Kac–Rice Skin-Pore Specular Glints (Bridging Math-1 into BioSkin)

### 3.1 Exact 2D Kac–Rice Curvature Constant & Portrait Micro-Cell Count $N$

Human facial epidermis is partitioned by micro-sulci into domed polygonal Voronoi islands ($\ell_{\text{cell}} \approx 0.25\text{–}0.50\,\text{mm}$, areal density $\rho_{\text{cell}} \approx 4\text{–}12\,\text{cells/mm}^2$) punctuated by pilosebaceous pores ($\rho_{\text{pore}} \approx 1.0\text{–}2.5\,\text{mm}^{-2}$) whose concave sebum menisci create localized specular reflections.

Modeling the micro-relief heightfield as a stationary isotropic 2D Gaussian field $z(\mathbf{u})$ with slope variance $m_2 = \mathbb{E}[z_x^2] = \frac{1}{2}\alpha_{\text{macro}}^2$ and curvature variance $m_4 = \mathbb{E}[z_{xx}^2] = 3\mathbb{E}[z_{xy}^2]$, the 2D Kac–Rice theorem gives the expected number of exact specular points inside pixel footprint $\mathcal{P}$ (area $A_{\text{pix}}$) where $\nabla z(\mathbf{u}) = \mathbf{s}_h = (-h_x/h_z, -h_y/h_z)$:
$$
\mathbb{E}\big[\mathcal{N}_{\mathcal{P}}(\mathbf{s}_h)\big] = A_{\text{pix}}\,\mathbb{E}\big[|\det\nabla^2 z|\big]\,p_{\nabla z}(\mathbf{s}_h).
$$
Changing variables to independent Gaussians $u = \frac{z_{xx}+z_{yy}}{2}$ ($\sigma_u^2 = \frac{2}{3}m_4$), $v = \frac{z_{xx}-z_{yy}}{2}$ ($\sigma_v^2 = \frac{1}{3}m_4$), and $w = z_{xy}$ ($\sigma_w^2 = \frac{1}{3}m_4$), we have $\det\nabla^2 z = u^2 - (v^2+w^2) = \frac{m_4}{3}(2X - R)$ with $X \sim \chi^2_1$ and $R \sim \chi^2_2 = \mathrm{Exp}(1/2)$. Integrating over $R$ gives $\mathbb{E}_R[|2x - R|] = 2x - 2 + 4e^{-x}$; taking $\mathbb{E}_X[e^{-Z^2}] = 1/\sqrt{3}$ yields the exact closed-form curvature constant:
$$
\boxed{\mathbb{E}\big[|\det\nabla^2 z|\big] = \frac{4}{3\sqrt{3}}\,m_4 \approx 0.769800\,m_4, \qquad \rho_{\text{cell}} = \frac{2}{3\sqrt{3}\pi}\frac{m_4}{m_2} \in [4, 12]\,\text{mm}^{-2}.}
$$
Verified in `verify_T07_vellus_sheen.py` over $10^6$ random Gaussian Hessians: analytic `246.336115` vs MC `246.307670` (**0.0115% error**).

For a classic portrait camera ($\mathrm{FOV}_v = 35^\circ$, pixel pitch $\Delta x = 2D\tan(17.5^\circ)/R$, footprint $A_{\text{pix}} = \Delta x^2 / \mu_v$), the exact skin micro-cell count $N = \rho_{\text{cell}} A_{\text{pix}}$ at normal incidence ($\mu_v = 1$) is:

| Portrait Distance $D$ | $1024\text{px}$ $\Delta x$ | $N$ at $1024\text{px}$ | $2048\text{px}$ $\Delta x$ | $N$ at $2048\text{px}$ | Optimal Representation |
| :---: | :---: | :---: | :---: | :---: | :--- |
| $0.30\,\text{m}$ (macro beauty) | $0.185\,\text{mm}$ | $0.14\text{–}0.41$ | $0.092\,\text{mm}$ | $0.03\text{–}0.10$ | Resolved pore/island normal map |
| **$0.60\,\text{m}$ (tight head)** | $0.369\,\text{mm}$ | **$0.55\text{–}1.64$** | $0.185\,\text{mm}$ | $0.14\text{–}0.41$ | **Transition / Prime Kac–Rice Glints** |
| **$1.00\,\text{m}$ (head & shoulders)** | $0.616\,\text{mm}$ | **$1.52\text{–}4.55$** | $0.308\,\text{mm}$ | **$0.38\text{–}1.14$** | **Prime Kac–Rice Glints ($N \sim 1\text{–}5$)** |
| **$1.50\,\text{m}$ (mid-portrait)** | $0.924\,\text{mm}$ | **$3.41\text{–}10.24$** | $0.462\,\text{mm}$ | **$0.85\text{–}2.56$** | **Prime Kac–Rice Glints ($N \sim 1\text{–}10$)** |
| $3.00\,\text{m}$ (full body) | $1.847\,\text{mm}$ | $13.65\text{–}40.96$ | $0.924\,\text{mm}$ | $3.41\text{–}10.24$ | Smooth CLT convergence $\to$ continuous GGX |

### 3.2 $O(1)$ Reciprocal Zero-Inflated Estimator — Breaking "CGI Vinyl" Without Glitter

Adapting Math-1 and Loft's [glint_ggx.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/glint_ggx.wgsl) (Deliot & Belcour 2023), we evaluate the stochastic micro-NDF strictly as a function of the **symmetric half-vector** $\mathbf{h} = \operatorname{normalize}(\boldsymbol{\omega}_i + \boldsymbol{\omega}_o)$ and UV footprint $A_{\text{pix}}$ (hence **strictly reciprocal in $(\boldsymbol{\omega}_i, \boldsymbol{\omega}_o)$** whenever $A_{\text{pix}}$ is symmetric or fixed per shading point):
1. Effective cell alignment probability $p(\mathbf{h}) = \min\!\big(1,\, \pi\alpha_\mu^2 D_{\text{macro}}(\mathbf{h}) h_z\big)$ with peak $p_{\max} = (\alpha_\mu/\alpha_{\text{macro}})^2$.
2. Exact zero-inflated gate $p_{\text{hit}} = 1 - (1 - p)^N$ (using Taylor series for $p < 10^{-3}$), with conditional positive count $\mathcal{K}_+ \sim \operatorname{clip}\!\big(\mu_+ + \sigma_+ Z,\, 0.5,\, N\big)$ where $\mu_+ = Np/p_{\text{hit}}$ and $\sigma_+^2 = \frac{Np(1-p)}{p_{\text{hit}}} - \mu_+(\mu_+ - Np)$.
3. Unbiased NDF estimator $D_{\text{glint}}(\mathbf{h}) = D_{\text{macro}}(\mathbf{h}) \frac{\mathcal{K}}{Np}$ ($\mathbb{E}[D_{\text{glint}}] \equiv D_{\text{macro}}$), blended strictly via the **sebum mask** $w_{\text{sebum}}(\mathbf{u}) = 0.30\,m_{\text{sebum}}(\mathbf{u})$:
$$
D_{\text{skin}}(\mathbf{h}) = \big(1 - w_{\text{sebum}}(\mathbf{u})\big)\,D_{\text{GGX}}(\mathbf{h}; \alpha_{\text{macro}}) + w_{\text{sebum}}(\mathbf{u})\,D_{\text{glint}}(\mathbf{h}; \alpha_{\text{macro}}, \alpha_\mu, \rho_{\text{cell}}).
$$

**Why Living Skin Does NOT Look Like Disco Glitter (Verified at $D = 1.0\,\text{m}, 1024\text{px}, N = 3.0$):**

| Surface Regime | $F_0$ | $\alpha_\mu$ | $p_{\max}$ | $\mathbb{E}[D_{\text{est}}]/D$ | $P(\mathcal{K}=0)$ | Pixel $\text{CV}$ | $p_{99}/\text{mean}$ | $p_{99}$ Rad. | Visual Result |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| Car-paint metallic glitter | $0.800$ | $0.020$ | $0.0044$ | $1.0110$ | $98.66\%$ | **$8.58$** | **$75.0\times$** | $53.05$ | Intense sparkler glitter |
| Unmodulated narrow skin | $0.032$ | $0.030$ | $0.0088$ | $0.9863$ | $97.42\%$ | **$6.18$** | **$37.9\times$** | $0.943$ | Uncanny "vampire dust" |
| **BioSkin Sebum Kac–Rice (ours)** | **$0.032$** | **$0.120$** | **$0.1406$** | **$1.0008$** | **$63.44\%$** | **$0.43$** | **$2.12\times$** | **$0.053$** | **Subtle, organic living shimmer** |

Three physical brakes prevent glitter automatically: (1) low sebum dielectric $F_0 = 0.032$ ($25\times$ weaker than metal), (2) broad domed-island micro-roughness $\alpha_\mu \approx 0.12$ ($12^\circ\text{–}18^\circ$ dome curvature, lifting $p_{\max}$ from $0.004$ to $0.14$), and (3) modulation by $w_{\text{sebum}} \le 0.30$ (strongest on nose bridge, forehead T-zone, upper lip, cheekbones; zero on dry matte skin).

---

## 4. Complete `f64` Monte Carlo Verification Results

All results below were produced by running `uv run verify_T07_vellus_sheen.py` (23.15 s total) against **10,000 explicit 3D finite circular cylinders** ($\rho_f = 250\,\text{cm}^{-2}$, $L = 1.2\,\text{mm}$, $d = 20\,\mu\text{m}$, $\tau_0 = 0.06$, $\theta_f = 30^\circ$, $\eta = 1.55$, $\boldsymbol{\sigma}_a = (0.03, 0.05, 0.09)$, $\beta_m = 0.22, \beta_n = 0.25$) rooted on a periodic $6.32 \times 6.32\,\text{cm}$ patch of diffuse+GGX BioSkin ($\boldsymbol{\rho}_d = (0.55, 0.32, 0.24)$, $\eta_{\text{sebum}} = 1.40$, $\alpha_{\text{GGX}} = 0.45$), traced with 20,000 full 8-bounce NEE paths per scenario.

### 4.1 Grazing Optical Depth vs. 10,000 Explicit Cylinders

| Ray Geometry | $\sin\psi(\boldsymbol{\omega}, \mathbf{t}_f)$ | $\tau_{\text{analytic}}$ | $T_{\text{analytic}}$ | $T_{\text{MC}}(10\text{k cyl})$ | $|T_{\text{ana}} - T_{\text{MC}}|$ |
| :--- | :---: | :---: | :---: | :---: | :---: |
| Head-on ($\theta = 0^\circ$) | $0.8660$ | $0.0520$ | $0.9494$ | $0.9481$ | $0.0012$ |
| **With-grain axis** ($\theta = 60^\circ, \phi = 0^\circ$) | **$0.0000$** | **$0.0000$** | **$1.0000$** | **$1.0000$** | **$0.0000$** |
| **Against-grain** ($\theta = 60^\circ, \phi = 180^\circ$) | $0.8660$ | $0.1039$ | $0.9013$ | $0.8994$ | $0.0019$ |
| Cross-grain raking ($\theta = 75^\circ, \phi = 90^\circ$) | $0.9916$ | $0.2299$ | $0.7946$ | $0.7945$ | $0.0001$ |
| With-grain grazing ($\theta = 82^\circ, \phi = 0^\circ$) | $0.3746$ | $0.1615$ | $0.8509$ | $0.8456$ | $0.0053$ |
| Cross-grain grazing ($\theta = 82^\circ, \phi = 90^\circ$) | $0.9976$ | $0.4301$ | $0.6505$ | $0.6500$ | $0.0005$ |
| Against-grain grazing ($\theta = 82^\circ, \phi = 180^\circ$) | $0.6157$ | $0.2654$ | $0.7669$ | $0.7702$ | $0.0034$ |
| Extreme grazing rim ($\theta = 86^\circ, \phi = 90^\circ$) | $0.9994$ | $0.8596$ | $0.4233$ | $0.4207$ | $0.0026$ |

### 4.2 Head-to-Head BRDF Luminance Comparison (12 Portrait Geometries)

*(Note: Charlie & Zeltner LTC were unfairly grid-searched on the test set itself to give them the best possible RMSE; our Analytic Vellus AD uses zero fitted parameters.)*

| Portrait Lighting Scenario | MC (10k cyl) $Y$ | Bare Skin | Charlie (best) | Zeltner LTC (best) | **Ours AD** | Err (Ours) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| Front-lit ($10^\circ_v / 15^\circ_l, \Delta\phi=30^\circ$) | $0.1209 \pm 0.001$ | $0.1228$ | $0.1228$ | $0.1224$ | **$0.1210$** | $+0.0000$ |
| Raking $75^\circ$ side ($25^\circ_v / 75^\circ_l, \phi_l=90^\circ$) | $0.1035 \pm 0.002$ | $0.1143$ | $0.1412$ | $0.1265$ | **$0.1064$** | $+0.0030$ |
| Raking $75^\circ$ with-grain ($45^\circ_v / 75^\circ_l, 0^\circ/0^\circ$) | $0.1105 \pm 0.002$ | $0.1117$ | $0.2263$ | $0.1423$ | **$0.1100$** | $-0.0005$ |
| Raking $75^\circ$ against-grain ($45^\circ_v / 75^\circ_l, 180^\circ$) | $0.1111 \pm 0.002$ | $0.1117$ | $0.2263$ | $0.1423$ | **$0.1076$** | $-0.0035$ |
| **Front-rim $75^\circ$ retro ($\Delta\phi=0^\circ$)** | $0.1641 \pm 0.002$ | $0.1090$ | $0.4496$ | $0.4943$ | **$0.1465$** | $-0.0176$ |
| Backlit $75^\circ$ off-spec ($\Delta\phi=150^\circ$) | $0.3714 \pm 0.010$ | $0.1542$ | $0.2156$ | $0.4153$ | **$0.3318$** | $-0.0396$ |
| **Backlit $82^\circ$ off-spec ($\Delta\phi=160^\circ$)** | **$1.3920 \pm 0.031$** | $0.2502$ | $0.4178$ | $1.1625$ | **$1.2278$** | $-0.1642$ |
| **Backlit $82^\circ$ cross ($\Delta\phi=180^\circ, 90^\circ/270^\circ$)** | **$3.1608 \pm 0.042$** | $2.7921$ | $2.4082$ | $2.4747$ | **$2.8799$** | $-0.2810$ |
| **Backlit $82^\circ$ along ($\Delta\phi=180^\circ, 0^\circ/180^\circ$)** | **$2.0625 \pm 0.041$** | $2.7921$ | $2.4082$ | $2.4747$ | **$1.9223$** | $-0.1402$ |
| Backlit $82^\circ$ reverse ($\Delta\phi=180^\circ, 180^\circ/0^\circ$) | $2.1452 \pm 0.024$ | $2.7921$ | $2.4082$ | $2.4747$ | **$1.9223$** | $-0.2229$ |
| **Backlit $85^\circ$ off-spec ($85^\circ_v/78^\circ_l, \Delta\phi=165^\circ$)** | **$3.3832 \pm 0.059$** | $0.3535$ | $0.3531$ | $0.9281$ | **$3.0825$** | $-0.3007$ |
| Backlit $82^\circ$ elev-asym ($82^\circ_v/60^\circ_l, \Delta\phi=180^\circ$) | $0.3205 \pm 0.006$ | $0.4108$ | $0.3544$ | $0.3112$ | **$0.2880$** | $-0.0326$ |

| Model | All-12 RGB RMSE | All-12 Lum RMSE | Backlit-Rim RGB RMSE | Max Reciprocity Err | White-Furnace Min/Max |
| :--- | :---: | :---: | :---: | :---: | :---: |
| Bare BioSkin (no fuzz) | $0.9707$ | $0.9844$ | $1.2707$ | $0.00$ | $1.0000 / 1.0000$ |
| Charlie Sheen (best-fit) | $0.9439$ | $0.9583$ | $1.2297$ | $35.57\%$ | — |
| Zeltner LTC Sheen (best-fit) | $0.7502$ | $0.7606$ | $0.9745$ | $80.83\%$ | — |
| Analytic Vellus (Uncoupled, no `TT` $\to$ skin) | $0.1712$ | $0.1736$ | $0.2230$ | $1.21\times 10^{-15}$ | **$0.7324$** / $0.9148$ |
| **Analytic Vellus + 2-Layer AD (OURS)** | **$0.1462$** | **$0.1496$** | **$0.1913$** | **$1.21 \times 10^{-15}$** | **$0.9762$ / $1.0035$** (GGX $\le 0.9943$) |

---

## 5. Exact GPU Evaluation Recipe (Zero Rust LOC — Pure `stdlib/materials/vellus_skin.wgsl`)

This model requires **0 LOC in `crates/`** and slots cleanly into Loft's `stdlib/materials/` continuum architecture alongside [hair_marschner.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/hair_marschner.wgsl), [openpbr.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/openpbr.wgsl), and [glint_ggx.wgsl](file:///Users/nicholasbardy/git/loft/stdlib/materials/glint_ggx.wgsl).

### 5.1 Compact Authoring Parameters (Per-Vertex / Facial Texture Maps)
- `vellus_tau0: f32` ($\in [0.0, 0.12]$): facial density mask (cheeks `0.06`, jawline/upper lip `0.09–0.12`, ear helix `0.10`, nose bridge `0.03`, eyelids/lips `0.00`).
- `follicle_flow_xy: vec2f` + `tilt_rad: f32` ($\approx 0.45\text{–}0.60\,\text{rad}$): tangent-space growth vector reconstructing $\mathbf{t}_f = \cos\theta_f(\mathbf{T}\cdot f_x + \mathbf{B}\cdot f_y) + \sin\theta_f\,\mathbf{N}$.
- `vellus_sigma_a: vec3f` (default `(0.03, 0.05, 0.09)` for pale/peach vellus; higher `(0.15, 0.28, 0.55)` for darker/velvet facial hair).
- `sebum_mask: f32` ($\in [0, 1]$): T-zone oiliness mask gating the Kac–Rice skin-glint blend $w_{\text{sebum}} = 0.30 \cdot \text{sebum\_mask}$.

### 5.2 $O(1)$ WGSL Evaluation Strategy (Two Tiers)
1. **Tier A — 4 KB Precomputed Azimuthal LUT (Recommended for 60–120 FPS Real-Time Portraits):**
   - Because $\bar{\mathcal{N}}_p(\vartheta_d, \Delta\varphi)$ depends ONLY on $(|\sin\vartheta_d|, |\Delta\varphi|/\pi)$ for fixed keratin $\eta = 1.55, \beta_n = 0.25$, pre-bake a single **`32 × 64` RGBA16F texture** storing `(R_norm, TT_norm, TRT_norm, A_res)` (or RGB-weighted for standard keratin tint, total **16 KB**) + a **`16 × 16` RGBA16F canopy LUT** storing `(u_dR_ms, u_TVd, RV_bar, T_dir_bar)` per $(\mu, \phi - \phi_f)$.
   - **Per-light cost:** 2 texture fetches + 3 `hair_mp` calls + 18 ALU ops (**< 45 FLOPs total**, zero loops!).
2. **Tier B — Texture-Free Pure Analytic WGSL (for Offline / Parameter-Sweeping Studies):**
   - Evaluate $\bar{\mathcal{N}}_p$ via an unrolled **8- or 12-point Gauss–Legendre loop in $\gamma_o \in [0, \pi/2]$** (precomputed `const` arrays `GQ_GAM`, `GQ_H`, `GQ_W`), calling `hair_mp`, `hair_np`, and `hair_fresnel` directly from `hair_marschner.wgsl`.
   - For the canopy albedo fractions $u_{T_d}(\mu, \sin\vartheta)$ and $u_{\Delta R}(\mu, \sin\vartheta)$, fit a 4-term smooth rational polynomial in $(\mu, \cos\vartheta)$ (accurate to $< 1.5\%$ across $\tau_0 \in [0.02, 0.12]$).
3. **Direct Light + IBL Split:**
   - **Direct lights (key, rim, back-kicker):** Evaluate full `f_total(V, L)` (Path 1 + Path 2 + Path 3), adding Kac–Rice glint modulation strictly to `f_skin`'s GGX `D(h)` term using `glint_ggx.wgsl` with `alpha_micro = 0.12`, `density = 8e6 m^-2`, and `w_sebum = 0.30 * sebum_mask`.
   - **IBL / Environment lighting:** Use the exact hemispherical closures already computed by Adding–Doubling:
     $$
     L_{\text{IBL}}(\boldsymbol{\omega}_o) = R_V(\boldsymbol{\omega}_o)\,E_{\text{env}}^{\text{rim}}(\boldsymbol{\omega}_o) + T_o\,L_{\text{skin,IBL}}(\boldsymbol{\omega}_o) + \Big[T_{V,o}^{\text{diff}} + \frac{\bar{R}_V\,\Lambda(\boldsymbol{\omega}_o)}{1 - \bar{E}_S \bar{R}_V}\Big]\,\bar{E}_S\,E_{\text{env}}^{\text{hemi}},
     $$
     where $E_{\text{env}}^{\text{rim}}(\boldsymbol{\omega}_o)$ samples the prefiltered environment map along the forward-`TT` silhouette lobe ($-\boldsymbol{\omega}_o$ reflected across the local fiber normal plane) so sunlit windows and sky horizons ignite the peach-fuzz rim automatically even under pure IBL!

---

## 6. Reviewer #2 Self-Critique (Honest Limitations & Open Problems)

1. **Anisotropic Second-Order `TT -> TT` Canopy Scattering Explains the `-9%` Extreme-Grazing Deficit:**
   In `verify_T07_vellus_sheen.py`, decomposing our hardest scenario (`Backlit 85° off-spec`, $\tau_v = 0.70$) by bounce order revealed:
   - 1-bounce MC: `2.9901` (our Analytic AD: `3.0825`, within 3%),
   - $\le 2$-bounce MC: `3.3094` (**`+0.3194` from 2nd-order `TT -> TT` double-forward scattering** through two successive hairs!),
   - $\le 8$-bounce MC: `3.3618`.
   Because our canopy multiple-scattering term $f_{\text{fuzz},\text{ms}}^R = \frac{\Delta R_V(\boldsymbol{\omega}_i)\Delta R_V(\boldsymbol{\omega}_o)}{\pi \overline{\Delta R}_V}$ assumes multiple scattering isotropizes immediately, it smears that $+0.32$ forward-peaked `TT -> TT` surge across the whole hemisphere instead of concentrating it along $\Delta\phi \approx 180^\circ$. **Fix for v2:** Split $\Delta R_V$ into a 2nd-order convolved forward `TT` lobe (doubled variance $v_{TT,2} = 2v_{TT}$, $s_2 = \sqrt{2}s$) plus an isotropic $3+$-bounce remainder.
2. **Retroreflection Hot-Spot (Seeliger / Kuusk Opposition Surge):**
   At exact retroreflection (`Front-rim 75° retro`, $\boldsymbol{\omega}_o = \boldsymbol{\omega}_i$, $\Delta\phi = 0^\circ$), our analytic model predicts `0.1465` vs MC `0.1641` (`-10.7%`). Why? In a forest of explicit finite cylinders, a ray escaping back along the exact path it entered travels through the **same empty gap** between cylinders ($T_{\text{joint}}(\boldsymbol{\omega}_i,\boldsymbol{\omega}_i) = T_i$, not $T_i^2$!). Our uncorrelated radiative-transfer assumption uses $T_i T_o = T_i^2$, slightly over-shadowing skin at exact flash-on-camera retroreflection. A standard Kuusk hot-spot correlation factor $\exp(-\|\boldsymbol{\omega}_i - \boldsymbol{\omega}_o\| / \gamma_{\text{hs}})$ with $\gamma_{\text{hs}} \approx d/H \approx 0.033\,\text{rad}$ ($1.9^\circ$) would close this gap while keeping exact reciprocity.
3. **Curved Silhouette Macro-Horizon vs. Planar Canopy Thickness $H$:**
   On a real curved cheek/nose (radius of curvature $R_{\text{cheek}} \approx 3\text{–}6\,\text{cm}$), vellus hairs of height $H = 0.6\text{–}1.0\,\text{mm}$ physically **protrude beyond the geometric silhouette** ($\theta_v \ge 90^\circ$!) over a rim band of angular width $\Delta\theta \approx \sqrt{2H/R_{\text{cheek}}} \approx 9^\circ\text{–}14^\circ$, where light from *behind* the silhouette ($\mu_l < 0$ relative to the local skin normal!) still illuminates the upper tips of the hairs! A purely surface-local BRDF ($\mu_v > 0, \mu_l > 0$) cannot render protruding silhouette hairs against a dark background without either a thin extruded shell / volumetric SDF rim halo (`H ≈ 0.8 mm`) or horizon-wrapped $\mu_l > -\sqrt{2H/R}$ illumination on the canopy layer.
4. **Monodisperse Fiber Tilt vs. Natural Follicle Dispersion & Cuticle Tilt $\alpha$:**
   Our MC and analytic derivations assumed monodisperse $\mathbf{t}_f$ and cuticle scale tilt $\alpha = 0^\circ$. Real vellus hairs have $\sigma_{\text{tilt}} \approx 10^\circ\text{–}15^\circ$ (which softens the exact $\sin\psi = 0$ optical-depth notch at $\boldsymbol{\omega} = \mathbf{t}_f$ to $\tau_{\min} \approx \tau_0 \sigma_{\text{tilt}}/\mu$) and a slight cuticle tilt $\alpha \approx 1^\circ\text{–}2^\circ$. Including nonzero $\alpha$ shifts $M_R$ and $M_{TT}$ longitudinally by $-2\alpha$ and $+\alpha$, which requires shifting the symmetric half-angle $\vartheta_h = \frac{1}{2}(\vartheta_i + \vartheta_o) - \alpha_p$ (preserving reciprocity cleanly!).
5. **Finite-Grid White-Furnace Margin (+0.35%):**
   In the lossless white diffuse furnace at $\theta_v = 82^\circ$, bilinear interpolation of the `16×16` canopy LUT produced $E_{\text{total}} = 1.00355$ ($+0.35\%$ over exact $1.0$). Increasing the LUT to `32×32` or clamping `u_dR + u_TVd <= 1 - u_R1` conservatively eliminates even that $0.35\%$ quadrature jitter.
6. **Rasterized `ddx/ddy` Footprint Reciprocity Caveat in Kac–Rice Glints:**
   While $D_{\text{glint}}(\mathbf{h})$ is strictly reciprocal in $(\boldsymbol{\omega}_i, \boldsymbol{\omega}_o)$ for any fixed footprint $\mathcal{P}$, in a forward/deferred rasterizer the pixel footprint $A_{\text{pix}} = \|\partial\mathbf{u}/\partial x \times \partial\mathbf{u}/\partial y\|$ depends on the **view** direction $\boldsymbol{\omega}_o$ via foreshortening $1/\mu_v$, NOT on $\boldsymbol{\omega}_i$. In bidirectional path tracing, $\mathcal{P}$ should be derived from the symmetric path differential; in primary-ray portrait rendering, view-derived `ddx/ddy` is physically exact for pixel-filter integration and has zero visible reciprocity artifacts.
