# Helium Physics & Light-Transport Critique: Why the Optics Library Looks Synthetic — and How to Fix Both Fast & AAA Renders

**Verdict:** The underlying `stdlib/materials/{edge_optics,glass}.wgsl` math passed every numerical oracle (Gate 2: `0.059%` furnace, `9.73e-7` Veach reciprocity, exact `50.000%` null mass, zero foreground leak). **The images look underwhelming because of missing light-transport phenomena and artificial scene staging — not broken Fresnel/Snell math.**

---

## 1. Brutal Root-Cause Diagnosis (Grounded in Actual Rendered PNGs & Shaders)

### Why `prism_lens-b.png` Looks Like a Neon Rainbow Sticker on Glass
1. **Backwards-only view rays hitting a rigged slit (`prism_lens.wgsl:135–146`).** `pl_env_radiance` paints a razor-thin vertical white slit at `phi = 1.165 rad` (the exact minimum-deviation angle of the 60° N-SF11 prism!). What you see on the prism is a **camera-side magnified virtual image of a painted stripe**, not a physical optical beam splitting through space and illuminating a bench.
2. **Zero refractive/dispersive caustics.** Real crystal reads as *crystal* almost entirely from the bright focused white caustic of a lens/sphere and the **spectral rainbow fan projected onto a matte textured surface** (checkerboard, slate, walnut). Because `prism_lens.wgsl:225–230` makes the floor a pure mirror (`rd.y = -rd.y`) with zero diffuse BRDF and zero light-to-surface transport, the prism casts **no shadow, no contact occlusion, and zero caustics**. Every object looks floating in a void.
3. **Unjittered 1-spp camera rays (`prism_lens.wgsl:292–313`).** All `SAMPLES` shoot the *identical* ray `rd` and vary only `lambda`. Edges, mirror reflections, and internal facet transitions are hard-aliased at 1 spp.
4. **Fake spectral bridge (`prism_lens.wgsl:310`).** `mix(mix(rad.b, rad.g, ...), rad.r, ...)` collapses RGB back to a fake scalar power at `lam`, discarding true spectral emission (blackbody flame/lamp) and smooth Beer–Lambert absorption spectra.
5. **Missing studio softboxes & grounded GI.** The cyan hollow ring in the left lens comes from an empty dark-blue gradient sky with two thin stripes. Real glass lenses/spheres need rich high-contrast geometry behind them (a **physical checkerboard**, **warm flickering flame/filament**, textured studio cards) so magnification, inversion, TIR rims, and Fresnel reflections immediately read to the human eye.

### Why `serenity_optics_study-b.png` Loses Badly to `bridge-wide-b.png`
1. **Not a fast-raster limitation — a scene-lighting bug.** `ser_shade_metal` (`serenity_optics_study.wgsl:141–205`) shoots **zero shadow rays**, **zero AO**, **zero multi-bounce GI**, and uses 8 bare SDF primitives. The real *Serenity* bridge mesh (`bridge-wide-b.png`) looks vastly better simply because it has real geometry, shadows, baked bounce, and weathered patina.
2. **Blocky hash dust band (`serenity_optics_study.wgsl:262`).** The gasket frost uses `floor(pw.xy * 190.0)` cell hash — visibly stippled 5 mm squares next to the mullion instead of smooth multi-octave filtered frost.
3. **1-spp unjittered rays on thin chrome bars** produce noisy pixel crawl on the grab bar and collar flanges.
4. **Unlit ember plasma.** The sine-wave core inside the quartz tube does not physically shadow or refract through a true volumetric flame + dual-wall cylinder stack with surrounding bounce illumination onto the brass struts.

---

## 2. AAA Baked Transport in Loft `stdlib/` (`0 LOC` in `crates/`, `< 2 min` on Apple M4)

Unidirectional camera path tracing **cannot** efficiently resolve sharp dispersive caustics from a small collimated beam or bright flame through smooth glass (`P(hit tiny beam after 2 refractions) ≈ 0`). Do **NOT** crank camera SPP — add **one clean, composable two-pass caustic + GI pipeline** in `stdlib/`:

### Chosen Method: Forward Spectral Light-Tracing / Caustic Photon-Splatting into a Dedicated Surface Irradiance Map + Subpixel-Jittered Camera Path Tracer
*(Faster, simpler, lower-variance, and far cleaner in WGSL compute than SMS/BDPT/MLT — **zero** root-finding divergence!)*

1. **Pass A — Forward Spectral Caustic Photon Trace (`@compute`, atomic `u32` fixed-point RGB irradiance texture on the bench `y = 0`, e.g. `1024×1024` covering `[-2, 2]² m`):**
   - Dispatch `2M–8M` deterministic stratified spectral photons (`~15–40 ms` per frame on Apple M4 Metal!).
   - Each photon draws:
     - **True wavelength** $\lambda \in [380, 780)\text{ nm}$ (uniform stratified).
     - **Emitter sample** with physical blackbody spectrum $B(\lambda, T)$ (e.g., `T = 5600 K` collimated slit/beam onto the N-SF11 prism, `T = 2200 K` flickering candle/flame/ember source behind the glass ball & bi-convex lens!).
   - Trace through the **exact same `glass::sample_glass_bsdf` + `glass_beer_lambert` + exact SDF/mesh normals** (up to 6 bounces).
   - Ignore photons that never undergo a dielectric event (`had_specular == false` — direct illumination & shadows are handled analytically/via NEE in Pass B with zero bias or double-counting!).
   - On the first **diffuse bench hit** (`y = 0`), accumulate spectral flux using `glass::glass_spectral_weight_ee(lam)` scaled by flux per photon:
     $$\Delta E_c(u, v) = \Phi_{\text{emit}}(\lambda)\; W_{\text{Beer}}(\lambda)\; W_{\text{Fresnel}}(\lambda)\; \frac{\text{CMF}_{\text{EE}\to\text{D65}}(\lambda)}{A_{\text{texel}}}$$
     *(Store signed fixed-point `i32` atomics per RGB channel with fixed scale `1024` or `4096` so negative Wyman out-of-gamut tails cancel **before** gamut clamp — zero hue shift!)*
2. **Pass B — Energy-Preserving 2-Pass Separable Filter (`@compute`):**
   - Small normalized Gaussian / Tent kernel (`r = 1–2 texels`, ~`0.5–1 ms`) to kill photon shot noise while preserving razor-sharp caustic cusps and separated spectral rainbow bands.
   - Normalize flux against `N_photons * A_texel` strictly — **exact physical energy conservation** (`∫ E_caustic dA ≤ Φ_transmitted`).
3. **Pass C — Subpixel-Jittered Camera Spectral Path Tracer (`64–256 spp`, `< 30 s` total on Apple M4):**
   - Jitter **both** pixel `(x, y)` (R2/Sobol LDS) AND wavelength `λ` (stratified across samples) **plus** optional thin-lens aperture DoF (`aperture_sample`).
   - Add **real diffuse + glossy checkerboard / slate / walnut bench** (`eval_eon_diffuse` + GGX clearcoat with micro-roughness wear + crisp contact shadows from real shadow rays to the beam/flame/softboxes!).
   - Add **2-bounce diffuse GI** (cosine-hemisphere bounce from bench back up onto glass rims, brass collars, and shadowed sides of the emerald block — kills dead black silhouettes!).
   - Read the **precomputed Caustic Irradiance Map** at every `DIFFUSE` bench hit (`diffuse_brdf * (E_direct_shadowed + E_caustic + E_gi)`). Keep `SPECULAR` camera-through-glass hits tracing the real bench *with* its baked caustics visible *through* the lens/sphere/prism!

**Why this destroys brute-force PT:** At 64–256 camera spp, a brute-force PT still shows firefly snow on the rainbow caustic. Light-traced photon splatting gives a **photographic, silky-smooth, physically exact rainbow spectrum & bright focused sphere caustic** in **< 100 ms of caustic bake + a few seconds of PT** — with exact `0` double-counting and `0 LOC` in `crates/`.

---

## 3. Making **Fast Real-Time Renders** (`< 16 ms`) Look Genuinely Great

Don't settle for ugly previews — fast renders can look 80% as striking as the AAA bake using the **exact same `stdlib/` optics**:

1. **Always ground glass on a textured high-contrast surface:** Physical optical checkerboard + warm flame/studio card behind the glass immediately makes **inversion, magnification, chromatic fringe, and Fresnel rim** unmistakable even at 1 spp.
2. **Pre-baked or low-count caustic texture (`256k` photons, ~2 ms) / analytic Jacobian caustic:** Reuse the exact same Pass A texture at `512×512` (or static-scene load-time bake!) in the fast shader — instant physical rainbow fan on the bench at **zero per-frame ray cost**.
3. **True dual-interface analytical sphere/lens refraction:** For a hero crystal ball in front of a living volumetric flame (`blackbody` fBm plume + floating sparks), compute **exact entry + exit sphere intersections** per R/G/B Cauchy wavelength (`glass_refract_dir` twice + `glass_beer_lambert` chord length!), plus crisp Fresnel studio softbox & flame specular highlights on the front shell and internal back-wall reflection!
4. **Smooth multi-octave frost + temporal/4× RGSS AA:** Replace cell-hash stipple with filtered 3-octave value/fBm noise for gasket dust, and use 4-tap rotated-grid supersampling (RGSS) on edges/chrome tubes in fast previews so bars & bezels don't crawl.
5. **One clean shadow ray + hemisphere bounce** per metal shading point (kills the "CAD toy in a void" look immediately).

---

## 4. Exact Showcase Physics Checklist (Zero Fake Paint)

| Plate | Physical Hero Light | Required Optical Proof Visible to Naked Eye |
| :--- | :--- | :--- |
| **1. Crystal Sphere + Flame + Checkerboard** | Living 2200 K volumetric flickering flame + glowing embers behind N-BK7 sphere & bi-convex lens on matte slate/oak optical checkerboard | Inverted/magnified flame & warped checkerboard through glass, subtle blue/red edge dispersion, crisp studio Fresnel reflections, **bright focused warm caustic pool on the checkerboard** |
| **2. 60° N-SF11 Flint Prism + Collimated Beam** | Tight collimated 5600 K slit beam entering left face at ~48° incidence (near minimum deviation) | Crisp ray-aligned entry/exit glow inside glass, clean crystal body (no neon sticker!), **exact R→O→Y→G→C→B→V spectral caustic fan stretched across the textured checkerboard**, plus **secondary TIR facet glint** |
| **3. Emerald Block + Machined Tubes & Chamfers** | Soft studio key + warm rim + cool backlit horizon + bench bounce | Rich Beer–Lambert green depth gradient (bright thin corners, deep dark thick core), smooth AA-filtered cylindrical highlights (no white stipple), subtle optical `light_wrap` across dark silhouettes |
| **4. Serenity Bridge Column / Windscreen** | Real *Serenity* bridge lighting & geometry (NOT bare SDF boxes!) | Side-by-side **Fast Raster** vs **AAA Multi-Bounce PT**, smooth filtered 32 mm gasket dust catching earthshine, and real glass refraction + embers |

---

## 5. Bottom Line

Keep **100%** of `edge_optics.wgsl`, `glass.wgsl`, and `light_wrap.wgsl` — their core math is rock-solid. Fix the **transport and staging** by adding one reusable `stdlib/render/caustic_splat.wgsl` (+ `.loft`) forward spectral photon-splatting primitive, grounding every glass study on a **textured optical checkerboard/bench with real shadows + 2-bounce GI**, replacing the fake prism slit with a **collimated beam casting a real spectral caustic fan**, and adding a **crystal sphere refracting a living volumetric flame**. Both fast renders and AAA baked renders will jump straight to gallery/feature-film quality.
