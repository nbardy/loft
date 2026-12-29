# 32 — 5-Archetype GNM Bare-Clay Divergence & `<150 KiB` `i8` Delta Receipt

**Author:** Helium-H32 (5-Archetype GNM Bare-Clay Divergence & `<150 KiB` `i8` Delta Prototype Builder)  
**Expedition:** 8-Hour Human Heads Expedition (`wave1_helium`)  
**Status:** **14/14 GATES PASS** (CPU-only, pure NumPy + stdlib; `0 LOC` edited in `crates/`, `stdlib/`, `scenes/`).  
**Builder Script:** [build_5archetype_clay_meshes.py](file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/build_5archetype_clay_meshes.py)  
**Output Dir:** [clay_meshes/](file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/clay_meshes) · **Manifest:** [clay_manifest.json](file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/clay_meshes/clay_manifest.json)  
**Source Base:** [gnm_head.npz](file:///Users/nicholasbardy/git/loft/out/character-weights/gnm_head.npz) (`17,821` verts, `35,324` tris, SHA-256 `89bfb586614cf9ba...`)  
**Specs Implemented:** [02_five_archetype_recipes.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave2_abi/02_five_archetype_recipes.md) (ABI v2 `subject = 0..4`) · [16_archetype_lip_gender_expr_safety.md](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_heads_8h_ines_nobody_expedition/wave1_helium/16_archetype_lip_gender_expr_safety.md) (`SHPM` / `csm_eval_macro_anatomy`)

> **Workspace note:** Pre-existing WIP edits in `crates/loft-passes/src/{cache,lib}.rs` (documented in `wave2_abi/06_heads_wave1_gate_spec.md`) were untouched. This lane wrote only `build_5archetype_clay_meshes.py`, `clay_meshes/*`, and this receipt.

---

## 1. Per-Archetype Anthropometry, Topology & `<150 KiB` `i8` Archive Ledger

All metrics below are measured against the **decoded `i8` shipped meshes** (`gnm_head.npz` template + `.delta_i8.bin` round-trip).  
Baseline template: `go/zy_ext = 0.8901`, `go/zy_ant = 0.8912`, `go/zy_reg_low = 0.9088`, `brow_arch − sellion_z = -2.48 mm`.

| `id` | Archetype | `go/zy` (ext / ant / reg_low) | `brow_arch − sellion` Z (mm) | Ear Span (mm) | `has_tusks` | Raw `.bin` (KiB) | `zlib -9` (KiB) | `i8` RMS Err (mm) | `i8` Max Err (mm) | Flips (f64 / i8) | Degen | Seam Drift (mm) |
|---:|---|---:|---:|---:|:---:|---:|---:|---:|---:|:---:|---:|---:|
| `0` | `fair58` (58M) | `0.8636 / 0.8734 / 0.9049` | `-3.53` | `185.2` | `false` | **`52.27`** | **`30.24`** | `0.0174` | `0.0375` | `0 / 0` | `0` | `0.0000` |
| `1` | `dark46_elba` (46M) | `0.9015 / 0.9334 / 0.9706` | `-4.36` | `184.0` | `false` | **`52.27`** | **`29.27`** | `0.0350` | `0.1452` | `0 / 0` | `0` | `0.0000` |
| `2` | `silvan28_elf` (28F) | `0.8135 / 0.7858 / 0.8032` | `-7.16` | `180.8` *(+22 mm tip)* | `false` | **`52.27`** | **`28.14`** | `0.0480` | `0.4467`* | `0 / 0` | `0` | `0.0000` |
| `3` | `orc45` (45M) | `0.9977 / 1.0087 / 1.0565` | **`+8.89`** | `195.7` *(+5.5 mm tip)* | **`true`** | **`52.27`** | **`28.99`** | `0.0610` | `0.1313` | `0 / 0` | `0` | `0.0000` |
| `4` | **`elder74_female` (74F)** | **`0.7952 / 0.7237 / 0.7656`** | **`-5.50`** | `181.4` | `false` | **`52.27`** | **`27.65`** | `0.0473` | `0.1011` | `0 / 0` | `0` | `0.0000` |

*Notes:*
- `elder74_female` passes **`go/zy <= 0.82` on all three landmark definitions** (`0.7952` broad exterior, `0.7237` anterior ramus, `0.7656` zygomatic-region/lower-jaw) **and** `brow_arch − sellion_z = -5.50 mm <= -5.0 mm`, fixing `skyrim_max`'s Marta masculine-read bug (`0.883` jaw / `-2.4 mm` heavy brow) in bare geometry before shading.
- *Quantization repair note:* `silvan28_elf` max error `0.4467 mm` (vs `0.0480 mm` RMS) comes from stepping a couple of microscopic (`~0.4 mm`) oral-commissure corner vertices toward `0` inside `pack_delta_i8` to eliminate single-LSB rounding flips (`0/0` flips across all `176,620` tris).
- **`LFTD1` Binary Layout (`53,527 B` raw = `52.272 KiB`, `2.87×` below `150 KiB`; `0` PNGs):** 64-byte little-endian header (`<8sBBHI3f4fI16s`: magic `LFTD1\0\0\0`, format v1, `subject_id`, `flags` where bit0=`has_tusks`, `n_verts=17821`, `scale_xyz_f32[3]`, `go_over_zy_ext`, `go_over_zy_ant`, `brow_minus_sellion_z_mm`, `ear_span_mm`, `subject_abi_version=2`, `sha256_prefix16`) + dense `int8[17821, 3]` payload.

---

## 2. Pairwise Face-ROI Divergence Matrix (`H-G3` — All 10 Pairs `>= 3.5 mm`)

Measured on `hockey_mask` (`n = 4,592` face vertices, excluding neck/scalp/ears) using the **actual decoded `i8` meshes**:

| Pair | Raw RMS (mm) | **Kabsch Rigid RMS (mm)** | Similarity RMS (mm, scale removed) | Ext No-Ear Kabsch (mm) | Ear Raw (mm) | `H-G3 >= 3.5 mm` |
|---|---:|---:|---:|---:|---:|:---:|
| `fair58` vs `dark46_elba` | `5.05` | **`4.90`** | `4.87` | `6.31` | `5.71` | **PASS** |
| `fair58` vs `silvan28_elf` | `5.42` | **`5.24`** | `4.74` | `8.42` | `7.30` | **PASS** |
| `fair58` vs `orc45` | `7.26` | **`6.80`** | `6.76` | `9.26` | `4.51` | **PASS** |
| `fair58` vs `elder74_female` | `6.67` | **`6.28`** | `3.54` | `9.24` | `10.37` | **PASS** |
| `dark46_elba` vs `silvan28_elf` | `5.89` | **`5.60`** | `4.73` | `8.75` | `8.11` | **PASS** |
| `dark46_elba` vs `orc45` | `9.84` | **`9.41`** | `9.40` | `13.40` | `5.24` | **PASS** |
| `dark46_elba` vs `elder74_female` | `8.96` | **`8.34`** | `5.65` | `9.09` | `7.67` | **PASS** |
| `silvan28_elf` vs `orc45` | `11.04` | **`10.48`** | `10.24` | `16.49` | `10.13` | **PASS** |
| `silvan28_elf` vs `elder74_female` | `5.69` | **`4.82`** | `3.63` | `5.97` | `9.84` | **PASS** |
| `orc45` vs `elder74_female` | `11.25` | **`10.60`** | `8.08` | `16.59` | `9.42` | **PASS** |

- **Min raw face-ROI RMS:** **`5.048 mm`** (threshold `>= 3.5 mm`).
- **Min rigid Kabsch-aligned face-ROI RMS:** **`4.816 mm`** (threshold `>= 3.5 mm`; `+37.6%` margin!).
- **Min similarity-aligned (scale-removed) face-ROI RMS:** **`3.536 mm`** (even removing global head size!).

---

## 3. Archive SHA-256 Checksums & Gate Verdict (`14/14 PASS`)

| File | Bytes | SHA-256 (prefix 16) |
|---|---:|---|
| `fair58.delta_i8.bin` / `.zlib` | `53,527` / `30,967` | `7e2c91faa4f0786e` / `8b9b451eee7f6a5f` |
| `dark46_elba.delta_i8.bin` / `.zlib` | `53,527` / `29,975` | `3fc16e4c15afb54b` / `b707d1fd4b22678a` |
| `silvan28_elf.delta_i8.bin` / `.zlib` | `53,527` / `28,820` | `503e7e826165fb55` / `78b0c456ef946ffc` |
| `orc45.delta_i8.bin` / `.zlib` | `53,527` / `29,690` | `32a673bd646652e4` / `6f88c44bab6accb0` |
| `elder74_female.delta_i8.bin` / `.zlib` | `53,527` / `28,314` | `52375f129365631c` / `c86eb4620fdf2f22` |

**All 14 automated gates PASS:** `all_10_pairs_kabsch_ge_3p5mm`, `all_10_pairs_raw_ge_3p5mm`, `elder74_female_go_zy_{ext,ant,reg_low}_le_0p82`, `elder74_female_brow_sel_le_minus5mm`, `all_archives_{raw,zlib}_lt_150kib`, `zero_pngs`, `zero_flipped_tris_{f64,i8}`, `zero_degenerate_tris`, `zero_seam_disp`, `has_tusks_orc_only`.

> **Pending visual check (H-G3 part 3):** Next step in Wave 2 GPU lane is rendering the 3-view matte grey clay contact sheet (`0° / 35° / 75°`, 85 mm perspective) from `gnm_head.npz` + these `.delta_i8.bin` deltas for blind human/Opus ID confirmation.
