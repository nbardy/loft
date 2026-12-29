# Helium-H25 — Hero GNM Tables Zero-Copy Activation & Bake Plan

**Date:** 2026-12-29  
**Mode:** Read-only audit (zero code edits, zero symlinks created, zero bakes executed)  
**Verified Prebuilts & Host Inputs:**
- `target/lab/loft`: present (`17,385,904 B`)
- `out/character-weights/gnm_head.npz`: present (`53,838,789 B`)
- `out/aaa_hero_unified/tables/`: **empty** (`0` files; real local directory)
- Python env with `numpy` + `scipy` (verified): `$HOME/.local/share/uv/tools/mflux/bin/python` + `PYTHONPATH="$HOME/.cache/uv/wheels-v6/pypi/scipy/1.18.1-cp312-cp312-macosx_14_0_arm64"` (`numpy 2.5.4`, `scipy 1.18.1`)

---

## 1. Exact Intact Source Path in `~/git/skyrim_max/`

**Primary intact directory:**
```text
/Users/nicholasbardy/git/skyrim_max/output/human-plan/experiments/skin/loft_out/aaa_hero_unified/tables/
```

**Verified inventory (111 entries, `0` broken symlinks, `363.96 MiB` dereferenced):**
- **54 local files (`332.00 MiB`)** — includes `Style_*.bin` (11), `Lens_*.bin` (12), `Expr_x_*.bin` (4), `Pose_x_*.bin` (4), `Pose_human_neutral.bin`, **plus unused legacy blobs** `FaceAtlas_1024.bin` (`84.00 MiB`), `FaceAtlas_skin.bin` (`212.83 MiB`), `Groom_human_skin.bin` (`11.72 MiB`), `Groom_human_v2.bin` (`11.72 MiB`), `Groom_orc_v2.bin` (`11.72 MiB`).
- **57 working symlinks (`31.96 MiB`)** resolving cleanly to 4 sibling dirs inside `/Users/nicholasbardy/git/skyrim_max/output/human-plan/experiments/skin/loft_out/`:
  - `aaa_face_sprint/tables`
  - `gnm_frontier_12/exp06_loft_gpu/tables`
  - `gnm_wave2/lane01_hero_gpu_skin/tables`
  - `gnm_wave2/lane02_gpu_contact_stack/tables`

**Clarification on H02's "54 static tables (363.96 MiB)":**
- `atlas_manifest.json` lists **54 `static_tables`** (almost all symlinks into the 4 sibling dirs above).
- Together with the 11 `Style_*.bin`, 12 `Lens_*.bin`, and `OpaqueFaces.bin`, those **78 files total only `30.32 MiB` dereferenced** (vs. `363.96 MiB` if you include the `296.83 MiB` legacy atlases).

> **Important version diff found across all 8 `skyrim_max` experiments (`hero`, `hero_people`, `hero_teeth`, `skin`, `skin_brows`, `skin_codex`, `skin_folds`, `skin_hair`):**  
> Every `Lens_portrait_groomed.bin` in `skyrim_max` has `Lens[2].z = 0.0` (original skin mode). Running `scenes/vera_hero/bake_unified_tables.py` writes fresh local `Lens_*.bin` presets with `Lens[2].z = 2.0` (measured skin + expression folds) — **without** touching `skyrim_max`.

---

## 2. Complete Table-by-Table Audit for `scenes/vera_hero/gnm_hero_unified.loft`

All 20 `table(..., from: "../../out/aaa_hero_unified/tables/...")` declarations checked against `/Users/nicholasbardy/git/skyrim_max/output/human-plan/experiments/skin/loft_out/aaa_hero_unified/tables/`:

| # | Table Name | Filename | Expected (Bytes) | `skyrim_max` Status | Actual Bytes | Resolution / Notes |
|---:|---|---|---:|---|---:|---|
| 1 | `Rest` | `Rest_human.bin` | `855,408` | **OK (symlink)** | `855,408` | `.../gnm_wave2/lane01_hero_gpu_skin/tables/Rest_human.bin` |
| 2 | `ExprBasis` | `ExprBasis.bin` | `23,911,872` | **OK (symlink)** | `23,911,872` | `.../gnm_frontier_12/exp06_loft_gpu/tables/ExprBasis.bin` |
| 3 | `ExprWeights` | `Expr_human_smile.bin` | `1,536` | **OK (symlink)** | `1,536` | `.../gnm_frontier_12/exp06_loft_gpu/tables/Expr_human_smile.bin` |
| 4 | `RigidMeta` | `RigidMeta.bin` | `71,284` | **OK (symlink)** | `71,284` | `.../gnm_wave2/lane02_gpu_contact_stack/tables/RigidMeta.bin` |
| 5 | `PoseParams` | `Pose_human_smile_after.bin` | `384` | **OK (symlink)** | `384` | `.../gnm_wave2/lane02_gpu_contact_stack/tables/Pose_human_smile_after.bin` |
| 6 | `EyeMeta` | `EyeMeta.bin` | `285,136` | **OK (symlink)** | `285,136` | `.../gnm_wave2/lane02_gpu_contact_stack/tables/EyeMeta.bin` |
| 7 | `EyeLinks` | `EyeLinks.bin` | `285,136` | **OK (symlink)** | `285,136` | `.../gnm_wave2/lane02_gpu_contact_stack/tables/EyeLinks.bin` |
| 8 | `CorneaLUT` | `CorneaLUT.bin` | `256` | **OK (symlink)** | `256` | `.../gnm_wave2/lane02_gpu_contact_stack/tables/CorneaLUT.bin` |
| 9 | `DrapeMeta` | `DrapeMeta.bin` | `285,136` | **OK (symlink)** | `285,136` | `.../gnm_wave2/lane02_gpu_contact_stack/tables/DrapeMeta.bin` |
| 10 | `DrapeBasis` | `DrapeBasis.bin` | `<= 640,000` | **OK (symlink)** | `491,504` | `30,719` vec4 rows inside `capacity: 40000` upper bound |
| 11 | `OpaqueDraw` | `OpaqueDraw.bin` | `1,621,824` | **OK (symlink)** | `1,621,824` | `.../aaa_face_sprint/tables/OpaqueDraw.bin` |
| 12 | `CorneaDraw` | `CorneaDraw.bin` | `73,728` | **OK (symlink)** | `73,728` | `.../aaa_face_sprint/tables/CorneaDraw.bin` |
| 13 | `Ring` | `Ring.bin` | `847,776` | **OK (symlink)** | `847,776` | `.../gnm_frontier_12/exp06_loft_gpu/tables/Ring.bin` |
| 14 | `Stars` | `Stars.bin` | `71,288` | **OK (symlink)** | `71,288` | `.../gnm_frontier_12/exp06_loft_gpu/tables/Stars.bin` |
| 15 | `TissueZone` | `TissueZone_human.bin` | `855,408` | **OK (symlink)** | `855,408` | `.../gnm_wave2/lane01_hero_gpu_skin/tables/TissueZone_human.bin` |
| 16 | `FaceAtlas` | **`FaceAtlas_packed.bin`** | `44,650,560` | **MISSING** | — | **Bake** via `scenes/vera_hero/bake_unified_tables.py` (`LFAP v1`, `42.58 MiB`) |
| 17 | `GroomMeta` | **`Groom_human_adaptive_meta.bin`** | `1,536,000` | **MISSING** | — | **Bake** via `scenes/vera_hero/build_grooms_v2.py` (`1.46 MiB`) |
| 18 | `GroomCPs` | **`Groom_human_adaptive_cps.bin`** | `8,320,000` | **MISSING** | — | **Bake** via `scenes/vera_hero/build_grooms_v2.py` (`7.93 MiB`) |
| 19 | `Style` | `Style_human_fairM_studio.bin` | `192` | **OK (local)** | `192` | Rewritten locally by `bake_unified_tables.py` |
| 20 | `Lens` | `Lens_portrait_groomed.bin` | `48` | **OK (local)** | `48` | Rewritten locally by `bake_unified_tables.py` (`skin_mode=2.0`) |

**Totals for `gnm_hero_unified.loft`:**
- **17 present & valid:** `28.28 MiB` (`29,657,916 B`)
- **3 to bake:** `51.98 MiB` (`54,506,560 B`)
- **Full runtime table set:** **`80.27 MiB` (`84,164,476 B`)** (plus `9.40 MiB` if you also include `Groom_orc_adaptive_{meta,cps}.bin` emitted by `build_grooms_v2.py`).

### Extra Inputs Required by the Bake Scripts (All Verified Present in `skyrim_max`!)
| Script | Extra Table(s) Read | Present in `skyrim_max`? | Bytes |
|---|---|---|---:|
| `build_grooms_v2.py` | **`OpaqueFaces.bin`** *(TRAP: NOT linked by `bake_unified_tables.py`!)* | **YES** | `405,456` |
| `build_grooms_v2.py` | `Rest_orc_hero.bin`, `Expr_neutral.bin`, `Expr_human_blink.bin`, `Expr_orc_blink.bin`, `Expr_orc_snarl_blink.bin` | **YES** (all 5) | `861,552` total |
| `bake_unified_tables.py` | `out/character-weights/gnm_head.npz` | **YES** (local Loft repo) | `53,838,789` |
| `face_timeline.py` | `TissueZone_orc_hero.bin`, `Expr_orc_snarl.bin`, `Pose_orc_snarl_after.bin` | **YES** (all 3) | `857,328` total |

### Critical Safety Traps
1. **Never symlink the `tables/` directory itself.** `scenes/vera_hero/bake_unified_tables.py:1406` explicitly raises `ValueError("tables must be a local directory")`. Always keep `out/aaa_hero_unified/tables/` as a real directory populated with **per-file symlinks**.
2. **Safe atomic overwrite.** `bake_unified_tables.py` uses `write_local()` (temp file + `replace`) and `build_grooms_v2.py` calls `path.unlink()` on symlinks before writing — so neither script ever mutates `skyrim_max`.
3. **Must explicitly link `OpaqueFaces.bin`.** Without it, `build_grooms_v2.py:1235` fails with `FileNotFoundError`.

---

## 3. Exact 1-Command Zero-Copy Activation + Bake (Local Apple M4 Metal)

Creates per-file symlinks for all 78 manifest/bake/timeline tables (0 copies, `30.32 MiB` referenced, skips the `296.83 MiB` unused legacy atlases), bakes `FaceAtlas_packed.bin` + 11 `Style_*.bin` + 12 `Lens_*.bin` (`skin_mode=2.0`) + `Groom_{human,orc}_adaptive_{meta,cps}.bin`, and verifies exact byte sizes:

```bash
set -euo pipefail
REPO="/Users/nicholasbardy/git/loft"
SRC="/Users/nicholasbardy/git/skyrim_max/output/human-plan/experiments/skin/loft_out/aaa_hero_unified/tables"
DST="$REPO/out/aaa_hero_unified/tables"
PY="$HOME/.local/share/uv/tools/mflux/bin/python"
SCIPY_WHL="$HOME/.cache/uv/wheels-v6/pypi/scipy/1.18.1-cp312-cp312-macosx_14_0_arm64"

# 1) Zero-copy per-file symlinks (never symlink $DST itself; exclude legacy FaceAtlas_1024/FaceAtlas_skin/Groom_*)
test ! -L "$DST"
mkdir -p "$DST"
for f in "$SRC"/*.bin; do
  base="$(basename "$f")"
  case "$base" in
    FaceAtlas_1024.bin|FaceAtlas_skin.bin|Groom_human_skin.bin|Groom_human_v2.bin|Groom_orc_v2.bin) continue ;;
  esac
  ln -sfn "$(realpath "$f")" "$DST/$base"
done

# 2) Bake FaceAtlas_packed.bin (44,650,560 B) + local Style_*.bin (11) + local Lens_*.bin (12, skin_mode=2.0)
env OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 PYTHONPATH="$SCIPY_WHL" \
  "$HOME/.local/bin/agent-build" --light --cpu-cores 1 -- \
  "$PY" -B -u "$REPO/scenes/vera_hero/bake_unified_tables.py"

# 3) Bake Groom_{human,orc}_adaptive_{meta,cps}.bin (+ Groom_{human,orc}_v2.bin)
env OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 PYTHONPATH="$SCIPY_WHL" \
  "$HOME/.local/bin/agent-build" --light --cpu-cores 1 -- \
  "$PY" -B -u "$REPO/scenes/vera_hero/build_grooms_v2.py"

# 4) Verify all 3 newly baked required outputs + live render smoke on M4 Metal
test "$(stat -f%z "$DST/FaceAtlas_packed.bin")" -eq 44650560
test "$(stat -f%z "$DST/Groom_human_adaptive_meta.bin")" -eq 1536000
test "$(stat -f%z "$DST/Groom_human_adaptive_cps.bin")" -eq 8320000

"$HOME/.local/bin/agent-build" --gpu-burst -- \
  "$REPO/target/lab/loft" render "$REPO/scenes/vera_hero/gnm_hero_unified.loft" \
  --size 1024x1024 --out "$REPO/out/aaa_hero_unified/renders/vera_smoke_m4.png"
```

*(Note: `$(realpath "$f")` resolves `skyrim_max`'s internal chain of symlinks directly to the real inode — one hop instead of two, still 100% zero-copy and read-only.)*

---

## 4. Activation for `scenes/head_hero_v2/` & Vast.ai RTX Spurts

### A. `scenes/head_hero_v2/` (Local M4 Metal — Not Yet Created)
Per [02_unified_head_hero_v2_spec.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_neon/02_unified_head_hero_v2_spec.md), `scenes/head_hero_v2/` does not exist yet and must stay at `<= 5` user SSBOs/stage, `0` WGSL `override`s, `0 LOC` in `crates/`, and `det: true`.
- Once `out/aaa_hero_unified/tables/` is activated above, `scenes/head_hero_v2/` can consume the exact same files via relative paths (`../../out/aaa_hero_unified/tables/...`) or pack them into its self-describing 64-byte-header `HeadGeom` / `HeadTopo` / `SceneOpticalBuf` blobs **without duplicating static tables**.
- If a dedicated `scenes/head_hero_v2/tables/` directory is preferred later, populate it with per-file symlinks into `../../out/aaa_hero_unified/tables/` (keep `table()` names aligned with `face_timeline.py`'s `--table` override seam: `Rest`, `TissueZone`, `ExprWeights`, `PoseParams`, `GroomMeta`, `GroomCPs`, `Style`, `Lens`).

### B. Vast.ai RTX 4080S / 4090 Spurts (Dereference Symlinks!)
**Critical:** Symlinks into `/Users/nicholasbardy/git/skyrim_max/...` will **dangle on Linux**. Always dereference (`rsync -aL`) and ship **only the exact `80.27 MiB`–`90 MiB` runtime set** (never the `297 MiB` legacy atlases). Per [16_vast_rtx_vulkan_playbook.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave1_helium/16_vast_rtx_vulkan_playbook.md) and **RL-6** (fail-closed teardown):

```bash
# Exact 20-file runtime payload for gnm_hero_unified.loft (~80.27 MiB; add orc/timeline files as needed)
MANIFEST=/tmp/vera_vast_tables.txt
cat > "$MANIFEST" <<'EOF'
Rest_human.bin
ExprBasis.bin
Expr_human_smile.bin
RigidMeta.bin
Pose_human_smile_after.bin
EyeMeta.bin
EyeLinks.bin
CorneaLUT.bin
DrapeMeta.bin
DrapeBasis.bin
OpaqueDraw.bin
CorneaDraw.bin
Ring.bin
Stars.bin
TissueZone_human.bin
FaceAtlas_packed.bin
Groom_human_adaptive_meta.bin
Groom_human_adaptive_cps.bin
Style_human_fairM_studio.bin
Lens_portrait_groomed.bin
EOF

# Push dereferenced real files to Vast.ai ($SSH_HOST / $SSH_PORT inside fail-closed RL-6 script)
rsync -aL --files-from="$MANIFEST" -e "ssh -p $SSH_PORT" \
  /Users/nicholasbardy/git/loft/out/aaa_hero_unified/tables/ \
  "$SSH_HOST:/root/loft/out/aaa_hero_unified/tables/"

# Remote headless Vulkan render (must set nvidia_icd.json; no X11/Wayland)
export WGPU_BACKEND=vulkan WGPU_POWER_PREF=high
export VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/nvidia_icd.json
test -f "$VK_ICD_FILENAMES" || export VK_ICD_FILENAMES=/etc/vulkan/icd.d/nvidia_icd.json
./target/lab/loft render scenes/vera_hero/gnm_hero_unified.loft \
  --size 1024x1024 --out out/aaa_hero_unified/renders/vera_smoke_rtx.png
```

For `scenes/head_hero_v2/` on Vast.ai, swap `$MANIFEST` for its packed `scenes/head_hero_v2/tables/*.bin` (budget `< 500 KiB`/hero canonical archive) and reuse the exact same `rsync -aL` + headless Vulkan invocation inside the `trap 'vastai destroy instance "$ID"' EXIT` RL-6 wrapper.
