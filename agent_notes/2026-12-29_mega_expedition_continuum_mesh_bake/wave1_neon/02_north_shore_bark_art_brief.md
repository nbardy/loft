# North Shore v7 → v8 Visual Art-Direction Brief: Old-Growth Redwood, Continuum Bark, Compound Foliage, Granite Weathering & Creek Optics

**Author:** Neon-2 (Old-Growth Redwood, Continuum Bark & Forest Art Director — Wave 1)  
**Target Scene:** [`scenes/north_shore_v7/`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/north_shore_v7.loft) → `north_shore_v8`  
**Score Trajectory:** `7.6 / 10` → **`8.6+ / 10`** (across `cam0`, `cam1`, `cam2` + native detail crops)  
**Architectural Guardrails:** **0 LOC in `crates/`**; all upgrades live in `stdlib/` + `scenes/north_shore_v8/` using Continuum PBR materials (`continuum_bark.wgsl`, `bark_wood_study.wgsl`, `continuum_granite.wgsl`), preserving deterministic GPU passes and `< 75 MiB` VRAM.

---

## 0. Executive Visual Diagnosis (Frame-by-Frame Audit)

Inspecting [`NORTH_SHORE_SIDE_BY_SIDE.webp`](file:///Users/nicholasbardy/git/loft/out/astra_4h_ravine_ns/final_plates/NORTH_SHORE_SIDE_BY_SIDE.webp) and [`ns_v7_cam0.png`](file:///Users/nicholasbardy/git/loft/out/astra_4h_ravine_ns/final_renders/ns_v7_cam0.png), [`ns_v7_cam1.png`](file:///Users/nicholasbardy/git/loft/out/astra_4h_ravine_ns/final_renders/ns_v7_cam1.png), [`ns_v7_cam2.png`](file:///Users/nicholasbardy/git/loft/out/astra_4h_ravine_ns/final_renders/ns_v7_cam2.png) against the Ravine Reference reveals **exactly why `north_shore_v7` stalls at `7.6/10`**:

| View | What Already Works (Preserve) | What Breaks Photorealism (Fix in v8) | Target Lift |
| :--- | :--- | :--- | :---: |
| **`cam0`** (Hero Shrine & Creek) | Iconic framing, dappled sun across lantern & boulders, atmospheric depth down creek | Left & right foreground trunks read as **extruded chocolate-fudge clay** (zero silver-grey rind, soft accordion pleats, zero furrow moss/knots); foreground ferns are starved stick-figures (`NEAR_BLADE = 0.55`); creek water is flat/milky with barely visible lantern reflection | **+0.45** |
| **`cam1`** (Lantern Portrait) | Sculptural *tōrō* silhouette, warm firebox bounce, plush boulder moss cushions | Lantern stone reads like **clean sanded plaster** (lacks bush-hammered Aji granite crystal speckle, roof valley moss, eave drip stains, ceiling soot); boulder vertical flanks are featureless smooth grey soap (`hp_karst`); background trunks look muddy brown | **+0.25** |
| **`cam2`** (Redwood Corridor) | Volumetric mist shafts, creek bend leading lines, warm-vs-cool backlighting | **Giant 4-vertex geometric diamond kites** fill the top 30% of the frame (`rs_diamond × 1.74`!); huge right trunk is waxy orange-brown clay; fallen nurse log is a smooth brown sausage with a flat cap; central riffle foam looks like **airbrushed white fog**; submerged pebbles look like flat grey coins on pale sand | **+0.40** |

**Root Cause Summary:** `north_shore_v7` never wired our physically grounded Continuum materials (`continuum_bark.wgsl`, `bark_wood_study.wgsl`, `continuum_granite.wgsl`)—it still feeds trunks, boulders, and the lantern from 256×256 single-channel `habitat_bake.wgsl` (`hp_bark`, `hp_karst`) pages, and builds canopy sprays from inflated 4-vertex diamonds (`rs_diamond`).

---

## 1. Pillar 1 — Old-Growth Coast Redwood & Western Red Cedar Trunks (`+0.45`)

### 1.1 Why Current Trees Fail (`world_passes.wgsl` + `trunk_relief.wgsl` + `habitat_bake.wgsl`)
1. **Monochrome chocolate-caramel albedo:** [`world_passes.wgsl`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/world_passes.wgsl#L488-L493) samples `hp_bark` ([`habitat_bake.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/materials/habitat_bake.wgsl#L79-L90)), which maps a single scalar through three shades of brown (`(0.036,0.012,0.006)` → `(0.276,0.162,0.079)`). There is **zero silver-grey weathered outer rind**.
2. **Soft sinusoidal accordion geometry:** Hero trunks (`CHARTS[4]`) use only **20 vertical bands** across 17–19 m (~0.85 m vertical triangle span near camera!) and [`cedar_fluted_bark_displacement()`](file:///Users/nicholasbardy/git/loft/stdlib/botany/trunk_relief.wgsl#L3-L27) builds smooth `sin(0.5*phase)` ripples with only `1.8–3.0 cm` incision depth.
3. **Zero biological history or ecological integration:** Because [`rest_cs`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/world_passes.wgsl#L254) gates moss on `normal.y > 0.0`, vertical trunk furrows and damp basal root flanks get **zero moss**, zero lichen, zero healed branch knots/callus rolls, and zero capillary dampness skirt where trunks meet the mossy bank.
4. **Sausage nurse log (`k == 6u`):** The fallen log in `cam2` lower-left has smooth `cos(6a+3v)` ripples and an abrupt flat cylinder cap instead of sloughed silver bark plates, exposed splintered heartwood, rot pockets, and a mossy spine.

### 1.2 Exact Old-Growth Bark Visual Anatomy (4 Physical Scales)

Hero foreground trunks (`id = 0, 1, 6, 16`, radius `0.46–0.56 m`) are **Old-Growth Coast Redwoods (*Sequoia sempervirens*)**; mid-ground and slender trunks (`id = 2..5, 7..15, 17..19`) are **Western Red Cedars (*Thuja plicata*)**. Both share the iconic Pacific Northwest **two-material layered bark anatomy**—but at distinct macro ridge scales:

#### Scale A — Macro Trunk Geometry & Fluted Silhouette (`20 cm – 6 m`, `Rest` Mesh)
* **Upgrade Hero Trunk Mesh Density (`CHARTS[4]`):** Increase hero trunk resolution from `72 × 20` to **`96 × 48` (or `96 × 40` with cubic basal clustering `s = v*(0.14 + 0.86*v*v)`)** so every vertical furrow, root buttress, and knot swelling holds crisp 3D silhouette notches within `0–5 m` of camera (keeping total `Rest` texels under budget by trimming unseen upper trunk height above `y = 14 m`).
* **Replace Sinusoidal Ribs with Flat-Topped Interlacing Plates & Deep V-Furrows:**
  * Old-growth Redwood plates are **broad, flat-to-chiseled fibrous ridges** (`14–22 cm` wide, `4.5–7.5 cm` radial relief on `r = 0.50 m` trunks) separated by **deep, sharp, anastomosing (branching & rejoining) V-clefts**—never soft sine waves.
  * Shape ridge profiles with a clamped plateau (`smoothstep` flat crown + sharp concave V-trough `pow(seam, 0.55)`) plus low-frequency helical/cambial wander (`±0.12 rad` over 3 m height) so shadow edges fracture diagonally across the trunk.
* **Sculpted Basal Buttress Root Flares:**
  * Increase basal flare strength on `id = 0, 1, 6, 16` (`buttress` reaching `0.38–0.55 * r` at groundline, decaying over `h / (2.1 * r)`) with **5–7 asymmetric root lobes** (`fold^2.5` with harmonic phase break) that twist smoothly into the ground/boulder collar and deepen root-crotch cavity AO (`mask.y` down to `0.32` in deep buttress valleys).
* **Fallen Nurse Log (`k == 6u`) Overhaul:**
  * Break the flat distal end (`v = 1`) into a **jagged, splintered wood fracture** (asymmetric longitudinal shards driven by `cos(5a) + 0.5*sin(11a)` extending `0.15–0.40 m` at varying heights).
  * Strip `35–55%` of bark off the top-sunlit flank so **sloughing bark plates** frame exposed, bleached **weathered split heartwood** (matching [`weathered_split_timber_face`](file:///Users/nicholasbardy/git/loft/stdlib/textures/bark_wood_study.wgsl#L165-L209)), and thicken the mossy dorsal cushion + root-collar contact along `v ∈ [0.15, 0.85]`.

#### Scale B — Continuum Bark Furrows, Peeling Rind & Healed Knots (`5 mm – 30 cm`)
Wire [`continuum_bark.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/materials/continuum_bark.wgsl) (`bark_cut_surface(..., cedar = true)`) backed by the [`old_growth_cedar_bark_face`](file:///Users/nicholasbardy/git/loft/stdlib/textures/bark_wood_study.wgsl#L60-L115) micro-donor (pre-baked into a Continuum moment atlas in `seed_pages`/`filter_pages`, retaining `pigment_phase`, `slope_height_r4`, `second_mask`) on a cylindrical `BarkChart` (`continuum_bark_cylinder` in trunk-local frame):

1. **Dual-Scale Furrow Architecture (`bark_furrows`):**
   * For **Hero Redwoods (`id = 0, 1, 6, 16`)**: run a wider primary scale lane (`spacing = 0.165 m`, `rise = 0.42 m`, `depth = 1.35`) layered with finer cedar-scale secondary splits (`spacing = 0.085 m`, `rise = 0.18 m`, `depth = 0.65`).
   * For **Western Red Cedars (`k == 5u`)**: use `continuum_bark.wgsl`'s existing `cedar = true` (`spacing = 0.108 m`, `rise = 0.214 m`, `depth = 1.0`) for long, stringy, interlocking vertical ribbons.
   * **Asymmetric Curling Shoulders (Mandatory):** Preserve `bark_furrows`'s one-sided curl (`lip` + `flank` raised on `hand` side while the opposite bank drops sheer into bast). This asymmetric normal bevel creates the **bright, sunlit silver-grey peeling edge** right next to a **pitch-dark vertical split shadow**—the single highest-leverage photorealistic cue on bark!
2. **Healed Branch Knots & Callus Rolls (`bark_wound`):**
   * Enable `bark_wound()` at `growth.z = 0.45–0.65` on foreground trunks (period `0.84 m` vertical, `0.60 m` hard core), plus **1–2 prominent healed branch stub/knot whorls** per visible hero trunk (`cam0` left trunk at `y ≈ 1.9 m`, `cam2` right trunk at `y ≈ 2.2 m`) where cambium fibres deflect smoothly around an elliptical raised callus roll (`-seam + 0.85*bank`) surrounding a dark dead-wood eye (`vec3f(0.032, 0.015, 0.008)`).
3. **CRITICAL Color Calibration — Fix the Warm-Cinnamon vs. Cool-Silver Palette:**
   * **Bug to fix in [`continuum_bark.wgsl:236`](file:///Users/nicholasbardy/git/loft/stdlib/materials/continuum_bark.wgsl#L236):** `bast = fiber * vec3f(0.48, 0.34, 0.35)` has `B > G`, which shifts bast toward **pinkish-mauve** under cool forest sky (`NS_SKY_COL = (0.68, 0.83, 1.02)`).
   * **Exact Linear Albedo Targets (Physically Calibrated for Pacific Northwest Redwood/Cedar):**

| Bark Anatomical Layer | Linear RGB Target | Roughness Range | Where It Appears |
| :--- | :--- | :---: | :--- |
| **Deep Split / Fissure Shadow** (`split`) | `(0.018, 0.008, 0.005)` – `(0.044, 0.015, 0.009)` | `0.62 – 0.72` | Deepest `recess` inside primary/secondary V-cuts & overhangs |
| **Exposed Fibrous Bast** (`bast`) | `(0.135, 0.052, 0.022)` – `(0.245, 0.098, 0.041)` | `0.74 – 0.84` | Freshly split furrow walls, shredded inner fibres (`fiber * vec3f(0.58, 0.31, 0.17)`) |
| **Weathered Silver-Grey Rind** (`rind`) | `(0.165, 0.162, 0.156)` – `(0.265, 0.262, 0.254)` | `0.86 – 0.96` | Sun-oxidized outer plates & **curling raised shoulders** (`exposed` mask, `35–55%` area coverage on sunlit ridges!) |
| **Abraded Chip Wall / Fray** (`chip_wall`) | `(0.210, 0.145, 0.088)` (warm buff-tan edge) | `0.90 – 0.96` | Transverse snapped fibre ends where silver rind flakes off |
| **Damp Furrow Moss** (`moss`) | `(0.034, 0.064, 0.019)` – `(0.072, 0.104, 0.028)` | `0.86 – 0.93` | Deep damp crevices (`opening + 0.37*damp`), creek-facing flanks, basal root flare (`y < 2.2 m`) |
| **Crustose Lichen Flecks** (`lichen`) | `(0.195, 0.220, 0.165)` (pale sage-ash) | `0.90 – 0.95` | Sparse `3–8%` patchy medallions on drier upper rind plates (`h > 1.2 m`, sheltered from direct splash) |

#### Scale C — Micro-Fibre Anisotropy, Flakes & Ecological Grounding (`0.3 mm – 5 mm`)
* **Eliminate Waxy Specular on Sunlit Trunks (`cam0` right, `cam2` right):**
  * Keep `continuum_bark.wgsl`'s 4th-power LOD flake roughness folding (`pow(base_roughness, 4) + (1 - fabric_gain^2) * flake_var`) and clamp `base_roughness` to **`[0.68, 0.97]`** on dry bark (oxidized silver rind `+0.07`, damp recesses `-0.08`).
  * Ensure fine longitudinal `wood_fabric` + `flakes` (`0.014 × 0.047 m`) inject crisp transverse normal slopes (`slope.x` >> `slope.y`) so sunlight raking across the right trunk breaks into **hundreds of crisp vertical fibrous highlights** instead of smooth cylindrical bands.
* **Furrow Moss & Basal Capillary Skirt (Fix Vertical Trunk Exclusion):**
  * Compute trunk moss **directly in `solid_fs`** from the bark's own `opening`, `damp`, height above ground `h_ground = p.y - bed(p.xz).p.y`, and creek-facing humidity `humid = smoothstep(0.0, 1.0, -dot(n.xz, normalize(p.xz - vec2f(ns_creek_x(p.z), p.z))))`:
    * **Basal moss collar (`h_ground < 1.8 m`):** Heavy velvety moss climbing up deep furrows and root flares (`growth.y = 0.85 * exp(-0.55 * h_ground) * (0.45 + 0.55 * humid)`).
    * **Mid-trunk crevice moss (`1.8 m <= h_ground < 5.0 m`):** Thin, broken dark-green moss seams clinging strictly inside sheltered furrow recesses (`growth.y = 0.28 * humid`).
    * **Capillary damp skirt (`h_ground < 0.45 m`):** Darken bark albedo by `0.58–0.75×` and lower roughness by `0.15` along a noisy irregular moisture front where trunk roots sit in damp duff and mossy earth.

---

## 2. Pillar 2 — Killing `cam2` Diamond Leaves & Sculptural PNW Compound Foliage (`+0.25`)

### 2.1 Root Cause of the `cam2` Diamond Disaster
In [`ns_v7_cam2.png`](file:///Users/nicholasbardy/git/loft/out/astra_4h_ravine_ns/final_renders/ns_v7_cam2.png) (top 30% of frame), the canopy reads as giant flat green kites because:
1. [`rs_cedar_spray`](file:///Users/nicholasbardy/git/loft/stdlib/botany/rooted_sprays.wgsl#L232) emits every sub-branchlet as a **single 4-vertex `rs_diamond(...)`**, and [`planting.wgsl:97`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/planting.wgsl#L97) stretches it by **`1.74×` length and `+0.78` width**, creating 15–25 cm flat diamond polygons right above the lens.
2. [`rs_bough`](file:///Users/nicholasbardy/git/loft/stdlib/botany/rooted_sprays.wgsl#L213) (Redwood, `organ 10u`) uses a 2-quad `rs_fold` paddle inflated by `1.36×` in `planting.wgsl:106`—looking like broad pointed knives instead of feathered needle sprays.
3. [`planting.wgsl:76`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/planting.wgsl#L76) sets `NEAR_BLADE = 0.55`, starving foreground **Sword Ferns** (`cam0` bottom-left) and **Salal** into sparse, spiky wire-twigs!

### 2.2 Exact Botanical Geometry + Procedural Silhouette Cutout Specs

Keep the fast rasterized `botany_pass` (`Flora` + `PlantInst`), but upgrade **both** geometry curvature and fragment-level analytical compound-leaf cutouts in `leaf_fs` (and matching `leaf_shadow_fs` alpha test so sun shadows cast **real lacy needle dapple**!):

| Species (`organ`) | Geometry Upgrade (`planting.wgsl` / `rooted_sprays.wgsl`) | Procedural Compound Silhouette in `leaf_fs` & `leaf_shadow_fs` | Color, Translucency & Specular |
| :--- | :--- | :--- | :--- |
| **Western Red Cedar** (`9u`) | **Kill `rs_diamond` + `1.74×` inflation.** Replace each sub-spray with a **3-segment curved drooping plume** (`rs_grid` 1×3 or 2×3 quads with J-curve droop & transverse cupping). Prune/lift any spray within `0.85 m` of `cam2` eye. | **Scalloped braided scale-leaf fan:** Evaluate a hierarchical pinnate lobe SDF in `f.uv` (1 central stem + 5–7 opposing overlapping flattened scalelet fingers angled at `34°`, each with rounded scalloped tips and `15–25%` lacy sky-admitting negative space). Band-limit alpha edge by `fwidth`/footprint so distant sprays stay lush without aliasing! | Deep cedar-olive base `(0.032, 0.088, 0.026)` → warm sunlit chartreuse-gold scale tips `(0.115, 0.195, 0.048)`; strong warm backlighting (`trans = 0.52`), matte-waxy `rough = 0.48`. |
| **Coast Redwood** (`10u`) | **Kill `rs_fold × 1.36` paddles.** Build each lateral shoot as a **2×3 curved compound feather card** gently arching along the bough with slight `±18°` dihedral V-cup. | **Distichous 2-rank needle comb:** Central thin reddish-brown shoot rachis (`|2u-1| < 0.05`) + **14–18 pairs of slender, slightly forward-curved, pointed needles** (`angle 52°`, length tapering elliptically at base and apex, crisp `35–45%` air gaps between needles). Zero polygon corners ever visible! | Rich blue-emerald conifer green `(0.024, 0.078, 0.034)` → fresh lime shoot tips `(0.082, 0.155, 0.042)`; `trans = 0.44`, crisp cuticle highlight `rough = 0.44`. |
| **Western Sword Fern** (`1u, 18u`) | **Remove `NEAR_BLADE = 0.55` starvation!** Restore `1.00–1.12×` full pinna span on foreground rosettes (`fern_site` 0..4) with natural outward fountain arch (`age` gradient from upright young inner fronds to low sweeping mature outer fronds). | **Lanceolate pinna with basal hilt (auricle) & fine serration:** Shape each pinna blade via smooth asymmetric silhouette (classic *Polystichum munitum* thumb-lobe on upper base, gently curved acuminate tip, subtle serrated margin + recessed dark central midvein). Keep `12–16%` aged copper-rust spent fronds (`16u`) drooping around the base! | Deep satin forest emerald `(0.026, 0.098, 0.020)` on mature outer fronds; luminous yellow-green `(0.095, 0.205, 0.030)` on young inner fronds; strong backlit subsurface (`trans = 0.62`), satin `rough = 0.40`. |
| **Salal Understory** (`4u`) | Restore full blade width (`0.88–1.05×`, kill `0.55` shrinkage); add gentle zigzag bend to reddish-brown woody canes (`15u`). | **Thick, cupped ovate-elliptic leathery blade** with subtly toothed margin, impressed midrib & arcuate lateral veins. | Deep glossy evergreen `(0.022, 0.072, 0.026)` to `(0.068, 0.145, 0.038)`; **crisp waxy cuticle specular** (`rough = 0.28–0.34`, `F0 = 0.042`) catching sky & sun glints! |
| **Alder / Vine Maple** (`7u, 8u`) | Break straight stick-like `alder()` trunks with sinusoidal S-curve bend (`±0.14 m`) and mossy grey-brown bark tint; replace tiny `0.55` leaves with natural tiered clusters. | **Doubly-serrated oval alder blade** (or 5-lobed vine maple silhouette on 30% of bank shrubs) with translucent sunlit venation (`veins` modulation). | Fresh deciduous emerald-lime `(0.045, 0.125, 0.026)` → warm backlit gold-green (`trans = 0.50`), `rough = 0.46`. |

---

## 3. Pillar 3 — Continuum Granite Boulders & Stone Lantern Weathering (`+0.15`)

### 3.1 Granite Boulders (`k == 1u, 2u`) — Kill the "Smooth Grey Soap" Look
Look at the "Creek & Pebbles" crop in [`NORTH_SHORE_SIDE_BY_SIDE.webp`](file:///Users/nicholasbardy/git/loft/out/astra_4h_ravine_ns/final_plates/NORTH_SHORE_SIDE_BY_SIDE.webp): the vertical face of the boulder above the waterline is featureless smooth clay.

* **Wire [`continuum_granite.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/materials/continuum_granite.wgsl) (`granite_cut_surface` + `continuum_granite_direct`):**
  * Drive every boulder (`k = 1, 2`) from the Continuum Granite mineral bank (`mafic = 0.16–0.22` for Pacific Northwest Coast Range granodiorite — slightly cooler, salt-and-pepper slate-granite than warm sierra granite), with `joint_scale = 0.55` so **two crisp intersecting fracture joint sets** (`granite_joint_set` family 0 & 1) cut across each 1.5–2.2 m boulder with chipped lips (`rise*bank - depth*cut`), faint white **aplite quartz veins** (`granite_vein_filtered`), and **gravity-projected runoff stain trails** descending from the upper joints!
  * Add **reciprocal mica micro-flake specular** (`continuum_granite_direct`, `coverage = 0.12`, `alpha = 0.25`) so raking sun rays spark subtle crystalline pinpoints across dry fractured faces.
  * Increase boulder geometric facet crispness slightly (`mantle()` bedding `BEDDING_STRENGTH = 0.72` + subtle stepped planar cleavage ledges on dry flanks, keeping water-worn toes rounded).
* **4-Band Ecological Vertical Zonation (Essential for Creek-Boulder Realism):**
  1. **Submerged Zone (`h < 0.0`):** Wet dark granodiorite (`albedo * 0.42`), coated with thin olive-umber **river-silt / periphyton biofilm** `(0.048, 0.056, 0.032)` on upward-facing submerged ledges.
  2. **Capillary Splash Collar (`0.0 <= h < 0.14 m`):** Uneven, porosity-modulated dark wet band (`h_cap = 0.09 + 0.06 * grain3(4.5*p) + 0.05 * seam_opening` — **never a ruler-straight horizontal stripe!**), darkening albedo `0.48×` and dropping roughness smoothly from `0.72` dry to `0.15–0.24` glossy wet film right at the meniscus.
  3. **Dry Fractured Granite & Lichen Belt (`h >= 0.14 m`, `n.y < 0.55`):** Exposed salt-and-pepper crystalline granite (`linear 0.11–0.19`) accented with:
     * **Dark rainwater runoff streaks** descending `15–35 cm` directly beneath overhanging moss cushions (`stain` + `moss_drip` mask),
     * **Iron-oxide warm ochre patina** `(0.26, 0.18, 0.11)` along chipped joint banks,
     * **Crustose lichen medallions** (pale grey-sage `(0.22, 0.25, 0.19)`, matte `rough = 0.91`, irregular 4–12 cm rings covering `10–18%` of sheltered dry rock faces).
  4. **Plush Moss Cushion Crowns (`n.y >= 0.45`, `h > 0.11 m`):** Keep `north_shore_v7`'s strong cushion geometry, enrich tonal depth (deep shadowed pine-emerald pockets `(0.012, 0.034, 0.009)` vs. golden-chartreuse sunlit gametophyte tips `(0.135, 0.215, 0.032)`), add a `1–3 cm` **dark humic contact shadow** on granite right under the moss lip, and concentrate `TUFT` fringe geometry along camera-facing boulder silhouettes (`cam0`, `cam1`).

### 3.2 Hero Stone Lantern (*Tōrō*, `k == 7u, 8u, 9u`) — From Clean Plaster to 80-Year-Old Carved Aji Granite
In [`ns_v7_cam1.png`](file:///Users/nicholasbardy/git/loft/out/astra_4h_ravine_ns/final_renders/ns_v7_cam1.png), the lantern is the focal centerpiece. Elevate it from clean beige stone to museum-grade weathered carved granite:
1. **Bush-Hammered Aji Granite Substrate (`finish == 1u`):** Replace flat `tone = 0.17–0.24` with **Continuum Granite (`finish = 1u`, fine 1.5–3 mm crystalline salt-and-pepper grain)** tinted warm pale Shirakawa/Aji grey-buff `(0.24, 0.23, 0.21)` linear, with crisp micro-chisel pitting (`chip` normal relief) and faint crystalline mica glints in sunbeams.
2. **Roof (*Kasa*, `k == 8u`) Bio-Weathering:**
   * **Moss cushions in concave roof valleys & finial (*hōju*) neck (`ring 10..16`, `n.y > 0.35`):** Increase roof `retain` from `0.28` to **`0.55`** specifically in the concave hip valleys and the lotus-bud collar, with delicate pale-sage crustose lichen specks across the sun-exposed upper roof slopes.
   * **Upturned Eave Drip Stains:** Dark damp algae-soot streaking (`(0.055, 0.068, 0.042)`) clinging to the carved drip-edge lip and underside soffit (`n.y < -0.15`), tracing rainwater drainage off the four upturned corners.
3. **Firebox (*Hibukuro*, `k == 7u, 8u, 9u`) Storytelling:**
   * **Thermal Soot Halo:** Soft velvety charcoal-soot darkening (`albedo * mix(1.0, 0.36, soot)`, `rough = 0.94`) on the underside ceiling directly above `NS_FLAME_POS` (`k == 8u`, `ring <= 2`, radial falloff `exp(-r^2 / 0.018)`).
   * **Oil-Dish / Wax Sill Patina:** Darken and slightly glaze (`rough = 0.38`) the shallow circular dish (`k == 7u`, `y > 0.527`) directly under the flame so it catches warm golden specular reflection.
   * **Chamfer Edge Polish:** Subtly brighten (`+8%`) and smooth (`rough -0.06`) the sharp outer chamfer edges of the 4 firebox posts (`k == 9u`) where decades of rain and hands wore off surface grime.
4. **Pedestal (*Kiso*, `k == 7u`) Rooted Seating:**
   * Add an irregular **8–12 cm dark capillary damp band + creeping emerald moss tendrils** climbing from the host boulder (`id = 0`) onto the lower flared plinth (`y < 0.11 m`), with strong ground-contact cavity AO (`0.42`) right at the stone-on-stone seam.
5. **Incandescent Flame Core (`k == 10u`):**
   * Push the inner flame core slightly hotter (`vec3f(8.5, 5.4, 2.2)`) with a crisper blue-violet oxygen base (`t < 0.12`) and softer translucent amber outer mantle so ACES rolls the core into luminous warm-ivory without flattening into opaque orange paint.

---

## 4. Pillar 4 — Crystalline Creek Optics, Hydrodynamic Riffles & Lantern Reflections (`+0.15`)

### 4.1 Fixing Milky Water & Polka-Dot Streambed (`cam0`, `cam2`)
1. **Lower the Turbid In-Scatter Floor (`water_and_finish.wgsl:156`):**
   * Current `mix(vec3f(0.012, 0.049, 0.037), sample_path.rgb, tr)` injects a milky grey-green fog into shallow pools.
   * Replace with **gin-clear cold Pacific Northwest mountain-creek optics**:
     * Deep-pool scatter floor: **`vec3f(0.0035, 0.017, 0.014)`** (deep, translucent emerald-jade, never chalky).
     * Shallow-margin absorption (`depth < 0.18 m`): lower extinction multiplier (`0.58×`) so submerged river cobbles and golden sun caustics read **razor-sharp** near the banks; steepen into cool cedar-emerald Beer-Lambert absorption `(1.45, 0.58, 0.68)` in pools (`depth > 0.35 m`) for rich teal-emerald depth gradient matching the Ravine Reference.
2. **Replace "Coins on Beach Sand" with Imbricated PNW River Cobble Armor (`world_passes.wgsl`):**
   * Look at `cam2` bottom-center: pale tan sand with sparse grey pebble discs.
   * Darken submerged creekbed base sediment (`k == 0u`, `sediment > 0`) from pale beach sand to **wet dark basalt-slate gravel & sunken redwood-tannin silt** (`albedo * vec3f(0.28, 0.32, 0.34)`), increase `hp_gravel` / `ri_pebble3d` cobble packing density (`2.2×` coverage with 3 overlapping size octaves: 12–25 cm boulders, 4–10 cm river cobbles, 1–3 cm coarse gravel) and widen stone mineral diversity (dark charcoal basalt, slate blue-grey, warm iron-stained granite, occasional wet ochre quartz), plus faint submerged dark reddish-brown sunken redwood bark/twigs in quiet eddies.
3. **Sharpen Refracted Sun Caustics (`solid_fs:564`):**
   * Relax `fp < 0.05` caustic cutoff to `fp < 0.095` and boost sunlit caustic peak contrast by `1.45×` (clamped cleanly before tonemapping) wherever the sun shaft hits the creek (`cam0` bottom-right & mid-creek, `cam2` foreground pool and below the central riffle).

### 4.2 Killing Airbrushed Fog Riffles (`cam2` Central Stepping-Stone `id=8`)
Look at [`ns_v7_cam2.png`](file:///Users/nicholasbardy/git/loft/out/astra_4h_ravine_ns/final_renders/ns_v7_cam2.png) center: the foam around the central mossy boulder looks like airbrushed white smoke.
* **Hydraulic Flow Anatomy (3 Distinct Optical Components):**
  1. **Glassy Standing Bow-Wave & Dark V-Chute:** Immediately upstream and flanking boulder `id=8`, render a **steep, smooth, foam-free glassy water tongue** (`cover` suppressed in the fast laminar acceleration crest, strong directional wave gradient `w.grad`) that refracts the dark bed and reflects bright sky sharply.
  2. **Crisp Cellular Bubble-Lace Webbing (Not Smooth Gaussian Fog):** Replace soft `cw_value_noise2` foam alpha with a **2-octave ridged cellular / Voronoi bubble-net** advected along streamlines (`stream_coord`, stretched `5×` in chute, `2×` in eddies): thin bright white bubble-wall filaments (`foam_web = pow(smoothstep(0.42, 0.86, ridge), 1.6)`) enclosing **clear dark-emerald water windows** where the streambed remains visible!
  3. **Sparkling Specular Micro-Glints & Trailing Froth Filaments:** Break downstream foam into discrete tapered whitewater ribbons (`width 3–8 cm`) with crisp sun specular glints (`rough = 0.08–0.14`) along the aerated crests, keeping bubble haze (`fall_fs`) subtle and tightly hugged to the hydraulic jump toe (`max alpha 0.045`, cellular breakup).

### 4.3 Glassy Mirror Contrast & Shimmering Lantern Water Reflection (`cam0`, `cam1`)
* **Remove Muddy Reflection Floor:** In [`water_and_finish.wgsl:206`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/water_and_finish.wgsl#L206), drop `canopy_floor` from `vec3f(0.018, 0.038, 0.034) + 0.30*sky` down to **`vec3f(0.005, 0.012, 0.010) + 0.14*sky`** so dark redwood trunks and overhanging canopy reflect as **rich, glossy, dark-mirror silhouettes** contrasting sharply against bright sky patches!
* **Restore Micro-Ripple Specular Clarity:** Add a subtle fine capillary wind/current ripple octave (`k = 28–55 rad/m`, amplitude `0.4–0.9 mm`, footprint-filtered) into `water_fs` normal perturbation so reflections dance with authentic liquid crispness rather than flat planar blur.
* **Hero Warm Lantern Reflection in Creek (`cam0` & `cam1`):**
  * Expand [`wick_hit`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/water_and_finish.wgsl#L161-L178) so reflections of the **lit firebox interior & amber sill** (radius `0.21 m` around `NS_FLAME_POS`, occluded by the 4 lantern posts and roof lip) survive ripple distortion—producing an iconic, **rippling vertical column of warm golden-amber reflection** shimmering on the dark emerald water directly below the lantern boulder in `cam0` (`x = 500..700, y = 520..710`) and `cam1` (`x = 180..420, y = 550..720`).

---

## 5. Lighting, Value Architecture & Look-Dev Gates (8.6+ Verification Checklist)

### 5.1 Atmospheric & Contrast Discipline (Matching the Ravine Reference)
* **Value Separation:** Keep foreground & midground mist (`dist < 5.5 m`) ultra-clean (`mist_at` start pushed from `3.5 m` → `4.8 m`, gentle ramp) so foreground redwood bark, mossy boulders, and dark emerald water hold **deep, rich blacks (5th percentile luma ~0.015–0.025)** while preserving the magical backlit golden mist cathedral in `cam2` (`z < -6 m`)!
* **Warm-Sun vs. Cool-Forest-Shade Chromatic Tension:**
  * Sunlit hits: warm golden-amber `(6.6, 5.7, 4.4)` catching silver-grey bark shoulders, glowing translucent fern pinnae, sparkling mica granite, and creek caustics.
  * Shadow fill: cool cedar-emerald sky & canopy bounce so shaded cinnamon bark recesses and shadowed boulder flanks stay rich and atmospheric—never flat grey.

### 5.2 Mandatory Visual Acceptance Gates (Falsifiable Before Declaring 8.5+)

Every candidate build of `north_shore_v8` MUST pass **all 6 look gates** on full `1280×720` renders + `220×220→512` native detail crops:

1. **Gate 1 — Two-Layer Old-Growth Bark Crop (`cam0` left trunk & `cam2` right trunk):**
   * Clearly readable **cool silver-grey peeling outer rind shoulders** (`≥ 30%` ridge area) contrasting against **warm fibrous cinnamon-rust inner bast** (zero mauve/pink shift, zero chocolate-clay smoothness).
   * At least **1 visible healed branch knot / callus scar** on hero foreground trunks and **damp green moss climbing basal crevices** (`y < 1.8 m`) with crisp vertical shadow cuts in trunk silhouette.
2. **Gate 2 — Zero Diamond Leaves (`cam2` upper 35% + `cam0`/`cam1` overhangs):**
   * Zero 4-vertex polygon corners or flat diamond kites anywhere in `cam2`. Individual **redwood needle tips** and **scalloped cedar scale lace** resolve cleanly against the bright sunlit mist, casting dappled lacy shadows.
3. **Gate 3 — Lush Foreground Ferns & Glossy Salal (`cam0` bottom-left & bottom-right):**
   * Sword ferns form dense, arching pinnate rosettes (no bare stick-figures); salal leaves display full cupped ovate blades with crisp sky/sun cuticle glints.
4. **Gate 4 — Continuum Granite Boulder & Weathered *Tōrō* (`cam1` + "Shrine & Moss" / "Creek & Pebbles" crops):**
   * Boulders show crisp **intersecting fracture joints, crystalline salt-and-pepper feldspar/quartz/mica grain, faint mica glints, crustose lichen patches, and an irregular capillary wet fringe** (zero smooth grey soap walls).
   * Lantern displays **Aji granite speckle, roof valley moss, dark eave drip streaks, firebox ceiling soot, capillary moss-seated plinth**, and a luminous white-gold flame core.
5. **Gate 5 — Crystalline Creek, Cellular Riffle & Lantern Reflection (`cam0` & `cam2`):**
   * Shallow water reveals **tightly packed dark river cobbles & crisp sun caustics** (zero coins-on-sand); deep pools grade to **clear dark emerald-jade** (zero milky green fog).
   * Riffle around central boulder `id=8` (`cam2`) reads as **glassy dark hydraulic water + crisp cellular bubble-lace webbing** (zero airbrushed smoke).
   * Warm **rippling golden lantern reflection** dances clearly on the dark creek surface below the shrine in `cam0`.
6. **Gate 6 — Quantitative & Architecture Guardrails:**
   * `cam0` mean luma `0.26–0.29`, `cam1` `0.27–0.30`, `cam2` `0.22–0.26`, `clipW ≤ 0.2%`, `< 5%` crushed pixels (`< 0.02` in `cam2`), `0` Rust edits in `crates/`, total allocation `< 75 MiB`, deterministic CPU/WGSL check green.
