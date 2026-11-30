# Physically Based Leaf & Foliage Rendering — Paper Study & Loft Implementation Guide

> **Diagnosis of the "Construction-Paper Leaf" Artifact:** Even with 10× more leaf geometry, leaves still read like cut-out green paper whenever a renderer uses (1) a single-sided uniform diffuse albedo, (2) no uncolored dielectric cuticle Fresnel specular on the upper face, (3) identical front/back optical properties, (4) flat untextured vein/thickness geometry, and (5) single-bounce grey-dark AO in canopy crevices instead of chlorophyll-saturated multi-scattering.

---

## 1. Foundational Literature Synthesis

### 1.1 PROSPECT Radiative Transfer Model — Jacquemoud & Baret (1990)
- Models a leaf as $N$ homogeneous elementary plates separated by air spaces, parameterized by **mesophyll structure $N$**, **chlorophyll $C_{ab}$**, **equivalent water thickness $C_w$**, and **dry matter $C_{dm}$**.
- **Critical Graphics Insight — $T(\lambda) \neq R(\lambda)$:**
  - Reflected light off the upper palisade layer carries a deeper, cooler blue-green hue (strong blue absorption, moderate red absorption).
  - Transmitted light passing all the way through the spongy mesophyll undergoes longer effective optical path length $\tau(\lambda) = \sigma(\lambda)\,\delta$: red and blue attenuate exponentially faster than green-yellow (~550–570 nm), so **transmitted radiance shifts strongly toward warm luminous chartreuse / yellow-green**, NOT a scaled copy of surface albedo!

### 1.2 Bifacial Leaf Anatomy & Cuticle Optics — Baranoski & Rokne (1997 ABM, 2001 FSM)
- Real broadleaf and fern fronds are **structurally bifacial (asymmetric)**:
  - **Adaxial (upper) face:** Covered by an **epicuticular waxy cuticle** (dielectric IOR $n \approx 1.42\text{--}1.52 \Rightarrow F_0 \approx 0.030\text{--}0.043$) over tightly packed dark-green palisade parenchyma. Produces a **crisp, UNCOLORED (white/sky-tinted) dielectric Fresnel reflection** whose micro-roughness ($\alpha \approx 0.22\text{--}0.42$, dropping to $0.10\text{--}0.16$ when wet with dew) varies across epidermal papillae cells and veins.
  - **Abaxial (lower) face:** Spongy mesophyll + stomatal cavities + fine trichome hairs → **paler, warmer/greyer green albedo** ($+25\text{--}40\%$ higher diffuse reflectance), **higher roughness** ($\alpha \approx 0.65\text{--}0.85$), and strong velvety grazing retro-scatter.
- **Why paper happens without this:** Paper is symmetric matte cellulose with no dielectric wax layer. Adding uncolored adaxial Fresnel specular (catching the cool sky dome & warm lantern glints) plus a paler matte abaxial underside immediately breaks the "construction paper" illusion.

### 1.3 Spatially-Variant Leaf BRDF/BTDF — Wang et al. (SIGGRAPH 2005)
- *"Real-Time Rendering of Plant Leaves"* decomposes leaf appearance into:
  $$f_r(\omega_i, \omega_o) = F(\omega_i, h; n_{\text{wax}})\,\frac{D(h;\alpha)\,G(\omega_i,\omega_o)}{4(\mathbf{n}\cdot\omega_i)(\mathbf{n}\cdot\omega_o)} + (1 - F(\omega_i))\,(1 - F(\omega_o))\,\frac{\rho_d(x)}{\pi}$$
  $$f_t(\omega_i, \omega_o) = (1 - F(\omega_i))\,(1 - F(\omega_o))\,\left(\frac{\tau_d(x)}{\pi} + \tau_{\text{fwd}}(x)\,p_{\text{HG}}(\omega_i\cdot\omega_o;\,g)\right)$$
- Key lesson: **Energy-conserving $(1-F)$ Fresnel coupling!** At grazing angles where the waxy cuticle reflects the sky (`F -> 1`), the green diffuse body darkens naturally — giving leaves that iconic silvery-blue sky sheen on curved blades instead of flat matte green!

### 1.4 Venation, Thickness Maps & Directional Translucency — Habel et al. (EGSR 2007)
- *"Physically Based Real-Time Translucency for Leaves"* proves that **structural variation across the blade** is what sells realism up close:
  1. **Midrib + pinnate lateral veins:** Thick fibrous vascular bundles ($\delta_{\text{vein}} \approx 0.5\text{--}1.4\text{ mm}$) are **much thicker and less translucent** than the thin interveinal lamina ($\delta_{\text{lamina}} \approx 0.12\text{--}0.22\text{ mm}$), creating dark structural silhouettes inside backlit leaves!
  2. **3D Micro-Relief (Cupped Cross-Section + Vein Ridges):** Perturbing the shading normal along the central trough and lateral herringbone veins breaks up specular highlights into organic cellular ripples rather than flat planar gradients.
  3. **Edge Seration / Margin Curl:** Slightly curling leaf margins and tapering thickness toward tips catches rim light and thin-edge translucency.

### 1.5 Multi-Bounce Canopy Color Saturation (Inter-Leaf Radiosity)
- In a dense moss/fern mantle, ambient occlusion `ao` is **not black** — occluded rays hit *neighboring green leaves*, undergoing 2–4 bounces of chlorophyll filtering:
  $$\mathbf{E}_{\text{multi}}(\text{ao}, \rho) \approx \rho \cdot \text{ao} + \frac{\rho^2 \cdot (1 - \text{ao})}{1 - 0.65\,\rho\,(1 - \text{ao})}$$
- Because $\rho_{\text{green}}^2$ suppresses red and blue quadratically while preserving green/yellow, **shadowed pockets inside real foliage glow rich deep saturated emerald-olive**, whereas single-bounce `albedo * ao` turns inner crevices into flat muddy grey-green paper.

---

## 2. Concrete 5-Term Real-Time Leaf BSDF (For Loft `stdlib/materials/foliage.loft` & `trace.cpp`)

Given leaf blade UV `(u, v)` (`u` across blade `[0,1]`, `v` petiole-to-tip `[0,1]`), front/back flag `is_adaxial = dot(n_geo, v) >= 0`:

1. **Procedural Venation & Thickness Field $\delta(u,v)$ + Normal Perturbation $\Delta\mathbf{n}(u,v)$:**
   - Midrib along `x = 2u - 1`: `midrib = exp(-|x| / (0.08 * (1 - 0.65*v)))`.
   - Pinnate lateral veins angled at ~42°: `vein_coord = |x|*6.5 - v*11.0`, `lat = pow(0.5 + 0.5*cos(2π*vein_coord), 6.0) * smoothstep(0.05, 0.25, |x|) * (1 - smoothstep(0.75, 1.0, |x|))`.
   - Thickness: `δ = mix(0.15, 0.08, v) + 0.85 * midrib + 0.28 * lat` (mm).
   - Perturb normal along the midrib V-trough (`-sign(x) * 0.28`) + lateral vein ridges (`±0.14`) + epidermal micro-cell ripple so specular breaks organically across the blade!
2. **Bifacial Albedo & Roughness (Adaxial vs. Abaxial):**
   - Adaxial (top): deep saturated chlorophyll body, cuticle `F0 = 0.036`, base roughness `0.26–0.38` (wet dew drops/veins `0.11–0.16`).
   - Abaxial (underside): paler yellow-sage (`mix(adaxial * 1.32, [0.28, 0.34, 0.16], 0.38)`), matte roughness `0.68–0.84`, velvet trichome sheen.
3. **Energy-Conserving Uncolored Dielectric Cuticle Specular (Wang 2005):**
   - Compute Schlick Fresnel `F = F0 + (1 - F0)*(1 - N·H)^5` and grazing sky Fresnel `F_sky = F0 + (1 - F0)*(1 - N·V)^5`.
   - Reflect **light color & cool sky dome directly (UNCOLORED white/sky specular!)** via GGX cuticle lobe; attenuate diffuse by `(1 - F_sky)` so grazing blades show authentic waxy sky-sheen!
4. **Spectral PROSPECT Translucency BTDF (Jacquemoud 1990 / Habel 2007):**
   - Beer–Lambert spectral transmission per channel using chlorophyll absorption $\sigma_{\text{chl}} = (4.2,\, 1.35,\, 6.8)\text{ mm}^{-1}$:
     `T_spec = exp(-sigma_chl * δ)` → automatically transmits warm luminous yellow-green (`G >> R >> B`) in thin interveinal lamina while dark fibrous midribs (`δ ~ 1.0 mm`) stay silhouetted!
   - Combine diffuse back-illumination `max(dot(-n, l), 0) * 0.35` + forward Henyey-Greenstein lobe `pow(max(dot(v, normalize(-l + n * 0.35)), 0), 3.0) * 0.85`, weighted by `(1 - F_in) * (1 - F_out)`.
5. **Chlorophyll-Saturated Multi-Bounce Canopy Indirect:**
   - Replace grey `albedo * ao * sky` with `albedo * ao * sky + (albedo * albedo * [1.3, 1.8, 0.65]) * (1 - ao) * sky * 0.85` so dense moss/fern interiors radiate lush emerald depth instead of muddy paper shadows!
