# Loft Design Docs

Living architectural notes capturing **why** Loft is built the way it is, **where** it diverges from traditional engines (Unity, Unreal, Substance, Blender), **what** actually worked in production renders, and **which commits went backwards** so neither humans nor AI agents repeat them.

## Documents

- [Crystal Palace shot study](crystal_palace/README.md) — How to test procedural modeling, reference fitting and staging against cinematic shots.
- [meta_engine.md](meta_engine.md) — Why Loft is a ~10k-LOC meta-engine instead of another monolithic engine, concrete comparisons with Unity/Unreal/Substance/Blender, real winning commits, real screw-ups and regressions, and the 6-question architectural litmus test.
- [continuum_materials.md](continuum_materials.md) — Architecture of **Loft Continuum Materials** (*"Editable surfaces from mineral grain to landscape"*): causal Macro→Meso→Micro conditioning, 3-plane 256² linear-moment basis pyramids, physical cause over noise clichés, and mandatory visual/mathematical gates.

## Rules for Adding a Design Doc

1. **Name the architectural bet.** State what Loft deliberately refuses to put into `crates/` and why.
2. **Ground every claim in real repo paths and git commits.** No abstract hand-waving — link exact files, renders, and measurements.
3. **Include an honest "Where We Went Backwards" section.** Every regression, metric-gaming trap, or failed visual experiment that taught us a lesson belongs here with its commit hash.
4. **Stay lean.** Detailed reference specifications belong in `docs/` (`docs/PHILOSOPHY.md`, `docs/META_ENGINE_ARCHITECTURE.md`, `docs/spec/`). `design_docs/` is for high-signal philosophy, trade-offs, and institutional memory.
