# Loft Core Renders & Canonical Hero Index

Single source of truth for Loft's flagship hero scenes, their exact git provenance, PBR texture packs, verified visual renders, and look-alike scenes that should **not** be confused with the real heroes.

> [!IMPORTANT]
> **Architectural invariant:** Every canonical hero scene below has **`0 LOC` changes in `crates/`**. All materials, PBR packs (`pbr_pack` + Heitz–Neyret untiling + Toksvig roughness), BSDF lobes (`openpbr`, `hair_marschner`, `woven_cloth`, `glint_ggx`), lighting, and post-processing live cleanly in `stdlib/` and `scenes/`.

---

## 1. Canonical Hero Roster (Use These)

| Hero | Canonical Scene Path | Branch / Commit | Texture & Material Stack | Opus 5.5 Review | Key Verified Renders |
|---|---|---|---|---|---|
| **Monolith Stone Golem** *(bare carved block-head, 6 live material presets)* | `scenes/monolith_golem/main.loft` | Merged into `hero/v102-integrate` *(commit `549c9492`, recovered from `1d1d8593:scenes/golem_aaa.loft` Round 1)* | **6 live `param material_preset` (`0..5`) looks:** `0` Dressed Dark Basalt (default — calm honed slate, −87% forehead albedo noise, crisp bevel wear, deep joint AO, amber eye spill), `1` Moss-Seamed Granite, `2` Carved Sandstone, `3` Verdigris Bronze, `4` Carved Forest Jade, `5` Fractured Obsidian & Ember. Uses `pbr_pack` micro-relief + `bandlimit_lod` with zero clay/plastic. | **PASS** *(all 12 SwiftShader renders verified 1:1 — 0 NaNs, 0 clipped whites, 0 silhouette drift)* | [3×2 Hero Material Matrix](file:///Users/nicholasbardy/.gemini/antigravity-cli/brain/64a56354-581d-4618-8b99-bf515f6b920d/scratch/hero_monolith_golem/monolith_material_matrix_hero.webp) · [3×2 Close-Up Matrix](file:///Users/nicholasbardy/.gemini/antigravity-cli/brain/64a56354-581d-4618-8b99-bf515f6b920d/scratch/hero_monolith_golem/monolith_material_matrix_closeup.webp) · [R1 Clay vs Dressed Basalt](file:///Users/nicholasbardy/.gemini/antigravity-cli/brain/64a56354-581d-4618-8b99-bf515f6b920d/scratch/hero_monolith_golem/monolith_before_after_cpu_preview.webp) · [Original R1 Ref](file:///Users/nicholasbardy/.gemini/antigravity-cli/brain/64a56354-581d-4618-8b99-bf515f6b920d/golem_aaa/step01_concept_r1.png) |
| **Leafy Golem Hero** *(true native Loft port of bespoke bog guardian)* | `scenes/leafy_golem_hero/main.loft` | Merged into `hero/v102-integrate` *(commit `dcdd07b1`)* | **3,162,891 tris** (all 3,158,667 bespoke source tris + **34,275 foliage charts** + **64 lily pads**). **Native 2×2 SSAA** (`1024² → 512²` HDR resolve in Loft) + **`bandlimit_lod`** (ray-cone crown convergence: −15% HF luma noise, +12.9% macro form contrast, pixel-identical close-up, `0.0` opt-out) + **`foliage_study` v2** + **`moss_study`** + **Real CC0 PBR:** `rock_pitted_mossy`, `rough_linen`, `leaves_forest_ground` + Storm Amber LUT. | **PASS** *(2×2 SSAA + zero glare + bandlimited calm crown verified 1:1 on `dcdd07b1`; Metal frame queued)* | [Bespoke vs Native Loft](file:///Users/nicholasbardy/.gemini/antigravity-cli/brain/64a56354-581d-4618-8b99-bf515f6b920d/scratch/hero_leafy_golem/leafy_vs_bespoke_cpu_preview.webp) · [Crown Bandlimit Before/After](file:///Users/nicholasbardy/.gemini/antigravity-cli/brain/64a56354-581d-4618-8b99-bf515f6b920d/scratch/aa_lod_research/leafy_crown_bandlimit_before_after.webp) · [5-Way AA Shootout 3× Crops](file:///Users/nicholasbardy/.gemini/antigravity-cli/brain/64a56354-581d-4618-8b99-bf515f6b920d/scratch/aa_lod_research/aa_shootout_crops_3x.webp) · [Skull/Lantern Macro](file:///Users/nicholasbardy/.gemini/antigravity-cli/brain/64a56354-581d-4618-8b99-bf515f6b920d/scratch/hero_leafy_golem/leafy_closeup_cpu_preview.webp) · [Bespoke C++ Ref](file:///Users/nicholasbardy/.gemini/antigravity-cli/brain/64a56354-581d-4618-8b99-bf515f6b920d/golem_share_hero/share_hero_1024.webp) |
| **Crowned Marsh Heron v2** | `scenes/heron_v2_loft/main.loft` | `hero/v102-integrate` · `78e640b2` | `hair_marschner` iridescent crest/contour plumage, `woven_cloth` indigo shot-silk + couched metallic gold embroidery, `glint_ggx` + `openpbr` F82 bronze/gold brooch & lantern, `moss_study` on ruins (fixed: dedicated dark reed-litter + mist-sheen `MarshFloor`). | **Close-up PASS** · Wide fix committed (`78e640b2`), Metal verify queued | [Close-Up](file:///Users/nicholasbardy/.gemini/antigravity-cli/brain/64a56354-581d-4618-8b99-bf515f6b920d/scratch/hero_heron_v2/heron_v2_closeup.webp) · [v1 vs v2 Before/After](file:///Users/nicholasbardy/.gemini/antigravity-cli/brain/64a56354-581d-4618-8b99-bf515f6b920d/scratch/hero_heron_v2/heron_before_after.webp) |
| **AAA North Shore Forest v6** *(realtime + 4K path-trace)* | `scenes/north_shore_v6/main.loft` & `main_4k.loft` | `hero/v102-integrate` · `78e640b2` | **Real CC0 PBR atlas bake (`cc0_pack.wgsl`):** Poly Haven `rock_pitted_mossy` (regraded to coastal shore granite) + `bark_brown_02` (hero cedar trunks) baked seamlessly into the shared atlas for both realtime and 4K cinema path-trace, paired with `moss_study`, backlit ferns, wet splash `coat_darkening`, and warm lantern. | **CC0 upgrade committed (`78e640b2`, `loft check` pass)** · Metal render queued | [v5 vs v6 (pre-CC0)](file:///Users/nicholasbardy/.gemini/antigravity-cli/brain/64a56354-581d-4618-8b99-bf515f6b920d/scratch/hero_forest_v6/forest_v5_vs_v6_before_after.webp) |

---

## 2. Core Material & Ecosystem Proof Plates (`v1.0.1`, Shipped on `origin/main`)

| Proof | Purpose | Verified Metal Plate |
|---|---|---|
| **Procedural vs. Imported CC0 AAA PBR** | Side-by-side proof of Poly Haven CC0 (`rock_pitted_mossy`, `bark_brown_02`, `leaves_forest_ground`, `rough_linen`) + AMD GPUOpen MaterialX (`stainless_steel_brushed`) via `pbr_pack` + Heitz–Neyret untiling + Toksvig roughness | [procedural_vs_imported_cc0.webp](file:///Users/nicholasbardy/.gemini/antigravity-cli/brain/64a56354-581d-4618-8b99-bf515f6b920d/scratch/cc0_aaa_showcase/procedural_vs_imported_cc0.webp) · [cc0_imported_matrix.webp](file:///Users/nicholasbardy/.gemini/antigravity-cli/brain/64a56354-581d-4618-8b99-bf515f6b920d/scratch/cc0_aaa_showcase/cc0_imported_matrix.webp) · [cc0_untiling_controls.webp](file:///Users/nicholasbardy/.gemini/antigravity-cli/brain/64a56354-581d-4618-8b99-bf515f6b920d/scratch/cc0_aaa_showcase/cc0_untiling_controls.webp) |
| **SOTA BSDF Lobes** | Chiang `hair_marschner`, `glint_ggx`, `woven_cloth`, extended `openpbr` (`coat_normal`, `coat_darkening`, F82, `bent_normal`) | [sota_lobes_proof.webp](file:///Users/nicholasbardy/.gemini/antigravity-cli/brain/64a56354-581d-4618-8b99-bf515f6b920d/scratch/meta_sota_lobes/sota_lobes_proof.webp) |
| **Naga Shader / Shadertoy / Unity ShaderGraph Import** | Zero-grind external shader import proof (`tools/import_shader.py`, `tools/import_shadergraph.py`) | [shader_import_proof.webp](file:///Users/nicholasbardy/.gemini/antigravity-cli/brain/64a56354-581d-4618-8b99-bf515f6b920d/scratch/import_shader/shader_import_proof.webp) |
| **Thin-Walled Bifacial Leaf Optics** | Opaque GGX vs. five-term thin-walled `LeafSurface` with backlit veins | [queue10_leaf_lantern_ab.webp](file:///Users/nicholasbardy/.gemini/antigravity-cli/brain/64a56354-581d-4618-8b99-bf515f6b920d/scratch/codex_queue10_leaf_meta_bundle/queue10_leaf_lantern_ab.webp) |
| **Full v1.0.1 Progress Showcase** | Multi-scale pure-math studies + importers overview | [progress_showcase.md](file:///Users/nicholasbardy/.gemini/antigravity-cli/brain/64a56354-581d-4618-8b99-bf515f6b920d/progress_showcase.md) · [loft_progress_showcase.webp](file:///Users/nicholasbardy/.gemini/antigravity-cli/brain/64a56354-581d-4618-8b99-bf515f6b920d/scratch/progress_gallery/loft_progress_showcase.webp) |

---

## 3. Pre-Fetched Local CC0 PBR Packs & Importers

All packed and ready for immediate `pbr_pack` table upload (zero network needed):
- **Directory:** `/Users/nicholasbardy/.gemini/antigravity-cli/brain/64a56354-581d-4618-8b99-bf515f6b920d/scratch/cc0_aaa_showcase/packs/`
  - `rock_pitted_mossy/` — Used in **Monolith Stone Golem**, **Leafy Golem Hero**, and **North Shore Forest v6**
  - `bark_brown_02/` — Used in **North Shore Forest v6**
  - `rough_linen/` — Used in **Leafy Golem Hero** (crimson tunic)
  - `leaves_forest_ground/` — Poly Haven CC0 forest leaf litter
  - `stainless_steel_brushed/` — AMD GPUOpen MaterialX steel
- **Importers in `tools/`:**
  - `tools/fetch_cc0_packs.py` — One-command Poly Haven & GPUOpen CC0 fetcher + `pbr_pack` baker
  - `tools/import_pbr_pack.py` — Local PNG/EXR → mipmapped + Toksvig + Heitz–Neyret `pbr_pack`
  - `tools/import_mtlx.py` — MaterialX `.mtlx` → Loft `.loft`/`.wgsl`
  - `tools/import_blend.py` — Headless Blender `.blend` → Loft
  - `tools/import_shader.py` & `tools/import_shadergraph.py` — GLSL/SPIR-V/Shadertoy & Unity `.shadergraph` → Loft
  - `tools/import_fal_patina.py` — `fal.ai` PATINA AI PBR generator → `pbr_pack`

---

## 4. Deprecated / Look-Alike Scenes (DO NOT FORK OR SHOWCASE)

> [!CAUTION]
> Several earlier experiments share similar names with our canonical heroes. Do **not** fork these for showcase work:

| Scene / Folder | Status | Why to Avoid | Use Instead |
|---|---|---|---|
| `scenes/golem_v1_loft/` | Legacy `v1.0.1` | Soft, puffy-cheeked claymation sculpt — **not** the iconic sharp block-head golem. | `scenes/monolith_golem/main.loft` |
| `scenes/golem_v2_loft/` | **Deleted** (`e5380f30`) | Forked claymation `golem_v1_loft` + mixed in `pixar_stylized_study` clay shader. | `scenes/monolith_golem/main.loft` |
| `scenes/marsh_golem_hero/` | Legacy `v1.0.1` | Early crude pure-SDF proxy of `golem_share_hero` with sparse banana-slab leaves. | `scenes/leafy_golem_hero/main.loft` |
| `scenes/marsh_golem_v2/` | **Deleted** (`e5380f30`) | Forked the crude SDF proxy and stuck giant bright lime-green cutout leaves on top. | `scenes/leafy_golem_hero/main.loft` |
| `scenes/hairy_golem.loft` & `hairy_golem_v2` | Legacy / **Deleted** (`e5380f30`) | Weak skinny stick-figure base silhouette on a smooth mound with cones. | Drop unless rebuilt from scratch |

---

## 5. Worktrees & Build Binaries

- **Primary Integration Worktree:** `/Users/nicholasbardy/git/_wt/loft-v102-integrate` (`hero/v102-integrate`, all canonical heroes merged, `0 LOC` in `crates/`)
  - Prebuilt `v1.0.1` binaries: `target/lab/loft` and `target/lab/loft-tools`
- **Original Bespoke Leafy Golem Source Meshes (3.16M tris):**
  - `/Users/nicholasbardy/.gemini/antigravity-cli/brain/64a56354-581d-4618-8b99-bf515f6b920d/golem_share_hero/workspace/.build/polish/marsh.mesh`
