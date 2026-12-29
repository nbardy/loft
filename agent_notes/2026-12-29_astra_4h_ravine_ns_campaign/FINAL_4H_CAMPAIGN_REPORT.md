# Final Campaign Report — Multi-Epoch GPT-6.3-Astra Ultra Structural Rebuild (`ravine_loft` × `north_shore_v7`)

**Date:** 2026-12-29  
**Architecture Invariant:** **`0 LOC` in `crates/`**, **`100% det: true` (`18/18` passes per scene)**, **`0 B` workgroup memory**, **`0` WGSL holes**, **6/6 bitwise-identical SHA-256 repeatability** across `cam=0, 1, 2` on Apple M4 Metal (`1280×720`, `f32`, `det-only`).  
**Total Multi-Epoch Fan-Outs Executed:** **18 GPT-6.3-Astra Ultra (`codex exec -m gpt-6.3-astra --effort ultra`) workers** across 5 waves (Epoch 1: 4 Chief Architects; Epoch 2: 4 Shared `stdlib/` Builders; Epoch 3: 2 Scene Rebuilders; Epoch 4A/4B/4C: 8 Polish Builders) + **4 Independent Claude Opus visual audits** (`R6`, `Epoch 3`, `Epoch 4A`, `Epoch 4B`, `Final 4C`).

---

## 1. Executive Scorecard (Honest Unvarnished Results)

| Metric | `scenes/ravine_loft/` (Final 4C) | `scenes/north_shore_v7/` (Final 4C) | Baselines / Gates |
|---|---:|---:|---|
| **Independent Opus Score (Overall)** | **`6.5 / 10`** (`cam0 6.7 / cam1 5.9 / cam2 6.5`) | **`7.6 / 10`** (`cam0 7.7 / cam1 7.4 / cam2 7.7`) | Ravine Ref `8.5` · Stock NS v6 `6.5` |
| **Score Progression (`R6 → E3 → E4A → E4B → Final 4C`)** | `6.3 → 3.9 → 6.0 → 6.4 → 6.5` (`+0.2` vs R6) | `6.0 → 5.2 → 6.7 → 7.4 → 7.6` (**`+1.6` vs R6, `+1.1` vs Stock v6!**) | Opus verdict: **NS v7 ready to replace Stock v6** |
| **Apple M4 Metal Frame Time (`1280×720`, `f32`, `det-only`, 60 frames)** | **`8.05 ms` p50 / `9.22 ms` p95** (`min 7.11 ms`, `contended=True` — down from `15.29 / 17.43 ms`!) | **`9.41 ms` p50 / `10.74 ms` p95** (**`contended=False`** — clean uncontended!) | Gates: Ravine `<= 15 ms`, NS `<= 12 ms` ✅ |
| **Terrain / Gorge Pass Median** | **`1.65 ms`** (down from **`7.59 ms` — 4.6× faster!**) | **`1.50 ms`** (down from **`3.96 ms` — 2.6× faster!**) | Gates: Ravine `<= 3.5 ms`, NS `<= 2.9 ms` ✅ |
| **Determinism & Shmem (`loft check --offline`)** | `18/18 det: true`, `0 B` shmem, `0` holes | `18/18 det: true`, `0 B` shmem, `0` holes | `100% det: true`, `0 B` shmem ✅ |
| **Bitwise Repeatability (SHA-256 across ALL 3 cams)** | **3/3 exact** (`cam0`, `cam1`, `cam2`) | **3/3 exact** (`cam0`, `cam1`, `cam2`) | `6/6` exact matches ✅ |
| **Full Transitive Dependency-Union Unique Nonblank LOC** | **`4,063`** (20 files; scene-only **`1,167`**) | **`3,939`** (18 files; scene-only **`1,560`**) | Cap `<= 4,065` (**2.00×** smaller than Ravine's `8,130` unique WGSL!) ✅ |
| **Estimated 720p Descriptor Payload (Images + Tables)** | **`73.73 MiB`** (`Flora` + `Instances` = `2.48 MiB`) | **`73.19 MiB`** (`Flora` + `PlantInst` = `4.35 MiB`) | Cap `<= 75 MiB` (vs Ravine's `2.37 GiB` buf + `728 MiB` tex) ✅ |
| **Changes under `crates/`** | **`0 LOC`** | **`0 LOC`** | Strict red line ✅ |

---

## 2. New Reusable Nature `stdlib/` Modules Created (Epoch 2 + Epoch 4 Upgrades)

All 7 new modules passed `loft wgsl-check --forbid-holes --json` with `0` errors, `0` template holes, `0` screen derivatives (`fwidth`/`dpdx`/`dpdy`), `0` implicit-LOD `textureSample`, `0 B` shmem, and `0` storage buffers in compute bakes:

1. **[stdlib/botany/rooted_sprays.wgsl](../../stdlib/botany/rooted_sprays.wgsl)** (+ additive extension in **[stdlib/botany/gorge_flora.wgsl](../../stdlib/botany/gorge_flora.wgsl)**, preserving legacy lines byte-identical):
   - Compact 32-byte `FloraVertex` layout with octahedral normals/axes, wind Jacobian + inverse-transpose normal (`rs_bent`), and true 3D opaque geometry generators (`rs_fold`, `rs_diamond`, `rs_frond`, `rs_mid_frond`, `rs_nest`, `rs_taro`, `rs_moss_leafy`, `rs_shoot`, `rs_bough`, `rs_cedar_spray`, `rs_salal_cane`, `rs_limb`, `rs_curled_leaf`, `rs_bark_fibers`, `rs_moss_edge`).
   - Eliminated R6's **64.65% collapsed-sliver bug** (`31,000 / 47,950` Ravine quads previously sampled only `t=0` and `t=1`) and enabled prototype instancing (`767k` Ravine / `811k` North Shore 3D botany triangles in `< 4.4 MiB`!).
2. **[stdlib/lighting/canopy_grid.wgsl](../../stdlib/lighting/canopy_grid.wgsl)** + **[stdlib/lighting/canopy_bake.wgsl](../../stdlib/lighting/canopy_bake.wgsl)**:
   - `48×40×96` (`0.30 m` pitch) 3D voxel canopy radiance transport tiled into `384×480` `rgba16f` (`5.80 MiB`, `0` storage buffers, `0 ms` steady-state), calling `ravine_merge_octant_12path` unchanged, two-direction direct solar bounce + bounded `2.0–2.4×` multi-scatter equilibrium in `cg_return`, and 16-dir antipodal DDA `cg_gather` keeping `Opening` strictly decoupled from donor RGB.
3. **[stdlib/materials/habitat_pages.wgsl](../../stdlib/materials/habitat_pages.wgsl)** + **[stdlib/materials/habitat_bake.wgsl](../../stdlib/materials/habitat_bake.wgsl)**:
   - Five `256²` strictly periodic correlated material pages (weathered fractured granite/limestone with mica/quartz micro-grit, shredded vertical redwood bark, 3×-sharpened multi-scale velvet moss, creek sand, alluvial gravel) with 6 mip levels, 1-texel periodic gutters (`10,200` exact gutter copies, `0` overlaps), M2 slopes, `(r⁴ + slope_var)` moments, and `sqrt(max(0.12, |n·v|))` sharp oblique footprints (`10.80 MiB`, 2 `on load` dispatches, `0` storage buffers).
4. **[stdlib/materials/river_interface.wgsl](../../stdlib/materials/river_interface.wgsl)** + **[stdlib/render/shore_resolve.wgsl](../../stdlib/render/shore_resolve.wgsl)**:
   - Upstream sand banking & scour (`ri_bank`), compact cobble contact AO (`ri_contact_ao`), organically undulating `±4.5 cm` glossy wet shoreline shelf (`ri_wet_shelf`), zero-stretch 3D rotated-lattice warped pebbles (`ri_pebble3d`, `1.88e-9` 0–90° isotropy error), cubic B-spline `Wave` reconstruction (`ri_eval_field`), receiver-side single-Newton refracted Jacobian caustics (`ri_caustic`, `5.94e-7` Jacobian error), ballistic waterfall clock & damped gravity–capillary rings (`ri_fall_pos`, `ri_impact_ring`), 12+4 confidence-faded SSR (`sr_ssr_hit`), exact dielectric Fresnel (`sr_fresnel_water`), apparent-depth lift (`sr_apparent_lift_y`), and deterministic 5-tap depth/medium AA (`sr_aa`).

---

## 3. Verified Live Metal Repeatability Hashes & Receipts

All 6 cameras (`cam0`, `cam1`, `cam2` on both scenes) reproduced **100% bitwise-identical SHA-256** on back-to-back renders (`out/astra_4h_ravine_ns/final_renders/`):
- `ravine_loft_cam0.png`: `a1ae8fb574789800012c2bc6e80862f37e7380c3345a2b6916d5c3d0c61d29db`
- `ravine_loft_cam1.png`: `1a387366067f43c4811a1e2b3a03dae3b3b80cd587dcc82bb2753841e9088a99`
- `ravine_loft_cam2.png`: `0b7205e8b19d65d83b30df5d72e83c653fa8636a705c72fb65ccf9e71807bec3`
- `ns_v7_cam0.png`: `d0a46dc04c2b2ec2c2bb27b71eec1b92c0de128f8a2f1c1fe3ecb82471ae983f`
- `ns_v7_cam1.png`: `e70d6ab63e626d1880aa4c22e02fb7d226e63fb5a6f929d175ed49cdeffa3f61`
- `ns_v7_cam2.png`: `9c38a42d9b7cf598efac7f5a5697b97e02f953c88e4c11f575b477f78029facf`

**Key Artifacts:**
- Final side-by-side plates & scorecard:
  - `out/astra_4h_ravine_ns/final_plates/RAVINE_SIDE_BY_SIDE.webp`
  - `out/astra_4h_ravine_ns/final_plates/NORTH_SHORE_SIDE_BY_SIDE.webp`
  - `out/astra_4h_ravine_ns/final_plates/GOAL_SCORECARD.md`
- Independent Opus audits:
  - `agent_notes/2026-12-29_astra_4h_ravine_ns_campaign/epoch_3_audit/opus_epoch3_audit.md`
  - `agent_notes/2026-12-29_astra_4h_ravine_ns_campaign/epoch_4a_audit/opus_epoch4a_audit.md`
  - `agent_notes/2026-12-29_astra_4h_ravine_ns_campaign/epoch_4b_audit/opus_epoch4b_audit.md`
  - `agent_notes/2026-12-29_astra_4h_ravine_ns_campaign/final_audit/opus_final_audit.md`
- Epoch 1–4 blueprints & handoffs:
  - `agent_notes/2026-12-29_astra_4h_ravine_ns_campaign/epoch_1_review/0{1,2,3,4}_*.md`
  - `agent_notes/2026-12-29_astra_4h_ravine_ns_campaign/epoch_2_stdlib/{00_EPOCH2_ABI_CONTRACT,handoff_lane_{a,b,c,d}}.md`
  - `agent_notes/2026-12-29_astra_4h_ravine_ns_campaign/epoch_3_scenes/handoff_{ravine,north_shore}.md`
  - `agent_notes/2026-12-29_astra_4h_ravine_ns_campaign/epoch_4_polish/handoff_e4_{shared,ravine,north_shore}.md`
  - `agent_notes/2026-12-29_astra_4h_ravine_ns_campaign/epoch_4b_polish/handoff_e4b_{shared,ravine,north_shore}.md`

---

## 4. Honest Remaining Gaps & Next Steps

1. **Uncontended Ravine Profile:** `prof_ns_v7.json` is cleanly uncontended (`contended=False`, `9.41 / 10.74 ms`); `prof_ravine_loft_recheck.json` hit `8.05 / 9.22 ms` while `contended=True` because host `--zero-contention` exclusive queue was paused during this window — run one `--zero-contention` Ravine capture once exclusive jobs unpause.
2. **Closing the Final `6.5 → 8.0+` Gap on Ravine Loft:** Opus confirmed the remaining gap is no longer color or speed (`~7 ms` GPU headroom left!), but **3 geometric/lighting upgrades**: (a) a glowing dappled upper canopy gap with luminous backlit leaf transmission in `cam0`, (b) deeper real 3D moss/rock relief & sharper hero cliff geometry for `cam1` close-ups, and (c) brighter warm bounce into `cam2`'s dark right third.
3. **Final `7.6 → 8.2+` Polish on North Shore v7:** Replace the remaining diamond-shaped foreground leaves in `cam2` with finer curved compound blades, thicken foreground bark micro-detail, and commit the untracked `stdlib/` + `scenes/{ravine_loft,north_shore_v7}/` files cleanly (keeping the pre-existing December 21 `crates/loft-passes/` diff untouched and excluded).
