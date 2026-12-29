# Beat-2 Fresh-Context Socratic Challenger Verdict (`beat2_challenger_verdict.md`)

> **Author:** Neon-16 — Beat-2 Fresh-Context Socratic Challenger (`socratic-expedition` protocol)  
> **Date:** 2026-12-29 · **Mode:** **READ-ONLY on all source code** (`0 LOC` touched)  
> **Evidence Directly Inspected:**
> - All 6 Stage-A `1280×720` RTX renders: `out/expedition_4h_nature/eval_stageA/{ravine_loft,ns_v7}_cam{0,1,2}.png`
> - RTX baselines & 9/10 reference: `out/expedition_4h_nature/rtx_baseline/{ravine_cam0,ns_v7_cam0,fern_bank_cam0}.png`
> - Stage-B plans & display shaders: `wave2_abi/{00_WAVE2_MASTER_ABI,14_wave3_stageB_master_blueprints,15_ns_3d_bryophyte_moss_transplant}.md`, `stdlib/post/{agx_postfx.wgsl,display.loft,optics.loft}`, `scenes/{ravine_loft,north_shore_v7,fern_bank}/*.wgsl`

---

## Executive Verdict: **`GO_STAGED`** *(REJECT Big-Bang Wave 3 Stage B; Execute B1 → Render Gate → B2)*

**Pre-Launch Hard Gate (Operational Catch):** As of `HEAD` (`ee7fba87`), the 5 Wave 2 branches (`exp/w2-{continuum,foliage,karst-mesh,karst-solid,mirror-gi}`) are **not yet merged to `main`** (`stdlib/materials/continuum_nature*`, `karst_solid_bake.wgsl`, `karst_mesh_bake.wgsl`, `compound_foliage.wgsl`, `planar_mirror.wgsl` do not exist on `main`). **Merge & pass `run_wave2_gate.sh` first**, then launch `Astra-W3-NS` and `Astra-W3-Ravine` on **Stage B1** (4–5 highest-leverage items per scene) before touching **Stage B2**.

---

## 1. Stage-A Visual Reality Check (Pixel-Grounded Critique vs. Baselines & `fern_bank`)

### Measured Luminance & Clipping Telemetry (`1280×720` sRGB PNGs)

| Render | Mean Luma | p50 | p95 | p99 | `W>92%` | `W>97%` | `B<3%` *(Shadow Anchor)* | `topC_max` *(Sky Hole)* |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **`fern_bank_cam0` (9/10 Benchmark)** | `0.238` | `0.199` | `0.594` | `0.717` | `0.00%` | `0.00%` | **`9.06%`** | **`0.868`** |
| `rtx_baseline/ravine_cam0` | `0.215` | `0.149` | `0.551` | `0.702` | `0.00%` | `0.00%` | `4.55%` | `0.685` |
| **`eval_stageA/ravine_loft_cam0`** | `0.274` | `0.245` | `0.556` | `0.916` | **`0.78%`** | `0.00%` | **`0.68%`** *(flat!)* | **`0.953`** *(blown!)* |
| **`eval_stageA/ravine_loft_cam1`** | `0.247` | `0.221` | `0.520` | `0.767` | `0.00%` | `0.00%` | **`0.86%`** | `0.926` |
| **`eval_stageA/ravine_loft_cam2`** | `0.219` | `0.176` | `0.581` | `0.945` | **`2.28%`** | `0.00%` | **`0.60%`** | **`0.968`** *(blown!)* |
| `rtx_baseline/ns_v7_cam0` | `0.272` | `0.251` | `0.594` | `0.747` | `0.02%` | `0.00%` | `0.69%` | `0.847` |
| **`eval_stageA/ns_v7_cam0`** | **`0.335`** | `0.293` | `0.671` | `0.771` | `0.02%` | `0.01%` | **`0.00%`** *(vanished!)* | `0.868` |
| **`eval_stageA/ns_v7_cam1`** | **`0.341`** | `0.301` | `0.709` | `0.858` | `0.05%` | `0.02%` | **`0.12%`** | `0.982` |
| **`eval_stageA/ns_v7_cam2`** | `0.296` | `0.241` | `0.699` | `0.845` | `0.00%` | `0.00%` | `1.49%` | `0.881` |

### A. `ravine_loft` (`eval_stageA/ravine_loft_cam{0,1,2}.png`)
- **What ACTUALLY improved:**
  1. **Teal/cyan botanical cast is eliminated** (`moss_tint` & `organ 2u/3u` teal overrides removed → natural olive-green foliage).
  2. **Midground shadow crush opened up** (`cam0` arch pillar, left cliff foliage, right bamboo bank are readable instead of pitch-black).
  3. **`cam1` pale cyan waterline halo is noticeably reduced.**
- **What REGRESSED badly (MUST fix first in B1):**
  1. **Giant jagged paper-white sky hole (`cam0`: `topC_max = 0.953`, `W>92% = 0.78%`; `cam2`: `topC_max = 0.968`, `W>92% = 2.28%`):** `part_gap_tip` (`clear_x = 1.55`) + lowered `rear_height` ripped a stark `#F2F2F0–#F7F7F5` polygon cutout directly above the waterfall. Dark leaves stamped against flat white look like a broken alpha mask, and it **destroyed the moody volumetric mist beam that `rtx_baseline/ravine_cam0.png` (`topC_max = 0.685`) actually had!** Contrast with `fern_bank_cam0.png` (`topC_max = 0.868`): overhead branches & golden mist lace softly across the sky gap—never a bald white cutout.
  2. **Shadow floor washed out (`B<3%` collapsed from `4.55% → 0.68%` vs `fern_bank`'s `9.06%`):** Un-crushing `gorge_light()` lifted the gorge's dark crevices into flat mid-olive/grey, killing photographic depth.
- **What is STILL glaringly broken (holding Ravine around `~6.3–6.8/10`):**
  1. **`cam1` bare smooth boulder tops (`rock 1` lower-L, `rock 2` upper-L wall, `rock 3` center):** Look like glossy airbrushed bowling balls/potatoes painted with green & black marble-cake spots and near-zero 3D moss tufts (confirmed root cause: `seat()`/`shelf_site()` skip `rock 1 u∈[0.72,0.96]`, `rock 2 v∈[0.42,0.72]`, and `rock 3`).
  2. **CG game-asset foreground props:** Giant flat plastic `rs_taro`/`rs_nest` green paddles (`cam0`/`cam1`), rigid smooth brown bamboo cylinders (`cam0` right), smooth untextured beige-putty east sandbar (`cam0`/`cam2`), flat white ribbon waterfall (`fall_vs`), and blobby clay karst walls (`cam2` left cliff).

### B. `north_shore_v7` (`eval_stageA/ns_v7_cam{0,1,2}.png`)
- **What ACTUALLY improved:**
  1. **Bare upper-right tan slope (`cam0`) is GONE** — now densely screened with layered understory foliage (major compositional win over `rtx_baseline/ns_v7_cam0.png`).
  2. **Pink pedestal wash on the stone lantern (`cam0`/`cam1`) is GONE** — clean neutral grey stone pedestal with a warm gold-amber flame.
  3. **`cam2` giant `fork 16` kite polygons and dotted twig stippling are cleaned up**, and background creek water swirls are calmer.
- **What REGRESSED or introduced a new artifact:**
  1. **Global +0.4 EV overexposure & total loss of black anchor (`cam0` mean `0.272 → 0.335`, `B<3% = 0.00%`; `cam1` mean `0.341`, `B<3% = 0.12%`!):** Removing trunk AO double-multiply + brightening granite boulder slate tint (`0.71..1.30`) while leaving Narkowicz ACES gain at `1.42×` made the entire scene chalky and flat-bright.
- **What is STILL glaringly broken (holding North Shore around `~7.4–7.7/10`):**
  1. **Painted vertical brown/black bark streaks on hero redwood trunks (`cam0` left & right, `cam2` left & right) and smooth striped brown cigar nurse log (`cam2` lower-L)** (see §4).
  2. **Bright, flat, chalky-grey concrete boulder tops (`cam0` lower-L / center shrine boulder / lower-R, `cam1` foreground boulder, `cam2` stepping stones & lower-R):** Look like smooth grey marshmallow pillows with airbrushed green moss blotches painted on top and almost zero 3D moss silhouette breakup; shrine plinth still has zero 3D moss tufts.
  3. **Smooth plastic pagoda roof (`cam1`)** lacking carved hip ribs/chisel facets, plus **soft airbrushed milky cotton foam** at the `cam2` riffle.

---

## 2. Anti-Bloat / Anti-Big-Bang Audit of Wave 3 Stage B

`14_wave3_stageB_master_blueprints.md` proposes replacing `Raw/Pigment/Relief`, adding 4-slot `Nature`, `karst_solid_bake`, `karst_mesh_bake` (pierced arch + 18 rocks + 40 ledges), 3D bryophyte moss, `compound_foliage`, `cuticle`, `stream_sand`, `sphere_occlusion`, `plunge`, `planar_mirror` (3–4 extra passes), `stream_orchid`, `maidenhair`, `river_bamboo`, `epiphytes`, `washed_leaf`, `ribbon_grass`, `moist_air`, `contact()` AO, `agx_display`, AND 3 CLI tiers **ALL IN ONE SHOT**.

### 3 Concrete Traps Caught Before Coding
1. **Hard Binding Collision Between Doc 14 and Doc 15:** `15_ns_3d_bryophyte_moss_transplant.md` hardcodes `BryoRead`/`BryoOut` at `@group(1)/(2) @binding(2)`. `14_wave3_stageB_master_blueprints.md` and `00_WAVE2_MASTER_ABI.md` freeze `Nature`/`NatureOut` at **`@group(1)/(2) @binding(2)`**. Implementing both in the same WGSL file is an immediate Naga compile failure.  
   **Fix:** In `north_shore_v7`, put `BryoSites` at **`@binding(3)`** (NS has no `KarstSolid`). In `ravine_loft`, put `BryoSites` / `ProcInst` in a **separate `ravine_proc_botany.wgsl` module** at `@binding(0)` so it never collides with `Nature`/`KarstSolid`/`KarstSpecs`/`KarstMeshRead` and stays `<= 4` storage buffers/stage.
2. **`Rest` → `KarstMesh` Anchor Coupling Trap in Ravine:** Swapping all 18 boulders from `Rest` (`support(5..22)`) to `KarstMesh` in the same commit as 7 new botanical species + `karst_solid_bake` + `plunge` + `planar_mirror` + `AgX` breaks every existing `support()` anchor simultaneously and makes exposure/UV/winding regressions un-bisectable.
3. **Unnecessary 4-Slot `Nature` Bloat in Ravine:** Ravine has no redwoods and no coastal granite (`stream_sand` handles beach, `karst_solid_bake` `64³` handles limestone, `bryophyte_pass` handles foreground moss). Do **not** force Ravine onto 4-slot `Nature` in B1—keep `karst_solid_bake` (`2.29 MiB`) as Ravine's rock backbone!

### Exact 4–5 Highest-Leverage Items Per Scene to Reach `>= 8.5/10` Cleanly (Stage B1)

| Scene | **Stage B1 (Core Visual Leap → `~8.5–8.7/10`, Low Blast Radius)** | **Stage B2 (Hero Polish → `~8.8–9.1/10`, Only After B1 Render Gate)** |
|---|---|---|
| **`Astra-W3-NS`** (`north_shore_v7`) | **1.** `continuum_nature_pages/bake` (`cn_bark` + `cn_granite`) + **`96×48` anastomosing fluted redwoods** (`redwood_fluted_bark_displacement`, basal moss/damp skirt, nurse log `48×32` splintered cap) — fixes the #1 eyesore.<br>**2.** **Standalone 3-layer 3D `bryophyte_pass`** (Doc 15 moved to `@binding(3)`, `536k` v, beauty-only, `<= +0.35 ms` RTX) on foreground boulders `0..3, 15, 16`, nurse log, and shrine plinth — kills smooth boulder tops.<br>**3.** **`agx_punchy_display`** (`+0.45 EV`, `p=1.22`, `sat=1.15`) + **darkened coastal granite albedo (`×0.72`)** + **dual-scale `87/276 mm` indirect `contact()` AO** — restores `B<3% ≈ 3–6%` and fixes overexposure.<br>**4.** **Carved `pagoda_roof.wgsl` + `fluted_lock.wgsl` Aji granite shrine** (`cam1` hero) + **warm golden shadow-mapped `moist_air`**. | **5.** `640×360` `planar_mirror` (shrine + lantern reflection in creek).<br>**6.** `stream_sand()` + `sphere_occlusion` cobble grounding + `water_column()`.<br>**7.** `compound_foliage.wgsl` full-width serrated sword ferns + `cuticle()` dew. |
| **`Astra-W3-Ravine`** (`ravine_loft`) | **1.** **Sky-hole repair** (narrow `part_gap_tip` `1.55 → 0.55`, bridge 2–3 overhead limbs/vines, cap `sky_eval` linear `<= 1.35`, stop `mist_fs` double-brightening sky) + **`agx_punchy_display`** (`+0.40 EV`, `p=1.20`, `sat=1.16`) + **restored shadow depth (`B<3% ≈ 5–8%`) & `contact()` AO**.<br>**2.** **Standalone `ravine_proc_botany.wgsl` (`bryophyte_pass` + `12` hero rose-pink `stream_orchid` clumps)** targeting **`cam1`'s actual facing quads** (`rock 1 u∈[0.72,0.96]`, `rock 2 v∈[0.42,0.72]` with `n.y > -0.35` pendent drapes, `rock 3` upper hemisphere) — rescues `cam1` from `~5.5 → 8.5+`.<br>**3.** **`64³` M5 `karst_solid_bake`** (`2.29 MiB` zero-seam stratified limestone/calcite/ochre on walls & boulders) + **`stream_sand()` + `sphere_occlusion`** on east sandbar — kills clay walls & putty beach without breaking `Rest` anchors!<br>**4.** **Volumetric `plunge.wgsl` waterfall** (6-vert AABB proxy + `plunge_foam`) + **jointed `river_bamboo` & `maidenhair`** retiring rigid bamboo cylinders & plastic `rs_taro`/`rs_nest` paddles. | **5.** `karst_mesh_bake` pierced `rock_bridge` arch + bedded hero boulders (`rock 6` `y_scale = 0.84` skyline fix; keep `Rest` anchor parity or migrate `kmb_eval_anchor` in one dedicated commit).<br>**6.** `640×360` `planar_mirror` (two-leg reflected `plunge` + `moist_air`).<br>**7.** `cuticle()` dew + foreground `trace_relief()` (`fp < 0.012`) + `washed_leaf` / `ribbon_grass`. |

---

## 3. AgX Exposure & Sky-Gap Trap (Exact Mathematical Calibration)

### Critical Bug Catch: `agx_punchy` vs `agx_display` vs `agx_punchy_display`
There are **three** AgX implementations in `stdlib/post/` — picking the wrong one guarantees a visual disaster:

| Function | File | Output Space | Why It Fails or Succeeds on `Swapchain` (`Bgra8UnormSrgb`) |
|---|---|---|---|
| `agx_punchy(hdr, punch)` | `stdlib/post/agx_postfx.wgsl:191` | **Perceptual sRGB** *(NO `pow(2.2)`!)* | **FAIL — DOUBLE-GAMMA MILK:** Writing perceptual sRGB to an sRGB swapchain lifts `0.18` grey to `~0.73` sRGB! Only safe if followed by `srgb_to_linear()` or `pow(x, 2.2)`. |
| `agx_display(c)` | `stdlib/post/display.loft:12` | Linear display RGB (`pow(2.2)`) | **FAIL — WASHED-OUT GREY:** Has `punch = 1.0`, `sat = 1.0`. At `lin = 0.015`, `agx_display(c * exp2(0.25))` outputs `sRGB 0.130` vs ACES `0.083` (**+56% milkier shadows**), while `lin = 0.50` drops from `0.822 → 0.712` (**−13% flatter midtones**). Doc 14's `agx_display(rgb * exp2(0.25))` will wash both scenes out! |
| **`agx_punchy_display(c)`** *(or exact inline)* | **`stdlib/post/optics.loft:58`** | **Linear display RGB** (`pow(base, p)` + `sat` + `pow(vivid, 2.2)`) | **PASS:** Deep filmic toe (`lin=0.005 → sRGB 0.014`), rich midtone contrast, creamy desaturated highlights with zero `#FFFFFF` hard clip. |

### Exact Exposure & Sky-Gap Formula (Verified Against Stage-A Radiance)

| Linear HDR Input | ACES (`1.08×` Rav / `1.42×` NS) sRGB | Doc 14 Raw `agx_display` (`+0.18`/`+0.25` EV) sRGB | **Recommended `agx_punchy_display` (`p=1.20, sat=1.16, +0.40 EV` Rav / `p=1.22, sat=1.15, +0.45 EV` NS) sRGB** |
|---:|---:|---:|---:|
| `0.005` *(deep crevice)* | `0.021` / `0.030` | `0.028` / `0.031` *(milky)* | **`0.013` / `0.013`** *(restores `fern_bank` `B<3%`!)* |
| `0.040` *(shadow rock)* | `0.207` / `0.258` | `0.259` / `0.267` *(flat)* | **`0.214` / `0.215`** *(rich dark foliage/rock)* |
| `0.100` *(midtone)* | `0.410` / `0.486` | `0.416` / `0.424` | **`0.371` / `0.375`** *(natural forest midtone)* |
| `0.500` *(sunlit moss)* | `0.822` / `0.866` | `0.704` / `0.712` | **`0.678` / `0.684`** *(vivid, zero chalk)* |
| `1.150` *(Ravine sky gap)* | `0.927` *(clipped white)* | `0.825` | **`0.810`** *(luminous hazy sky, `0%` clip!)* |
| `1.650` *(sky upper glare)* | `0.956` *(paper-white)* | `0.871` | **`0.858`** *(matches `fern_bank` `topC_max = 0.868`!)* |
| `6.000` *(lantern flame)* | `0.998` *(hard clip)* | `0.964` | **`0.960`** *(creamy golden core)* |

**Mandatory 3-Part Ravine Sky-Hole Guard (in `ravine_common.wgsl` & `ravine_water_and_post.wgsl`):**
1. **Close the bald cutout:** Reduce `part_gap_tip` lateral push from `1.55 * gap` → **`0.55 * gap`** and let 2–3 high overhanging branches/vines cross `x ∈ [-0.6, +1.2], z ∈ [-14, -9]` so the aperture reads as a backlit forest canopy gap, not a missing polygon.
2. **Cap raw sky radiance (`sky_eval`):** Change `base = mix(vec3f(0.94,0.96,0.86), vec3f(0.66,0.82,0.95), ...)` + `SOLAR * (.45*sc^10 + .95*sc^48)` → **`mix(vec3f(0.62, 0.68, 0.58), vec3f(0.46, 0.62, 0.78), saturate(dir.y)) + SOLAR * (0.14 * pow(sun_c, 8.0) + 0.28 * pow(sun_c, 32.0))`** (`~0.85–1.35` linear in the gap, never `> 1.8`).
3. **Prevent `mist_fs` double-addition on sky:** When `h.dist == 0.0` (sky ray), scale additive `scatter(sum.xy)` by `0.45` so sky + mist lands cleanly at **`sRGB 0.80–0.87`** (`W>92% <= 0.05%`, `W>97% = 0.00%`).

---

## 4. North Shore Redwood Bark Reality Check (`ns_v7_cam0.png` & `ns_v7_cam2.png`)

Inspecting the massive foreground left/right trunks in `eval_stageA/ns_v7_cam0.png` and `ns_v7_cam2.png` (plus the lower-left nurse log in `cam2`) exposes **3 exact visual flaws** that make them read as **brown striped clay** instead of Muir Woods *Sequoia sempervirens*:

1. **Flaw 1 — Soft Airbrushed Vertical Stripes on a Smooth Cylinder (Zero Anastomosing Flat-Topped Ridges or Deep V-Clefts):**
   - Current trunks (`CHARTS[4] = 72×20`, blurry `256²` `Pigment`/`Relief` page `1u`, AO floored at `0.58`) show blurry, vertical chocolate brush-streaks painted onto a smooth tapered tube. Real old-growth *Sequoia sempervirens* bark forms **thick, flat-topped, fibrously shredded plates that split and rejoin diagonally (anastomose)** around **deep 3–12 cm V-shaped furrows** with sharp dark crease shoulders.
   - **Mandatory Fix:** Upgrade `CHARTS[4]` to **`96×48`** with cubic basal clustering (`s = v*(0.14+0.86*v*v)`), apply **`redwood_fluted_bark_displacement`** (anastomosing flat-topped ridges + V-clefts, `<= 22` cyc/rev), compute **quarter-sector finite-difference normals (`δa = 0.25 * τ / 96`)** in `rest_cs` for crisp ridge shoulders, and let `cn_bark` (`512²`/`1024²`) carry single-counted furrow occlusion down to **`ao ≈ 0.18`** inside V-clefts (deleting the `0.58` floor!).
2. **Flaw 2 — Uniform Saturated Peanut-Butter/Terracotta Orange With Missing Silver-Grey Rind vs. Cinnamon-Red Bast Separation & Zero Ecological Patina:**
   - Current trunks are uniformly orange-brown (`m.pigment.rgb * (1.28, 1.18, 1.08)`) from soil to canopy, missing the unmistakable PNW redwood palette: **cool weathered silver-grey/ash-brown outer ridge plates** (`(0.165, 0.162, 0.156)`) contrasting sharply against **deep reddish-cinnamon fibrous inner bast** (`(0.135..0.21, 0.050..0.085, 0.022..0.036)`) inside fresh clefts—plus **zero dark capillary damp skirt (`0–0.45 m`)**, **zero moss creeping up lower basal furrows (`0–1.8 m`)**, and **zero pale crustose lichen flecks** on shaded bark plates.
   - **Mandatory Fix:** Drive high-contrast weathered-rind-vs-cinnamon-bast split in `cn_bark` (`bark_cedar_compose_calibrated`, zero mauve `B > G`), plus fragment-level damp basal skirt (`h_ground < 0.45 m`), furrow-nested basal moss (`h_ground < 1.8 m`), and sparse pale lichen flecks.
3. **Flaw 3 — Varnished/Plastic Specular Roll-Off & Missing Dry Cellulose Micro-Roughness (Plus Smooth Cigar Nurse Log in `cam2`):**
   - Sunlit flanks (`cam0` right trunk, `cam2` right trunk) roll smoothly like glossy clay, while shaded flanks (`cam0` left trunk) read as muddy flat brown with zero directional fiber texture; the fallen nurse log (`cam2` lower-L) reads as a smooth horizontally-striped brown tube. Real *Sequoia* bark is **corky, matte-fibrous dry cellulose (`roughness 0.82–0.94`)** with **high-roughness grazing sky-sheen** catching only on dry outer ridge fibers.
   - **Mandatory Fix:** Enforce **`rough >= 0.80`** on dry bark plates via 4th-moment variance folding in `cn_bark`/`cn_finish`, apply **`hp_lit_sheen`** dry cellulose grazing sheen strictly on ridge crowns (`(1 - wet) * ridge_mask`), evaluate indirect GI on `n_ind = mix(n, surf.normal, 0.72)` with `cg_sample_biased(..., 0.27)`, and upgrade the fallen nurse log (`k == 6u`, `48×32`) with splintered end-cap geometry, dorsal sloughing heartwood strip, and 3D bryophyte moss blanket.

---

## 5. Prioritized Stage-B Build Checklists (`GO_STAGED`)

### `Astra-W3-NS` (`scenes/north_shore_v7/`)
- **Stage B1 (Ship & Render First — Target `>= 8.5/10`):**
  - [ ] **NS-1:** Wire `continuum_nature_pages/bake` (`MAT_TIER = 1` default `512²`, `Nature` at `@binding(2)`), retire `Raw/Pigment/Relief`, upgrade `CHARTS[4] = 96×48` + `CHARTS[6] = 48×32` + `redwood_fluted_bark_displacement` + quarter-sector normals + `cn_bark` (silver rind / cinnamon bast / `rough >= 0.80` / `ao` to `0.18` / damp skirt + basal furrow moss + `hp_lit_sheen`) & `cn_granite` (darken boulder slate tint `×0.72`, mica glints, oblique joints).
  - [ ] **NS-2:** Add standalone **3-layer 3D `bryophyte_pass`** (Doc 15 moved to **`@binding(3)`**, `4,096` tufts = `536k` v, beauty-only, omitted from shadows) on foreground boulders `0..3, 15, 16`, nurse log `k=6`, and shrine plinth `k=7`.
  - [ ] **NS-3:** Replace Narkowicz ACES (`1.42×`) with **`agx_punchy_display`** (`exp2(+0.45)`, `p = 1.22`, `sat = 1.15`, `pow(2.2)` linear output) + dual-scale `87/276 mm` indirect-only `contact()` AO (target `mean ~0.25`, `B<3% ∈ [3, 6]%`).
  - [ ] **NS-4:** Sculpt `CHARTS[8]` pagoda roof with `pagoda_roof.wgsl` + `fluted_lock.wgsl` (`0.0` `facet_normal`, Aji granite) + upgrade `mist_cs` to golden shadow-mapped `moist_air`.
  - [ ] **B1 Gate:** Offline `loft check --offline --json` (`det: true`, `0 B` shmem, `<= 4` storage/stage) → RTX `cam=0,1,2` render & visual sign-off.
- **Stage B2 (Hero Polish — Target `8.9–9.1/10`):**
  - [ ] **NS-5:** Add `640×360` `planar_mirror.wgsl` (`mirror_sky` + `mirror_terrain`, `cull: none`) + `stream_sand()` + `sphere_occlusion` + `water_column()`.
  - [ ] **NS-6:** Swap near sword ferns & salal to `compound_foliage.wgsl` + `cuticle()` dew (`fp < 0.015`).

### `Astra-W3-Ravine` (`scenes/ravine_loft/`)
- **Stage B1 (Ship & Render First — Target `>= 8.5/10`):**
  - [ ] **RAV-1:** **Fix paper-white sky hole & flat shadows first:** narrow `part_gap_tip` (`1.55 → 0.55`) + bridge 2–3 overhead branches/vines, cap `sky_eval` (`<= 1.35` linear) + damp sky-ray mist scatter (`×0.45`), restore `gorge_light()` shadow depth + dual-scale `contact()` AO, and switch to **`agx_punchy_display`** (`exp2(+0.40)`, `p = 1.20`, `sat = 1.16`, `pow(2.2)` linear output) — target `topC_max <= 0.88`, `W>92% <= 0.05%`, `B<3% ∈ [5, 8]%`.
  - [ ] **RAV-2:** Add standalone **`ravine_proc_botany.wgsl`** (`@binding(0)` in its own module, zero binding collision): Doc 15 **3-layer 3D `bryophyte_pass`** (`4,352` tufts = `585k` v, beauty-only, with `sr_apparent_lift_y`) explicitly covering `rock 1` (`u∈[0.72,0.96]`), `rock 2` (`v∈[0.42,0.72]`, `n.y > -0.35` hanging drapes), and `rock 3` (`u∈[0.75,1]∪[0,0.5]`), PLUS **`12` hero rose-pink `stream_orchid` clumps** on foreground mossy ledges.
  - [ ] **RAV-3:** Wire **`64³` M5 `karst_solid_bake`** (`KarstSolid` at `@binding(3)`, `2.29 MiB`) onto gorge walls & boulders (keeping `Rest` geometry intact in B1 so zero anchors break!) + **`stream_sand()` + `sphere_occlusion`** on east sandbar & submerged bed.
  - [ ] **RAV-4:** Replace flat white ribbon `fall_vs`/`fall_fs` with **6-vertex AABB volumetric `plunge.wgsl`** + `plunge_foam` in `water_fs`, and replace rigid smooth bamboo poles & plastic `rs_taro`/`rs_nest` paddles with **`river_bamboo` + `maidenhair`**.
  - [ ] **B1 Gate:** Offline `loft check --offline --json` (`det: true`, `0 B` shmem, `<= 4` storage/stage) → RTX `cam=0,1,2` render & visual sign-off.
- **Stage B2 (Hero Polish — Target `8.8–9.0/10`):**
  - [ ] **RAV-5:** Wire `karst_mesh_bake` pierced `rock_bridge` arch + bedded hero boulders (`rock 6` `y_scale = 0.84` skyline rescue, updating `kmb_eval_anchor` cleanly in one isolated commit).
  - [ ] **RAV-6:** Add `640×360` `planar_mirror.wgsl` (`cull: none`, two-leg reflected `plunge` + `moist_air`) + foreground `trace_relief()` (`fp < 0.012`) + `cuticle()` dew + `washed_leaf` / `ribbon_grass`.
