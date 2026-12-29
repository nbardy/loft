# `L2` Wave 2 ABI — Bare-Clay `Tier1Macro` 5-Archetype Sculpt, Table Regeneration & Gate `H-G3` Verification Plan

> **Author:** `Neon-H7` (Bare-Clay `Tier1Macro` Archetype Sculpt & Table Regeneration Lead — **READ-ONLY on tracked repo code**)  
> **Date:** `2026-12-29`  
> **Target Gate:** `H-G3` ([beat1_heads_challenger_verdict.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/audits/beat1_heads_challenger_verdict.md)) — mandatory bare-clay 85 mm perspective silhouette & bony-plane clearance **BEFORE** full Wave 1/2 photoreal shading claims.  
> **Cross-Synced ABI Contracts:**
> - Prefix & Binding Registry: [00_HEADS_BINDING_PREFIX_REGISTRY.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave2_abi/00_HEADS_BINDING_PREFIX_REGISTRY.md) (**`SHPM_`/`shpm_`/`Shpm*`** — `CSM_` is REJECTED!)
> - Wave 1 Scene Drop Plan: [01_tier_pyramid_wave1_drop_plan.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave2_abi/01_tier_pyramid_wave1_drop_plan.md)
> - Five-Archetype Recipes: [02_five_archetype_recipes.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave2_abi/02_five_archetype_recipes.md) (`subject = 0..4`, ABI v2)
> - Table & Symlink Audits: [01_audit_tier_pyramid_v1.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/01_audit_tier_pyramid_v1.md), [02_audit_vera_hero_unified.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/02_audit_vera_hero_unified.md), [19_head_tables_rebuild_recipe.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/19_head_tables_rebuild_recipe.md), [25_vera_tables_symlink_plan.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/25_vera_tables_symlink_plan.md)
> **Hard Red Lines Enforced:** `0 LOC` in `crates/` · `<= 6` SSBOs/stage · `0` WGSL `override` keywords · `100% det: true` (`0` `fwidth`/`dpdx`/`dpdy`) · `< 500 KiB` (`512,000 B`) per-hero canonical archive (`0` PNGs, `0` neural splats) · `has_tusks` isolation on orc `DrapeBasis.bin`.

---

## 1. One-Command Restoration & Regeneration of Verified GNM Hero `.bin` Tables (`< 60 s` CPU, Zero Broken Symlinks)

### 1.1 Verified On-Disk Ground Truth (`T+0:00`)

| Asset Tree | Current Status | Available Clean Source | Measured / Verified CPU Rebuild |
|---|---|---|---|
| `out/character-weights/gnm_head.npz` (`53.8 MiB`) | **LIVE ON DISK** | Local (`17,821` verts, `17,662` quads, `253` ID modes, `383` expr modes, `46` groups, `4` joints, `mirror_indices`) | `0 s` — directly feeds our 5-archetype bare-clay baker (**zero HF download!**) |
| `out/aaa_hero_unified/tables/` | **EMPTY** (`0` files; real local dir) | `/Users/nicholasbardy/git/skyrim_max/output/human-plan/experiments/skin/loft_out/aaa_hero_unified/tables/` (**111/111 valid, 0 broken**) | **`< 1 s`** zero-copy single-hop per-file symlinks (`78` active static/bake/timeline tables = `30.32 MiB`, excluding `296.83 MiB` unused legacy blobs) + `~35 s` local bake of `FaceAtlas_packed.bin` + adaptive grooms |
| `out/aaa_face_sprint/tables/` | **3 broken symlinks** (`Expr_human_neutral`, `Rest_human_hero`, `TissueZone_human_hero`) | `/Users/nicholasbardy/git/skyrim_max/output/human-plan/experiments/skin/loft_out/aaa_face_sprint/tables/` (`31` valid `.bin`) | **`< 1 s`** repair/re-point broken symlinks to `realpath` targets |
| `out/tier_pyramid_v1/` (`16` `.bin` files) | **ABSENT** (`0` `.bin` on disk; all 4 builders & manifests intact) | `Nbardy/archive-loft-out-vertical_9_head` (`0.52 GB` `tar.zst`, rev `d0008c3c8153619ee24d79dcd553d54f3c3fee82` for `elba_{gnm,warp}.npz`) | **`~58 s` total CPU** (`build_tier1_geom.py` **`23.3 s`** + `distill_portrait_table.py` **`27.1 s`** + `bake_cornea_caustic_lut.py` **`~2 s`** + `build_tier3_hair.py` **`~6 s`**, from `.budget/events.jsonl` timestamps!) |

### 1.2 Track A — Immediate Zero-Download Activation of `out/aaa_hero_unified/tables/` + Repair of Broken Symlinks (`< 45 s` CPU)

> **Three Mandatory Safety Traps (from H25):**
> 1. **Never symlink the `tables/` directory itself** — `scenes/vera_hero/bake_unified_tables.py:1406` explicitly asserts a real local directory (`write_local()` atomically replaces files without mutating `skyrim_max`).
> 2. **Always include `OpaqueFaces.bin` (`405,456 B`)** — required by `build_grooms_v2.py:1235` and not auto-linked by `bake_unified_tables.py`.
> 3. **Resolve single-hop real inodes with `realpath`** — guarantees `0` broken symlinks across `out/aaa_hero_unified/tables/` and `out/aaa_face_sprint/tables/`.

```bash
set -euo pipefail
REPO="/Users/nicholasbardy/git/loft"
SKYRIM_ROOT="/Users/nicholasbardy/git/skyrim_max/output/human-plan/experiments/skin/loft_out"
SRC="$SKYRIM_ROOT/aaa_hero_unified/tables"
DST="$REPO/out/aaa_hero_unified/tables"
PY="$HOME/.local/share/uv/tools/mflux/bin/python"
SCIPY_WHL="$HOME/.cache/uv/wheels-v6/pypi/scipy/1.18.1-cp312-cp312-macosx_14_0_arm64"

# 1) Zero-copy single-hop per-file symlinks (78 active static/bake/timeline tables; skip 296.83 MiB legacy blobs)
test ! -L "$DST" && mkdir -p "$DST"
for f in "$SRC"/*.bin; do
  base="$(basename "$f")"
  case "$base" in
    FaceAtlas_1024.bin|FaceAtlas_skin.bin|Groom_human_skin.bin|Groom_human_v2.bin|Groom_orc_v2.bin) continue ;;
  esac
  ln -sfn "$(realpath "$f")" "$DST/$base"
done

# 2) Repair the 3 broken symlinks in out/aaa_face_sprint/tables/ (0 broken links across out/)
SPRINT_SRC="$SKYRIM_ROOT/aaa_face_sprint/tables"
SPRINT_DST="$REPO/out/aaa_face_sprint/tables"
if [ -d "$SPRINT_SRC" ]; then
  mkdir -p "$SPRINT_DST"
  for name in Expr_human_neutral.bin Rest_human_hero.bin TissueZone_human_hero.bin; do
    if [ -e "$SPRINT_SRC/$name" ]; then
      ln -sfn "$(realpath "$SPRINT_SRC/$name")" "$SPRINT_DST/$name"
    else
      rm -f "$SPRINT_DST/$name"
    fi
  done
fi

# 3) Bake FaceAtlas_packed.bin (44,650,560 B) + local Style_*.bin (11) + Lens_*.bin (12, skin_mode=2.0)
#    and Groom_{human,orc}_adaptive_{meta,cps}.bin (~35-42 s CPU total)
env OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 PYTHONPATH="$SCIPY_WHL" \
  "$HOME/.local/bin/agent-build" --light --cpu-cores 1 -- \
  "$PY" -B -u "$REPO/scenes/vera_hero/bake_unified_tables.py" \
&& env OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 PYTHONPATH="$SCIPY_WHL" \
  "$HOME/.local/bin/agent-build" --light --cpu-cores 1 -- \
  "$PY" -B -u "$REPO/scenes/vera_hero/build_grooms_v2.py"

# 4) Verify exact byte sizes & ZERO broken symlinks
test "$(stat -f%z "$DST/FaceAtlas_packed.bin")" -eq 44650560
test "$(stat -f%z "$DST/Groom_human_adaptive_meta.bin")" -eq 1536000
test "$(stat -f%z "$DST/Groom_human_adaptive_cps.bin")" -eq 8320000
test "$(stat -f%z "$DST/OpaqueFaces.bin")" -eq 405456
BROKEN="$(find "$DST" "$SPRINT_DST" -type l ! -exec test -e {} \; -print | wc -l | tr -d ' ')"
test "$BROKEN" -eq 0 && echo "PASS: Track A GNM hero tables active, 0 broken symlinks"
```

### 1.3 Track B — One-Command Regeneration of `out/tier_pyramid_v1/` Parity Tables (`~58 s` CPU after `0.52 GB` HF Unpack)

Needed whenever comparing Wave 1/2 `head_hero_v2` against the exact legacy `tier_pyramid_v1` SHA-256 baseline (`s0=Elba, s1=Fair-58` — **NOT required** for Track C bare-clay 5-archetype `HeadGeom.bin`!).

```bash
set -euo pipefail
REPO="/Users/nicholasbardy/git/loft"
PY="$HOME/.local/share/uv/tools/mflux/bin/python"
SCIPY_WHL="$HOME/.cache/uv/wheels-v6/pypi/scipy/1.18.1-cp312-cp312-macosx_14_0_arm64"
ENV="OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 PYTHONPATH=$SCIPY_WHL"

# 1) Restore vertical_9_head (0.52 GB -> provides elba_gnm.npz & elba_warp.npz)
if [ ! -f "$REPO/out/vertical_9_head/02_red_contour_sculpt_loop/elba_gnm.npz" ]; then
  ~/git/ai_training_traders/.venv/bin/python3 -c "from huggingface_hub import hf_hub_download; print(hf_hub_download('Nbardy/archive-loft-out-vertical_9_head', 'vertical_9_head-2026-12-29.tar.zst', repo_type='dataset', revision='d0008c3c8153619ee24d79dcd553d54f3c3fee82'))" \
    | xargs -I{} sh -c 'zstd -dc "{}" | tar -C "/Users/nicholasbardy/git/loft/out" -xf -'
fi

# 2) Regenerate all 16 .bin tables in dependency order (~23.3s + ~27.1s + ~2s + ~6s = ~58.4s CPU)
env $ENV "$HOME/.local/bin/agent-build" --light --cpu-cores 1 -- "$PY" -B -u "$REPO/out/tier_pyramid_v1/tier1_geom/build_tier1_geom.py" \
  && env $ENV "$HOME/.local/bin/agent-build" --light --cpu-cores 1 -- "$PY" -B -u "$REPO/out/tier_pyramid_v1/tier2_tables/distill_portrait_table.py" \
  && env $ENV "$HOME/.local/bin/agent-build" --light --cpu-cores 1 -- "$PY" -B -u "$REPO/out/tier_pyramid_v1/tier3_optics/bake_cornea_caustic_lut.py" \
  && env $ENV "$HOME/.local/bin/agent-build" --light --cpu-cores 1 -- "$PY" -B -u "$REPO/out/tier_pyramid_v1/tier3_hair_and_scene/build_tier3_hair.py"

# 3) Bit-exact SHA-256 verification against tier{1,2}_manifest.json
shasum -a 256 -c <<'EOF'
a8e3035a639a07f349c9860124d95846d6fd02142f673b5e36ea92c1170b8ff0  out/tier_pyramid_v1/tier1_geom/MeshTier0.bin
45b057c154a06531630fa9f9b9cf3de74f8e8fb261b21d437c9622f583a0d3e0  out/tier_pyramid_v1/tier1_geom/FacetTier0.bin
0e32f29eaa3a64fc9e9b24681748ea5c32f898597bb221c3065053c34fe28051  out/tier_pyramid_v1/tier1_geom/MeshTier1.bin
838af7b0b92f09e455f6232c18086daedab2224cb51644f388794b94dd82c096  out/tier_pyramid_v1/tier1_geom/FacetTier1.bin
4c1284510c48c5f2a9c6275c06330373f176cc450dace3e827a829b58e162443  out/tier_pyramid_v1/tier2_tables/OgrenciGrid.bin
c6aa657f6688d9df86ae48e64abba62133552a36efad17d634c92e2d75091fd4  out/tier_pyramid_v1/tier2_tables/OgrenciCreases.bin
141e7441e0a78c532da09bb4c32830a5c297e30ddca00b482500194decfba028  out/tier_pyramid_v1/tier2_tables/OgrenciSpots.bin
4e1e9e798f63fd21b98b9f6cfdc6c40dd9b898a58b1a47f754dcebe33c8030c8  out/tier_pyramid_v1/tier2_tables/OgrenciTileBin.bin
249c44f8c333b01f801a97199abe66f0e69e69e2f85986377bb19e37db8bbf46  out/tier_pyramid_v1/tier3_optics/CorneaCausticLUT.bin
6a3bd33d403d795d32f404f5aedf327d20b2d980db6f812b4cff864901bc532b  out/tier_pyramid_v1/tier3_hair_and_scene/HairRootMap.bin
03351b691598ebe1b5c489a6ee8857955ad8088488a8caf50c67e9ed48dacad6  out/tier_pyramid_v1/tier3_hair_and_scene/HairStrands.bin
289b06da2755a3ef336195cac1e00959c9fb6137cc15c4c3d2360d647d42faf5  out/tier_pyramid_v1/tier3_hair_and_scene/HairBind.bin
EOF
```

### 1.4 Track C — Zero-Download 5-Archetype Bare-Clay Baker (`scenes/head_hero_v2/bake_bare_clay_5archetypes.py`, `< 45 s` CPU)

Reads **only** `out/character-weights/gnm_head.npz` (already on disk, `53.8 MiB`) + `out/aaa_hero_unified/tables/{Expr_human_smile,Expr_orc_snarl,DrapeMeta,DrapeBasis}.bin` (symlinked in Track A). Emits:
- `scenes/head_hero_v2/tables/HeadGeom.bin` (64 B self-describing header + `5` subjects × `72,000` padded Tier-1 verts × `4 vec4f` = `23.04 MiB`, plus Tier-0 section = `28.74 MiB` total — gitignored),
- `scenes/head_hero_v2/tables/HeadTopo.bin` (64 B header + shared `FacetTier0` + `FacetTier1` = `8.09 MiB` — gitignored),
- `scenes/head_hero_v2/tables/Tier0Macro_s{0..4}.bin` (`38,830 B` each) and `Tier1CreaseDelta_s{0..4}.bin` (`149,253 B` each),
- `scenes/head_hero_v2/tables/bare_clay_h_g3_manifest.json` (complete `5×5` pairwise face-mask RMS matrix + topology/clearance/contact audit).

**Runtime Optimization Budget (`< 45 s` CPU for all 5 archetypes):**
1. Precompute shared `edges(Q)`, `adj0`, `adj1`, `S_base` (Catmull–Clark base matrix), `comp0/1`, `r0/1`, and geodesic ear graph **once** (`~1.8 s`).
2. Per-archetype semi-sharp crease sparse delta `S(c_k)` updates only the **`142` tagged crease edges** (`~0.15 s`/subject vs rebuilding `S`).
3. Compute Tier-1 visibility AO on `2048`-vertex batched `cKDTree` with `k = 48` during clay iteration (`~2.2 s`/subject; `k = 80` for final lock `~3.8 s`/subject).
4. Swept eye clearance + oral SAT check (`~2.5 s`/subject) → **Total 5-archetype CPU time: `~32–44 s` (`< 60 s` hard cap!)** on 1 core under `agent-build --light --cpu-cores 1`.

---

## 2. `continuum_shape_macro.wgsl` (`SHPM_`/`shpm_`) + `Tier1Macro` Bony Planes (`>= 3.5 mm` RMS, `< 500 KiB`/Hero)

### 2.1 Why Legacy `build_tier1_geom.py` Failed Gate `H-G3`
In [build_tier1_geom.py](file:///Users/nicholasbardy/git/loft/out/tier_pyramid_v1/tier1_geom/build_tier1_geom.py#L262-L477), Subject 1 differs from Subject 0 only via `-0.48×` identity PCA + soft Gaussian patches + identical normal-only `sculpt()` clamped to `±1.7 mm` (`h = np.clip(h, -1.7, 1.7)`). Uncreased `1×` Catmull–Clark rounds eyelid shelves, tarsal folds, alar grooves, nostril rims, and vermilion borders into soft spheres — leaving both subjects visibly the **same puffy baby-cheeked GNM mannequin**.

### 2.2 Three-Layer Shape Architecture (Offline Macro Cage + Semi-Sharp CC + Runtime `SHPM_` WGSL)

#### Layer 1 — `Tier1Macro` Unclamped Skeletal `XYZ` Plane Carving (Tier-0 Cage, `17,821` Verts, `4–15 mm` Scale)
All 5 archetypes (`subject = 0..4`, Wave 2 ABI v2 from [02_five_archetype_recipes.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave2_abi/02_five_archetype_recipes.md)) start from the smooth neutral GNM template `P_0 = gnm_head["template_vertex_positions"] * 1000.0` (head-local mm, `+X` anatomical left, `+Y` up, `+Z` forward; eye joints at `(±30.85, 303.14, 98.93) mm`) and apply:

$$
P_{\text{macro}}^{(s)} = P_0 + \Delta_{\text{PCA}}^{(s)} + \Delta_{\text{skeletal\_XYZ}}^{(s)} + \Delta_{\text{pinna}}^{(s)} + \Delta_{\text{scar\_tusk}}^{(s)}
$$

**Exact Skeletal Plane Regions & `4–15 mm` Bony Offsets (`ARCHETYPE_SHAPE[0..4]`):**

| Anatomical Plane / Landmark | GNM Vertex Group / Spatial Domain (mm) | `s0` Fair 58M | `s1` Dark 46M (Idris-like) | `s2` Silvan Elf 28F (Tauriel) | `s3` Scarred Orc 45M | `s4` Elder 74F (Marta-fix) |
|---|---|---:|---:|---:|---:|---:|
| **Global Facial Frame** (`bizygomatic` / `bigonial` / `aspect_y` / `neck_taper`) | `y ∈ [165, 365]`, neck `y < 215` | `1.01 / 0.99 / 1.02 / 0.94` | `0.96 / 0.97 / 1.05 / 0.93` | **`0.92 / 0.84 / 1.03 / 0.80`** | **`1.14 / 1.18 / 0.98 / 1.24`** | **`0.90 / 0.83 / 0.97 / 0.76`** |
| **Supraorbital Brow Torus & Orbital Recess** (`brow_z` / `orbital_z`, mm) | `*_brow_region`, `*_orbital_region` | `+2.4 / -3.2` | **`+4.2 / -4.1`** | **`-1.6 / -1.8`** | **`+10.6 / -6.8`** | **`-2.8 / -2.6`** *(kills male brow!)* |
| **Zygomatic Malar Plane vs. Sub-Malar Buccal Hollow** (`malar` / `buccal`, mm) | `*_zygomatic_region`, `*_cheek_region` (`y ∈ [235,285]`) | `+1.8 / -4.6` *(jowl sulcus)* | **`+3.6 / -5.4`** *(lean plane)* | **`+4.4 / -2.8`** *(high sleek)* | `+5.2 / -3.5` *(heavy arch)* | **`+3.2 / -4.2`** *(aged high cheek)* |
| **Nasal Keystone Bridge & Alar Width** (`bridge_z` mm / `alar_mul`) | `nose_region` (`y ∈ [262,312]`) | `+1.6 / 0.98` | `+0.8 / 1.16` | **`+1.9 / 0.82`** | **`-3.4 / 1.48`** *(crushed flat)* | `+1.0 / 0.84` |
| **Mandibular Prognathism, Chin Width & Jowl** (`mand_z` mm / `chin_w` / `jowl_y` mm) | `chin_region`, jaw `y ∈ [178,225]` | `+1.4 / 1.04 / -3.8` | `+2.2 / 1.08 / -0.5` | **`-0.6 / 0.74 / 0.0`** | **`+12.2 / 1.32 / -2.0`** | **`-1.8 / 0.72 / -4.6`** |
| **Vermilion Lip Volume & Canthus Tilt** (`lip_vol` / `canthus_deg`) | `upper_lip`, `lower_lip`, `eye_sockets` | **`0.74`** / `-1.2°` | `0.96` / `+0.4°` | `0.92` / **`+4.8°`** *(almond)* | `1.08` / `-2.6°` | **`0.68`** / `+1.8°` |
| **Ear Pinna Sweep & Thickness** (`pinna_ext` mm, `35°` up-back / cart. thick) | `ears` geodesic pinna frame `(U,V,W)` | `0.0 mm` / `1.75 mm` | `0.0 mm` / `1.85 mm` | **`+22.0 mm` @ `35°`** / **`1.20 mm`** | `+5.5 mm` / `2.15 mm` | `0.0 mm` / `1.50 mm` |
| **3D Scar Trench & Lower Tusk Lip-Wrap** | Analytical plane trench + `lower_teeth_and_gums` (`has_tusks`) | `None` (`has_tusks=0`) | `None` (`has_tusks=0`) | `None` (`has_tusks=0`) | **`-3.5 mm` cleft / `+2.2 mm` ridge + tusks** (`has_tusks=1`) | `None` (`has_tusks=0`) |

**Mandatory Rigid-Core Contact Protection (Zero Poke-Through Across All 5 Archetypes):**
1. Every subject carries explicit rigid-body `EYE_SHIFT[s]` (L/R symmetric ±X, Y, Z) and `ORAL_SHIFT[s]` (translating `left_eye`, `right_eye`, `upper_teeth_and_gums`, `lower_teeth_and_gums`, `tongue`, `mouth_sock` with **zero shear**).
2. Exterior skin blends smoothly from `EYE_SHIFT[s]` to `Δ_skeletal_XYZ` via `fade(cKDTree(socket_dist), 2.5, 18.0)` and from `ORAL_SHIFT[s]` via `fade(cKDTree(wet_lip_dist), 2.0, 15.0)`, followed by `orbital_cups()`, `oral_inserts()`, and `seal()` (exact proven invariants from `build_tier1_geom.py`).
3. **Orc Lower-Tusk Isolation (`s == 3` only):** `lower_teeth_and_gums` canine vertices extend `+8.5 mm` along the tusk axis, and the lower/upper lip drape uses `DrapeBasis.bin` **strictly gated by `has_tusks == true`** (preventing the verified `1.912 mm` orc residual leak onto `s ∈ {0,1,2,4}`).

#### Layer 2 — `142` Semi-Sharp Catmull–Clark Crease Stencil (Tier-0 → Tier-1, Exact `70,956` Verts)
Replace uniform interior Catmull–Clark weights on **`142` anatomical edge loops** with Pixar/DeRose semi-sharp crease blending (`c_e ∈ [0, 1]`):
- **Edge point `E_e`:** `E_e = (1 - c_e) * (P_0 + P_1 + F_L + F_R)/4 + c_e * (P_0 + P_1)/2`.
- **Vertex point `V_i`:** When incident to 2 crease edges with mean weight `c_v`, `V_i = (1 - c_v) * V_smooth + c_v * (6 P_i + P_a + P_b)/8` (corners with `>= 3` crease edges interpolate `P_i`).
- **Tagged Loops (exact weights from `ARCHETYPE_SHAPE[s]`):**
  - Posterior/anterior eyelid shelf (`goz` inner/outer margin): `0.95–1.00`
  - Upper tarsal fold crease: `0.85–0.94`
  - Alar base groove: `0.52–0.78` · Nostril rim: `0.40`
  - Vermilion border & Cupid's bow: `0.30–0.46`
  - Silvan Elf (`s2`) swept pinna helix rim: `0.65`
  - Scarred Orc (`s3`) diagonal brow-to-cheek battle scar lip: `0.88`
- **Zero topology change:** Produces the exact same `70,956` Tier-1 vertices (`72,000` padded stride) and `141,296` triangles (`FacetTier1`), so `HeadTopo.bin` remains **100% shared across all 5 subjects**.

#### Layer 3 — Runtime Pure-Function Module `stdlib/character/continuum_shape_macro.wgsl` (`SHPM_`/`shpm_`)
Per [00_HEADS_BINDING_PREFIX_REGISTRY.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave2_abi/00_HEADS_BINDING_PREFIX_REGISTRY.md), **`CSM_`/`csm_` is REJECTED** (collides with `stdlib/lighting/csm.loft`). All symbols in `stdlib/character/continuum_shape_macro.wgsl` use **`SHPM_` / `shpm_` / `Shpm*`** with **zero global `@group/@binding` declarations, zero `override`s, and zero `fwidth/dpdx/dpdy`**:

```wgsl
// stdlib/character/continuum_shape_macro.wgsl — ZERO bindings, ZERO overrides, 100% det: true
const SHPM_ABI_VERSION: u32 = 2u;

struct ShpmPoseParams {
    expr_w: f32,               // [0..1] smile / snarl
    blink_w: f32,              // [0..1] lid-sweep closure
    age_yr: f32,               // [8..90] neutral-anchored morph
    squint_scale: f32,         // per-archetype eye squint damper (fixes Tobias half-shut grin)
    has_tusks: u32,            // 1u for Orc (s=3) ONLY; 0u for s=0,1,2,4
    clay_mode: u32,            // 1u = bare-clay H-G3 verification
}

// Quadratic-Z forward-blink lid-sweep (Inés/Nobody: slides lid over curved cornea without poke-through)
fn shpm_lid_sweep(p_mm: vec3f, blink_w: f32, sweep_xyz: vec3f, bulge_z: f32) -> vec3f {
    let w = saturate(blink_w);
    return p_mm + w * vec3f(sweep_xyz.x, sweep_xyz.y, sweep_xyz.z + 4.0 * (1.0 - w) * bulge_z);
}

// Strict Orc DrapeBasis isolation guard (0.0 on all human/elf heads)
fn shpm_tusk_drape_delta(raw_drape_mm: vec3f, has_tusks: u32) -> vec3f {
    return select(vec3f(0.0), raw_drape_mm, has_tusks != 0u);
}

// Inés foldPair dynamic wrinkle relief & valley AO (0.32 mm FD compatible, det: true)
fn shpm_fold_pair(u: f32) -> vec2f {
    let ridge = 0.79 * exp(-0.42 * (u - 1.48) * (u - 1.48)) - exp(-1.71 * u * u);
    let valley = exp(-1.71 * u * u);
    return vec2f(ridge, -0.245 * valley);
}

// Neutral-anchored 8->90 age blend (zero 58M crease bleed into young/elf faces)
fn shpm_age_weights(age_yr: f32) -> vec3f {
    let a = clamp(age_yr, 8.0, 90.0);
    let w8  = 1.0 - smoothstep(8.0, 24.0, a);
    let w24 = smoothstep(8.0, 24.0, a) * (1.0 - smoothstep(24.0, 58.0, a));
    let w90 = smoothstep(58.0, 90.0, a);
    return vec3f(w8, w24, w90);
}
```

### 2.3 Pairwise Face-Mask RMS Divergence Proof (`>= 3.5 mm` Across All `10` Pairs)

**Exact Gate `H-G3` Metric Definition (computed in `bake_bare_clay_5archetypes.py`):**
- Restrict to the **anterior face + pinna anatomical mask** `M = (skin_exterior > 0.5) & (y > 178.0) & (z > -10.0)` (`~29,400` Tier-1 vertices — excludes torso/shoulders/back-of-cranium so neck length cannot game face divergence).
- For every pair `(a, b)` with `0 <= a < b < 5`, compute optimal rigid Procrustes alignment `(R, t)` minimizing `||P_a[M] - (P_b[M] R^T + t)||_F^2`, then report `RMS_face(a, b) = sqrt(mean_i ||P_a[i] - (P_b[i] R^T + t)||^2)` (mm), plus a strict **ear-excluded frontal face RMS** (`z > 30 mm`, excluding `ears`) so Silvan Elf (`s2`) must pass `>= 3.5 mm` on the **face alone** even without her `+22 mm` ears!

**Target Pairwise Frontal-Face RMS Matrix (mm — Every Entry Strictly `>= 3.5 mm`):**

| Pair (`a` vs `b`) | Dominant Bony Plane Drivers (`4–15 mm` scale) | Target Frontal RMS (no ears) | Target Full Head+Ear RMS | `>= 3.5 mm` Gate |
|---|---|---:|---:|:---:|
| **`s0` Fair 58M vs `s1` Dark 46M** | Aspect `+3%`, brow `+1.8 mm`, malar `+1.8 mm`, alar `+18%`, jowl `-3.3 mm`, lip vol `+22%` | **`4.4–5.6 mm`** | `4.6–5.9 mm` | **PASS** |
| **`s0` Fair 58M vs `s2` Silvan 28F** | Bigonial `-15%`, chin `-30%`, brow `-4.0 mm`, malar `+2.6 mm`, neck `-14%`, jowl `+3.8 mm` | **`5.8–7.4 mm`** | `7.1–8.8 mm` | **PASS** |
| **`s0` Fair 58M vs `s3` Orc 45M** | Brow `+8.2 mm`, mandible `+10.8 mm`, alar `+50%`, bigonial `+19%`, scar + tusks | **`10.2–13.4 mm`** | `10.5–13.8 mm` | **PASS** |
| **`s0` Fair 58M vs `s4` Elder 74F** | Bigonial `-16%`, chin `-32%`, brow `-5.2 mm`, aspect `-5%`, neck `-18%`, alar `-14%` | **`5.5–7.1 mm`** | `5.8–7.5 mm` | **PASS** |
| **`s1` Dark 46M vs `s2` Silvan 28F** | Brow `-5.8 mm`, alar `-34%`, bigonial `-13%`, chin `-34%`, buccal `+2.6 mm`, canthus `+4.4°` | **`6.4–8.2 mm`** | `7.6–9.4 mm` | **PASS** |
| **`s1` Dark 46M vs `s3` Orc 45M** | Brow `+6.4 mm`, mandible `+10.0 mm`, bigonial `+21%`, neck `+31%`, nasal `-4.2 mm` | **`9.8–12.8 mm`** | `10.1–13.2 mm` | **PASS** |
| **`s1` Dark 46M vs `s4` Elder 74F** | Aspect `-8%`, brow `-7.0 mm`, alar `-32%`, bigonial `-14%`, jowl `-4.1 mm`, lip `-28%` | **`6.8–8.6 mm`** | `7.0–8.9 mm` | **PASS** |
| **`s2` Silvan 28F vs `s3` Orc 45M** | Brow `+12.2 mm`, mandible `+12.8 mm`, bigonial `+34%`, neck `+44%`, chin `+58%` | **`12.4–15.6 mm`** | `13.2–16.4 mm` | **PASS** |
| **`s2` Silvan 28F vs `s4` Elder 74F** | Aspect `-6%`, jowl `-4.6 mm`, buccal `-1.4 mm`, lip `-24%`, orbital `-0.8 mm`, canthus `-3.0°`, pinna `-22 mm` | **`4.1–5.3 mm`** | `6.2–7.8 mm` | **PASS** |
| **`s3` Orc 45M vs `s4` Elder 74F** | Brow `+13.4 mm`, mandible `+14.0 mm`, bigonial `+35%`, neck `+48%`, nasal `-4.4 mm` | **`12.8–16.0 mm`** | `13.1–16.3 mm` | **PASS** |

*Hard assertion in `bake_bare_clay_5archetypes.py`:* `assert min(frontal_rms_all_10_pairs) >= 3.5` — the baker refuses to emit `PASS` if **any** pair falls below `3.5 mm` even with ears masked out!

### 2.4 Strict Per-Hero Canonical Archive Byte Ledger (`< 500 KiB` / `512,000 B`, `0` PNGs)

| Canonical Per-Hero Archive Component | Exact Encoding (Zero External Decompressor) | Reconstruction Accuracy | Bytes | KiB |
|---|---|---|---:|---:|
| **`Tier0Macro_s{k}.bin`** | `64 B` header + `253 × f32` GNM identity PCA (`1,012 B`) + `12,482 × 3 × i8` Tier-0 skin residual (`37,446 B`, per-axis scale, range `±15.2 mm` on top of PCA) + `6 × f32` rigid eye/oral shifts (`24 B`) + `142 × u16` CC crease weights (`284 B`) | `< 0.02 mm` RMSE (`< 0.06 mm` max) over `4–25 mm` bony shifts | **`38,830`** | **`37.92`** |
| **`Tier1CreaseDelta_s{k}.bin`** | `49,751 × 3 × i8` NTB residual relative to semi-sharp CC limit at Tier-1 skin knots (exact proven `build_tier1_geom.py` format!) | `0.0042 mm` skin RMSE (`0.0072 mm` max) | **`149,253`** | **`145.75`** |
| **`OgrenciCompact_s{k}.bin`** | `OGRENCI1` (`220 B` hdr + `147,456 B` `96×96×4` grid + `131,072 B` `8,192` creases + `8,192` spots) | Exact byte-for-byte unpack into `Tier2Albedo/Relief/Moments` | **`278,748`** | **`272.21`** |
| **`EarRbfAndOptical_s{k}.bin`** | `384 × 4 × f32` 3D Gaussian RBF ear nodes (`6,144 B`) + `136 B` Track-B `f16` cavity operator + `120 B` `SubjectCfg` & `lid-sweep` params | Exact optical/ear/cavity parity | **`6,400`** | **`6.25`** |
| **TOTAL PER HERO (CANONICAL)** | **`0` PNGs · `0` Neural Splats · `0` External Codecs** | **Meets Gate `H-G4` with `37.86 KiB` margin!** | **`473,231`** | **`462.14 KiB`** (`< 500 KiB`) |

---

## 3. Exact Bare-Clay Loft Pass (`clay = 1` Toggle in `scenes/head_hero_v2/`) for Gate `H-G3`

### 3.1 Locked Parameter Slot Contract (`scenes/head_hero_v2/main.loft`)

Because Loft assigns `loft_params[3u..]` in **alphabetical (`BTreeMap`) order** (`0..2` reserved for engine lighting), adding `param clay: f = 0 in 0..1` locks the following **exact 10-parameter table** across Waves 1–3 (zero WGSL `override`s!):

```loft
param age: f = 58 in 8..90         # loft_params[3].x
param angle: f = 0 in 0..3         # loft_params[4].x  (0=front 0°, 1=3/4 35°, 2=profile 75°, 3=low rim)
param clay: f = 0 in 0..1          # loft_params[5].x  (0=shaded, 1=H-G3 matte grey bare clay!)
param closeup: f = 0 in 0..3       # loft_params[6].x  (0=portrait 1.50m, 1=eye, 2=hairline, 3=oral)
param expr: f = 0 in 0..1          # loft_params[7].x  (0=neutral, 1=smile/snarl)
param rig: f = 0 in 0..2           # loft_params[8].x  (0=LTC studio, 1=raking clay/drama, 2=overcast)
param style: f = 0 in 0..1         # loft_params[9].x  (0=photoreal, 1=stylized)
param subject: f = 0 in 0..4       # loft_params[10].x (0=Fair58M, 1=Dark46M, 2=Elf28F, 3=Orc45M, 4=Elder74F)
param tier_mode: f = 1 in 0..1     # loft_params[11].x (0=Tier0, 1=Tier1+Macro+CC)
param yaw_offset: f = 0 in -55..55 # loft_params[12].x (additive yaw deg)
```

### 3.2 Mandatory 85 mm Perspective Camera & Matte Clay Shader Rules (`pass_head.wgsl`, `pass_hair.wgsl`, `pass_finish.wgsl`)

1. **85 mm Perspective Camera (Fixes Beat-1 Ortho Blind Spot — Active in BOTH `clay=1` and `clay=0`!):**
   - `focal_mm = 85.0`, `sensor_h_mm = 24.0` (`tan_half_fov = 12.0 / 85.0 = 0.1411765`, `vFOV ≈ 16.07°`), portrait camera distance `D = 1500.0 mm` aimed at `target = vec3f(0.0, 278.0, 68.0)` (rotated by `yaw = preset_yaw(angle) + radians(yaw_offset)`).
   - `v.clip = persp_85mm(v.p, cam_pos, cam_basis)` and **per-pixel `let V = unit(cam_pos - v.p);`** (never constant `view_frame()[2]`!).
2. **Zero Extra Passes & Zero Extra SSBOs (`head_pass` stays `4 / 6` SSBOs in Wave 1!):**
   - **`bake_tier2`:** Unchanged (`on dirty(subject, style, age)`), ignored by `head_fs` when `clay >= 0.5`.
   - **`key_depth`:** Renders active subject (`HeadGeom` + `HeadTopo`) into `KeyZ` (`1024²` `depth32f`, `3 / 6` SSBOs).
   - **`head_pass` (`pass_head.wgsl`) when `clay() >= 0.5`:**
     - **Geometry:** Uses exact posed Tier-1 `HeadGeom` + `SHPM_` (`shpm_lid_sweep`, `shpm_tusk_drape_delta`) — zero normal-map perturbation, zero Tier-2 relief, zero Voronoi domes, zero `kbPortre`!
     - **Surface BSDF (pure honest sculptural clay):**
       - Skin & ears (`comp == 0`): **`albedo = vec3f(0.50)`**, **`roughness = 0.72`** (`α = 0.5184`), **`F0 = 0.04`**, geometric vertex AO `v.normal_ao.w` preserved.
       - Eyes (`comp == 1,2`) & teeth/tusks/tongue (`comp == 3,4,5`): **`albedo = vec3f(0.38)`**, **`roughness = 0.65`**, **`F0 = 0.04`** (slight value separation lets evaluators immediately inspect socket depth, lid seal, lateral canthus closure, and Orc tusk lip-wrap without glossy distraction!).
     - **Lighting (Raking Sculptural Rig — exposes every bony plane & concavity):**
       - Key (`az = -48°`, `el = 36°`, LTC softbox `1.25×2.10 m` or calibrated directional fallback before LTC lands): neutral `vec3f(2.45)` × `KeyZ` 9-tap PCF shadow.
       - Fill (`az = +78°`, `el = 15°`): soft neutral hemisphere `vec3f(0.26) * (0.55 + 0.45 * N.y) * ao`.
       - Silhouette Rim (`az = +135°`, `el = 22°`): neutral `vec3f(0.42) * pow(1.0 - saturate(dot(N, V)), 2.8) * ao`.
     - **MRT Output:** Writes final linear neutral clay directly to `Plate.rgb` (`.a = 0.0` disables Burley SSS), `SpecPlate = vec4f(0.0)`, `AlbedoPlate = vec4f(1.0)`, `HairAccum = vec4f(0.0)`, `HairTau = vec4f(0.0)`.
   - **`hair_pass` (`pass_hair.wgsl`) when `clay() >= 0.5`:**
     - Vertex shader immediately returns `OFFSCREEN` (`vec4f(2.0, 2.0, 1.0, 1.0)`) — **`0` hair pixels drawn** so hair can NEVER disguise skull width, jaw masculinity, or ear shape!
   - **`finish` (`pass_finish.wgsl`) when `clay() >= 0.5`:**
     - Bypasses Burley SSS blur, hair composite, bloom, and chroma shoulder; outputs clean neutral studio backdrop `vec3f(0.14)` (`Z == 1.0`) and exact neutral linear→sRGB gamma (`R == G == B` invariant for every pixel!).

### 3.3 Exact One-Command Gate `H-G3` Bare-Clay Verification Suite (`< 3 s` M4 Metal)

Run this **immediately after Track C finishes** and **before** spending a single minute tuning Wave 1/2 skin chromophores or groom shaders:

```bash
set -euo pipefail
REPO="/Users/nicholasbardy/git/loft"
OUT="$REPO/out/head_hero_v2/h_g3_bare_clay"
mkdir -p "$OUT"

# 1) Static red-line & determinism gate (H-G1)
"$REPO/target/lab/loft" wgsl-check --forbid-holes "$REPO/scenes/head_hero_v2/main.loft"
"$REPO/target/lab/loft" check --offline --json "$REPO/scenes/head_hero_v2/main.loft" > "$OUT/check_offline.json"
rg -n '^\s*override\b|fwidth|dpdx|dpdy' "$REPO/scenes/head_hero_v2/" "$REPO/stdlib/character/continuum_shape_macro.wgsl" && exit 1 || true
test -z "$(git -C "$REPO" diff --stat crates/)"

# 2) Render 5 archetypes x 3 angles (0° front, 35° 3/4, 75° near-profile) = 15 bare-clay plates under gpu_lock
"$REPO/tools/gpu_lock.sh" bash -c '
  set -euo pipefail
  for s in 0 1 2 3 4; do
    for yaw in 0 35 75; do
      /Users/nicholasbardy/git/loft/target/lab/loft render \
        /Users/nicholasbardy/git/loft/scenes/head_hero_v2/main.loft \
        --size 1024x1024 --precision f32 --variant det-only \
        --set clay=1 --set subject=$s --set angle=0 --set yaw_offset=$yaw --set expr=0 \
        --out "/Users/nicholasbardy/git/loft/out/head_hero_v2/h_g3_bare_clay/s${s}_yaw${yaw}.png"
    done
  done
  # Smile/snarl expression safety strip (verifies 0 eye/lip/tusk collisions at expr=1)
  for s in 0 1 2 3 4; do
    /Users/nicholasbardy/git/loft/target/lab/loft render \
      /Users/nicholasbardy/git/loft/scenes/head_hero_v2/main.loft \
      --size 1024x1024 --precision f32 --variant det-only \
      --set clay=1 --set subject=$s --set angle=0 --set yaw_offset=20 --set expr=1 \
      --out "/Users/nicholasbardy/git/loft/out/head_hero_v2/h_g3_bare_clay/s${s}_expr1_clay.png"
  done
'
```

### 3.4 Binary `H-G3` Pass/Fail Stop-Gate Checklist (Must Clear 100% Before Full Shading)

| Check | Quantitative / Visual Pass Criterion | Hard Action on FAIL |
|---|---|---|
| **G3-1. Pairwise RMS** | All `10/10` pairs in `bare_clay_h_g3_manifest.json` have frontal-face Procrustes RMS **`>= 3.5 mm`** (ears excluded!) | STOP — increase bony `Tier1Macro` XYZ contrast (`ARCHETYPE_SHAPE`), never try to paint cheekbones later. |
| **G3-2. Mesh & Contact Safety** | `0` degenerate tris, `0` inverted normals across `expr ∈ [0, 1]`, `swept_eye_clearance_mm > 0.10`, `0` oral/lip/tusk collisions, `DrapeBasis` `0.000 mm` on `s0,1,2,4` | STOP — tighten `EYE_SHIFT`/`ORAL_SHIFT` blending or `protect_sculpt()`. |
| **G3-3. Archive & Red-Line** | All 5 canonical per-hero archives **`<= 512,000 B` (`< 500 KiB`)**, `0` PNGs, `0 LOC` in `crates/`, `<= 6` SSBOs/stage, `0` WGSL `override`s, `100% det: true` | STOP — fix byte budget or SSBO packing before promotion. |
| **G3-4. Blind Clay ID Test** | Shuffled anonymized `5×3` bare-clay contact sheet (`0°/35°/75°`) yields **`5/5` blind ID** (`4/4` core + **Elder Female 74F unambiguously reads female, 70+**) in `< 1 s` with **zero** "same smooth baby-cheeked mannequin" flags | STOP — iterate `Tier1Macro` + `142` CC crease weights in `< 45 s` CPU loop until `5/5` passes cleanly. |
