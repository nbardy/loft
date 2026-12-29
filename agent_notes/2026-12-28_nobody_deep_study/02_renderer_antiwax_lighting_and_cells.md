# Deep Study 02: `Nobody` Anti-Wax Renderer, Lighting, Micro-Cells & Sweat (`src/cizici/`, `src/hucre/`, `src/su/`)

> **Scope & Sources Audited**
> - `/tmp/ediz_nobody_repo/src/cizici/` — **63 files** (renderer, lighting, SSS, multi-bounce GI, TAA, DoF, color science, camera chain)
> - `/tmp/ediz_nobody_repo/src/hucre/` — **9 files, 545 LOC** (3D Voronoi epidermal domes, ridges, micro-pores, wrinkles, age surfaces)
> - `/tmp/ediz_nobody_repo/src/su/` — **6 files, 1,214 LOC** (thin water/sweat film, droplets, refraction, glass, splash solver)
> - **Contrasted directly against Loft:**
>   - `out/tier_pyramid_v1/tier3_optics/tier3_voronoi_skin.wgsl` (221 lines)
>   - `out/tier_pyramid_v1/tier3_hair_and_scene/tier_pyramid_compare.wgsl` (481 lines)
>   - `stdlib/materials/openpbr.wgsl` (822 lines)
>   - `out/vertical_9_head/03_loft_openpbr_aaa_head/portrait.wgsl` (365 lines)

---

## Executive Summary

`Nobody` does **not** beat the "waxy/wet-plastic CG" look with a single magic BRDF. It beats it through **seven mutually reinforcing optical and signal-processing invariants** that are tuned directly against portrait photography in CIE `L*a*b*` space (including explicit blind-test notes right in the shader comments):

1. **Real LTC Rectangular Area Lights** (`ltc.ts`, `temel.wgsl`, `yuzey.wgsl`) with a two-zone softbox (`0.65` outer + `0.35 × 0.55²` inner hot core), NOT a directional point light. Even the grazing rim light (`l == 2u`) switches off LTC to a fixed `2×5` quadrature because LTC under-predicts the grazing tail by **40–60%**.
2. **Separate-Normal Dual-Lobe GGX + Highlight Desaturation** (`yuzey.wgsl`): the narrow oil lobe uses amplified micro-slopes (`PEGIM = 1.6×` on pores, dropping to `1.0×` on deep wrinkles), while the broad skin-sheath lobe uses its **own smoother normal** (`GNOR`, `GSIR`) and higher roughness (`GPUR`) plus `GREN`/`GRENK` Fresnel desaturation so bright glare turns pale warm-neutral instead of glowing pink/orange plastic.
3. **Direct Roughness Parameterization (`α`, not `r²`) + Subpixel Variance Folding** (`cizim.wgsl`): skin `α_narrow` is `0.20–0.34` (`r_perceptual = 0.45–0.58`), `α_broad` is `0.40–0.54` (`r_perceptual = 0.63–0.73`), and mesh normal curvature folds directly into `α²` (`Tokuyoshi & Kaplanyan 2019`), capped at `k ≤ 0.18`.
4. **Decoupled 7-Band Burley SSS with Real Diffusion Length** (`sacilmaD(kan) = (0.36, 0.128, 0.096) mm`, `WD = [0.07..0.44] mm`), split between pixel-space sharp irradiance (`σ = 0, 0.12, 0.25 mm`) and UV-space separable Gaussian pyramid (`σ = 0.5, 1, 2, 4 mm`). **No diffuse wrap on top of SSS blur.**
5. **16-Slot UV-Space Multi-Bounce GI & Openness** (`sekme.wgsl`, `topla.wgsl`, `ODA = 6.3`) plus hair-to-skin transmittance & strain-diluted root darkening (`ten.wgsl`: `kilTau`, `kilKok`, `kilIsik`, `kilOrtam`), nostril/lip deep-red cavity bounce (`golge.wgsl`), and ear translucency with 3D isotropic grain (`kulak.wgsl`).
6. **Non-Plastic Film/Sweat Optics** (`yuzey.wgsl` `filmYuzu`/`filmAyna`, `gorus.wgsl` shoreline feathering): thin water/sweat films are **broken by 0.5–1.5 mm bumps (`filmYumru`)**, attenuated in shadow sides (killing "frosting"), feathered across a 9 mm dry-to-wet margin (`NEM`), and suppress *broad* dry glare less than *specular plate* artifacts.
7. **Portrait-Calibrated Hybrid Tone Mapping & Sensor Craft** (`kamera.wgsl`, `parla.wgsl`, `taa.wgsl`, `kiltaa.wgsl`): hybrid luminance/per-channel `1.35` contrast curve, `1.1×` sat, deep shadow toe `y/(y+0.006)`, hybrid shoulder (`0.35` per-channel + `0.65` luminance so skin does not shift yellow), `2.8%` 5-level Jimenez flare, luminance-only unsharp mask (`σ = 0.9`), and `1.1 px` luma / `2.0 px` chroma sensor grain (`benek`).

**Bottom-Line Diagnosis of Loft's `tier_pyramid_v1` Waxy Regression:**
Our `tier_pyramid_v1` (`tier3_voronoi_skin.wgsl` + `tier_pyramid_compare.wgsl`) looks **dramatically waxier than BOTH `Nobody` AND our earlier `vertical_9_head/03_loft_openpbr_aaa_head/portrait.wgsl`** because of six stacked bugs/omissions:
1. **Roughness parameterization mismatch (`2.5×–4.5×` too mirror-sharp):** `tier3_voronoi_skin.wgsl` treats `sharp = 0.22..0.36` as perceptual roughness `r` and squares it twice (`a2 = r⁴ + 0.0036 → α = 0.048..0.130`), vs. `Nobody`'s `α = 0.20..0.34` (`r = 0.45..0.58`).
2. **Double-blurred SSS + terminator over-wrap:** `t3_shade_skin_nobody` applies `t3_skin_wrap(nl, 3.50)` (`w = 0.412`!) **AND** `tier_pyramid_compare.wgsl` then runs a 3-ring screen-space Burley blur (`[0.45, 1.20, 3.50] mm`, implying `d_R = 0.583 mm`, `1.6×` wider than `Nobody`'s `0.36 mm`).
3. **Single directional point light with no LTC area lights** (`0.0036` tiny angular floor instead of a 1.25×2.1 m softbox cone), and no specular from fill or rim lights.
4. **No Fresnel energy conservation on diffuse:** `coat = 1.0 - 0.028 * (0.8 + 0.4 * oil)` is a static constant instead of `(1 - DFG/LTC_albedo)`.
5. **Micro-relief completely killed at portrait crop & un-amplified on the sharp lobe:** At default `crop().w = 158`, `mm_per_pixel = 0.308 mm/px` > `0.225` so `t3_skin_footprint` zeroes out *both* Voronoi domes and pores; and even up close there is no `PEGIM = 1.6` sharp-lobe slope amplification and no Tokuyoshi-Kaplanyan normal-curvature roughness folding (`openpbr_fold_slope_variance`).
6. **ACES fitted shoulder tone curve** with no bloom/flare, no luminance-only unsharp mask, no sensor grain, and no multi-bounce GI (`sekme`).

Meanwhile, **`vertical_9_head/03_loft_openpbr_aaa_head/portrait.wgsl`** already gets many of these right (energy-conserving `openpbr_prepare` + `DfgLut`, EON diffuse, LTC sheen, `openpbr_fold_slope_variance` for grazing & panel width, PCSS shadows, per-vertex `a.gi`, and a non-ACES custom tone curve) — so the fastest path to photorealism in Loft is **keeping `stdlib/materials/openpbr.wgsl` + `portrait.wgsl`'s architecture and grafting `Nobody`'s generalizable LTC, dual-normal, SSS, GI, and camera-chain upgrades onto it**, while **discarding `Nobody`'s 1-actor UV hacks** (`saten90`, `alinYer`, `sakYum`, `sirt`, `boyun.wgsl`, `kulak.wgsl` lookup tables).

---

## 1. Complete Inventory & Breakdown of `src/cizici/` (All 63 Files)

> *Note on Turkish filename/identifier translation:* `cizici` = renderer; `boru` = pipeline; `agac` = BVH tree; `dikis` = UV seam; `gorunum` = light shadow view; `gorus` = visibility; `sekme` = bounce (GI); `isinim` = irradiance; `yay` = scatter/blur; `cikis` = exitance; `kopru` = bridge; `parla` = bloom/flare; `odak` = focus/DoF; `daire` = circle of confusion; `onplan` = foreground; `buda` = dead-branch pruner; `olu` = dead-code sweeper.

### 1.1 Complete 63-File Inventory

| File | LOC | Translation / Role | Space / Stage |
|---|---:|---|---|
| `agac.ts` | 24 | BVH tree builder (16-bin SAH, 2 child boxes/64 B, ≤4 tris/leaf) | CPU / Geom |
| `biriktir.wgsl` | 6 | `accumulate`: f32 running average for `portre` mode (up to 256 spp) | Screen / Post |
| `birles.wgsl` | 3 | `merge`: packs pairs of small textures (`kilT+kilK`, `gerinim+kan`) into `2d-array` to stay under 16-texture binding limit | UV / Util |
| `boru.ts` | 94 | `pipeline`: declarative `@bag var name` binding binder + GPU timestamp helper (`SAAT`) + `UvBolum` splitter | Infra |
| `boyun.ts` | 19 | `neck`: base64-packed measured neck color grids & line atoms (1-actor/4-age hack) | CPU / Actor |
| `boyun.wgsl` | 25 | `neck`: B-spline color offset + micro-line atoms for neck (`boyunKat`, `boyunKenar`, `by90`) | Skin / Actor |
| `buda.ts` | 56 | `prune`: static dead-branch & dead-function stripper using known age weights (`dA.agr.*`) | Compiler |
| `cikis.wgsl` | 6 | `exitance`: `√A · yay1 + π · gecenH` — exitant light map read by bounce rays (`sekme`) | UV / SSS |
| `cizici.ts` | 389 | `renderer`: full `Cizici` orchestrator, resource setup, pass DAG, age-specialized shader compilation, `portre()`/`foto()` | Core |
| `cizim.wgsl` | 76 | `draw`: analytic barycentric visibility-buffer shading (`deriFs`), `sirt` temple ridge, `sakLif` lines, curvature→roughness `k`, placeholder eye (`gozFs`) | Screen / Shade |
| `daire.wgsl` | 4 | `circle`: shared CoC alpha header for `odak.wgsl` and `onplan.wgsl` | Screen / DoF |
| `deri_yer.wgsl` | 23 | `skin_placeholder`: fallback procedural `deri()` struct & signature when full `doku/deri.wgsl` isn't attached | Skin / Stub |
| `dikis.ts` | 21 | `seam`: builds `rg32float` seam-padding map (`pay{N}`) mapping out-of-island texels to opposite seam UV (`-1` inside, `-2` empty) | CPU / UV |
| `fenerderi.wgsl` | 49 | `flashlight_skin`: 22 mm point-light skin term (`fenerPuruz`, `fenerParilti`, `fenerParTavan`, `fenerYakin`) | Screen / Light |
| `fenergoz.wgsl` | 17 | `flashlight_eye`: restores baked studio lid darkening under direct flashlight (`FGK`) | Screen / Light |
| `fenerisi.wgsl` | 2 | `flashlight_irradiance`: adds flashlight term to UV irradiance map | UV / Light |
| `gecis.wgsl` | 7 | `transition`: cross-fades real-time vs. converged `portre` accumulation | Screen / Post |
| `gecmis.wgsl` | 13 | `history`: YCoCg conversion + Jimenez 5-tap bicubic filter (`KES = 0.62`, sharper than Catmull-Rom `0.5`) + `taaYakin()` | Screen / TAA |
| `golge.wgsl` | 19 | `shadow`: atlas comparison sampling (`gorunur`), rim-light flag (`siper`), thickness (`yolu`), translucency fits (`gecirgen`, `kulakKizil`, `kulakIci`, `derinKizil`, `dudakKizil`) | Shared / Light |
| `gorunum.wgsl` | 6 | `view`: depth-only shadow atlas pass (32 instanced light views) | Atlas / Shadow |
| `gorus.wgsl` | 18 | `visibility`: UV-space per-light visibility `V[0..2]` + temporal blend + translucency `G` + 9 mm water-edge feathering (`NEM`) | UV / Light |
| `harita.wgsl` | 11 | `map`: rasterizes mesh into UV space → `konumH` (`rgba32f`: pos + `|∂P/∂u|`), `normalH` (`rgba16f`: N + `|∂P/∂v|`), `tenH`, `yagH` | UV / Geom |
| `ilk.ts` | 18 | `first`: lightweight shader variant for instant first frame while full shaders compile | Compiler |
| `isin.wgsl` | 26 | `ray`: stack-based BVH ray-triangle intersection (depth 32, Möller-Trumbore, two-sided) | Shared / RT |
| `isinim.wgsl` | 7 | `irradiance`: `√(A · kilKok) · E` — input to the Burley Gaussian pyramid | UV / SSS |
| `kamera.wgsl` | 32 | `camera`: Catmull-Rom upscale, `0.028` bloom mix, hybrid `1.35` tone curve, toe `0.006`, luma unsharp (`σ=0.9`), sensor grain (`benek`), sRGB | Screen / Post |
| `kiltaa.wgsl` | 62 | `hair_taa`: post-TAA hair/water temporal filter + silhouette foreground/background hair separation (`kenarKil`, `arkaKil`, `telDaire`, `incele`) | Screen / TAA |
| `kisalt.ts` | 33 | `shorten`: merges `isinim` + `cikis` into one shader (`uvtek.wgsl`) to halve heavy `deri()` compile time | Compiler |
| `kopru.wgsl` | 8 | `bridge`: precomputes coarse-proxy bridging offset (`kopruH`) so low-poly shadow mesh doesn't self-shadow creases | UV / Shadow |
| `kose.wgsl` | 19 | `vertex`: area-weighted smooth normals (welded across seams) and per-island tangents `∂P/∂u, ∂P/∂v` | Compute / Geom |
| `kulak.ts` | 34 | `ear`: computes per-vertex ear wall thickness (`1 - wall/12mm`) for translucency | CPU / Geom |
| `kulak.wgsl` | 53 | `ear`: packed 22×30 ear color tables (4 ages × front/back/side!), helix vein/gutter modulation (`kulakGecen`), ridge creases (`KULP`) | Skin / Actor |
| `ltc.ts` | 59 | `ltc`: runtime/offline Nelder-Mead fitter for Heitz 2016 LTC (`na=8, nt=16, α ∈ [0.05, 0.7]`, error `|f-g|³/p`) + GGX directional albedo `[alb, S5]` | CPU / Light |
| `ltc_tablo.ts` | 2 | `ltc_table`: precomputed base64 binary of the 16×16 LTC matrix & DFG albedo table | Data / Light |
| `metin.ts` | 30 | `text`: worker-offloadable shader preprocessor (age specialization + dead-code sweep) | Compiler |
| `odak.wgsl` | 31 | `focus`: golden-angle / gapless-grid DoF with foreground-over-background bleeding + `ONDE` droplet bokeh layer | Screen / DoF |
| `odakkaro.wgsl` | 12 | `focus_tile`: 16×16 tile max CoC reduction & dilation for `odak.wgsl` | Screen / DoF |
| `olu.ts` | 86 | `dead`: AST-less dataflow dead-statement/field eliminator for WGSL (`deri()` pruning for UV passes) | Compiler |
| `onbellek.ts` | 34 | `cache`: IndexedDB cache for baked CPU/GPU assets keyed by source hash | Infra |
| `once.wgsl` | 5 | `previous`: snapshots previous-frame vertex positions (`vec4f`, 16 B/vert) for motion vectors | Compute / TAA |
| `onkaro.wgsl` | 5 | `fg_tile`: 32×32 tile max foreground CoC (for flying water droplets) | Screen / DoF |
| `onplan.wgsl` | 7 | `foreground`: ¼-res foreground premultiplied droplet gather for DoF | Screen / DoF |
| `parcala.ts` | 99 | `split`: splits the monolithic `deriFs` shader into 4 smaller sequential passes to cut browser compile time (`50s → ~15s`) | Compiler |
| `parcali.ts` | 23 | `split_runner`: GPU runner wrapper for `parcala.ts` multi-pass skin shading | Infra |
| `parla.wgsl` | 10 | `bloom`: 5-level Jimenez 2014 13-tap downsample + 3×3 tent upsample (`0.75 * up + 0.25 * cur`) | Screen / Post |
| `renk.ts` | 64 | `color`: 31-band (400–700 nm) 2-layer Kubelka-Munk skin optics (HbO₂/Hb/melanin), `64×64×4` LUT, blackbody `isikRengi`, CIEDE2000, `TEN` table | CPU / Color |
| `sekme.wgsl` | 11 | `bounce`: UV-space 16-slot ray reservoir (`YUVA = 16`), 1 cosine-weighted ray/texel/frame traced against proxy BVH | UV / GI |
| `serp.wgsl` | 8 | `scatter`: unpacks half-width checkerboard close-up buffer (`S.dama`) marking unshaded pixels with `alpha = -8` | Screen / Shade |
| `sigdir.wgsl` | 13 | `refit`: GPU BVH refit per animation frame (leaves then bottom-up internal nodes) | Compute / RT |
| `studyo.ts` | 56 | `studio`: `HEYKEL` 3-box lighting rig calibrated against target portraits + 85 mm f/5 camera + reverse-Z projection | CPU / Scene |
| `taa.wgsl` | 20 | `taa`: YCoCg variance clipping (`γ=1.5`, slow `2.5`, silhouette `8.0`), blend `0.2`/`0.035`/`0.022`, `1/(1+Y)` luma weight, CoC alpha | Screen / TAA |
| `temel.wgsl` | 61 | `base`: `Sahne` uniform, analytic LTC quad integral (`dortgen`, `kareler`), `deriRenk`, `sacilmaD`, `ggx`, `fonu`, `oda` (`ODA=6.3`), `daireZ`, `pcg`/`karma` | Shared |
| `ten.wgsl` | 14 | `skin_tint`: `tenRengi` (beard cool tint), `alanKat` (strain area), `kilTau`/`kilKok`/`kilIsik`/`kilOrtam`, `kanli` (hemoglobin blood flush) | Shared / Skin |
| `topla.wgsl` | 9 | `gather`: averages `YUVA=16` bounce hits from `cikan` exitance map + `PI*oda(N)` escapes, stores openness `acik` in alpha | UV / GI |
| `ucgen.wgsl` | 15 | `triangle`: visibility buffer pass (`r32uint` triangle ID+1, reverse-Z `depth32float`), culls covered coarse eyelid tris | Screen / Vis |
| `uvgecis.wgsl` | 14 | `uv_pass`: shared seam-aware UV texel lookup (`asilUv`, `yuzeyde`), `beklesin` 4-frame stagger for offscreen/backfacing texels, `sonlu4` NaN filter | UV / Shared |
| `uvtek.wgsl` | 15 | `uv_single`: merged `isinim` + `cikis` compute shader controlled by `uvIs.x` | UV / SSS |
| `yama.wgsl` | 58 | `patch`: high-density eyelid patch subdivision & live mm coordinates (`kpYer`) | Compute / Eye |
| `yamauv.ts` | 8 | `patch_uv`: transfers coarse triangle UVs to dense eyelid patch vertices | CPU / Eye |
| `yay.wgsl` | 7 | `blur`: separable 7-tap Gaussian blur (`w = [0.39894, 0.24197, 0.05399, 0.00443]`) scaled by local surface metric `SIGMA * 1e-3 / |∂P/∂u|` | UV / SSS |
| `yerel.wgsl` | 7 | `local`: 1-actor shadow tweaks (`kulakPay` 0.75× far ear; `biyikKay` shifts upper-lip shadow lookup `-6 mm Y, +5 mm Z`) | Shared / Actor |
| `yerles.wgsl` | 22 | `place`: applies rest/physics vertex pos + eyelid morph + edema dent + rigid head rotation + torso extension | Compute / Geom |
| `yuzey.wgsl` | 197 | `surface`: **THE heart of `Nobody`'s anti-wax shading** — dual-normal dual-lobe GGX, 7-band Burley combine, LTC eval, oil/water film, ear/nostril/sub-nose bounce, vellus rim, age hacks | Screen / Shade |

### 1.2 Exact Rendering Pipeline (`cizici.ts` Pass DAG)

```mermaid
flowchart TD
    subgraph GEOM["Geometry & BVH (on dirty pose/morph)"]
        Y["yerles.wgsl: pose + lid morph + rigid rot"] --> K["kose.wgsl: smooth N, ∂P/∂u, ∂P/∂v"]
        K --> YM["yama.wgsl: dense eyelid patch"]
        YM --> H["harita.wgsl: UV G-buffer (konumH rgba32f, normalH rgba16f)"]
        YM --> BVH["sigdir.wgsl: GPU BVH refit (proxy mesh)"]
        H --> KP["kopru.wgsl: coarse-shadow bridge offset (kopruH)"]
    end

    subgraph SHADOW["Light Atlas (every frame)"]
        G["gorunum.wgsl: 32 shadow views → atlas depth16unorm (4K×5K)"]
    end

    subgraph UV["UV-Space Lighting, GI & SSS (ping-pong arrays)"]
        G --> GO["gorus.wgsl: V[0..2] + water NEM + G translucency (uvA array)"]
        BVH --> SK["sekme.wgsl: 1 ray/texel/fr → carpma[YUVA=16]"]
        SK --> TP["topla.wgsl: E0/E1 rgba16f (bounce + openness alpha)"]
        GO --> IS["isinim.wgsl: √(A·kilKok)·E → isinimH"]
        TP --> IS
        IS --> PY["yay.wgsl ×8: σ = 0.5, 1, 2, 4 mm Gaussian pyramid (yay05, yay1, yay2, yay4)"]
        PY --> CK["cikis.wgsl: √A·yay1 + π·G → cikan (feeds next frame sekme)"]
    end

    subgraph SCREEN["Screen-Space Shading & Post"]
        YM --> UC["ucgen.wgsl: Vis-Buffer (ucgenH r32uint + derinlikH depth32f rev-Z)"]
        UC --> DR["cizim.wgsl + yuzey.wgsl: deriFs → ham (rgba16f) + hareketH (rg16f)"]
        GO --> DR
        PY --> DR
        TP --> DR
        DR --> SP["serp.wgsl (if close-up S.dama checker)"]
        SP --> EY["gozFs / opaque Ek (eyes)"]
        EY --> TAA["taa.wgsl: YCoCg var-clip + CoC alpha → gecT"]
        TAA --> OV["ust Ek (hair strands, water/sweat droplets, glass)"]
        OV --> KT["kiltaa.wgsl: hair/water TAA + kenarKil silhouette resolve"]
        KT --> DF["odakkaro + onplan + odak.wgsl: DoF → net"]
        DF --> BL["parla.wgsl ×10: 5-level Jimenez bloom → ck1"]
        BL --> CM["kamera.wgsl: hybrid tone + unsharp + benek grain → sonuc (rgba8)"]
    end
```

**Target Formats & Key Pipeline Tricks (`cizici.ts` lines 42–188):**
- **HDR color:** `rgba16float`; **Depth:** `depth32float` **reversed-Z** (`near = 1, far = 0`, `z = 0.05 / dist`); **Motion vectors:** `rg16float`; **Visibility buffer:** `r32uint` (`tri_id + 1`, `0` = backdrop) so shading runs **exactly once per pixel** (no quad overshading on 3–6 px triangles!).
- **Shadow atlas:** `depth16unorm`, size `4*karo × 5*karo` (`4096×5120` at `karo=1024`). Views `0–15` (key light `4×4`) at `1024²`; views `16–31` (fill `4×2` + rim `2×4`) at `512²`. Light sample points jitter across rows using Kensler 2013 offsets `(hal(i,2) + y/ny) % 1` to avoid synchronized shadow boiling.
- **UV-space ping-pong array (`uvT`):** 5-layer `rgba16float` `2d-array` holding `[V0, G0, yay05, V1, G1]`, plus 3-layer half-res array `[yay1, yay2, yay4]`. Seam-bleeding is fixed via precomputed `rg32float` `pay{N}` (`dikis.ts`).
- **Close-up checkerboard (`S.dama`):** When `mm/px < 0.12`, renders half-width alternating pixels into `yariH`/`yariHar`; `serp.wgsl` scatters them and marks holes with `alpha = -8` so `taa.wgsl` skips empty taps in variance stats.
- **Real-time vs. `portre` mode:** In real-time, `gorus` accumulates over 8→40 frames (drops to 5 when skin moves), `sekme` and `isinim/yay` alternate every other frame once `uvAg > 20` (saving ~0.5 ms while keeping shadow atlas live every frame!). When camera/face/light are still for 10 frames (`duranN > 10`), it smoothly cross-fades into a 256-sample unbiased `portre` accumulation (`biriktir.wgsl`, `f32` sum buffer).
- **Hair/eye depth sync:** `kiltaa.wgsl` runs **after** `taa.wgsl` with an **unjittered** `sahneDuz` pass so hair strands stay razor sharp and never double-blur.

---

### 1.3 How `Nobody` Kills the "Wet Plastic / Waxy CG" Look

#### A. Exact LTC Rectangular Area Lights (`ltc.ts`, `temel.wgsl`, `yuzey.wgsl`)
- **Softbox model (`studyo.ts`, `temel.wgsl`):** Every light is a **two-zone rectangular panel** (simulating a real diffuser with hot center):
  - `0.65 ×` full panel (`m ± u ± v`) + `0.35 ×` inner core (`m ± 0.55u ± 0.55v`).
  - Default `HEYKEL` rig (fit via non-negative least squares against 10 portrait photos, `L* RMS 8.1 → 4.7`):
    - **Key (`isik[0]`):** `1.25 × 2.1 m`, `1.3 m` away, azimuth `-44°`, elevation `+43°`, `5600 K`, `4×4` shadow views, ratio `1.0`.
    - **Fill (`isik[1]`):** `3.6 × 2.4 m`, `1.7 m` away, azimuth `+87°`, elevation `+15°`, `5600 K`, `4×2` shadow views, ratio `0.13`.
    - **Rim (`isik[2]`):** `0.3 × 1.4 m` **strip box**, `1.4 m` away, azimuth `+129°`, elevation `+27°`, **`5450 K`** (*comment: at 5600 K highlights looked bluish and skin purplish; at 5200 K too yellow*), `2×4` shadow views, ratio `0.14`, with a **black flag (`siper = 0.052 m`)** blocking forward spill onto the nose/cheek!
- **LTC lookup table (`ltc.ts`):** `16×16` `rgba16float` texture (`ltcT`), rows `0–7` store normalized inverse matrix `[m11, m13, m31, m33] / m22`, rows `8–15` store GGX directional albedo `[alb, S5]` where `F_int = F0 * alb + (1 - F0) * S5`. Parameterization: `u = √(1 - N·V)`, `v = log(α / 0.05) / log(14.0)` for `α ∈ [0.05, 0.7]`. Fitted by Nelder-Mead minimizing `∫ |f - g|³ / (p_f + p_g)`.
- **Loop-free horizon clipping (`temel.wgsl` `dortgen`):** Clips the quad against `z = 0` without arrays (finding entry/exit vertices `gir`/`cik` across the 4 edges) and applies Heitz 2016 rational fit `kenarK(x)` for edge vector irradiance.
- **Crucial grazing rim override (`yuzey.wgsl` line 154):** For `l == 2u` (rim light), `Nobody` **disables LTC** and uses a **fixed `2×5` point quadrature** because *"LTC is 40–60% short in the grazing lobe tail (measured against portraits)"*.
- **Grazing oil gating (`siyirma`, `yuzey.wgsl` line 195):**
  ```wgsl
  fn siyirma(V: vec3f, P: vec3f, m: vec3f) -> f32 {
      return 1.0 - smoothstep(0.38, 0.62, 0.5 + 0.5 * dot(normalize(m - P), V));
  }
  ```
  Oiliness/wetness (`islat`: narrows `α`, raises `pay → 0.95`, boosts `F0`) **only turns on at grazing phase angles** (half-angle `> 52°`). Head-on (`< 38°`), the same skin stays dry and matte!

#### B. Separate-Normal Dual-Lobe GGX + Highlight Desaturation (`yuzey.wgsl`)
Read this comment verbatim from `yuzey.wgsl` lines 25–30 — it is pure gold:
> *"PARLAMA ÖRTÜSÜ (specular veil, outside 58, dry skin). When the broad lobe saw fine relief amplified by `PEGIM` (1.6) just like the narrow lobe, the sheen on the temple shattered and gaps between patches stayed pink (blind test: **'wet plastic'**). Now the broad lobe has its own normal: pores fade out, large form and deep wrinkles stay; pore breakup comes from the narrow lobe."*

Exact formulation (`yuzey.wgsl` lines 107–128, 178):
- **Base lobes (`lobu`):**
  - `a = 0.92 * sqrt(d.puruz.x * d.puruz.y)`
  - `y = S.yag * smoothstep(0.1, 0.9, d.yag)` (where `S.yag = 0.5` default)
  - `α_narrow = a * (0.92 - 0.27 * y)`
  - `α_broad = min(a + 0.16, 0.7)`
  - `pay = mix(mix(0.34 + 0.3 * d.yag, 0.8, y), 0.95, d.film)` (*comment: when narrow share was 0.15–0.4, glare looked waxy in blind test!*)
  - `F0 = 0.028 * (0.8 + 0.4 * d.yag) * d.parlak`
- **Two distinct normals (`nf = n0 - N`):**
  - **Narrow lobe normal `nP`:** amplifies fine relief by **`PEGIM = 1.6`** (`FILMK = 1.15` when oiled), smoothly falling back to `1.0` on deep wrinkles (`smoothstep(0.08, 0.24, length(nf))`) *"so deep wrinkles don't burn white lines on their walls"*.
  - **Broad lobe normal `nG`:** attenuates fine relief by `GNOR = [1.6, 0.3, 1.6, 0.0]` (ages `[8, 24, 58, 90]`), drops ridge slopes by `GSIR = [0.0, 0.6, 0.0, 0.6]`, adds extra roughness `GPUR = [0.0, 0.08, 0.0, 0.0]`, uses separate lobe weights `DAGR = [1.0, 0.8, 1.0, 0.3]` / `GAGR = [1.0, 1.6, 1.0, 2.7]`, and ignores `GOYU = [0.0, 0.4, 0.0, 0.8]` of wrinkle cavity occlusion so broad sheen bridges tiny pores.
- **Specular veil desaturation (`GREN` / `GRENK`, line 178):**
  Where broad specular dominates diffuse (`r = Y(parG*oyuk) / (Y(parG*oyuk) + Y(dagi) + 1e-5)`), `o.dagi` mixes toward **`y * vec3f(1.07, 0.985, 0.92)`** weighted by `GREN * smoothstep(0.15, 0.65, r)`. That replicates real stratum corneum scattering sitting on top of hemoglobin/melanin.
- **Torso / below-collarbone drying (`govdeLobu`):** Below `y = -0.125 m`, `α += 0.1` (clamped `0.75`) and `F0 *= 0.55` (*"shoulder highlight was +18 L* above median vs. +8 L* in photo"*).
- **Diffuse Fresnel energy conservation:**
  `alb = pay * (F0*b1.x + (1-F0)*b1.y) + (1-pay) * (F0*b2.x + (1-F0)*b2.y)` multiplies diffuse by **`(1.0 - alb)`**.
- **Diffuse grazing film attenuation (`FILMD = 0.3`):** At grazing angles under heavy oil film, diffuse reduces by `1 - 0.3 * si * smoothstep(0.5, 0.95, d.islak.y)`.

#### C. Subpixel Normal-Variance → Roughness (Tokuyoshi & Kaplanyan 2019)
- In `cizim.wgsl` line 60, mesh normal derivatives `(dn, dm)` from analytic barycentric differentials convert straight into isotropic slope variance:
  ```wgsl
  let k = min(0.18, 0.5 * (dot(dn, dn) + dot(dm, dm)));
  lop.a = sqrt(lop.a * lop.a + k);
  ```
- In `yuzey.wgsl` line 105, unresolved ear 3D noise octaves fold directly into `lop.a²`:
  `+ kk² * (0.25*(1-w1) + 0.16*(1-w2) + 0.08*(1-w3))`
- In `yuzey.wgsl` line 89, unresolved sweat/water film bumps fold into `filmZ = yo² * 0.12 * yu.z`.
- In `fenerderi.wgsl` line 18, small flashlight glints fold both light angular width `(FENER_R / (2u))²` AND unresolved fine-to-coarse normal delta `min(1.6 * |nf - (n2-N)|², 0.14)`.

#### D. Hair-to-Skin Shadow & Strain-Diluted Albedo (`ten.wgsl`)
- Packs `kilT` (layer optical depth `τ̄/1.5`, forward albedo `g`) and `kilK` (root darkening & beard shadow multiplier) into `kilH` array via `birles.wgsl`.
- **Directional hair transmittance (`kilIsik`):** `e = exp(-1.5 * τ / max(N·L, 0.15)); return e + (1 - e) * g;` (specular gets `sqrt(ki)`!).
- **Hemispheric hair ambient (`kilOrtam`):** `k = exp(-1.55 * 0.785 * 1.5 * τ); return k + (1 - k) * g;`.
- **Strain-area dilution (`alanKat`):** When cheek skin stretches under expression, hair count is conserved so `τ` divides by `clamp(alanKat, 1, 4)` and `kilKok` raises to `1 / clamp(alanKat, 1, 4)`. Same in `kanli()`: blood (`kan`) keeps a 50%–92% deep-vessel floor so stretched/pressed skin doesn't turn yellow-olive wax!

#### E. Nostril, Sub-Nose Bounce, Cavity Occlusion & Ear Translucency
- **Nostril analytical depth (`delikYolu`, `delikSon`):** Polar 16-sample contour radial map fades light exponentially into the curving nasal passage: `mix(0.035, 1.0, exp(-t * sqrt(t)))` (`DELIKB ≈ 2.6 mm`), preventing either stark black holes or glowing red slits.
- **Sub-nose / lip bounce (`burunAlti`):** Warm bounce `vec3f(1.15, 0.95, 0.82)` under the nose base so nostril shadow and philtrum don't fuse into a pitch-black wedge (`L* 0.3–1.2 → target 2–4`).
- **Deep-red subsurface cavity glow (`golge.wgsl`):**
  - **Ear pinna (`kulakKizil`):** `vec3f(0.22, 0.085, 0.060) * exp(-vec3f(0.32, 0.95, 1.05) * max(s, 1.5)) * smoothstep(7, 5, s)` (red decays in 3 mm, G/B in 1 mm).
  - **Nasal wing (`gecirgen`):** `vec3f(0.47, 0.74, 0.40) * exp(-vec3f(0.89, 2.27, 3.0) * max(s, 1.0)) * smoothstep(9, 7, s)`.
  - **Concha / ear interior (`kulakIci`):** `vec3f(0.055, 0.013, 0.009) * exp(-0.10 * s) * smoothstep(2, 5, s)` (*lifts concha from `L* 5` to `L* 16, a* 18`*).
  - **Nostril/mouth interior (`derinKizil`):** `vec3f(0.072, 0.0149, 0.0086) * exp(-0.045 * s) * smoothstep(4, 10, s)`.
  - **Lip parting (`dudakKizil`):** `vec3f(0.085, 0.017, 0.015) * exp(-0.96 * (1 - exp(-s/8))) * smoothstep(0.3, 2, s) * smoothstep(40, 15, s)` (*prevents black lip seam: `L* 4–12, a* 11–24`*).
- **Ear anti-wax grain (`yuzey.wgsl` lines 101–105, `kulak.wgsl`):** Ears looked like beeswax in all 4 ages until adding **3-octave isotropic 3D value-noise grain (`tane3`)** in head space (`1.9×1.3×1.9`, `2.9×1.9×2.9`, `6.1` cycles/mm) with `KTANE = 0.42`, matte variance `KMAT = 0.026`, `KTEN = 0.55`, `KAYNA = 1.6`, and soft-clamping ear glow `G / (1 + 12 * G.r)` so thin helix rims don't blow out like neon.

#### F. Multi-Bounce Ambient (`sekme.wgsl`, `topla.wgsl`, `temel.wgsl`)
- `sekme.wgsl`: `512×512` UV map, **`YUVA = 16` hit-UV slots** per texel. Each frame traces **1 cosine-weighted ray** per texel (shuffled 4×4 stratified grid so full hemisphere fills even before frame 16) against the GPU-refitted proxy BVH (`disari`, max dist `0.4 m`).
- `topla.wgsl`: Reads exitant radiance from `cikan` (`√A · yay1 + π · G` — *note: SSS-blurred AND transmitted light both bounce!*). Misses return `PI * oda(N)` where `oda(d) = 6.3 * S.fon * mix(warm_wall, cool_backdrop, smoothstep(0, -1, d.z))`. Stores sky/room openness fraction `acik` in alpha for crevice attenuation.

#### G. 7-Band Burley UV + Pixel SSS (`temel.wgsl`, `yuzey.wgsl`, `yay.wgsl`)
- **Burley diffusion length (`temel.wgsl` line 44):**
  ```wgsl
  fn sacilmaD(kan: f32) -> vec3f {
      let k = clamp(kan, 0.004, 0.15) / 0.02;
      return vec3f(0.36, 0.128, 0.096) * pow(vec3f(k), vec3f(-0.13, -0.37, -0.27));
  }
  ```
  Notice `d_R = 0.36 mm`, `d_G = 0.128 mm`, `d_B = 0.096 mm` at 2% blood!
- **7-band Gaussian approximation (`WD = [0.07, 0.10, 0.14, 0.20, 0.28, 0.36, 0.44] mm`):**
  - Bands 0–2 (`σ = 0, 0.12, 0.25 mm`) evaluated **per-pixel analytically** using three differently-filtered normals: `n0` (full micro), `n2` (0.45 mm pre-filtered wide relief), and `nb = mix(n0, n2, 0.6) / |mix(n0, n2, 0.6)|`. Notice **no Lambert wrap** — only filtered normals!
  - Bands 3–6 (`σ = 0.5, 1, 2, 4 mm`) evaluated in **UV space** via separable 7-tap Gaussian pyramid (`yay.wgsl`, texel step `SIGMA * 1e-3 / |∂P/∂u|`, `y05` at 1024², `y1`/`y2`/`y4` at 512²/256²→512²), sampled with **Sigg & Hadwiger 4-tap bicubic B-spline** (`bikubik`) for `yay05` and bilinear for `1/2/4 mm`.
  - **Symmetric `√A` split:** `isinim.wgsl` multiplies irradiance by `√(A · kilKok)` before blurring; `yuzey.wgsl` multiplies by `√(A · kilKok)` again on exit (`kA * (ince + ...) + genis`). This keeps thin pigmented edges (freckles, beard roots, pores) sharp while bleeding subsurface color physically.

#### H. Vellus Hair / Peach Fuzz (`yuzey.wgsl` lines 162, 185–193)
- Henyey-Greenstein `g = 0.4`, albedo `0.9` (`tuyFaz`), grazing path length bounded by curvature `v = √(nv² + 0.03)` (`tuyIsik`) so silhouettes don't become hard white outlines!
- Broken up by anisotropic clump texture `tuyDokusu` (`0.5×1.5 mm` hairs + `3 mm` clumps), suppressed `75%` on oily zones (`d.yag`) and `80%` on wet skin (`su`), and disabled when geometry hair covers the pixel (`TEL=1`).

#### I. Color Science, Exposure, Tone Mapping, Post & Lens
- **Spectral skin LUT (`renk.ts`):** 31-band (400–700 nm, 10 nm step) 2-layer **Kubelka-Munk** model (epidermis `0.06 mm` melanin `6.6e10 λ^-3.33` + dermis HbO₂/Hb from omlc.org + baseline `7.84e7 λ^-3.255` + internal reflection `(0.47 R)/(1 - 0.53 R)` for `IOR=1.4`) → D65 + CIE 1931 → `64×64×4` `rgba16float` 3D texture (`log mel [0.5%–15%]`, `log kan [0.1%–15%]`, `oks [0.3–0.95]`).
- **Regional `TEN` table (`renk.ts` lines 57–64):** Key roughness values (stored as **direct `α`**, NOT perceptual `r`):
  - Forehead (`alin`): `α_narrow = 0.22`, `α_broad = 0.42`, `pay = 0.35`, `F0_mul = 1.15`
  - Nose tip (`burunucu`): `α_narrow = 0.20`, `α_broad = 0.40`, `pay = 0.40`, `F0_mul = 1.20`
  - Cheek (`yanak`): `α_narrow = 0.32`, `α_broad = 0.52`, `pay = 0.20`, `F0_mul = 0.90`
  - Chin (`cene`): `α_narrow = 0.28`, `α_broad = 0.48`, `pay = 0.25`, `F0_mul = 0.95`
  - Neck (`boyun`): `α_narrow = 0.34`, `α_broad = 0.54`, `pay = 0.15`, `F0_mul = 0.80`
  - Ear (`kulak`): `α_narrow = 0.32`, `α_broad = 0.52`, `pay = 0.20`, `F0_mul = 0.90`
  - Lip (`dudak`): `α_narrow = 0.24`, `α_broad = 0.50`, `pay = 0.30`, `F0_mul = 1.10`
- **Exposure:** `pozlama = 1.85` (applied before tone map).
- **Camera tone curve (`kamera.wgsl` lines 3–6):**
  ```wgsl
  // 1) Hybrid 1.35 power around 0.18 mid-gray: 50% per-channel + 50% luminance
  let u = 0.18 * pow(vec4f(c, Y) / 0.18, vec4f(1.35));
  var k = 0.5 * u.rgb + 0.5 * c * u.a / Y;
  // 2) Saturation ×1.1 (matched across 4,100 portrait pts within ≤2 ΔL*a*b*)
  k = max(mix(vec3f(y), k, 1.1), vec3f(0.0));
  // 3) Shadow toe y/(y+0.006) (drops floor from 34/255 → 10–20/255)
  // 4) Hybrid shoulder (0.45 knee): 35% per-channel + 65% luminance (prevents yellow skin shift!)
  fn omuz(x: f32) -> f32 {
      let t = (x - 0.45) / 0.55;
      return select(0.45 + 0.55 * t * (1.0 + t / 41.6) / (1.0 + t), x, x <= 0.45);
  }
  return ayak(y) * (0.35 * vec3f(omuz(k.x), omuz(k.y), omuz(k.z)) + 0.65 * k * omuz(y) / y);
  ```
- **Bloom/veiling flare (`parla.wgsl`, `kamera.wgsl`):** 5-level Jimenez 2014 13-tap downsample + 3×3 tent upsample with wide-heavy weights (`0.75 * up + 0.25 * current`), mixed at **`2.8%`** (`0.028`) *before* tone mapping.
- **Zero chromatic aberration** (removed after finding 0.00–0.03 px in real photos vs. 0.3 px red fringes in CG).
- **Luminance-only unsharp mask:** `σ = 0.9 px` in `√Y` space, mapped through `parlak()` (`keskin = 0.6`, plus `0.12–0.34` motion/TAA compensation in real-time, clamped at `-0.015` near backdrop edges).
- **Receiver sensor grain (`benek`):** `1.1 px` correlated luma grain (`(0.8 - 0.25 * c.g) / 255`) + `2.0 px` chroma grain (`0.45 / 255` with `-0.3*(r.y+r.z)` green anti-correlation) + `0.5/255` TPDF dither.
- **Lens & DoF (`studyo.ts`, `odak.wgsl`):** 85 mm, `f/5` (`diyafram = 85 / 5 / 2000 = 8.5 mm`), focus `1.5 - 0.055 = 1.445 m` (near eye). `odak.wgsl` switches from 12–36 tap golden-angle disk (wide shot) to gapless rotated grid (close-up `< 30 cm`) so individual hairs never split into ghost lines!

---

## 2. Complete Inventory & Breakdown of `src/hucre/` (All 9 Files, 545 LOC)

> `hucre` = cell; `kubbe` = dome; `yaskabart` = age relief; `cizgiag` = line network; `yuzey` = surface.

| File | LOC | Role |
|---|---:|---|
| `cizgi24.ts` | 2 | Packed base64 measured wrinkle/line vectors for age 24 (1-actor data) |
| `cizgi90.ts` | 2 | Packed base64 measured wrinkle/line vectors for age 90 (1-actor data) |
| `cizgiag.ts` | 47 | Decodes measured line polylines into 8-float segments, Catmull-Rom smooths sharp turns, builds `512²` spatial grid + `256²` mask + merges 90yo displacement field |
| `kubbe.ts` | 34 | Builds `256×256×8 u32` lookup table: 3D rest position `X` (mm) + per-region dome height, child retention, stretch, mottle, ring, pore rate, crest-spec, old-relief suppression, `BURUS`, `YASGOZ` |
| `kubbe.wgsl` | 271 | Real-time 3D smooth-Voronoi epidermal domes (`kbHucre`), pores, `kbBurus` 2D wrinkle pillows, `kbTane` 90yo Gaussian bumps, `kbPutur`/`kbKrep`/`kbKasAlti` eyelid micro-relief, `kbInce` close-up grain, `kbPortre` mid-freq fallback, `kbCil` freckles, `cgBak`/`cgYakin` analytical measured V-grooves |
| `yaskabart.ts` | 31 | Startup GPU bake runner for `yaskabart.wgsl` (8×8 tiled scissor passes into `r16float` height + `rgba8unorm` color arrays) |
| `yaskabart.wgsl` | 116 | One-time bake pass fixing 1–6 mm age-sculpt defects: attenuates "wormy" mid-band atoms, adds 0.52/1.05 mm pores, 90yo inward crack network (`hcAg`, `hcYonlu3`), neck waves (`hcDalga`), mouth/chin wrinkles (`hcAgiz`, `hcCene`), forehead spots (`hcLeke`), softens noisy red channel (`σ = 0.55 mm`) |
| `yuzey824.ts` | 26 | Rasterizes 8yo & 24yo 3D mesh deltas vs. 58yo (`200×216` UV window, 10-bit packed `0.05 mm` precision) so micro-cells don't stretch on younger faces |
| `yuzey90.ts` | 16 | Precomputed `128×128` 90yo 3D delta table vs. 58yo (10-bit packed `0.05 mm` precision) |

### 2.1 How the Micro-Cell Engine Actually Works Across All 9 Files

1. **Why 3D Surface Coordinates (`kbYer`, `yuzey824.ts`, `yuzey90.ts`) — NOT UV:**
   UV stretches `3–6×` around the nose wing, mouth corner, and neck. Evaluating Voronoi cells in UV produces stretched "fur/brush-stroke" artifacts. `kubbe.ts` stores `256²` rest-space 3D mm coordinates (`X`), and `kubbe.wgsl` computes `Ju, Jv` analytically across the 2×2 bilinear stencil. For ages 8, 24, and 90, `yuzey824.ts`/`yuzey90.ts` add the age-specific 3D delta so the metric `M` stays isometric across age morphs without sliding lattice phase!
2. **Smooth-Union 3D Voronoi Domes (`kbHucre`, `kubbe.wgsl` lines 16–22):**
   - Lattice pitch: fixed **`KBB = 0.54 mm`** (never divided by varying regional scale, which would slide cells!).
   - Tension anisotropy along furrow axis `e` with aspect `uz`: volume-preserving `kd = cbrt(uz)`, `ku = kd / uz`.
   - Domain-warped `X` with 3 nested sines (`0.40 mm` low-freq size jitter `0.4–0.75 mm`, `0.10 mm`, `0.03 mm`) so cells don't look tiled.
   - **Soft-min (log-sum-exp) domes** instead of crisp Voronoi edges (*"crisp Voronoi left closed dark lines and read like reptile skin"*):
     $$h = 1 + \frac{2.2}{K} \ln \sum_{n=0}^{26} \exp\big(-K (d_n^2 - 0.55\, z_n)\big), \quad K = 5.5$$
   - Analytic 3D gradient `g = 4.4 / s * (kd*a + (ku-kd)*(a·e)*e)` where `a = Σ w_n q_n / Σ w_n`.
   - **Per-cell membrane value `z`** modulates specular (`0.4 + 1.2 * H.z`), and dome height concentrates specular on crests: `(0.5 + 0.6 * max(b,0)^1.5) * (1 - 0.8 * gz) * 1.25`.
   - **Single-pass embedded pores** reuse the *nearest* Voronoi seed distance `H.m` (no second 27-cell loop — saved `4.8 ms` close-up!):
     - Body radius `KBG0 = 0.075 mm` (nose: `0.045–0.215 mm` cubic-skewed), filtered against pixel footprint `rs = √(ro² + 0.12 * fp²)`, depth `KBGD = 0.2 * ro` (nose `0.5 * ro`), with a **raised Gaussian rim** on the nose (`KBZK.x = 0.40`).
     - Pore cavities darken `melanin`/`kan` and cut `oyuk` (AO) and specular (`1 - 0.8 * gz`).
3. **Multi-Scale LOD Continuity (Why It Never Looks Smooth-Waxy OR Aliased):**
   - **Ultra-close (`fp < 0.085 mm/px`):** Adds fine 3D isotropic grain `kbGur(X / 0.16)` (`KBTI = 0.0115 mm`) *"so the tops of domes don't look like glass"*.
   - **Close (`0.04–0.21 mm/px`):** `kbHucre` fades in via `smoothstep(1.2, 3.2, log2(0.54 / fp))` — max `8%` change per scroll notch.
   - **Age-specific close-up layers:**
     - `kbBurus` (ages 8, 24): cheap **4-neighbor 2D** windowed pillow-cells (`KBUA = 0.42..0.62 mm`, `KBUK = 7.0`) blended across 15°-quantized tangent axes so direction varies without sliding.
     - `kbTane` (age 90): replaces Voronoi domes (which looked too cellular on elderly skin) with **random 3D Gaussian bumps (`KTA = 0.86 mm`, `σ = 0.312 * pitch`) + offset pores**.
     - `kbPutur` / `kbKrep` (eyelids): evaluated in live eyelid mm coordinates (`kpYer`), avoiding stretching during blinks.
     - `kbInce` (ages 8, 24, 90): 0.42 mm bumps + 0.36 mm sparse shiny micro-grain + nose wing pores (`INGZ = 0.75 mm`).
   - **Portrait distance (`fp > 0.21 mm/px`):** `kbPortre` preserves mid-scale cell-cluster energy via 3-octave 3D noise (`0.46, 1.05, 2.3 mm`) driving height, mottle, and **specular breakup (`PDPAR`)**, while `kbYasPar` modulates specular by local height minus mip-2.2 neighborhood (`exp(clamp(k * (h - h_blur)))`) so pores break up glare even when unresolved!
   - **Very close drying (`kbYasKuru`):** When `fp < 0.13 mm/px`, increases roughness (`+0.25..0.30`) and cuts broad glare (`-0.10..0.30`) & oil (`-0.55`) *"so close-up valleys don't turn into broad wet patches"*.
4. **Analytical Wrinkle V-Grooves (`cizgiag.ts` + `cgBak` + `yaskabart.wgsl`):**
   - `yaskabart.wgsl` bakes a wide Gaussian-smoothed version (`CGG = 0.20 mm`) into the albedo/height textures once at startup (filtering out `σ = 2.0 mm` mid-band "wormy" artifacts and smoothing noisy red blood channel with `σ = 0.55 mm`).
   - At runtime, `cgYakin` adds the **delta `(sharp - baked_wide)`** — sharp asymmetric V-grooves with a **sagged fleshy roll on the upper/outer side (`CGAS`)**, soft bright shoulder (`CGOS = 0.10`, `CGOM = 1.8`), and suppressed specular in the trough (`CGPAR = 0.95`).

---

## 3. Summary of `src/su/` (6 Files, 1,214 LOC) — Anti-Vaseline Wetness & Sweat

| File | LOC | Role |
|---|---:|---|
| `bardak.ts` | 74 | Thick-bottomed glass cylinder geometry, quaternion slerp, splash/pour trajectories |
| `cozucu.wgsl` | 251 | PBF/SPH flying-water particle solver (`tahmin`, `basinc`, `itis`, `bitir`, `yuzey`, grid sort, 64 neighbors, `izgara` head collision) |
| `deri.wgsl` | 290 | UV-space `1024²` integer thin film (`FB = 1e5` = `10⁻⁵ mm³`) + 32k surface droplets: retention (`siga`, `kalan`), Nusselt gravity flow (`akis`), droplet nucleation (`dogum`), Furmidge contact-angle pinning (`hareket`), crease pooling & teardrop gravity profiles (`kayitD`), hair wetting voxel box (`islakSer`/`islakYaz`) |
| `cizim.wgsl` | 334 | Renders flying water (Yu & Turk 2013 ellipsoids + narrow-range depth smoothing + `iz` analytical motion-blurred lens streaks), thick glass ray-tracing (`bardak`), and surface droplets/rivulets (`duz`: analytical ray-marched pendant tears, sessile height-field drops, crease pools, rivulet cylinders with backlit caustic crescents) |
| `su.ts` | 263 | Lazy 3-tier memory orchestrator (`kapali` 0 MB → `deri` ≤30 MB → `tam` ≤115 MB), tile-sparse active dispatch (`karoSec`), auto-sleep |
| `yel.ts` | 2 | Hair-dryer airflow coupling hook for `islakYaz` |

### Why `Nobody`'s Wet Skin & Sweat Never Look Like Plastic / Vaseline

The comments in `yuzey.wgsl` lines 81–94, 163–171 and `gorus.wgsl` line 16 document *exact* anti-vaseline rules:
1. **Thin film follows fine skin relief (0.3–1.5 mm) and bridges only >2 mm folds:**
   - *"flat film produced a white vaseline plate (`düz film vazelin gibi ak plaka veriyordu`)"* → `filmYuzu()` multiplies the skin's micro-normal offset `(n0 - N)` by **`FILMEG = 1.6`** on water (bridging sharp creases via `smoothstep(0.12, 0.30, |r|)`), using `suN` (without dry temple ridge so it doesn't paint a bright Y-streak!).
2. **Sweat (`terPay = 1`) flattens pores instead of amplifying them, and adds 0.5–1.5 mm bump breakup:**
   - *"amplifying pore slope 2.1× on sweat made the temple look like crinkled foil (`buruşuk folyo`)"* → sweat blends toward smoother `n2` (`0.30–0.42`) and drops `FILMEG` by `0.45–0.65`, while breaking up the specular sheet via **`filmYumru()`** (two octaves of warped value noise at `1.25 mm` and `0.62 mm`, slope `FILMY = 0.42`, unresolved variance folded into `filmZ`).
3. **Subtle darkening, NOT soaked-fabric saturation:**
   - `A = pow(base, 1 + 0.03*su*(1-0.8*terPay)) * (1 - 0.07*su*(1-0.6*terPay) - 0.05*kal)` — only **~7% darkening** for thin water, **~2.8% for sweat**, **+5% for thick pools** (*"skin is not porous fabric"*).
4. **Shadow-side & broad-veil suppression (kills "frosting" & "powder"):**
   - Under key light (`l == 0`), broad weak film reflections are killed: `mix(0.25, 1.35, smoothstep(0.03, 0.14, q.g))` (*"weak wide reflection covered the whole cheek like powder"*).
   - On the shadow side of the nose/temple (`losG`), rim-light grazing film breaks into sparse crisp glints at `0.3–0.5 mm` puddles (`mix(0.06, 1.9, smoothstep(0.58±w, c))`) instead of frosting the whole silhouette.
5. **9 mm dry-to-wet shoreline feather (`gorus.wgsl` line 16):**
   - Samples 12 golden-angle taps over `9 mm` UV radius. Inside the margin, wetness ramps gently over `3–5 mm`; just outside (`NEM = 0.009`), dry specular already starts attenuating (`25–66%`) so the boundary doesn't look like a painted brown sticker.
6. **Physical droplet pooling & optics (`deri.wgsl`, `cizim.wgsl`):**
   - Crease detection via normal curvature Hessian (`kk - or ∈ [80, 230] m⁻¹`) flattens drops in wrinkles into elongated pools.
   - Seated drops use deformed height-field profiles (65° contact angle, flattened crown in pools, wiggly 2/3/5/7-harmonic contact line), ray-marched caustic shadow/bright crescent fit (`odak`), clamped darkening floor (`≥ 0.63–0.80×` under-skin so stacked drops never turn red/black), and sub-2 px fade toward underlying normal so tiny drops never leave black dots in shadow.

---

## 4. Direct Contrast vs. Loft Shaders

### 4.1 Feature-by-Feature Matrix

| Aspect | `Nobody` (`cizici` + `hucre`) | Loft `vertical_9_head` (`portrait.wgsl` + `openpbr.wgsl`) | Loft `tier_pyramid_v1` (`tier3_voronoi_skin.wgsl` + `tier_pyramid_compare.wgsl`) |
|---|---|---|---|
| **Light model** | **3 LTC rectangular softboxes** (`0.65+0.35×0.55²` core) + `2×5` quad rim + black flag | Directional key + rim, **panel width folded into roughness** (`0.029`/`0.023`) | Single **directional point light** (`L_key`); **no specular from fill or rim** |
| **Roughness param & range (cheek)** | Direct **`α`**: narrow `0.32`, broad `0.52` (`r = 0.57, 0.72`) | Perceptual `r`: `0.27–0.91` (`α = r²`, properly squared **once**) | Perceptual `r`: **`sharp = 0.22–0.36` → `r⁴ → α = 0.048–0.130`!!** (2.5–4.5× too sharp!) |
| **Dual-lobe normals** | **Yes:** narrow `N + 1.6*(n0-N)`, broad `Ng + GNOR*(n0-N)` (`0.0–0.3` on 24/90) | Single base normal `normal` + separate `coat_normal` support in `openpbr.wgsl` (unused on skin!) | Broad uses `N_macro`, narrow uses `N_micro`, **zero `PEGIM=1.6`**, **zero `GREN` desat** |
| **Specular energy conservation** | **`(1 - alb)` from LTC DFG table** | **`openpbr_prepare` DFG multiscatter + `coat_pass` + `sheen_pass` + `coat_darkening`** | **Broken static constant:** `1 - 0.028*(0.8+0.4*oil)` (no grazing darkening!) |
| **Diffuse model** | Lambert × `(1 - alb)` | **EON rough diffuse** (`diffuse_roughness = 0.20`, energy-conserving) | Lambert × static `coat` |
| **Subpixel roughness AA** | **Tokuyoshi-Kaplanyan** `k = min(0.18, 0.5*(dn²+dm²))` + ear/film variance | **`openpbr_fold_slope_variance`** (grazing delta + panel width!) | **NONE** (only fixed `0.0036` floor in `a2`) |
| **SSS transport** | **7-band Burley** (`d = [0.36, 0.128, 0.096] mm`): 3 pixel bands (filtered normals) + 4 UV Gaussian bands, `√A` split, **no wrap** | **OpenPBR `op_subsurface_integral`** + 9-tap depth-aware screen Burley (`[0.86, 1.91, 3.74]/w`) | **DOUBLE-BLURRED:** `t3_skin_wrap(nl, 3.50)` (`w=0.412`!) **+** 3-ring screen Burley (`radius=[3.5,1.2,0.45]` → `d_R=0.583 mm`, **1.6× too wide!**) |
| **SSS / Cavity protection** | `uy/oz` tissue, `dikis` UV seam map, ear/nostril/lip deep-red fits, `burunAlti` bounce | Tissue/depth-aware screen blur | `tap.w == center.w` + `HairTau` + `dz` check (good idea!) |
| **Micro-cells & pores** | 3D smooth Voronoi `0.54 mm`, embedded pore, `kbPortre` mid-band + `kbYasPar` spec breakup + `kbTane` (90yo) | Baked 2K `layer.xy` slope map + grazing fade | 3D smooth Voronoi `0.55 mm` + separate `0.22 mm` pore lattice, **ZEROED OUT** at default `crop().w=158` (`0.308 mm/px > 0.225`!) |
| **Multi-bounce GI** | **UV 16-slot ray reservoir** (`sekme`/`topla`, `ODA=6.3`, `acik` openness) | **Per-vertex baked `a.gi.xyz`** | Flat heuristic `FILL_RGB*(0.43+0.57*ndf) + gradient` |
| **Shadows** | 32-view `4K×5K` atlas, `kopruH` bridge offset, Kensler jitter, hair `kilIsik` | **PCSS** (4-tap blocker search + 8-tap rotated disk) + receiver-plane bias | 9-tap fixed PCF (`1.58 px`), no blocker search, no hair-to-skin transmittance (`kilIsik`) |
| **Vellus / Sheen** | HG `g=0.4` + clump texture + grazing curvature cap `√(nv²+0.03)` | **Zeltner LTC sheen** (`sheen_ltc = true`, energy-conserving!) | Ad-hoc `0.024 * ltc * edge` + `0.028 * sqrt(pigment) * rim * edge⁴` |
| **Tone map & post** | Hybrid `1.35` power + `1.1×` sat + toe `0.006` + hybrid shoulder + `2.8%` bloom + luma unsharp + `benek` grain | Custom non-ACES filmic curve (`1.84x+.16)/(1.78x+.86+.18`) + subtle vignette | **ACES fitted shoulder** (`0.86*rgb`), no bloom, no unsharp, no sensor grain |

### 4.2 Every Exact Reason `tier_pyramid_v1` Looked Waxy

1. **Bug #1 — Squared-Twice Roughness (`tier3_voronoi_skin.wgsl:126,141-142`):**
   `sharp = clamp(0.35 + 0.32*(rough_base - 0.46) - 0.11*oil - 0.02*wet, 0.22, 0.36)` plugged into `a2 = r*r*r*r + 0.0036` produces effective GGX `α = 0.048–0.130` (mirror-plastic!). In `Nobody`, cheek `α_narrow = 0.32` (equivalent to `r = 0.566`!), and even oily nose tip is `α_narrow = 0.20` (`r = 0.447`). **Our sharp lobe was 2.5×–4.5× sharper than `Nobody`'s.**
2. **Bug #2 — Double-Blurred SSS + Excessive Red Diffusion (`tier3_voronoi_skin.wgsl:178-186` & `tier_pyramid_compare.wgsl:441-462`):**
   - `radius = vec3f(3.5, 1.2, 0.45) * pow(blood, ...)` encodes `d = radius/6 = (0.583, 0.200, 0.075) mm` — **`1.62×` wider in red and `1.56×` wider in green** than `Nobody`'s `sacilmaD(kan) = (0.36, 0.128, 0.096) mm`.
   - Worse, `t3_shade_skin_nobody` **also** passes `3.50` into `t3_skin_wrap(nl, 3.50)` (`w = 0.412`), smearing direct red key light **24°+ past the terminator**, and **then** `burley()` in `tier_pyramid_compare.wgsl` blurs it *a second time* across `[0.45, 1.20, 3.50] mm`! That is textbook candle wax.
3. **Bug #3 — Directional Point Light with No Area-Light Integration (`tier_pyramid_compare.wgsl:66`):**
   `Nobody`'s `1.25×2.1 m` softbox at `1.3 m` subtends ~`50°×78°`, turning oil highlights into soft, wrapping ribbons. `tier_pyramid_compare.wgsl` evaluates a single point direction with a tiny `0.0036` width floor — creating hard plastic glints on the forehead, nose, and cheek — and omits specular from both fill and rim lights.
4. **Bug #4 — Static Fresnel Attenuation on Diffuse (`tier3_voronoi_skin.wgsl:198`):**
   `let coat = 1.0 - 0.028 * (0.8 + 0.4 * saturate(oil_mask));` ignores view angle and roughness, so diffuse stays full brightness right under bright grazing specular highlights (classic translucent-plastic look). Compare `Nobody`'s `(1.0 - alb)` and `openpbr.wgsl`'s `s.diffuse_scale * s.coat_pass * s.sheen_pass`.
5. **Bug #5 — Micro-Cells Dead at Default Crop & Missing Mid-Scale Specular Breakup (`tier_pyramid_compare.wgsl:255`):**
   `crop().w = 158 mm` → `mm_per_pixel = 158/512 = 0.308 mm/px`, which exceeds `t3_skin_footprint`'s upper threshold (`0.225` / `0.125`), setting **both `aa.x = 0` and `aa.y = 0`**! With no `kbPortre` mid-frequency specular breakup, no `kbYasPar` height-difference sheen modulation, no `PEGIM=1.6` sharp-lobe slope amplification, and no `GREN`/`GRENK` broad-glare desaturation, the default view shows smooth un-broken plastic lobes.
6. **Bug #6 — Missing Subpixel Normal Curvature Roughness Folding & Hair-to-Skin Shadowing:**
   No Tokuyoshi-Kaplanyan `dn²+dm²` folding (unlike `cizim.wgsl` AND `portrait.wgsl`'s `openpbr_fold_slope_variance`), no `kilIsik`/`kilOrtam` hair canopy transmittance, and no `burunAlti` / deep-red cavity bounce.
7. **Bug #7 — ACES Fitted Shoulder & Missing Sensor Finish (`tier_pyramid_compare.wgsl:469-475`):**
   ACES pushes midtone skin highlights orange/plastic and crushes shadow chroma compared to `Nobody`'s hybrid luminance/per-channel `1.35` power + toe + `0.35/0.65` shoulder + `2.8%` bloom + luminance unsharp + `1.1/2 px` sensor grain.
8. **Minor Note — Duplicate Specular Call & Unused `t3_burley_tail` vs. `openpbr.wgsl`:**
   `tier_pyramid_compare.wgsl:264` re-calls `t3_skin_spec_dual_lobe` after `t3_shade_skin_nobody` already computed it (harmless to image since `.a` is dropped, just wasted ALU). Meanwhile, `t3_voronoi_skin_domes` actually has *nicer* stencil boundary windowing (`a = 1 - u²(3-2u)` with analytic `dw`) than `Nobody`'s unwindowed cell drop-off — **keep that!**

### 4.3 Why `vertical_9_head/03_loft_openpbr_aaa_head/portrait.wgsl` Already Looked Better
It avoided **five** of the seven mistakes:
1. Proper roughness squaring (once, inside `openpbr.wgsl`) + clamped `[0.27, 0.91]`.
2. Full energy conservation (`openpbr_prepare`: DFG multiscatter, `diffuse_scale`, `coat_pass`, `sheen_pass`, `coat_darkening`).
3. EON rough diffuse (`0.20`) + Zeltner LTC sheen (`sheen_ltc = true`).
4. `openpbr_fold_slope_variance` used for **both** grazing normal variance and panel angular width (`0.029`, `0.023`).
5. PCSS soft shadows + per-vertex `a.gi.xyz` bounce + non-ACES custom filmic tone curve.

---

## 5. Actionable Recipe for Loft (`stdlib/` + `openpbr.wgsl`)

### 5.1 Strictly Separate Generalizable Math vs. 1-Actor UV Hacks

| Keep & Generalize into `stdlib/` | DO NOT Port (1-Actor / 4-Age UV Hacks) |
|---|---|
| `ltc.ts` / `ltcT` table + `temel.wgsl` loop-free `dortgen` & 2-zone softbox (`0.65 + 0.35×0.55²`) + grazing rim `2×5` fallback | `saten90`, `sakKir` (19 hardcoded temple curves), `alinYer`/`ALA`/`ALB` |
| Dual-normal dual-lobe GGX (`PEGIM = 1.6`, smooth broad `nG` with `GNOR`/`GSIR`, `GREN`/`GRENK` highlight desat, `siyirma` grazing oil gating) | `boyun.ts` / `boyun.wgsl` measured neck grids & `BYL`/`BYH9` patches |
| `renk.ts` 31-band Kubelka-Munk 2-layer skin LUT (`64×64×4`, HbO₂/Hb/melanin) + `sacilmaD(kan) = (0.36, 0.128, 0.096) mm` | `kulak.ts`/`kulak.wgsl` `KULR`/`KUL5`/`KUL8`/`KUL2`/`KUL9`/`KUL6`/`KULS` packed photos & `KULP` lines |
| `cizim.wgsl` Tokuyoshi-Kaplanyan `k = min(0.18, 0.5*(dn²+dm²))` (already matched by `openpbr_fold_slope_variance`!) | `cizgi24.ts` / `cizgi90.ts` traced 1-actor wrinkle polylines |
| `hucre/kubbe.wgsl` 3D soft-min Voronoi domes (keep `tier3`'s smooth stencil window!) + embedded pore + `kbPortre` mid-freq noise + `kbYasPar` + `kbYasKuru` + `kbTane` | `yuzey90.ts` hardcoded 90yo delta table (use live rest-vs-morph diff instead) |
| `sekme.wgsl`/`topla.wgsl` 16-slot UV ray-reservoir GI + `yay.wgsl` separable metric-scaled SSS pyramid (`√A` split, **no diffuse wrap**) | `yerel.wgsl` `biyikKay` (`-6 mm, +5 mm` mustache offset) & `pul` neck patch |
| `ten.wgsl` `kilTau`/`kilKok`/`kilIsik`/`kilOrtam` + `alanKat` strain dilution & deep-vessel blood floor | `terBoyun` `TERSERIT` hardcoded 5 UV sweat trails |
| `su/deri.wgsl` + `yuzey.wgsl` `filmYuzu`/`filmYumru` bump breakup + `gorus.wgsl` 9 mm `NEM` margin + `7%`/`2.8%` wet darkening | `kbUcIsik` / `KBSK` / `KBKI` / `KBKN` hardcoded UV Gaussians |
| `golge.wgsl` general thickness translucency (`kulakKizil`, `gecirgen`, `dudakKizil` parameterized by ray thickness `s`) | `delikR` hardcoded 16-angle nostril UV polygon |
| `kamera.wgsl` hybrid `1.35` curve + toe `0.006` + `0.35/0.65` shoulder + `parla.wgsl` `2.8%` bloom + luma unsharp + `benek` grain | — |

### 5.2 Step-by-Step Integration Blueprint (Minimal Changes to `stdlib/materials/openpbr.wgsl`)

1. **Add LTC Rectangular Area Light Evaluator (`stdlib/lighting/ltc_rect.wgsl`):**
   - Port `ltc.ts` offline-generated `16×16` `rgba16float` LUT + `dortgen` (loop-free quad clip) + `karelerD` (two-zone softbox `0.65 + 0.35×0.55²`) + grazing rim `2×5` quadrature fallback.
   - Replace `portrait.wgsl`'s single-direction `openpbr_eval` + ad-hoc `0.029/0.023` width fold with true LTC area-light integration when in raster preview mode.
2. **Enable Dual-Normal Specular + Veil Desaturation on `OpenPbrParams` (`stdlib/materials/openpbr.wgsl`):**
   - `openpbr.wgsl` **already has `coat_normal` and `op_has_separate_coat(p)`**! Map:
     - **Broad skin-sheath lobe** → `OpenPbr` **base specular** using `N_broad = normalize(N + mix(0.0, 0.3, smooth_skin) * (n_micro - N))` with `roughness = √α_broad` (`0.63–0.73` perceptual, i.e. `α = 0.40–0.54`).
     - **Narrow sebum/oil lobe** → `OpenPbr` **coat lobe** using `coat_normal = normalize(N + mix(1.6, 1.0, wrinkle_mask) * (n_micro - N))` (`PEGIM = 1.6`!), `coat_roughness = √α_narrow` (`0.45–0.58` perceptual, i.e. `α = 0.20–0.34`), `coat_ior = 1.40–1.46`, `coat_weight` gated by `siyirma(V, P, L_key)` grazing factor + oil mask.
     - Add optional **broad-sheen desaturation** when `coat/base` ratio rises: `mix(diffuse, luma(diffuse) * vec3f(1.07, 0.985, 0.92), desat_w)`.
   - Keep `openpbr_prepare`'s DFG energy conservation (`diffuse_scale * coat_pass * sheen_pass`) — **delete** `tier3`'s static `coat = 1 - 0.028*(...)`.
3. **Fix `tier3_voronoi_skin.wgsl` Immediately (4 Surgical Fixes):**
   - Fix roughness mapping: `r = sqrt(alpha)` (or remove one squaring so `α_narrow ∈ [0.20, 0.34]`, `α_broad ∈ [0.40, 0.54]`).
   - Fix SSS double-blur: set Burley `d = vec3f(0.36, 0.128, 0.096) * pow(blood, vec3f(-0.13, -0.37, -0.27))` (**`radius = 6*d = (2.16, 0.77, 0.58) mm`**), and **remove `t3_skin_wrap(nl, 3.50)`** whenever the screen/UV Burley blur pass is active (use 3-normal filtered irradiance `n0 / mix(n0,n2,0.6) / n2` instead!).
   - Keep `t3_cell_domes` & `t3_pore_dimples`'s superior smooth stencil windowing, **but** add a `kbPortre`-style 3-octave mid-frequency height/mottle/specular-breakup layer (`0.46, 1.05, 2.3 mm`) that stays active when `fp > 0.22 mm/px` so the default portrait crop stops turning smooth/waxy.
   - Fold mesh normal curvature into roughness via `openpbr_fold_slope_variance(r, 0.5*(dot(dn,dn)+dot(dm,dm)))` capped at `0.18` variance.
4. **Upgrade Skin Relief, Wetness & Post:**
   - Replace ad-hoc melanin/Hb approximations with `renk.ts`'s `64×64×4` Kubelka-Munk 3D LUT + `√A` symmetric Burley pyramid split (separable UV pyramid when UVs are clean, or depth+tissue+`HairTau`-gated screen Burley).
   - For wet/sweat skin, adopt `filmYumru` (0.62 & 1.25 mm bump breakup), `NEM` 9 mm shoreline attenuation, `7%`/`2.8%` darkening, and grazing rim puddle thresholding (`losG`).
   - Add **ear isotropic 3D grain** (`tane3`, 3 octaves, `KMAT = 0.026` variance) + thickness-based `kulakKizil`/`kulakIci`/`dudakKizil` bounce.
   - Replace `ACES` in `tier_pyramid_compare.wgsl` with `kamera.wgsl`'s portrait-calibrated **hybrid `1.35` power + `1.1×` sat + `0.006` toe + `0.35/0.65` shoulder + `2.8%` 5-level Jimenez flare + luma unsharp (`σ=0.9`) + `1.1/2 px` sensor grain**.

### 5.3 Quantitative Verification Gates (Predict Before Implementing)
- **Highlight-to-midtone contrast & chroma:** Verify `L*` peak-to-median on forehead/cheek stays within portrait targets (not plastic spike > `+25 L*`), and bright glare desaturates cleanly (`C*` drops as `L* → 85+` rather than shifting orange/yellow).
- **Terminator width:** Measure red-minus-blue chromaticity profile across the nose/cheek terminator — removing `t3_skin_wrap(3.50)` + changing `d` to `0.36/0.128/0.096 mm` should tighten the wax band by **`~40–50%`**.
- **Shadow cavity floor:** Nostril/lip seams should sit around **`L* 2–12, a* 6–24`**, ear concha **`L* 14–18, a* 16–20`** (no pitch-black wedges, no neon red rims).
- **Cross-scale continuity:** Check `0.05 → 0.15 → 0.35 mm/px` crops to confirm `kbPortre` mid-frequency breakup bridges the Voronoi dome fade without popping or waxy smoothing.
