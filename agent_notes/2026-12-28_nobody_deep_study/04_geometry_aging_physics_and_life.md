# Nobody Deep Study 04 — Geometry, Sculpting, Continuous Aging, Soft-Tissue Physics & Living Behaviors

**Date:** 2026-12-28  
**Scope (Read-Only Analysis):**  
- `/tmp/ediz_nobody_repo/src/yontu/` (9 files, 747 LOC)  
- `/tmp/ediz_nobody_repo/src/kafes/` (26 files, 760 LOC)  
- `/tmp/ediz_nobody_repo/src/yas/` (16 files, 442 LOC) + cross-module aging hooks in `src/goz/`, `src/doku/`, `src/kil/`  
- `/tmp/ediz_nobody_repo/src/fizik/` (18 files, 1,674 LOC)  
- `/tmp/ediz_nobody_repo/src/huy/` (9 files, 1,148 LOC)  
- `/tmp/ediz_nobody_repo/src/giysi/` (18 files, 967 LOC)  
**Total studied:** 96 files (~5,738 source LOC + compact binary/range-coded tables)  
**Contrasted against:**  
- `/Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier1_geom/` (`build_tier1_geom.py`, `tier1_manifest.json`, `01_tier1_subdiv_sculpt_notes.md`, `05_SIDE_BY_SIDE_REPORT.md`)  
- `/Users/nicholasbardy/git/loft/out/vertical_9_head/02_red_contour_sculpt_loop/` (`red_contour_sculpt.py`, `REPORT.md`)

> [!IMPORTANT]
> **Central Finding:** `Nobody`'s macro photographic realism does **not** come from a single clever shader or higher vertex count alone. It comes from **five tightly coupled architectural choices**: (1) a **purpose-built quad topology** (`2,618` L0 → `165,319` L3 verts) with `142` semi-sharp Catmull–Clark creases around eyelids, lips, alar base, and nostrils; (2) **multi-resolution photo-fitted sculpt deltas** (`hedef`, `govde`, `cukur`, `golge`, `boyun`, `kulak`, `kapak`, `burun`) that carve real cranial/zygomatic/mandibular/neck planes *separately* from fine wrinkles, range-coded into `~110 KB` total; (3) **continuous aging anchored on a de-wrinkled smooth template `S`** rather than on the 58-year-old portrait, with coupled geometry + wrinkle onset + chromophores + hair + eye aging; (4) **template-transferred volumetric VBD soft-tissue physics** paired with **`kivrim.ts` synthetic strain injection** (fixing the classic coarse-mesh wrinkle deficit); and (5) **staggered, biomechanically coupled micro-life** (breathing, VOR, blinks, saccades, gaze limits, 44 procedural micro-behaviors).

---

## 0. Module Inventory & Data Footprint Summary

| Directory | Files | LOC | Primary Role | Key Compact Data Tables |
|---|---:|---:|---|---|
| `src/yontu/` | 9 | 747 | Analytical/SDF head, 280-pt thin-plate spline refinement, local-frame ear, Dual Contouring, clay strokes | Pure code + `adam.ts` / `nokta.ts` |
| `src/kafes/` | 26 | 760 | Named quad cage, Catmull–Clark L0→L3, SDF projection, range coder, layered photo-fitted sculpt deltas | `taban_tablo.ts` (70.3 KB), `hedef_tablo.ts` (52.6 KB), `kulak_tablo.ts` (33.5 KB), `tablo.ts` (26.2 KB), `golge_tablo.ts` (3.5 KB), `burun_tablo.ts` (2.1 KB), `cukur_tablo.ts` (2.1 KB), `boyun_tablo.ts` (2.0 KB), `govde_tablo.ts` (1.9 KB), `kapak_tablo.ts` (0.8 KB), `kulak_ek.ts` (18.8 KB) |
| `src/yas/` | 16 | 442 | Continuous aging `8 → 24 → 58 → 90`: curve remapping, template-anchored shape morphs, GPU morph kernel, affine inverse ray, child/elder polish | `tablo08.ts` (31.7 KB), `tablo24.ts` (35.7 KB), `tablo90.ts` (53.9 KB) |
| `src/fizik/` | 18 | 1,674 | Tet extrusion from L1, GPU VBD solver (`coz.wgsl`), IDW muscle transfer, 28 FACS AUs, dynamic wrinkle buckling (`kivrim.ts`), perfusion (`harita.wgsl`), watch-dog & fuzzing | `sablon_tablo.ts` (11.6 KB, 631 anchors) |
| `src/huy/` | 9 | 1,148 | Deterministic `1/120 s` character life, breathing, pulse, swallowing, 5 temperaments, 44 micro-behaviors, touch/tool reactions | Pure code |
| `src/giysi/` | 18 | 967 | Flat pattern drafting, PBD drape, Leaf–Glaskin knit baker, GPU polar collision map, XPBD cloth, ribana collar, fuzz, wetness | `cocuk.ts` (19.6 KB) |

### Key Turkish → English Identifier Glossary

| Turkish | English | Where Used |
|---|---|---|
| `yontu` / `darbe` / `alan` | sculpture / clay stroke / signed distance field | `src/yontu/` |
| `kafes` / `bolme` / `izdus` / `kosegen` | cage / subdivision / projection / quad diagonal | `src/kafes/` |
| `hedef` / `govde` / `cukur` / `golge` / `boyun` / `kapak` / `kulak` | target / torso / socket-hollow / macro-shading-form / neck / eyelid / ear | `src/kafes/*_tablo.ts` |
| `taban` / `nokta` / `kesit` / `sapma` | base / landmark point / cross-section / asymmetry warp | `src/yontu/` |
| `yas` / `bicim` / `duzle` / `nazik` / `esleme` | age / shape / smooth-polish / gentle-child / affine-mapping | `src/yas/` |
| `fizik` / `coz` / `cikis` / `kivrim` / `kas` / `sablon` / `bekci` | physics / solve / output / crease-buckle / muscle / template / watch-dog | `src/fizik/` |
| `huy` / `mizac` / `isler` / `tepki` / `canli` / `alet` | temperament-life / personality / idle-tasks / reaction / alive / tool | `src/huy/` |
| `giysi` / `kalip` / `oturt` / `orgu` / `kumas` / `hav` / `islak` | garment / pattern / drape-seat / knit / fabric / fuzz / wet | `src/giysi/` |

---

## 1. Geometry & Sculpting (`src/yontu/` + `src/kafes/` — 35 files, 1,507 LOC)

### 1.1 Stage A — Analytical / SDF Head + 280-Point RBF Refinement (`src/yontu/`)

`yontu/` builds the symmetric initial head (`x ≥ 0`, millimeters) from analytical primitives refined by a smooth thin-plate-spline (TPS) correction:

1. **Coarse Implicit Form (`taban.ts:ortuk`, `adam.ts`):**
   - Three oriented ellipsoids: `kafa` (cranium `[0,41,2]`, `r=[77.5,90,99]`), `yuz` (face `[0,-30,22]`, `r=[62,72,76]`), `govde` (torso `[0,-268,-24]`, `r=[190,80,82]`).
   - Three variable-radius tubes: `boyun` (neck column), `sirt` (upper back/trapezius), `kovuk` (clavicular/sternum hollow).
   - Joined with **$C^2$ cubic polynomial smooth-min** (`sdf.ts:3`):
     $$
     \operatorname{smin}(a, b, k) = \min(a, b) - \frac{\max(0,\, k - |a - b|)^3}{6 k^2}
     $$
     Unlike quadratic `smin`, the cubic blend preserves continuous curvature so specular highlights never reveal a seam.

2. **~280-Point Asymmetric-Free Symmetric TPS Refinement (`taban.ts:tabanKur`, `tabanNoktalari`):**
   - Inputs from `adam.ts`: `14` horizontal cross-sections (`kesit`, `y = 112` down to `−150 mm`, deduplicated at `< 6 mm` spacing) + scattered surface points (`nokta`, including anatomical anchors) + `6` zero-pin points (`sifir`) + a grid of shoulder/chest zero pins so the RBF correction vanishes on the torso.
   - **Normal-offset gradient stabilization (`taban.ts:80–83`):** For every active target point `P[i]`, two extra constraints are added at `P[i] ± 14 mm` along the coarse SDF normal `∇g / |∇g|` with the *same* residual value `-g(P[i])` and looser regularization `yum = 0.3` (vs. `0.0015` on frontal face, `0.008` on frontal cross-sections, `0.2–0.4` on cranium/back). This keeps the correction derivative constant across the surface (`|∇f| ≈ 1`).
   - **Symmetric biharmonic kernel (`taban.ts:38–42`):** With scale `U = 1/50`:
     $$
     \phi(p, c) = U^3 \left( \|p - c\|^3 + \|(p_x + c_x, p_y - c_y, p_z - c_z)\|^3 \right) + \text{linear}(1, y, z)
     $$
     Solved via a custom **8-wide blocked symmetric LDLᵀ with diagonal pivoting** (`taban.ts:17–34`) to cut memory traffic by 8×.
   - **Two-stage B-spline baking:** Correction `s` is sampled on an `8 mm` grid (`30×53×36`) only within `|g| ≤ 45 mm`, then combined with `g + boyun` and baked onto a **`4 mm` half-head cubic B-spline grid** (`58×104×70`, `O=[-12,-268,-128]`). Pre-filtered along each axis by solving `(1, 4, 1)/6` tridiagonal systems so runtime evaluation is exact $C^2$ cubic B-spline with analytic gradient!
   - **3-mode finite-difference cache (`sdf.ts:44–49`):** `kip = 0` (value only), `kip = 1` (evaluate value + store tangent plane `S = [x,y,z,d,gx,gy,gz]` + active curve segment index), `kip = 2` (linear extrapolation `dogru` for `≤ 0.1 mm` neighbor FD queries without re-searching curves or splines).

3. **Analytical Face Features (`alan.ts`, `kulak.ts`):**
   - **Nose (`alan.ts:burunKur`):** Cubic-spline bridge height `sirt(y)` and half-width `en(y)` blended with oriented ellipsoids for tip (`uc`), alar domes (`kubbe`), infratip (`alt`), tubes for columella (`kol`), alar rim (`kanat`, `kenar`), filler (`dolgu`), and smooth-subtracted nostril (`delik`) + inner cavity (`ic`).
   - **Eye Socket & Lids (`alan.ts:gozKur`):** Globe `R = 11.6 mm` at `[32.2, 17, 74.6]`, corneal/lid bulge (`tumsek`, `k1` `r=12.78`), carved palpebral fissure between cubic splines `kapakUst(x)` / `kapakAlt(x)`, upper crease tube (`kivrim`), lateral overlap shelf (`kenar`), and lower-lid bag tube (`torba`).
   - **Mouth (`alan.ts:agizKur`):** Upper/lower vermilion cross-sections along `x` (`uy/ur/uz`, `ay/ar/az`) with elliptic-distance lip profile and smooth skin blend `y0 + y1 * smoothstep(4, 18, x)`.
   - **Neck (`alan.ts:boyunKur`):** SCM muscle tubes (`scm`), clavicle tubes (`kopru`), thyroid cartilage ellipsoid (`elma`), trachea tube (`soluk`).
   - **Local-Frame Ear (`yontu/kulak.ts`):** Built in its own orthonormal frame `(U = back, V = up, W = out)` derived from `O=[77,2,-5]`, `V=[0.165,0.955,-0.245]`, `geri=[0.62,0.02,-0.785]`. Layers a carved plate (`levha`), dorsal ridge (`sirt`), lobule (`meme`), base (`kok`), antihelix + superior/inferior crus (`anti`, `bacak`), antitragus (`antit`), helix + crus helicis (`heliks`, `koku`), tragus (`tragus`, `tragusKok`), and smooth-subtracts scapha (`skafa`), triangular fossa (`ucgen`), concha + cymba (`konka`, `simba`, `birles`), ear canal (`agiz`, `delik`), and intertragic notch (`centik`).

4. **Mesh Extraction & Mesh-Independent Clay Strokes (`yontu/ag.ts`, `yontu/darbe.ts`):**
   - `ag.ts:agKur` runs **adaptive octree Dual Contouring / Surface Nets** (using `alan.ts:duzey`: level `0` on ear/nose/mouth/eye, `1` on mid-face/neck, `2` on back/torso) with 2 Newton projections onto `f=0`, exact mirror symmetry, 2 tangential Laplacian relaxation passes, shortest-diagonal quad split, non-manifold pinch splitting, and flipped-triangle repair.
   - `darbe.ts` implements 4 staged procedural clay brushes applied along vertex normals (accelerated by a `5 mm` spatial hash grid):
     - `Sisir` (`'s'`): Gaussian puff/bulge `mm * exp(-1.2 q) * (1 - q/6)^2` (`q = ||Δp/r||^2`).
     - `Oluk` (`'o'`): Groove `-dip * exp(-(u/en)^2)` plus optional asymmetric tissue bulge on the `ref` side `kabart * (1 - exp(-a/cik)) * exp(-(a/sonum)^2) * (1 - (u/uz)^2)^2`.
     - `Kirisik` (`'k'`): Narrow-valley skin fold with dual wandering sine displacement (`titre`), amplitude modulation, and lip bulges on both sides (weighted steeper on the sagging `ref` side).
     - `Dalga` (`'g'`): Rotated 3D Perlin noise at `46, 58, 20, 8 mm` wavelengths, masked out around eye/lip/ear/nostril.
   - `adam.ts:SAPMA` provides an explicit asymmetric TPS warp (`uydurUc`, nose bridge shifted right −3.8 mm, left eye/ear slightly higher, left mouth corner lower, 9 shoulder pins fixed).

### 1.2 Stage B — 70 KB Cubic B-Spline Grid (`src/kafes/taban.ts` + `taban_tablo.ts`)

At runtime, `kafa.ts` **bypasses** the 0.45 s RBF solve by injecting `tabanOku(baytlar(TABAN))` (`taban_tablo.ts` = `70,333` base64 bytes ≈ `52.6 KB` decoded):
- **Grid:** Half-head `58 × 104 × 70` at `H = 4 mm`, `O = [-12, -268, -128]`, storing cubic B-spline coefficients.
- **Two-tier encoding (`kafes/taban.ts:5–33`):**
  1. Coarse `16 mm` grid (`15 × 27 × 19`) quantized at `KQ = 0.25 mm`, delta-coded with **3D Lorenzo predictor** (`Q[i-1] + Q[j-1] + Q[k-1] - Q[i-1,j-1] - Q[i-1,k-1] - Q[j-1,k-1] + Q[i-1,j-1,k-1]`), trilinearly upsampled to `4 mm` (`S`).
  2. Fine residual `Q` quantized at **`IQ = 0.02 mm`** stored *only* inside the narrow band `|S| < 8 mm` (plus a small chin-tip box `i<10, 39<j<52, 47<k<61`), also 3D-Lorenzo delta-coded.
  3. Packed into a variable-length **4-bit nibble stream (`dizi.ts`)**: `0–14` in 1 nibble, `15–269` in 3 nibbles, `270–65535` in 7 nibbles, zig-zag signed mapping.

### 1.3 Stage C — Clean Quad Cage, Semi-Sharp Creases & L0→L3 Subdivision (`kafes/ag.ts`, `bolme.ts`, `izdus.ts`, `kafa.ts`)

`kafes/ag.ts` constructs a **named, artist-clean quad topology** with zero imported mesh:
- Base wrap grid `N = 23` columns × `R = 31` rows per side + crown cap `A = 8` (`t/i/k`).
- Five regions are cut out and replaced with **concentric anatomical edge-loop rings**:
  - `goz` (eye, cols `3..8`, rows `5..9`, **8 rings**: `I2, I1, B, F, P, C, H, S`)
  - `agiz` (mouth, half-block, cols `0..5`, rows `12..18`, **15 rings**: `b2..b1, g4..g1, i3..i1, C, M, V, D1..D3`)
  - `burun` (nose, half-block, **2 rings**: `N0, N1`) → inset `delik` (nostril, **3 rings**: `d3..d1`)
  - `kulak` (ear, cols `13..15`, rows `6..12`, **7 rings**: `K7..K1`)
- **142 semi-sharp Catmull–Clark creases (`ag.ts:44–49`):**
  - Eyelid shelf `goz/F` (`1.0`), posterior lid `goz/B` (`1.0`), upper lid crease `goz/C/1..9` (`0.9`).
  - Vermilion border `agiz/V/0..16` (`0.35`).
  - Alar base `burun/4..7` (`0.6`), nostril rim `delik/d1` (`0.4`).
- **Exact Subdivision Hierarchy (verified by running `kafesKur()` + `bolum()`):**

| Level | Vertices | Quads | Triangles | Semi-Sharp Creases | Role in `Nobody` |
|---|---:|---:|---:|---:|---|
| **L0** | **2,618** | **2,578** | **5,156** | **142** | Control cage (`tablo.ts` base positions + UVs), `hedef` layer 0 |
| **L1** | **10,393** | **10,312** | **20,624** | 0 | **Physics outer skin (`fizik`)**, `golge`/`boyun`/`cukur` layer 0, `kulak` layer 0 |
| **L2** | **41,411** | **41,248** | **82,496** | 0 | Attribute baking (thickness, jaw weight, hair masks), `hedef` crease layer 2, ray proxy (face/ear/mouth) |
| **L3** | **165,319** | **164,992** | **329,984** | 0 | **Final rendered head** (with seam-split UV verts + fixed `kosegen.ts` diagonal table!) |

- **Fast Projection & Skip Mask (`izdus.ts`):** After each `bolum()` Catmull–Clark step, exterior skin vertices project onto the SDF via damped Newton along smoothed exterior-only normals (using `kip=1/2` tangent cache, fallback to gradient descent in tight folds). Inner lids (`goz/I2`), mouth bag, and lip-contact ring (`agiz/C`) are excluded (`pay = 0`) and smoothly follow via Laplace diffusion (`yay`). Crucially, `susBul` skips L2/L3 vertices whose parent quad moved `< ESIK = 0.03 mm` — subdivision already lies on the surface! `ac()` relaxes and re-projects any flipped quads.
- **Frozen Diagonal Table (`kosegen.ts`):** Triangulation diagonals are stored once as run-length-encoded bits so the triangle layout never pops when age/shape changes.
- **Base Cage & UV Table (`tablo.ts`):** `26.2 KB` (`Int16` at `0.01 mm` for half-head L0 + `Uint16` UVs for seam-cut L0).

### 1.4 Stage D — Layered Photo-Fitted Sculpt Deltas (`kafes/hedef.ts` + `*_tablo.ts`) & Range Coder (`kod.ts`)

Instead of baking one giant 165k-vertex mesh, `Nobody` stores **portre-fitted sculpt displacements** as **hierarchical, prediction-coded residual layers** over the smooth symmetric subdivision limit `S`:

| Layer File | Base64 Bytes | Decoded Bytes (approx) | Level(s) & Channel | Quant Step (mm) | Purpose |
|---|---:|---:|---|---:|---|
| `hedef_tablo.ts` | 52,553 | 39,240 | L0(xyz) + L1(xyz) + L2(n) + L3(n) + L3(xyz sparse) | `[0.2, 0.15, 0.055, 0.07, 0.045]` | Primary portrait-fitted head/face shape (`kaba`), normal-space creases (`ince`, modulated by age!), sparse intersection-opening fix (`acma`) + `HEDEF_GOZ` |
| `kulak_tablo.ts` (`KULAK` + `KULAK_YAS`) | 33,527 | 24,852 | L1(xyz) + L2(xyz) + L3(xyz) | `[0.2, 0.12, 0.09]` | Fine photo/shading-solved ear cartilage (`KULAK`: ~9.8 KB) + age ear-interior deltas (`KULAK_YAS`: 8, 24, 90) |
| `kulak_ek.ts` | 18,797 | ~13,800 | L2(xyz) + L3(xyz) | `[0.08, 0.06]` | Age-specific ear tragus/intertragic-notch/upper-helix tweaks for 8, 24, 90 |
| `golge_tablo.ts` | 3,528 | 2,532 | L1(n) | `0.08` | **Macro shading-from-light sculpt:** broad forehead corners, hollow temples, cheek planes, submental jaw! Zero on eye/lip/nostril/ear |
| `burun_tablo.ts` | 2,089 | 1,428 | L2(xyz sparse) | `0.03` | Age-58 nose bridge-to-tip continuity fix (zero outside nose; prevents ball-tip!) |
| `cukur_tablo.ts` | 2,077 | 1,443 | L1(n) + L2(n) | `[0.2, 0.08]` | Eye socket hollow, nasal root & sidewalls from portrait shadow; **projected radially from behind eyeball (`kapakta`)** near eyelids so folded skin layers never self-intersect! |
| `boyun_tablo.ts` | 2,047 | 1,431 | L1(n) + L2(n) | `[0.24, 0.26]` | Neck tendons/SCM, submental fat, larynx, nape below jawline |
| `govde_tablo.ts` | 1,914 | 1,320 | L0(xyz) + L1(xyz) | `[0.4, 0.3]` | Torso, back, shoulders, chest matching generated portraits |
| `kapak_tablo.ts` | 759 | 462 | L0(xyz) | `0.1` | Upper eyelid fold placement (`P, C, H, S` rings) |

- **Total photo-fitted sculpt for age 58:** **`~60 KB` decoded (`~100 KB` with ears across all ages)** for `165,319` vertices!
- **Adaptive Binary Range Coder (`kafes/kod.ts`):** LZMA-style probability table (`16` class bits + `128 = 16×8` sub-bits per context, probability update `+= (2048 - P) >> 4` or `-= P >> 4`). `hedef.ts:katman` computes a causal neighbor-average magnitude context (`g ∈ 0..7` from thresholds `0.05, 0.5, 1.5, 4, 10, 25, 70`), so flat regions cost ~0 bits!
- **Targeted Post-Projection Fixes in `kafa.ts`:**
  - `yanakta` (`hedef.ts:48`): Suppresses 7–15 mm portrait-fit noise on the flat cheek (`|x|-53`, `y+40`) that otherwise reads as vertical corduroy under grazing light.
  - `omuzda` (`hedef.ts:50`): Suppresses old crease residuals over clavicle/shoulder.
  - `delikKay` (`kafa.ts:105`): Raises the front nostril rim `+1.5 mm` in age 58 (`0` at 8, `0.85×` at 24, `0.7×` at 90) because horizontal rings hid 2/3 of the opening at −15° tilt.
  - `kapakAc` (`kafa.ts:99`): Enforces **`≥ 0.3 mm` clearance** over the corneal-aware eye profile `gozYuzey(φ)` after all sculpt & asymmetry deltas.
  - `HEDEF_GOZ`: Left `[32.403, 16.502, 74.472]`, Right `[-31.392, 15.216, 74.696]` mm (asymmetric!).

---

## 2. Continuous Aging (`src/yas/` — 16 files, 442 LOC + Cross-Module Hooks)

### 2.1 Keyframe Blending & Perceptual Remapping (`src/yas/yas.ts`)

Four measured/sculpted keyframes: `ANAHTAR = [8, 24, 58, 90]`, with `58` as the zero-cost identity baseline (`w = [0, 0, 1, 0]`).
- **Piecewise $C^1$ ramp with skew (`yas.ts:9–14`):** Between consecutive keyframes, `u` is warped by `u + YATIR[i] * u * (1 - u)` (`YATIR = [0.12, 0, 0.28]`) so growth spreads across ages 10–19 and 70 reads as 70 instead of 64, then shaped by a linear-middle quadratic-end ramp (`RAMPA = 0.16`, zero slope at endpoints so keyframes feel softly "detented" without stalling).
- **Perceptual UI mapping (`OKUNUR`, `yas.ts:16`):** Hermite spline remaps slider age `18 → 16.3`, `42 → 40.5` (fixing ages that looked too old while preserving exact keyframes `8, 24, 58, 90`).
- **Master Scalar Table (`SAYI`, `yas.ts:20`):**

| Parameter | Meaning | Age 8 | Age 24 | Age 58 | Age 90 |
|---|---|---:|---:|---:|---:|
| `kirisik` | Wrinkle/fold/bag depth multiplier | `0` | `0.1` | `1` | `1.6` |
| `sarkma` | Soft-tissue downward sag | `0` | `0.08` | `1` | `2.2` |
| `boy` | Global head scale (also scales physics `u`) | `0.9` | `1` | `1` | `1` |
| `goz_ara` | Interpupillary distance (mm) | `57.9` | `63.8` | `63.8` | `63.8` |
| `tutus` | Grab-force multiplier (gentle on child) | `0.4` | `1` | `1` | `0.9` |
| `donus` | Soft-tissue rebound damping (elastic vs. loose) | `0.6` | `0.85` | `1` | `6` |
| `kapak` | Upper eyelid droop (mm; negative = wider eye) | `−1.6` | `0` | `0` | `+1` |

### 2.2 Template-Anchored Shape Deltas (`src/yas/bicim.ts`, `tablo08/24/90.ts`)

> [!TIP]
> **Critical Architectural Choice:** Ages `8`, `24`, and `90` are **not** stored as deltas from age `58`. Their tables (`tablo08.ts` 31.7 KB, `tablo24.ts` 35.7 KB, `tablo90.ts` 53.9 KB) are anchored to the **smooth, wrinkle-free symmetric template `S`** (`U` at L1 + `ayr` fine detail masked out on face/lids/lips via `ayir`). That guarantees 58-year-old nasolabial creases and eyelid hoods **never bleed through** onto child or young-adult faces!

- **4-level mixed-frame encoding (`bicim.ts:39–46`):**
  - L0 & L1: world-space `(x, y, z)` offsets (skull growth, jaw length, ear/nose lengthening, neck droop).
  - L2: **local surface frame `(N, T₁, T₂)`** (`cati`) with tangential step `YATAY = 2.5×` coarser than normal step.
  - L3: **normal-only** scalar displacement (faded smoothly near the child collar `g8` so no step appears at the neckline).
- **Body / Collar Pinning (`BEDEN`, `yas.ts:22`):** Below the neckline curve `yakaAlti(y, z)` (nape `y=-120`, front `y=-188`), every age blends into scaled-and-shifted age-58 torso (`olcek`: `[0.73,0.8,0.77]` at 8, `[0.95,0.95,0.95]` at 24, `1` at 58/90; `kay`: `+13mm` y at 8, `+16mm` y at 90) so the t-shirt fits seamlessly across the whole slider!
- **Per-age targeted geometry polish:**
  - `boyun8.ts`: +2.5 mm SCM neck fill + 31×31 B-spline patch smoothing a sharp ridge near the child's collarbone.
  - `yanak8.ts`: 12×10 cubic B-spline inward cheek taper (up to 4.5 mm at `z=38..46`) because the child's temple-to-cheek read as a flat board.
  - `dudak90.ts`: Pulls elder's upper inner-lip surface back behind the vermilion edge (fixing a 2.5 mm² dark hole).
  - `duzle.ts`: Taubin + Laplacian region polish for age 8 (jaw-neck seam) and age 90 (softening "crumpled foil" neck folds, carving two explicit hanging platysma neck curtains `PERDE` of height `4.6 / 2.6 mm`, deepening right nasolabial fold `KIV90` `2.0 mm`, smoothing shoulder/temple ridges).
  - `kulak_yas.ts` + `kulak_ek.ts`: Keeps ear cartilage fold structure identical across ages while scaling ear size/depth (`KULAK_YAS`) and adjusting tragus/notch/helix corner (`KULAK_EK`).
- **Live GPU Morphing & Inverse Ray Mapping (`yas/kart.ts`, `yas/esleme.ts`, `yas/canli.ts`):**
  - Physics **always** solves in age-58 space! `YasKart` runs one compute shader per frame:
    $$
    p_{\text{age}} = p_{58} + w_8 \Delta_8 + w_{24} \Delta_{24} + w_{90} \Delta_{90} + \text{boy} \cdot (p_{\text{phys}} - p_{58})
    $$
    (zero passes when `yas === 58`!).
  - `YasEsleme` blends least-squares 3×4 affine fits (`hazir.ts:uydur`) to transform pointer rays back into 58-space (refined by 3 CPU triangle-projection iterations in `canli.ts:duzelt`).
  - `nazik.ts`: Below age 18 (`smoothstep(18→14)`), converts grabs/pokes into gentle petting, zeroes frowning/angry muscles (`SUSAN`), and maintains a subtle cheerful rest smile (`DINGIN = 0.24`).

### 2.3 Cross-Module Aging Hooks (Skin, Hair, Eyes, Soft Tissue)

- **Skin Chromophores & Wrinkle Onset (`src/doku/deri.wgsl:175–186`):**
  - Every UV texel carries a **wrinkle onset age** `bas = s8.x` (packed channel 8). Crease gain smoothly activates as the slider passes `bas`:
    $$
    y_{\text{Kir}} = \min\!\left(1.5 + 0.4 w_{90},\; \frac{\operatorname{smoothstep}(\text{bas}-0.04,\; \text{bas}+0.22,\; \text{yas}/100)}{\max(0.05,\; \operatorname{smoothstep}(\text{bas}-0.04,\; \text{bas}+0.22,\; 0.58))}\right)
    $$
  - Youthful detail attenuation (`GENC_LEKE`) compresses age-58 mottling toward its `4.7 mm` spatial mean while keeping moles/lips (`s8.z`).
  - Age-90 adds procedural micro-paper/crepe lines (`yKag`, `yKap`), age-spot mottling (`dYasBenek`), and darkens crack bottoms (`lk += (0.24, 0.15, 0) * c9 * yKap`) where subsurface scattering washes out fine geometric slope.
- **Hair Greying, Recession & Density (`src/kil/yas.ts`):**
  - Explicit per-age hairline curves (`FAV8` child sideburns, `ON24` / `SAKAK24` / `SAKAK24S` young-adult forehead & temple edge) smoothly driving both strand visibility and under-hair scalp tint (`sakakIcJ`).
  - `GENC`: `285` strands/cm², length `7.6 mm`, Ø `50 µm` + `TEKTEL` `56`/cm² distinct hero strands.
  - `GENCSAKAL`: short crisp stubble (`0.45–1.15 mm`, Ø `46 µm`, `7%` long `1.3 mm`).
  - `YASLITEL`: age-90 crown thins to `11` curled white strands/cm² (`25%` 6–11 mm upright, rest short comma/fuzz hairs; `50%` dark).
- **Eye Aging (`src/goz/kisilik.ts:24–27`, `goz.wgsl:225–268`, `bakis.ts:36`):**
  - **Sclera yellowing:** Smoothly interpolates linear RGB center `ak` from `[0.625,0.578,0.562]` (child) → `[0.525,0.466,0.412]` (58) → `[0.620,0.500,0.425]` (90), corner `akKose` from `[0.635,0.555,0.520]` → `[0.452,0.300,0.205]`, modulated by procedural soft vessel/yellowing map `gzDamar2.a`.
  - **Arcus senilis (corneal lipid ring):** `akKose.w = 0.50 * smoothstep(42, 82, yas) * (1 - 0.45 * w90)` with full-circumference factor `limbus.y = smoothstep(60, 76, yas)`; rendered at radius `r ∈ [4.55, 5.78] mm` stronger at top/bottom poles.
  - **Limbal ring & iris saturation:** Young eyes keep sharper, darker limbal ring; `iris.doygun` scales `[0.74, 0.80, 1.0, 0.70]`.
  - **Pupil constriction (`bakis.ts:36`):** Modified Watson–Yellott luminance–age law `D0 + (yas - 28.58)*(0.02132 - 0.009562*D0)` + portrait-calibrated corrections (`4.0 → 3.9 → 3.7 mm`).
  - **Soft-tissue physics aging (`fizik/denetim.ts:YASET`):** Tissue rebound slows dramatically (`don`: `[26 ms, 28 ms, 0, 170 ms]`), head-shake jiggle increases (`sallan`: `[0.85, 1, 1, 2.4]`), skin blanching weakens and refills slower (`beyaz`: `[1.1, 1, 1, 0.6]`, `dolma`: `[0.65, 0.8, 1, 1.9]`).

---

## 3. Soft-Tissue VBD Physics & Dynamic Wrinkle Buckling (`src/fizik/` — 18 files, 1,674 LOC)

### 3.1 Volumetric Tetrahedral Mesh (`fizik/ag.ts`)

Extruded directly inward from **L1** (`10,393` verts, `20,624` tris) along smoothed inward normals:
- **Thickness = `min(region_cap, 0.94 * max_inscribed_sphere_radius)`** (`ag.ts:104–112`), using `r = min |x - q|² / (2 n·(x - q))` against opposite-facing fine proxy vertices (`tip = 2` for thin structures: ear, lip, lid, nostril wing, cheek-to-mouth; `tip = 1` anchored to skull bone).
- **1 to 3 layers** (`< 6.8 mm` → 1, `< 14.5 mm` → 2, else 3), prisms split consistently into 3 tetrahedra each (canonical `~51,855` tets in production mesh; exact count depends on active vertex mask, Morton-sorted for cache coherence).
- **12 anatomical materials (`MAL`, `ag.ts:10–13`):** `[E (Pa), ν, ρ (kg/m³), η (Pa·s)]`:
  - `yag` (fat): `[2500, 0.45, 930, 2.5]`, `kas`: `[6000, 0.45, 1050, 2]`, `cigneme` (masseter): `[12000, 0.45, 1060, 8]`, `alin` (forehead): `[6000, 0.45, 1000, 5]`, `kapak` (lid): `[3500, 0.45, 1000, 3]`, `boyun`: `[4000, 0.45, 1000, 5]`, `burun`: `[11000, 0.43, 1050, 4]`, `kanat` (alar): `[22000, 0.42, 1100, 12]`, `kulak` (ear cartilage): `[70000, 0.40, 1100, 32]`, `meme` (ear lobe): `[2000, 0.45, 1000, 10]`, `dudak`: `[6000, 0.45, 1000, 3]`, `cene`: `[5500, 0.45, 1000, 5]`.
  - Tiny tets `< 0.3e-9 m³` (eye/mouth corners) get `4×–20×` stiffness boost to prevent collapse against neighbors.
- **Mid-surface stitching (`es`):** Opposite faces of thin structures (ears, lips, eyelids, nostril wings) bind barycentrically to their nearest opposing mid-surface triangle (`esK ≤ 600 N/m`).
- **Bone springs (`kn`, `kt`):** Very low tangential stiffness on forehead/scalp (`1.5 N/m`) and cheek (`7–9 N/m`) vs. `200 N/m` at zygomatic & mandibular retaining ligaments (`BAG`, `ag.ts:183`).
- **Fung-hardening skin membrane (`basvuru.ts:13–15`):** Surface edge springs soften to `0.15×` under compression (allowing wrinkling!) and stiffen exponentially for `λ > 1.15` (`exp(14*(λ - 1.15))`, capped at `exp(4)`).
- **Graph coloring (`boya`, `ag.ts:44–53`):** Greedy largest-degree-first + tabu local search compresses conflicts **10 → 7 colors** (~10 µs/color on GPU).

### 3.2 GPU Vertex Block Descent (VBD) Solver (`fizik/coz.wgsl`, `kur.ts`, `denetim.ts`)

- **Fixed substep:** `h = 1/480 s`, `tur = 4` sweeps/substep (`2` when idle > 0.8 s, keeping full `4` on `hassas` lip/lid vertices).
- **Parallelism:** Only ~1,600 vertices per color, so `coz.wgsl` assigns **`KOL = 8` threads per vertex** (`8` vertices/workgroup of 64) reducing force `f`, 3×3 Hessian `(hd, ho)`, and `min J` in workgroup memory before an analytic 3×3 Cramer solve!
- **Constitutive & stability guards:**
  - Neo-Hookean-like energy with **compression stiffening** `μ *= 1 + 9*clamp((0.4-J)/0.4, 0, 1)` and `λ *= 1 + 12*clamp((0.3-J)/0.3, 0, 1.5)²` (`EZIK = 12`).
  - **Exact linear inversion guard:** Since `J` is linear in a single vertex's displacement `dx`, each thread computes the exact step fraction keeping `J ≥ J_TABAN = 0.1`!
  - Velocity damping via Kelvin–Voigt `(η/h)(F − F^t)g` + velocity clamp `3 m/s` + runaway teleport back to equilibrium `KACAK = 0.045 m`.
  - **Watch-dog (`bekci.wgsl`):** Async GPU readback every `0.2 s` checks non-finite or escaped nodes (`> 80 mm`) and smoothly resets (`TOPARLA`) if triggered.
- **Pre-solved Equilibrium Fields (`ALAN_N = 47`, `kur.ts:alanKur`):** At startup (incrementally between frames), the GPU runs Chebyshev-accelerated quasi-static solves (`400` sweeps, `ρ = 0.985`) for all `2×22` muscle channels + `3` jaw angles (`10°, 20°, 30°`), storing half-float displacement + anchor springs! During runtime, live expressions shift the frame cleanly (`kay`) so the dynamic solver only resolves residual inertia, collisions, and user interaction — enabling silky-smooth `480 Hz` expressions even with only 2–4 sweeps!
- **Rich Contacts (`hazirla`):** Corneal-aware eyeball spheres, upper/lower elliptic dental arch (`DIS: 36×43.5 mm`, rotating with jaw), dynamic lip-to-lip contact + wet suction seal (`MUHUR_PA = 150 Pa`), intra-oral cheek pressure (up to `6000 Pa`), pinch-fold profile (`kat`), SMAS cheek-to-mouth-corner tether (`ZARBAG`), ear-root hinge (`MENTESE`), obstacle-aware sliding push field (`itmeAlan`), and blow-dryer traveling wave pressure (`DALGA = 26 mm`).

### 3.3 Automatic Muscle Transfer & 28 FACS Action Units (`sablon.ts`, `kas.ts`, `au.ts`)

- **Template-space transfer (`sablon.ts`, `sablon_tablo.ts`):** All muscle paths and pull points live in immutable template-space millimeters. Given *any* reshaped head sharing vertex order, `631` sparse vertex anchors (`CAPA`) warp queries smoothly via **inverse-distance⁶ IDW**:
  $$
  w_j = \frac{1}{\left(\|x - A_j\|^2 + 6\right)^3}
  $$
  Zero re-rigging when changing shape/age!
- **23 Muscles (`kas.ts`):**
  - `17` volumetric fiber muscles (`TEMEL`: frontalis medial/lateral, corrugator, procerus, orbicularis oculi outer/lid, levator labii alaeque nasi, levator labii, zygomaticus major, buccinator/dimple, depressor anguli, depressor labii, mentalis, orbicularis oris outer/inner, risorius, nasalis). Active fiber stiffness ramps via `kasSertlik(e) = 0.08 + 0.92 * min(1, 2.5*e)`.
  - `6` tether-only muscles (`EK`: lip funnel, press, suck/in, platysma neck, larynx/swallow, cheek puff).
  - **Hybrid drive:** Pure fiber contraction only moved corners ~8 mm and crushed thin corner tets; `CEK` adds soft tissue-attachment springs along realistic paths, while `YAYIK` drives entire lips analytically (preventing lumpy pucker/smile deformation!) and `agizCek` shapes the jaw-open lip ellipse.
- **28 FACS AUs (`au.ts`):** `1, 2, 4, 5, 6, 7, 9, 10, 12, 14, 15, 16, 17, 18, 20, 21, 22, 23, 24, 25, 26, 27, 28, 30, 32, 33, 34, 38, 43, 45, 46, 80` + **`23` named `MIMIK` presets** fitted directly to portrait optical flow (`0.2–1.5 mm` median error across 20 landmarks — comments note hand-authored FACS weights had been **2–3× too strong**, moving corners 14 mm!).

### 3.4 Dynamic Expression-Driven Wrinkle Buckling (`kivrim.ts`, `cikis.ts`, `cikis.wgsl`, `harita.wgsl`)

This is one of `Nobody`'s highest-impact secrets — **four complementary mechanisms** make dynamic skin fold like real flesh instead of rubber:

1. **Multi-resolution Detail Transport + Area-Strain Wrinkle Gain (`cikis.wgsl:135–140`):**
   - Each L3 vertex stores its rest displacement over the smoothed L1 Catmull–Clark limit (`k.kab`).
   - L1 deformation gradient `F` is interpolated to L3, and `k.kab` is rotated/stretched by `F` while modulated by local **area ratio `A = det(F)`**:
     $$
     \operatorname{kirisik}(A, w, \text{cek}) = 1 + w \left( 7 (1 - \text{cek}) \operatorname{clamp}(0.97 - A, 0, 0.3) - 1.6 \operatorname{clamp}(A - 1.03, 0, 0.35) - 0.6 \cdot \text{cek} \right)
     $$
     Compression deepens sculpted creases by up to `+210%` (`KIR = 7`); stretching irons them out (`-56%`). Pulls (`cek`) suppress sharpening so taut stretched skin doesn't crease sharply!
2. **Analytic Expression Fold Shelves (`kivrim.ts`, `cikis.wgsl:58–114`):**
   - Coarse 5 mm physics spreads cheek displacement smoothly; real skin **buckles sharply along a line**.
   - `olukKur`: Explicit **asymmetric nasolabial fold shelf** (`OLGUN` for 58/90, `KAT` for 8/24 — flat on the lip side, sharp convex roll-up on the cheek side, because a symmetric Gaussian dip disappeared on the key-lit side!).
   - `OKAZ` / `GKAZ` / `yanakCizgi`: Age-appropriate radiating crow's-feet fans and laugh cheek lines.
   - `gulKat` (`GK`, 24 `vec4f` entries): Under-eye smile rolls (2 for age 8, 3 for age 24, 3/2 for age 58; currently gated by `gozKat* = 0` after a blind test showed them reading slightly older/rubbery).
   - `sikKat`: Age-24 glabella/nasal-root scrunch folds during squinting/blowing.
   - `cekKivrim` & `fonSirt`: 5 radiating pinch-fan wrinkles (`30–48 mm` long) + 4 randomized blow-dryer traveling skin ridges!
   - **Lip & nostril corrections (`dudakDuz`, `koseDuz`, `kanatKapa`):** Age-specific smile lip thinning/contour and alar-base sealing so smiling doesn't expose a sharp "C" gap beside the nose.
3. **Synthetic Strain Injection (`sikisKur` + `sikisPay`, `kivrim.ts:103–118`):**
   - **Brilliantly solves the coarse-mesh strain deficit:** The ~5 mm tet mesh only reaches `ε ≈ −0.04` on a surprised forehead and `0` in crow's feet, whereas the skin shader's wrinkle normal map activates past `−0.02`.
   - `sikisKur` pre-bakes 4 region weights + UV-tangent-space principal directions (`4×8 bit` each: **forehead, glabella, crow's feet, nasal bridge**). At runtime `sikisPay` injects the missing Green–Lagrange compressive tensor `ek` into the `512²` GPU strain map (`gerinimH`) driven directly by muscle activity!
   - `sinirla` (`cikis.wgsl:120`) applies a soft exponential cap `L * (1 - exp(-x/L))` on peak compression so stacked expressions never drive wrinkle maps into black tears.
4. **Live Capillary Blood Perfusion & Blanching (`harita.wgsl`, `isikan.ts`):**
   - Every frame, `gerinimH` (`εuu, εvv, εuv, pressure_kPa`) feeds a `512²` GPU PDE state texture `kanH = (b/b0, oxy, dent_mm, oxygen_debt_q)`:
     - Pressure blanches capillaries `kap = 0.15 + 0.85 / (1 + (p/4.5)²)`.
     - Stretch thins redness gently **`b ∝ A^(-0.5)`** (noting `1/A` turned pulled cheeks jaundiced/yellow!).
     - Oxygen debt `q` drives **reactive hyperemia** (redness rebound after releasing a pinch!) with `D = 0.5 mm²/s` lateral diffusion.
     - `isikan.ts` adds temperature-driven regional nose/cheek flushing and forehead/lip paling.

---

## 4. Living Micro-Behaviors & Procedural Cloth (`src/huy/` + `src/giysi/` — 27 files, 2,115 LOC)

### 4.1 Living Micro-Behaviors (`src/huy/` — 9 files, 1,148 LOC)

- **Fixed-step determinism (`canli.ts`, `huy.ts`):** Always steps internally at `1/120 s` and linearly interpolates output to render frame rate (`60 / 120 / 144 Hz` produce identical curves!).
- **Channel & Staggered Timing Architecture (`kanal.ts`, `isler.ts`):**
  - `34` bilateral muscle channels + `21` control channels (jaw, jaw-lateral, intra-oral pressure, lids, head 6-DOF, shoulders, larynx/swallow, tongue, chest laugh-impulse, gaze).
  - Every channel passes through a **critical-damped 2nd-order filter (`Suzgec`)** with physiological velocity clamps (`6/s` muscles, `20/s` upper lid, `120°/s` head).
  - **Three-layer emotional stagger (`isler.ts:kat`, `huy.ts:BIRAK`):** Onset fires **eyes → brows (+45 ms) → mouth (+95 ms)**; offset releases **eyes/brows first → mouth (+70 ms) → jaw (+100 ms) → head last**. Surprises reverse it: brows lead by 200 ms.
  - **No dead holds:** Held expressions oscillate via slow `0.3–1 Hz` Perlin/Gez waves (`dalga`, ±6.5%), and bilateral muscles carry `20–40 ms` / `8–18%` asymmetry.
- **Autonomic & Biomechanical Coupling (`canli.ts`, `huy.ts`, `govde.ts`):**
  - **Breathing:** 4-phase cycle (inhale → hold → exhale `u^0.72` → pause) driving shoulders (`4.4 mm`), chest (`3.5 mm`), head lift (`0.6 mm`) / pitch (`0.18°`), and **nostril flare** (`kanat_acan`).
  - **Pulse:** `64–90 bpm` subtle neck/head micro-pulse (`0.05 mm`).
  - **VOR & Gaze Limits (`canli.ts:GOZ_SINIR`):** Automatic vestibulo-ocular counter-rotation, soft gaze clamp (eyes stop at `±10..18°` instead of pinning iris into corners!), 4-pole low-pass head follow (`Agir`), and torso lag (`govde.ts`, `ω=3.7 rad/s`).
  - **Micro-saccades, pupil & blinks (`bakis.ts`, `canli.ts`):** Gaze hops across eyes–eyes–mouth triangle (`UCGEN`), blinking couples orbicularis activation (`0.3`), suppresses blinks at laugh peaks, slows lid reopening with age (`kapakSon = 0.18 s` at 90), and elevates upper lid with lateral gaze (`kapakYan`).
  - **Laugh chest impulses (`isler.ts:sars`):** `4.5–5.5 Hz` diaphragm bursts shake jaw, cheeks, head pitch, shoulders, and torso directly (bypassing the slow head filter).
  - **Temperament & Repertoire (`mizac.ts`, `isler.ts`, `tepki.ts`, `alet.ts`):** `5` temperaments (`HUYSUZ`, `MERAKLI`, `COCUK`, `GENC`, `YASLI`) + continuous `YAS_HUY` blending; **`44` procedural micro-behaviors** (`22` idle: cheek-bite, nose-scrunch, sniff, brow-raise, jaw-shift, shoulder-roll, sigh, daydream-smile, look-around, yawn-swallow, pout, neck-stretch, swallow, squint, hum, eye-roll, itch, chew-lip, huff, tilt-head, doze; `4` recovery; `6` annoyance reactions; `12` tool/micro: water splash, sneeze, greet, giggle, shiver, etc.); and `9` region-specific touch/grab reactions (`tepki.ts`).

### 4.2 Procedural Woven Collar & Cloth (`src/giysi/` — 18 files, 967 LOC)

- **Flat Pattern + Multi-Res Drape (`kalip.ts`, `oturt.ts`, `dik.ts`):** Real men's L t-shirt measurements (`19.7 cm` collar width, `11.1 cm` front drop, `2.5 cm` back drop) on a `160 × 37` grid (`4` ribana collar rows), seeded with wear stretch & creases, draped over the neck/shoulders in `4→2→1` coarse-to-fine PBD passes (`~0.3 s` CPU).
- **Live GPU Body Map & XPBD Cloth (`kumas.wgsl`):** Renders the animated torso/neck into a polar spherical heightfield (`deriR`) every frame, blends with analytic continuation (`devam`) + breathing expansion, and runs XPBD with `12` structural/shear/bend neighbors + **ribana collar bending stiffness** (`±6`-column smoothing preventing neck tendon steps) + friction + blow-dryer traveling wave ripples.
- **Parametric Leaf–Glaskin Knit Textures (`orgu.wgsl`):** Evaluates actual 3D twisted yarn loops (`x = θ·W/2π + a·sin 2θ`, `y = -H·cos θ`, `z = -d·cos 2θ`) into `256²` mipmapped height/normal/AO + **tangent-covariance** maps (`e², cos 2α, sin 2α`) so distant knit smoothly converts to anisotropic roughness with zero aliasing!
- **Surface Craft (`giysi.wgsl`, `hav.wgsl`, `islak.wgsl`, `temas.wgsl`):** Double-needle stitching (`2.9 mm` stitch capsules + needle holes + twisted thread), collar gathering pleats, garment fading & pilling, Marschner-shaded loose cotton **fuzz & stray white hairs** (`hav.wgsl`), dynamic fabric wetness darkening/specular shift, and collar-skin contact AO ribbon (`temas.wgsl`).

---

## 5. Direct Contrast vs. Loft GNM + Tier 1 Pyramid (`tier1_geom/` & `red_contour_sculpt_loop`)

| Dimension | `Nobody` (`yontu` + `kafes` + `yas` + `fizik`) | Loft Current (`red_contour_sculpt_loop` + `tier1_geom`) | Gap / Impact |
|---|---|---|---|
| **Base Topology** | Custom `2,618`-vert quad cage, concentric loops, **`142` semi-sharp creases** (lids, lips, alar, nostrils) | GNM v4 `17,821`-vert quad mesh (`35,324` tris), generic topology, no semi-sharp creases | Medium: GNM is much denser at L0 (`6.8×`) with full oral/eye rigs, **but** lacks explicit crease tags on CC subdivision |
| **Final Render Mesh** | **L3: `165,319` verts / `329,984` tris** | **Tier 1 (`1×` CC): `70,956` verts / `141,296` tris** | Moderate: Tier 1 has `2.3×` fewer tris; main gap is *what* is sculpted, not raw tri count! |
| **Macro Bone / Form Sculpt** | **Dedicated `hedef` + `golge` (temple/cheek/jaw) + `cukur` (socket/nose) + `boyun` (neck) + `burun` layers** fitted to portraits & shading (~60 KB) | `red_contour_sculpt.py`: 170 PCA identity modes + 22/12 mm Laplacian-regularized **chamfer outline fit** (zero true 3/4 or profile photo for Elba!). Subject 1 uses `−0.48×` Elba PCA + 12 manual tweaks | **HUGE (`+1.0–1.5` realism!):** Root cause of "baby-cheeked" look! |
| **Meso-Scale Relief Peak** | Full mm-scale structural planes (e.g., `KIV90` 2 mm fold, `PERDE` 4.6 mm neck drapes, radial lid hollowing) | `Tier1SculptDelta`: peaked at `0.66–1.56 mm` (`0.0035 mm` quantized RMSE, `145.75 KiB`), mostly **additive surface strokes** on soft base | **HIGH:** Creases sit *on top of* rounded young cheeks/jaw instead of carving planes beneath them |
| **Expression Rig** | 28 FACS AUs + 23 muscles + 51.8k-tet VBD GPU solver (single male identity, 4 ages) | **383 GNM expression basis modes + 253 multi-race identity modes!** (currently only `smile` & `blink` wired in Tier 1) | **Loft Advantage:** Massively broader identity & expression generality! |
| **Dynamic Wrinkle Buckling** | Area-strain `kirisik(A)` + **synthetic strain injection (`sikisKur`/`sikisPay`)** + analytic fold shelves (`OLGUN`/`KAT`/`OKAZ`) + capillary blanching (`harita.wgsl`) | Static scalar `strain_smile` baked per vertex (`tanh(5.5*(0.7 log λ_min + 0.3 log λ_max))`); no synthetic strain deficit fix or dynamic fold shelves | **HIGH:** Expressions won't dynamically buckle/blanch realistically yet |
| **Continuous Aging** | `8 → 24 → 58 → 90` **anchored on wrinkle-free template `S`**, coupled shape + onset-age `yKir` + chromophores + hair + eye aging | Discrete Subject 0 / Subject 1 static bakes only | **HIGH:** Enables infinite age diversity cleanly without wrinkle ghosting |
| **Living Behaviors & Cloth** | `1/120 s` staggered life, 44 micro-behaviors, VOR, pupil law, XPBD Leaf–Glaskin t-shirt | Static head / camera orbit only | Medium-High for video/interactive showcase |

### Why `Nobody`'s Silhouette Reads `9.5/10` While GNM + Procedural Tier 1 Reads "Baby-Cheeked"

1. **Over-smoothed GNM identity prior:** Fitting weak-perspective front-ish contours (`2.3°–13.1°` yaw only in `elba_target_contours`) with a high-regularization biharmonic Laplacian penalty (`penalty = 0.86`, `13.0` on identity) averages out bony landmarks — temple concavity, zygomatic arch overhang, buccal hollow, sharp mandibular ramus/gonion angle, and tight submental plane. The result looks inflated and youthful regardless of wrinkles!
2. **Wrinkles painted *on* a young skull:** In `tier_pyramid_v1`, Subject 1 got mature forehead creases and crow's feet from Tier 2, plus ~1 mm additive surface lines in Tier 1, **while keeping rounded lower cheeks, soft jawline, and rounded nose tip**. The human visual system immediately detects the mismatch ("old forehead on a 25-year-old cheek").
3. **Missing `golge` + `cukur` shading-from-light sculpt:** `Nobody` didn't stop at silhouette chamfers — it added three dedicated *interior* normal-space sculpt tables (`golge_tablo`, `cukur_tablo`, `boyun_tablo`, total **only `5.4 KB` decoded!**) specifically solved from shading/shadow cues under controlled light, plus `burun_tablo` (`1.4 KB`) to keep the nose bridge from melting into a ball!
4. **No orbital-back radial lid deformation (`kapakta`):** Pushing eyelids purely along local vertex normals collapses folded lid creases; `Nobody`'s radial-from-behind-globe projection preserves sharp upper-lid shelves and tear troughs cleanly.
5. **Coarse-mesh strain deficit:** Without `sikisKur` synthetic strain injection, subtle smiles/frowns don't trigger deep enough dynamic skin buckling or capillary redness/blanching.

---

## 6. Concrete Upgrade Design for Loft GNM Tier 0 + Tier 1 Pyramid (`0 LOC` in `crates/`)

Goal: **Capture `Nobody`'s `9.5/10` macro skull/plane/age/wrinkle realism while preserving GNM's 383 expressions, 253 multi-race identities, and Loft's pure-`stdlib/` zero-Rust-bloat architecture.**

### 6.1 Upgrade 1 — Add `hedef`-Style Macro Bone / Plane / Gauntness Sculpt Layer to Tier 1

Split `Tier1SculptDelta` (currently 149 KB single int8 triple) into **two semantically distinct, independently controllable compact layers** over GNM Tier 0's smooth Catmull–Clark limit:

1. **Macro Form Layer (`Tier1Macro.bin`, ~20–40 KB/head, L0→L1):**
   - Author/solve **orthogonal bone & fat-pad plane deltas** (inspired by `golge_tablo` + `cukur_tablo` + `boyun_tablo` + `burun_tablo`):
     - Temporal fossa hollowing (behind lateral orbital rim).
     - Zygomatic arch ridge + sub-zygomatic buccal plane cut (breaks the baby-cheek silhouette!).
     - Mandibular angle (`gonion`) sharpening + clean submental shelf.
     - Orbital hollowing using **`Nobody`'s `kapakta` radial vector** (from `eye_center - 24 mm Z`) so eyelid folds move together without self-intersecting.
     - Nasal bone bridge-to-tip facet sharpness (fixes rounded ball tip) + `+1.0–1.5 mm` anterior nostril-rim lift (`delikKay`).
     - SCM sternal/clavicular head ridges & suprasternal hollow.
   - Add **explicit semi-sharp crease tags** during `build_tier1_geom.py`'s Catmull–Clark step on GNM's eyelid margin, upper lid fold, vermilion border, alar base, and nostril rim (matching `kafes/ag.ts`'s `142` creases).
   - **Range-code** residuals with `kod.ts`-style causal neighbor context (`~15–30 KB/subject`!).
2. **Meso Crease Layer (`Tier1Crease.bin`, ~80–120 KB/head, L1→L2/L3):**
   - Normal-only signed displacements gated by `age_wrinkle_gain` and **expression compression strain**, strictly zero on eyeballs, teeth, inner lids, and nostril interior.
   - Optional **`2×` CC on hero face/ear only** (`~160k` verts) OR keep `1×` CC (`71k` verts) + high-res `Tier2` normal relief to stay under **`~8 ms` M4 Metal**.

### 6.2 Upgrade 2 — Template-Space Muscle / Wrinkle Buckling (`sablon` + `kivrim` on GNM's 383 Expressions)

Because **every GNM subject shares the exact same `17,821` vertex topology**, we get `Nobody`'s `sablon.ts` transfer **for free** — even more accurately!

1. **Map GNM's 383 expressions → 28 FACS Action Units (or compact expression-group weights):** Reuse GNM's exact native basis for macro motion (zero VBD solver cost needed in real time for hero facial animation, though an optional Loft compute VBD pass in `stdlib/` can layer jiggle/interaction/pinches later!).
2. **Add `kivrim_gnm.wgsl` (Synthetic Strain Injection + Fold Shelves):**
   - Pre-bake a compact per-vertex UV-tangent direction + 4-region weight buffer (**forehead, glabella, crow's feet, nasal bridge**) in GNM template space (`70.9k × 8 B ≈ 567 KB`, shared across ALL identities/races!).
   - At runtime, compute the **true dynamic Green–Lagrange strain `ε`** from the active GNM expression blend, **inject synthetic compressive strain `ek`** driven by the active brow/squint/smile/scrunch AU weights (solving the coarse-mesh `-0.04` vs. `-0.02` deficit!), and apply `sinirla` soft exponential capping so stacked expressions never tear.
   - Add **asymmetric directional fold shelves** (`OLGUN`/`KAT` math: flat inner wall, sharp convex outer cheek roll) along GNM's nasolabial curve and crow's-feet fan, scaled by active zygomatic/levator weights and age!
3. **Add `512²` Micro-Perfusion / Blanching Map (`harita.wgsl` port):**
   - Update `kanH = (b/b0, oxy, dent, debt)` from dynamic `ε` (`b ∝ A^(-0.5)` so smiling cheeks flush slightly instead of turning yellow!), feeding directly into `tier3_voronoi_skin`'s hemoglobin concentration!

### 6.3 Upgrade 3 — Continuous Multi-Race Aging Engine (`yas_gnm` Concept)

Anchor aging on GNM's **neutral wrinkle-free smooth basis** (never on Subject 1's weathered sculpt!), exposing a single continuous parameter `param age: f = 35 in 8..90`:

1. **Geometry:** Blend `MacroAge` keyframes (`8, 24, 58, 90`) using `yas.ts`'s $C^1$ skewed ramp (`YATIR = [0.12, 0, 0.28]`), preserving **orthogonal identity coefficients** (so Elba, Fair Mature, East Asian, South Asian, Female, etc. ALL age naturally from 8 to 90 without losing identity!).
   - Couple age deltas to: skull/jaw growth (8→24), temple/buccal fat loss + submental droop + ear/nose lengthening + upper lid hooding (24→58→90), and `kapakAc` corneal clearance clamp.
2. **Tier 2 Skin Aging (`yKir`):** Pack a **wrinkle-onset-age channel** into `OgrenciGrid` / `OgrenciCreases` so creases emerge chronologically (smile lines & glabella first → forehead → crow's feet → neck crepe/platysma & age spots in 60–90), while youthful ages smoothly compress mottling toward its 5 mm mean.
3. **Tier 3 Eye & Hair Aging:**
   - Eye: interpolate sclera linear RGB yellowing + `gzDamar2`-style vessels, add `arcus senilis` ring (`smoothstep(42, 82, age)`), soften limbal ring with age, and drive pupil size from Watson–Yellott `gozBebegi(F, age)`.
   - Hair: shift `melanin_01` → `grey_01` (temples first, beard slightly ahead of scalp!), progressively thin crown density, and recede frontal hairline curve (`ON24`/`SAKAK24` style) smoothly with `age`.

### 6.4 Upgrade 4 — Optional Micro-Life Driver (`huy` Port in `stdlib/`)

A tiny stateless/uniform-driven `1/120 s` host/script loop driving GNM channels with:
- 4-phase breathing + subtle nostril flare + shoulder/head lift.
- Staggered onset (`eyes → brows +45 ms → mouth +95 ms`) and offset.
- Luminance/age-coupled pupil + double-blink probability + `GOZ_SINIR` eye clamping + lateral-gaze upper-lid lift.
- Slow `0.3–1 Hz` expression micro-drift so neutral portraits never look frozen.

### 6.5 Verification Metrics & Budget Target

| Metric | Current `tier_pyramid_v1` | Upgraded Target |
|---|---|---|
| Per-hero compact geometry delta | `145.75 KiB` | `~180–240 KiB` (Macro + Crease + Age keyframes range-coded) |
| Macro silhouette realism (Subject 1 Age 58) | Soft/baby-cheeked lower face | Hollow temples, crisp zygoma/gonion/nasal planes, clean neck (`9+/10`) |
| Expression-coupled wrinkle buckling | Static scalar `strain_smile` | Live synthetic-strain + directional fold shelves + `b ∝ A^(-0.5)` flush |
| Aging continuity | Static Subject 0 / 1 only | Smooth `age ∈ [8, 90]` across any GNM identity, zero child wrinkle bleed |
| Rust core changes | `0 LOC` | Strictly **`0 LOC`** in `crates/` |
| Frame time (`1024²` M4 Metal) | `7.85–8.07 ms` p50 | **`≤ 9.0 ms` p50** (all new math runs on `on_dirty` or compact vertex/UV passes) |

---

## 7. Quick Reference — Exact Files Cited

- **`src/yontu/`:** `adam.ts`, `ag.ts`, `alan.ts`, `darbe.ts`, `kisi.ts`, `kulak.ts`, `nokta.ts`, `sdf.ts`, `taban.ts`
- **`src/kafes/`:** `ag.ts`, `bolme.ts`, `dizi.ts`, `duzelt.ts`, `hedef.ts`, `hedef_tablo.ts`, `izdus.ts`, `kafa.ts`, `kesik.ts`, `kod.ts`, `kosegen.ts`, `kulak_ek.ts`, `kulak_tablo.ts`, `kulak_yas.ts`, `nitelik.ts`, `olcu.ts`, `taban.ts`, `taban_tablo.ts`, `tablo.ts`, `yuzey.ts`
- **`src/yas/`:** `bicim.ts`, `boyun8.ts`, `canli.ts`, `dudak90.ts`, `duzle.ts`, `esleme.ts`, `hazir.ts`, `kart.ts`, `kaydirici.ts`, `nazik.ts`, `tablo08.ts`, `tablo24.ts`, `tablo90.ts`, `yanak8.ts`, `yas.ts` (plus `src/goz/kisilik.ts`, `src/goz/goz.wgsl`, `src/goz/bakis.ts`, `src/doku/deri.wgsl`, `src/kil/yas.ts`)
- **`src/fizik/`:** `ag.ts`, `alt.ts`, `au.ts`, `basvuru.ts`, `bekci.wgsl`, `cikis.ts`, `cikis.wgsl`, `coz.wgsl`, `denetim.ts`, `harita.wgsl`, `isikan.ts`, `kas.ts`, `kivrim.ts`, `kur.ts`, `maymun.ts`, `patlama.ts`, `sablon.ts`, `sablon_tablo.ts`
- **`src/huy/`:** `alet.ts`, `canli.ts`, `govde.ts`, `huy.ts`, `isler.ts`, `kanal.ts`, `mizac.ts`, `tepki.ts`, `yas.ts`
- **`src/giysi/`:** `beden.ts`, `cocuk.ts`, `cocuk_dik.ts`, `dik.ts`, `ek.ts`, `giysi.wgsl`, `hav.wgsl`, `isik.wgsl`, `islak.ts`, `islak.wgsl`, `kalip.ts`, `kart.wgsl`, `kumas.wgsl`, `orgu.wgsl`, `oturt.ts`, `temas.wgsl`, `yuzey.ts`, `yuzey.wgsl`
- **Loft Baselines:** `agent_notes/2026-12-28_tier_pyramid_vertical_slice/{00_CONTRACT_AND_COORDINATES.md,01_tier1_subdiv_sculpt_notes.md,05_SIDE_BY_SIDE_REPORT.md}`, `out/tier_pyramid_v1/tier1_geom/tier1_manifest.json`, `out/vertical_9_head/02_red_contour_sculpt_loop/{REPORT.md,red_contour_sculpt.py}`
