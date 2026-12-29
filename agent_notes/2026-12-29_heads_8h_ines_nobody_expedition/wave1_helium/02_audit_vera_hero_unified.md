# Helium-H02 Audit: `scenes/vera_hero/`, `out/aaa_hero_unified/`, and `tools/loft-verify/face_timeline.py`

**Role:** Read-only baseline auditor (8-Hour Human Heads Expedition, Wave 1)  
**Scope:** `scenes/vera_hero/`, `out/aaa_hero_unified/`, `stdlib/groom/tile.{loft,wgsl}`, `tools/loft-verify/face_timeline.py`  
**Mode:** Strictly read-only on code; no repo code modified.

---

## 1. Critical Availability & Drift Findings (Read First)

1. **`out/aaa_hero_unified/tables/` and `renders/` are currently EMPTY (0 B).**
   - Across all of `out/`, only 3 `.bin` entries exist (`out/aaa_face_sprint/tables/{Expr_human_neutral,Rest_human_hero,TissueZone_human_hero}.bin`, and they are dangling symlinks into empty `out/gnm_wave2/lane01_hero_gpu_skin/tables/`).
   - `out/character-weights/` **is intact** (`gnm_head.npz` 53.8 MB, `BioSkin*.pt`, `identity_decoder_model.npz`).
   - `/Users/nicholasbardy/git/skyrim_max/output/human-plan/experiments/skin/loft_out/aaa_hero_unified/tables/` **is intact**: 111 entries (54 real files + 57 working symlinks, **0 broken**, **363.96 MiB** resolved). It contains all 54 static/base tables (`Rest_*`, `ExprBasis`, `Expr_*`, `RigidMeta`, `Pose_*`, `EyeMeta`, `EyeLinks`, `CorneaLUT`, `Drape*`, `OpaqueDraw`, `CorneaDraw`, `Ring`, `Stars`, `TissueZone_*`, `Style_*`, `Lens_*`), plus legacy `FaceAtlas_1024.bin` (84.0 MiB), `FaceAtlas_skin.bin` (212.8 MiB), and `Groom_{human,orc}_v2.bin` (12.288 MB each).
   - **Not present anywhere:** `FaceAtlas_packed.bin` (44,650,560 B = 42.582 MiB LFAP v1), `Groom_{human,orc}_adaptive_meta.bin` (1.465 MiB each), `Groom_{human,orc}_adaptive_cps.bin` (7.935 MiB each). These must be re-baked via `scenes/vera_hero/bake_unified_tables.py` and `scenes/vera_hero/build_grooms_v2.py` once the 54 static tables are restored/linked.
2. **`head_hero_v2` does NOT exist yet in this repo.**
   - `rg` across `scenes/`, `stdlib/`, `agent_notes/`, `tools/`, `docs/` returned 0 matches for `head_hero_v2` or `head_hero`. Section 7 specifies the clean integration contract for **both** live `scenes/vera_hero/gnm_hero_unified.loft` and the planned `head_hero_v2` target.
3. **Drift between `scenes/vera_hero/` and `out/aaa_hero_unified/`.**
   - `diff -rq` confirms all WGSL shaders (`gnm_shared_scene.wgsl`, `gnm_unified_rig.wgsl`, `gnm_face_unified.wgsl`, `gnm_hair_solid.wgsl`, `gnm_unified_post.wgsl`, `gnm_hair_test_post.wgsl`), `REPORT.md`, and manifests are **byte-identical**.
   - Only 5 files differ (path rebasing from `"tables/..."` / local `OUT_DIR` to `"../../out/aaa_hero_unified/tables/..."` / `REPO_ROOT / "out/aaa_hero_unified"`): `gnm_hero_unified.loft`, `gnm_hair_test.loft`, `bake_unified_tables.py`, `build_grooms_v2.py`, `render_unified_suite.py`.
   - `out/aaa_hero_unified/` additionally holds `CLAUDE_OPUS_REVIEW.md` (12 KiB), `profile_gpu.json` (104 KiB), `profile_gpu_v2.json` (110 KiB), `profile_combined.json` (156 KiB), and `tests/` (64 KiB, 14 scripts/logs).
   - **Legacy scene warning:** `scenes/vera_hero/render_unified_suite.py` still passes `"Groom": ...Groom_human_v2.bin` (legacy non-adaptive 16-CP table name), whereas `gnm_hero_unified.loft` uses `GroomMeta` + `GroomCPs` (`Groom_*_adaptive_{meta,cps}.bin`). `gnm_hair_test.loft` is an older variant loading `FaceAtlas_1024.bin` (`Quad × 5,505,024`) with `Normals` capacity `17821` (missing the second-half `F^T F - I` rows!) and `gnm_hair_test_post.wgsl`.

---

## 2. Directory & Asset Inventory

### `scenes/vera_hero/` (14 files, 776 KiB total)
| File | Size | Role |
|---|---:|---|
| `gnm_hero_unified.loft` | 6,352 B | Primary 23-pass scene (`LFAP v1` 42.58 MiB + `hair_tiles` + `F^T F - I` normals) |
| `gnm_hair_test.loft` | 6,325 B | Legacy variant (`FaceAtlas_1024.bin`, `Normals` 17,821 rows, `Style_human_fair_studio`) |
| `gnm_shared_scene.wgsl` | 5,284 B | Shared constants (`CAM_DIST=95`, `Z_NEAR=25`, `Z_FAR=220`), 3-rig lights, `project_pt`, `linear_depth_mm`, `light_clip_dir`, `orc_scar_eval` |
| `gnm_unified_rig.wgsl` | 24,933 B | 5 compute passes: `morph`, `rigid_pose`, `eyelid_cornea`, `drape_tusk`, `normals_strain` (no `//@import`) |
| `gnm_face_unified.wgsl` | 73,280 B | `vs_shadow`, `vs_rim_shadow`, `fs_depth`, `vs_opaque`/`fs_opaque_aaa` (3-MRT), `vs_cornea`/`fs_cornea_aaa`. Imports `frame_uniform.wgsl`, `stdlib/materials/cornea.wgsl`, `./gnm_shared_scene.wgsl` |
| `gnm_hair_solid.wgsl` | 44,567 B | Both legacy (`comb`, `vs_hair_{shadow,camera}`, `fs_hair_{solid,fringe}`) and active adaptive (`comb_deform`, `vs_hair_{shadow,opac}_adaptive`, `fs_hair_opac`, `comb_shade`, `project_segs`). Imports `frame_uniform.wgsl`, `stdlib/groom/curve.wgsl`, `stdlib/materials/hair_marschner.wgsl`, `./gnm_shared_scene.wgsl` |
| `gnm_unified_post.wgsl` | 7,163 B | `screen`, `clear`, `expose` (24-tap rotated irradiance-only Burley SSS + cornea + `HairResolved` + Khronos PBR Neutral). Imports `frame_uniform.wgsl`, `stdlib/materials/dermis.wgsl`, `./gnm_shared_scene.wgsl` |
| `gnm_hair_test_post.wgsl` | 6,413 B | Older post shader (non-annulus Burley loop, softer cornea alpha mask) |
| `bake_unified_tables.py` | 67,956 B | Bakes `FaceAtlas_packed.bin` (44,650,560 B), 11 `Style_*.bin`, 12 `Lens_*.bin`, links 54 static tables |
| `build_grooms_v2.py` | 61,607 B | Builds 48k-strand `Groom_{human,orc}_v2.bin` + adaptive `_meta.bin` / `_cps.bin` |
| `render_unified_suite.py` | 11,429 B | Legacy 16-shot 2048→1024 suite driver (references stale `Groom` table name) |
| `atlas_manifest.json` | 12,387 B | LFAP v1 header/offsets/scales, sphere-fit eye centers, 54 static table paths, 11 styles, 12 lenses |
| `groom_v2_manifest.json` | 31,640 B | 48k-strand counts, adaptive CP histograms, KD-tree burial/bend verification (`0.0%` buried) |
| `REPORT.md` | 8,781 B | Post-Claude-Opus-review 33-item summary + `profile_gpu_v2.json` numbers |

### `out/aaa_hero_unified/` (872 KiB on disk; `tables/` and `renders/` empty)
- **Active metadata/logs:** `atlas_manifest.json`, `groom_v2_manifest.json`, `REPORT.md`, `CLAUDE_OPUS_REVIEW.md`, `profile_gpu.json` (15-pass legacy), `profile_gpu_v2.json` (16-pass post-review legacy), `profile_combined.json` (23-pass current `hair_tiles`).
- **Expected baked sizes (from manifests):**
  - `FaceAtlas_packed.bin` (`LFAP v1`): `11,162,640 × 4 B = 44,650,560 B (42.582 MiB)`. Word offsets: `N=16`, `S=5,505,040`, `T=8,290,320`, `W=9,682,960`, `D=11,075,600`. Words `[8..10]` = crop `(u0.x, u0.y, side)`, `[11..15]` = scales `(S_SLOPE_MAX=1.2, T_BLOOD_MAX=0.52, T_BROWN_MAX=0.24, T_ROUGH_MAX=0.10, W_SLOPE_MAX=5.0)`. Covered: `86.48%`, `texel_mm=0.2032`, `0.0%` saturation across all 34 packed channels.
  - `Groom_human_adaptive_{meta,cps}.bin`: `1,536,000 B` + `8,320,000 B` (`501,189 / 520,000` CPs used; 29,500 scalp [12–15 segs], 14,260 beard [4–6], 1,900 stache [4], 1,900 brows [3–5], 440 lashes [3–5]).
  - `Groom_orc_adaptive_{meta,cps}.bin`: `1,536,000 B` + `8,320,000 B` (`411,441 / 520,000` CPs used; 9,000 topknot + 6,500 braids [14–15 segs], 27,060 beard [4–6], 1,400 stache [4], 3,600 brows [3–5], 440 lashes [3–4]).
  - `tests/`: 14 standalone NumPy/Python review verification scripts (`a.py`, `crop.py`, `g.py`, `leak.py`, `n.py`, `q.py`, `shade.py`, `z.py`, plus `.txt` outputs).

---

## 3. Exact Table Loading & VRAM Budget (`gnm_hero_unified.loft` + `stdlib/groom/tile.loft`)

### Scene Tables (28 total: 20 `from:` loaded + 8 runtime GPU; `99,719,788 B` = `95.100 MiB`)
| Table | Row | Capacity | Bytes | MiB | Source / Notes |
|---|---|---:|---:|---:|---|
| `Rest` | `v4` | 53,463 | 855,408 | 0.816 | `Rest_human.bin` (3× `vec4f` per vert: pos/csr_start, csr_cnt/udim/mask_a/mask_b, brow/eyelid) |
| `ExprBasis` | `v4` | 1,494,492 | 23,911,872 | 22.804 | `ExprBasis.bin` (CSR deltas, 383 modes) |
| `ExprWeights` | `f` | 384 | 1,536 | 0.001 | `Expr_human_smile.bin` |
| `Body`, `BodyA`, `BodyB`, `BodyFinal` | `v4` | 17,821 ea | 1,140,544 tot | 1.088 | Runtime ping-pong (`4 × 285,136 B`) |
| `RigidMeta` | `f` | 17,821 | 71,284 | 0.068 | `RigidMeta.bin` (0=skin, 1=up_teeth, 2=lo_teeth+tusks, 3=L_eye, 4=R_eye) |
| `PoseParams` | `v4` | 24 | 384 | 0.000 | `Pose_human_smile_after.bin` (jaw/eye SE(3), tusk cones, flags, rank-16 drape) |
| `EyeMeta` | `v4` | 17,821 | 285,136 | 0.272 | `EyeMeta.bin` |
| `EyeLinks` | `v4` | 17,821 | 285,136 | 0.272 | `EyeLinks.bin` |
| `CorneaLUT` | `f` | 64 | 256 | 0.000 | `CorneaLUT.bin` |
| `DrapeMeta` | `v4` | 17,821 | 285,136 | 0.272 | `DrapeMeta.bin` |
| `DrapeBasis` | `v4` | 40,000 | 640,000 | 0.610 | `DrapeBasis.bin` (17 `vec4f`/drape vert) |
| `OpaqueDraw` | `v4` | 101,364 | 1,621,824 | 1.547 | `OpaqueDraw.bin` (`(v_idx, u, v, ?)`) |
| `CorneaDraw` | `v4` | 4,608 | 73,728 | 0.070 | `CorneaDraw.bin` |
| `Ring` | `v2` | 105,972 | 847,776 | 0.809 | `Ring.bin` (1-ring directed triangle pairs) |
| `Stars` | `f` | 17,822 | 71,288 | 0.068 | `Stars.bin` (CSR offsets into `Ring`) |
| `Normals` | `v4` | 35,642 | 570,272 | 0.544 | Runtime: `[0..17820]` smooth `n` + `floor(ao*1024)+strain`; `[17821..35641]` rest-frame `F^T F - I` |
| `TissueZone` | `v4` | 53,463 | 855,408 | 0.816 | `TissueZone_human.bin` (3× `vec4f`/vert) |
| `FaceAtlas` | `u` | 11,162,640 | 44,650,560 | 42.582 | `FaceAtlas_packed.bin` (LFAP v1: `N` 4-slice mip-major + crop `S`/`T`/`W`/`D`) |
| `GroomMeta` | `v4` | 96,000 | 1,536,000 | 1.465 | `Groom_human_adaptive_meta.bin` (2× `vec4f`/strand × 48k) |
| `GroomCPs` | `v4` | 520,000 | 8,320,000 | 7.935 | `Groom_human_adaptive_cps.bin` |
| `DeformedCPs` | `v4` | 520,000 | 8,320,000 | 7.935 | Runtime deformed adaptive CPs |
| `SegLinks` | `v4` | 144,000 | 2,304,000 | 2.197 | Runtime max-3 shadow/opacity links per strand (lashes excluded) |
| `StrandShade` | `v4` | 192,000 | 3,072,000 | 2.930 | Runtime 4 shaded samples × 48k strands |
| `Style` | `v4` | 12 | 192 | 0.000 | `Style_human_fairM_studio.bin` (`[0..9]` active, `[10..11]` spare) |
| `Lens` | `v4` | 3 | 48 | 0.000 | `Lens_portrait_groomed.bin` (`[2].z` = skin/fold toggle: `0`=proc, `1`=measured S/T, `2`=+folds W/D) |

### `stdlib::groom::tile::hair_tiles` Internal Tables (7 total; `81,572,932 B` = `77.794 MiB`)
`ScreenSegs` (`v4 × 1,416,000` = `21.606 MiB`, max `472,000` segs × 3 `vec4f`), `BinMeta` (`u × 16` = `64 B`), `TileCounts` (`u × 16,384` = `64 KiB`), `TileOffsets` (`u × 16,385` = `64 KiB`), `TileCursors` (`u × 16,384` = `64 KiB`), `TileSegIds` (`u × 6,291,456` = `24.000 MiB`), `ReplayState` (`v4 × 2,097,152` = `32.000 MiB`).

**Grand Total:** **35 tables = `181,292,720 B` (`172.894 MiB`)**; largest single buffer = `FaceAtlas` (`42.582 MiB`).

### Render Targets (10 total + Swapchain)
`Light` (`depth32f 1536×1536`), `HairLight` (`depth32f 1536×1536`), `HairOpac` (`rgba16f 512×512`), `RimLight` (`depth32f 1536×1536`), `Z` (`depth32f view`), `Plate`/`SpecPlate`/`AlbedoPlate`/`CorneaLayer`/`HairResolved` (`rgba16f view`).

---

## 4. Exact 23-Pass Pipeline & Binding Slot Contract

Each WGSL module declares a static superset of `@group(1)` (read storage), `@group(2)` (write storage), and `@group(3)` (textures). Every pass binds **only the subset its entry point touches** (max 8 storage bindings per pass):

- **`gnm_unified_rig.wgsl`** — `@group(1)`: `0:Rest`, `1:ExprBasis`, `2:ExprWeights`, `3:RigidMeta`, `4:PoseParams`, `5:BodyInA`, `6:BodyInB`, `7:EyeMeta`, `8:EyeLinks`, `9:CorneaLUT`, `10:BodyInC`, `11:Stars`, `12:Ring`, `13:DrapeMeta`, `14:DrapeBasis`, `15:BodyIn`; `@group(2)`: `0:BodyRaw`, `1:BodyRigid`, `2:BodyEye`, `3:Body`, `4:OutNormals`.
- **`gnm_face_unified.wgsl`** — `@group(1)`: `0:Body`, `1:Rest`, `2:OpaqueDraw`, `3:CorneaDraw`, `4:Normals`, `5:Style`, `6:Lens`, `7:TissueZone`, `8:FaceAtlas`; `@group(3)`: `0:Light`, `1:Z`, `2:HairLight`, `3:RimLight`.
- **`gnm_hair_solid.wgsl`** — `@group(1)`: `0:Body`, `1:Rest`, `2:OpaqueDraw`, `3:Groom`, `4:Lens`, `5:Style`, `6:Fibers`, `7:GroomMeta`, `8:GroomCPs`, `9:DeformedCPs`, `10:SegLinks`, `11:StrandShade`; `@group(2)`: `0:Combed`, `1:DeformedOut`, `2:LinksOut`, `3:ScreenSegs`, `4:BinMeta`, `5:StrandShadeOut`; `@group(3)`: `0:Z`, `1:HairZ`, `2:Light`, `3:HairLight`, `4:RimLight`, `5:HairOpac`.
- **`stdlib/groom/tile.wgsl`** — `@group(1)`: `0:ScreenSegs`, `1:MetaIn`, `2:CountsIn`, `3:OffsetsIn`, `4:IdsIn`, `5:ReplayFlagsIn`, `6:ReplayStateIn`; `@group(2)`: `0:TileCounts`, `1:TileOffsets`, `2:TileCursors`, `3:TileSegIds`, `4:BinMeta`, `5:ReplayStateOut`; `@group(3)`: `0:Z`, `1:HairResolved` (`texture_storage_2d<rgba16float, write>`).
- **`gnm_unified_post.wgsl`** — `@group(1)`: `0:Lens`, `1:Style`; `@group(3)`: `0:Plate`, `1:SpecPlate`, `2:AlbedoPlate`, `3:Z`, `4:CorneaLayer`, `5:HairResolved`.

| # | Pass | Shader Entry | Work / Verts | Reads (alias) | Writes (alias) |
|---:|---|---|---|---|---|
| 0 | `morph` | `rig::morph` | `dispatch(279)` @64 | `Rest, ExprBasis, ExprWeights` | `Body as BodyRaw` |
| 1 | `rigid_se3` | `rig::rigid_pose` | `dispatch(279)` @64 | `Rest, RigidMeta, PoseParams, Body as BodyInA` | `BodyA as BodyRigid` |
| 2 | `eyelid_cornea` | `rig::eyelid_cornea` | `dispatch(279)` @64 | `PoseParams, BodyA as BodyInB, EyeMeta, EyeLinks, CorneaLUT` | `BodyB as BodyEye` |
| 3 | `drape_tusk` | `rig::drape_tusk` | `dispatch(279)` @64 | `PoseParams, BodyB as BodyInC, Stars, Ring, DrapeMeta, DrapeBasis` | `BodyFinal as Body` |
| 4 | `normals` | `rig::normals_strain` | `dispatch(279)` @64 | `BodyFinal as BodyIn, Rest, Stars, Ring` | `Normals as OutNormals` |
| 5 | `rim_shadow` | `shade::vs_rim_shadow / fs_depth` | `101,364` verts | `BodyFinal, OpaqueDraw, Style, Lens` | `RimLight` |
| 6 | `comb_deform` | `hair::comb_deform` | `dispatch(750)` @64 | `BodyFinal, Rest, OpaqueDraw, GroomMeta, GroomCPs` | `DeformedCPs, SegLinks` |
| 7 | `shadow` | `shade::vs_shadow / fs_depth` | `101,364` verts | `BodyFinal, OpaqueDraw, Style, Lens` | `Light` |
| 8 | `hair_shadow` | `hair::vs_hair_shadow_adaptive` | `864,000` verts | `DeformedCPs, SegLinks, Lens, Style` | `HairLight` |
| 9 | `clear_opacity` | `post::screen / clear` | `3` verts | `FrameUniform` | `HairOpac` |
| 10 | `hair_opacity` | `hair::vs_hair_opac_adaptive / fs_hair_opac` | `864,000` verts (add) | `DeformedCPs, SegLinks, Lens, Style, HairLight` | `HairOpac` |
| 11 | `comb_shade` | `hair::comb_shade` | `dispatch(750)` @64 | `BodyFinal, OpaqueDraw, GroomMeta, DeformedCPs, Lens, Style, Light, HairLight, HairOpac, RimLight` | `StrandShade` |
| 12 | `actor` | `shade::vs_opaque / fs_opaque_aaa` | `101,364` verts | `BodyFinal, Rest, OpaqueDraw, TissueZone, FaceAtlas, Normals, Style, Lens, Light, HairLight, RimLight` | `Plate, SpecPlate, AlbedoPlate, Z` |
| 13 | `clear_cornea` | `post::screen / clear` | `3` verts | `FrameUniform` | `CorneaLayer` |
| 14 | `cornea` | `shade::vs_cornea / fs_cornea_aaa` | `4,608` verts (add) | `BodyFinal, Rest, CorneaDraw, TissueZone, Normals, Style, Lens, Z, RimLight` | `CorneaLayer` |
| 15 | `clear_bins` | `tiles::clear_bins` | `dispatch(256)` @64 | `FrameUniform` | `TileCounts, TileOffsets, BinMeta` |
| 16 | `project_segs` | `hair::project_segs` | `dispatch(750)` @64 | `GroomMeta, DeformedCPs, StrandShade, Lens, Z` | `ScreenSegs, BinMeta` |
| 17 | `bin_count` | `tiles::bin_count` | `dispatch(7375)` @64 | `ScreenSegs, BinMeta as MetaIn` | `TileCounts` |
| 18 | `tile_scan` | `tiles::tile_scan` | `dispatch(1)` @256 | `TileCounts as CountsIn` | `TileOffsets, TileCursors, BinMeta` |
| 19 | `bin_scatter` | `tiles::bin_scatter` | `dispatch(7375)` @64 | `ScreenSegs, BinMeta as MetaIn, TileOffsets as OffsetsIn` | `TileCursors, TileSegIds` |
| 20 | `tile_raster` | `tiles::tile_raster` | `dispatch(128,128,1)` @8×8 | `ScreenSegs, TileOffsets, TileSegIds, Z` | `TileCursors, BinMeta, ReplayState, HairResolved` |
| 21 | `tile_replay` | `tiles::tile_replay` | `dispatch(128,128,1)` @8×8 | `ScreenSegs, TileOffsets, TileSegIds, BinMeta, TileCursors, ReplayState, Z` | `HairResolved` |
| 22 | `expose` | `post::screen / expose` | `3` verts | `Lens, Style, Plate, SpecPlate, AlbedoPlate, Z, CorneaLayer, HairResolved` | `Swapchain` |

**Active tissue branching in `fs_opaque_aaa` (`actor`):**
- `tile == 1001`: Skin, lips, brows, freckles, pores, Langer ridges, meso-creases, dynamic folds (`S`/`T`/`W`/`D` gated by `Lens[2].z`), Orc hide/scar (`scene::orc_scar_eval`), ear backlighting (`is_ear` branchless PCF), mouth socket darkening.
- `tile == 1002 || 1004`: Eye interior (sphere-fit centers, `r_iris=0.356`, posed eyelid sky/dir visibility, cornea-iris caustic crescent, episcleral HbO₂ sclera; bypasses shared spec/rim completely).
- `tile == 1006`: Teeth & tusks (2-layer enamel/dentin, perikymata, gums, single corner + upper-lip attenuation).
- `tile == 1007`: Tongue (papillae, sulcus, crimson SSS, saliva coat; jaw-blended in `rig::rigid_pose`).
- Separate `cornea` pass: refractive cornea/tear clearcoat + concave Young-Laplace meniscus.

---

## 5. Apple M4 Metal Timings (Recorded Profiles in `out/aaa_hero_unified/`)

All 3 profiles are **60 frames, `Apple M4 (Metal)`, `precision: half`, `contended: true`**.

| Profile | Passes | Frame `min / p50 / p95 / max` (ms) | Control `p50 / p95` (ms) | Load `before / after` | Notes |
|---|---:|---|---|---|---|
| `profile_gpu.json` | 15 | `17.948 / 19.104 / 20.877 / 35.893` | `0.102 / 0.103` | `2.92 / 0.95` | Pre-review solid hair (no `rim_shadow`) |
| `profile_gpu_v2.json` | 16 | `30.352 / 37.557 / 44.323 / 52.857` | `0.101 / 0.123` | `2.92 / 0.85` | Post-review 4.32M-vert solid+fringe hair |
| `profile_combined.json` | 23 | `36.252 / 43.153 / 53.317 / 58.922` | `1.315 / 6.022` | `2.06 / 2.08` | **Current `hair_tiles` pipeline** (heavy contention!) |

**Per-pass `min / p50 / p95` (ms) — `profile_combined.json` (23 passes):**
- Rig (`0–4`): `morph` `0.402/0.521/1.493`, `rigid_se3` `0.021/0.033/0.261`, `eyelid_cornea` `0.025/0.035/0.081`, `drape_tusk` `0.014/0.022/0.093`, `normals` `0.050/0.087/0.173`.
- Shadows & Hair pre-pass (`5–11`): `rim_shadow` `0.491/1.987/6.073`, `comb_deform` `0.000/0.000/0.000` (coalesced timestamp), `shadow` `0.523/1.965/5.944`, `hair_shadow` `0.593/1.404/4.091`, `clear_opacity` `0.019/0.446/3.380`, `hair_opacity` `0.985/1.625/7.093`, `comb_shade` `0.522/1.843/6.036` (4-sample symmetric 8-node Chiang).
- Face & Cornea (`12–14`): `actor` `5.257/12.958/17.193` (vs `4.618/5.813/6.793` in low-contention `v2`; note `actor` grew from `1,727` to `2,262` ALU ops and `41` to `73` transcendentals with LFAP+folds!), `clear_cornea` `0.227/2.243/17.986`, `cornea` `0.230/2.332/16.377`.
- `hair_tiles` (`15–21`): `clear_bins` `0.000/0.000/0.000`, `project_segs` `5.239/21.113/27.813` (**#1 hotspot**), `bin_count` `0.370/0.471/0.691`, `tile_scan` `0.049/0.062/0.104`, `bin_scatter` `0.442/0.651/0.813`, `tile_raster` `8.738/10.277/12.256` (**#2 hotspot**), `tile_replay` `3.476/4.093/6.641`.
- Post (`22`): `expose` `0.925/2.254/4.625` (vs `0.713/0.807/0.905` in `v2`).

> **Measurement caveat:** In `profile_combined.json`, `control_p50` is **13× higher** than in `v2` (`1.315 ms` vs `0.101 ms`) and summed pass `p50`s exceed frame `p50` (`43.15 ms`) because TBDR pass timestamps overlap/stall under contention. Treat `min` (`36.25 ms` total; `project_segs=5.24`, `actor=5.26`, `tile_raster=8.74`, `tile_replay=3.48`) as closer to clean hardware cost until re-profiled uncontended.

---

## 6. `tools/loft-verify/face_timeline.py` Audit (1,878 lines)

- **Subcommands:**
  - `rebuild`: Composes 3 strips (`timeline_strip_fair.webp`, `timeline_strip_dark_orc.webp`, `timeline_strip_1to1_details.webp`), self-contained `out/face_timeline/index.html` (currently present: `1,226,743 B`!), and `timeline_manifest.json` (`5,542 B`). Uses hard-coded crop boxes from `out/swarm_showcase_2026_12_26/` (not checked here) and reads `profile_gpu_v2.json` / `profile_combined.json` medians.
  - `snapshot --label ... --scene scenes/vera_hero/gnm_hero_unified.loft`:
    1. Runs `target/lab/loft check --offline --json <scene>` and records `ok`, pass count, `all_det`, `max_binding_mib`, `vram_tables_mib`, `max_storage_per_stage`.
    2. Renders **4 locked shots** at `1024×1024` via `agent-build --gpu-burst` into `out/face_timeline/snapshots/<seq>_<sha>/`: `fair_studio.webp` (measures cheek R/G), `dark_studio.webp`, `orc_hero.webp`, `eye_closeup.webp`.
    3. **Hard table dependencies** (all currently MISSING from `out/aaa_hero_unified/tables/`!): `Rest_{human,orc_hero}`, `TissueZone_{human,orc_hero}`, `Expr_{human_smile,orc_snarl}`, `Pose_{human_smile,orc_snarl}_after`, `Groom_{human,orc}_adaptive_{meta,cps}`, `Style_{human_fairM_studio,human_darkM_studio,orc_hero_studio}`, `Lens_{portrait_groomed,portrait_dark,portrait_orc,closeup_eye}`.
    4. **Compatibility invariant for Wave 1–3:** any scene passed to `snapshot` must keep those exact table alias names (`Rest`, `TissueZone`, `ExprWeights`, `PoseParams`, `GroomMeta`, `GroomCPs`, `Style`, `Lens`) and compatible `Style`/`Lens` row layouts so `--table K=V` overrides keep working unchanged.

---

## 7. Clean Plug-In Contract for Wave 1 / 2 / 3 Upgrades (`vera_hero` AND `head_hero_v2`)

Because `head_hero_v2` does not exist yet, treat `gnm_hero_unified.loft` as the reference ABI and build `head_hero_v2` as a **sibling scene consuming the same table/shader seams** (keep `scenes/vera_hero/` strictly backward-compatible for `face_timeline.py snapshot`):

1. **Preserve the `face_timeline.py` override seam (`--table`):** Keep table names `Rest`, `TissueZone`, `ExprWeights`, `PoseParams`, `GroomMeta`, `GroomCPs`, `Style`, `Lens` identical in both `vera_hero` and `head_hero_v2`. If Wave 2 adds new parameters (e.g., spectral/SSS/wrinkle knobs), pack them into spare `Style[10..11]` or `Lens[2].w` — or add a separate optional table with a zero-default so legacy `Style_*.bin` (192 B) and `Lens_*.bin` (48 B) stay valid.
2. **Wave 1 (LFAP / Skin / Micro-relief / Measured Folds):**
   - `gnm_face_unified.wgsl` already routes all skin lookup through `sample_face_atlas`, `sample_skin_{s,t,w,d}`, `bioskin_reflectance`, and `Lens[2].z` (`0`=proc, `1`=measured, `2`=+folds).
   - Keep `Normals` sized `2 × NUM_VERTS` (`35,642` in `vera_hero`) so the second half stays reserved for `F^T F - I` strain tensors; do **not** copy the `17,821` bug from `gnm_hair_test.loft`.
   - New atlas formats should bump `FaceAtlas[0..1]` version/header words rather than silently changing `LFAP v1` (`44,650,560 B`) offsets; `head_hero_v2` can bind a new `stdlib/` atlas module with the same `SkinMoments` struct output.
3. **Wave 2 (Eyes, Eyelids, Teeth, Dynamic Wrinkles, Lighting/IBL):**
   - Eye/cornea upgrades plug cleanly into `posed_lid`, `tile == 1002/1004`, and `fs_cornea_aaa` — all already isolated from skin's spec/rim path. Keep `CorneaLayer` premultiplied/additive contract intact for `expose`.
   - Teeth/oral upgrades plug into `tile == 1006/1007` and `oral_cavity_indirect` without touching any bind group slot.
   - Keep `actor` outputting the exact 3-MRT contract (`@location(0) diff_irrad` + `.w=sss_weight`, `@location(1) spec_plate` + `.w=sss_rad_scale`, `@location(2) albedo_plate`) so `gnm_unified_post.wgsl` remains decoupled from tissue shader internals (and can be upgraded to separable/dual-lobe SSS or new tonemapper independently).
   - Any new shadow/AO/env textures go into `@group(3)` slots `>= 4` in `gnm_face_unified.wgsl` and `>= 6` in `gnm_unified_post.wgsl` (existing slots stay fixed).
4. **Wave 3 (Hair Speed & Quality — `project_segs` & `tile_raster`):**
   - Keep the `stdlib::groom::tile::hair_tiles(project_hair, Z, HairResolved)` schedule macro unchanged: both `vera_hero` and `head_hero_v2` only need to implement `schedule project_hair(depth_tex)` writing `ScreenSegs` (3× `vec4f`/seg) + `BinMeta[0]`.
   - Highest-leverage M4 wins (from `profile_combined.json`): optimize `project_segs` (`min 5.24 ms`, `p50 21.11 ms` — e.g., tighter cull / fewer redundant CP reads / async or merged `comb_deform+project` when static), and tune `tile_raster` (`min 8.74 ms`, `p50 10.28 ms` — `CACHE_SIZE=64`, K=8+tail fast-path). Note `gnm_face_unified.wgsl` is also `2,262` ALU ops / `73` transcendentals — consider splitting procedural noise vs measured atlas path via compile-time or `head_hero_v2` variant.
5. **Immediate Unblock Before Wave 1 Renders:** Restore/symlink the 54 static tables from `/Users/nicholasbardy/git/skyrim_max/output/human-plan/experiments/skin/loft_out/aaa_hero_unified/tables/` into `out/aaa_hero_unified/tables/`, then re-run `scenes/vera_hero/bake_unified_tables.py` (produces `FaceAtlas_packed.bin`) and `scenes/vera_hero/build_grooms_v2.py` (produces `Groom_*_adaptive_{meta,cps}.bin`), and update `render_unified_suite.py` (or retire it in favor of `face_timeline.py snapshot`).
