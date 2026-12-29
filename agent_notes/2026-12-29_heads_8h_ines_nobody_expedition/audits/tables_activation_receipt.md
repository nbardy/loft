# Head Binary Tables Restore & Activation Receipt (Neon-H8)

**Date:** 2026-12-29  
**Mode:** CPU-only (zero GPU commands, `0 LOC` modified in `crates/`, `stdlib/`, `scenes/`; all binary writes strictly under gitignored `out/`)  
**References:** [19_head_tables_rebuild_recipe.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/19_head_tables_rebuild_recipe.md), [25_vera_tables_symlink_plan.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/25_vera_tables_symlink_plan.md)

---

## 1. `out/aaa_hero_unified/tables/` Activation & Bake (Vera / Unified GNM)

- **Zero-copy static symlinks:** Populated real local directory `out/aaa_hero_unified/tables/` with per-file `realpath` symlinks from `/Users/nicholasbardy/git/skyrim_max/output/human-plan/experiments/skin/loft_out/aaa_hero_unified/tables/` (excluding unused legacy blobs `FaceAtlas_1024.bin`, `FaceAtlas_skin.bin`, `Groom_human_skin.bin`, `Groom_human_v2.bin`, `Groom_orc_v2.bin`).
- **Fresh local CPU bakes (under `agent-build --light --cpu-cores 1`, atomic local writes — zero mutations to `skyrim_max`):**
  - `scenes/vera_hero/bake_unified_tables.py` (73.37s): emitted `FaceAtlas_packed.bin` + 11 local `Style_*.bin` + 12 local `Lens_*.bin` (`skin_mode=2.0`).
  - `scenes/vera_hero/build_grooms_v2.py`: emitted `Groom_{human,orc}_v2.bin` + `Groom_{human,orc}_adaptive_{meta,cps}.bin` (`0.0%` buried roots/points, all pose & scar assertions passed).
- **Final inventory:** `113` `.bin` entries (`30` local files, `83` valid symlinks, **`0` broken symlinks**).

| Key Baked Table | Bytes | SHA-256 |
|---|---:|---|
| `out/aaa_hero_unified/tables/FaceAtlas_packed.bin` | `44,650,560` | `9f5353928601c2e2a88b63936db4259d7723ae89393bba9f7b0df67ce28a804f` |
| `out/aaa_hero_unified/tables/Groom_human_adaptive_meta.bin` | `1,536,000` | `93069d2342362f43381694b83854b9b141b62d1cba532744cc78764c6e9b982a` |
| `out/aaa_hero_unified/tables/Groom_human_adaptive_cps.bin` | `8,320,000` | `4e51a1306229547342364e068ad29fc623de84cfd7ed0579f963c23f5208aab9` |

*(Note: legacy `scenes/vera_hero/gnm_hair_test.loft` still references excluded legacy `FaceAtlas_1024.bin`; `gnm_hero_unified.loft` uses `FaceAtlas_packed.bin` and is 100% green.)*

---

## 2. `out/vertical_9_head/` & `out/tier_pyramid_v1/` Restore & Rebuild

- **HF archive restore:** Downloaded `Nbardy/archive-loft-out-vertical_9_head` (`vertical_9_head-2026-12-29.tar.zst`, rev `d0008c3c8153619ee24d79dcd553d54f3c3fee82`), verified archive SHA-256 `e14efedabb85da6cc634862c5e8c76a7f1a332c32dc9ee0fdbc05767c011b3e1` (exact match), and extracted via `realpath` into `out/` (`elba_gnm.npz` `55,770,483 B`, `elba_warp.npz` `927,525 B` intact).
- **4-stage CPU rebuild (dependency order under `agent-build --light --cpu-cores 1`, ~55s active runtime):**
  1. `out/tier_pyramid_v1/tier1_geom/build_tier1_geom.py`
  2. `out/tier_pyramid_v1/tier2_tables/distill_portrait_table.py`
  3. `out/tier_pyramid_v1/tier3_optics/bake_cornea_caustic_lut.py`
  4. `out/tier_pyramid_v1/tier3_hair_and_scene/build_tier3_hair.py`
- **All 16 `.bin` files rebuilt; 9/9 manifest SHA-256 receipts matched bit-for-bit:**

| Table | Bytes | SHA-256 | Manifest Match |
|---|---:|---|---|
| `tier1_geom/FacetTier0.bin` | `1,695,552` | `45b057c154a06531630fa9f9b9cf3de74f8e8fb261b21d437c9622f583a0d3e0` | **EXACT** |
| `tier1_geom/MeshTier0.bin` | `2,281,088` | `a8e3035a639a07f349c9860124d95846d6fd02142f673b5e36ea92c1170b8ff0` | **EXACT** |
| `tier1_geom/FacetTier1.bin` | `6,782,208` | `838af7b0b92f09e455f6232c18086daedab2224cb51644f388794b94dd82c096` | **EXACT** |
| `tier1_geom/MeshTier1.bin` | `9,216,000` | `0e32f29eaa3a64fc9e9b24681748ea5c32f898597bb221c3065053c34fe28051` | **EXACT** |
| `tier1_geom/Tier1SculptDelta_s0.bin` | `149,253` | `e49964a685b232cb07d0e2938d268657164db8eb23da4effddf283ceaf0aae85` | verified |
| `tier1_geom/Tier1SculptDelta_s1.bin` | `149,253` | `b742a586dafb9c50a85ebfb121689c8b6b04e68ccaea2f8bbcb219ee85e596ac` | verified |
| `tier2_tables/OgrenciGrid.bin` | `1,179,648` | `4c1284510c48c5f2a9c6275c06330373f176cc450dace3e827a829b58e162443` | **EXACT** |
| `tier2_tables/OgrenciCreases.bin` | `524,288` | `c6aa657f6688d9df86ae48e64abba62133552a36efad17d634c92e2d75091fd4` | **EXACT** |
| `tier2_tables/OgrenciSpots.bin` | `524,288` | `141e7441e0a78c532da09bb4c32830a5c297e30ddca00b482500194decfba028` | **EXACT** |
| `tier2_tables/OgrenciTileBin.bin` | `2,228,224` | `4e1e9e798f63fd21b98b9f6cfdc6c40dd9b898a58b1a47f754dcebe33c8030c8` | **EXACT** |
| `tier2_tables/OgrenciCompact_s0.bin` | `278,748` | `4a89ce61de5a4a1ed786dcdf376c127f6b7af1982219ed754e1e7764b72eef26` | verified |
| `tier2_tables/OgrenciCompact_s1.bin` | `278,748` | `fd55a57425f9330b4e465d4372afe6ce16bf5781c04d67b093f57308e87b2740` | verified |
| `tier3_optics/CorneaCausticLUT.bin` | `1,048,576` | `249c44f8c333b01f801a97199abe66f0e69e69e2f85986377bb19e37db8bbf46` | **EXACT** |
| `tier3_hair_and_scene/HairRootMap.bin` | `2,097,152` | `6a3bd33d403d795d32f404f5aedf327d20b2d980db6f812b4cff864901bc532b` | verified |
| `tier3_hair_and_scene/HairStrands.bin` | `4,718,592` | `03351b691598ebe1b5c489a6ee8857955ad8088488a8caf50c67e9ed48dacad6` | verified |
| `tier3_hair_and_scene/HairBind.bin` | `1,572,864` | `289b06da2755a3ef336195cac1e00959c9fb6137cc15c4c3d2360d647d42faf5` | verified |

---

## 3. Offline `loft check` Verification Gates (CPU-Only)

Both target scenes passed `target/lab/loft check --offline --precision f32 --json` with **`exit_code: 0`**, **`ok: true`**, and **`0` diagnostics / `0` missing file errors**:

| Scene | `ok` | Diagnostics | Modules / Passes | `vram_tables_mib` | `max_storage_per_stage` | `det` |
|---|---:|---:|---:|---:|---:|---|
| `out/tier_pyramid_v1/tier3_hair_and_scene/tier_pyramid_compare.loft` | `true` | `0` | `5` / `5` | `32.30 MiB` | `6` | all `true` |
| `scenes/vera_hero/gnm_hero_unified.loft` | `true` | `0` | `22` / `23` | `172.89 MiB` | `8` | all `true` |
