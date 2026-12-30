# Visual studies in Loft

A study is a small set of renders that answers one visual question. Start with the comparison that could change your next edit. For a shiny surface, rotate the light. For a shape, inspect the profile. Keep the camera, seed, exposure and pose fixed unless one of them is the variable.

For a moving, reflective field compare [adaptive and fixed exposures](../scenes/orbital_burn/README.md) with `node scenes/orbital_burn/study.cjs` under the GPU lock. [Choose a renderer](ENGINE_SELECTION.md) from the inputs you already have.

[Study Ravine from the valley silhouette to a single pixel](ravine/README.md). Five live views lead into the geometry, materials, light transport, water simulation, camera and a ledger of the 70 WebGPU pipelines.

## Study a finish without a texture image

[Open the WebGPU comparison](../design_docs/screen_studies/finish-study.html) or fork [the scene](../scenes/finish_study/main.loft). With **Compare** selected, set **Surface detail** to zero and back to full. Sweep **Light position**. Choose one material and reduce **View width** to 38 mm. Inspect roughness and normal together. [The guide](PROCEDURAL_FINISHES.md) shows how to replace a material and [the four recipes](../scenes/finish_study/recipes.wgsl) demonstrate a common mark with different physical consequences.

Use `loft docs continuum-pbr-craft` for material construction and `loft docs multi-scale-material-study` for evaluation. A new sample can begin with a scale, a substrate and its history. A reference photograph is optional.

## Run a first study

From the repository root with Rust installed through rustup and `cwebp` on PATH, run the [example graph](studies.json). Skip the builds when both binaries are current.

```sh
tools/dev.sh build loft-cli --fast
tools/dev.sh build loft-tools --fast
target/lab/loft docs visual-studies
tools/gpu_lock.sh target/lab/loft-tools run docs/studies.json
```

Open the four sheets in `out/visual_studies/`. The graph renders 15 tiles and writes `report.json` with the settings and warnings. Repeating it replaces those outputs. To try your own subject, copy the graph, change `out_dir`, keep just the step you need and set its `scene`. A step inherits the top-level scene unless it names its own. Scene paths are relative to the checkout root when run here.

| Sheet | What changes | What to inspect |
| --- | --- | --- |
| [Form](studies/form.webp) | The field camera from the front, three-quarter and side, plus clay | Does the lens project far enough? Can you separate the bellows from the base without color? |
| [Material](studies/material.webp) | One obsidian material on a ball and block or a tumbled stone, under soft or grazing light | Follow the highlight over the curved face and across the bevel. Check for stretched texture. |
| [Lighting](studies/lighting.webp) | Four combinations of architectural detail and raking light | Compare across a row for detail and down a column for light. Which change makes the arches read? |
| [Travel](studies/travel.webp) | The same hall from three points on a lateral move | Watch nearby columns move against distant ribs. Is the fountain still easy to find? |

![Obsidian under studio and grazing light on a sphere, block and tumbled stone](studies/material.webp)

The bright rectangular reflection on the block changes shape and position with the light. The pale veins stay attached to the stone. If both moved together, check the texture coordinates before adding more detail.

## Relight a mesh

[Turn the sun in orbit](../design_docs/screen_studies/serenity-loft.html?view=Aft). Open **Light & lens** and start on **Aft** with **Engine** at zero. Drag the sun until the light skims the pod. Look for a narrow reflection along the plate lip, a rougher center, and a shadow in the gap. Then restore the reactor without changing the camera. The same cargo bay now receives amber light.

Use the [studio samples](../design_docs/screen_studies/cinema/serenity-orbit-stock.webp) to distinguish a material problem from a lighting problem. Each column follows one finish from a sphere to a bevel and a close-up. Compare the [same lens in two renderers](../design_docs/screen_studies/index.html#orbit) or [reproduce the tests](../scenes/orbital_burn/lighting.md#orbital-light).

## Check the same metal from across the scene

In [the Cinema viewer](../design_docs/screen_studies/serenity-loft.html?view=Neck), start at **Neck**, then try **Rake**. This moves the sun over the same geometry. With a fixed lens, pigment, normals and roughness should stay constant. **Seam** isolates the lip and fasteners. **Flight** shows the projected width of each part in the finished shot. [Compare against the previous release](../design_docs/screen_studies/serenity-closeups/index.html#compare-Neck), [inspect the normal and roughness fields](../design_docs/screen_studies/serenity-closeups/index.html#surface-Seam), or [remove the indirect light](../design_docs/screen_studies/serenity-closeups/index.html#light-Neck).

A close-up can look convincing while the plate disappears at delivery size. If the highlight never turns, measure the surface slope and the angle subtended by the light. Try forming the lip or pressing a crease before adding more scratches. If detail flickers away in motion, inspect the ray footprint and how unresolved slopes change the specular lobe. If **Direct only** flattens the joint, inspect which nearby faces it reflects. Compare the uncompressed frame to the same decoded frame before blaming the material. [Reproduce this study](../scenes/orbital_burn/README.md#run-the-fitted-loft-scene).

## Study an authored 3D field

Try the [two versions of Serenity and the Uruk-hai portrait](../design_docs/screen_studies/CINEMA.md). Open the [review page](../design_docs/screen_studies/index.html) from a local checkout to compare matched views. Copy one scene folder for a new model. The [field_cinema schedule](../stdlib/render/field_study.loft) separates form, finish and the world. Its sibling `field_study` is the simpler studio rig.

Use the [small graph](../design_docs/screen_studies/studies.json) for a first comparison. It varies brow height in clay, isolates surface channels, checks four ship views and tests panel detail under two lights.

```sh
tools/gpu_lock.sh target/lab/loft-tools run design_docs/screen_studies/studies.json
```

Check `out/screen_studies/verification/`. When a sheet changes framing, give each tile its own `height`, `yaw` and `elevation`. Live values can persist into the next view. For the full [camera and lighting comparison](../design_docs/screen_studies/cinema.json), run `tools/gpu_lock.sh target/lab/loft-tools run design_docs/screen_studies/cinema.json` and look in `out/cinema/release/`.

On these three scenes set `channel` to 0 for beauty, 1 for clay, 2 for base color, 3 for shaded normal, 4 for roughness, 5 for key visibility, 6 for the reflected hit or 7 for rim visibility. If stripes survive in a visibility channel, inspect the geometry and any empty bounds before editing the texture. Set `transport=0` to isolate the environment reflection. Set `samples=1` while exploring and 4 for a still. `film_present` bypasses bloom and the film curve on channels 2–7. Use the linear target for measurements.

## Choose a comparison

- **Angles and clay.** `"preset":"aaa_plate"` samples orbit times 0, period/8 and period/4, then shows the middle view in clay. Override seconds with `"times":[0,3,6]`. Time can also animate the subject. Hold its pose fixed for an angle comparison. Clay needs compatible normal and depth outputs.
- **Variations.** `"sweep":{"roughness":[0.2,0.5,0.8]}` makes a row if your scene reads a live float named `roughness`. Add a second live control for a grid. Check cell parameters in the report. For custom layouts or build-time changes use `"sheet":[{"set":{"detail":0}},{"set":{"detail":1}}]` on the field camera. Use `set` when rows, geometry bounds or certificates need rebuilding.
- **Diagnostic views.** On a scene with normal and albedo outputs try `"aov":["clay","normal","albedo","beauty"]`. The obsidian studio has its own `channel` control. Set `"live":{"specimen":1,"rig":1,"audit_hdr":0}` and replace its sweep with `"sweep":{"channel":[0,1,2,3]}` for beauty, albedo, world normal and roughness.
- **Scale.** In the obsidian example, use `"live":{"specimen":0,"anchored":1,"channel":0,"audit_hdr":0}` and `"sweep":{"window_mm":[1800,480,96,24]}`. Follow one fracture as you zoom. Look for a jump in position or brightness.

Use one of `preset`, `sheet`, `sweep` or `aov` per render step. The same `args` object works as a [render server request](pipeline/LOFT_TOOLS_GUIDE.md) when the server has the corresponding scene loaded. Compare the most promising change against the original at final size, then try one fresh angle.

## Game view

For a game, make the player camera the final judge. [The glasshouse](../scenes/palace_arcade/main.loft) draws its own camera, so the travel step uses seconds 0, 5 and 10 instead of an orbit preset. Check motion between the tiles with `target/lab/loft play scenes/palace_arcade/main.loft --size 1280x720`. In a game host, replay the same path through a demanding interaction. Look for missing contacts, shimmer and frame spikes.

![Glasshouse with and without fine metalwork in diffuse and raking light](studies/lighting.webp)

The lower left view already gives the floor depth with cast shadows. The upper right adds many roof edges while leaving the floor flat. If time is tight, try keeping the light and simplifying distant ribs first, then measure.

For a separate timing run on an idle machine, use the exclusive timing slot where available.

```sh
target/lab/loft profile scenes/palace_arcade/main.loft --size 1280x720 --frames 300 --json out/visual_studies/profile.json
```

On the shared development Mac, prefix the command with `agent-build --zero-contention`. A 60 Hz game has 16.67 ms for the whole frame. Compare GPU p95 only across uncontended runs with matching hardware and settings. Measure host frame times separately.

Find the [visual study skill](../.agents/skills/visual-studies/SKILL.md), [game view skill](../.agents/skills/game-view-study/SKILL.md) and [material study skill](../.agents/skills/multi-scale-material-study/SKILL.md) with `loft docs`. Use `loft context --guide studies` for this guide.

## Extended material review

When a surface will appear at many distances, try the following five comparisons under the same soft studio and grazing lights. Use a reference photo at a known scale where possible.

| Panel | Physical Spec | What It Proves |
| --- | --- | --- |
| **1. Multi-Scale Strip** | `12 mm · 96 mm · 480 mm · 1,800 mm · 10 m` (or `6 m` for bark/cloth) | Micro sharpness up close AND organized non-repeating macro at vista scale (no mottling, no repeating knots/tiles). |
| **2. Multi-Seed & Live Edit** | `Seed 1 · Seed 2 · Seed 3` + live parameter edit | Each seed generates a distinct physical history (not a shifted copy of one tile); sliders update all scales coherently. |
| **3. Anchored Zoom Strip** | `1,800 mm → 480 mm → 96 mm → 24 mm → 6 mm` locked to ONE feature | Macro seams/folds stay locked while micro threads, scratches, or crystals resolve continuously with zero pop or brightness drift. |
| **4. 3D Industry Shader Ball / Specimens** | Shader ball (or sphere + beveled block + draped cloth / trunk cylinder) under **Film Studio** + **Grazing Rake** | Grazing Fresnel, anisotropic sheen, silhouette/normal continuity across 3D curvature and `0/2π` seams, zero 2D XY stretching. |
| **5. PBR AOV Breakdown + Photo Compare** | `Albedo · World Normal · Roughness · Beauty` + side-by-side **real reference photograph** | Proves specular highlights and gloss are physically computed (not painted into albedo) and grounded in real optics. |

---

## Textures to reuse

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

## Reference scenes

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

## WGSL and render server details

1. **WGSL Include Dependencies (`E701`):**
   - Including `stdlib/materials/openpbr.wgsl` **always requires** `stdlib/materials/dfg_lut.wgsl` (even if you only call lightweight GGX lobe helpers!).
   - Including `stdlib/materials/continuum.wgsl` expects the consumer template to define `fn continuum_load(i: u32) -> ContinuumRow` reading its bound `ContinuumBank` table.
   - Including `stdlib/materials/continuum_obsidian.wgsl` expects `continuum.wgsl` included first.
2. **Exact WGSL Resource Binding Names (`E520`):**
   - Every WGSL `var` for a target or table (`FabricHdr`, `ContinuumBank`, `ContinuumStatus`, etc.) MUST match the **exact CamelCase resource name** declared in the Loft schedule's `reads [...]` / `writes [...]` list.
3. **`loft-tools serve /render` `live` Parameters PERSIST Across Requests!**
   - Omitting a key from `"live": {...}` does **NOT** reset it to its default — the server keeps the previous request's value!
   - For scenes exposing an HDR audit switch, send `"live":{"audit_hdr":0}` for beauty. Explicitly set every control you changed in the last comparison.
4. **Swapchain sRGB Transfer on Numeric Readbacks:**
   - `Swapchain` PNG/WebP output applies linear→sRGB transfer (e.g., linear `1/255` reads back as sRGB byte `13`).
   - For exact numeric AOV / moment probes encoded through the swapchain, apply the inverse sRGB transfer before reading linear values (or read linear float targets directly via `loft-tools` buffer export).

---

## Keep a useful comparison

Keep the winning render beside its baseline with the scene revision, settings and one sentence about the visible difference. For a blind comparison, randomize display order and reveal the labels after choosing. If the change helps only the tuned angle, check whether the brief is a fixed shot or a moving view before adopting it.
