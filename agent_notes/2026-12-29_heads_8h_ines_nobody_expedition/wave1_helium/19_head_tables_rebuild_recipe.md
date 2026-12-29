# Head Binary Tables & Scene Asset Readiness Audit (Helium-H19)

**Date:** 2026-12-29  
**Mode:** Read-only audit (zero code edits, zero downloads, zero bakes executed)  
**Host free disk:** `69 GiB` available (`/System/Volumes/Data`)  
**Prebuilt CLI:** `target/lab/loft` (`17M`, present)

---

## 1. Current `.bin` & Asset Inventory on Disk

| Directory | `.bin` files on disk | Status & Notes |
|---|---:|---|
| `out/tier_pyramid_v1/` | **0** | All 4 builders, `.wgsl`/`.loft` scenes, manifests, logs, `.webp` previews, and `metal_live/*.png` + `prof_*.json` are intact; only `.bin` outputs were purged. |
| `out/aaa_hero_unified/tables/` | **0** | Empty directory. Scripts (`bake_unified_tables.py`, `build_grooms_v2.py`), `.loft`/`.wgsl`, and manifests remain intact. |
| `out/aaa_face_sprint/tables/` | **0 valid (3 broken symlinks)** | `Expr_human_neutral.bin`, `Rest_human_hero.bin`, `TissueZone_human_hero.bin` point to empty `out/gnm_wave2/lane01_hero_gpu_skin/tables/`. |
| `out/campaign_5h_hacky_stunning/` | **0** | All `.loft`/`.py`/`.json` intact. Its `round_4` scenes reference `out/vertical_9_head/.../*.bin` and `out/campaign_12h_continuum_frontier/.../*.bin` (both archived). |
| `out/campaign_12h_continuum_frontier/` | **0** | Archived to private HF (`RESTORE.md` only): `Nbardy/archive-loft-out-campaign_12h_continuum_frontier` (`2.87 GB` `tar.zst`, rev `803030c124af44c4d5b40b17902d534ab339dba4`). Not cached locally. |
| `out/vertical_9_head/` | **0** | Archived to private HF (`RESTORE.md` only): `Nbardy/archive-loft-out-vertical_9_head` (**`0.52 GB` / `519,816,770 B`** `tar.zst`, rev `d0008c3c8153619ee24d79dcd553d54f3c3fee82`). Not cached locally. |
| `scenes/vera_hero/` | **0** | All `.loft`/`.wgsl`/`.py`/manifests intact. `gnm_hero_unified.loft` reads `../../out/aaa_hero_unified/tables/*.bin`. |
| `out/character-weights/` | **N/A (intact `.npz`/`.pt`)** | Live on disk (~188 MB): `gnm_head.npz` (`53.8M`), `gnm_openxr_head.npz` (`33.6M`), `BioSkin.pt`, `BioSkinAO.pt`, `BioSkinRGB.pt`. |
| **`/Users/nicholasbardy/git/skyrim_max/output/human-plan/experiments/skin/loft_out/aaa_hero_unified/tables/`** | **111/111 valid (0 broken)** | **LIVE on disk (~373 MB dereferenced).** Sibling folders also intact: `aaa_face_sprint/tables/` (31 `.bin`), `gnm_wave2/lane01_hero_gpu_skin/tables/` (20 `.bin`), `gnm_frontier_12/exp06_loft_gpu/tables/` (15 `.bin`). |

### What `skyrim_max/.../aaa_hero_unified/tables/` Already Covers (Zero Download)
- **17 of 20** tables required by [gnm_hero_unified.loft](file:///Users/nicholasbardy/git/loft/scenes/vera_hero/gnm_hero_unified.loft) are **live and valid** right now:
  `CorneaDraw.bin` (72K), `CorneaLUT.bin` (256B), `DrapeBasis.bin` (480K), `DrapeMeta.bin` (278K), `ExprBasis.bin` (23M), `Expr_human_smile.bin` (1.5K), `EyeLinks.bin` (278K), `EyeMeta.bin` (278K), `Lens_portrait_groomed.bin` (48B), `OpaqueDraw.bin` (1.5M), `Pose_human_smile_after.bin` (384B), `Rest_human.bin` (835K), `RigidMeta.bin` (70K), `Ring.bin` (828K), `Stars.bin` (70K), `Style_human_fairM_studio.bin` (192B), `TissueZone_human.bin` (835K).
- Also live there: `FaceAtlas_1024.bin` (84M), `FaceAtlas_skin.bin` (213M), `Groom_human_skin.bin` (12M), `Groom_human_v2.bin` (12M), `Groom_orc_v2.bin` (12M), plus `Expr_*`, `Pose_*`, `Lens_*`.
- **Missing (3 files)** for `gnm_hero_unified.loft`: `FaceAtlas_packed.bin`, `Groom_human_adaptive_cps.bin`, `Groom_human_adaptive_meta.bin`.

---

## 2. Dependency Audit for `out/tier_pyramid_v1/` Builders

| Builder | External Inputs Required | On Disk? | Output `.bin` Tables (Exact Size) |
|---|---|---|---|
| [bake_cornea_caustic_lut.py](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier3_optics/bake_cornea_caustic_lut.py) | None (pure CPU NumPy/SciPy/PIL) | **YES** | `CorneaCausticLUT.bin` (`1,048,576 B`) |
| [build_tier1_geom.py](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier1_geom/build_tier1_geom.py) | `out/vertical_9_head/02_red_contour_sculpt_loop/{elba_gnm.npz, elba_warp.npz}` | **NO** (in `0.52 GB` HF archive) | `MeshTier0.bin` (`2,281,088 B`), `FacetTier0.bin` (`1,695,552 B`), `MeshTier1.bin` (`9,216,000 B`), `FacetTier1.bin` (`6,782,208 B`), `Tier1SculptDelta_s0.bin` (`149,253 B`), `Tier1SculptDelta_s1.bin` (`149,253 B`) |
| [distill_portrait_table.py](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier2_tables/distill_portrait_table.py) | `elba_gnm.npz`, `elba_warp.npz`, `out/reference_board/`, `/tmp/ediz_nobody_repo/src/{doku/ogrenci.ts, cizici/renk.ts}` | **PARTIAL** (`reference_board/` OK, `/tmp/ediz_nobody_repo/src` OK; only `elba_*.npz` missing) | `OgrenciGrid.bin` (`1,179,648 B`), `OgrenciCreases.bin` (`524,288 B`), `OgrenciSpots.bin` (`524,288 B`), `OgrenciTileBin.bin` (`2,228,224 B`), `OgrenciCompact_s{0,1}.bin` (`278,748 B` ea) |
| [build_tier3_hair.py](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier3_hair_and_scene/build_tier3_hair.py) | `elba_gnm.npz`, `elba_warp.npz`, **AND** `tier1_geom/{Mesh,Facet}Tier{0,1}.bin` (must run **after** `build_tier1_geom.py` to emit `HairBind.bin`!) | **NO** (needs `elba_*.npz` + Tier 1 `.bin`) | `HairRootMap.bin`, `HairStrands.bin`, `HairBind.bin` |

**Total `tier_pyramid_compare.loft` VRAM tables:** `~32.3 MiB`.

### Environment Readiness (Verified Live)
- **HF auth token file:** `~/.cache/huggingface/token` **PRESENT**
- **Archive tools:** `/opt/homebrew/bin/zstd` **PRESENT**, `~/git/ai_training_traders/.venv/bin/python3` **PRESENT**
- **Python science env:** `$HOME/.local/share/uv/tools/mflux/bin/python` + `PYTHONPATH="$HOME/.cache/uv/wheels-v6/pypi/scipy/1.18.1-cp312-cp312-macosx_14_0_arm64"` → verified `numpy 2.5.4`, `scipy 1.18.1`, `PIL 13.0.0` **OK**.

---

## 3. Fastest 1-Command Rebuild Recipe for Wave 1 Live Renders

### Path A (Recommended): Full `out/tier_pyramid_v1/` (~0.52 GB HF restore + 4 CPU bakes)
This unblocks **both** [tier_pyramid_compare.loft](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier3_hair_and_scene/tier_pyramid_compare.loft) **and** the `vertical_9_head` tables referenced by `campaign_5h_hacky_stunning/round_4/{r4_h05_gen_elba, r4_h05_gen_woman, r4_h03_shinkai_v4, r4_n04_spiderverse_v4, r4_n05_arcane_v4}.loft` (only `r4_h05_gen_orc.loft` additionally requires the `2.87 GB` `campaign_12h_continuum_frontier` archive).

```bash
set -euo pipefail
PY="$HOME/.local/share/uv/tools/mflux/bin/python"
SCIPY_WHL="$HOME/.cache/uv/wheels-v6/pypi/scipy/1.18.1-cp312-cp312-macosx_14_0_arm64"
ENV="OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 PYTHONPATH=$SCIPY_WHL"

# 1) Restore vertical_9_head (0.52 GB, provides elba_gnm.npz + elba_warp.npz + round_4 meshes)
~/git/ai_training_traders/.venv/bin/python3 -c "from huggingface_hub import hf_hub_download; print(hf_hub_download('Nbardy/archive-loft-out-vertical_9_head', 'vertical_9_head-2026-12-29.tar.zst', repo_type='dataset', revision='d0008c3c8153619ee24d79dcd553d54f3c3fee82'))" \
  | xargs -I{} sh -c 'zstd -dc "{}" | tar -C "/Users/nicholasbardy/git/loft/out" -xf -'

# 2) Rebuild all tier_pyramid_v1 .bin tables in dependency order (Tier 3 hair MUST follow Tier 1 geom!)
env $ENV "$HOME/.local/bin/agent-build" --light --cpu-cores 1 -- "$PY" -B -u out/tier_pyramid_v1/tier1_geom/build_tier1_geom.py \
  && env $ENV "$HOME/.local/bin/agent-build" --light --cpu-cores 1 -- "$PY" -B -u out/tier_pyramid_v1/tier2_tables/distill_portrait_table.py \
  && env $ENV "$HOME/.local/bin/agent-build" --light --cpu-cores 1 -- "$PY" -B -u out/tier_pyramid_v1/tier3_optics/bake_cornea_caustic_lut.py \
  && env $ENV "$HOME/.local/bin/agent-build" --light --cpu-cores 1 -- "$PY" -B -u out/tier_pyramid_v1/tier3_hair_and_scene/build_tier3_hair.py
```

### Expected SHA-256 Receipts (from existing manifests)
- `FacetTier0.bin`: `45b057c154a06531630fa9f9b9cf3de74f8e8fb261b21d437c9622f583a0d3e0`
- `MeshTier0.bin`: `a8e3035a639a07f349c9860124d95846d6fd02142f673b5e36ea92c1170b8ff0`
- `FacetTier1.bin`: `838af7b0b92f09e455f6232c18086daedab2224cb51644f388794b94dd82c096`
- `MeshTier1.bin`: `0e32f29eaa3a64fc9e9b24681748ea5c32f898597bb221c3065053c34fe28051`
- `OgrenciGrid.bin`: `4c1284510c48c5f2a9c6275c06330373f176cc450dace3e827a829b58e162443`
- `OgrenciCreases.bin`: `c6aa657f6688d9df86ae48e64abba62133552a36efad17d634c92e2d75091fd4`
- `OgrenciSpots.bin`: `141e7441e0a78c532da09bb4c32830a5c297e30ddca00b482500194decfba028`
- `OgrenciTileBin.bin`: `4e1e9e798f63fd21b98b9f6cfdc6c40dd9b898a58b1a47f754dcebe33c8030c8`
- `CorneaCausticLUT.bin`: `249c44f8c333b01f801a97199abe66f0e69e69e2f85986377bb19e37db8bbf46`

### Path B (Zero-Download Partial Fallback, Available Immediately)
- Run `bake_cornea_caustic_lut.py` standalone immediately (needs zero archives) to regenerate `CorneaCausticLUT.bin`.
- Reuse the **111 valid `.bin` tables** in `/Users/nicholasbardy/git/skyrim_max/output/human-plan/experiments/skin/loft_out/aaa_hero_unified/tables/` (via symlink or path rewrite) for legacy GNM/Vera experiments — note `FaceAtlas_packed.bin` and `Groom_human_adaptive_{cps,meta}.bin` are not there, though `FaceAtlas_1024.bin`, `FaceAtlas_skin.bin`, and `Groom_{human,orc}_v2.bin` are.
