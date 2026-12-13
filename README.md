# Loft

**The 3D engine designed natively for AI coding agents: token-dense, blazing fast, headless AAA quality.**

Loft lets coding agents (and humans) author complete 3D scenes, materials, lighting, and physics in compact code, render them headlessly on the GPU in milliseconds, inspect AOVs and multi-angle plates, and iterate—all without fighting a GUI or waiting on a heavy framework.

- **Headless AAA out of the box:** Full **OpenPBR**, MaterialX (`.mtlx`), **Continuum Materials** (`0.2 mm` → `20 m` zero-shimmer editable surfaces in `3.33 MiB`), PBRT-v4 & Filament reference integrators, 4K progressive path tracing with À-Trous denoising, real-time AAA (XeGTAO, SVGF, IBL, froxel fog, bloom), Marschner hair/fur, Deliot–Belcour glints, woven cloth, XPBD cloth/hair/fur, and live volumetric sculpting.
- **Fast on real GPUs — Realtime *and* Cinema from one scene:** 20–37 ms compile times, single-digit-millisecond real-time frames, and a dual-mode GPU TLAS/BLAS engine that runs the same scene at **15 ms 720p realtime** or as a **128-spp 4K Metal cinema master (8.2× faster than CPU Cycles)**.
- **Token-dense & statically verified:** Scenes take **~2× fewer tokens** than raw WGSL and compile with static `@Space` coordinate checks, `writes` ownership, automatic O(kinds) GPU batching, Lipschitz/interval bounds, and opt-in determinism (`E504`)—catching LLM bugs before you spend a render turn.
- **Same exact code on every GPU:** Runs locally on **Apple Silicon Macs, NVIDIA, AMD, and Intel GPUs** (Metal / Vulkan / DX12) and in the **browser (WASM/WebGPU)** with zero code changes—usable as a headless CLI, live HTTP look-dev server, or embedded on a host-owned `wgpu` device.
- **Opt-in meta-engine:** Use stock schedules (`studio_lookdev`, `realtime_aaa`, `studio_pathtrace_4k`, `woodblock`) with zero ceremony, or fork any pass, BSDF, integrator, or motion solver in plain source whenever a shot demands it.

---

## Quick Start

Start with [a first scene](docs/LOFT_QUICKSTART.md) or the [agent card](AGENT_CARD.md). A single `.loft` file is enough.

Use [the renderer guide](docs/ENGINE_SELECTION.md) to match an engine to your geometry. For procedural fields, [compare fast lighting edits with a fixed film exposure](docs/BANDLIMIT_AND_AA.md#field-cameras-and-motion).

**Try a [visual study](docs/STUDIES.md) before polishing.** Compare a model from three angles and in clay, a shader ball in soft and grazing light, or a grid of variations. Keep a baseline and check the winner in the intended shot. For games, [check the player view in motion](.agents/skills/game-view-study/SKILL.md).

For a larger 3D example, compare the [retro and modern Serenity studies and the scout portrait](design_docs/screen_studies/CINEMA.md). The [local review page](design_docs/screen_studies/index.html) puts the new and original renders at matching camera angles.

### 1. Build & render headlessly

```sh
tools/dev.sh build loft-cli --fast
target/lab/loft docs                       # List guides and skills
target/lab/loft context                    # Includes a short renderer guide
target/lab/loft context --guide engines    # Also available as loft docs engines
target/lab/loft context --guide studies    # Also available as loft docs studies
tools/gpu_lock.sh target/lab/loft still stdlib/engines/capsules.loft out/capsules.png --t 4 --set count=20
```

For a [set of four comparison sheets](docs/studies.json), install `cwebp` and run from the checkout root. The results appear under `out/visual_studies/`.

```sh
tools/dev.sh build loft-tools --fast
tools/gpu_lock.sh target/lab/loft-tools run docs/studies.json
```

Read the [visual studies skill](.agents/skills/visual-studies/SKILL.md) via `target/lab/loft docs visual-studies`. For live parameters, diagnostic views and the local render server see the [studio quickstart](docs/LOFT_QUICKSTART.md).

### 2. A six-line material studio

Try `target/lab/loft render scenes/smoke_micro_studio.loft --live specimen=1 --size 1200x1200 --out jade.png`. Use `target/lab/loft show scenes/smoke_micro_studio.loft` to inspect the generated WGSL.

```loft
use stdlib::textures::micro_materials::{wave1_studio}

# Granite, nephrite, hammered bronze.
param specimen: f = 0.0 in 0.0..2.0
fn selected_specimen() -> f { specimen }
schedule Main { wave1_studio(selected_specimen) }
```

---

## Materials & Ecosystem Importers

Loft unifies industry-standard PBR assets with code-native multi-scale materials under one shared `OpenPBR` / `MicroSurface` contract:

- **OpenPBR + Specialized SOTA BSDFs:** Full ASF MaterialX OpenPBR Surface (`stdlib/materials/openpbr`), Chiang/PBRT-v4 Marschner hair & fur (`hair_marschner`), Deliot–Belcour footprint-adaptive microfacet glints (`glint_ggx`), dual-axis warp/weft woven cloth (`woven_cloth`), and spectral dispersion/caustics ([SOTA BSDF Modules](docs/SOTA_BSDF_MODULES.md)).
- **Continuum Materials ([docs/CONTINUUM_MATERIALS.md](docs/CONTINUUM_MATERIALS.md)):** Causal 3-scale **Macro (0.5–20 m) → Meso (3.33 MiB GPU linear-moment pyramid, `C = Q − μμᵀ`) → Micro (< 5 mm analytic)** editable surfaces with zero tiling, zero zoom-out shimmer, `< 50 ms` warm rebakes, and `0 LOC` in `crates/` (flagship granite, obsidian, and bark evaluators on `hero/continuum-v1`).

| Ecosystem | Tool / Module |
| --- | --- |
| **MaterialX (`.mtlx`)** (`open_pbr_surface`, `standard_surface`, `gltf_pbr`, `UsdPreviewSurface`) | `tools/import_mtlx.py` + `stdlib/materials/mtlx_runtime` ([guide](docs/MATERIALX_IMPORT.md)) |
| **Blender (`.blend`) & PBR texture packs** (mipmapped + Toksvig + stochastic untiling) | `tools/import_blend.py`, `tools/import_pbr_pack.py` ([guide](docs/PBR_AND_BLENDER_IMPORT.md)) |
| **CC0 Poly Haven & AMD GPUOpen packs** | `tools/fetch_cc0_packs.py` ([guide](docs/CC0_AAA_PACKS.md)) |
| **AI PBR generation (`fal.ai` PATINA)** | `tools/import_fal_patina.py` ([guide](docs/FAL_PATINA_IMPORT.md)) |
| **GLSL, Shadertoy (`mainImage`), SPIR-V & Unity `.shadergraph`** | `tools/import_shader.py`, `tools/import_shadergraph.py` ([guide](docs/SHADER_IMPORT.md)) |
| **glTF meshes** | `crates/loft-gltf` + `stdlib/geometry/mesh` |

---

## How It Works

Loft splits every scene into three clean stages ([META_ENGINE_ARCHITECTURE.md](docs/META_ENGINE_ARCHITECTURE.md)):

```text
Stage 0   build / emit, on-load LUTs (DFG), retained atlas & geometry bakes
                                  │
Stage 1   Shared OpenPBR / Continuum materials, geometry (SDF / VolField / mesh / botany), motion laws
                                  │
Stage 2       realtime_aaa        │        cinema_pathtrace / studio_pathtrace_4k
          G-buffer, XeGTAO, IBL,  │        world-space ray queries, PMJ02/Sobol,
          SVGF, froxel fog, bloom │        MIS + Russian roulette, À-Trous denoise
```

Under the hood, Loft has four core parts:

1. **Loft Lang ([WHY_LOFT_LANG.md](WHY_LOFT_LANG.md)):** A thin, infix math DSL (`E+`) that compiles directly to WGSL via `naga` (matching hand-written WGSL) with first-class escape hatches (`wgsl(...)`, raw compute kernels, custom pass schedules). The compiler generates all host buffer/bind-group/indirect-draw batching (`O(kinds)` shaders regardless of instance count) and statically checks coordinate spaces (`@Space`), field ownership (`writes`), stage-0 emission (`build`/`emit`), automatic derivatives, Lipschitz bounds, and determinism (`E504`).
2. **Loft Stdlib ([stdlib/INDEX.md](stdlib/INDEX.md)):** An uncapped, forkable library of composable `.loft` and `.wgsl` modules—OpenPBR, Continuum Materials, Marschner hair/fur, glint GGX, woven cloth, Pixar eyes, analytic/SDF/VolField sculpting, procedural GPU meshes (`MeshSweeps`/`MeshSheets`), XPBD cloth/hair/fur, botany/ecology, ReSTIR, and complete reference/realtime/stylized engines.
3. **Loft Motion ([docs/design/motion.md](docs/design/motion.md)):** Bodies, state, laws, solvers, and formal `check` constraints written in the same language and executed on the GPU alongside rendering. Deterministic laws have an exact **CPU twin** and `.loftlog` replay, so locomotion and physics can be unit-tested, verified (`Held`/`Missed`/`Unknown`), and used directly for RL training.
4. **Loft Core (`crates/`):** A small Rust compiler and generic `wgpu` runner (native + WASM/WebGPU, `.loftb` bundles) backed by a five-gate verification suite (**Pictures, Speed, Load, Twin, Truth** with frozen RGBA hashes in `engines/gates.json`).

### Near-Term Ergonomics Tweaks

- **Unified CLI render profiles & native video export:** Exposing `--profile previs|realtime|cinema` and direct `.mp4` clip export in one `loft render` command (removing script glue around `loft-tools serve` + `ffmpeg`).
- **Camera & full scene import:** Extending scene import with USD geometry, cameras, and hierarchy alongside existing glTF, MaterialX, and Blender `.blend` pipelines.
- **2D motion graphics (`stdlib/mograph/`):** Pure-`stdlib` SDF typography, charts, and plate compositing (`0 LOC` in `crates/`).

---

## Philosophy: Why an Opt-In Meta-Engine?

Traditional 3D engines were designed for a world where writing graphics and solver code was slow and expensive, so they seal the hard parts (intersections, light transport, animation systems, pass scheduling) behind fixed frameworks and knobs.

Now that coding agents can write state-of-the-art math, shaders, and solvers in minutes, **lock-in is the bottleneck**—the trade-offs a framework made for everyone that you can't undo when a shot needs something faster or more specific.

Loft flips that model ([PHILOSOPHY.md](docs/PHILOSOPHY.md)):

- **Zero ceremony by default, zero ceiling when you customize.** Start with a 6-line studio or stock schedule. When you outgrow it, run `loft fork engines/realtime my_engine.loft` and edit any pass, lighting term, material lobe, or motion law directly.
- **No privileged internals.** Every stock renderer (`realtime_aaa`, `studio_pathtrace_4k`, `ref_pbrt_cycles`, `ref_filament`, `woodblock`, `spectral_caustic`) is ordinary readable code in `stdlib/` built from the exact same public pieces available to consumer scenes.
- **Composition compiles away.** The author writes small, modular functions; the compiler inlines, specializes, shares shaders per `kind`, and emits tight GPU passes.

---

## Start Reading

- **Author a scene (1 page):** [AGENT_CARD.md](AGENT_CARD.md) · [Studio Quickstart](docs/LOFT_QUICKSTART.md)
- **Materials & craft:** [Continuum Materials](docs/CONTINUUM_MATERIALS.md) · [SOTA BSDF Modules](docs/SOTA_BSDF_MODULES.md) · [Texture Craft Guide](docs/TEXTURE_CRAFT_GUIDE.md)
- **Browse standard libraries & engines:** [stdlib/INDEX.md](stdlib/INDEX.md)
- **Language & architecture:** [WHY_LOFT_LANG.md](WHY_LOFT_LANG.md) · [Meta-Engine Architecture](docs/META_ENGINE_ARCHITECTURE.md) · [v1 Spec](docs/spec/README.md)
- **Philosophy & quality gates:** [PHILOSOPHY.md](docs/PHILOSOPHY.md) · [CORE.md](CORE.md) · [GATES.md](docs/GATES.md)
- **Contributing / agents working on Loft:** [AGENTS.md](AGENTS.md)

## Repository Layout

| Directory | Contents |
| --- | --- |
| `crates/` | Core compiler, ABI, IR, parser, static checks, pass lowering, `wgpu` native/WASM runner, CLI |
| `stdlib/` | Forkable `.loft`/`.wgsl` modules: OpenPBR, Continuum & SOTA BSDFs, sculpting, meshes, botany, lighting, XPBD/motion, engines |
| `scenes/` | Runnable scenes, smoke tests, 4K cinema & real-time showcases, motion rigs (`crab`, `heron`, `boss`) |
| `tools/` | MaterialX, Blender, PBR pack, CC0, PATINA, GLSL/Shadertoy/ShaderGraph importers & verification tools |
| `engines/` | Five-gate manifest (`gates.json`) and frozen RGBA hash pins |
| `grammar/`, `docs/spec/` | Normative grammar and v1 language/ABI specification |
| `corpus/`, `tests/` | Corpus checks, gate fixtures, and mutation tests |

## Verification

`tools/check.sh full` runs corpus and grammar checks, the workspace build, native tests with all six mutants, the `wasm32` runner check, and the five GPU gates. Focused crate check: `tools/dev.sh check CRATE`. GPU gate reports write to `out/meta/gate.json`; the CLI exits nonzero on any missed gate. Details in [AGENTS.md](AGENTS.md).

## Disk Hygiene

Run `uv run python scripts/clean_out.py` (defaults to `--dry-run`; pass `--apply` to execute) to reclaim regenerable `out/` raw render buffers, scratch directories, stale frames, and unreferenced `.git/cambium` caches while preserving code, JSON/Markdown reports, and recent outputs.
