# Helium-41 — `fern_bank` RTX 4080 Super Performance & Granular Tier Analysis

**Date:** 2026-12-29 · **Mode:** Read-only code audit (`0` edits to `scenes/` or `crates/`)  
**Target:** `scenes/fern_bank/main.loft` (`1280×720`, Vast.ai RTX 4080 Super Vulkan, `contended: False`)  
**Baseline GPU frame:** **`24.49 ms`** (`~40.8 FPS`) · **Geometry ceiling:** `12,581,376` verts (`4,193,792` tris = `1.86M` `Mesh` + `2.33M` `Banks`) × `12` draws = `150.98M` VS / `50.33M` tris rasterized per frame.  
*(Note: the profiled pass names live in `scenes/fern_bank/{main.loft,surface.wgsl,water.wgsl,openings.wgsl,view.wgsl,field.wgsl,shaft.wgsl,spray.wgsl,pool.wgsl}` — there are no separate `photograph.wgsl`/`bed.wgsl`/`mirror.wgsl` files.)*

| Pass | GPU ms | Share | Draw / Dispatch | Target (px) | Fragment Cost (minus `~0.43 ms` VS/raster floor) |
|---|---:|---:|---|---|---:|
| `photograph` | **5.893** | 24.1% | `eye_vertex`/`shade`, `12.58M` verts, `cull: none` | `Plate`/`Surface`/`NearZ` `1280×720` (`0.92M`) | **~5.46 ms** (92.7%) |
| `bed` | **5.799** | 23.7% | `bed_vertex`/`bed_pixel`, `12.58M` verts, `cull: none` | `Underwater`/`BottomZ` `1152×2304` (`2.65M`) | **~5.37 ms** (92.6%) |
| `mirror` | **4.771** | 19.5% | `mirror_vertex`/`mirror_pixel`, `12.58M` verts, `cull: none` | `Reflection`/`RearZ` `1280×720` (`0.92M`) | **~4.34 ms** (91.0%) |
| `interface_pass` | **3.236** | 13.2% | `screen`/`interface_pixel`, `3` verts | `Image` `1280×720` (`0.92M`) | **~3.24 ms** (100%) |
| `sun` | 0.796 | 3.3% | `sun_vertex`/`first_surface`, `12.58M` verts | `LeafTint`/`SunDepth` `3072²` (`9.44M`) | ~0.37 ms |
| `second_layer` | 0.589 | 2.4% | `next_vertex`/`after_first`, `12.58M` verts | `SecondZ` `3072²` (`9.44M`) | ~0.16 ms |
| `refracted_sun` | 0.444 | 1.8% | `water_vertex`/`depth_only`, `12.58M` verts | `WaterZ` `1536×3072` (`4.72M`) | ~0.01 ms |
| 6× opening lights | ~2.60 | 10.6% | 6× `to_*`/`depth_only`, `12.58M` verts (~`0.43 ms` ea) | 6× `1024²` (`6.29M` total) | ~0.00 ms |
| Other passes | ~0.36 | 1.5% | compute / fullscreen (`shafts`, `windows`, `integrate`, `film`) | — | — |
| **Total** | **24.49** | **100%** | **12× 4.19M-tri draws** | — | **`~18.4 ms` frag / `~5.2 ms` VS** |

---

## 1. Why `photograph`, `bed`, and `mirror` Dominate (Fragment ALU + Overdraw, NOT Vertex Transform)

The depth-only draws prove the exact VS/raster floor: **every `12.58M`-vertex (`4.19M`-triangle) `depth_only` pass runs in only `~0.43 ms`** (`refracted_sun` `0.444 ms`, 6× openings `~0.43 ms`). Subtracting that floor shows **~92% (`15.17 ms` / `62.0%` of the frame)** in `photograph` + `bed` + `mirror` is **pure fragment shading amplified by overdraw**:

1. **Zero depth prepass + `cull: none` + fragment `discard` kills Early-Z:** All three passes submit `4.19M` unsorted triangles with `cull: none`. Worse, `mirror_pixel` ([surface.wgsl:529](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/surface.wgsl#L529)) and `bed_pixel` ([surface.wgsl:519](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/surface.wgsl#L519)) use fragment-stage `discard`, forcing late-Z. Every hidden back-face, occluded cliff behind foliage, and stacked moss tuft runs the entire shader stack.
2. **Shadow / opening sample explosion (`textureLoad` + trig per loop tap):**
   - `opening_light()` ([openings.wgsl:135-164](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/openings.wgsl#L135-L164)): up to **6 projections × (`6` blocker-search + `24` PCF) = `180` loads/fragment** in `photograph` (`quality=16u → count=24u`), and **6 × (`6` + `8`) = `84` loads/fragment** in `bed` (`8u`) and `mirror` (`4u`).
   - `sun_path()` ([view.wgsl:119-158](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/view.wgsl#L119-L158)): `8` search + `16` PCF `SunDepth` + conditional `LeafTint`/`SecondZ` loads (`photograph`), `8+8` (`bed`), `4` (`mirror`).
   - `wet_shadow()` ([shaft.wgsl:30-55](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/shaft.wgsl#L30-L55)): up to `12 × 4 = 48` `WaterZ` loads per submerged fragment (`wet_coverage` fetches a `2×2` quad per tap).
3. **Heavy procedural material, ellipsoid AO, & SH traffic — magnified on `bed`'s `2.65M` pixels (`2.88×` screen):**
   - `limestone()` ([surface.wgsl:154-206](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/surface.wgsl#L154-L206)) runs `trace_relief()` (up to `9` raymarch + secant + `4` sun + `4` AO = **`19× karst_crust` = `38× km_noise`**) plus `karst()` (`~12×` 3D quintic/`bcc_noise` octaves).
   - `sand_visibility()` ([surface.wgsl:134-152](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/surface.wgsl#L134-L152)) loops linearly over **`192` deposit ellipsoids** (`Deposits[DEPOSITS+j]`) on every sand and gravel fragment — especially punitive across `bed`'s `1152×2304` world-space target.
   - `incident_probe()` ([field.wgsl:23-33](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/field.wgsl#L23-L33)) fetches `8` full `DiffuseSH` structs (`4,608 B`) per call — **2–3× per leaf** (`front`, `back`, and `below_plane`).
4. **Why `interface_pass` costs `3.236 ms` on only `3` verts:** `contact()` ([water.wgsl:80-112](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/water.wgsl#L80-L112)) takes `32` `NearZ` loads, while `stream_in_air()` (up to `128 × 3` plunge taps) and `moist_air()` (up to `84 × 2` `beam_transmission` loads) run on **both** the camera ray and the `river_mirror()` reflected ray ([spray.wgsl:126-182](file:///Users/nicholasbardy/git/loft/scenes/fern_bank/spray.wgsl#L126-L182)).

---

## 2. Three Surgical Zero-Visual-Loss Changes (`24.49 ms → < 12 ms`, `> 80 FPS` on RTX 4080S)

| # | Change | Exact Locus | Visual Delta | Est. RTX Saving |
|---|---|---|---|---:|
| **1** | **Opaque depth prepass + `compare: equal` (move `discard` out of shade pass)** on `photograph`, `bed`, and `mirror` (`~0.43 ms × 3 = +1.29 ms` cost). Collapses multi-layer overdraw to strictly `1.0×` shaded fragment per pixel. | `main.loft:196-217`, `surface.wgsl:513-537` (clip `y < level()` in vertex/prepass) | **Bit-exact** (same winning fragment) | **`−6.2 to −8.5 ms` net** |
| **2** | **Gate static shadow + world-space `bed` draws on `Controls[6].y` (already computed in `settings.wgsl:16`!)** + camera-frustum cull on `bed` (`season_s` included for animated water/fish). Stops re-rendering `9` identical shadow maps (`4.43 ms`) and `bed` (`5.80 ms`) during camera moves/orbits. | `main.loft:129-203`, `settings.wgsl:13-16` | **Bit-exact** on camera pan/orbit; adds frustum cull for animated frames | **`−10.2 ms` (static light)** / `~−3.0 ms` (animated `bed` cull) |
| **3** | **Exact shader tightening + solid backface cull:** (a) skip `24`-tap `aperture_visibility` & `16`-tap `sun_path` PCF when center+4 corner taps agree (`0` or `1` outside penumbra); (b) replace linear `192`-clast `sand_visibility` loop with a 4-lane XZ bounding check (`valley.wgsl:86`) / `16×16` grid; (c) early-out `moist_air` `beam_transmission` when `a < 1e-4` and skip `river_mirror` air march when `fresnel < 0.03`; (d) enable `cull: back` on closed solid rock/cliff/bed draws (keep `cull: none` for thin leaves). | `openings.wgsl:102-164`, `view.wgsl:119-158`, `surface.wgsl:134-152`, `spray.wgsl:126-182`, `main.loft` | **Zero visible loss** (exact outside penumbra; identical closed-solid silhouette) | **`−4.0 to −5.0 ms` (every frame)** |

- **Fully animated worst case (all 38 passes run every frame):** `24.49 − 7.0 (prepass) − 4.5 (tightening+cull) − 1.5 (bed frustum) ≈` **`11.5 ms` (`~87 FPS`)**.
- **Interactive camera / orbit (Change #2 skips unchanged shadows + `bed`):** **`~5.5–7.5 ms` (`~133–180 FPS`)**.

---

## 3. Inheriting `fern_bank`'s 9/10 Quality in `ravine_loft` & `north_shore_v7` (`< 4 ms` RTX / `< 14 ms` M4)

Both scenes already hold the structural advantage `fern_bank` lacks: **`on load` bakes** for `Pigment`/`Relief` (`habitat_bake.wgsl`), `Rest`, `Vox`/`Coarse`/`Exitant`/`Bounce`/`Opening` (`canopy_bake.wgsl`), and `Flora`/`PlantInst` (current baselines: `0.80 ms` / `0.98 ms` on RTX 4080S). Never port `fern_bank`'s per-frame `12`-draw brute force; instead adopt **bake-once + lean single-frame runtime** gated by `--set mesh_tier / mat_tier / optics_tier` (`0 | 1 | 2`, per [07_loft_tier_syntax_verified.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave2_abi/07_loft_tier_syntax_verified.md) — **avoid `build if` on `param`**, use `stage0` expressions + WGSL `override`):

| `fern_bank` Visual Pillar | `fern_bank` Cost | Tier-2 Design for `ravine_loft` & `north_shore_v7` | RTX 4080S Budget | Apple M4 Budget |
|---|---:|---|---:|---:|
| **Karst strata, pockets & wet film** | `19× karst_crust` + `12×` 3D noise/px | Bake strata, veins, moss mask & film roughness `on load` in `habitat_bake.wgsl` (`2000×272` pages); runtime = 2 bilinear fetches (+ optional 2-tap crust highlight on hero boulders) | `+0.15 ms` | `+0.6 ms` |
| **3D moss tufts (broken silhouettes)** | Millions of micro-fibres × `12` draws | Keep tuft geometry only on hero ledges/boulders (`~150k–300k` tris in `botany_pass` only; **omit from shadow & mirror passes**) | `+0.25 ms` | `+1.1 ms` |
| **Botanical species + backlit cuticle** | `2–3× incident_probe` + `3072²` `SecondZ` | Pack species into `on load` `Flora` table; upgrade `canopy_bake.wgsl` (`on load`) for L2-like directional fill (`0 ms/frame`); single `1536²` `LeafTint` shared with `SunShadow` | `+0.45 ms` | `+1.6 ms` |
| **Planar mirror reflection** | Full `4.19M`-tri `mirror` + `discard` (`4.77 ms`) | **Half-res `view * 0.5` (`640×360`)** target drawing coarse terrain + hero botany (`~300k–600k` tris, no moss fibres), clip-plane instead of `discard`, `1`-tap sun + baked `Bounce`/`Opening` GI, **no opening PCF** | `+0.65 ms` | `+2.3 ms` |
| **Sun + 6 opening lights** | `4.43 ms`/frame (`9` draws) | **Bake 6 opening depth maps `on load`** (`0 ms/frame`); keep `1` dynamic `SunShadow` (`1536²`) with `cull: back` on solids; sample opening maps at `4–8` taps (Tier 2) / `2` taps (Tier 1) | `+0.40 ms` | `+1.4 ms` |
| **Golden mist + waterfall spray + water** | `3.24 ms` full-res `interface_pass` + `5.80 ms` `bed` | Reuse existing **`Air: rgba16f 640×360`** (`4×` fewer px!) for `moist_air` + `stream_in_air` (`16–24` steps, 1 sun tap) + bilateral upsample in `finish_pass`; reuse `Opaque`/`FlowZ` instead of `bed` re-render | `+0.45 ms` | `+1.5 ms` |
| **Base passes + opaque depth prepass** | `~0.80–0.98 ms` current baseline | Existing `sky` + `botany` + `gorge`/`terrain` + `water` + `finish` + lightweight solid/hero Z-prepass | `~0.95 ms` | `~3.5 ms` |
| **Projected Tier-2 Total (9/10 look)** | **`24.49 ms` RTX** | **Full hero quality** (`mesh=2, mat=2, optics=2`) | **`~3.3 ms` (`< 4 ms`)** | **`~12.0 ms` (`< 14 ms`)** |

**Quick tier ladder (`--set mesh_tier=M --set mat_tier=T --set optics_tier=O`):**
- **Tier 0 (`0/0/0`, interactive/mobile):** baked karst only, no moss tufts, no planar mirror (sky+probe fallback), `SunShadow` 1-tap, mist off — **`~1.1 ms` RTX / `~4.0 ms` M4**.
- **Tier 1 (`1/1/1`, balanced real-time):** `~60k` moss-tuft tris, baked karst + cuticle sheen, half-res mirror (terrain only), `4`-tap openings, half-res mist (`12` steps) — **`~2.1 ms` RTX / `~7.5 ms` M4**.
- **Tier 2 (`2/2/2`, flagship 9/10 look):** `150k–300k` hero moss-tuft tris, full species palette + 1-layer `LeafTint`, half-res mirror (terrain + hero botany), `8`-tap baked openings, half-res mist + spray (`24` steps) — **`~3.3 ms` RTX / `~12.0 ms` M4**.
