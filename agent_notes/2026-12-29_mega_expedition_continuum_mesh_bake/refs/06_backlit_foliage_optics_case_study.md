# Reference Study 06: Real-Time Backlit Foliage Translucency & Sunlit Canopy Gaps

> **Role:** Helium-24 — Reference Harvester (research only, no code changes)  
> **Scope:** Physically grounded chlorophyll reflectance/transmittance spectra, subsurface backscatter phase functions (`g`, `pow(-V·L, p)`), epicuticular wax/cuticle specular anisotropy, and forest-canopy sunfleck exposure balance across film/AAA game pipelines (*Uncharted 4*, *Ghost of Tsushima*, *Horizon Forbidden West*, UE5 Lumen).

---

## 1. Leaf Optical Properties & Chlorophyll Transmission Spectra

Leaf radiative transfer models—notably **PROSPECT** (PROSPECT-5, PROSPECT-D, PROSPECT-MP) built on Allen's generalized plate model—decompose leaf optical behavior (400–2500 nm) into surface Fresnel reflection plus internal volumetric multiple scattering modulated by pigment absorption.

### 1.1 PROSPECT Core Parameters (Typical Healthy Broadleaf)

The elementary absorption coefficient is a linear biochemical mixture normalized by the mesophyll structure parameter $N$:

$$K(\lambda) = \frac{C_{ab}\,k_{ab}(\lambda) + C_{xc}\,k_{xc}(\lambda) + C_w\,k_w(\lambda) + C_m\,k_m(\lambda)}{N}$$

| Parameter | Physical Meaning | Typical Range | Healthy Green Leaf |
| :--- | :--- | :--- | :--- |
| $N$ | Mesophyll structure (effective internal air-cell wall plates) | `1.0 – 3.0` | `1.2 – 1.5` (broadleaf), `2.5+` (thick/needle) |
| $C_{ab}$ | Total chlorophyll $a+b$ (ratio $C_a : C_b \approx 3:1$ in PROSPECT-D/MP) | `0 – 80+` $\mu\text{g/cm}^2$ | `30 – 50` $\mu\text{g/cm}^2$ |
| $C_{xc}$ | Carotenoids (absorb blue 400–500 nm) | `1/4 – 1/3` of $C_{ab}$ | `5 – 20` $\mu\text{g/cm}^2$ |
| $C_w$ | Equivalent water thickness (SWIR dominated) | `0.005 – 0.04` cm | Minimal visible impact |
| $C_m$ | Dry matter content (SWIR + broadband baseline) | `0.002 – 0.02` $\text{g/cm}^2$ | Weak visible baseline |

### 1.2 Hemispherical Reflectance ($R$) vs. Transmittance ($T$) — LOPEX Broadleaf Benchmarks

Across healthy green broadleaf datasets (**LOPEX** / PROSPECT), visible light is dominated by chlorophyll/carotenoid absorption while the red edge (670–780 nm) flips abruptly to conservative mesophyll scattering:

| Wavelength | Band | Reflectance $R$ | Transmittance $T$ | Dominant Physics & Shading Implication |
| :--- | :--- | :--- | :--- | :--- |
| **450 nm** | Blue | `3% – 8%` | `1% – 5%` | Strong **chlorophyll $a/b$ (~430–450 nm) + carotenoid** absorption. Very little blue transmits through a leaf; sunlit backlit leaves must kill blue strongly. |
| **550 nm** | Green | `10% – 20%` | `10% – 25%` | **Green peak** (local minimum of $k_{ab}$). Note $T$ often **matches or slightly exceeds $R$** in thin broadleaves! |
| **670 nm** | Red | `3% – 7%` | `1% – 5%` | Strong **chlorophyll absorption peak** (~640–660 nm). Internal diffuse scatter collapses, so **white specular Fresnel sheen dominates** multi-angle appearance. |
| **750 nm** | Red Edge / NIR | `40% – 50%` | `40% – 50%` | Pigment absorption drops sharply past ~700 nm; refractive mismatch between hydrated cell walls ($n \approx 1.40$–$1.50$) and air spaces ($n = 1.0$) drives maximal conservative scattering ($\omega_0 \to 1$). |

**Key Practical Takeaway for Shaders:**
- Never reuse raw `base_color` unmodified as transmission tint: **absorption through the mesophyll is multiplicative (Beer-Lambert)**, not linear reflection. Transmitted light is disproportionately depleted in **blue** relative to green/yellow-green, while red rises sharply near the red edge (`680–730 nm`), pushing backlit leaves toward a **warm olive/yellow-green** *prior* to tonemapping.
- **Adaxial (upper) vs. Abaxial (lower) asymmetry:**
  - *Adaxial*: dense palisade mesophyll with high chlorophyll density → lower diffuse $R$ and $T$, smoother cuticle → sharper forward specular lobe.
  - *Abaxial*: spongy mesophyll with more air spaces, prominent venation, higher stomatal/trichome roughness → slightly brighter/broader diffuse scatter and broader specular lobe.
- **Why double-filtering matters:** In dense multi-layer canopies, two leaf transmissions square the spectrum ($T^2$): blue collapses toward zero while residual light shifts toward green/yellow-green and far-red.

---

## 2. Subsurface Backscatter Phase Functions & Real-Time Approximations

### 2.1 Physical Phase Function: Henyey-Greenstein ($g$)

Angular volume scattering inside participating media is modeled by the **Henyey-Greenstein (HG)** phase function:

$$P_{\text{HG}}(g, \psi) = \frac{1}{4\pi} \frac{1 - g^2}{\left(1 + g^2 - 2g \cos\psi\right)^{3/2}}$$

where $\cos\psi = \mathbf{V} \cdot (-\mathbf{L})$ (forward transmission peaks when looking toward the light through the leaf, i.e., $\mathbf{V} \cdot (-\mathbf{L}) \to 1$).

- **Single cell/boundary scatter vs. bulk leaf scatter:** While individual cellular structures can be strongly forward-peaked ($g > 0.8$), multiple scattering inside the multi-layer spongy/palisade mesophyll rapidly randomizes photon directions.
- **Bulk effective leaf asymmetry $g$:** Inverse modeling against radiative transfer models (PROSPECT, SLIP, 4-flux/Monte Carlo) places effective bulk leaf asymmetry around **$g \approx 0.2 \text{ to } 0.5$** (occasionally up to `0.6` depending on cell-wall mismatch and air-space geometry).
- **Visible vs. NIR:** In the visible (400–700 nm), low single-scattering albedo ($\omega_0 \ll 1$) means photons are absorbed quickly after shallow penetration; transmittance behaves nearly **Lambertian** with a superimposed forward-lobe peak on thin leaves and edges.

### 2.2 Barré-Brisebois & Bouchard (GDC 2011 / Frostbite) Approximation

Colin Barré-Brisebois and Marc Bouchard (*"Approximating Translucency for a Fast, Cheap and Convincing Subsurface Scattering Look"*, GDC 2011) replaced expensive HG evaluation/thickness tracing with a normal-distorted view-dependent power lobe:

```wgsl
// L: normalized surface-to-light vector
// V: normalized surface-to-camera vector
// N: normalized surface normal (bent/macro normal for clumps, detail normal for close-ups)
let back_dir = normalize(L + N * distortion);           // typical distortion: 0.2 .. 0.5
let back_dot = clamp(dot(V, -back_dir), 0.0, 1.0);
let back_light = pow(back_dot, power) * scale;          // sharp forward lobe (power e.g. 2..12)
let translucency = (back_light + ambient_sss) * thickness * sss_color;
```

**Why it works:**
- `distortion` (`0.2 – 0.5`) bends the transmission vector along the surface normal so flat cards exhibit internal directional scatter rather than acting like pure pinholes.
- `pow(clamp(dot(V, -back_dir), 0.0, 1.0), power)` acts as an artist-controllable proxy for a forward-peaked HG lobe (lower `power` ≈ lower `g` / diffuse glow; higher `power` ≈ tight backlit silver-lining rim).
- `thickness` is `1.0` at thin leaf blades/edges and drops toward `0.0` at midribs, petioles, and inner-clump occluded bases (baked vertex AO or texture map).

### 2.3 Unreal Engine `TwoSidedBxDF` (`ShadingModels.ush`)

UE's **Two-Sided Foliage** shading model (`SHADINGMODELID_TWOSIDED_FOLIAGE`) pairs standard front-face `DefaultLitBxDF` with a wrapped backside transmission term and view-dependent in-scattering:

```hlsl
// Core wrapped backside diffuse in TwoSidedBxDF (UE ShadingModels.ush)
half Wrap = 0.5f;
half WrapNoL = saturate((-dot(N, L) + Wrap) / (1.0f + Wrap));
// (Some subsurface variants normalize energy via (1.0f + Wrap)^2)
// Combined with view-dependent InScatter lobe driven by dot(L, -V)
// and geometry/normal-dependent BackScatter scaled by SubsurfaceColor & Falloff.
```

**Key distinction vs. pure `pow(-V·L, p)`:**
- **`InScatter` (view-dependent):** Peaks when looking straight back through the sunlit canopy gap ($\mathbf{V} \cdot (-\mathbf{L}) \to 1$).
- **`BackScatter` / `WrapNoL` (normal-dependent):** Ensures leaves facing away from the sun—even when viewed perpendicular to the sun—receive soft wrapped diffuse light bleeding from the lit backside rather than collapsing into hard black planes.

---

## 3. Cuticle Specular Optics, Roughness & Anisotropy

Leaves are **strongly non-Lambertian** reflectors (established by **Breece & Holmes, 1971** and parameterized physically by **Bousquet et al., 2005** using a Cook-Torrance microfacet lobe on top of an internal diffuse/volume term).

### 3.1 Physical Interface Parameters (Epicuticular Wax / Cuticle)

| Property | Physical Value / Range | Shading Consequence |
| :--- | :--- | :--- |
| **Cuticle / wax IOR ($n$)** | **`1.45 – 1.56`** (typical avg **`1.46 – 1.50`**; literature fits sometimes span `1.2 – 1.6` due to effective roughness) | Dielectric air–wax interface. |
| **Normal-incidence Fresnel ($F_0$)** | $F_0 = \left(\frac{n-1}{n+1}\right)^2 \approx$ **`0.034 – 0.048`** (`~0.04` standard dielectric) | **Achromatic / white-sky colored specular!** Does *not* pick up chlorophyll green tint. |
| **Wavelength invariance** | Cuticle $n$ is nearly constant across VIS–NIR | At **670 nm** (strong red chlorophyll absorption) diffuse drops near zero, so the white/sky specular sheen becomes **visually prominent**—giving real leaves their cool sky-reflected highlights at grazing angles. |
| **Microfacet Roughness ($\sigma$)** | Smooth glossy adaxial (e.g., *Prunus laurocerasus*, cherry laurel): **low $\sigma$** (sharp forward glint). Rougher/veined/hairy leaves (e.g., *Fagus sylvatica* abaxial, ferns): **high $\sigma$** (broad lobe). | Drives sharp sky glints vs. soft matte velvety sheen. Wax platelets/tubules can even cause glaucous whitish short-wavelength scattering. |

### 3.2 Anisotropy Sources & Dual-Lobe Implications

- **Structural anisotropy:** Parallel venation, oriented cuticular striations, asymmetric epidermal pavement cells, and aligned epicuticular wax platelets cause specular highlight elongation and azimuthal variation (parallel vs. perpendicular to leaf midrib/veins).
- **Adaxial vs. Abaxial specular:** Separate roughness/specular response per side (`is_front_facing`), keeping the upper surface slightly glossier (cooler sky glint breaking up flat green) and the lower surface rougher and brighter in diffuse/translucency.
- **Why specular saves foliage from looking plastic or neon:** Cool **blue-sky Fresnel reflection** (`F0 ≈ 0.04` rising strongly at grazing angles via Schlick) naturally desaturates shadowed and angled leaves from flat monochrome green into realistic cool-slate/olive highlights without inflating albedo.

---

## 4. Forest-Canopy Sunfleck Exposure Balance & AAA Case Studies

### 4.1 Real-World Forest Light Ratios & Spectral Shifts

Measured forest understory radiometry explains why naive sun/sky setups break down immediately:

| Lighting Regime | Typical PPFD ($\mu\text{mol m}^{-2}\text{s}^{-1}$) | Relative Irradiance | Spectral Quality |
| :--- | :--- | :--- | :--- |
| **Deep Canopy Shade** | `< 10 – 20` (1% – 5% of open sky) | `1×` (baseline) | Heavily depleted in **blue (400–500 nm)** and **red (600–700 nm)**; high **far-red (~730 nm)** → **low R:FR ratio**. |
| **Direct Canopy Sunfleck** | `200 – 1500+` | **`10× – 100×` (`~3.3 – 6.6+` stops)** | Unfiltered direct sunlight → restores full spectrum, **R:FR ≈ `1.1 – 1.2`**. |

That **3.3–6.6+ stop gap** between sunlit canopy/sunflecks and deep understory shade is the exact dynamic range problem that creates the two classic CG failure modes:
1. **Flat dark green / crushed black shadows** (insufficient multi-bounce/sky fill, excessive AO, or exposure pulled down by sunflecks).
2. **Neon-yellow / "radioactive" sunlit leaves** (high-intensity green RGB values pushing through ACES/clipping curves + oversaturated pure-green SSS color).

### 4.2 How AAA Games & Modern Pipelines Solve It

| Production / Engine | Key Technique | Problem Solved |
| :--- | :--- | :--- |
| ***Uncharted 4*** (Naughty Dog, SIGGRAPH 2016 — Brinck & Maximov) | PBR transition with custom **moss/organic fuzzy micro-surface shaders** (fuzz density/color, custom roughness & scatter), **BRDF micro-shadowing**, and view-angle dependent internal transmission. | Straight-on views reveal deep internal color gradients and translucency; glancing angles shift to fuzzy fiber/tip reflection so dense jungle foliage never looks muddy or flat. |
| ***Ghost of Tsushima*** (Sucker Punch, GDC — Wohllaib) | **GPU compute procedural grass**, custom atmospheric **Rayleigh scattering** color spaces, specialized indirect diffuse/specular light probes, and backlit subsurface transmission tuned for low sun angles. | Prevents sunlit/backlit fields and canopy edges from collapsing into dark unlit silhouettes while preserving cohesive atmospheric separation. |
| ***Horizon Forbidden West*** (Guerrilla / Decima, GDC 2022) | **Loosely tiled deferred texturing + compute visibility buffer**, **bent normals** (stolen/macro-sphere normals for clumps), **vertex-color AO** anchoring inner canopy darkness, **wrap lighting**, and warm golden-green backlit SSS. | Breaks harsh flat alpha-card faceting, creates soft rounded volumetric macro-shading across canopies while keeping thick interior depth anchored. |
| **UE5 Lumen + AgX Pipeline** | Replace default **ACES** with **AgX** tonemapping; tightly **clamp Auto-Exposure** min/max bounds; dial back SSS weight and shift SSS tint toward **desaturated olive/neutral** rather than pure neon green; lift deep shadows gently via color-grading toe toward cool **forest cyan/blue-green**; avoid crushing DFAO/Lumen AO. | Stops high-intensity green sunflecks from skewing into **neon yellow-green** under ACES channel clipping, rolling highlights gracefully toward white/neutral while preserving deep, readable shadow hue. |

### 4.3 Root Cause Check: Why Leaves Turn "Neon Yellow" vs. "Flat Dark Green"

1. **Neon-yellow failure mode:**
   - **Tonemapper skew (ACES):** As high-saturation green HDR values climb (sunflecks + backlit SSS), unequal channel roll-off/clipping twists bright greens into radioactive yellow-green. **AgX** preserves perceptual hue by gracefully desaturating extreme highlights toward white/neutral.
   - **SSS double-boosting:** Multiplying bright direct sun × saturated lime-green `sss_color` × unattenuated `thickness` pushes backlit luminance multiple stops above diffuse reflectance. Real chlorophyll transmission at 550 nm is only **10%–25%** (`T ≈ 0.10–0.25`).
2. **Flat dark-green shadow failure mode:**
   - **Flat normals + zero wrap:** Back-facing leaves drop hard to `0` (`max(dot(N, L), 0)`). Fix with **bent/macro normals** + **wrap diffuse** (`Wrap ≈ 0.35–0.5`).
   - **Missing cool sky specular:** Without dielectric cuticle Fresnel (`F0 ≈ 0.04`) reflecting cool blue-sky zenith light, shaded leaves lose surface contour and read as uniform dark green paint.
   - **Crushed indirect floor / AO:** Stacking screen-space AO × vertex AO × cavity darkening × canopy shadow crushes irradiance below visible shadow toe. Anchor shadow contrast at the *canopy clump* level via macro/vertex AO and maintain a subtle cool-blue/cyan sky + olive multi-bounce indirect fill.

---

## 5. Synthesized Shading Recipe (Reference Math, No Engine Edits)

For a thin broadleaf surface shaded with physically calibrated parameters:

1. **Normals:** Blend macro/clump **bent normal** $\mathbf{N}_{\text{macro}}$ (for soft volumetric sun wrapping & AO) with local vein/detail normal $\mathbf{N}_{\text{micro}}$ (for crisp cuticle specular glints).
2. **Front Diffuse (Two-Sided Asymmetric):**
   - Lower chlorophyll-saturated albedo for adaxial (upper); slightly brighter, warmer-olive albedo for abaxial (lower).
   - Wrap slightly (`w = 0.25–0.45`) with **macro bent normal** to soften harsh card flips while preserving core volume depth via clump AO.
3. **Subsurface Transmission (Energy-Calibrated):**
   - Transmission spectrum tint derived from Beer-Lambert chlorophyll curve: strong blue suppression (`B` low), moderate green peak (`G ≈ 0.15–0.25` equivalent energy), restrained red (`R` slightly below/near `G` for warm olive shift — **not** neon lime).
   - Combine:
     - **View-dependent forward scatter (`InScatter`):** `pow(clamp(dot(V, -normalize(L + N_macro * distortion)), 0.0, 1.0), p)` with `distortion ∈ [0.25, 0.45]`, `p ∈ [3.0, 6.0]` (matching bulk leaf effective asymmetry $g \approx 0.25\text{–}0.5$).
     - **Normal-dependent wrap bleed (`BackScatter`):** `clamp((-dot(N_macro, L) + Wrap) / (1.0 + Wrap), 0.0, 1.0)` with `Wrap ≈ 0.5`.
   - Modulate by `thickness` (thin blades/tips ≈ `1.0`, veins/petioles/deep clump interior → `0.1–0.3`) and canopy sunfleck shadow factor (softly filtered for thin-canopy glow without blowing out).
4. **Cuticle Specular (Dielectric Wax):**
   - `F0 = 0.04` (wax IOR `n ≈ 1.48–1.50`), **achromatic** (reflects sun/sky color, never tinted green).
   - Adaxial roughness lower (`~0.28–0.42`) than abaxial (`~0.50–0.70`), optional subtle anisotropy along vein axis for streaked glints.
5. **Exposure & Tonemapping Balance:**
   - Keep **sunfleck-to-shade contrast readable (~3.5–5 stops)** inside artistic auto-exposure clamps rather than letting raw 100:1 irradiance crush the forest floor.
   - Use **AgX / highlight-desaturating curve** (or smooth chroma compression near highlight toe) so sunlit leaves roll naturally toward warm creamy white instead of neon yellow, while shaded canopy keeps cool cyan/blue-green sky sheen over rich dark olive.

---

## Sources & References

- **PROSPECT-5 / PROSPECT-D / PROSPECT-MP & LOPEX leaf spectra:** Jacquemoud et al., leaf radiative transfer & visible/red-edge reflectance/transmittance tables (`450/550/670/750 nm`), chlorophyll $a/b$ & carotenoids parameters.
- **Breece & Holmes (1971)** — non-Lambertian leaf reflectance (specular cuticle vs. diffuse mesophyll volume) and nearly Lambertian transmittance.
- **Bousquet, Lachérade, Jacquemoud, & Moya (2005)** (*Remote Sensing of Environment*) — *"Leaf BRDF measurements and model for specular and diffuse components differentiation"* (Cook-Torrance separation of cuticle $n$ and roughness $\sigma$ on *Fagus sylvatica* and *Prunus laurocerasus*).
- **Barré-Brisebois & Bouchard (GDC 2011 / Frostbite)** — *"Approximating Translucency for a Fast, Cheap and Convincing Subsurface Scattering Look"* (`pow(clamp(dot(V, -(L + N * distortion)), 0, 1), power) * thickness`).
- **Unreal Engine `ShadingModels.ush`** — `TwoSidedBxDF`, `WrapNoL`, `InScatter` / `BackScatter`.
- **Naughty Dog — *The Technical Art of Uncharted 4*** (Brinck & Maximov, SIGGRAPH 2016 *Advances in Real-Time Rendering*; Maximov GDC 2016) — moss/organic fuzzy scattering, BRDF micro-shadowing, two-sided foliage.
- **Sucker Punch — *Procedural Grass in 'Ghost of Tsushima'*** (Eric Wohllaib, GDC) — GPU compute grass, atmospheric/Rayleigh color spaces, backlit translucency.
- **Guerrilla Games — *Adventures with Deferred Texturing in Horizon Forbidden West*** (GDC 2022) — Decima loosely tiled deferred texturing, compute visibility buffer, bent normals + vertex-color AO + wrap lighting.
- **UE5 Lumen / AgX forest lighting practice** — avoiding ACES neon-yellow green highlight clipping, shadow-toe lift toward cool cyan/green, clamped auto-exposure for dappled sunflecks.
- **Forest understory radiative ecology** — PPFD shade (1–5%) vs. sunflecks (`10:1` to `100:1+`), spectral depletion of blue/red and low **R:FR ratio** in canopy shade vs. unfiltered solar spectrum in sunflecks.
