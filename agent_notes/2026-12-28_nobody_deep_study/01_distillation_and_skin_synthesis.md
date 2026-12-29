# Nobody Deep Study 01 — `src/alet/`, `src/doku/`, and Contrast vs. Loft Tier 2 & Continuum Skin Baker

> **Date:** 2026-12-28
> **Scope:** Exhaustive read-only analysis of `/tmp/ediz_nobody_repo/src/alet/` (44 files, 2,463 LOC) and `/tmp/ediz_nobody_repo/src/doku/` (61 files, 2,551 LOC), plus `/tmp/ediz_nobody_repo/README.md`, contrasted directly against:
> - `/Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier2_tables/` (`distill_portrait_table.py`, `bake_cpu.py`, `tier2_ogrenci.wgsl`)
> - `/Users/nicholasbardy/git/loft/out/vertical_9_head/01_continuum_skin_4k_baker/` (`continuum_skin_baker.py`, `dermis.py`, `skin_optics.py`, `REPORT.md`)

---

## Executive Correction: What `src/alet/` Actually Is

Before analyzing distillation: **`src/alet/` does NOT contain offline portrait distillation scripts.** In Turkish, *alet* means **"tool"** (interactive handheld tools). As `README.md` explicitly states:

> *"The scripts that did the measuring are not here either, so you can build and change the page, but you cannot repeat the measurement."*

Specifically:
- **`src/alet/` (44 files, 2,463 LOC)** is the runtime **interactive tools & environmental effects subsystem** (`fener` flashlight, `hava` hair dryer + shared 3D air field, `isi` ambient temperature physiology, `ter` pore-anchored sweat beads & rivulets, `bugu` cold breath & steam, `kar` snow accumulation/melting, `su` water-glass hook, `yama` shader-patch injectors for hair & cloth, and `arayuz` tray/slider UI).
- **Offline distillation evidence** lives *indirectly* inside **`src/doku/`** via the packed numeric tables, decoder schemas, and Turkish provenance comments describing how each table was produced from Gemini portraits at ages 8, 24, 58, and 90 (multi-view inversion, matching pursuit, structure tensors, shadow/lighting decoupling, and blind-panel `ΔE / L* / a* / b* / C*` audits).

---

## 1. Complete Inventory & Breakdown of `src/alet/` (All 44 Files, 2,463 LOC)

### 1.1 Architecture & Turkish Glossary
`src/alet/kur.ts` (*kur* = build/install) is a lazy plugin host enabled only with `?alet=1`. Each tool lives in `./<name>/parca.ts` (*parça* = part/module) with an explicit lifecycle:
- **closed → `ac()` (open on first demand) → `adim(dt)` (step each frame) → `birak()` (release GPU memory when inactive & dried)**.
- Tools inject code into hair/cloth without modifying `src/kil/` via pure-text shader patching (`yama.ts`), keeping the core character renderer completely decoupled.

### 1.2 Full 44-File Inventory

| File | LOC | Bytes | Turkish → English | Role / Key Technical Details |
|---|---:|---:|---|---|
| `kur.ts` | 204 | 30,597 | *kur* = build | Tool manager: lazy discovery, lifecycle (`ac`/`adim`/`birak`), shared GPU resources, room dimming, `kis` memory-budget knob (0–3). |
| `kol.ts` | 144 | 23,971 | *kol* = arm | Pure CPU cursor→hand-held tool pose solver (world m, no GPU/clock). Cursor targets surface hit point; tool stands offset to the side. |
| `tur.ts` | 52 | 6,872 | *tür* = type | Shared types (`AletAd`, `ParcaAd`, `AletHal`, `Isi`, `IsiHal`), `cocukPay` child scaling. World axes: `+x` viewer right, `+y` up, `+z` toward camera. |
| `soz.ts` | 15 | 6,861 | *söz* = text | Localized tool/temperature UI strings in 5 languages (`tr`, `en`, `es`, `zh`, `ja`). |
| `arayuz.ts` | 93 | 19,305 | *arayüz* = UI | Tool tray (flashlight, water, dryer) + ambient temperature slider; responsive desktop vertical / mobile `<700px` horizontal layout. |
| `arayuz.css` | 101 | 9,426 | UI styles | Styling for the tool tray & temperature slider. |
| `yama.ts` | 50 | 5,501 | *yama* = patch | Pure-text WGSL injector (`KilYama`): injects `@bag var ...` into `group(1)` bindings starting at slot 3 (deduplicating shared names) without editing `src/kil/`. |
| `yama/fener.ts` | 31 | 3,908 | flashlight patch | Hair shader patch adding the 4th light (flashlight); zero overhead when off (branch skipped when light count = 3). |
| `yama/islak.ts` | 93 | 18,101 | *ıslak* = wet | Wet hair shader patch: clumps hair into pointed locks, flattens, darkens, draws single wet specular ridge per clump; beard only darkens. |
| `yama/ruzgar.ts` | 60 | 10,898 | *rüzgâr* = wind | Hair wind-deflection patch after curl setup: thin-rod bending `f = ½ρ|W|²·Cd·2r`, tip angle `q = f·L³/(4EI)`. |
| `yama/yel.ts` | 10 | 1,087 | *yel* = breeze | T-shirt wind patch: reads world-space air field `havaH`, transforms velocity back into body/cloth space via `durus`. |
| `fener/fener.wgsl` | 55 | 7,103 | *fener* = flashlight | `Fener` uniform (112 B), 22 mm lens radius (`FENER_CAM = 0.011 m`), 34° half-angle (`FENER_TAN = 0.6745`), soft cone & PCF depth shadow. Dummy 1×1 zero texture when off avoids branching. |
| `fener/goz.wgsl` | 22 | 3,364 | *göz* = eye | Adds flashlight as the 4th eye light slot after `hazir.wgsl`. |
| `fener/harita.wgsl` | 6 | 635 | *harita* = map | Depth-only shadow-map vertex shader (skin + eyes, then cloth proxy). |
| `fener/kayit.ts` | 13 | 1,942 | *kayıt* = record | CPU packer for 112-byte `Fener` uniform and cone math. |
| `fener/kil.ts` | 32 | 2,875 | *kıl* = hair | Writes flashlight into hair `Kare` uniform (384 B) and drives coarse strand shadow cards. |
| `fener/parca.ts` | 74 | 8,634 | part | Flashlight controller: smooths turn-on over 150 ms (≥0.5 s debounce), computes lux at eye for pupil response. |
| `fener/tutam.wgsl` | 18 | 2,105 | *tutam* = clump | Hair shadow-map proxy: 1-in-5 strands drawn as a 5-strand-wide ribbon; skips root first 1/3 to avoid self-shadow acne. |
| `fener/yon.ts` | 3 | 468 | *yön* = direction | Octahedral unit-vector packing into 24-bit int (12+12 bit, 0.03° precision). |
| `hava/ag.ts` | 41 | 9,237 | *ağ* = mesh | Procedural hair-dryer mesh generated on first selection (no asset file); 32 B/vertex + silhouette edge list. |
| `hava/alan.wgsl` | 82 | 8,601 | *alan* = field | **Shared 3D air field `havaH`**: `64×80×64` voxels (6.25 mm, head space), storing `xyz` = m/s, `w` = pressure Pa. 3 passes: `kabuk` (scatter skin triangles to occupancy+normal every 4 frames), `topla`/`yarila` (mip pyramid), `alan` (free-jet + wall-slide + ray-marched dead-zone wake behind nose/ears + 0.25 s temporal filter). |
| `hava/ciz.wgsl` | 55 | 7,724 | *çiz* = draw | Hair-dryer renderer (matte plastic, satin ring, hex grille); drawn post-TAA/hair without jitter. |
| `hava/golge.wgsl` | 8 | 703 | *gölge* = shadow | Coarse 144-triangle dryer proxy into studio light atlas. |
| `hava/hava.wgsl` | 37 | 4,061 | *hava* = air | Shared reader for `havaH`/`havaU`/`havaO` used simultaneously by hair, cloth, water, sweat, breath, and snow. |
| `hava/jet.ts` | 16 | 3,030 | free jet | CPU mirror of free-jet velocity & pressure law (drives behavioral reactions & tests). |
| `hava/kablo.ts` | 25 | 2,323 | *kablo* = cord | 4-control-point Bézier power cord with spring-damped belly (2 Hz) & tip. |
| `hava/leke.ts` | 24 | 3,494 | *leke* = spot | Pressure-indentation / wind-patch helper for skin/reaction feedback. |
| `hava/parca.ts` | 91 | 15,001 | part | Hair-dryer lifecycle and GPU dispatch coordinator. |
| `isi/harita.ts` | 62 | 10,479 | heat map | Regional thermal/blush/sweat response map. |
| `isi/isi.ts` | 56 | 6,223 | *ısı* = temperature | Pure CPU physiology model (`-15°C` to `45°C`, neutral `ORTA = 21°C`): smoothstep onset with asymmetric rise-delay (`min` over trailing window) and separate attack/decay `τ` for shivering, red nose, breath rate (`1 + 0.35·soluk`), sweat, snow. |
| `isi/parca.ts` | 21 | 1,887 | part | Temperature part wrapper connecting `isi.ts` to renderer. |
| `ter/akan.ts` | 72 | 13,173 | *akan* = flowing | Flowing sweat droplets & 0.5–1 mm wet trails (6–10 s fade) with stick-slip & coalescence; separate from water particles so hair holds drops. |
| `ter/ciz.wgsl` | 65 | 15,019 | draw | Renders sweat beads **inside the skin pixel shader** from `terH` (zero extra geometry): refractive spherical-cap water lens! |
| `ter/liste.ts` | 76 | 15,093 | list | Pure CPU builder of stable sweat-gland IDs (≤65,536) selected from actual pore nodes (`payDokusu`). |
| `ter/parca.ts` | 58 | 10,487 | part | Sweat controller (zero memory/passes at 21°C); runs `birles` + `adim` compute passes when warm. |
| `ter/ter.wgsl` | 89 | 12,997 | *ter* = sweat | **Pore-anchored sweat simulation** in `r32uint` `1024²` (+ `256×256` macro leader-bead tier for `4×4` blocks). Bit-packed: `x[0..5]/64`, `y[6..11]/64`, `volume[12..27]` (units `10⁻⁶ mm³`, spherical cap `V = 1.136·r³` at 65° contact angle), `seed[28..31]`. |
| `bugu/bos.wgsl` | 3 | 157 | *boş* = empty | Null flashlight stub (`fenerE = 0`) when flashlight shader isn't linked. |
| `bugu/bugu.wgsl` | 64 | 8,547 | *buğu* = vapor/breath | Compute simulation of breath & skin-steam advection (3 cones: 2 nostrils + mouth gap), vortex curl. |
| `bugu/ciz.wgsl` | 82 | 14,293 | draw | Raymarched vapor shader evaluated directly in breath coordinates (6 mm grid was too blurry for thin breath plumes), saturation-based condensation (`doygunluk`). |
| `bugu/parca.ts` | 78 | 12,130 | part | Breath/steam controller; zero passes above `11°C`. |
| `kar/ciz.wgsl` | 56 | 11,561 | draw | Snowflakes with per-flake circle of confusion (energy-conserving) and `sin²`-windowed motion blur. |
| `kar/kar.wgsl` | 111 | 18,218 | *kar* = snow | Single-buffer snow simulation in a toroidal world-space box (doesn't slide with camera); states: `0` sleep, `1` fly, `2` on skin, `3` on hair, `4` on cloth (vertex-anchored), `5` melted tip-drop on hair. |
| `kar/parca.ts` | 62 | 10,075 | part | Snow controller; zero memory/passes above `2°C`. |
| `su/parca.ts` | 53 | 6,106 | *su* = water | Hook bridging interactive glass/splash into `src/su/su.ts` (disabled for age <18; shrinks to ≤1 MB when dry). |

---

## 2. Complete Inventory & Breakdown of `src/doku/` (All 61 Files, 2,551 LOC)

### 2.1 Overall Architecture & GPU Texture Packing (`deri.ts`, `ortak.wgsl`, `deri.wgsl`, `harita.wgsl`)

`deri.ts` packs **all** skin maps into **only two GPU texture arrays** to stay within WebGPU's guaranteed 16-texture limit per stage (other subsystems bind 14):

1. **Height array `A` (`dYuk`, `r16float`, `2048²` or `1024²` × 7+3 layers + mips; 78 MB / 19 MB):**
   - Layers `0–3`: 4 overlapping tiles of full-contraction wrinkle height (mm), `PAY = 0.0078125` seam overlap (`3972²` / `1986²` effective resolution).
   - Layer `4`: Permanent baked relief — moles, scars, temple vein, dry lip flakes, low-frequency ripples, plus `ogrH` (distilled atoms + B-spline residual + cell network + edge-light creases).
   - Layer `5`: Distant pores + micro-network (`gozenek` + `cizgi` additive/min passes).
   - Layer `6`: Eye-surround fine layer (`goz/cevre`).
   - Last 3 layers (lazy background bake via `yaskatman.ts`): Per-age baked relief for ages `8`, `24`, `90`.
2. **Color + Region + Moments array `B` (`dRenk`, `rgba8unorm`, `2048²` or `1024²` × 2+4 layers + mips; 45 MB / 11 MB):**
   - Layer `0`: `(√melanin, √kan, oil, age_channel = 0.5 + 0.5·spot − 0.5·vein)`. Storing square roots gives perceptually balanced 8-bit steps and custom mip averaging (`mip8`: `sqrt(mean(xy²))`!).
   - Layer `1`: Sub-packed atlas of:
     - **P0–P7** (`¼`-res quarter-tiles): `P0 = (cos2θ, sin2θ, anisotropy a, elongation)`, `P1 = (L, D, n, oxygen)`, `P2 = (w, D0, φλ, D1)`, `P3 = (nG, d, Dg, beard)`, `P4 = (√metric a11, a12, a22, measured_priority)`, `P5 = (specular_mult, rough_mult, cell_rule_weight, long_groove_mask)`, `P6 = (dry_spec, oil_film, relief_mult, mosaic_mm)`, `P7 = (grazing_spec, grazing_film, ...)`.
     - **T2 wrinkle slope moments** (bottom-right quadrant, `½`-res): `(√E[px²]/2, √E[py²]/2, 0.5 + 0.5·corr, scar_mask)` integrated over `4×4` samples per texel!
     - **Age base/light tiles**: `YAS_KUTU` (`52²` × 3 ages), `YAS_ORTA` (`104²`), `YAS_L` (`52²` light tile), `SAPMA` (`96²` normal-bias offset for 8/24), eye-surround age tables.
   - Layer `2`: `2×2` quadrant of `1024²` age-specific spots/vessels (`8`, `24`, `90`) — with `90`'s 4th channel holding `yaskabarti90.ts` loose-skin relief, and the 4th quadrant holding the **4-age ear mark tiles** (`KIZ_N = 244²`, `rgba8`: ±12 L*, ±8 a*).
   - Layers `3–5` (lazy background bake via `yaskatman.ts`): Per-age baked micro-color `(Δln_mel*100+128, Δln_kan*100+128, relief_coverage, color_coverage)`.
3. **Node & Cell Storage Buffers (`dDug`, `dHuc`):**
   - `dDug` (18 MB): `2048²` × 4 B pore/hair nodes (shared directly with `src/kil/` — nonzero diameter = hair follicle!) + tile lookup table + `kubbe` cell table.
     - Bit layout (`ortak.wgsl`): `x[0..7]/256`, `y[8..15]/256`, `diameter[16..23] × 0.004 mm` (0–1.02 mm), `depth[24..31] × 0.002 mm` (0–0.51 mm).
   - `dHuc` (~35 MB / ~25 MB): Sparse `32×32`-cell tiles (`KARO = 32`) × 16 B storing **7 Gabriel-graph edges** (14 bits each: `A` in `±4` cells, `B−A` in `±6` cells) + **4 nearest pores** (7 bits each in `±5` cells). Only allocated on macro-visible skin (face, ears, front neck).

### 2.2 Complete 61-File Inventory of `src/doku/`

#### A. Core Orchestration, Baking & Runtime Shaders (14 files)
| File | LOC | Bytes | Turkish → English | Role / Key Algorithms |
|---|---:|---:|---|---|
| `deri.ts` | 251 | 64,324 | *deri* = skin | Main skin subsystem orchestrator, GPU resource layout, CPU-slice assembly, `yasla(age)` live switcher (updates 128 B uniform + 11 KB tile, **zero texture re-bake**). |
| `deri.wgsl` | 274 | 100,858 | skin shader | Runtime fragment core `deri(uv, fpx, fpy, strain)`. Combines metric correction `√metric`, Gaussian footprint covariance `Sp`, dynamic strain-driven crease depth `kirisDer`, broad-footprint SSS normal (`genisPx`/`genisE`), slope-variance-to-GGX roughness (`S` tensor, `0.35` kurtosis factor), energy-conserving distant AO (`inverseSqrt(1 + Sx + Sy)`), age-layer patch blending (`dYasAg`), eyelid tracking (`kp*`), closed-lid B-spline color (`KPR`), and dispatches all regional modules. |
| `harita.wgsl` | 307 | 56,112 | *harita* = map | One-time bake passes: `kirisik` (min-blended creases + Tricard 2019 phasor noise for micro-wrinkles), `kabarti` (spots/scars/lips/3D-ear/cylindrical-neck), `gozenek` (3-Gaussian analytical filtered pores), `sozluk` (min-blended stroke dictionary), `olukM` (long-groove mask suppressing atoms under explicit grooves), `atomH`/`atomR` (splats `ogrenci` atoms with box-filter variance correction `se = sqrt(σ² + tb²/12)`), `ogrH`/`ogrR` (combines B-spline grid + atoms + gap fill + `kizarik` mottling + `ortaharita` + `agi` cell network + `kenarKirisik` + `katlanti`), `cizgi` (baked Gabriel edges), `moment` (`4×4` slope covariance), `renk` (final base pigment + ear 3D + neck sun-V + lip cracks + oil), `mip`/`mip8`. |
| `uret.wgsl` | 74 | 9,842 | *üret* = generate | One-time compute pipeline: `serp` (4-phase stratified anisotropic Poisson-disk nodes with sparse initial rounds to suppress 4-cell grid artifacts), `goz` (Matérn-II thinning for visible pores + log-normal radius), `gozyaz`, `gabriel` (anisotropic empty-circle test in `±6` neighborhood, metric sampled at edge **midpoint** for symmetry), `hucre` (packs top-7 edges + top-4 pores into 16 B/cell). |
| `ortak.wgsl` | 61 | 7,422 | *ortak* = shared | `pcg3` hash (Jarzynski & Olano 2020 — no `sin()` GPU drift), analytic Perlin `gur` with 4 rational lattice rotations per seed to prevent weaving artifacts, `gur3`, `olc`/`olcTers`/`olcKov` (2×2 symmetric `√metric` transforms), `dug*` unpacking, `dugDolu` (24% clogged sebaceous plugs → slight bright bump instead of pit), `kenarCarpan`/`olukYon` (1.6 mm nematic coherence so edges merge into continuous grooves), 3-Gaussian pore profile `GOZ = [(1.35, 0.36), (0.85, 0.34), (0.42, 0.30)]`. |
| `gurkisa.wgsl` | 9 | 1,268 | short noise | Rolled 4-corner loop version of `gur()` — identical math, **cut shader compile time by 25%** because `gur` is inlined ~200 times! |
| `basta.ts` | 107 | 19,524 | *başta* = on head | `yuzKur(kafa, kisi)`: rasterizes mesh to `1024²`, builds `256²` (`1.56 mm`) metric/direction/region/beard grid, and **extracts mesh concavity valleys (`vadiBul`)** so primary wrinkles snap to true sculpted creases. |
| `bolge.ts` | 66 | 9,721 | *bölge* = region | Region definitions (`ADLAR`), Langer direction field (`43` anchors evaluated on 4 mm grid), baseline melanin/blood/oil/roughness/pore/cell/mottling tables per region. |
| `hazir.ts` | 36 | 4,163 | *hazır* = ready | Worker-parallel slicing (`deriIsi`/`deriTopla`) + `enYakin` fast 6 mm grid spatial lookup for 3D→UV projection (replaces brute-force 165k vertex scan). |
| `ten.ts` | 35 | 6,170 | *ten* = complexion | Per-character complexion parameters (`adam`, `kadin`) + `renkHarita` decoder (48×48×2 delta-encoded log melanin/blood grid, `±31 = ×3.9/÷3.9`). |
| `parlak.ts` | 36 | 3,993 | *parlak* = shiny | Per-region specular/oil-film/relief/mosaic multipliers (`PARLAK_ADAM`) + **dual-angle specular overrides**: `KURU_YER` (all light angles) vs. `FILM_YER` (grazing-angle wet sheen + micro-mosaic). |
| `kirisik.ts` | 172 | 40,121 | *kırışık* = wrinkle | Generates 0.4 mm wrinkle polylines snapped to mesh valleys (`≤5 mm`), satellite creases, neck rings, lip fissures, nose bunny-lines; plus `izKur` (age spots, temple artery, branching cheek/ala capillaries). |
| `sozluk.ts` | 19 | 2,482 | *sözlük* = dictionary | Decodes `cizgisozluk.ts` (7-char header + 1 char/step: 16 angle steps × 4° + 4 depth steps, Catmull-Rom smoothing, 40% taper only on **unconnected** tips so junctions stay deep). |
| `ogrencikur.ts` | 46 | 9,064 | *öğrenci kur* = build student | Decodes `ogrenci.ts` (96² 16-channel cubic B-spline grid + 12,000 crease + 17,196 spot atoms), computes `boşluk payı` (gap mask where beard/brows hid skin), decodes `kulakAc` (3D RBF ear lookup), `ortaAc` (3–20 mm mottling), `yanAc` (hair-margin clean-skin fill), and `boyunAc` (cylindrical neck Langer orientation). |

#### B. Packed Distilled Measurement Tables (25 files — data payloads generated offline)
| File | Bytes | Encoding / Dimensions | What Was Measured Offline |
|---|---:|---|---|
| `ogrenci.ts` | 313,169 | Base64 deltas + 6-bit atoms | **Age 58 master**: `96²` B-spline grids (`mel`, `kan`, `ok`, `hlo`, `hin`, `hor`, `gm`, `gk`, `ph`, `pr`, `parla`, `puruz`, `goz`) + **12,000 crease atoms** + **17,196 spot atoms**. |
| `ogrenci08.ts` | 290,447 | Tile-run-encoded 6-bit atoms (`64×64` tiles) | **Age 8**: 15,936 crease + 17,838 spot atoms + `96²`/`64²` grids. |
| `ogrenci24.ts` | 328,188 | Tile-run-encoded 6-bit atoms | **Age 24**: ~15–22k crease + spot atoms + grids. |
| `ogrenci90.ts` | 304,053 | Tile-run-encoded 6-bit atoms | **Age 90**: ~15–22k crease + spot atoms + grids. |
| `ortaharita.ts` | 32,784 | `104²` delta 6-bit (2.3 mm cell), `ORTA_KUTU = [0.2, 0.27, 0.6, 0.6]` | **Medium-frequency (3–20 mm) skin color residual**: `Δln_mel ∈ [-0.9, 0.9]`, `Δln_kan ∈ [-0.9, 0.9]`, `Δoxy ∈ [-0.315, 0.315]`. |
| `yanharita.ts` | 16,731 | `64²` delta 6-bit (6.25 mm cell), full UV `[0,0,1,1]` | **Hair-undercoat & margin fill**: clean-skin extrapolated absolute `(ln_mel, ln_kan, oxy, weight)` under scalp, sideburns, temples. |
| `kulakharita.ts` | 5,703 | **3D point cloud**: L = 449 pts, R = 409 pts, 6×6-bit columns | **3D ear color lookup** `(x, y, z mm) → (ln_mel, ln_kan, oxy)` with RBF `σ = KULAK_EN = 2.6 mm`. Avoids 2–5× ear UV stretch! |
| `boyunharita.ts` | 9,007 | Polylines (`BOYUN_EGRI`) + cylindrical `(c, s)` grid (`BOYUN_YON`) | **Neck creases + Langer direction tensor** on unwrapped cylinder `(r·atan2(x, z−z0), y)`. |
| `dokuharita.ts` | 9,663 | `48²` (8.3 mm cell) `aGuc` (0–13 µm), `aOlcek` (0–1), `YON2_ADAM` | Micro-cell network strength, scale, and structure-tensor orientation from teacher relief. |
| `cizgisozluk.ts` | 9,328 | 236 continuous polylines + `YON_ADAM` (`48²×2`) | Traced fine-wrinkle network + orientation coherence. |
| `renkharita.ts` | 4,962 | `48²×2` delta 6-bit, `±31 = ×3.9/÷3.9` | First-pass portrait/render log-ratio chromophore correction (inverse skin optics). |
| `renkharita2.ts` | 4,823 | `48²×2` delta 6-bit | Second-pass residual correction applied *after* `ogrenci` + specular calibration. |
| `oksijenharita.ts` | 4,808 | `48²` delta 6-bit | Oxygenation residual (adjusts saturation without breaking lightness `L*`). |
| `ayrintiharita.ts` | 9,580 | Flat float octuples | Hand/offline-picked hero sunspots, red dots, capillaries, milia, scars appended to `ogrenci` atoms. |
| `egriler.ts` | 6,398 | `[region, width_mm, depth_mm, pts[]]` | Long continuous wrinkles traced from teacher relief map. |
| `hedefiz.ts` | 10,352 | `[region, width_mm, depth_mm, pts[]]` + `LEKE_ADAM` | Target-portrait landmark creases (forehead, glabella, under-eye, crow's feet, temple) & explicit moles/spots. |
| `izler.ts` | 56,817 | 4 chars/atom (24-bit delta-encoded row-run) | **Matching-pursuit marks** for ages `8` & `24` (`IZ24`, `IZ08`, plus 30° side-cheek `IY24`/`IY08` mirrored). |
| `kulakiz.ts` | 51,010 | Directional strokes rasterized to `244²` `rgba8` × 4 ages | **Ear & pre-auricular marks** (veins, spots, pale ridges, fine creases, wet spots) from close-up ear portraits. |
| `yuzcizgi90.ts` | 28,174 | 7-char header + `(dx, dy)` delta chains (`0.08 mm` step) | **Age 90 sharp central-face wrinkle graph**: continuous thin/wide paths with depth (`0.004·64^(h/63)` ln mm) binned into `224×208` 1 mm grid. |
| `yaskabarti90.ts` | 28,640 | `384²`, step `0.055 mm` (box `KB9`, `mm/2`) | **Age 90 loose-skin relief** solved from shading across two views of the 90yo portrait. |
| `yasharita.ts` | 1,476 | Type/box definitions (`YAS_KUTU`, `YAS_ORTA`, `YAS_BENEK`) | Shared schema for age color tables. |
| `yasharita08.ts` | 67,252 | `52²` base + `104²` mid + lip Δ + 7-char spots/vessels | **Age 8** absolute chromophores, mid-band residual, lip delta, freckles/vessels. |
| `yasharita24.ts` | 57,451 | Same schema | **Age 24** absolute chromophores, mid-band residual, lip delta, spots/vessels. |
| `yasharita90.ts` | 59,172 | Same schema | **Age 90** absolute chromophores, mid-band residual, lip delta, lentigines/vessels. |
| `yasisik.ts` | 32,982 | `52²` (`YAS_KUTU`) × 3 ages × 4 channels | **Per-age specular map**: `(ln dry_spec, ln grazing_spec, ln rough_mult, oil)`. |
| `yassapmaharita.ts` | 9,516 | `48²` × 4 channels | **Age 8 & 24 broad normal bias** (`u, v` slope offsets, max `tan 12°`) fixing silhouette-light discrepancies vs. portrait without painting fake shadows into albedo! |
| `yasburunveri.ts` | 13,696 | `80×40` (`1.5 mm` cell) + aspect-ratio field | **Age 8 & 24 nose color correction** (two-view inversion) + UV aspect-ratio correction for Voronoi grain. |

#### C. Age-Layer Baking & Regional Runtime Synthesis Modules (22 files)
| File | LOC | Bytes | Turkish → English | Role / Key Techniques |
|---|---:|---:|---|---|
| `yaskatman.ts` | 75 | 13,842 | *yaş katman* = age layer | Generator-based background GPU baker for ages `8`, `24`, `90` (slices of `1,500` atoms & `8×8` scissors so frames never hitch). |
| `yaskatman.wgsl` | 28 | 4,471 | age layer shader | Renders per-age relief (`yasH`) and color (`yasR`) using isotropic metric-corrected polygonal grain (`yasTane`, `YTA = [0.95, 0.56] mm`) & isotropic noise (`yasGur`), replacing streaky directional noise on stretched UV zones. |
| `yuz90.wgsl` | 226 | 65,091 | 90 face | Massive age-90 center-face synthesis: loose-skin relief reader `kab9`, sharp crease graph evaluator `yzCiz` (with raised shoulders `yzOm`!), nasolabial deep fold `yzKivrim`, nose dome/pores, chin pebbling `yzCeviz`, forehead parchment `yzBurus`, neck crepe `yzKrep`, open-ended branching fold network `yzAg`, pre-auricular bundle `konYol`, lip-area pebble grain `yzAgiz`, plus many **1-actor patches** (see §4.3). |
| `iz.wgsl` | 55 | 14,224 | *iz* = mark/trace | Evaluates matching-pursuit marks (`izBak`) with **metric-corrected footprint**, saturating bright marks (`b/(1+1.6b)` so they don't blow out as white bubbles), round pigment specks (`izBen`), plus age-8 forehead cellular network (`alinAg`), child freckles (`cocukAlaca`), and age-24 neck crepe (`byDeri`). |
| `gozag.wgsl` | 26 | 5,928 | *göz ağ* = eye/mid-face network | Age 8 & 24 mid-distance cellular network (`0.3–1.2 mm`) driven by a packed `16×18` 4-bit residual-power map `GAM = sqrt(target² − ours²)`! |
| `disyanak.wgsl` | 35 | 6,123 | *dış yanak* = outer cheek | Age 24 (& 58 near ear) outer-cheek + **under-beard skin texture** (`DYSAK = 0.5` so stubble sits on textured skin, not flat dots) + **neutral** specular-like pale grain (reduces both melanin & blood instead of brightening alone, avoiding "gold glitter"); age-8 weave & peach fuzz (`dyCocuk`). |
| `yanakag.wgsl` | 24 | 5,478 | *yanak ağ* = cheek network | Age 24 (& 8 @ 40%) left-cheek curved fine-crease network built in cylindrical-radial space around cheek mound (`YAC`) so lines wrap naturally without seam/fingerprint artifacts; exports slope `yaG` to shader's two specular lobes. |
| `kulakiz.wgsl` | 22 | 3,154 | *kulak iz* = ear mark | Samples the `244²` 4-age ear mark tile, attenuates inside ear cavity/concha, converts `(ΔL*, Δa*) → (Δln_mel, Δln_kan)`. |
| `kulakonu.wgsl` | 23 | 3,484 | *kulak önü* = pre-auricular | Analytic surface-distance coordinate `koS(p)` from ear-cheek seam `koDikis(v)`: flattens age 8/24 baked relief (fixes 3× grey stripe pileup on steep UV), draws 4 fine creases (age 58) or 3 deep folds (age 90) with pale cream ridges. |
| `cocukten.wgsl` | 36 | 6,533 | *çocuk ten* = child skin | Age-8 nose/upper-cheek seam blend (`CTY`/`CTR`, 36 hardcoded RBF blobs), 3D clustered child freckles (`ctCil`), fine grain (`CTT`). |
| `sakak.wgsl` | 17 | 5,071 | *şakak* = temple | Packed 5-bit `15×25` (5 mm) specular-multiplier grid (`SKM`) for right temple/brow across 4 ages + age-90 grazing-only sheen grid (`SKX`). |
| `yasboya.ts` | 108 | 27,622 | *yaş boya* = age paint | Packs `YAS_KUTU`, `YAS_ORTA`, `YAS_L`, `YAS_BENEK`, `BELIRIS` (per-region wrinkle-onset ages), `KAGIT` (parchment weights), and **5 identity moles** (`KIMLIK_BEN` scaled smoothly by age). Contains hardcoded `ISIK_YER` / `TEN_YER` fixup circles. |
| `yasburun.ts` | 42 | 6,835 | *yaş burun* = age nose | Filters bad stretched atoms on nose/ala, splits `BURUN08/24` into wide (>3 mm → base tile) vs. fine (→ atom layer) to prevent double-counting in age blends (`1.4×` too dark at age 16!), exports `kabaRenk` high-pass filter. |
| `yascil.ts` | 25 | 5,822 | *yaş çil* = age freckle | Age-8 collar mask (`yakaPay`), freckle filtering/injection (`cilAtom`/`cilEk`), rounds elongated dark spots (`yuvarla`). |
| `yasdoksan.ts` | 28 | 4,924 | *yaş doksan* = age 90 | Age-90 atom filters (`doksanAtom`), forehead/brow/eyelid cleanups, lentigo additions (`lekeEk`), under-eye purple suppression (`morPay`). |
| `yasgenc.ts` | 44 | 7,145 | *yaş genç* = young | Age-24 smoothing for forehead/under-eye, temple-pocket hair-shadow decontamination (`cepPay`/`cepDoku` — *portrait hair dots were misclassified as freckles!*). |
| `yaskab.ts` | 27 | 5,249 | *yaş kabartı* = age relief | Decodes `yaskabarti90.ts` into the 4th channel of age-90's spot texture; contains `KAB_SIL` exclusion masks. |
| `yasogrenci.ts` | 15 | 1,952 | age student | Unified loader & cubic B-spline resampler (`katsayi`/`ornekle`) for `ogrenci08/24/90.ts`. |
| `yassol.ts` | 23 | 10,582 | *yaş sol* = age left | Age-8 left-face solved correction grid (replaces hand-placed circles on left temple/ear/brow). |
| `yassapma.ts` | 26 | 2,937 | *yaş sapma* = age bias | Decodes `SAPMA_TABLO` (`96²`, `±tan 12°`) into unused rows of `dRenk` layer 1 (zero extra VRAM!). |

*(Count check: 14 + 25 + 22 = **61 files** — exact match to `src/doku/`!)*

---

## 3. Nobody's Multi-Scale Skin Decomposition (Exact Pipeline)

Nobody decomposes skin across **7 explicit spatial frequencies**, each with its own coordinate frame (UV mm, `√metric`-corrected 2D, cylindrical neck, 3D head mm, or 3D Voronoi) and its own representation:

| Scale | Wavelength / Size | Representation & Exact Files | Coordinate Space | Key Formulas / Constants |
|---|---|---|---|---|
| **0. Macro Regional Base** | `20–400 mm` | `96²` cubic B-spline (`ogrenci.ts`: `mel`, `kan`, `ok`, `hlo`, `ph`, `pr`) + `52²` per-age `YAS_KUTU` + `yanharita.ts` (`64²` hair-margin clean fill) + `kulakharita.ts` (3D RBF) | UV (`96²`, `64²`), 3D mm (ears: `σ = 2.6 mm`) | Stored as `√melanin, √kan` in `rgba8unorm`; `mip8` averages `sqrt(mean(xy²))`. |
| **1. Meso Color Mottling** | `3–20 mm` | `ortaharita.ts` (`104²`, `2.3 mm` cell, `Δln_mel/kan ∈ ±0.9`, `Δoxy ∈ ±0.315`) + `harita.wgsl` `kizarik()` (3-octave jittered blotches: `2.6, 5.0, 10.0 mm`, 25% brown / 75% red) + `yasharita*.ts` (`104²` `orta`) | UV (`104²`) + domain-warped 2D mm | Domain warp `0.9·gur(x/1.9) + 0.35·gur(x/0.7)`. **High-pass split** (`kabaRenk`, `GENIS = 2` cells) keeps `>8 mm` in linear-blended base & `<8 mm` in variance-normalized age layer! |
| **2. Macro/Meso Relief & Creases** | `1–40 mm` | Mesh valleys (`basta.ts` `vadiBul`) + `kirisik.ts` + `egriler.ts` + `sozluk.ts` (236 traced strokes) + `yaskabarti90.ts` (`384²`, `0.055 mm`) + `yuzcizgi90.ts` (`224×208` 1 mm grid) | UV mm (min-blended!) + 3D `cg90` for age 90 | **Min-blend** (`szdort`/`sozluk`) prevents intersecting creases from double-deepening! Age-90 lines use raised shoulders (`YOM = [0.52 mm, +0.055 ln, +0.20 ln spec, 0.022 mm height]`). Dynamic strain: `kirisDer(w, D0, φλ, ε)`. |
| **3. Sparse Oriented Atoms** | `0.28–8 mm` | `ogrenci*.ts` (`12k–22k` crease & spot atoms) + `izler.ts` (24-bit matching pursuit for 8/24) + `kulakiz.ts` (`244²` ear strokes) + `ayrintiharita.ts` | UV mm + `√metric` footprint correction | Crease atom (`atomH`): `(1−u²)² · [a·(e^(−t²/2) − 0.5·e^(−t²/8)) + b·t·e^(−t²/2)]`. Spot atom (`atomR`): `(1−u²)² · e^(−t²/2)`. Box-filter energy preservation: `se = sqrt(σ² + tb²/12)`, `amp *= σ/se`. Weak thin pigment dashes attenuated (`sr` in `ogrencikur.ts`). **Soft-clamped ΔL\*** (`NOKTA_SINIR = 12.0`: `sn·(1−e^(−ko/sn))`) + 20% melanin→blood bleed (`NOKTA_KIZIL`). |
| **4. Residual Gap Fill & Anisotropic Micro** | `0.3–2 mm` | `harita.wgsl` `boşluk payı` (`clamp((0.115 − gm)/0.05) · visible`) fills beard/brow/upper-neck holes from measured statistics (`DOLK = [4, 8, 6] µm`, `DOLR = [0.17, 0.09, 0.10] ln`). `yonGur` = isotropic dots convolved with anisotropic Gaussian (rotating coords caused fingerprints!). | UV mm aligned to Langer `yn` | `ogrencikur.ts`: `boşluk payı` detects hair-occluded skin automatically where measured pigment std `gm < 0.115` yet skin is visible! |
| **5. Procedural Cell Network & Pores** | `0.08–2.1 mm` | `uret.wgsl` (Poisson-disk + Matérn-II pores + Gabriel graph in `16 B/cell` tiles) + `harita.wgsl` `hucreAg`/`agi` (`0.7, 1.15, 1.95 mm` Voronoi) + `gozag.wgsl` + `disyanak.wgsl` + `yanakag.wgsl` + `boyunAg` | `√metric` 2D, cylindrical neck `(65·atan2, y)`, **3D head mm for ears** (`hucre3`/`kulakGoz`) | `dugDolu`: 24% of pores `>0.13 mm` are clogged sebaceous plugs (`−0.12…−0.42` bright bump). 3-Gaussian pore profile `GOZ`. `cizgi` + `gozenek` bake into Layer 5 for distance LOD. |
| **6. Dual-Angle Roughness, Oil & Specular** | `0.037–10 mm` | `parlak.ts` (`PARLAK_ADAM`, `KURU_YER`, `FILM_YER`) + `yasisik.ts` (`52²` per-age) + `sakak.wgsl` (`SKM`/`SKX`) + `deri.wgsl` slope-variance budget `S` + secondary micro-flakes (`0.36 L`, `0.037 mm` corneocytes) | Surface tangent frame + `Sp` pixel covariance | **Separate normal vs. grazing specular & film**: `film` fills micro-grooves (`S *= 0.35·(1−0.85·film)`). Distant slope variance folds into GGX `α` AND darkens AO via `inverseSqrt(1 + Sx + Sy)`. `0.35` factor accounts for non-Gaussian leptokurtic crease slopes. |

### Evidence of the (Missing) Offline Distillation Pipeline
Even without the scripts, the comments in `src/doku/` reveal the exact offline methods he used:
1. **Multi-view joint chromophore/lighting inversion:** e.g. `TEN_YER` comment: *"front and 30° solved together; residual shared by both views belongs to paint"* (`"ön ve 30° birlikte çözüldü; iki bakışın ortak artığı boyanındır"`). `yassapma.ts`: broad normal bias (`±tan 12°`) captures lighting mismatch so shadows aren't baked into melanin!
2. **Matching pursuit (`"eşleştirerek seçme"`):** `iz.wgsl` line 1 explicitly describes greedy matching pursuit extracting oriented Gaussian marks parameterized by `(x, y, angle, width, aspect, integrated Δln·mm²)`.
3. **Structure tensor (`"yapı tensörü"`):** `yanakag.wgsl` line 2 measures local fiber orientation in 6 mm windows; `dokuharita.ts` stores `(cos 2θ, sin 2θ) × coherence` at `48²`.
4. **High-pass / base-layer band separation:** `yasburun.ts` splits 4.2 mm pigment grids with a Gaussian blur (`GENIS = 2` cells ≈ 8 mm) so low frequencies blend linearly across age while high frequencies blend by patch-switching + variance preservation `1/√Σw²`.
5. **Shading-from-two-views relief inversion:** `yaskabarti90.ts` solves loose-skin height (`384²`) from shading across two views of the 90yo portrait.
6. **Blind panel evaluation (`kör panel` / `kör sınav`) + spectral-band matching:** Comments repeatedly cite `L*`, `a*`, `b*`, `C*`, `ΔE`, and bandpass RMS energy ratios (`0.3–0.6 mm`, `0.6–1.5 mm`, `1.2–7 mm`, `3–10 mm`) against real reference photographs (`gerçek fotoğraf`) and target portraits (`hedef`). `gozag.wgsl` even embeds `GAM = sqrt(target² − ours²)` directly!

---

## 4. Direct Contrast: Nobody vs. Loft Tier 2 & `01_continuum_skin_4k_baker`

### 4.1 What Loft Already Captured Well (and Where Loft *Beats* Nobody)

| Dimension | Loft `tier2_tables` / `01_continuum_skin_4k_baker` | Verdict |
|---|---|---|
| **Core `OGRENCI1` distillation & shader math** | `tier2_ogrenci.wgsl` + `bake_cpu.py` reproduce Nobody's `96²` cubic B-spline, `atomH`/`atomR`, `t2_filter_atom` box-variance compensation, 31-wavelength Kubelka-Munk (`f32_max_abs_rgb < 2e-6`), and `rgba16f` packing with **brute-force error `< 1e-6`**, seam continuity checks across all 76 UV cuts, and **byte-exact archive reconstruction** (`OgrenciCompact_s0/s1.bin` = 278,748 B each). | **Exact parity & superior verification.** |
| **Reproducibility & generalization** | Both `distill_portrait_table.py` (with photos) and `continuum_skin_baker.py` (187-byte biological brief, zero images!) are clean, deterministic, reproducible pipelines in-repo. Nobody's measuring scripts are omitted. | **Loft strictly wins.** |
| **Optical physics (`skin_optics.py`)** | `continuum_skin_baker.py` uses **BioSkin neural spectral + BioSkinRGB (80/20)** + **PhotochemCAD 119 bilirubin absorption** (`450.8 nm` peak, `55000 M⁻¹cm⁻¹`) with `0.000337` holdout MAE and exports OpenPBR `coat_weight`/`coat_roughness`/`sheen_weight`/`sss_radius_thickness`. Nobody uses analytical 2-layer Prahl/Jacques KM (no bilirubin, simpler specular/oil model). | **Loft strictly wins on optics & PBR standard.** |
| **3D rest-space relief (`dermis.py`)** | `continuum_skin_baker.py` computes **true 3D Langer-aligned Voronoi cells** (`0.267 mm`, `1.80:1` stretch), Poisson-disk + thinning follicles (`0.12–0.35 mm`, zero leaks onto 85,592 protected mucosal/lid texels!), 3D crossing arcs (`crosshatch`), analytic scalar-field folds (`contours`), and **law-of-total-variance mip filtering** (`r⁴ + 0.5·var`, coat `r⁴ + 0.085·var`). | **Loft strictly wins on clean stretch-free 3D relief & mip filtering.** |
| **Seam safety** | `distill_portrait_table.py` explicitly verifies all 76 exterior UV seam edges (`albedo < 0.003`, `relief < 0.001`, `packed == 0`). `continuum_skin_baker.py` evaluates folds & Voronoi in 3D mm (zero UV seam discontinuity). | **Parity / Loft wins.** |

### 4.2 Critical Mechanisms Loft MISSED

| # | Mechanism in Nobody | Exact Nobody Implementation | What Loft Currently Does | Concrete Impact / Gap |
|---|---|---|---|---|
| **1** | **3D Ear Color Lookup + 3D Ear Micro-Relief** | `kulakharita.ts` (`L:449, R:409` 3D points, RBF `σ = 2.6 mm`), `harita.wgsl` `hucre3`/`kulakGoz` (`kulakKab`), `kulakiz.wgsl` (`244²` ear mark tile), `kulakonu.wgsl` (seam-distance `koS`). | Loft `tier2` uses a flat offset `m -= 0.18·ear; h += 0.28·ear; o += 0.045·ear` in UV space. `continuum_skin_baker.py` uses uniform 3D Voronoi + flat `ear` offset. | **HIGH.** Ear UVs stretch 2–5×; without 3D color/mark lookup & ear-specific relief (plus seam-distance pre-auricular folds), ears look flat/smeared/striped up close. |
| **2** | **Medium-Frequency (3–20 mm) Chromophore Mottling & Blotches** | `ortaharita.ts` (`104²`, `2.3 mm` cell, `Δln_mel/kan ∈ ±0.9`, `Δoxy ±0.315`) + `harita.wgsl` `kizarik()` (3-scale warped blotches: `2.6, 5.0, 10.0 mm`, 75% red / 25% brown) + `yasharita*.ts` (`104²`). | `tier2` only has `96²` (~4.17 mm) smooth B-spline `mid` + tiny atoms (`≤4.4 mm`). `continuum_skin_baker.py` has 3D value noise (`12.4, 3.18, 0.78, 0.32 mm` pigment; `8.7, 2.54, 0.98 mm` blood) — no discrete irregular blotch/patch process. | **HIGH.** Skin looks too uniform/CG at portrait distance (`0.5–1.5 m`). The 3–20 mm irregular patch band (`kizarik` + `ortaharita`) is essential to break "digital smoothness". |
| **3** | **Directional Hair-Margin Clean-Skin Fill (`yanharita`)** | `yanharita.ts` (`64²`, full UV) extrapolates clean bare-skin `(ln_mel, ln_kan, oxy, weight)` under scalp, sideburns, and temples so hair parts & receding hairlines never show dark painted hair-shadow! | `tier2` multiplies hair region toward `forehead` via `border()` + attenuates pigment weight (`1 − 0.43·hair`). No clean-skin extrapolation from portrait margins. | **HIGH.** Hairlines, shaved beard transitions, and hair-wind lifts expose muddy dark painted shadows instead of real skin under strands. |
| **4** | **Automatic Hair-Occluded Residual Gap Fill (`boşluk payı`)** | `ogrencikur.ts` computes `gap = clamp((0.115 − gm)/0.05) · visible` wherever beard/brows/upper neck hid skin texture in the photo, then `harita.wgsl` fills those zones statistically (`DOLK = [4, 8, 6] µm`, `DOLR = [0.17, 0.09, 0.10]`). `disyanak.wgsl` (`DYSAK = 0.5`) keeps under-beard skin crisp. | `tier2` reduces `weight` & `contrast` in `hair` mask, leaving beard/brow skin smoother rather than synthetically re-textured from bare-skin statistics. | **MEDIUM-HIGH.** Prevents "painted stubble on smooth plastic" when rendering beards/brows close up. |
| **5** | **True Iterative Inversion + Matching Pursuit + Normal-Bias Decoupling** | Multi-view (`0°` + `30°`) joint chromophore solve; greedy matching pursuit (`izler.ts`, `yuzcizgi90.ts`); broad normal bias (`yassapma.ts`, `±tan 12°`) separating shape-lighting residual from albedo; `GAM = sqrt(target² − ours²)` bandpass feedback (`gozag.wgsl`). | `tier2` `distill_portrait_table.py` fits **7 regional median RGBs** with per-photo priors + samples existing Nobody atom distributions (`kab[rng]`, `renk[rng]`) weighted by single-channel DoG peaks! | **HIGH.** Loft's Tier 2 distiller *re-uses* Nobody's atom statistics rather than iteratively inverting a new portrait into true sparse atoms + lighting-decoupled chromophore grids. |
| **6** | **Decoupled Diffuse vs. Grazing Specular & Film Maps** | `parlak.ts` (`KURU_YER` vs. `FILM_YER`), `yasisik.ts` (`52²` per-age: dry spec, grazing spec, rough mult, oil), `sakak.wgsl`. Grazing film narrows GGX lobe (`S *= 1−0.85·film`) **only at wide `L·V` angles**. | `tier2` packs one scalar `oil` & `rough` (3 bits oil, 2 bits rough!). `continuum_skin_baker.py` packs one `coat_weight`/`coat_roughness` independent of view/grazing angle. | **MEDIUM-HIGH.** Real forehead/temple/nose edges have micro-oil-film sheen that catches rim/grazing light strongly while looking matte straight-on. |
| **7** | **Dynamic Strain-Coupled Crease Depth, Pore Stretch & Specular Oil** | `deri.wgsl` takes live Green strain `(εuu, εvv, εuv)`: deepens/opens wrinkles (`kirisDer`), stretches pore covariance `olcKov(gF, G0)`, opens crow's feet, increases taut-skin specular/oil (`0.3·ger`). | Both Loft Tier 2 and Continuum Skin Baker are static rest-space bakes (no live strain input wired). | **MEDIUM-HIGH** (critical once Loft animates facial expressions). |
| **8** | **Cylindrical Neck Langer Field + Neck Micro-Features** | `boyunharita.ts` (`BOYUN_YON` unwrapped cylinder `(65·atan2(x, z−z0), y)`), `boyunAg` (3-scale non-repeating parallel folds + cross lines + sparse neck hairs/follicles + V-neck sun-tan border `boyunGunes`). | `tier2` uses `arctan2(x, z)` only for 3–4 macro neck ribbons and boosts `neck` gain; `continuum_skin_baker.py` uses `compute_langer_3d` without V-tan or neck hair/follicles. | **MEDIUM.** Real necks show sun-V boundaries, crepey horizontal bands, and sparse angled follicles/hairs. |
| **9** | **Band-Split Age Blending & Patch-Switch Morphing** | `yasburun.ts` (`kabaRenk`) separates `>8 mm` (linear blend) from `<8 mm` (patch-switch `dYasAg` + `1/√Σw²` variance preservation!). Prevents muddy double-exposure textures and keeps contrast constant at intermediate ages (e.g., age 16, 40, 74). | Not present in Loft's static 2-subject Tier 2 or single-age Continuum brief. | **MEDIUM-HIGH** for any multi-age or phenotype morphing system. |
| **10** | **Continuous Stroke Min-Blending + Raised Shoulders + `ΔL*` Soft Clamp** | `sozluk.ts`/`harita.wgsl` uses **min-blending** for intersecting grooves (no double-dark craters), tapers only unconnected tips, adds bright flanking shoulders (`YOM`), and soft-clamps pigment spots (`NOKTA_SINIR = 12 ΔL*`) with 20% melanin→blood bleed. | `tier2` sums all `atomH`/`atomR` additively without min-blend or soft-clamp, and `continuum_skin_baker.py` sums analytic `folds()`. | **MEDIUM.** Prevents harsh dark X-intersections and unnatural black dots when layering dense creases/spots. |
| **11** | **Broad-Footprint Two-Pass SSS Normal + Energy-Conserving Distant AO** | `deri.wgsl` computes a second `0.45 mm` gradient (`genisPx`/`genisE`) so deep red SSS light sees blurred relief (eliminates bright red fringes around wrinkles!). Distant AO uses `inverseSqrt(1 + Sx + Sy)`. | Not present in Tier 2 bake or `continuum_skin_baker.py` report (CPU proof uses local uniform-irradiance SSS). | **MEDIUM.** Eliminates waxy red halos along sharp wrinkles. |
| **12** | **Non-Additive Neutral Micro-Flake Specular & Clogged Pores** | `disyanak.wgsl`: pale skin flakes reduce melanin & blood alongside brightening (`"altın sim"` / gold-glitter fix). `ortak.wgsl` `dugDolu`: 24% of pores `>0.13 mm` are pale raised sebaceous plugs instead of pits. | `continuum_skin_baker.py` has open pits only (no clogged plugs); `tier2` has random `milia` pigment spots (7.5%) but no raised plug relief. | **LOW-MEDIUM.** Subtle realism boost in macro `<20 cm` shots. |
| **13** | **Practical WGSL Compile-Time & VRAM Tricks** | `gurkisa.wgsl` (looped 4-corner Perlin = **−25% compile time**); `yassapma.ts` tucked into unused rows of `dRenk` layer 1 (0 B extra VRAM); `kulakiz.ts` tucked into 4th quadrant of layer 2; `cizici` dummy 1×1 zero textures avoid shader branches. | Relevant to Loft's `stdlib/` WGSL compile-time & binding limits! | **HIGH practical engineering win.** |

---

## 5. Generalizable Techniques vs. 1-Actor Hardcoded Hacks

### 5.1 100% Generalizable Techniques (Promote to Loft `stdlib/` for ANY Human / Orc / Elf / Creature)

1. **Multi-scale spectral skin decomposition (7 bands)** — macro chromophore B-spline, meso `3–20 mm` warped blotch process (`kizarik`), continuous min-blended crease dictionary (`sozluk`), sparse metric-corrected oriented atoms (`atomH`/`atomR` with `√(σ² + px²/12)` filtering), gap-filled residual under hair/armor/scales, 3D/metric-corrected Voronoi + Poisson pores with clogged plugs (`dugDolu`), and dual-angle oil-film roughness/specular.
2. **3D Point-Cloud Color Lookup (`kulakharita` pattern)** — RBF lookup in 3D rest-space `(x,y,z) → (chromophores)` for high-stretch anatomical parts (ears, horns, elf ear tips, orc tusks/gums, nostrils, claws) where UV distortion exceeds ~1.5×.
3. **Hair/occlusion clean-skin margin fill (`yanharita`) + automatic residual gap fill (`boşluk payı`)** — essential for any character with hair, fur, beards, armor straps, or moss.
4. **Min-blended stroke dictionary with connectivity-aware tip taper (`sozluk.ts`)** — prevents double-deep intersections for wrinkles, scars, bark cracks, stone veins, or orc battle scars.
5. **High-pass / base-layer band split + patch-switch morphing (`kabaRenk` + `dYasAg` + `1/√Σw²`)** — generalizes cleanly to *any* character slider (age, battle-wear, wetness, corruption, fantasy phenotype) so intermediate values never blur or lose RMS contrast.
6. **Soft-clamped pigment accumulation (`NOKTA_SINIR = 12 ΔL*`) & melanin→blood bleed (`NOKTA_KIZIL`)** — prevents crushed black blotches regardless of skin tone (fair, rich dark, green orc, pale elf).
7. **Isotropic-dot anisotropic noise (`yonGur`) & 4-rotation lattice Perlin (`ortak.wgsl` / `gurkisa.wgsl`)** — eliminates fingerprint swirl artifacts on curved faces and cuts WGSL compile times ~25%.
8. **True iterative multi-view distillation architecture** — `0° + 30°` joint inversion, greedy matching pursuit for sparse marks, broad normal-bias decoupling (`yassapma`) to keep shadows out of albedo, and bandpass RMS residual matching (`sqrt(target² − ours²)`).
9. **Dynamic strain-driven crease depth & covariance-warped pore stretching (`kirisDer` + `olcKov`)** — pure continuum mechanics, works on any deformable mesh/tetrahedral tissue.
10. **Pore-anchored sweat (`terH` `r32uint` bit-packed beads + `256²` macro tier), shared `64×80×64` air field (`havaH`), and seam-distance coordinate (`koS`)** — 100% creature/asset-agnostic physics/rendering primitives.
11. **Broad-footprint SSS normal (`genisPx`/`genisE`) + energy-conserving distant AO (`inverseSqrt(1 + Sx + Sy)`) + dual-angle `dry` vs `grazing` specular/film** — universal physically motivated skin shading improvements.
12. **Cylindrical neck/limb unwrapping (`boyunAc`) + 3D spherical-cap/Voronoi relief (`hucre3`/`kulakGoz`)** — zero UV stretch on ears, necks, tails, and horns.

### 5.2 1-Actor Hardcoded Hacks (DO NOT Port to Loft `stdlib/` — Replace with Parametric Fields or Distillation Outputs)

Every item below is hard-wired to *Ediz's single man's UV coordinates, portrait lighting, or Gemini portrait artifacts* and must **never** be copied as code constants into Loft:

- **Hardcoded UV-mm coordinate patches (`400 mm` chart):**
  - `parlak.ts`: `FILM_YER` (14 hardcoded `(x,y,r)` blobs) and `KURU_YER` (8 blobs) — compensating for one studio key light on one nose/temple/cheek.
  - `deri.wgsl`: `KBEN` (5 identity moles with age curves `KBCAP`/`KBGENC`), `KZS`/`KZ` (hardcoded crow's feet cubics), `ALTK` (8 lower-lid quadratics), `KPR` (288 hardcoded closed-eyelid B-spline vectors), `KPAC_SAG/SOL`, `KPKUS_SOL/SAG`, `cocukAlt` (child chin/jaw mask), hardcoded eye-corner shadow circles (`(187.3, 286.5)` and `(29.6, 189.7)`).
  - `yuz90.wgsl`: `KB9SY` / `KB9YU` (fixing a wart-like bump on his right temple from shading-inversion clipping!), `YZSAKY` / `YZSAKR` (fixing two brown hair-shadow blobs on his right temple), `yzOmuz` (fixing streaky shoulder UV), `YSLK` (5 Gaussian blobs fixing one left-cheek mole), `YIS` (3 blobs fixing dark shadows under his chin painted as melanin!), `YKV` (12-point hardcoded right nasolabial fold), `YKS` (erasing a dark vertical stripe beside his fold), `YAMA` (fixing a grey patch on his right chin), `YALP` (forehead powdery-white patch), `YZU` (`(-3.8, -19.4)` asymmetric nose-tip oil cluster), `konYol` (hardcoded ear-cheek curve).
  - `yasboya.ts`: `ISIK_YER` (20+ hardcoded specular patch circles for ages 8 & 24) and `TEN_YER` (25+ hardcoded chromophore patch circles to fix `goz/cocuk_tablo.ts` boundary seams and cheek shadows).
  - `cocukten.wgsl`: `CTY`/`CTR` (36 hardcoded RBF blobs stitching a 10 L* step at the child eye-table edge!), `ctYer` (asymmetric left/right freckle region).
  - `sakak.wgsl`: `SKM`/`SKX` (single right-temple specular patch grid from his portrait).
  - `yanakag.wgsl`: `YAC`/`YAC2`/`YAE1`/`YAE2` (hardcoded 3D cheek-center coordinates for *his* 24yo left cheek) and `sakak24` (hardcoded salmon-stripe & brown-spot fixes on *his* left temple).
  - `iz.wgsl`: `izCep` / `izFav` / `izDelik` (erasing misclassified hair/nostril shadows mistaken for freckles in his 8yo/24yo portraits!), `IKA`/`IKD` (two hardcoded glabella furrows for 24yo).
  - `yaskab.ts`: `KAB_SIL` (erasing relief-inversion artifacts).
  - `yaskatman.ts`: `SAKAK_YOL` (single temple-to-ear shiny track polyline for 90yo).
  - `yasdoksan.ts` / `yasgenc.ts` / `yascil.ts` / `yasburun.ts`: manual atom-deletion boxes fixing artifacts from *his* specific Gemini portraits (sideburn dots, collar boundary, nostril smudges).
- **Per-portrait lighting/color calibration hacks:** `YAS_KAT = [1.2, 1.1, 1.0, 1.1]` (brightness multiplier compensating for 2-layer KM falling short of fair/child chroma — Loft's BioSkin+bilirubin model replaces this), `KPKIR`, `KPKAN`, `KPMEL` age-specific eyelid tints compensating for portrait lighting baked into the open-eye atlas.
- **Unreproducible magic tables:** All 25 raw base64 data files (`ogrenci*.ts`, `yasharita*.ts`, `izler.ts`, `kulakiz.ts`, `yuzcizgi90.ts`, `yaskabarti90.ts`, etc.) belong strictly to one man and cannot be regenerated from the public repo.

---

## 6. Top 5 High-Leverage Next Actions for Loft

1. **Upgrade `tier2_tables/distill_portrait_table.py` from median-patch sampling to true iterative distillation:** Add (a) two-view/exposure-decoupled chromophore inversion with broad normal bias (`yassapma` concept), (b) greedy matching-pursuit atom extraction (instead of sampling Nobody's `kab`/`renk` distributions), and (c) `ortaharita` (`104²` 3–20 mm mottling) + `yanharita` (hair-margin clean-skin extrapolation) + automatic `boşluk payı` gap mask.
2. **Add 3D point-cloud color/mark lookup & 3D micro-relief for ears (and horns/limbs):** Generalize `kulakharita` + `hucre3`/`kulakGoz` into a reusable `stdlib/` module taking any mesh vertex group with high UV stretch (detected automatically from `√metric` anisotropy!).
3. **Add `kizarik` (3-scale warped 2.6/5/10 mm blotches), `dugDolu` (clogged plugs), and min-blended stroke dictionaries (`sozluk`)** to `continuum_skin_baker.py` / Loft `stdlib/materials/` — completely image-free and works for humans, elves, and orcs alike.
4. **Add dual-angle `dry` vs. `grazing` oil-film coat/roughness** + **broad-footprint SSS normal** (`genisPx`) + **energy-conserving distant AO** (`inverseSqrt(1 + Sx + Sy)`) to Loft's OpenPBR skin shader.
5. **Adopt Nobody's engineering hygiene wins in Loft `stdlib/`:** `gurkisa`-style loop-rolled noise to slash WGSL compile times, `r32uint` pore-anchored sweat beads + shared `64×80×64` air field for interactive scenes, and band-split (`kabaRenk`) + variance-preserving patch-switch blending (`dYasAg` / `1/√Σw²`) for any continuous age/wear/phenotype slider.
