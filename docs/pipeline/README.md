# Loft: Engine & Data Pipeline Architecture

This directory documents the practical division between **the Loft Engine** (real-time GPU execution, compilation, and simulation) and **the Loft Data Pipeline** (offline and interactive inspection, visualization, baking, and AST-safe manipulation tooling).

Where [`docs/PHILOSOPHY.md`](../PHILOSOPHY.md) defines Loft's core language and meta-engine stance, this folder focuses on **how real 3D assets, scenes, simulations, and films actually get built iteratively** — by human artists, by LLM agents, and by both working together — without over-hyping what pure code or LLMs can do alone.

## Contents

- **[`PHILOSOPHY.md`](PHILOSOPHY.md)** — Engine vs. Data Pipeline: what we learned in practice (v1–v13 Boss Heron & VIR Racing post-mortem), when to use the Engine vs. the Pipeline vs. Blender/3D-gen, how they compose cleanly, and a realistic assessment of where LLMs excel and where they still struggle in 3D.
- **[`CODE_VS_DATA.md`](CODE_VS_DATA.md)** — What belongs in `.loft` code vs. data files, how to export files and edit them without losing work on re-runs (`.gen.loft` + authored layers, non-destructive FFD cages / paint masks / sculpt deltas, AST-targeted micro-patches, content-addressed provenance), and when to bake down vs. lift up.
- **[`EXPORT_AND_INTEROP.md`](EXPORT_AND_INTEROP.md)** — Complete catalog of exportable files (`.gen.loft`, `.glb`, `.cage.json`, `.usda`, 2K PBR texture packs, UV templates, 2D blueprint slices, cloth rest caches, RL rollout datasets, interactive `trail.html`) and how they round-trip with Blender, 2D painters, diffusion models, and downstream engines.
- **[`TOOL_SPEC.md`](TOOL_SPEC.md)** — Concrete architecture for `tools/loft-tools/` (`loft tool <name>` and `loft tool run <graph.json>`): the 4 tool classes (Analyze, Capture, Transform `.loft`, Asset/Bake I/O), CPU fail-fast gates, atomic `loft check` safety, and build order / YAGNI boundaries.
- **[`IDEAS_AND_RESEARCH.md`](IDEAS_AND_RESEARCH.md)** — Deep cuts & ambitious tooling ideas rated honestly by leverage vs. complexity (editable `4×4×4` FFD cages over SDFs, per-part semantic `@part` exposure/occlusion gates, differentiable `loft tool fit`, UV paint-over / ControlNet bridge, named pipeline presets, minimal `--hud` click-to-pick) plus explicit traps to avoid.
- **Real-World Use Cases (`cases/`)**:
  1. [`cases/01_hero_character_vfx.md`](cases/01_hero_character_vfx.md) — AAA / Film VFX Hero Character (grounded in our actual v1–v13 Cloaked Heron Boss iterations)
  2. [`cases/02_racing_sim_and_rl.md`](cases/02_racing_sim_and_rl.md) — Digital-Twin Simulation & RL Training (VIR Autonomous Racing, `.glb` + telemetry + RT mirrors + headless speed)
  3. [`cases/03_procedural_worlds_and_architecture.md`](cases/03_procedural_worlds_and_architecture.md) — Parametric Architecture, Arenas & Worlds (where pure SDF + pipeline transforms beat traditional DCCs)
  4. [`cases/04_stylized_lookdev_and_custom_renderers.md`](cases/04_stylized_lookdev_and_custom_renderers.md) — Non-Photoreal & Stylized Cinema (Woodblock, Anime, Custom Renderers)
  5. [`cases/05_blender_artist_and_llm_coauthoring.md`](cases/05_blender_artist_and_llm_coauthoring.md) — Human Blender Artist + LLM Co-Authoring Round-Trip
