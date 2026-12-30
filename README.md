# Loft

## Ditch Three.js. Close Blender. Let your agent cook.

One engine for the web, AAA games, and path-traced 4K cinema.

Your 3D artist, graphics programmer, and applied mathematician *ARE* the same AI agent

Give it one headless tool that never holds it back

**This is the 3D library of the future.**

## Why Loft?

A traditional framework makes a lot of design decisions for you in exchange for writing the “hard” code. What happens when the hard code is exactly what your agent is good at?

Take the [crab](scenes/crab.loft). The same agent can model the claws, write the shader for the shell, figure out how eight legs should walk and check whether a planted foot slips by more than 0.05 mm. That’s all in one file.

Loft is a **3D meta-engine**, an engine for writing engines. It’s a collection of tools and patterns that are always forkable and never lock you in. Most of the time you can just draw shapes and objects. When a shot calls for its own renderer, you can write that too.

## How it’s built

1. **[Loft Lang](WHY_LOFT_LANG.md)** is a thin layer over WGSL and wgpu. Write the maths directly, from a single expression to a whole GPU pass.
2. **[Loft Libs](stdlib/INDEX.md)** are the shapes, materials, lights and complete renderers you can use as they are, mix together or take apart.
3. **[Loft Motion](docs/design/motion.md)** gives you bodies, state, laws, solvers and constraints, written in the same language and run on the GPU next to rendering. Deterministic motion has a CPU twin so you can test it.
4. **[Loft Core](crates/)** is a small Rust compiler and a wgpu runner. You can embed the runner in your own engine, natively or in the browser via WebAssembly.

---

> **Slop line.** Everything below is mostly LLM-written, for other LLMs to read.

**[Live Interactive WebGPU &amp; Visual Studies Portal &rarr;](https://nbardy.github.io/loft/)** · [Showcase](#what-loft-renders-today) · [Face & Character Tools (Beta)](#face--character-tools-beta) · [Materials](#materials--ecosystem-importers) · [Quick start](#quick-start) · [Performance](#performance) · [Reference](#start-reading)

[![Serenity 4K in orbit over night-lit city lights and blue atmospheric limb with twin thruster plumes](docs/showcase/serenity_4k_hero.webp)](https://nbardy.github.io/loft/)

*Stills from the 24.5 s 4K (3840×1664) Serenity film rendered in Loft — 500T film grade, 3D fluid exhaust, volumetric spiral galaxy, and 3D FDTD physical engine audio.* · [Live Studies Portal](https://nbardy.github.io/loft/) · [Close-up Inspector](https://nbardy.github.io/loft/design_docs/screen_studies/serenity-closeups/index.html) · [Live 3D WebGPU Orbit](https://nbardy.github.io/loft/design_docs/screen_studies/serenity-orbit.html)

| Drive Core & Petals Over the Planet Limb (4K) | Illuminated Hull Livery Over Horizon (4K) |
| --- | --- |
| ![4K close-up of Serenity glowing reactor core and drive petals above the planetary horizon](docs/showcase/serenity_4k_core.webp) | ![4K dramatic close-up of illuminated Serenity hull livery above the curved blue planet rim](docs/showcase/serenity_4k_livery.webp) |

| Main Drive Ignition & Shock Ring (4K) | 3D Volumetric Fluid Exhaust Across the Spiral Galaxy (4K) |
| --- | --- |
| ![4K Serenity main drive ignition blasting through a glowing shock ring with scattered embers](docs/showcase/serenity_4k_shockring.webp) | ![4K 3D turbulent plasma exhaust streaking diagonally across the volumetric spiral galaxy](docs/showcase/serenity_4k_plume.webp) |

| Mid-Field Hull & Copper Conduits | Stamped Hatches & Rolled Hinges |
| --- | --- |
| ![Mid-field hull close-up showing weathered steel panels, copper conduits, louvers, and Serenity livery](design_docs/screen_studies/serenity-closeups/neck.webp) | ![Close-up of stamped access hatches, rolled hinges, fasteners, and weathered brushed steel](design_docs/screen_studies/serenity-closeups/cover.webp) |

| Anisotropic Louvers & Emissive Bounce | Extreme Macro: Rivets, Micro-Scores & Hammered Copper |
| --- | --- |
| ![Macro close-up of scratched steel louvers, warm bronze backing, and emissive strip bounce](design_docs/screen_studies/serenity-closeups/blinds.webp) | ![Extreme macro of domed rivets, rolled bevel lip wear, micro-scratches, and hammered copper badge](design_docs/screen_studies/serenity-closeups/seam.webp) |

*All hull macro close-ups come from the same fitted Loft scene — formed edges, analytic scratches, and linear-moment wear filtering with zero texture packs.*

## What Loft Renders Today

### Fired Hearth — Colossal War Rhino, Coupled Saddle Physics & Army

![Colossal war rhino with Continuum stitched leather saddle, war drum, and marching lion ranks](docs/showcase/fired_hearth_rhino.webp)

| Continuum Leather Saddle, Cast Brass, Quilted Felt & Rhino Hide |
| --- |
| ![In-scene macro of stitched saddle leather, cast brass buckles, quilted cloth, drum, feathers, and rhino hide](docs/showcase/fired_hearth_saddle.webp) |

![Fired Hearth character and unit lineup: Lion Commander, war boars, war bears, bronze cannons, trebuchet, and war elephant](docs/showcase/fired_hearth_lineup.webp)

Coupled mounted-gait simulation drives felt pad compression, strap contact, and hem motion directly from the rhino's stride, while sharing Continuum leather, bronze, cloth, fur, and feather evaluators across the whole army.

### Volumetric Spiral Galaxy, Coupled Granular Sand & 3D FDTD Physical Audio

| Volumetric Spiral Galaxy Finale (4K) |
| --- |
| ![3D volumetric spiral galaxy and starfield rendered in Loft](docs/showcase/serenity_galaxy.webp) |

| Salt Maw — Coupled Granular Sand & Volumetric Dust Plume |
| --- |
| ![Giant sandworm breaching through volumetric dust with backlit jaw lining and translucent teeth](docs/showcase/salt_maw_breach.webp) |

- **Volumetric 3D Plumes & Flight:** 144×144×768 velocity/tracer fluid exhaust with emission, extinction, and vorticity confinement over the [18-second orbital burn](design_docs/screen_studies/cinema/serenity-loft-flight.webp).
- **Coupled Granular Sand & Dust Lighting:** Multi-channel dune contact, airborne sand wakes, and turbulence-transported dust fields in Salt Maw.
- **3D Volumetric FDTD Physical Audio:** Real 3D FDTD wave solvers bake engine-bell diffraction (driving Serenity's seismic takeoff audio), bio-acoustic creature roars, and volcanic acoustics directly in Loft (`stdlib/audio/`), verified by Loft's automated Audio QA suite.

## Face & Character Tools *(Beta)*

Loft's character stack is in active beta — built as an open, agent-editable alternative aiming beyond MetaHuman. Instead of opaque megatexture rigs, it combines **PhotoSkin++ GPU splatting**, **GNM + Hybrid BioSkin** (`0.2 mm` analytic pores and Gabor furrows with Continuum slope-variance folding), **curved 3D strand grooms**, **animated glTF**, **DNA rig evaluation**, **sparse MHR pose correction**, and **checked neural cloth inference**.

| Lurtz Uruk-hai — Front Daylight (PhotoSkin++ + Strand Hair) | Lurtz Uruk-hai — 3/4 Daylight |
| --- | --- |
| ![Lurtz Uruk-hai hero head front daylight render with warpaint, cracked hide, teeth, and strand hair](docs/showcase/lurtz_front.webp) | ![Lurtz Uruk-hai hero head 3/4 daylight render showing scarred hide, hair strands, and armor collar](docs/showcase/lurtz_three_quarter.webp) |

![PhotoSkin++ 5-head study and 1:1 eye, pore, skin, and hairline macros](docs/showcase/photoskin_macros.webp)

## Why let the artist edit the renderer?

The diagonal stripes across the upper deck looked like a bad texture. The [lighting study](design_docs/screen_studies/retro.md#what-was-wrong-with-the-first-ship) found the same stripes in the shadow pass.

![Upper deck before and after the shadow fix, with the lit surface on the left and visibility toward the light on the right](design_docs/screen_studies/cinema/visibility.webp)

*Before and after, top to bottom. The right column shows which parts of the deck can see the light.*

**Empty space was casting a shadow.** The renderer uses invisible boundaries around parts of the ship to skip empty space. The shadow code mistook one of those boundaries for a solid surface.

The [fix](stdlib/render/field_transport.wgsl#L60-L67) keeps the shortcut. A ray can still skip ahead to a boundary, but only a real surface can block the light. The agent modelling the ship can make that change right in the standard library.

## Quick Start

Give a coding agent the [one-page guide](AGENT_CARD.md) and a shot to work on.

> Open `scenes/serenity/main.loft`. Render the ship head-on in clay with `pod_offset` at 0 and 1. Lock the camera. Show me both silhouettes, pick the stronger one and light it for sunrise.

| `pod_offset=0` | `pod_offset=1` |
| --- | --- |
| ![Front clay view with the engines close to the hull](docs/studies/serenity-pods-0.webp) | ![Same camera with the engines farther apart](docs/studies/serenity-pods-1.webp) |

### Render the ship

You’ll need a GPU and [the pinned Rust toolchain](rust-toolchain.toml) via rustup. Run these commands from the checkout root. Loft writes the PNG directly. The last step uses `cwebp` to make a smaller copy for sharing.

```sh
tools/dev.sh build loft-cli --fast
target/lab/loft check scenes/serenity/main.loft
tools/gpu_lock.sh target/lab/loft render scenes/serenity/main.loft \
  --size 960x540 --live samples=4 --out out/serenity.png
cwebp -q 95 out/serenity.png -o out/serenity.webp
```

Open `out/serenity.png` to see the finished shot. To compare silhouettes, keep the camera fixed and change only the engine spacing.

```sh
for offset in 0 1; do
  tools/gpu_lock.sh target/lab/loft render scenes/serenity/main.loft \
    --size 640x360 --live yaw=0 --live elevation=0 --live channel=1 \
    --live pod_offset="$offset" --out "out/clay$offset.png"
  cwebp -q 95 "out/clay$offset.png" -o "out/clay$offset.webp"
done
```

Use `--live channel=5` for the shadow view. The [capture settings](design_docs/screen_studies/cinema.json) include the full-resolution shot. Compare [both ships and the scout portrait](design_docs/screen_studies/CINEMA.md) or open the [interactive gallery](design_docs/screen_studies/index.html) locally.

### A six-line material studio

This is the entire [scene](scenes/smoke_micro_studio.loft).

```loft
use stdlib::textures::micro_materials::{wave1_studio}

# Granite, nephrite, hammered bronze.
param specimen: f = 0.0 in 0.0..2.0
fn selected_specimen() -> f { specimen }
schedule Main { wave1_studio(selected_specimen) }
```

```sh
tools/gpu_lock.sh target/lab/loft render scenes/smoke_micro_studio.loft \
  --live specimen=1 --size 1200x1200 --out out/jade.png
cwebp -q 95 out/jade.png -o out/jade.webp
target/lab/loft show scenes/smoke_micro_studio.loft > out/jade-shaders.txt
```

Compare your result with the [nephrite jade render](docs/studies/nephrite.webp). Change `specimen` to `0` for granite or `2` for bronze. The `show` command writes the generated WGSL to `out/jade-shaders.txt`. The [studio quickstart](docs/LOFT_QUICKSTART.md) covers live edits, diagnostic views and the headless render server.

### Work with an agent

```sh
target/lab/loft docs
target/lab/loft context
target/lab/loft context --guide engines
target/lab/loft context --guide studies
```

A [visual study](docs/STUDIES.md) answers one question at a time. Check a silhouette in clay, a finish under a moving light or a game from [the player’s camera in motion](.agents/skills/game-view-study/SKILL.md). Keep a baseline and check the winner in the intended shot.

With `cwebp` installed, generate [four comparison sheets](docs/studies.json) in `out/visual_studies/`.

```sh
tools/dev.sh build loft-tools --fast
tools/gpu_lock.sh target/lab/loft-tools run docs/studies.json
```

[Visual studies skill](.agents/skills/visual-studies/SKILL.md) · [Choose a renderer](docs/ENGINE_SELECTION.md) · [Compare lighting edits at fixed exposure](docs/BANDLIMIT_AND_AA.md#field-cameras-and-motion)

## Materials & Ecosystem Importers

### From a sample to a character

<a href="scenes/continuum_obsidian_sheet/main.loft"><img src="docs/studies/material.webp" width="55%" alt="Obsidian on a sphere, a block and a tumbled stone under two light rigs"></a>
<a href="scenes/monolith_golem/epic_movie.loft"><img src="design_docs/crystal_palace/moai.webp" width="43%" alt="Six frames of the obsidian golem climbing out of a volcanic crater in Emerge 01"></a>

Move the light across the [obsidian samples](scenes/continuum_obsidian_sheet/main.loft). The reflections move. The veins stay put. The [Emerge 01 sequence](scenes/monolith_golem/epic_movie.loft) uses the same [obsidian library](stdlib/materials/continuum_obsidian.loft) on 65 moving blocks.

[Continuum Materials](docs/CONTINUUM_MATERIALS.md) tie detail across scales to the same physical feature. A crack in granite determines where the edge chips and where minerals collect. When the chips shrink below a pixel, their slopes still affect the width of the reflection. The intermediate detail uses a 3.33 MiB GPU cache. Start with [granite](stdlib/materials/continuum_granite.loft), [obsidian](stdlib/materials/continuum_obsidian.loft), [bark](stdlib/materials/continuum_bark.loft), or [woven fabrics](stdlib/materials/continuum_fabrics.loft).

[![Loft Continuum Materials infographic: 3-scale causal architecture and anchored macro-to-micro zooms for indigo denim and stitched saddle leather](docs/continuum/continuum_infographic.webp)](docs/CONTINUUM_MATERIALS.md)

### Relight a surface in the browser

[![Chipped blue enamel, drawn brass, glazed stoneware and creased leather under strip lights](design_docs/screen_studies/cinema/finish-lit.webp)](docs/PROCEDURAL_FINISHES.md)

Open the **[live WebGPU Finish Relighter](https://nbardy.github.io/loft/design_docs/screen_studies/finish-study.html)** (or run [finish-study.html](design_docs/screen_studies/finish-study.html) locally). Select **Brass**, sweep **Light position**, then turn **Surface detail** down to zero. The long highlight stays while the draw marks disappear. [Write a fifth finish](docs/PROCEDURAL_FINISHES.md) or inspect the [four shader recipes](scenes/finish_study/recipes.wgsl).

Loft also ships [OpenPBR](stdlib/materials/openpbr.loft), [hair, glints, woven cloth and spectral caustics](docs/SOTA_BSDF_MODULES.md). The [texture guide](docs/TEXTURE_CRAFT_GUIDE.md) covers procedural surfaces, filtering and baking.

| Bring into Loft | Start here |
| --- | --- |
| MaterialX, including OpenPBR and UsdPreviewSurface | [MaterialX guide](docs/MATERIALX_IMPORT.md) · [Importer](tools/import_mtlx.py) |
| Blender materials and PBR texture packs | [Bake and import](docs/PBR_AND_BLENDER_IMPORT.md) · [Blender](tools/import_blend.py) · [PBR packs](tools/import_pbr_pack.py) |
| CC0 packs from Poly Haven and AMD GPUOpen | [Pack guide](docs/CC0_AAA_PACKS.md) · [Fetcher](tools/fetch_cc0_packs.py) |
| Generated PBR maps from fal.ai PATINA | [PATINA guide](docs/FAL_PATINA_IMPORT.md) · [Importer](tools/import_fal_patina.py) |
| GLSL, Shadertoy, SPIR-V and Unity Shader Graph | [Shader guide](docs/SHADER_IMPORT.md) · [Shader importer](tools/import_shader.py) · [Graph importer](tools/import_shadergraph.py) |
| glTF and GLB meshes | [glTF loader](extras/loft-gltf/) · [Mesh library](stdlib/geometry/mesh.loft) |

## How It Works

A `.loft` scene describes the work the GPU should do. Its schedule connects compute passes and draw calls. A pass can rasterize triangles, trace a signed distance field, run a simulation or read the previous pass’s output. Use a [stock renderer](docs/ENGINE_SELECTION.md) or copy one with `target/lab/loft fork engines/realtime my_engine.loft` and [edit its passes](stdlib/README.md#fork-a-renderer-or-tune-a-gait).

### One world, two renderers

[North Shore](docs/ENGINE_SELECTION.md#north-shore-v5-and-v6) puts a stone lantern in a cedar forest. Both cameras use the [same creek, rocks, trees and material atlas](scenes/north_shore_v6/world.loft). What changes is how they spend the frame.

| Stage | [Real-time camera](scenes/north_shore_v6/main.loft) | [4K cinema camera](scenes/north_shore_v6/main_4k.loft) |
| --- | --- | --- |
| Build | Place the forest and bake the material atlas | Run the same world builder |
| Draw | Rasterize visible detail and reuse cached lighting | Trace paths through the water and sample the lantern |
| Finish | Display the current frame | Accumulate exposure and read out the film for denoising |

The [architecture guide](docs/META_ENGINE_ARCHITECTURE.md) shows where to share work between renderers. For a new scene, start with [real-time lighting](stdlib/engines/realtime_aaa.loft), [path tracing](stdlib/engines/cinema_pathtrace.loft), [4K accumulation](stdlib/engines/studio_pathtrace_4k.loft) or [woodblock printing](stdlib/engines/woodblock.loft).

### Native and browser playback

Download the [18-second flight](design_docs/screen_studies/serenity-loft.html) (92 MB) and open the file locally in Chrome with WebGPU. Choose **Watch film**, pause as the ship banks over the planet and select **Inspect frame in 3D**. Drag to orbit or jump to **Rivets** for a close-up.

The film is recorded. Inspection replays the simulation to the selected instant and gives you the live camera. The [flight and close-ups](design_docs/screen_studies/cinema/serenity-loft-views.webp) share [one mesh and one schedule](scenes/orbital_burn/fitted.loft). The still at the top of this page uses a separate model. [Build the flight](scenes/orbital_burn/README.md#run-the-fitted-loft-scene).

`loft build` compiles a scene into a `.loftb` bundle. Run it with the [native runner](crates/loft-runner/) or load a WebGPU-compatible bundle in a canvas with [the WebAssembly host](extras/loft-web/README.md). Already using Three.js? The [embedding demo](web/threejs_demo/README.md) shares a GPU device and depth buffer between the two renderers.

### What the compiler checks

Loft batches instances by `kind`. It checks coordinate spaces (`@Space`), field ownership (`writes`), units and bounds before rendering. For example, if two motion laws both write the same field, the compiler points to the conflict. You can replay deterministic motion and test it against CPU results. A constraint reports `Held`, `Missed` or `Unknown`.

## Performance

The [syntax study](docs/handoff/2026-11-20_syntax/astra_syntax_v1.md#the-bakeoff-programs) compared a hermit crab, a reed bed and a heron. The proposed Loft syntax used 3,530 tokens across all three tasks, compared with an average of 6,320.5 for the WGSL-style syntax. That’s **44.1% fewer tokens** overall and **47.6% fewer** for the crab alone. A full wgpu comparison would also count the host code.

The [North Shore v5 record](stdlib/INDEX.md) reports **15.25 ms GPU p95 at 720p** for the game camera and **8 min 44 s** for a 4K frame at 128 samples per pixel on M4 Metal. The [Blender Cycles comparison](docs/ENGINE_SELECTION.md#north-shore-v5-and-v6) took 71 min 45 s on CPU. The two scenes were dressed independently and used different hardware.

This command profiles the [v5 game camera](scenes/north_shore_v5/main.loft) on your GPU.

```sh
tools/gpu_lock.sh target/lab/loft profile scenes/north_shore_v5/main.loft \
  --size 1280x720 --warmup 24 --frames 300 --timestamps ring --json out/north-shore.json
```

Record the adapter, settings, frame count, p95 and any competing GPU work. Use [paired timing](docs/GATES.md#paired-timing) for comparisons.

## Start Reading

- [Agent card](AGENT_CARD.md) · [Studio quickstart](docs/LOFT_QUICKSTART.md) · [Tools, clips and export](docs/pipeline/LOFT_TOOLS_GUIDE.md)
- [Standard library](stdlib/INDEX.md) · [Language and ABI specification](docs/spec/README.md) · [Architecture](docs/META_ENGINE_ARCHITECTURE.md)
- [Why a meta-engine?](docs/PHILOSOPHY.md) · [What Loft optimizes](CORE.md) · [Quality gates](docs/GATES.md) · [Contributor instructions](AGENTS.md)

### Roadmap

Planned work includes unified preview, real-time and cinema profiles for `loft render`, direct MP4 output from that command, USD scene and camera import, and a motion graphics library for type, charts and compositing.

## Repository Layout

| Directory | Contents |
| --- | --- |
| [`crates/`](crates/) | Compiler, ABI, parser, static checks, GPU runner and CLI |
| [`stdlib/`](stdlib/) | Forkable geometry, materials, lighting, motion, physics, audio and renderers |
| [`scenes/`](scenes/) | Runnable scenes, motion rigs, game cameras and cinema studies |
| [`extras/`](extras/) | Browser host, glTF loader and post-processing |
| [`tools/`](tools/) | Scene tools, importers and verification scripts |
| [`engines/`](engines/) | Five-gate manifest and frozen image hashes |
| [`grammar/`](grammar/) and [`docs/spec/`](docs/spec/) | Grammar, language and ABI contracts |
| [`corpus/`](corpus/) and [`tests/`](tests/) | Corpus checks, fixtures and mutation tests |

## Verification

Use `tools/dev.sh check CRATE` for a focused check and `tools/check.sh static` for the corpus, grammar and dependency checks. Integrators run `tools/check.sh full` with the [baseline and timing inputs](tools/check.sh) for native tests, WebAssembly and the five gates. The CLI writes results to `out/meta/gate.json`. See [AGENTS.md](AGENTS.md) and [the gate guide](docs/GATES.md).

For disk hygiene, [the cleanup script](scripts/clean_out.py) defaults to a dry run. Review its proposed changes before applying them.
