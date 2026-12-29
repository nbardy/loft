# Checkpoint Reflection & Honest Visual Review — Human Heads (`main` = `e2d965e3`)

- **Date:** 2026-12-29
- **Commits on `main`:**
  - `b255e589` — Baseline (`heads-8h` Phase 1 promoted: locked `8.5/10` eyes, but 0-strand groom regression, waxy Dark Male, tan-brown Orc, coarse skin)
  - `33c2ad14` — `heads-skin-shape-85` Cycles 1–3 (`26` head files, `0 LOC` in `crates/`)
  - `e2d965e3` — `heads-pixel-polish-88` Cycle 4 (`5` head files, `0 LOC` in `crates/`)
- **Verification & Runtime Telemetry (`c4_pixel_polish_88`, RTX 4080S Vulkan):**
  - `60/60` `1024×1024` `f32` `repeat_render` PASS (`60/60` bit-exact SHA-256 repeatability)
  - `6.23–8.82 ms` p50 frame time across frontal/3/4/rim portraits WITH live 3D hair & coils (`s0_front: 7.88 ms`, `s1_front: 6.98 ms`, `s2_front: 8.39 ms`, `s3_front: 8.24 ms`, `s4_front: 6.23 ms`)
  - `14/14` stdlib WGSL `wgsl-check --forbid-holes OK`, `0` WGSL `override`s, `<= 6` SSBOs/stage, `<= 5,132 B` groom-only shmem, `82.4 KiB`/hero (`<< 500 KiB`), `0` PNGs, `0` bespoke per-character meshes, `0 LOC` in `crates/`
  - Vast.ai verified `$0.0000/hr` idle (`0` active instances; `$0.058` for full 60-shot spurt)
- **Visual Plates:**
  - `out/expedition_8h_heads/plates/progression_before_vs_c4_88.png`
  - `out/expedition_8h_heads/plates/c4_pixel_polish_88_5x4_grid.png`
  - `out/expedition_8h_heads/plates/c4_pixel_polish_88_1to1_macros.png`

---

## 1. Honest Pixel Scorecard (`9 = Nobody/Inés references`, `10 = photoreal`)

| Dimension | Before (`b255e589`) | Now (`e2d965e3`) | Honest Critique |
|---|---:|---:|---|
| **Eyes** | `8.5/10` | **`8.8/10`** | Genuinely strong! All 5 locked eye breakthroughs preserved + live 3D lashes & brows (`s0`, `s1`, `s2`, `s3`, `s4`). Never regress. |
| **Shape (`Clay` & Portrait)** | `6.8/10` | **`8.2/10`** | Big leap! 7 mesoscale `2–12 mm` plane families, horizontal `zyg_ledge` cheek slash gone, smooth Elder chin, orbital-guarded Orc scar bevel, Silvan ear rim fixed. Still slightly soft/generic on `s2` Silvan & `s0` skull/jaw character vs Nobody/Idris. |
| **Skin** | `6.0/10` | **`7.8/10`** (`8.2` Dark/Orc, `7.5` Fair/Silvan) | Dark Male (`s1`) waxy latex glare 100% eliminated; mottled olive-moss Orc hide + zero chin boxes; feathered rose-hemoglobin lips; better studio chiaroscuro. **Still lacking:** crisp visible 1:1 epidermal micro-specular pore/cell breakup like Nobody (at 1:1 macro `s0`/`s2` still read slightly soft/airbrushed/pink-mottled rather than tactile micro-faceted skin). |
| **Hair & Groom** | `0.0/10` (broken) | **`5.5/10`** | 3D strands/coils are 100% restored and fast, **BUT the hair still looks weird/uncanny** across almost every archetype! |
| **System / Reusability** | `9.2/10` | **`9.5/10`** | Fully parametric GNM + Continuum (`82.4 KiB`/hero, `0 LOC` in `crates/`), fast, deterministic. |

---

## 2. What Worked Really Well (Keep & Never Regress)
1. **Locked 5 Eye Breakthroughs (`EYE_BREAKTHROUGH_LOCKIN.md`):** `18–25°` key softbox elevation, nested `55%` core `weye_softbox`, decoupled opposite bounce `hh2_eye_fill`, eyelid-transmitted iris floor + warm socket AO, `SceneOpticalBuf[3]` fitted 3D lids.
2. **Dark Male (`s1`) Anti-Wax Specular Architecture (`micro_breakup.wgsl` + `pass_head.wgsl`):** `f0 <= 1.02`, rim inside Inés rational clip, monotonic grazing `sm_ines_sidelight_sh`, spatial roughness variance between micro-plateaus & pore valleys.
3. **Orc (`s3`) Olive-Moss Pigment + Orbital-Guarded Scar + Radial Tusk SDF:** Killed brown drift, eyelid scar bleed, and the 2 rectangular chin boxes.
4. **Pixel-Driven Visual Inspection Loop:** Catching real visual bugs directly on `5×4` + `1:1` macro RTX plates (like the `3.5 mm` `zyg_ledge` cheek slash and opaque tan lips) drove huge immediate jumps — blind code-only audits missed them!
5. **Vast.ai RTX Spurt Runner (`spurt_rtx_runner.py`):** 6-machine create+SSH failover + auto `5×4`/`1:1` contact sheets + verified `$0.00/hr` teardown delivers `60/60` `1024²` renders in ~15 min for `$0.058`.

---

## 3. Why Hair Still Looks Weird (~5.5/10) — Exact Structural Diagnosis
1. **Zero 3D Volumetric Self-Shadowing on Path A (`dual_groom_v2.wgsl:981`):** `if !r.coils || detail { return; }` skips `DG_HairVol` deposition for ALL Path A subjects (`s0`, `s2`, `s3`, `s4`)! Result: flat, unshadowed, translucent hair (most glaringly `s2` Silvan's glowing orange-tan paper-bib curtain behind her neck!).
2. **Microscopic `2 mm` Clumping (`DG_RECIPES.clump.x = 1.75–3.0 mm`):** Real hair needs **3-scale hierarchical lock clumping (`18–30 mm` macro locks → `6–10 mm` meso clumps → flyaways)** with dark shadow cavities between locks. Without macro-locks, `s0` looks like slicked combed stripes, `s1` looks like uniform fuzzy steel-wool instead of Inés's chunky sculpted coil twists, `s2` fans into a flat uniform bib, and `s3` beard looks like a broom.
3. **Skull-Glued `2.6–5 mm` Geometry:** Scalp strands hug the skull ellipsoid (`shell = 1.03`), reading as tight swim-caps instead of `12–22 mm` of soft curved root-lift and layered temple/crown volume (`s0`, `s2`, `s4`).
4. **Abrupt Beard Transitions:** `s1` Dark Male cheek beard reads as a cut-out solid black Velcro mask; `s3` Orc chin beard hangs off the jaw like a disconnected white-grey grass skirt.

---

## 4. Independent Codex Astra 6.3 Ultra Review (Pending / Appended Below)
*(Next: attach `c4_pixel_polish_88_5x4_grid.png`, `c4_pixel_polish_88_1to1_macros.png`, and `progression_before_vs_c4_88.png` directly to `codex exec -m gpt-6.3-astra` in read-only mode for a brutal, independent visual + code critique of what's still lacking across Hair, Skin, Shape, Lighting, and Architecture!)*
