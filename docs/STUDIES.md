# Loft Look-Dev Studies, Shader Balls & Pairwise Reflection Guide

A **Study** in Loft is a standardized, reproducible multi-bounce HDR look-dev scene + capture script designed so humans and AI agents can:
1. Evaluate any material or character honestly across scales, lighting rigs, and real reference photographs,
2. **Branch, iterate, and reflect** without layout/lighting confounders,
3. Archive matched A vs. B renders + frozen `.loft`/`.wgsl` sources + `pair/*` git tags for pairwise aesthetic voting.

---

## 1. The Standard Study Layout (Always Use the Same Rig!)

Never judge a material from one flat 2D square or a single-bounce diffuse preview. A complete Loft Material Study renders **all five views** in the **same calibrated multi-bounce HDR studio lighting** (`Film Studio` softboxes + `Grazing Rake`):

| Panel | Physical Spec | What It Proves |
| --- | --- | --- |
| **1. Multi-Scale Strip** | `12 mm · 96 mm · 480 mm · 1,800 mm · 10 m` (or `6 m` for bark/cloth) | Micro sharpness up close AND organized non-repeating macro at vista scale (no mottling, no repeating knots/tiles). |
| **2. Multi-Seed & Live Edit** | `Seed 1 · Seed 2 · Seed 3` + live parameter edit | Each seed generates a distinct physical history (not a shifted copy of one tile); sliders update all scales coherently. |
| **3. Anchored Zoom Strip** | `1,800 mm → 480 mm → 96 mm → 24 mm → 6 mm` locked to ONE feature | Macro seams/folds stay locked while micro threads, scratches, or crystals resolve continuously with zero pop or brightness drift. |
| **4. 3D Industry Shader Ball / Specimens** | Shader ball (or sphere + beveled block + draped cloth / trunk cylinder) under **Film Studio** + **Grazing Rake** | Grazing Fresnel, anisotropic sheen, silhouette/normal continuity across 3D curvature and `0/2π` seams, zero 2D XY stretching. |
| **5. PBR AOV Breakdown + Photo Compare** | `Albedo · World Normal · Roughness · Beauty` + side-by-side **real reference photograph** | Proves specular highlights and gloss are physically computed (not painted into albedo) and grounded in real optics. |

---

## 2. Category-Indexed Textures & Examples to Fork / Wrap

Before writing a new material from scratch, **check this category table and wrap or fork our proven high-res evaluator** into Continuum (`stdlib/materials/continuum.{loft,wgsl}`):

| Category | Proven `.wgsl` to Wrap / Fork | Working Study / Hero Scene | Deep Reference Doc / Skill |
| --- | --- | --- | --- |
| **Volcanic Glass / Obsidian** | [continuum_obsidian.wgsl](../stdlib/materials/continuum_obsidian.wgsl) | [scenes/continuum_obsidian_sheet/main.loft](../scenes/continuum_obsidian_sheet/main.loft) + [scenes/monolith_golem/main.loft](../scenes/monolith_golem/main.loft) | [design_docs/continuum_materials.md](../design_docs/continuum_materials.md) |
| **Granite & Stone** | [granite_study.wgsl](../stdlib/textures/granite_study.wgsl) (proven `96 mm` craft!) + [continuum_granite.wgsl](../stdlib/materials/continuum_granite.wgsl) | [scenes/continuum_granite_bark_sheet/granite.loft](../scenes/continuum_granite_bark_sheet/granite.loft) | [docs/TEXTURE_CRAFT_GUIDE.md](TEXTURE_CRAFT_GUIDE.md) |
| **Bark & Timber** | [bark_wood_study.wgsl](../stdlib/textures/bark_wood_study.wgsl) (`old_growth_cedar_bark_face`, proven!) + [continuum_bark.wgsl](../stdlib/materials/continuum_bark.wgsl) | [scenes/continuum_granite_bark_sheet/bark.loft](../scenes/continuum_granite_bark_sheet/bark.loft) | [docs/research/BARK_WOOD_CRAFT_STUDY.md](research/BARK_WOOD_CRAFT_STUDY.md) |
| **Fabrics (Silk, Linen, Denim, Velvet, Wool)** | [cloth_steel_study.wgsl](../stdlib/textures/cloth_steel_study.wgsl) (yarn geometry) + [woven_cloth.wgsl](../stdlib/materials/woven_cloth.wgsl) (LTC sheen) + [openpbr.wgsl](../stdlib/materials/openpbr.wgsl) | [Continuum fabrics](../scenes/continuum_fabrics/README.md) | [docs/SOTA_BSDF_MODULES.md](SOTA_BSDF_MODULES.md) |
| **Foliage, Moss & Lichen** | [foliage_study.wgsl](../stdlib/textures/foliage_study.wgsl) (`leaf_chart_tissue`) + [moss_study.wgsl](../stdlib/textures/moss_study.wgsl) + [foliage.wgsl](../stdlib/materials/foliage.wgsl) | [scenes/leafy_golem_hero/main.loft](../scenes/leafy_golem_hero/main.loft) | [docs/BANDLIMIT_AND_AA.md](BANDLIMIT_AND_AA.md) |
| **Hair & Fur** | [hair_marschner.wgsl](../stdlib/materials/hair_marschner.wgsl) + [fur_draw.wgsl](../stdlib/physics/fur_draw.wgsl) | [stdlib/physics/hair.loft](../stdlib/physics/hair.loft) | [docs/SOTA_BSDF_MODULES.md](SOTA_BSDF_MODULES.md) |
| **Imported CC0 PBR Packs** | [pbr_pack.wgsl](../stdlib/materials/pbr_pack.wgsl) + [tile_untile.wgsl](../stdlib/noise/tile_untile.wgsl) | `tools/fetch_cc0_packs.py` | [docs/CC0_AAA_PACKS.md](CC0_AAA_PACKS.md) |

---

## 3. Working Reference Templates in This Repo

Start by copying and adapting one of these proven templates rather than inventing a new ad-hoc harness:

1. **Multi-Bounce HDR Studio & Shader-Specimen Template:**
   - [scenes/continuum_obsidian_sheet/main.loft](../scenes/continuum_obsidian_sheet/main.loft), [studio.wgsl](../scenes/continuum_obsidian_sheet/studio.wgsl), [capture.py](../scenes/continuum_obsidian_sheet/capture.py)
   - *Note:* `studio.wgsl` grades the fast studio slabs/balls while `capture.py` calls [scenes/monolith_golem/transport.wgsl](../scenes/monolith_golem/transport.wgsl) for full 32-SPP multi-bounce hero portraits.
2. **3D Character / Hero Object Iteration Template ("Sets of Golems"):**
   - [scenes/monolith_golem/main.loft](../scenes/monolith_golem/main.loft), [transport.wgsl](../scenes/monolith_golem/transport.wgsl), [studio_lights.wgsl](../scenes/monolith_golem/studio_lights.wgsl)
   - Full 16–32 SPP multi-bounce HDR raytracer with 66 per-part deterministic seeds & rock-local frames (`RayBlocks[hit.id]`), Hero + `2.5×` face/shoulder close-up layout.
3. **Continuum Core Math Gate Template:**
   - [scenes/continuum_moment_verify/main.loft](../scenes/continuum_moment_verify/main.loft), [run_verify.py](../scenes/continuum_moment_verify/run_verify.py)
   - Proves exact linear-moment variance folding (`C = Q − μμᵀ`), 3-way triplanar normal continuity, and clean-frame skipping before look-dev.
4. **Directional Cylinder / Seam-Closure Template:**
   - [scenes/continuum_granite_bark_sheet/bark.loft](../scenes/continuum_granite_bark_sheet/bark.loft), [capture.py](../scenes/continuum_granite_bark_sheet/capture.py)
   - Shows periodic `0/2π` cylindrical trunk wrapping with front-face seam verification (`< 0.001` error).

---

## 4. WGSL Include, Binding & `loft-tools serve` Contract (Avoid Wasted Turns!)

Every fresh agent hits these four exact traps unless documented up front:

1. **WGSL Include Dependencies (`E701`):**
   - Including `stdlib/materials/openpbr.wgsl` **always requires** `stdlib/materials/dfg_lut.wgsl` (even if you only call lightweight GGX lobe helpers!).
   - Including `stdlib/materials/continuum.wgsl` expects the consumer template to define `fn continuum_load(i: u32) -> ContinuumRow` reading its bound `ContinuumBank` table.
   - Including `stdlib/materials/continuum_obsidian.wgsl` expects `continuum.wgsl` included first.
2. **Exact WGSL Resource Binding Names (`E520`):**
   - Every WGSL `var` for a target or table (`FabricHdr`, `ContinuumBank`, `ContinuumStatus`, etc.) MUST match the **exact CamelCase resource name** declared in the Loft schedule's `reads [...]` / `writes [...]` list.
3. **`loft-tools serve /render` `live` Parameters PERSIST Across Requests!**
   - Omitting a key from `"live": {...}` does **NOT** reset it to its default — the server keeps the previous request's value!
   - Always pass `"audit_hdr": 0` (and every switched control like `variant`, `seed`, `aov_mode`) explicitly on EVERY `/render` request so an earlier HDR audit pass doesn't turn subsequent beauty frames into audit masks.
4. **Swapchain sRGB Transfer on Numeric Readbacks:**
   - `Swapchain` PNG/WebP output applies linear→sRGB transfer (e.g., linear `1/255` reads back as sRGB byte `13`).
   - For exact numeric AOV / moment probes encoded through the swapchain, apply the inverse sRGB transfer before reading linear values (or read linear float targets directly via `loft-tools` buffer export).

---

## 5. Branching, Reflecting & Pairwise Voting Loop

When iterating on a material or character:
1. **Isolate in a Cambium worktree:** `git cambium add -b hero/<topic> -name <name> -ephemeral ~/git/_wt/<name>`.
2. **Inspect real reference photos first** (Unsplash / CC0 / domain captures) and write down the physical causes you are modeling (e.g. satin weave twill angle, yarn twist, anisotropic sheen, micro-fuzz, fold compression) — NEVER start from raw Voronoi/Perlin noise.
3. **Render in multi-bounce HDR PBR** via `agent-build --gpu-burst --gpu-util 50` (or exclusive `--gpu` for final benchmarks).
4. **Visually inspect EVERY `.webp` at 1:1** alongside the reference photo and PBR AOVs. Be brutally honest: reject plastic sheen, regular grids, airbrushed smoothness, or uncoupled splotches even if automated metrics pass.
5. **Comment decisions in code & commit incrementally with `Motivation:` bodies** explaining what failed in the previous pass and what changed.
6. **Preserve pairwise evidence before removing the worktree:** copy before/after plates and frozen sources into `out/pairwise_*` and tag milestones (`pair/<name>`) so every iteration trains future 3D pairwise aesthetic models.
