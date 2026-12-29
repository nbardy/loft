# Audit: Newly Merged `fern_bank` Botany Stdlib Modules

**Scope:** Read-only audit of the 9 newly merged WGSL modules under `stdlib/botany/` (`fan_palm.wgsl`, `maidenhair.wgsl`, `river_bamboo.wgsl`, `stream_orchid.wgsl`, `epiphytes.wgsl`, `understory.wgsl`, `cuticle.wgsl`, `washed_leaf.wgsl`, `ribbon_grass.wgsl`), cross-checked against `scenes/fern_bank/` reference integration and target scenes `scenes/ravine_loft/` and `scenes/north_shore_v7/`.

**Key Architectural Insight:** Unlike `rooted_sprays.wgsl` / `gorge_flora.wgsl` (which pre-bake `FloraVertex` quads into storage buffers), all 9 modules are **stateless procedural vertex-index generators** (`@builtin(vertex_index) -> vertex`) paired with **physically-grounded, footprint-filtered linear tissue shaders** (`fwidth`-aware periodic ridge/Gaussian integration, Beer-Lambert spectral transmission, and GGX $\alpha^2$ roughness broadening). They require **zero** `Flora` table capacity.

---

## 1. Module Dependency Graph & Prerequisites

```text
stdlib/noise/bcc_field.wgsl  (required for bcc_noise)
    └── cuticle.wgsl  (also requires understory.wgsl + epiphytes.wgsl)
            └── washed_leaf.wgsl

stdlib/botany/understory.wgsl  (base module, no imports)
    ├── epiphytes.wgsl
    ├── river_bamboo.wgsl
    ├── stream_orchid.wgsl
    └── maidenhair.wgsl  (uses only the UnderstoryLeaf return struct; own vertex struct)

Standalone (no imports):
    ├── fan_palm.wgsl
    └── ribbon_grass.wgsl
```

> **Name-collision warning:** `scenes/ravine_loft/ravine_loft.wgsl:34` already contains `//@import "understory.wgsl"` referring to the local `scenes/ravine_loft/understory.wgsl` (252 lines, bare cylinder `bamboo()` + shelf/cleft placement). Always import the stdlib module by explicit path `../../stdlib/botany/understory.wgsl` (and rename or namespace if combining inside one shader).

---

## 2. Species & Geometry Generator Catalog

All geometry functions emit **two-sided triangle lists in metres (+Y up)** with **deterministic wind/pose when `(seed, root, size/height, t)` are held identical across beauty and depth/shadow passes**.

| Module | Function Signature | Vertex Count Const | Breakdown (Vertices) | Returned Struct | Kind IDs | Notable Structural Features |
| --- | --- | --- | --- | --- | --- | --- |
| [`understory.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/botany/understory.wgsl) | `fern_vertex(i: u32, seed: u32, root: vec3f, n: vec3f, size: f32, t: f32)` | `US_FERN_VERTICES = 62208u` | 12 fronds × 5,184 (`672` rachis [28×4×6] + `4,512` pinnae [47×96]) | `UnderstoryVertex` | `0.` pinna, `1.` rachis | Coiled crozier unrolling from base; wall-deflected azimuths; forward auricle tooth & occasional bite notches; pinnae attach to drawn stem edges so tight young spirals never detach. |
| [`understory.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/botany/understory.wgsl) | `bryophyte_vertex(i: u32, seed: u32, root: vec3f, n: vec3f, size: f32, t: f32)` | `US_BRYOPHYTE_VERTICES = 252u` | 84 tris/tuft (roll via `us_random(seed+17u)`: `<0.77` rosette, `<0.962` feather, else capsule) | `UnderstoryVertex` | `1.` stem, `2.` phyllid, `3.` capsule | Three moss growth habits at identical fixed vertex cost; feather leaves meet exact triangular stem ring nodes; fruiting capsule features curved seta and raised lid. |
| [`understory.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/botany/understory.wgsl) | `star_moss_vertex(i: u32, k: u32, p: vec3f, n: vec3f, span: f32, tone: f32)` | `US_STAR_VERTICES = 192u` | `48` stem (2×4×6) + `6×24` folded diamond leaves | `UnderstoryVertex` | `1.` stem, `2.` leaf | Near-field colony moss; folded costa with shoulder below fine tip; leaves anchor at actual stem rings. |
| [`epiphytes.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/botany/epiphytes.wgsl) | `epiphyte_vertex(i: u32, family: u32, seed: u32, root: vec3f, n: vec3f, size: f32, t: f32)` | `EPIPHYTE_VERTICES = 3456u` | `family=0`: 12×288 (nest fern)<br>`family=1`: 6×576 (taro: 144 petiole + 432 shield)<br>`family>=2`: 3×1152 (fan palm: 144 petiole + 1,008 fan) | `UnderstoryVertex` | `6.` nest, `7.` taro, `8.` palm blade, `9.` petiole | Wall spiral compression (`1 - 0.62*wall`); **overhang pitch clamp** prevents young stalks starting inside rock ceilings; nest fern has corrugated wave margins + bites; taro uses 2× sector doubling around peltate hub; fan palm keeps inner pleats joined and curls/breaks only past split. |
| [`fan_palm.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/botany/fan_palm.wgsl) | `palm_vertex(i: u32, seed: u32, base: vec3f, lean: vec2f, height: f32, crown: f32, clock_s: f32)` | `fp_verts = 48384u` | `4,704` closed trunk/caps (`4,608` + `96`) + 10 fronds × `4,368` (`768` rachis + `3,600` [50×72] leaflets) | `PalmVertex` *(own struct)* | `-1.` timber bark, `8.` leaflet, `9.` stalk | 16-sided fluted trunk with root flare (heel extends `0.014*height` below `base`), leaf scars, top 10 displaced trunk quads recycled as rachis tip lids so moving sockets stay sealed; parallel-transported leaflet frames avoid vertical flip; old fronds curl into torn straw skirt. |
| [`maidenhair.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/botany/maidenhair.wgsl) | `maidenhair_vertex(i: u32, seed: u32, root: vec3f, n: vec3f, size: f32, t: f32)` | `mh_vertices = 9216u` | 8 fronds × `1,152` (`144` spine + 3 branches × `336` [`72` tube + 4×`66` leaflets]) | `MaidenhairVertex` *(own struct)* | `10.` scalloped fan, `11.` black stem | Recommended `size` `0.38–0.9 m`. Smoothly blends wall-hanging vs ground-spreading crown (`smoothstep(0.32, 0.92, n.y)`); delicate scalloped pleated fan rim survives backlighting; fine stalks stay welded to stem ring edges in wind. |
| [`river_bamboo.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/botany/river_bamboo.wgsl) | `river_bamboo_vertex(i: u32, seed: u32, base: vec3f, lean: vec2f, height: f32, t: f32)` | `BMB_VERTICES = 13824u` | `5,820` culm/caps (`5,760` + `60`) + `2×384` sheaths + `6×1,206` sprays (`126` twig + `300` blades + 2×`390` fork/blades) | `UnderstoryVertex` | `19.` culm/twig, `20.` leaf, `21.` sheath | Recommended `height` `3.5–6.5 m`, `|lean| < 0.5*height`. Asymmetric raised nodal collars, shorter basal/apical internodes, alternating papery sheaths (intact hood vs torn basal cuff), alternating branching sprays with wind-flexed lanceolate blades. |
| [`stream_orchid.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/botany/stream_orchid.wgsl) | `stream_orchid_vertex(i: u32, seed: u32, root: vec3f, n: vec3f, size: f32, t: f32)` | `SO_VERTICES = 6912u` | `144` bulb + `5×216` leaves + `480` scape + `4×1,176` blossoms + `2×252` buds | `UnderstoryVertex` | `1.` bulb/stem/pedicel, `12.` leaf, `13.` tepal, `14.` lip, `15.` anther, `16.` calyx | Recommended `size` `0.20–0.40 m`. Complete articulated orchid: pseudobulb, arched scape leaning toward opening, 4 sequential flowers (3 sepals + 2 petals + divided labellum + closed-cap column/anther), 2 unopened buds. Gravity keeps lips upright on vertical walls. |
| [`washed_leaf.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/botany/washed_leaf.wgsl) | `washed_leaf_vertex(i: u32, seed: u32, contact: vec3f, n: vec3f, heading: vec3f, length_m: f32, wet: f32)` | `WL_VERTICES = 384u` | 4 cols × 16 rows × 6 | `UnderstoryVertex` | `22.` (`fern_bank` adds `0/1` wet bit → `22/23`) | Nonnegative height over supporting tangent plane with zero height/slope at middle contact; wetness flattens curl (`1 - 0.82*wet`); 8-bit quantized `age`/`tone` keep beauty & depth silhouettes identical; uncut blade UVs make torn notches cleanly cut veins. |
| [`ribbon_grass.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/botany/ribbon_grass.wgsl) | `ribbon_grass_vertex(i: u32, seed: u32, root: vec3f, n: vec3f, span: f32, t: f32, broad: bool)` | `ribbon_grass_vertices = 4608u` | Narrow (`false`): 3×8 blades × (2×16×6)<br>Broad (`true`): 8 blades × (6×16×6) | `RibbonGrassVertex` *(no `kind` field)* | Caller-assigned (`fern_bank` uses `17.` narrow, `18.` broad) | Inextensible 16-link chord chain driven by mean flow `(-0.039, 0, 0.156) m/s` + advected traveling eddies (`2.5 rad/m` phase lag along blade). Shortest-rotation transport eliminates vertical pole flips. Broad mode has corrugated petiole-to-lamina blade with occasional notches. |

### Vertex & Tag Packing Contract (Crucial Gotchas)
1. **Three vertex structs share identical layout** (`p, n, uv, kind, age, tone`) *except* `RibbonGrassVertex` omits `kind`. Define a tiny wrapper/conversion if multiplexing into one pipeline.
2. **21-bit tag minimum:** `fern_bank` packs `(kind + 1) * 65536 + (age_8 << 8) + tone_8` (since `kind` reaches `23u`, `24 * 65536 = 1,572,864 < 2^21`). Current `ravine_loft` / `north_shore_v7` `FloraVertex` tags pack `organ | (key << 8) | (age << 24)` — **incompatible** without reserving a separate draw pass or tag bit!
3. **`fan_palm.wgsl` has no bark or leaflet tissue function:** callers must supply timber shading for `kind = -1.` and route `kind = 8., 9.` through `epiphyte_leaf()` (and optionally `cuticle()` for `8u`).
4. **`maidenhair.wgsl` kind `11.` stems** have no tissue function; file header specifies linear albedo `(.018, .012, .008)`, zero transmission, roughness `.39`.
5. **No `world-up` flip / seam safety:** `fan_palm` closes its trunk seam via modulo wrapping before `sin/cos`; `ribbon_grass` uses shortest-rotation transport; `stream_orchid` uses constant-binormal curved rings; `maidenhair`/`epiphytes` project onto support planes safely near poles.

---

## 3. Shading, Tissue & Cuticle Function Catalog

All shading functions return **linear reflectance & transmission** (fractions of incident light; never baked exposure). Evaluate `fwidth(uv)` **in uniform control flow before branching on `kind`**.

| Module | Function Signature | Derivative Param | Handles Kinds | Key Optical / Micro-surface Behavior |
| --- | --- | --- | --- | --- |
| [`understory.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/botany/understory.wgsl) | `understory_leaf(uv: vec2f, kind: f32, age: f32, tone: f32, fp: f32, underside: bool) -> UnderstoryLeaf` | `fp = max(fwidth(uv.y), 0.22*fwidth(uv.x))` | `0u` fern, `1u` stalk, `2u` moss, `3u` spore case | `us_stripe` box-filtered periodic triangular veins; underside fertile sori on mature fern pinnae; Beer-Lambert `0.52 * exp(-vec3f(7.7, 4.15, 11.8)*mm)`; Toksvig GGX $\alpha^2$ broadening on fern. |
| [`epiphytes.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/botany/epiphytes.wgsl) | `epiphyte_leaf(uv: vec2f, kind: f32, age: f32, tone: f32, fp: f32) -> UnderstoryLeaf` | `fp` (same as above) | `6u` nest, `7u` taro, `8u` palm, `9u` stem | Shared `ep_lamina` computes Beer-Lambert `0.54 * exp(-sigma*(depth_mm + 0.315*vein + 0.097*dry))` switching green↔dry $\sigma$; GGX broadening `+0.013*unresolved`. No `underside` arg. |
| [`maidenhair.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/botany/maidenhair.wgsl) | `maidenhair_leaf(uv: vec2f, age: f32, tone: f32, du: vec2f, underside: bool) -> UnderstoryLeaf` | `du = fwidth(uv)` | `10u` fan (`11u` stem handled by caller) | Dichotomously forking veins (`mh_ridge`); dark spore cases along folded outer underside lip (`s ≈ 0.89`). |
| [`river_bamboo.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/botany/river_bamboo.wgsl) | `river_bamboo_leaf(uv: vec2f, kind: u32, age: f32, tone: f32, du: vec2f, underside: bool) -> UnderstoryLeaf` | `du = fwidth(uv)` | `19u` culm/twig, `20u` leaf, `21u` sheath | `19u`: pale waxy bloom below node, dark brown sheath scar, raised shoulder, grain. `20u`: midrib + parallel threads + crossveins, lighter underside, dry margins. `21u`: peeling fibrous straw husk. |
| [`stream_orchid.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/botany/stream_orchid.wgsl) | `stream_orchid_leaf(uv: vec2f, kind: u32, age: f32, tone: f32, du: vec2f, underside: bool) -> UnderstoryLeaf` | `du = fwidth(uv)` | `12u` leaf, `13u` tepal, `14u` lip, `15u` anther, `16u` calyx | Forking rose/pink petal veins with translucency; crimson-and-amber freckled labellum throat; cream/gold two-lobed anther cap; blushing bud calyx. |
| [`cuticle.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/botany/cuticle.wgsl) | `cuticle(base: UnderstoryLeaf, uv: vec2f, kind: u32, age: f32, tone: f32, du: vec2f, underside: bool) -> Cuticle` | `du = fwidth(uv)` | **`0u, 4u, 6u, 7u, 8u` only** (others return `slope=0, film=0`) | Returns `{ tissue, slope: vec2f, film: f32 }`. Normal perturbs as `normalize(N - U*slope.x - V*slope.y)` (underside flip already applied; veins bulge out on both faces, 1.24× prouder underside). `film` drives a separate wet dielectric lobe incl. pinned upper-face dew beads. Uses BCC slope variance `0.58471` for GGX $\alpha^2$ broadening. `cu_taro` removes `ep_taro_leaf`'s broad vein halo before adding crisp `cu_rib` veins. |
| [`washed_leaf.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/botany/washed_leaf.wgsl) | `washed_leaf_skin(uv: vec2f, age: f32, tone: f32, du: vec2f, underside: bool, wet: f32) -> Cuticle` | `du = fwidth(uv)` | `22u` (wet in `[0,1]`) | Reconstructs piecewise-linear margin (`wl_edge`) incl. bites; green→gold→rust→dark decay between veins; wet darkening (`1 - 0.31*water`) + wet sheen `film`; reuses `cu_field`, `cu_rib`, `cu_areoles`, `cu_lesion`. |
| [`ribbon_grass.wgsl`](file:///Users/nicholasbardy/git/loft/stdlib/botany/ribbon_grass.wgsl) | `ribbon_grass_leaf(uv: vec2f, age: f32, tone: f32, du: vec2f, underside: bool, broad: bool) -> RibbonGrassLeaf` | `du = fwidth(uv)` | Caller-assigned (`17u`/`18u`) | Built-in `slope: vec2f` (1.25× underside ribs); narrow parallel fibers vs broad sweeping secondary + cross-mesh veins; chlorotic blotches/specks/rust; Beer-Lambert `0.497 * exp(-sigma*mm)` (water attenuation applied outside). |

### Reusable `cuticle.wgsl` Micro-Surface Helpers
`scenes/fern_bank/surface.wgsl` directly reuses these building blocks on species outside `cuticle()`'s switch:
- `cu_field(p, pitch, pixel, key) -> vec4f` (BCC value, 2 slopes, filtered-out power)
- `cu_rib(phase, grad, sigma, du) -> vec3f` (filtered Gaussian rib + analytic gradient)
- `cu_areoles(p, du, warp, key) -> vec3f` (Voronoi vascular loops + pillowed mesophyll)
- `cu_lesion(q, pixel, age, edge, grain, key) -> vec4f` (necrotic core + yellow halo)
- `cu_bead(p, pixel, key) -> vec3f` (pinned spherical-cap water droplet, zero slope at contact)
- `cu_site(ij, seed) -> vec4f` (hash-based cell RNG)

---

## 4. Highest-Visual-Impact Adoption Plan

### Current Gaps in Target Scenes
- **`scenes/ravine_loft/`**: Its local `scenes/ravine_loft/understory.wgsl` renders `bamboo()` as bare tapered cylinders (`organ 15u`, zero branches/sheaths/leaves). Its botany pass already draws `2,301,144` verts (`shadow_botany`: `1,278,168` verts) from a `Flora` storage table of `73,768` rows.
- **`scenes/north_shore_v7/`**: Its `world_passes.wgsl` `species()` function (`lines 594–615`) uses flat/linear-mixed `rho`, scalar `trans`, and scalar `rough` — no veins, no cutout/normal relief, no cuticle film/dew, no spectral transmission, no Toksvig roughness broadening. It currently draws `2,432,796` botany verts (`Flora` capacity `126,792` rows).

### Ranked Top Adoptions

#### Priority 1 — `ravine_loft` (Vertical wet basalt gorge + waterfall + creek)
1. **`river_bamboo.wgsl`** *(Highest immediate upgrade — replaces bare cylinders!)*
   - Swap local `bamboo()` cylinders in `ravine_loft/understory.wgsl` for `river_bamboo_vertex` + `river_bamboo_leaf` (13,824 verts/culm; e.g., 12–18 culms = `166k–249k` verts, zero `Flora` rows). Gains raised collars, waxy nodal bloom, peeling sheaths, and branching wind-swaying leaf sprays overhead.
2. **`maidenhair.wgsl`** *(Signature wet-canyon micro-silhouette)*
   - `9,216` verts/clump. Place 10–16 clumps on damp vertical walls & overhangs near the waterfall splash zone. Automatic wall-hanging habit + fine black stems + backlit scalloped fans will break up flat basalt silhouettes immediately.
3. **`epiphytes.wgsl` (`family=0u` nest fern & `family=1u` taro)** *(Bold focal broadleaves + overhang safety)*
   - Only `3,456` verts/plant! Taro shields & corrugated bird's-nest straps give dramatic scale contrast against `rooted_sprays` fine foliage, and the built-in overhang pitch clamp keeps cliff-face roots from penetrating rock. Pair with **`cuticle.wgsl`** for wet dew beads and Beer-Lambert backlighting right inside the mist cone.
4. **`washed_leaf.wgsl`** *(Lowest-cost ground/boulder realism)*
   - Only `384` verts/leaf! Scatter 60–120 soaked leaves (`wet = 0.85–1.0`) along wet creek benches and boulder tops (`23k–46k` verts total) for unmistakable micro-scale wet dielectric sparkle and decay color variety.
5. **`stream_orchid.wgsl`** *(Hero color accent in foreground rock clefts)*
   - `6,912` verts/plant; 3–6 hero plants near the camera ledges (plus `cu_bead` droplets) introduce pink/crimson/amber organic focal accents against the moss-green/charcoal gorge.
6. **`ribbon_grass.wgsl`** *(Submerged shallow-creek motion)*
   - `4,608` verts/clump; 8–16 clumps along clear shallow creek edges bring coherent downstream current-lag motion under `water_pass` refraction.

#### Priority 2 — `north_shore_v7` (Coastal/creek conifer-and-fern forest)
1. **`cuticle.wgsl` micro-surface helpers + `understory_leaf` shading upgrade** *(Highest ROI across all existing 2.4M verts!)*
   - Even before adding geometry, replacing `world_passes.wgsl`'s flat `species()` constants with `us_stripe` veins, Beer-Lambert spectral transmission, Toksvig $\alpha^2$ broadening, and `cu_field`/`cu_bead` wet dielectric film upgrades every foreground leaf and fern blade across the entire frame at zero vertex cost.
2. **`epiphytes.wgsl` (`family=0u` nest fern, `family=1u` taro) + `understory.wgsl` (`star_moss_vertex` / `bryophyte_vertex`)**
   - `3,456` verts/epiphyte and `192–252` verts/moss tuft. Drop nest ferns onto creek boulders/trunks and `star_moss_vertex` in near-field stones/lantern surrounds to replace coarse `TUFT` cards with true folded-costa geometry.
3. **`washed_leaf.wgsl`**
   - `384` verts/leaf; scatter wet/drying fallen leaves along the creek waterline, flat stones, and around the lantern base (`30k–60k` verts) for grounded forest-floor realism.
4. **`ribbon_grass.wgsl`** *(In-creek foreground realism)*
   - `4,608` verts/clump; plant narrow & broad submerged ribbons in the shallow creek bed (`ns_creek_x(z)`) to add living current-aligned texture visible through the water layer.
5. **`maidenhair.wgsl` & `fan_palm.wgsl`** *(Selective biome match)*
   - **Maidenhair** fits wet shaded creek rocks naturally (`9,216` verts/clump, 6–12 hero clumps).
   - **Fan palm** (`48,384` verts/tree) is *very high visual impact* in `ravine_loft` as a tropical/subtropical gorge canopy accent (2–4 trees), **not** ecologically typical of `north_shore_v7`'s PNW cedar/redwood/salal biome unless intentionally restyled.

---

## 5. Recommended Integration Pattern (Minimal Changes)

To adopt these modules cleanly without breaking existing `Flora` storage tables or 24-bit `rooted_sprays` tags:
1. **Add a lightweight dedicated draw pass** (e.g., `flora_proc_pass` + `shadow_flora_proc`) reading a compact instance table `(root_size: vec4f, normal_kind: vec4f)` and invoking the stdlib vertex generators directly from `@builtin(vertex_index)`. Zero bloat to `FloraRow`.
2. **Import order in WGSL:**
   - `../../stdlib/noise/bcc_field.wgsl`
   - `../../stdlib/botany/understory.wgsl` *(watch local `ravine_loft/understory.wgsl` name collision!)*
   - `../../stdlib/botany/epiphytes.wgsl`
   - `../../stdlib/botany/cuticle.wgsl`
   - Any species modules needed (`river_bamboo.wgsl`, `maidenhair.wgsl`, `stream_orchid.wgsl`, `washed_leaf.wgsl`, `ribbon_grass.wgsl`, `fan_palm.wgsl`).
3. **Uniform-flow derivatives & tangent frame:** compute `du = fwidth(uv)`, `fp = max(du.y, 0.22*du.x)`, and screen-space leaf UV tangent vectors `(across, along)` (see `scenes/fern_bank/surface.wgsl:275–285`) *before* branching on `kind`.
4. **Reuse scene GI/shadow rig:** feed returned `(albedo, transmission, rough, film)` directly into existing `Bounce`/`Opening`/`SunShadow` shading + one wet GGX dielectric lobe weighted by `film` (and `rough` broadened by `cuticle()`).
5. **Exact parity in shadow pass:** pass the exact same `(seed, root, n, size, t)` in both shadow and beauty passes — especially for `washed_leaf_vertex`, `river_bamboo_vertex`, and `palm_vertex`.
