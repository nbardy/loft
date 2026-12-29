# `L3` Helium-H26 — GNM `142` Semi-Sharp Catmull–Clark Crease & Canonical Landmark Map

**Author:** Helium-H26 (GNM `142` Semi-Sharp CC Crease & Landmark Mapper — read-only on code)  
**Date:** 2026-12-29  
**Expedition:** 8-Hour Human Heads (`Inés × Nobody × Loft`, `0 LOC` in `crates/`)  
**Target Modules:**
- **Subdivision (CPU baker):** `out/tier_pyramid_v1/tier1_geom/build_tier1_geom.py` (Wave 2–3 Tier 0→1 semi-sharp CC tagging)
- **Shading / Macro-Border WGSL:** `stdlib/character/continuum_shape_macro.wgsl` — **approved prefix `SHPM_` / `shpm_`** (`CSM_`/`csm_` is **REJECTED**, owned by `stdlib/lighting/csm.loft`, per [00_HEADS_BINDING_PREFIX_REGISTRY.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave2_abi/00_HEADS_BINDING_PREFIX_REGISTRY.md))  
- **5-Archetype Alignment:** [02_five_archetype_recipes.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave2_abi/02_five_archetype_recipes.md) (`subject_abi_version = 2u`, `subject = 0..4`)

**Primary Sources Audited Directly:**
- `/tmp/ediz_nobody_repo/src/kafes/{ag,bolme,hedef,izdus,kafa,nitelik,olcu}.ts` (verified exact `142` edges by executing `kafesKur()` under Node `v24.3.0 --experimental-strip-types`)
- `/tmp/ediz_nobody_repo/src/yontu/{alan,kulak}.ts`
- `out/character-weights/gnm_head.npz` (read-only Python/NumPy/SciPy inspection of all `17,821` verts, `17,662` quads, `35,473` edges, `46` vertex groups, `quad_uvs`, `mirror_indices`)
- `out/tier_pyramid_v1/tier1_geom/{build_tier1_geom.py,tier1_manifest.json}`
- `out/gnm_frontier_12/exp08_eyelids/REPORT.md`
- `agent_notes/2026-12-28_nobody_deep_study/{04_geometry_aging_physics_and_life,07_nobody_complete_technique_catalog}.md`

---

## 1. Ground-Truth Audit: Nobody's Exact `142` CC Creases vs. Extended Anatomical Borders

Executing `kafesKur()` directly confirms:
- **Nobody L0 control cage:** `2,618` vertices · `2,578` quads · **`142` semi-sharp Catmull–Clark edges (`k.sert.size === 142`)**.
- **CRITICAL DISTINCTION:** Only **6 edge-loop families** (3 bilateral pairs + midline lip) live inside Nobody's `k.sert` CC crease map (`142` edges total). The other three crisp anatomical borders requested for our 5-archetype system (**philtrum ridges, ear helix/antihelix/tragus, and nasolabial fold**) are **NOT** in Nobody's `142` `sert` edges — Nobody builds them via **analytical SDFs / local ear frame / normal-space sculpt layers** (`yontu/kulak.ts`, `kulak_tablo.ts`, `hedef_tablo.ts`, `fizik/kivrim.ts`). This document cleanly maps **both**:
  - **Tier A — Direct `142` Semi-Sharp CC Crease Equivalents** (exact topological edge-loop rules on GNM Tier 0→1 CC)
  - **Tier B — Extended Analytical / UV-Frame Borders** (philtrum ridges, ear helix/antihelix/tragus/scapha/concha/lobule, nasolabial fold, plus Orc battle-scar bevel — zero hardcoded vertex IDs!)

### Exact Census of Nobody's `142` `k.sert` Edges (`src/kafes/ag.ts:44–49`)

| Nobody Loop | Anatomical Feature | Edge Key Breakdown (`L` / `R` / `M`) | Total Edges | Sharpness `s` | Behavior Across CC Levels |
|---|---|---|---:|---:|---|
| `goz/F/0..18` | Anterior eyelid tarsal shelf (lash rim, upper + lower) | `18 L + 18 R` | **36** | **`1.0`** | Sharp at L0→L1 (`z = s − 1 = 0`), smooths cleanly at L1→L3 |
| `goz/B/0..18` | Posterior eyelid margin (palpebral wetline, upper + lower) | `18 L + 18 R` | **36** | **`1.0`** | Sharp at L0→L1, prevents rounded-tube lid roll |
| `goz/C/1..9` | Upper eyelid supratarsal crease | `8 L + 8 R` | **16** | **`0.9`** | Nearly sharp at L0→L1 (`t = 0.9`), soft roll at higher levels |
| `agiz/V/0..16` | Lip vermilion border (white roll, upper + lower) | `3 M + 15 L + 14 R` | **32** | **`0.35`** | Soft semi-sharp crispness (avoids sausage-lip blur!) |
| `burun[4..7]` (`g/3/9..12`) | Alar base / alar-facial sulcus | `3 L + 3 R` | **6** | **`0.6`** | Crisp junction where nasal wing seats into cheek/upper lip |
| `delik/d1/0..8` | Nostril rim (nare aperture edge) | `8 L + 8 R` | **16** | **`0.4`** | Holds crisp nostril lip without jagged polygon rim |
| **TOTAL** | **6 bilateral/midline loop families** | **`70 L + 69 R + 3 M`** | **`142`** | **`0.35–1.0`** | **Decays `s' = max(0, s − 1)` per CC step** |

### Exact Nobody Semi-Sharp Catmull–Clark Rule (`src/kafes/ag.ts:75–87` & `bolme.ts:8–14`)

Port this exact rule into `build_tier1_geom.py`'s `catmull_clark()` (1-step matrix `S: 17,821 → 70,956`):
- Open boundary edges (`f1 < 0`): effective sharpness `s_e = 9` (always sharp).
- Interior tagged edge: `t_e = min(1, s_e)`.
  - New **edge vertex**: `p_e = (0.375 + 0.125·t_e)(p_a + p_b) + ((1 − t_e)/16) · (Σ_{f ∈ adj} Σ_{v ∈ f} p_v − 2(p_a + p_b))`
  - Child edge sharpness propagated to next CC level: `s'_child = s_e − 1` (if `s_e > 1` and interior).
- **Control vertex `v`** (valence `m`, incident tagged edges `se` with count `k_s = |se|`):
  - If `k_s >= 2`: `t_v = min(1, (Σ_{e ∈ se} s_e) / k_s)`; otherwise `t_v = 0`.
  - Smooth term (weight `1 − t_v`): standard Catmull–Clark `(1 − 7/(4m))p_v + (1.5/m²)Σ p_edge + (0.25/m²)Σ p_diag`.
  - Crease/corner term (weight `t_v`):
    - `k_s == 2`: `0.75·p_v + 0.125·(p_{se[0]} + p_{se[1]})` (semi-sharp crease!)
    - `k_s >= 3`: `1.0·p_v` (corner pin!)
- **Note on GNM single-step CC (`17.8k → 70.9k`):** Because GNM L0 is `6.8×` denser than Nobody L0 (`17,821` vs. `2,618` verts), `t_e ∈ [0.35, 1.0]` acts on a tighter `~1–2 mm` cage spacing, which directly matches Nobody's **L1→L2** sharpness visual response! Keep `s_e <= 1.0` for natural soft-tissue borders (or `s_e ∈ [1.1, 1.4]` only when a 2-step CC pass is run on sharp Orc scar bevels / Elf helix tips).

---

## 2. Verified GNM Canonical Topology & UV Mirror-Symmetry Contract

Measured directly on `out/character-weights/gnm_head.npz` (all 253 identities & 383 expressions share this **identical** topology):
- **Vertices / Quads / Edges:** `N = 17,821` · `Q = 17,662` · `E = 35,473` (`35,175` interior, `298` boundary).
- **Components (`6`):** `skin` (`12,466` verts, `11,460` `skin_exterior`), `left_eye` (`771`), `right_eye` (`771`), `upper_teeth_and_gums` (`1,440`), `lower_teeth_and_gums` (`1,440`), `tongue` (`933`).
- **46 Canonical Vertex Groups** (exact counts `> 0.5`):
  - **Eye & lid:** `eye_sockets` (`608`), `left_orbital_region` (`668`), `right_orbital_region` (`668`), `left_brow_region` (`152`), `right_brow_region` (`152`), `middle_brow_region` (`110`)
  - **Nose & midface:** `nose_region` (`889`), `left_infraorbital_region` (`142`), `right_infraorbital_region` (`142`), `left_zygomatic_region` (`105`), `right_zygomatic_region` (`105`), `left_cheek_region` (`182`), `right_cheek_region` (`182`), `left_parotid_region` (`125`), `right_parotid_region` (`125`)
  - **Mouth & chin:** `upper_lip` (`145`), `lower_lip` (`145`), `mouth_sock` (`406`), `upper_lip_region` (`338`), `lower_lip_region` (`372`), `chin_region` (`136`)
  - **Ears & vault:** `ears` (`1,054`, `527` L + `527` R), `forehead_region` (`371`), `left_temple_region` (`62`), `right_temple_region` (`62`)
- **Canonical Mirror-Symmetric UV Coordinates:**
  - Define **`u_sym = abs(uv.x - 0.5)`** (`0.0` at midline, increasing laterally) and **`v = uv.y`**.
  - **Verified Symmetry (10,880 exterior verts):** Median `|u_L + u_R - 1.0| = 0.000010` (`1e-5`!), max `|v_L - v_R| = 0.001240`.
  - **CRITICAL UV-SEAM WARNING (`58` outliers):** Exactly **`58` vertices** (`29` upper + `29` lower `lip_contact_v` sharing edges with `mouth_sock`) exceed `0.005` symmetry error **only if you average face-varying UVs across `mouth_sock` quads** (`mouth_sock` lives tucked inside `u=[0.8690, 0.9898], v=[0.9170, 0.9889]`). **Always restrict UV lookups & tangent frames to `skin_exterior` quads (never blend `mouth_sock` UVs into `upper_lip`/`lower_lip`)!**

---

## 3. Master Mapping Table: Nobody Creases & Borders → GNM Topology + Canonical `(u_sym, v)`

> **Zero Hardcoded Actor Vertex IDs:** Every rule below is defined exclusively by (1) GNM vertex-group set operations + BFS ring depth (`dijkstra`), (2) canonical mirror-symmetric UV `(u_sym, v)` boxes, and (3) geometric/local-frame predicates (`eye_center`, `sa/sba/pa/ant` ear frame, outward normal `vn`, discrete mean curvature `H`).

| # | Family (Tier A = `142` CC / Tier B = Extended) | Nobody Origin | GNM Topological Rule (Tier 0→1 CC Baker, **0 Vertex IDs**) | GNM Canonical `(u_sym, v)` Box *(exact L mirror R)* | Base Weight `s_0` | Key Landmarks in `(u_sym, v)` & Template mm |
|---|---|---|---|---|---:|---|
| **1a** | **Anterior eyelid tarsal shelf** *(Tier A)* | `goz/F` (`36e`, `1.0`) | `eye_sockets & skin_exterior & (d_from_nonext_socket == 1)` (`40v, 40e` per eye — exact closed loop!) | `u_sym ∈ [0.0516, 0.0946]`<br>`v ∈ [0.6122, 0.6449]` | **`1.00`** | `en`: `(0.0525, 0.6214)`<br>`ex`: `(0.0946, 0.6321)`<br>`ps`: `(0.0685, 0.6442)`<br>`pi`: `(0.0762, 0.6127)` |
| **1b** | **Posterior eyelid wetline margin** *(Tier A)* | `goz/B` (`36e`, `1.0`) | `eye_sockets & ~skin_exterior & (d_from_skin_ext == 1)` (`40v, 40e` per eye — visible palpebral conjunctiva rim!) | `u_sym ∈ [0.0525, 0.0937]`<br>`v ∈ [0.6137, 0.6435]` | **`1.00`** | *Do NOT tag `in_d >= 2..6` (`224v`/eye closed-back socket cone — excluded per `exp08_eyelids`!)* |
| **1c** | **Upper eyelid supratarsal crease** *(Tier A)* | `goz/C/1..9` (`16e`, `0.9`) | `skin_exterior & (d_from_nonext_socket == 4..5) & (y > y_canthus_arc(x))` (`12–13` upper edges/eye; exclude `en`/`ex` tips with `fade`) | `u_sym ∈ [0.0476, 0.1008]`<br>`v ∈ [0.6306, 0.6491]` | **`0.90`** | Follows upper palpebral arc `2.35 mm` above `goz/F`; modulate lower-lid roll separately as soft groove (never sharp crease!) |
| **2a** | **Alar base / alar-facial groove** *(Tier A)* | `burun[4..7]` (`6e`, `0.6`) | `nose_region` boundary adjacent to `(upper_lip_region | infraorbital_region | cheek_region)` where `y < y_al_top` (template `278 mm`), `z > z_back` (`34v, 47e` per side; core crease = lateral wing arc `y ∈ [251, 272]`) | `u_sym ∈ [0.0088, 0.0553]`<br>`v ∈ [0.5069, 0.5746]` | **`0.60`** | `al` (alare): `(0.0553, 0.5410)`<br>`sn` (subnasale): `(0.0000, 0.5063)`<br>`prn` (tip): `(0.0000, 0.5532)` |
| **2b** | **Nostril rim (nare aperture)** *(Tier A)* | `delik/d1` (`16e`, `0.4`) | Inside `nose_region`: seed downward pocket `P_nost = nose_region & (y < y_prn − 4.5) & (vn.y < -0.70)`; rim = `nose_region & ~P_nost & adj(P_nost)` (`33–39v, 25–27e` per side) | `u_sym ∈ [0.0024, 0.0415]`<br>`v ∈ [0.5129, 0.5412]` | **`0.40`** | Pair with Nobody `delikKay` anterior nostril-rim lift (`+1.0–1.5 mm` on adults so opening reads cleanly at `-15°` tilt!) |
| **3** | **Lip vermilion border (white roll)** *(Tier A)* | `agiz/V` (`32e`, `0.35`) | `(upper_lip | lower_lip) & adj(skin_exterior & ~upper_lip & ~lower_lip & ~mouth_sock)` (`29u + 29l = 58v`, `28u + 28l + 2 commissure = 58e` exact!) | **Upper:** `u_sym ∈ [0.0000, 0.0472]`, `v ∈ [0.4706, 0.4866]`<br>**Lower:** `u_sym ∈ [0.0000, 0.0471]`, `v ∈ [0.4575, 0.4691]` | **`0.35`** | `ls` midline: `(0.0000, 0.4866)`<br>Cupid peak: `(0.0118, 0.4860)`<br>`ch` commissure: `(0.0472, 0.4706)`–`(0.0471, 0.4691)`<br>`li` midline: `(0.0000, 0.4575)` |
| **4** | **Philtrum columns (ridges + dimple)** *(Tier B — Shading/Macro)* | `yontu/alan.ts` + `hedef_tablo.ts` | `upper_lip_region & ~upper_lip & (|x| < 10.5 mm)` (`36v`); ridge peaks follow oblique lines connecting `(±0.0105..0.0127, 0.503..0.507)` at columella to Cupid peaks `(±0.0118, 0.4860)` | `u_sym ∈ [0.0000, 0.0238]`<br>`v ∈ [0.4886, 0.5070]` | **`0.0` CC** *(macro ridge `+0.67 mm`, dimple `-0.32 mm`)* | Convex ridge peaks verified at `H = -0.35..-0.22 mm⁻¹` along `u_sym ≈ 0.011..0.015`; attenuate gently on aged/flat upper lips |
| **5a** | **Ear outer helix rim** *(Tier B — Local Frame + CC)* | `yontu/kulak.ts` + `kulak_tablo.ts` *(replaces hardcoded IDs in `build_tier1_geom.py:381`!)* | Inside `ears` (`527v`/side): build **local orthonormal frame** `(U=back, V=up, W=out)` from extreme points `sa` (max `y`), `sba` (min `y`), `pa` (min `z`), `ant` (max `z`), normalized by ear height `h_ear = ||sa − sba||` (`61.5 mm` template). Helix = anterior convex ridge `H < -τ_h` in local strip below. | `u_sym ∈ [0.2631, 0.3291]`<br>`v ∈ [0.5805, 0.6725]`<br>*(full ear island: `u_sym ∈ [0.2463, 0.3545]`, `v ∈ [0.5105, 0.6909]`)* | **`0.30` CC** *(Elf tip `0.75`!)* | Local `(u,v,w)/h_ear`: `u ∈ [-0.05, 0.41]`, `v ∈ [-0.13, 0.52]`, `w ∈ [0.02, 0.16]` |
| **5b** | **Ear antihelix (+ crura)** *(Tier B — Local Frame)* | `yontu/kulak.ts` *(replaces hardcoded IDs line 384)* | Inside `ears`: anterior ridge medial to `scapha`, `H < -τ_a` within local box | `u_sym ∈ [0.2835, 0.3112]`<br>`v ∈ [0.5794, 0.6481]` | **`0.20` CC** *(sculpt `+1.09 mm`)* | Local `(u,v,w)/h_ear`: `u ∈ [0.07, 0.27]`, `v ∈ [-0.08, 0.40]`, `w ∈ [0.01, 0.10]` |
| **5c** | **Ear tragus** *(Tier B — Local Frame)* | `yontu/kulak.ts` *(replaces hardcoded IDs line 387)* | Inside `ears`: anterior pre-auricular flap convex ridge `H < -τ_t` facing posteriorly over concha entrance | `u_sym ∈ [0.2479, 0.2938]`<br>`v ∈ [0.5636, 0.5879]` | **`0.25` CC** *(sculpt `+0.97 mm`)* | Local `(u,v,w)/h_ear`: `u ∈ [-0.10, 0.15]`, `v ∈ [-0.14, -0.03]`, `w ∈ [0.00, 0.03]` |
| **5d** | **Ear hollows (scapha, concha) & lobule** *(Tier B)* | `yontu/kulak.ts` | Concave valleys `H > +τ`: scapha separates helix/antihelix; concha deep bowl (`w ≈ -0.10`); soft lobule below `v < -0.20` | Scapha: `u_sym [0.310, 0.320]`, `v [0.596, 0.642]`<br>Concha: `u_sym [0.271, 0.286]`, `v [0.594, 0.604]`<br>Lobule: `u_sym [0.284, 0.289]`, `v [0.534, 0.552]` | **`0.0` CC** *(sculpt `-0.92 / -1.56 / +0.80 mm`)* | Note: **zero `burial` / bleed through thin pinna** — measure geodesic distance on `ears` graph (diagonal-aware), never Euclidean 3D! |
| **6** | **Nasolabial fold (`NLO`)** *(Tier B — Dynamic Asymmetric Shelf)* | `fizik/kivrim.ts` (`OLGUN`/`KAT`) | **Exact GNM group seam:** boundary between `upper_lip_region` and `(cheek_region | infraorbital_region)` for `|x| > 10 mm` (`24v, 34e` per side!) — **asymmetric profile**: flat medial lip wall, sharp convex lateral cheek roll! | Polyline `(u_sym, v)`:<br>`(0.0473, 0.5171)` → `(0.0453, 0.5092)` → `(0.0531, 0.5028)` → `(0.0590, 0.4944)` → `(0.0644, 0.4837)` → `(0.0725, 0.4723)` → `(0.0752, 0.4590)` | **`0.0` CC** *(dynamic shelf, never hard rest edge!)* | **Never** tag NLO as a hard static CC crease — young faces (`age 8–24`) vanish it to `0`, mature/elder (`58–90`) and smiles drive it via `OLGUN`/`KAT` asymmetric shelf! |

### Supplemental Geometric Guards (From Nobody `kafes/hedef.ts` & `kafa.ts` + Loft `exp08_eyelids`)
1. **Orbital Radial Projection (`kapakta`):** When carving/hollowing `eyelids_orbital` (`u_sym ∈ [0.0328, 0.1243], v ∈ [0.5812, 0.6664]`), push along the vector **from behind the eyeball** `c_eye − (0, 0, 24 mm)` instead of vertex normal `n`, blending by `w = smoothstep(1.35, 1.05, hypot((x - c_x)/17, (y - c_y - 3)/12))`. Otherwise opposing upper-lid fold faces self-intersect!
2. **Corneal Profile Clearance (`kapakAc` + `exp08`):** After applying ALL semi-sharp CC creases + macro sculpt deltas, clamp `goz/B` & `goz/F` (`eye_sockets` visible rims) outside the exact `R_ext(θ) + 0.30 mm` corneal profile (`4.6 µm` accurate!).
3. **Lip Contact Ring (`lip_contact_v`):** `(upper_lip | lower_lip) & adj(mouth_sock)` = `58v, 58e`. **Leave untagged (`s = 0.0`)** and exclude from `skin_exterior` normal-only displacement so the wet seal closes smoothly with zero step crease.
4. **Separate Ear Island Check (`ears`):** Left ear lives at `u ∈ [0.7463, 0.8545]`, right ear at `u ∈ [0.1454, 0.2536]` (`v ∈ [0.5105, 0.6909]`) — exact mirror around `u = 0.5`. Ear seam (`ear_seam_L`, `41v, 40e`) gets `s = 0.0` so pre-auricular cheek transitions smoothly (`kulakonu.wgsl` analytic curve!).

---

## 4. Five-Archetype Crease Sharpness & Border Multiplier Matrix (`subject = 0..4`)

Directly aligned to `ArchetypeCraniofacial` in [02_five_archetype_recipes.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave2_abi/02_five_archetype_recipes.md) (values = actual Catmull–Clark edge sharpness `s_e` fed to Tier 0→1 CC + `SHPM_` shading-border gain):

| Crease / Border | `0`: Fair Male Elder (58M) | `1`: Dark Male (46M) | `2`: Silvan Elf Female (28F) | `3`: Scarred Orc Warlord (45M) | `4`: Elder Female (74F, Marta-fix) |
|---|---:|---:|---:|---:|---:|
| **`goz/F` & `goz/B` (`crease_lid_shelf`)** | `1.00` | `1.00` | `0.95` *(almond tilt `+4.8°`)* | `1.00` *(deep recessed `-6.8 mm`)* | `0.96` *(gentle fine rim)* |
| **`goz/C` (`crease_upper_tarsal`)** | `0.90` | `0.92` | `0.92` *(crisp delicate fold)* | `0.85` *(heavy brow torus overhang)* | `0.94` *(hooded tarsal fold)* |
| **`alar_base` (`crease_alar_base`)** | `0.65` | **`0.70`** *(wider flared wing `1.16×`)* | `0.55` *(narrow refined `0.82×`)* | **`0.78`** *(broad `1.48×` flared ala)* | `0.52` *(delicate narrow `0.84×`)* |
| **`nostril_rim` (`delik/d1`)** | `0.40` (`+1.5 mm` lift) | **`0.46`** (`+1.2 mm` lift) | `0.34` (`+0.8 mm` lift) | **`0.55`** (`+1.6 mm` wide nare) | `0.36` (`+1.0 mm` lift) |
| **`vermilion` (`crease_vermilion`)** | `0.35` *(thin muted)* | **`0.42`** *(defined dual-tone lip)* | **`0.46`** *(crisp Cupid's bow)* | `0.30` *(desaturated rough)* | `0.44` *(sharp dry bow + radial micro-lines)* |
| **`philtrum` ridge gain** *(Tier B)* | `0.85` | **`1.10`** *(sculpted pillars)* | `0.95` *(clean narrow bow)* | `0.50` *(broad heavy upper lip)* | `0.55` *(flattened aged columns)* |
| **`ear_helix` / `antihelix` / `tragus`** *(Tier B)* | `0.30 / 0.20 / 0.25` | `0.32 / 0.22 / 0.25` | **`0.75`** *(pointed tip helix)* / `0.35` / `0.28` | `0.45` *(notched rugged)* / `0.30` / `0.30` | `0.28 / 0.20 / 0.24` *(slightly elongated lobule)* |
| **`nasolabial` shelf gain** *(Tier B, dyn)* | **`1.00`** *(deepened roll)* | `0.78` *(firm midface)* | `0.18` *(subtle smile-only!)* | `0.85` *(thick cheek wall)* | **`1.15`** *(aged marionette + NLO)* |
| **`crease_scar_bevel`** *(Orc extra)* | `0.00` | `0.00` | `0.00` | **`0.88`** *(brow/cheek 3D beveled scar!)* | `0.00` |

> **Aging Continuity Note (`age ∈ [8, 90]`):** Multiply **only** Tier B dynamic folds (`nasolabial`, `marionette`, upper-lid hooding) by Nobody's `kirisik(age)` curve (`[0, 0.1, 1.0, 1.6]`). Keep **Tier A `142` anatomical border creases** (`goz/F`, `goz/B`, `alar_base`, `nostril_rim`, `vermilion`) **active at all ages** — even an 8-year-old has crisp eyelid margins, nostril rims, and vermilion borders!

---

## 5. Clean Integration Interface (`SHPM_` WGSL + Tier 0→1 CC Baker)

### A. Pure-Function WGSL Contract for `stdlib/character/continuum_shape_macro.wgsl`
- **Prefix:** `SHPM_` / `shpm_` (**zero** `CSM_` collision!).
- **Bindings:** **0 global `@group/@binding` declarations, 0 SSBOs, 0 WGSL `override` keywords, 0 `fwidth`/`dpdx`/`dpdy`** (`100% det: true`, callable from both fragment and compute shaders!).
- **Exact API Skeleton:**
  ```wgsl
  // Pure helpers — caller passes archetype weights (ArchetypeCraniofacial) and face-varying skin UV.
  struct ShpmBorderWeights {
      lid_shelf: f32,       // goz/F + goz/B rim mask [0,1]
      upper_tarsal: f32,    // goz/C upper lid fold mask [0,1]
      alar_base: f32,       // alar-facial groove mask [0,1]
      nostril_rim: f32,     // nare lip mask [0,1]
      vermilion: f32,       // white roll mask [0,1]
      philtrum_ridge: f32,  // signed ridge/dimple [-1,1]
      nasolabial: f32,      // asymmetric shelf [-1,1] (flat medial, convex lateral!)
      ear_rim: f32,         // helix/antihelix/tragus relief [-1,1]
      scar_bevel: f32,      // Orc directional scar bevel [-1,1] (0.0 for s=0,1,2,4)
  }

  fn shpm_sym_uv(uv: vec2<f32>) -> vec2<f32> {
      return vec2<f32>(abs(uv.x - 0.5), uv.y);
  }

  // Asymmetric fold shelf (Nobody kivrim.ts OLGUN/KAT math): flat on medial lip wall, convex roll on lateral cheek!
  fn shpm_asym_shelf(signed_dist_uv: f32, width_in: f32, width_out: f32) -> f32 {
      let inner = -exp(-pow(max(-signed_dist_uv, 0.0) / max(width_in, 1e-4), 2.0));
      let outer = (1.0 - exp(-max(signed_dist_uv, 0.0) / max(width_out, 1e-4)))
                * exp(-pow(max(signed_dist_uv, 0.0) / (2.4 * max(width_out, 1e-4)), 2.0));
      return select(outer, inner, signed_dist_uv < 0.0);
  }

  // Evaluates all canonical GNM UV/local-frame crease weights with ZERO hardcoded vertex IDs.
  fn shpm_eval_borders(
      uv_skin: vec2<f32>,
      local_ear_uvw: vec3<f32>,   // normalized by ear height h_ear; ignored outside ear UV island
      mean_curv_h: f32,           // discrete H (<0 convex, >0 concave)
      age_wrinkle_gain: f32,      // 0..1.6 (Nobody kirisik curve)
      smile_expr: f32,            // 0..1 live expression weight
      crease_gains: vec4<f32>,    // (lid_shelf, upper_tarsal, alar_base, vermilion)
      scar_gain: f32,             // 0.0 on unscarred; 0.88 on Orc
  ) -> ShpmBorderWeights;
  ```
- **Shading Roles of `ShpmBorderWeights` (Wave 2–3):**
  - Tightens `PEGIM` micro-slope boost back to `1.0` inside deep `alar_base`/`upper_tarsal`/`nasolabial` troughs (matches Nobody `yuzey.wgsl` crease damping so creases never glitter!).
  - Adds subtle specular/roughness break at `vermilion` white roll (`roughness` step from matte skin → slightly smoother vermilion) and `lid_shelf` wetline (`coat_weight` ramp into `wet_eye_optics.wgsl`).
  - Feeds `micro_cavity_transport.wgsl` (SIGGRAPH Track B `136 B` recolorable operator) with exact `alar_base`, `nostril_rim`, `ear_rim`, and `scar_bevel` cavity masks!

### B. Topological Edge-Tagging Helper for `build_tier1_geom.py` (Tier 0→1 CC)
Replace the hardcoded vertex-ID lists (`ear_sculpt` lines 381–390) and add `crease_map: dict[tuple[int,int], float]` built purely from `GROUPS`, `Q`, `P`, and `MIRROR`:
1. **`eye_sockets`** BFS rings → tag `goz/F` (`40e/eye`, `1.0`), `goz/B` (`40e/eye`, `1.0`), upper `goz/C` (`12–13e/eye`, `0.9` faded at canthi).
2. **`nose_region`** outer seam (`y < y_prn + 9.5`) → tag `alar_base` (`0.60`); downward pocket `vn.y < -0.70` rim → tag `nostril_rim` (`0.40`).
3. **`upper_lip | lower_lip`** outer boundary against `skin_exterior & ~lip & ~mouth_sock` → tag `vermilion` (`58e`, `0.35`).
4. **`ears`** local `(U, V, W)` frame from `(sa, sba, pa, ant)` + `H < -τ` convex ridge extraction → tag `helix` (`0.30`; `0.75` Elf tip), `antihelix` (`0.20`), `tragus` (`0.25`) — **0 hardcoded vertex IDs!**
5. **`subject == 3` (Orc) only:** optional parametric plane-intersected brow/cheek scar bevel arc (`crease_scar_bevel = 0.88`), strictly isolated behind archetype flag (never bleeds to `s=0,1,2,4`).
6. Run **Nobody's exact semi-sharp CC formula** (`ag.ts:75–87`) in `catmull_clark()`, then re-apply `kapakAc` / `exp08` corneal clearance (`>= 0.30 mm`) and `delikKay` anterior nostril-rim lift!

---

## 6. Red-Line & Falsification Checklist

- [ ] **`0 LOC` in `crates/`** — all changes live strictly in `stdlib/character/continuum_shape_macro.wgsl` and Python Tier 0→1 baker.
- [ ] **`0` prefix collisions** — uses **`SHPM_`/`shpm_`** (never `CSM_`/`csm_`).
- [ ] **`0` hardcoded actor vertex IDs** — legacy `[4962, 2418, ...]` ear arrays deleted once replaced by local `(U, V, W)` + curvature extraction.
- [ ] **`0` `mouth_sock` UV contamination** — always read face-varying UVs from `skin_exterior` quads (`58` `lip_contact_v` seam check passes `max|u_L + u_R - 1| < 0.005`).
- [ ] **`0` closed-back eye-socket crease leak** — `eye_sockets` `in_d >= 2..6` (`224v`/eye) never tagged; post-CC corneal clearance verified `>= +0.30 mm` across all 5 archetypes + blink/gaze.
- [ ] **`0` rest-pose NLO bleed on young/Elf faces** — `nasolabial` kept strictly Tier B dynamic (`0.0` CC weight).
- [ ] **Deterministic & portable** — `0` WGSL `override`, `0` `fwidth`/`dpdx`/`dpdy`, `0` SSBOs in `continuum_shape_macro.wgsl`, bit-exact L/R symmetry on GNM rest cage.
