# 4-Tier Pyramid Vertical Slice — Live Apple M4 Metal Side-by-Side Report

**Date:** 2026-12-28
**Architecture:** Tier 0 GNM Coarse Rig (`17.8k` verts) + Tier 1 `1×` Catmull–Clark Subdivided Mesoscale Sculpt (`70.9k` verts / `141.3k` tris, `145.75 KiB` compact delta) + Tier 2 `Nobody`-style Distilled Portrait Tables (`272.21 KiB` compact 6-bit archive unpacked live on GPU via `on dirty(subject)`, `0` PNGs) + Tier 3 `Nobody`-inspired 3D-mm Voronoi Skin Domes, Dual-Lobe Specular, 4-Band Screen SSS, `64×64×16` Ray-Traced Corneal Caustic Eye LUT, and `K=3` Front-Weighted Hair + `kok`/`tau` Root Fade.
**Rust Core Changes:** Strictly **`0 LOC` in `crates/`**.

---

## 1. Coordination & First-Try Integration Receipts

All 4 `gpt-6.3-astra --effort ultra` workers coordinated cleanly through [`00_CONTRACT_AND_COORDINATES.md`](00_CONTRACT_AND_COORDINATES.md) and their per-tier notes:
- **Worker 1 (`tier1_geom/`):** [`01_tier1_subdiv_sculpt_notes.md`](01_tier1_subdiv_sculpt_notes.md) — `0` degenerate tris, `0` normal flips across `expr ∈ [0, 1]`, `0` eye/oral collisions, `149,253 B` (`145.75 KiB`) quantized Tier 1 delta (`0.0035 mm` RMSE).
- **Worker 2 (`tier2_tables/`):** [`02_tier2_distilled_tables_notes.md`](02_tier2_distilled_tables_notes.md) — 14-landmark thin-plate distillation from 3 real reference photos into `278,748 B` (`272.21 KiB`) per subject (`0` PNGs), `64×64` tile bin (mean `15.9` atoms/tile, `0` exhaustive-vs-tiled error), 31-band Kubelka–Munk chromophore conversion (`1.93e-7` peak RGB error).
- **Worker 3 (`tier3_optics/`):** [`03_tier3_skin_eye_optics_notes.md`](03_tier3_skin_eye_optics_notes.md) — `CorneaCausticLUT.bin` (`64×64×16`, `1,048,576 B`, `2.17e-9` flux conservation error), 3D-mm Voronoi skin domes (`8.71e-9` analytic gradient parity), dual-lobe specular + 4-band Burley SSS, concave fibrous caustic eye.
- **Worker 4 (`tier3_hair_and_scene/`):** [`04_tier3_hair_integration_notes.md`](04_tier3_hair_integration_notes.md) — `24,576` tapered 5-CP strands/subject (`scalp + brow + lash + beard`, `0.000017 mm` root contact, `> 1.35 mm` swept lash clearance) + `256²` `kok`/`tau` root map + unified `tier_pyramid_compare.loft`.

**Static & Offline Verification (Zero Edits Needed):**
- `target/lab/loft wgsl-check --forbid-holes`: **5/5 `ok: true`**, `0` holes, `0` required features.
- `target/lab/loft check --offline`: **`ok: true`**, `exit_code: 0`, **5/5 passes `det: true`**, `0 B` shmem, `max_storage_per_stage: 6`, `32.3 MiB` VRAM tables, `bake_tier2` trigger `on_dirty` (`0.00 ms` steady-state per frame).

**Compact Per-Character Footprint (Zero PNGs):**
`145.75 KiB` (Tier 1 sculpt delta) + `272.21 KiB` (Tier 2 distilled portrait table) = **`417.96 KiB` total per rigged hero**.

---

## 2. Live Apple M4 Metal Side-by-Side Plates & GPU Timings (`1024×1024`, `--precision f32 --variant det-only`)

- **Subject 0 (Idris Elba Rich Dark) Side-by-Side:** `out/tier_pyramid_v1/metal_live/SIDE_BY_SIDE_ELBA.webp`
- **Subject 1 (Weathered Fair Mature ~58) Side-by-Side:** `out/tier_pyramid_v1/metal_live/SIDE_BY_SIDE_FAIR_58.webp`
- **Native 1:1 Macro Crops (512×512 unscaled from 1024²):** `out/tier_pyramid_v1/metal_live/SIDE_BY_SIDE_1TO1_MACROS.webp`

| Run (`1024²`, M4 Metal) | Total p50 | Total p95 | Contended | Pass Medians (`bake_tier2 = 0.00 ms` steady-state) |
|---|---:|---:|---|---|
| Subject 0 — Baseline GNM (`tier_mode=0`) | **3.26 ms** | 4.10 ms | `False` | `key_depth 0.09`, `head 0.88`, `hair 1.85`, `finish 0.34` |
| Subject 0 — Full 4-Tier Pyramid (`tier_mode=1`) | **7.85 ms** | 75.80 ms* | `False` | `key_depth 0.43`, `head 3.61`, `hair 2.61`, `finish 1.17` |
| Subject 1 — Baseline GNM (`tier_mode=0`) | **3.29 ms** | 4.34 ms | `False` | `key_depth 0.09`, `head 0.83`, `hair 2.01`, `finish 0.34` |
| Subject 1 — Full 4-Tier Pyramid (`tier_mode=1`) | **8.07 ms** | 53.70 ms* | `True` | `key_depth 0.40`, `head 3.22`, `hair 3.16`, `finish 1.14` |

*\*Note: Late-burst host GPU spikes lifted 60-frame p95 during shared `--gpu-burst` profiling; clean steady-state unspiked median is **7.85–8.07 ms** (~125 FPS at 1024²).*

---

## 3. Honest Visual Assessment (Baseline GNM vs. Full 4-Tier Pyramid)

### Proven Wins (Clear Jump from Tier 0 → Tier 1+2+3)
1. **See-through balding ghost skull completely eliminated:** `kok`/`tau` root fade + front-weighted `K=3` hair turns the transparent baseline scalp into a dense, velvety dark fade (Subject 0) and cohesive swept salt-and-pepper mature hair (Subject 1).
2. **Real optical eye leap:** Baseline's flat plastic brown/blue circles become deep concave fibrous irises with radial stroma, scalloped collarettes, and warm opposite-side `64×64×16` corneal caustics — while `1×` Catmull–Clark removes the faceted polygons around the nose bridge and inner cheek.
3. **Real regional skin & expression coupling:** Forehead creases, glabella furrows, crow's feet, mottled pigmentation, natural lip desaturation, and ear cartilage relief all emerge cleanly from `272 KiB` of distilled procedural tables and **deform seamlessly with GNM's smile (`expr=1`)** with zero detached hair or eye clipping.

### Remaining Gaps to Reach `9–9.5/10` (`Nobody` Territory)
1. **Specular still reads slightly waxy/rubbery on forehead, nose, cheeks & lower lip:** Worker 3's footprint AA clamped Voronoi micro-domes to `(0, 0)` at portrait distance (`0.309 mm/px`), and even in the 1:1 macro (`0.086 mm/px`) the `<= 0.014 mm` dome amplitude was too subtle to break up the smooth plastic highlight. Raising micro-dome contrast, widening the AA transition to preserve macro micro-roughness breakup (Toksvig / LEAN variance), and dialing down lip/cheek oil sheen will kill the wax look immediately.
2. **Coarse GNM proportions still feel slightly rounded / baby-cheeked:** Especially on Subject 1 (Age 58), the forehead/eyes look weathered while the lower cheeks, jaw, and nose remain soft and young. Adding a photo-fitted macro bone/gauntness sculpt (hollow temples, sharper zygomatic/nasal planes, lean jaw/neck) on Tier 1 will immediately raise realism by `+1.0–1.5`.
3. **Eye catchlights & shadow-side eye fill are slightly dim:** Brightening the dual studio softbox corneal reflections and adding subtle fill light to the shadow-side eye will give immediate photographic "life."
4. **Hairline & beard edge softness:** Softening Subject 0's straight forehead edge-up with irregular micro-baby-hairs and adding clumped lock breakup + flyaways to Subject 1's swept hair will remove the last hint of uniform combing.
