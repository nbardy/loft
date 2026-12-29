# Nobody Deep Study 03 — Eyes (`src/goz/`), Mouth (`src/agiz/`), and Hair (`src/kil/`)

- **Author:** Helium Study Agent 3
- **Source analyzed (read-only):**
  - `/tmp/ediz_nobody_repo/src/goz/` — 36 files, 2,290 LOC (compact single-line-per-function style; ~1.2 MB source)
  - `/tmp/ediz_nobody_repo/src/agiz/` — 25 files, 1,110 LOC (~688 KB source)
  - `/tmp/ediz_nobody_repo/src/kil/` — 14 files, 1,770 LOC (~580 KB source)
- **Loft baselines compared (read-only):**
  - `out/tier_pyramid_v1/tier3_optics/{tier3_caustic_eye.wgsl,bake_cornea_caustic_lut.py}`
  - `out/tier_pyramid_v1/tier3_hair_and_scene/{build_tier3_hair.py,tier3_hair_k3.wgsl,tier_pyramid_compare.wgsl}`
  - `stdlib/groom/{tile.loft,tile.wgsl,curve.wgsl}`
  - `out/campaign_5h_hacky_stunning/round_4/` (`shared/clump_hair_v4/`, `shared/coils_v4_man/`, `stdlib_hacky_pack/`, `R4_H03`–`R4_N06`, `R4_H05`)

> **Turkish Glossary (core identifiers):**
> `göz` eye · `ak` sclera · `damar` blood vessel · `saydam tabaka` cornea · `göz bebeği` pupil · `kostik` caustic · `kapak` eyelid · `kirpik` eyelash · `pınar` lacrimal caruncle · `yarım ay kıvrımı` plica semilunaris · `sıvı` tear meniscus strip · `raf` wet lid shelf / waterline · `su çizgisi` tear film line · `yaş yayı` concave tear arc · `bakış` gaze · `kırpma` blink · `sıçrama` saccade · `yama` dense eyelid patch · `çevre` periorbital region ·
> `ağız` mouth · `diş` tooth · `diş eti` gingiva/gum · `dil` tongue · `damak` palate · `boğaz` throat · `dudak` lip · `zar` inner mucosa/membrane · `çene` jaw · `sırt` coarse inner mouth ridge · `mine` enamel · `taş` tartar/calculus · `çatlak` enamel crack · `pas` tongue coating ·
> `kıl` hair (generic) · `saç` scalp hair · `sakal` beard · `bıyık` moustache · `kaş` eyebrow · `kulak` ear · `ayva (tüyü)` vellus / peach-fuzz hair · `kök` follicle/root · `tutam` tuft/clump · `dilim` screen-space segment slice · `karo` 8×8 tile · `birleştir` composite · `kapsama` pixel coverage · `gölge` shadow · `yaş` age.

---

## Executive Summary

| Subsystem | `Nobody` (Ediz, MIT) | Loft `tier_pyramid_v1` | Loft `stdlib/groom/` + `round_4/` | Root Cause of Remaining Visual Gap |
| --- | --- | --- | --- | --- |
| **Eyeball & iris optics** | Analytic sphere+conic cornea (`n=1.336`), 8+4-step **parallax relief march** on **2048×512** polar atlas with Fuchs crypts, collagen fibers deflecting around crypts, 2-scale AO, `64×64×16` caustic LUT storing `(irradiance, entry_x, entry_y)` for refracted lid shadow | Analytic sphere+conic cornea (`n=1.376`), **flat** single-hit iris plane (`t3_iris_hit`), procedural 2-octave stroma noise (no crypt flow deflection), **chromatic RGB** `64×64×16` LUT `(1.372/1.376/1.384)` — **more physical dispersion than Nobody!** | Stylized/macro irises (`sv`, `arc`, `sm`) + dual-refraction Elba eye (`1.376→1.336`) | Loft lacks **iris height-field parallax + self-shadowing**, **2048×512-caliber fibrous stroma + Fuchs crypts**, and **LUT entry-point storage** for refracted lid shadow on the iris. |
| **Tear meniscus, caruncle & waterline** | **3 dedicated 3D meshes** per eye: `siviAg` (concave quadratic Bezier tear strip), `pinarAg` (80×48 3D caruncle + plica semilunaris + 28×28 outer membrane), `rafAg` (192×10 wet lid shelf/waterline wrapping lid edge to skin) | **Zero** 3D tear/caruncle/waterline geometry; painted Gaussian `lower` tear line and `caruncle` color patch on eyeball sphere | None | **Biggest eye realism gap.** Real 3D concave tear arc (`gzYasYay`), wet specular caruncle micro-glints (`gzPinarIsil`/`gzPinar24`), and rounded lid waterline (`rafParca`) define photographic eyes. |
| **Catchlights & lid/lash shadow** | Area-light softbox reflection (`gzYansiL`) with **broken window pane modulation** (`gzPencere`), **gaze-coupled shift**, **eyelash-root lid-edge break-up**, dual-lobe specular; **shared `1024×128×2` lash shadow atlas** (`kirpik.ts`) between `goz` and `kil` | Analytic tilted rounded rectangle (`t3_eye_softbox`) + simple `exp(-upper/1.9)` lid darkening; no lash shadow map on cornea/iris/sclera | Single/dual catchlight dots | Missing **broken/realistic softbox pane**, **real lash-curtain shadow on sclera & refracted iris**, and **channel-split warm skin-transmission lid penumbra** (`gzAcik`). |
| **Mouth (`agiz`)** | **28 individually lofted solid teeth**, 4-strip gingiva conforming to teeth, **articulated 2,400-vert tongue** with filiform/fungiform papillae, palate/uvula/throat, wet lip inner-mucosa transition (`dudakboya.wgsl` + `agizZar`), multi-bounce red cavity irradiance | Single flat `oral` constant color (`vec3f(0.36,0.072,0.064)` / `vec3f(0.66,0.59,0.47)`) on template cage | Closed mouth in `male_face_polish_v4`; stylized teeth/tusks in Orc | Loft has **no real oral/dental pipeline** yet (no enamel translucency, gingiva meniscus, tongue papillae, or saliva glints). |
| **Hair geometry & vellus** | **197,162 strands** (scalp, beard/moustache, brows, lashes, **3 visible/110 candidate pale ear hairs**, **NO nostril hairs**) + **GPU-generated 3D vellus peach-fuzz (`ayvaUret`, up to 24,000 live 3-pt strands)** + **16-bit 3D anisotropic Voronoi tuft clumping** (`tutam.ts`) | **24,576** baked GNM strands/subject (`build_tier3_hair.py`: 13.5–14.5k scalp, 2.2–2.4k brow, 700 lash, 7–8.2k beard), **no vellus**, **no ear hair** | `clump_hair_v4.bin` (272 ribbon clumps, 36.9k tris, bold brows, 4 joined lash ribbons) & `coils_v4_man` (17.7k 8-seg coils) | `Nobody` wins close-ups via **real GPU vellus rim fuzz**, **3D Voronoi tuft contrast**, **8× denser follicles**, and **per-pixel lash/brow coherence**. |
| **Hair rendering & sorting** | Compute **segment slicer** → **lock-free `atomicMax` K=3 front-most sorted** 6-word/px buffer (`katmanaYaz`) with **`tuy` peach-fuzz slot guard** + residual optical depth `tau` + lum moment → **8×8 active-tile list** → `birlestirY`; Chiang 2016 / pbrt-v4 §9.9 Marschner + `64×32×32` `Np` LUT + `album` multi-scatter LUT | Forward raster **additive moment OIT approximation** (`kil_accumulate`/`kil_resolve`) — **not** sorted `K=3`! Analytic Marschner (`kil_marschner`), no `Np` LUT | **`stdlib/groom/tile.wgsl` already beats Nobody's sort depth!** It implements **exact sorted `K=8` + associative `u32` linear-gradient tail + Pass-B 8-bin ordered tail histogram** in 8×8 tiles (`5.0 KiB` shmem)! | `tier3_hair_k3.wgsl` used an OIT approx even though `stdlib/groom/tile.wgsl` has a **superior K=8 + Pass-B sorter** — wiring `tier3` strands + `Nobody`'s `tuy` slot-guard + `tutam` clumping + `ayvaUret` vellus into `stdlib/groom/tile.wgsl` is a huge win. |

---

## 1. Complete Inventory & Technical Breakdown of `src/goz/` (36 files, 2,290 LOC)

### 1.1 File Inventory (all 36 files)

| File | LOC / Size | Role |
| --- | ---: | --- |
| `olcu.ts` | 83 L / 7.3 KB | Eye dimensions (`OLCU`), vector math, seeded `mulberry32`, 1D/2D periodic noise, analytic sphere+conic surface SDF (`yuzey`), ray-surface intersection (`carp`), 512-entry `YUZEY_TABLO` radius lookup, Fresnel, Snell refraction. |
| `kostik.ts` | 30 L / 3.2 KB | Offline `64×64×16` corneal caustic LUT builder (`[irradiance, entry_x_mm, entry_y_mm, 1]`), 300×300 rays per inclination angle (`0..88°`). |
| `iris.ts` | 88 L / 12.8 KB | **2048×512** polar iris albedo+AO texture + fp16 height-map mip pyramid with Fuchs crypts, tangential fiber deflection, 4 fiber passes, interwoven collarette rings, nevus spots, jagged pupil ruff. |
| `damar.ts` | 49 L / 6.2 KB | **2048×2048** sharp superficial vessel map (`R`) + **512×512** soft `G/B/A` (mid blur, deep blur, pinguecula yellowing) via Murray's-law (`d0³=d1³+d2³`) branching + 64 circum-limbal loops. |
| `kisilik.ts` | 27 L / 5.2 KB | Eye persona structs (`GRI_YESIL` man, `KAHVE` woman), age-interpolated uniform packer (`yasSayi`: sclera tint, vessel gain, arcus senilis, iris saturation/tone, limbus width across ages `8→25→58→75→90`), `KAPAK_YAS`. |
| `kirpik_olcu.ts` | 26 L / 3.9 KB | Single source of truth for eyelash shape (`KIRPIK.ust`/`alt`), clumping (`OBEK`), taper (`INCELME`), growth-phase short lashes (`KISA`), blink pivot angle (`KIRPIK_DURUS`). Shared by `goz` and `kil`. |
| `kirpik.ts` | 43 L / 6.7 KB | CPU quadratic-Bezier lash builder (`kirpikKur`), ribbon mesh (`kirpikAg`), **1024×128×2** lash shadow/reflection occlusion atlas (`kirpikHarita`), and quadratic lid-droop fit (`kirpikEgim`). |
| `bakis.ts` | 141 L / 22.9 KB | Gaze, head-eye lag, saccades (`sicramaYol`), **kappa angle** (`[5.5°, -1.5°]`), **Watson-Yellott 2012 pupil reflex** with age term & hippus, blink kinematics (`kirpmaYol`), eyelid tracking (`kapakBakis`). |
| `goz.wgsl` | 435 L / 110.2 KB | Main eye WGSL shader: analytic ray-cornea hit (`gzCarp`), refracted parallax iris (`gzIris`), caustic + lid + lash shadow (`gzAcik`/`gzKirpikOrt`), broken softbox reflection (`gzYansiL`), sclera (`gzAkRenk`/`gzAkIsik`), tear strip (`siviParca`/`gzYasYay`/`gzSuCizgi`), caruncle (`pinarParca`/`gzPinar24`/`gzPinarIsil`), wet lid shelf (`rafParca`). |
| `goz.ts` | 94 L / 17.3 KB | WebGPU orchestration: uploads texture arrays (`rgba8unorm-srgb`, `r16float`, `r8unorm`, `rgba8unorm`, 3D caustic LUT, lash map), builds opaque (`goz`, `pinar`) and premultiplied-alpha (`sivi`, `raf`) pipelines. |
| `ek.ts` | 86 L / 13.1 KB | Engine plugin hook: seats eyelids onto eyeball before renderer init, measures live rest aperture (`kapakPayi`). |
| `hazir.wgsl` | 26 L / 3.1 KB | GPU-side uniform builder (`GzVeri`) from scene lighting & head pose (zero CPU readback). |
| `harita.ts` | 14 L / 1.8 KB | Parallel Web Worker dispatcher for `L` eye, `R` eye, and `kostik` LUT generation. |
| `ilk.ts` | 10 L / 1.4 KB | Fast-compile first-frame shader variant for age 58 (prunes non-58 age branches via `buda`). |
| `portre.ts` | 3 L / 0.3 KB | Portrait gaze target `PORTRE_BAKIS = [0.1117, 0.0157, 1.571]` m (~6° above lens, fitted to 12 iris centers). |
| `kapak.ts` | 117 L / 19.8 KB | Analytic lid curve builder (`kapakKur`, `EGRI_N=96`, packed to `PAKET_N=48`), **3D tear meniscus mesh (`siviAg`)**, **3D wet lid shelf (`rafAg`)**, **3D caruncle & plica semilunaris (`pinarBicim`/`pinarAg`)**, thin-plate-spline fallback lid skin (`deriAg`). |
| `kapak.wgsl` | 122 L / 19.3 KB | GPU vertex deformation of eyelids, periorbital skin, `siviAg`, `rafAg`, and `pinarAg` matching CPU reference. |
| `kapak_oynat.ts` | 344 L / 77.0 KB | CPU reference eyelid rig & rig table (`KURGU`) — maps head-template vertices onto eyeball clearance + lid slide/blink kinematics. |
| `kapak_hedef.ts` | 60 L / 11.6 KB | Age-fitted open-eye lid-margin curves for ages `8, 24, 90` measured in mm from target portraits. |
| `kapak_kart.ts` | 64 L / 10.8 KB | GPU runner for `kapak.wgsl` (160 B/eye `Hal` uniform, zero readback). |
| `yama.ts` | 62 L / 10.9 KB | Dense subdivided eyelid patch mesh overlaid on coarse head template (replaces `0.4–2.3 mm` edges around lid crease, margin, and caruncle). |
| `cevre.ts` | 36 L / 6.1 KB | Periorbital measured stroke/spot unpacker (crow's feet, brow-to-cheek lines & spots → skin atoms). |
| `cevre.wgsl` | 67 L / 13.3 KB | Writes periorbital measured wrinkles, bumps, and fine crepe into skin atlas. |
| `cevre_yer.wgsl` | 19 L / 4.3 KB | Shared periorbital UV region constants and mask helpers. |
| `cevre_izgara.ts` | 26 L / 3.6 KB | Real-space mm grid (`48×32` per eye, `~1.5 mm` pitch) so `cevre.wgsl` places cells on surface instead of stretched UV. |
| `cevre_tablo.ts` | 5 L / 10.7 KB | Generated periorbital stroke/spot table (relief, color, fine crepe). |
| `cevre_kapak_tablo.ts` | 2 L / 3.3 KB | Generated `48×32` eyelid skin weighting table (0..31 upper, 32..63 lower). |
| `cevre_kivrim_tablo.ts` | 2 L / 1.1 KB | Generated eyelid-crease locations across ages `8, 24, 90` (48 cols, 12-bit `v` + strength). |
| `cevre_yas_tablo.ts` | 2 L / 3.7 KB | Generated `16×12`/eye age pigment deltas (`ln melanin, ln blood, ln light`) for `8, 24, 90`. |
| `cocuk.wgsl` | 55 L / 22.5 KB | Single-layer age-8 periorbital skin replacement (eliminates stacked 58-year-old crease/spot layers). |
| `cocuk_tablo.ts` | 4 L / 18.8 KB | Generated age-8 periorbital color/relief table. |
| `genc.wgsl` | 54 L / 16.4 KB | Single-layer age-24 periorbital skin replacement. |
| `genc_tablo.ts` | 4 L / 18.8 KB | Generated age-24 periorbital color/relief table. |
| `yasli.wgsl` | 40 L / 14.8 KB | Single-layer age-90 periorbital skin replacement (crow's feet & crepe). |
| `yasli_tablo.ts` | 6 L / 27.8 KB | Generated age-90 `48×36`/eye periorbital color/crease table (`GOZCIZGI90`). |
| `isik.wgsl` | 44 L / 27.6 KB | Subtle periorbital specular/roughness balance for ages `8, 24, 90` (exits early at age 58). |

### 1.2 Corneal Optics & `kostik.ts` Caustic LUT

Coordinate frame (**mm**): Globe-centered (`+z` optical axis toward apex, `+x` subject's left, `+y` up).
- **Exact constants** (`olcu.ts:8`, `goz.wgsl:31`):
  - Sclera sphere radius `R = 11.6 mm`
  - Corneal apex curvature radius `Rk = 7.8 mm`, conic asphericity **`Q = -0.2`** (`1 + Q = 0.8`)
  - Apex offset `tepe = 12.6 mm` forward from globe center
  - Iris outer radius `iris = 5.9 mm`, vertical ellipticity **`dikey = 11.3 / 11.8 = 0.9576`**
  - Smooth union blend width `k = 0.25 mm`
  - Iris plane depth behind apex: `z0 = 3.10 mm` (center/pupil) to `z1 = 3.35 mm` (limbus root)
  - Effective cornea-aqueous IOR: **`n = 1.336`** (`GZ_N = 1.336`)
- **Implicit surface & ray hit** (`goz.wgsl:40–50`):
  - Smooth-min blend between sphere `fa = |p| - R` and conic `fk = (x² + y² + 0.8 s² - 2 Rk s) / (2 Rk)` with `s = GZ_T - p.z`, `h = clamp(0.5 + 0.5*(fa-fk)/0.25, 0, 1)`, `f = mix(fa, fk, h) - 0.25*h*(1-h)`.
  - Analytic sphere+conic ray entry followed by **3 Newton iterations** (`goz.wgsl:49`).
  - Unpolarized exact dielectric Fresnel `gzFresnel` (`goz.wgsl:51`).
- **Caustic LUT** (`kostik.ts:6–28`):
  - Size: **`64 × 64 × 16` RGBA float32** (`n=64`, `aci=16` angles linearly spanning `0°..88°`, spatial half-extent `yari=6.4 mm`).
  - Rotational symmetry around optical axis: baked for light from `+x` at inclination `θ`; runtime rotates iris hit `q.xy` into light-azimuth frame `(dot(q.xy, az), dot(q.xy, perp(az)))` (`goz.wgsl:205`).
  - **Key innovation vs. Loft:** Each texel stores **`[irradiance, entry_x_mm, entry_y_mm, 1.0]`**! When shading the refracted iris point `q`, the shader reads `(k.y, k.z)` to reconstruct the **actual corneal entry point `g`** where the refracted ray entered the eye, and evaluates eyelid aperture shadow `gzAralik(gy_, ly)` *at the entry point `g`*, not at the iris point `q` (`goz.wgsl:206–207`).
  - Also injects **sclera-leak light at the iris root**: `kok = 0.34 * smoothstep(4.0, 5.6, uv.z) * Ed * l.z` (`goz.wgsl:208`) so oblique light never creates a dead black ring under the limbus.
  - Note: `kostik.ts` is **achromatic** (`n = 1.336`, scalar irradiance); warm opposite-side crescent tint is added analytically in `goz.wgsl:217,219` (`hl * vec3f(0.34, 0.42, 0.42)` — actually slightly teal-white for the grey-green iris!).

### 1.3 Fibrous Iris Synthesis (`iris.ts`), Parallax Relief & Aging (`kisilik.ts`, `goz.wgsl`)

- **Atlas resolution:** **`2048 × 512`** polar (`θ ∈ [0, 2π]`, `ρ ∈ [0, 1]` mapped from `[rp0=1.65 mm, 5.9 mm]`), stored as `rgba8unorm-srgb` (RGB albedo + A cavity AO) plus an **fp16 mip-pyramid height map** (`yukseklik`, `±0.2 mm`).
- **Procedural anatomy (`iris.ts:15–87`):**
  1. **Fuchs crypts (`cukur`):** 9–13 large crypts just outside the collarette (`yaka(t) = 0.30 + 0.055*g11 + 0.018*g46`), 5–8 inner crypts, 14–22 peripheral root crypts (`ρ = 0.80..0.93`), plus **26 petal-shaped crypts** when `I.altin > 0` (hazel/green persona).
  2. **Tangential fiber deflection around crypts (`kay`):** Every radial collagen strand deflects smoothly around each crypt (`±0.95 * c.b/m * exp(-1.2 y²) * exp(-0.9 |x|)`), mimicking real iris stroma bundles.
  3. **4 layered radial fiber passes:** 150 deep coarse fibers (`0.085 mm`, `h=+0.010`), 230 mid fibers (`0.050 mm`, `h=+0.035`), 300 fine surface fibers (`0.026 mm`, `h=+0.055`), 30% branching side-fibers, plus **260 fine pupillary radial fibers** under the collarette.
  4. **7 interwoven collarette ring strands** undulating along `yaka(t)` (`h=+0.075 mm`).
  5. **Pigment overlays:** Amber inner ring (`halkaPay`),localized iris freckles/nevi (`leke`: 4 on right eye, 1 on left eye for subtle asymmetry!), golden collarette flecks (`I.altin`), jagged pupillary ruff (`sac`/`sac2`), 5 radial color stops (`yari`).
  6. **2-scale cavity AO:** Subtracting 2 box-blur scales (`5×7` and `18×24` texels) from height `Y` (`ao = clamp(1 - 9*max(0, b1-Y) - 5*max(0, b2-Y), 0.18, 1)`).
- **Runtime parallax relief march & self-shadowing (`goz.wgsl:185–214`):**
  - Refracts view ray `e = refract(d, n, 1/1.336)` from cornea surface into iris volume `[z_apex - 2.86, z_apex - 3.48] mm`.
  - Runs **8–18 linear march steps** (adaptive to grazing angle `dot(n, d)` when `fp < 0.08 mm`, else 2 steps) + **4 bisection steps** against tilted iris base + height map `gzYuk`.
  - Computes analytic height-gradient normal `N` with `0.62` slope scale, then marches **4 quadratic shadow steps** (`s = j² * 0.016 + 0.01 mm`) toward the light (`goz.wgsl:211`).
- **Limbal ring & Arcus senilis across ages `8 → 25 → 58 → 75 → 90` (`kisilik.ts:20–26`, `goz.wgsl:215, 265–268`):**
  - **Sclera tint** (`uc()` stops `[8, 25, 58, 75, 90]`): shifts from cool bright white `[0.625, 0.578, 0.562]` at age 8 to warmer/yellower `[0.620, 0.500, 0.425]` at 90; corner tint darkens/yellows from `[0.635, 0.555, 0.520]` (8) to `[0.452, 0.300, 0.205]` (90).
  - **Limbal ring:** Soft transition width `gen = 0.50 + 0.14*dik - 0.17*(c8 + g24)` (`goz.wgsl:265`), darkness scaled by `gz.limbus.x` (stronger at 58–75, softer in child/very old).
  - **Arcus senilis (lipid ring):** `0.0` below age 60, ramps smoothly via **`yum(60, 76, yas)`** (`kisilik.ts:25`), drawn as a pale hazy crescent ring at `r = 4.55..5.78 mm` stronger at superior/inferior poles (`mix(smoothstep(0.35, 0.9, dik), 1.0, 0.65*gz.limbus.y)`, `goz.wgsl:268`) — anatomically accurate!

### 1.4 Sclera SSS & Episcleral Blood Vessels (`damar.ts`, `goz.wgsl:224–259`)

- **Vessel synthesis (`damar.ts`):** Equidistant azimuthal projection (`±18 mm` square, arc length `LIMBUS = 11.6 * asin(6/11.6) = 6.23 mm`).
  - **3 depth strata** across 2 textures (saving 45 → 14 MB!):
    - `keskin` (`2048×2048`, `r8unorm`): sharp superficial red vessels (`11` medium + `12` fine roots + `64` fine circum-limbal vascular loops).
    - `yumusak` (`512×512`, `rgba8unorm`): `G` = mid vessels (`0.07 mm` blur, 12 roots), `B` = deep purplish vessels (`0.30 mm` blur, 8 roots), `A` = yellowing + **pinguecula** patch biased toward nasal side (`px = -yan*9.6, py = -0.6 mm`).
  - **Murray's Law branching:** `d0³ = d1³ + d2³`, fork angles `25–45°`, 78% entering horizontally from inner/outer canthi (following rectus muscles), tapering and wrapping around the limbus so there is no artificial red ring.
- **Spectral Beer-Lambert absorption & SSS (`goz.wgsl:229, 254–258`):**
  - Attenuates sclera albedo differentially per vessel depth: deep `s.b * (0.22, 0.34, 0.20)` (bluish-purple), mid `s.g * (0.15, 0.85, 0.82)`, sharp superficial `s.r * (0.20, 1.35, 1.28)` (bright red).
  - Corner redness (`kose` transitions to dark blood-red `(0.262, 0.086, 0.070)` near the inner canthus, `goz.wgsl:257`), plus **inter-reflection bounce** `sek = ao / (1 - A * 0.55 * (1 - ao))`, and **skin-colored wrap lighting** (`gzAcik` clamps minimum RGB to `(0.74, 0.66, 0.63)` near the caruncle because light enters through translucent lid/canthus flesh!).

### 1.5 Real 3D Tear Meniscus, Wet Caruncle & Waterline (`kapak.ts`, `goz.wgsl:301–435`)

This is **the single biggest visual-realism subsystem absent from Loft's eye.**

1. **Real 3D Tear Meniscus Strip (`siviAg` in `kapak.ts:56–61`, shaded by `siviParca` in `goz.wgsl:328–333`):**
   - Geometry: `192 × 7` (`2*EGRI_N × 7`) grid wrapping both upper and lower lid margins. Cross-section is a **concave quadratic Bezier** (`P0` seated on eyeball globe at `A.y ± h*1.25`, `P1` pulled inward near rear lid edge `A + (0, ±0.03, 0)`, `P2` at front edge `A + dir(F-A)*h`, with base meniscus height `yuk = 0.25 mm`, upper = `0.7×` lower, sinusoidally varied along lid span and fading out at caruncle/outer canthus).
   - Shading (`siviParca`): Premultiplied alpha blending over eyeball. Combines:
     - **`gzYasYay`** (`goz.wgsl:314–319`): Analytic specular **concave tear arc** driven by the local lid-margin tangent dotted with half-vector `hv` — bright continuous white line on the light-facing side tapering toward the pupil, anti-aliased with exact subpixel coverage `(min(ust, u+e) - max(-h, u-e)) / (2e)` and age-dependent thickness `(0.020, 0.044, 0.066, 0.135) mm` for ages `(8, 24, 58, 90)`!
     - **`gzSuCizgi`** (`goz.wgsl:308–312`): Razor-thin continuous waterline glint (`s0 ≈ 0.017 mm`) broken subtly by eyelash bases.
     - Fresnel mirror reflection (`gzYansi(..., roughness=0.05)`) of the studio softbox along the concave film.

2. **Real 3D Caruncle & Plica Semilunaris (`pinarBicim`/`pinarAg` in `kapak.ts:74–87`, shaded by `pinarParca` in `goz.wgsl:336–380`):**
   - Geometry: **`80 × 48` inner canthus mesh** (fleshy pink lacrimal caruncle bump + flat conjunctival floor + raised crescent **plica semilunaris** fold wrapping onto eyeball via `oturt`, clamped to `max(z, kure - 0.15 mm)`) **plus `28 × 28` outer canthus conjunctiva patch**.
   - Shading (`pinarParca`):
     - Multi-scale organic bump (`gzPinarYuk`), fine capillary vessels (`dm`, `dm2`), pink fleshy albedo blended seamlessly into sclera past the plica fold (`zr = smoothstep(3.9, 6.2, x)`).
     - Wet Fresnel specular (`roughness = 0.12`, capped at `0.36`) **plus** explicit irregular **micro-glint pools** (`gzPinarIsil`, `gzPinarUc`, `gzPinar24` — broken wet-sparkle highlights sitting on the tear lake below the caruncle, never uniform pearl dots!).

3. **Real 3D Wet Lid Shelf / Waterline (`rafAg` in `kapak.ts:65–69`, shaded by `rafParca` in `goz.wgsl:386–435`):**
   - Geometry: `192 × 10` (`2*EGRI_N × 10`) strip bridging from globe contact (`v=0`) across the flat lid margin/waterline (`v=0..1`) onto the outer lash-bearing skin (`v=1..2`, `RAF_ALT=4.3` on lower lid). Slight outward bow `0.14*sin(πv)` prevents intersecting the coarse template lid cage.
   - `rafKose` vertex shader (`goz.wgsl:302–306`) fans the inner corner closed during blinks and pulls slightly toward the camera (`one`) to hide the template's inner-folding pocket artifact!
   - Fragment shading (`rafParca`): Subtle longitudinal + transverse wet relief (`gzRafYuk`), **Meibomian gland pore glints** along the anterior rim, broken specular speckles (`pul`), and smooth flesh blend during full blink so closed eyes never show a harsh black seam.

### 1.6 Upper/Lower Lid Contact Shadow, Eyelash Shadow & Softbox Catchlights

- **Eyelid & eyelash shadow (`goz.wgsl:58–92`):**
  - `gzAralik(p, d)` ray-intersects both upper and lower lid margins against the packed 48-entry lid curve table `gz.egri` (computing anterior and posterior lid edge clearances independently).
  - **`gzKirpikOrt(p, d, ust, lod)`** marches **7 horizontal steps** from the eyeball surface through the curved quadratic lash-curtain surface (`k.x * o + k.y * o²` from `kirpik.ts:kirpikEgim`) and samples the **`1024 × 128 × 2` lash occlusion atlas** (`gzKirpik`) with mip-LOD scaled by surface roughness!
  - **`gzAcik(p, no, l, kirpik)`** turns lid clearance into **per-channel RGB soft shadow** (red penetrates deeper through translucent eyelid tissue than green/blue!).
- **Softbox corneal catchlights (`gzYansiL` in `goz.wgsl:108–118`):**
  - Evaluates exact ray-rectangle intersection against all studio rectangular area lamps (`gz.isik[i]`), tilted by `GZ_YATIK = 0.24 rad (~14°)`.
  - **Three high-impact realism tricks:**
    1. **Broken window pane modulation (`gzPencere`):** Breaks up the solid white rectangle with subtle multi-frequency dark muntins/noise so iris fibers remain visible through gaps in the highlight.
    2. **Eyelash-root lid-edge distortion:** Adds noise to upper-lid cutout `q.x += 0.45*(0.26*g1 + 0.13*g2)` so the reflected lid horizon isn't a ruler-straight razor line!
    3. **Camera/gaze-aware eye-light shift** (`kay`/`r0`): Keeps a live catchlight near the pupil edge even at oblique 30° side views instead of letting it slide off the cornea.
    4. **Dual-lobe glossy tail** (`genis`): `90%` sharp tear-film reflection (`α = 0.018` cornea, `0.08` sclera) + `10%` wider halo (`α = 0.12`).

### 1.7 Pupil Light Reflex & Gaze Mechanics (`bakis.ts`)

- **Kappa angle:** **`KAPPA = [5.5°, -1.5°]`** — optical axis points `5.5°` temporally and `1.5°` downward relative to visual axis (matching natural human eye misalignment).
- **Watson-Yellott (2012) pupil diameter (`gozBebegi`):** `p = (F/846)^0.41`, `D0 = 7.75 - 5.75 * p/(p+2)` with linear age constriction term `(yas - 28.58)*(0.02132 - 0.009562*D0)` and slight elderly/portrait tweaks (`~4.0 mm` at 8, `3.9 mm` at 24, `3.2 mm` at 58, `3.7 mm` at 90 under studio flux `SAHNE_F = 6e4`).
- **Asymmetric reflex + hippus:** Constriction `τ = 0.25 s`, dilation `τ = 1.2 s` (`4 s` for final 30%), continuous 3-band physiological hippus (`±0.10 mm` weighted 0.55/0.83), plus interest/startle dilation.
- **Main-sequence saccades & head-eye coordination:** Duration `min(80, 30 + 2.4*A) ms`, Beta-distribution velocity profile (`p` shifts peak from `0.45` at `≤10°` to `0.20` at `≥50°`). Ocular-only inside `±18°` horizontal / `±12°` vertical; head follows with `50 ms` lag and spring damping (`ω = 7.5 rad/s`).
- **Blink kinematics:** `134 ms` close, `4 ms` hold, `300 ms` damped-bounce reopen (`(1+0.5s)*exp(-s)`), accompanied by **`1.5°` downward/inward eyeball rotation** and `1.5 mm` lower-lid lift.

---

## 2. Complete Inventory & Technical Breakdown of `src/agiz/` (25 files, 1,110 LOC)

### 2.1 File Inventory (all 25 files)

| File | LOC / Size | Role |
| --- | ---: | --- |
| `kisi.ts` | 29 L / 2.9 KB | Mouth persona (`AgizKisi`) derived from age/sex/seed: tooth scale, incisal wear, gum recession & black triangles, crowding, yellowing, tartar/calculus, enamel cracks, dentin exposure, tongue coating, gum redness, age-dependent lip drape (`ustKenar`/`altKenar` per Vig & Brundo 1978). |
| `kur.ts` | 24 L / 5.5 KB | Builds full mouth mesh (`agizKur`): 28 teeth + 4 gum strips + palate/floor/throat (`ucgen` + coarse `ucgen2`); age-scaling parameters (`agizYas`), `YUKARI = 2.5 mm`. |
| `dis.ts` | 123 L / 22.3 KB | **28 individually lofted solid teeth** (14 upper, 14 lower: 2 incisors, canine, 2 premolars, 2 molars per side) built from anatomical cross-section rings, dental arch (`yayKur`), crowding/rotation/diastema, wear flattening, root geometry. |
| `et.ts` | 80 L / 14.5 KB | Soft tissue mesh builder: **4 gingiva strips** wrapping actual tooth mesh envelopes (automatically conforming to rotation/crowding/gaps!), hard/soft palate + uvula, floor of mouth, throat curtain (`perde`). |
| `dil.ts` | 23 L / 6.2 KB | Articulated **~2,400-vertex tongue** attached to jaw, parameterized by live pose (`DilHal` — protrusion, lick, lift, width). |
| `cene.ts` | 7 L / 1.3 KB | Rigid TMJ jaw transform (`ceneMat` — hinge + anterior/inferior translation matching physics). |
| `agiz.wgsl` | 266 L / 90.1 KB | Main oral shader: `disi` (teeth), `disPar`/`gulPar` (enamel glints), `eti` (gums), `dili` (tongue + `dilNokta`), `zari` (palate/floor/throat/inner cheek), `acikPay`/`pencere` (lip-opening analytic aperture), multi-bounce red cavity irradiance, `zarVs`/`zarFs` inner-lip/cheek shader. |
| `dudak.ts` | 94 L / 21.9 KB | Smooths physics-driven lip rim into a single continuous ring (eliminates jagged corners/pinching). |
| `dudak.wgsl` | 55 L / 7.1 KB | GPU compute equivalent of `dudak.ts` (runs in-place before `yerles`). |
| `dudakboya.ts` | 20 L / 3.4 KB | Lip age uniform definitions (`DudakYas`, key ages `8, 24, 58, 90`). |
| `dudakboya.wgsl` | 103 L / 37.2 KB | Post-skin lip pass: separates diffuse pink from white specular using known G/R ratio, applies lip vertical wrinkles (`cizgi`/`oluk`/`ince`/`catlak`), **`temas` lip-contact shadow**, and **`iceri`/`pembe` wet inner-lip transition**. |
| `dudak_renk.ts` | 32 L / 6.3 KB | Unpacks age-fitted log-RGB lip color gain tables (`2 lips × 11 rows × 25 cols`), smooths corner spikes (`yatistir`). |
| `dudak_tablo.ts` | 6 L / 6.8 KB | Generated `8, 24, 90` lip gain table. |
| `dudak_yuz.ts` | 6 L / 10.3 KB | Generated `8, 24` perioral `41×30` log-RGB gain table (`-13..+11 mm` from mouth line). |
| `kose_tablo.ts` | 6 L / 3.2 KB | Generated `8, 24` mouth-corner `21×17` log-RGB gain table. |
| `ek.ts` | 71 L / 16.8 KB | Plugin hook integrating mouth passes into renderer (depth prepass, coarse-ridge mask/clear, inner mucosa, teeth/gums/tongue). |
| `hazir.wgsl` | 29 L / 5.2 KB | GPU compute deriving mouth opening, jaw 3-point rigid transform, and indirect draw counts (zero CPU readback). |
| `ortak.wgsl` | 18 L / 2.9 KB | Shared `AgizVeri`/`AgizSabit` struct layout & tongue deformation helpers. |
| `on.wgsl` | 7 L / 1.3 KB | `@invariant` depth prepass (enabled when mouth is large on screen so occluded teeth/gums/tongue aren't shaded). |
| `yari.wgsl` | 4 L / 0.6 KB | Half-res max-depth downsample (`2×2` farthest depth) for fast rejection. |
| `maske.wgsl` | 6 L / 0.6 KB | Marks pixels showing the coarse head template's baked inner-mouth ridge (depth-read only). |
| `sil.wgsl` | 9 L / 1.2 KB | Resets masked ridge pixels to infinite depth & dark oral void before real 3D mouth draws over them. |
| `sirt.ts` | 19 L / 4.4 KB | CPU helper locating coarse inner-mouth ridge & lip/cheek inner membrane (`zar`). |
| `yas.wgsl` | 64 L / 17.8 KB | Vertex-stage age morph for teeth (scaling/shortening/shifting), gum recession, tongue lick paths (`dilYala`), and corner darkening. |
| `zar.ts` | 9 L / 1.0 KB | Automatic WGSL slice extractor for `agizZar` (inner lip/cheek shader: `118k → 31k` chars for fast standalone compile). |

### 2.2 Teeth Geometry & Enamel Shading (`dis.ts`, `agiz.wgsl:47–109`)

- **Geometry (`dis.ts`):** 28 separate watertight solid meshes generated from parameterized cross-section rings along upper/lower parabolic dental arches (`yayKur`). Individual age-driven imperfections: anterior crowding, rotation (`2.5–6.5°`), lower-central diastema (`aralik`), incisal attrition (`asinma`), molar cusp flattening (`duz`).
- **Optical shading (`disi`, `agiz.wgsl:47–80`):**
  - **Enamel base & cervical gradient:** Creamy-white crown `orta` blending toward warmer cervical `boyun` (`mix((0.635,0.555,0.435), (0.560,0.428,0.292), sari)`), younger teeth cooler/brighter & more uniform.
  - **Incisal translucency band (`bant`):** Anterior teeth fade over the bottom `~1.55 mm` toward a translucent blue-grey (`mix((0.520,0.488,0.420), (0.446,0.394,0.318), sari)`) backed by dark oral void, modulated by **mamelon ripples** (`cos(xn*9.6)`), plus a delicate bright edge scatter rim (`0.05*exp(-((h-0.10)/0.09)²)`) and **backlit internal glow** (`vec3f(1, 0.94, 0.86) * 0.24 * bant`)!
  - **Exposed dentin** on worn incisal edges (`vec3f(0.480, 0.350, 0.215)`).
  - **Exposed root** on receded gingiva (matte yellow-brown `vec3f(0.450, 0.315, 0.175)`, `roughness = 0.26`).
  - **Tartar/calculus & interdental stain** (`vec3f(0.235, 0.135, 0.058)`).
  - **Vertical enamel craze cracks (`catlak`):** Tea-stained hairline vertical crack with subtle dark shadow edge offset by `1.9*w`.
  - **Stained molar occlusal grooves + silver amalgam filling** on lower molar `#5` (`agS.c.y > 0.5 && no == 5u`, `F0=0.25`, `roughness=0.34`, cool grey `vec3f(0.200, 0.170, 0.145)`!).
  - **Micro-relief:** Broad enamel wave + **perikymata** horizontal ridges (`cos(h*(7+4u)*2π)`, suppressed in youth) + **gingival-margin saliva meniscus** (`men = 0.95*smoothstep(0.42,0.05,kiyi)*smoothstep(-0.25,0.0,kiyi)` tilting normal downward and tightening roughness by `-60%`!).
  - **Interdental subsurface warmth:** Thin approximal enamel scatters warm orange from adjacent dentin (`vec3f(1.04, 0.80, 0.50)` + emissive `vec3f(1, 0.62, 0.30)*0.20*ince`) instead of hard black contact lines.
  - **Per-tooth saliva film:** Random `islak` per tooth varies roughness (`0.074 * [1.0..0.55]`) and enamel `F0 = 0.056` (`n = 1.62`), overlaid with crisp curved window highlights (`disPar`).

### 2.3 Gums/Gingiva, Tongue & Oral Cavity (`et.ts`, `dil.ts`, `agiz.wgsl:110–232`)

- **Gingiva (`eti`, `agiz.wgsl:110–113`):**
  - Free-margin pink `(0.455, 0.268, 0.236)` → attached `(0.392, 0.182, 0.164)` → deep alveolar red `(0.285, 0.070, 0.064)` with subtle branching mucosal veins (`dm`).
  - Raised **interdental papilla highlight** (`sirt_ = exp(-v.f.x² / 0.55)`), tight **wet free-margin bead** (`ken`: `roughness` drops `0.085 → 0.060`, **`F0` jumps `0.060 → 0.150`**, normal tilted outward `±0.45`), and high subsurface wrap (`yay = 0.75`).
- **Tongue (`dili` & `dilNokta`, `agiz.wgsl:115–129`):**
  - Procedural **0.45–0.50 mm filiform papillae** grid (9-cell jittered Voronoi-Gaussian bumps) + sparse red **fungiform papillae** (`step(0.965, kim)` → `(0.36, 0.085, 0.082)`).
  - Age-scaled dorsal **white-pink coating (`pas`)** thickest posteriorly and medially, vanishing at tip/edges.
  - **Discrete wet saliva sparkle dots** (`dilNokta`: `~1 mm` spacing, `0.3–0.6 mm` specular pinpoints on tip curve) rather than a uniform plastic sheen! Roughness `0.06` (flattening and turning oilier with age `+0.095*ya`), `yay = 0.8`.
- **Oral cavity & multi-bounce reddening (`zari`, `agiz.wgsl:130–133, 206–209`):**
  - Hard palate `(0.400, 0.176, 0.146)`, soft palate/uvula `(0.350, 0.148, 0.124)`, floor of mouth `(0.325, 0.112, 0.100)`, throat darkens exponentially into `(0.150, 0.044, 0.044)`.
  - **Analytic cavity inter-reflection:** Computes lip-aperture visibility `G = ap.w` (and directional vector `ap.xyz`), then evaluates geometric series bounce:
    ```wgsl
    ic = (agV.gir.rgb + agV.cev.rgb) * ro * Gy * ... / (1.0 - ro * (1.0 - Gy));
    ```
    As `G → 0` inside a barely open mouth, red bounce dominates — natural deep burgundy depth with zero ray tracing!
- **Wet lip transition (`dudakboya.wgsl:12–26, 46` & `agizZar`):**
  - `temas`: darkens the exact seal line where upper & lower lips touch.
  - `iceri`: projects view ray against the live 32-sample lip rim curve (`agV.kes`) to detect the wet inner vermilion (`0..3 mm` upper, `0..1.5 mm` lower) and injects warm **teeth-bounce pink fill** (`ac2`) on the last `0.7 mm` of the upper lip so it never crushes to a black slit!
  - `pembe`: subtle pink mucosal transition inside the lower lip when mouth opens `>4–9 mm`.
  - `agizZar` (`zar.ts` + `zarFs`): renders the actual inner surface of lips/cheeks behind the teeth using an automatically stripped `31 KB` slice of `agiz.wgsl` (zero `discard` so early-Z stays active!).

---

## 3. Complete Inventory & Technical Breakdown of `src/kil/` (14 files, 1,770 LOC)

### 3.1 File Inventory (all 14 files)

| File | LOC / Size | Role |
| --- | ---: | --- |
| `kok.ts` | 268 L / 74.9 KB | Master CPU seeded follicle & strand generator (`TUR` 0..5), `sacMaske` hairline cutout, **`ayvaTablo` per-triangle vellus table**, ear hairs (`KULAKKIL`), strand packing (`KELIME=12` `u32`/strand). |
| `kil.wgsl` | 362 L / 106.5 KB | Full GPU hair engine: `tabloKur`/`albumKur` (`Np` + multi-scatter LUTs), `donustur` (transform/age/shade), **`ayvaUret` (live 3D GPU vellus generator)**, `dilimYay` (screen-space segment slicer), **`yazInce`/`yazGenis` (`K=3` atomic-packed 6-word/px rasterizer)**, `karola`/`karoYaz` (8×8 active-tile list), `birlestir`/`birlestirY` (exact composite + residual `tau` + shadow/root coupling). |
| `kil.ts` | 119 L / 21.6 KB | WebGPU compute pipeline orchestration (9 compute passes: `donustur`, `ayvaUret`, `dolayliYaz`, `yazInce`, `yazGenis`, `karola`, `karoYaz`, `birlestir`, `birlestirY`). |
| `deri.ts` | 38 L / 10.5 KB | **Root-to-skin coupling** (`deriHaritasi`): bakes UV `512²` **`tau`** (scalp optical thickness & albedo) + `1024²` **`kok`** (beard/brow cold root shadow, lash-line darkening, scalp grey-brown under-tint) + `KIL_DERI_WGSL` (`kilIsik`, `kilOrtam`). |
| `kapsama.ts` | 21 L / 2.2 KB | Exact analytic **trapezoidal pixel-box intersection** coverage (`kaplama`, `ucPayi`) — anti-aliased subpixel strand width with zero shimmer. |
| `tutam.ts` | 44 L / 5.9 KB | **3D anisotropic Voronoi tuft/clump encoding** (`tutamKod`, 16 bits/strand: `sqrt(F1/F2)`, lateral offset `dv`, 4-bit seed) + front hairline sparse-comma override (`ONSAC`/`onKod`/`onDeri`). |
| `yon.ts` | 158 L / 34.6 KB | Control-arrow direction/density/length/diameter/greyness tables for `SAC`, `SAKAL`, `KAS`, `BIYIK`, `YANSAC`, `CENETOPU`, `KULAKKIL`, `AYVA`, `BOYA`. |
| `yas.ts` | 445 L / 179.1 KB | Age-transform rules (`58` is master; ages `8, 24, 90` derived per-strand on GPU with zero frame cost): hairline recession, greying, `GENCAYVA` youth fuzz, `GENCSAKAL`, `YASLITEL`. |
| `yasakis.ts` | 4 L / 7.2 KB | Measured hairline flow tables (`AKIS8`, `AKIS24`, `AKIS90`) solved from 6 angles per portrait (blended with `14 mm` radius). |
| `kas.ts` | 94 L / 23.7 KB | Shared 4-age eyebrow density (`12×10` grid) & measured flow field (`AKI`): `KASSAY = { asil: 1957, ham: 2057, genc: 5579 }`. |
| `sakal58.ts` | 69 L / 15.0 KB | Age-58 beard refinement (per-region thinning, thickening, lengthening, curling, jaw/neck flow). |
| `yakin.ts` | 23 L / 3.4 KB | Close-up second-shape slot (`YAKINTUR`): swaps beard to higher-detail close-up geometry inside macro distance with zero extra draw cost when far. |
| `hazir.ts` | 28 L / 3.2 KB | Splits CPU startup build across 2 parallel Web Workers (`sac` \| `sakal, kas, kirpik, kulak`). |
| `ek.ts` | 97 L / 14.5 KB | Renderer plugin hook running after TAA (`'ust'`), reusing exact jitter & lens parameters. |

### 3.2 Exact Strand Counts, Hair Types & Vellus/Peach-Fuzz (`README.md`, `kok.ts`, `kas.ts`, `yon.ts`, `kil.wgsl`)

- **Total persistent strands (age 58 master, `README.md:67`):** **`197,162` hairs** — zero triangle geometry!
- **6 `TUR` categories (`kok.ts:8`):**
  1. `TUR.sac = 0`: Scalp hair (crown, sides `YANSAC`, sideburns `FAVORI`, nape `ENSE`, sparse frontal comma hairs `ONSAC`).
  2. `TUR.sakal = 1`: Beard, moustache (`BIYIK`), chin tuft (`CENETOPU`), neck stubble (`boyun58`). Uses `SAKALCM2 = 2.75` spacing multiplier and `ADAY = [2.0, 1.13, 1.5, 0, 0, 1]`.
  3. `TUR.kas = 2`: Eyebrows — **`1,957` active / `2,057` seed slots** at age 58 (`KASSAY`, `kas.ts:8`); **`+5,579` extra youth brow strands** (`genc`).
  4. `TUR.kirpikUst = 3`: Upper eyelashes — **`93` left / `95` right** drawn from `124` candidates (`kirpik_olcu.ts:14`), clumped 2–4 tips (`OBEK.kuru.pay = 0.72`).
  5. `TUR.kirpikAlt = 4`: Lower eyelashes — **`41` left / `37` right** drawn from `54` candidates (`kirpik_olcu.ts:15`).
  6. `TUR.kulak = 5`: Ear-canal hairs (`KULAKKIL`, `yon.ts:148`): `110` candidates thinned to **`3` visible pale fine hairs/ear** (`2.4–2.8 mm` long, `34 µm` diameter).
- **Nostril hair check (verified empirically):** **There are NO explicit nostril hairs in `src/kil/`!** In fact, `ayvaTablo` explicitly *excludes* `'burunici'` (inside nostril), `'dudak'`, `'kapakici'`, `'agizici'`, and `'kapak'` (`kok.ts:33`).
- **Actual 3D Vellus / Peach-Fuzz Hair (`ayvaTablo` + `ayvaUret`, `kok.ts:32–36`, `kil.wgsl:233–243`):**
  - Precomputed density/direction table **per skin triangle** (`u32`: tangent dir `snorm8×2` | density `÷500 /cm²` | length `÷3 mm`). Up to **`440 /cm²`** across cheeks/jaw/forehead/neck (`yon.ts:AYVA`), **`460 /cm²`** on ear rims (`1–2 mm` translucent rim fuzz).
  - Generated **live on GPU every frame** inside a compute shader (`ayvaUret`), capped at **`AYVA_SON = 24,000` live 3-point curved strands**!
  - Smart LOD culling: when far (`K.mm > 0.11`), *only* emits near the silhouette grazing rim (`abs(dot(N, V) - 0.05) <= 0.4`, fading out past `0.095`!), so backlit cheek/ear peach-fuzz glows naturally without wasting memory on interior faces.
  - Physical vellus radii: **`r0 = 6.0–11.5 µm`** (`0.5e-6 * (12 + 11*r)`), `0.66×` on ear rims, 45% short resting phase (`0.35× L`), 6% extra-long (`1.8× L`).

### 3.3 Clumping (`tutam.ts`), Parting & Flyaways

- **3D Anisotropic Voronoi Tuft Clumping (`tutam.ts:12–30`):**
  - Evaluates an elongated 3D Voronoi cell (`UZAMA` along growth direction `h`) at the strand's visible point `p0 + GORUNEN*Lt*h`.
  - Encodes `0x8000 | (w<<12) | (sqrt(F1/F2)<<8) | (signed_offset_dv<<4) | seed4` into **16 bits per strand** — shading drives dark roots/bright tips & lock-to-lock hue/brightness contrast (`tutamli`, `kil.wgsl:87`) across tufts without modeling ribbon geometry!
- **Hairline / Parting / Flyaways:**
  - `ONSAC` (`tutam.ts:36`) repurposes the same 16-bit word when bit 15 is `0`: encodes sparse frontal comma hairs (yaw offset, shortened `1.2..5.7 mm` length, root dark / tip white).
  - `yasakis.ts` holds 6-angle solved portrait flow vectors blended with `14 mm` radius.
  - Neighbor-group curl/drift + random long single flyaways (`YASLITEL.yan = 1.5 /cm²`, `GENCSAKAL.uzun = [0.07, 1.3]`).

### 3.4 Exact `K=3` Front-Most Sorted Compute Tile Renderer (`kil.wgsl:257–362`)

Pipeline: `donustur` → `ayvaUret` → `dolayliYaz` → `yazInce` + `yazGenis` → `karola` → `karoYaz` → `birlestir` / `birlestirY`.

- **Per-pixel memory (`KAT = 6` `u32` words = `24 B/px`):**
  - `katman[y + 0..2]`: **3 front-most sorted segment hits** packed into a single `u32` and sorted **lock-free** via **`atomicMax`** on bitwise-inverted key:
    ```wgsl
    let ters = ~((dz << ab) | select(0u, 1u << kb, tuy && ab > kb) | kid);
    ```
    Depth `dz` spans `0.28 m` (`280 mm`) above `K.z0` in `11–12` bits (`~137 µm` quantum when `ab = 21`).
  - **Clever `tuy` (vellus/peach-fuzz) slot-guard bit (`kil.wgsl:297–298`):**
    If a vellus strand drops below the front slot (`i >= 1`), `if (ab > kb && ((~v >> kb) & 1u) == 1u) { break; }` prevents translucent backlit fuzz from pushing out solid dark scalp hair behind it (eliminating white-dotted silhouette halos!).
  - `katman[y + 3]`: Total summed coverage `c * 4096` (`atomicAdd`) → residual tail optical depth `kalan = max(kt[3]/4096 - top, 0)`.
  - `katman[y + 4]`: Low 16 bits = **shadow optical depth `go * 512`** cast by strands onto skin; high 16 bits = **follicle-mouth root darkening `kk * 512`** (`yazGenis`, `kil.wgsl:322`).
  - `katman[y + 5]`: Coverage-weighted luminance moment `c * lum * 65536` (`atomicAdd`) for energy-aware residual tail toning (`kalanTon`, `kil.wgsl:359`).
- **8×8 Tile Culling (`karola`, `karoYaz`):** Only 8×8 tiles touched by `atomicOr(&katman[kb + kr], 1u|3u)` are dispatched to `birlestir` (far) or `birlestirY` (near). Adjacent segments of the **same strand** (`ti == oncekiTel`) are summed additively rather than multiplied, eliminating bright/dark double-darkening seams at vertex joints (`kil.wgsl:356`)!
- **Composite skin darkening (`kil.wgsl:358`):**
  ```wgsl
  deri.rgb *= (1.0 - 0.75 * (1.0 - exp(-go))) * exp(-min(kk, 1.6) * vec3f(1.0, 0.95, 0.88));
  ```

### 3.5 Marschner / Chiang Hair Shading & Chromatic Self-Shadow (`kil.wgsl:41–118`)

- **Model:** Chiang 2016 / `pbrt-v4` §9.9 with `ETA = 1.55`, cuticle tilt `ALFA = 0.0436 rad (2.5°)`, longitudinal roughness `BM = 0.18`, grey hair medullary scatter `OZ = 0.42`.
- **Melanin absorption (`kil.wgsl:97`):**
  ```wgsl
  fn sigma(p: vec2f) -> vec3f {
    return p.x * vec3f(0.419, 0.697, 1.37)      // eumelanin
         + max(p.y, 0.0) * vec3f(0.187, 0.4, 1.05)  // pheomelanin
         + max(-p.y, 0.0) * vec3f(1.0, 1.04, 1.12); // neutral grey
  }
  ```
- **4 Lobes (`R, TT, TRT, residual`):** Longitudinal `M3` using accurate Bessel `lnI0` (`Mp`), shifted `(+2α, -α, -4α)` with variances `(v, 0.25v, 4v, 4v+0.6*ak)`. Azimuthal `NpH` integrated over pixel footprint `NpOrt` (1–7 samples) when resolved, or sampled from precomputed **`64 × 32 × 32` 3D LUT (`tabloKur`)** when subpixel!
- **Chromatic multi-scatter self-shadow (`telIsik`, `kil.wgsl:106–112`):**
  Precomputes directional scattering albedo `af` (`albumKur`, `64`-pt azimuthal integral over `tablo`). Along self-shadow optical depth `tau = nL*(1-t)*ci / max(dot(N,w), sqrt(H/180))`:
  ```wgsl
  L += E * (exp(-tau) * f1 + (1.0 - exp(-tau)) * pow(af, vec3f(tau)) * f2);
  ```
  where `f2` broadens the longitudinal lobe by `(0.1 + tau)*v0()`! That produces true warm saturated deep-shadow hair glow instead of muddy black.

### 3.6 `kok` / `tau` Root-to-Skin Coupling (`deri.ts:6–38`)

- **UV `tau` (`512×512`):** Blurred (`r=2` triangle filter, `~2.5 mm`) scalp optical thickness `t/1.5` (`R`) and average hair albedo (`G`). Skin shader applies:
  - Direct: `kilIsik(t, nw) = e + (1-e)*t.g`, `e = exp(-1.5*t.r / max(nw, 0.15))`
  - Ambient: `kilOrtam(t) = k + (1-k)*t.g`, `k = exp(-1.55*0.785*1.5*t.r)`
- **UV `kok` (`1024×1024`):** Stores follicle-mouth darkening (`p`, blurred `r=1`), cold beard/brow dermal scatter (`p2`, blurred `r=2`), **upper-lash-line soft brown band** (`kp`, `~3 mm` fading over `4 mm`), and **scalp skin desaturation** (shifts scalp skin from pink `a*=20` to grey-brown `a*=4–6` so gaps between hairs never look pink!).

---

## 4. Direct Contrast vs. Loft Eye, Mouth & Hair Pipelines

### 4.1 What Loft Got RIGHT (Keep / Build On!)

1. **Corneal Chromatic Dispersion (`bake_cornea_caustic_lut.py`):** Loft traces separate RGB indices **`(1.372, 1.376, 1.384)`** with exact flux conservation (`rtol = 1e-12`, max flux error `< 1e-6`), outperforming `Nobody`'s achromatic `n = 1.336` LUT!
2. **Exact Sorted `K=8` + Pass-B Tile Sorter (`stdlib/groom/tile.wgsl`):** Strictly **superior** to `Nobody`'s `K=3` sorter! `tile.wgsl` runs `K=8` front-most sorted hits in a `5.0 KiB` SoA workgroup cache, closes the tail with an associative `u32` linear-gradient estimator, and conditionally triggers Pass B (8-bin ordered local-depth histogram) on backlit/specular HDR variance — with zero overflow and deterministic `f16` quantization.
3. **Subpixel Hair Coverage (`stdlib/groom/curve.wgsl`, `tier3_hair_k3.wgsl`):** Filtered Gaussian CDF difference (`coverage_gauss`) and `longitudinal_gauss` eliminate segment-joint pinholes and shimmer cleanly.
4. **Continuous Skin-Bound Attachment (`build_tier3_hair.py:164–198`, `seat_fibers`):** Quantized barycentrics + outward Bezier normal-cone proof guarantees zero lash/eyeball penetration across smile deformations (`verify()` checks continuous swept AABB clearance!).
5. **Stylized Macro Groom Assets (`round_4`):** `clump_hair_v4.bin` (airtight sculpted ribbons, zero forehead sawtooth, bold brows, joined winged lashes) and `coils_v4_man` (matte obsidian scalp undercoat, 8-seg curls at `-41%` verts) already excel for stylized/hero-distance portraits.

### 4.2 Exact Gaps Explaining Why `Nobody` Still Looks More Real Close-Up

| Priority | Missing Feature in Loft | Exact `Nobody` Reference | Visual Impact |
| :---: | --- | --- | --- |
| **P0** | **Real 3D tear meniscus + wet caruncle/plica + wet lid shelf** | `kapak.ts` (`siviAg`, `pinarAg`, `rafAg`), `goz.wgsl` (`siviParca`, `pinarParca`, `rafParca`, `gzYasYay`, `gzPinarIsil`) | Transforms "CG eyeball in socket" into a living, wet human eye — continuous curved lower tear gleam + broken wet caruncle glints + rounded pink waterline. |
| **P0** | **Corneal catchlight realism & lash shadow on eye** | `goz.wgsl` (`gzYansiL`, `gzPencere`, `gzKirpikOrt`), `kirpik.ts` (`1024×128×2` map) | Breaks up synthetic white-box reflection via window muntins + lash-root lid-edge break-up; casts crisp soft lash shadows across sclera and refracted iris. |
| **P0** | **Iris parallax relief + crypt-deflected fibrous atlas + entry-point lid shadow** | `iris.ts` (`2048×512` + height mip), `goz.wgsl` (`gzIris` 8–18 step march + 4 shadow steps), `kostik.ts` `(entry_x, entry_y)` | Eliminates "flat painted disc" look at macro distance; crypt shadows shift organically with gaze and light. |
| **P1** | **Wire `tier3` hair into `stdlib/groom/tile.wgsl` (drop `kil_accumulate` OIT approx)** + add **`tuy` slot-guard** | `kil.wgsl` (`katmanaYaz` line 298, `birlestirY`) vs. `tier3_hair_k3.wgsl` (`kil_accumulate`) | Replaces order-independent moment smear with exact front-ordered `K=8` + tail closure; protects dark hair behind rim peach-fuzz. |
| **P1** | **Live 3D GPU vellus/peach-fuzz (`ayvaUret`) + 16-bit Voronoi tuft clumping (`tutam`)** | `kok.ts` (`ayvaTablo`), `kil.wgsl` (`ayvaUret`), `tutam.ts` (`tutamKod`) | Adds unmistakable photographic backlight rim glow on cheeks/ears/jawline and sharp 1–4 mm tuft micro-contrast in short hair. |
| **P1** | **Real 3D mouth pipeline (teeth, gums, tongue, wet inner lip)** | `dis.ts`, `et.ts`, `dil.ts`, `agiz.wgsl` (`disi`, `eti`, `dili`, `zari`), `dudakboya.wgsl` (`iceri`, `pembe`) | Replaces flat red/beige oral polygons with translucent incisal enamel, wet gingival meniscus, papillary tongue with discrete saliva specks, and red multi-bounce cavity depth. |
| **P2** | **Physically-branched sclera vessels + pinguecula + age-driven arcus senilis** | `damar.ts` (Murray's law `d0³=d1³+d2³`, 3 depth strata), `goz.wgsl:268` | Upgrades repeating sine-wave sclera veins (`t3_eye_sclera`) to asymmetric vascular trees and anatomically crisp aging rings. |
| **P2** | **Gaze mechanics (`kappa`, Watson-Yellott pupil, saccades, blink roll)** | `bakis.ts` | Eliminates "dead stare" in live/animated portraits. |

---

## 5. Generalizable `stdlib/` Algorithms vs. 1-Actor Hardcoded Hacks

| Keep as Generalizable `stdlib/` Modules (0 actor magic) | Leave Out / Demote to Per-Actor Data Assets (1-actor hacks) |
| --- | --- |
| **`stdlib/optics/eye_cornea.wgsl`**: Analytic sphere+conic ray hit, chromatic RGB caustic LUT sampling storing `(irradiance_rgb, entry_xy)` for refracted lid shadow, `gzAralik`-style dual-edge lid clearance, **real parametric `siviAg`/`rafAg`/`pinarAg` tear/waterline/caruncle generators** (inputs: eye radius + lid curve spline!). | Hardcoded portrait eye-color/tone ratios (`GZ_AKYAN`, `GZ_AKYAS`, `GZ_AKIC`, `GZ_AKGOLGE`, `GZ_HALKA`, `GZP24` — 18–24 element lookup arrays fitted to one AI man's 8/24/58/90 photos). |
| **`stdlib/optics/iris_atlas`**: Seeded polar `2048×512` fibrous iris generator with Fuchs crypt deflection, height mip pyramid, 2-scale AO, parallax march + 4-step shadow; parameterized purely by pigment & crypt counts. | `GZ_YERI`, `kY`, `kb`, `uz_`, `ssY` camera-angle catchlight size/shift overrides tuned per eye & per age (`8/24/58/90` right vs. left). |
| **`stdlib/optics/sclera_vessels`**: Murray's-law 3-depth-stratum branching vessel generator + circum-limbal loops + Beer-Lambert depth absorption. | `cevre_*`, `cocuk_tablo`, `genc_tablo`, `yasli_tablo`, `dudak_tablo`, `dudak_yuz`, `kose_tablo` (single-actor portrait delta tables). |
| **`stdlib/optics/gaze_controller`**: Kappa offset, Watson-Yellott pupil reflex with asymmetric `τ`, Beta-profile saccades, damped blink + Bell's phenomenon roll. | `PORTRE_BAKIS = [0.1117, 0.0157, 1.571]` and per-eye asymmetry hacks (e.g. `lekeli: !L`). |
| **`stdlib/mouth/`**: Parametric dental-arch 28-tooth generator + tooth-wrapping gingiva + articulated tongue + `disi`/`eti`/`dili`/`zari` shaders (enamel translucency, perikymata, papillae, cavity bounce `E/(1-ρ(1-E))`, `iceri` wet inner-lip fill). | Hardcoded tooth `#5` silver amalgam filling (`no == 5u`), fixed `YUKARI = 2.5 mm`, age-specific lip color clamps (`yatistir`, `tel`, `BANT`). |
| **`stdlib/groom/tile.wgsl` upgrades**: Keep Loft's superior `K=8` + Pass-B sorter; add (a) **`tuy` vellus slot-guard bit** from `kil.wgsl:298`, (b) **same-strand segment-joint deduplication** (`ti == oncekiTel`), (c) **`tutamKod` 3D anisotropic Voronoi tuft encoding** (16-bit/strand), (d) **GPU silhouette-culled `ayvaUret` vellus generator**, and (e) **Chiang/Marschner `64×32×32` `Np` + `album` multi-scatter LUTs** with chromatic self-shadow. | Hardcoded age-58 beard/sideburn/ear coordinates (`SAKAL58`, `KULAKKIL.iz`, `CENETOPU`, `YANLAR`, `KOSEAK`, `ONDERI`, `TUT58A/B`, `TUT90A/B`, `AKIS8/24/90`). |
