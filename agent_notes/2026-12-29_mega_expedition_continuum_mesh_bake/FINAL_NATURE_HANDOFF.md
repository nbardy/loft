# Nature Scene Worker Handoff — Wave 2 `stdlib/` + Wave 3 Big Leap (`2026-12-29`)

> **Status:** Clean handoff ready on local `main` (`0 LOC` touched in `crates/`, `0` active Vast.ai instances / `$0.00/hr` burn verified).  
> **Showcase Plates:** [showcase_ravine_w3_leap.png](file:///Users/nicholasbardy/git/loft/out/expedition_4h_nature/eval_w3_leap/showcase_ravine_w3_leap.png) · [showcase_ns_w3_leap.png](file:///Users/nicholasbardy/git/loft/out/expedition_4h_nature/eval_w3_leap/showcase_ns_w3_leap.png)  
> **Raw 1280×720 Tier-2 (`1024²`) RTX 4080S Renders:** `out/expedition_4h_nature/eval_w3_leap/{ravine_loft,ns_v7}_cam{0,1,2}.png` & `fern_bank_fast_cam0.png`

---

## 1. What Is Already Landed & Verified on `main` (`0 LOC` in `crates/`)

### A. Eight New Reusable Nature `stdlib/` Engines (All `det: true`, `0 B` shmem, `0` holes)
1. **`stdlib/materials/aniso_footprint.wgsl`** — 0-import, 0-binding, 0-`dpdx`/`dpdy` cancellation-free 2-tap SVD anisotropic footprint (`aniso_ellipse_2tap`, `aniso_from_tangents`, `aniso_world_fp`). Also cross-usable for **Continuum Skin** on human heads!
2. **`stdlib/materials/continuum_nature_pages.wgsl` + `continuum_nature_bake.wgsl`** — GPU `on load` multi-scale linear-moment material pyramid (`MAT_TIER = 0 | 1 | 2` → `256² / 512² / 1024²`) wrapping `wood_observe` / `continuum_bark` + `continuum_granite` + `karst` + Voronoi `moss_bed` shoots. Auto-detects `MAT_TIER` and `CN_SLOTS` (`2` or `4`) from `arrayLength(&Nature)` / `arrayLength(&NatureOut)` — **zero WGSL `override` keywords** (avoiding the `wgpu 30.0.1` / `naga 29` `process_overrides` crash on Vulkan!).
3. **`stdlib/materials/karst_solid_bake.wgsl`** — `64³` M5 3D carbonate solid volume (`ks_bake_cs`, `ks_reduce_m1..m6`, `ks_sample`, `ks_micro_horizon`).
4. **`stdlib/geometry/karst_mesh_bake.wgsl` + `stdlib/render/packed_vertex.wgsl`** — Deterministic `@compute on load` fixed-topology GPU karst cliff/overhang/boulder/bridge mesh baker (`MESH_TIER = 0 | 1 | 2`, `16 B` `PackedMeshVert`, watertight across `248,160` CPU-tested tris & `23,085` anchors, `0` atomics, `0 B` shmem).
5. **`stdlib/botany/compound_foliage.wgsl`** + additive `trunk_relief.wgsl` (`redwood_fluted_bark_displacement`, Nyquist-safe `<= 22` cyc/rev for `96×48` trunks) + `rooted_sprays.wgsl` (`dx=0.04` camber + 6-sided `rs_limb_n`).
6. **`stdlib/render/planar_mirror.wgsl`** + additive `canopy_bake.wgsl` / `canopy_grid.wgsl` — Exact Householder `SrCam` planar mirror camera (`pm_view`, `pm_clip`, `pm_ray_guarded`, `pm_trace`, verified to `2.38e-7` UV error across 600 reflected points).
7. **Backward-compat fixes:** `bark_wood_study.wgsl` (`wood_observe` eliminating `study_native_texel` linker clash with `granite_observation.wgsl`), `continuum_bark.wgsl` (cap-pole NaN guard + periodic furrows), `habitat_bake.wgsl` (`64×64` + rotated `80×80` isotropic moss + `kind<=2u` mip retention), `river_interface.wgsl` (smooth `-5..25 mm` wet coat feather & `ri_caustic` `1.0` fallback).

### B. All Three Nature Scenes Upgraded & Verified Live on RTX 4080 Super (Vulkan, `1280×720`, `contended: False`)

| Scene | Passes (`det: true`, `0 B` shmem) | Max SSBOs | Tier 1 (`512²`) RTX p50 / p95 | Tier 2 (`1024²`) RTX p50 / p95 | `cam0` SHA-256 Repeatability | Major Visual Wins Delivered |
|---|---|---:|---:|---:|---:|---|
| **`scenes/ravine_loft/ravine_loft.loft`** | `44/44` | `2` | **`8.155 / 8.709 ms`** (`18.04 MiB` tables) | **`8.186 / 8.264 ms`** (`58.04 MiB` tables) | **`MATCH=True`** (`8e01b3e9…`) | Raking cross-gorge sun + hazy mist shaft; `64³` M5 karst + fractured stratified cliffs; **`195k`-tri 3-layer 3D bryophyte moss** rooted directly on `cam1` foreground boulders; **12 pink `stream_orchid` clumps + `maidenhair` + sage-green `river_bamboo`**; `stream_sand` ochre sandbar; volumetric `plunge` waterfall + real `640×360` `planar_mirror` emerald pool + linear AgX. |
| **`scenes/north_shore_v7/north_shore_v7.loft`** | `32/32` | `2` | **`7.072 / 7.132 ms`** (`33.48 MiB` tables) | **`7.079 / 7.161 ms`** (`113.48 MiB` tables) | **`MATCH=True`** (`ffb9d47f…`) | `MAT_TIER 0|1|2` Continuum Bark & Granite; `96×48` anastomosing fluted redwoods; **`178k`-tri 3-layer 3D bryophyte moss** (`bryophytes.wgsl`); crisp chiseled Aji granite lantern with mica sparkle + warm amber soffit/moss glow; **continuous `640×360` `planar_mirror` lantern & canopy reflection** (fixed detached flame `(780,692)`!); glacial jade `water_column` + `stream_sand` cobbles; `compound_foliage` (kites/dots gone); linear AgX. |
| **`scenes/fern_bank/main.loft`** | `38/38` | **`6`** *(was `7`!)* | **`21.596 / 21.747 ms`** *(was `24.49 ms`)* | — | Verified | Folded `Sample` → `Controls[9]` (`7→6` SSBOs), clamped `swim.wgsl` `textureLoad`, pure-WGSL PCF/clast/air early-outs (`−2.90 ms`, `−11.8%`, `0 LOC` in `crates/`), Opus-confirmed **`8.5/10`** reference look. |

---

## 2. Exact Next Polish Pass for the Nature Scene Worker (High-ROI, Small Diffs!)

Visual inspection of `out/expedition_4h_nature/eval_w3_leap/*.png` shows BOTH scenes made a massive leap, with **only 4 tight polish items left** to push both cleanly to **`8.5–9.0/10`**:

1. **North Shore Redwood Bark (`cam0` left trunk & `cam2` right trunk — HIGHEST PRIORITY!):**
   - **What we see:** In `eval_w3_leap/ns_v7_cam0.png`, `cn_bark`'s orange cinnamon bast vs silver-grey rind patches read slightly blotchy/mottled ("camo/birch" spots) because `weather` (`vec2f(0.041, 0.092)`) and `flakes` (`vec2f(0.014, 0.047)`) have too-broad horizontal patches and slightly oversaturated orange `bast`.
   - **Exact fix (`stdlib/materials/continuum_nature_bake.wgsl` / `continuum_bark.wgsl`):** Make bark striations strongly vertical/fibrous (tighten horizontal `weather`/`flakes` scale `3×` narrower in `u`, elongate `2.5×` in `v`), mute `bast` saturation ~30% toward warm redwood umber (`vec3f(0.11, 0.052, 0.028)`..`vec3f(0.17, 0.082, 0.044)`), blend `exposed` silver-grey rind tightly along vertical ridge crests rather than round blobs, and deepen dark fibrous vertical clefts!
2. **North Shore `cam0` Left-Edge Single Flat Leaf & Lantern Water Specular:**
   - Trim/curve the single pale green flat blade entering the extreme left edge of `ns_v7_cam0.png`, and boost the warm amber pool glow slightly on the mossy stone skirt right beneath the lantern pedestal in `cam1` (`world_passes.wgsl`).
3. **Ravine `cam0` Upper Sky Gap & Lower-Left Moss Regularity:**
   - Bridge 2–3 delicate hanging vines/ferns + slightly warmer golden mist scatter across the remaining grey-white sky triangle in `ravine_loft_cam0.png` (matching `fern_bank_cam0.png`'s enclosed canopy feel).
   - Add low-frequency macro mound/shadow variation (`~25–45 cm` scale) to `ravine_proc_botany.wgsl` bryophyte scale/hue on the bottom-left foreground boulder in `cam0`/`cam1` so the 3D shoots read as organic clustered cushions instead of uniform lawn density, and tone down pink `stream_orchid` bloom brightness slightly (~15%) for natural shade integration.
4. **Apple M4 Metal Uncontended Profiling & Final Blind Claude Opus Audit:**
   - Run `tools/gpu_lock.sh` uncontended `1280×720` Apple M4 Metal profiles on `north_shore_v7` (`mat_tier=0` & `1`) and `ravine_loft` (`mat_tier=0` & `1`) to verify `< 12–15 ms` M4 laptop performance alongside our `7.08 / 8.19 ms` RTX 4080 Super receipts, then run final blind `claude -p --model opus` scoring!
   - *(Note on `wgpu 30` Vulkan + Vast.ai if renting RTX again:)* Use `/etc/vulkan/icd.d/nvidia_egl_icd.json` (`library_path: "libEGL_nvidia.so.0"`) for headless NVIDIA Vulkan (`libGLX_nvidia.so.0` fails without X11!), and avoid WGSL `override` declarations in modules containing `bcc_noise` / `cg_sample` until `wgpu`/`naga` fixes `process_overrides`!

---

## 3. Reusable Tools & Infrastructure Left Ready for the Nature Worker

- **Wave 2 Offline Gate:** [tests/wave2_fixtures/run_wave2_gate.sh](file:///Users/nicholasbardy/git/loft/tests/wave2_fixtures/run_wave2_gate.sh)
- **Expedition Audit Harness:** [out/expedition_4h_nature/audit_expedition.py](file:///Users/nicholasbardy/git/loft/out/expedition_4h_nature/audit_expedition.py)
- **Automated 6-Cam RTX Eval & Plate Builders:** [run_rtx_6cam_eval.py](file:///Users/nicholasbardy/git/loft/out/expedition_4h_nature/run_rtx_6cam_eval.py) · [build_big_leap_showcase.py](file:///Users/nicholasbardy/git/loft/out/expedition_4h_nature/build_big_leap_showcase.py) · [gcp_modal_swarm_fork.py](file:///Users/nicholasbardy/git/loft/out/expedition_4h_nature/gcp_modal_swarm_fork.py)
- **Master Ledger & Research Archive:** [00_EXPEDITION_LEDGER.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/00_EXPEDITION_LEDGER.md) (all 6 Wave 1 Astra Ultra docs, 30+ Helium audits, Beat-1 & Beat-2 Challenger verdicts, and Wave 2/3 blueprints).
