# Case 3: Parametric Worlds, Architecture & Level Kitbashing

> **Where pure `.loft` SDFs + Data Pipeline transforms genuinely beat traditional DCC pipelines.**

---

## 1. The Goal
Generate rich, playable 3D environments — ruined gothic sanctuaries, procedural castles, architectural interiors, obstacle arenas, canyon roads, modular dungeon kits — with **exact collision, zero seam cracks, infinite parametric seeds, and kilobyte-sized source files**.

## 2. Why Pure `.loft` + Pipeline Shines Here
Unlike an organic heron face, architecture and terrain obey **explicit geometric rules**: symmetry, load-bearing contact, step heights, doorway clearances, sightlines, and repeating structural rhythm. That is **exact home turf** for both analytical SDFs and LLMs.

### What the **Engine (`crates/` + `stdlib/`)** Does
- Evaluates parametric architectural SDFs (`round_box`, `plane_cut` fractures, cylindrical fluted columns, arches, stairs, bridges) at exact `L = 1.00`.
- Composites multi-scale weathering directly in shaders (`stone_bump`, `warped_fbm` moss/dampness, wet rain-puddle clearcoat, exponential `height_mist`).
- Provides **free, exact collision** from the exact same SDF used for rendering (zero mismatched physics proxy boxes!).

### What the **Data Pipeline (`loft-tools`)** Does
1. **Structural Integrity Gates (`inspect` + `clearance` + `probe` — <100 ms CPU):**
   - Verifies every pillar sits flush on its plinth (`ground_gap <= 0.005 m`) and never floats (remember our Boss Heron v3 floating pillars!).
   - Verifies player traversal corridors and doorways clear a capsule of radius `0.45 m`, height `1.90 m` along a nav-path.
   - Verifies the shadow-caster bounding radius stays tight (catching accidental `24 m` ground-plane shadow-frustum blowups like v13's `MarshGround`!).
2. **AST-Safe Layout Transforms (`snap-ground`, `auto-frame`, `set-params`):**
   - Automatically seats scattered rubble, statues, pillars, and foliage onto uneven SDF terrain heightfields by querying `probe` at each `(x, z)` and writing exact grounded `y` positions back into `.loft`.
3. **Seed & Mood Exploration (`sweep` + `sheet`):**
   - Sweeps `seed = [1, 2, 3, 4]` × `ruin_decay = [0.2, 0.5, 0.8]` in one 12-panel contact sheet (~0.4 s) to pick the strongest composition before polishing lighting.
4. **External Export When Needed (`bake-mesh` + `bake-tex`):**
   - Exports a finished parametric arena to `.glb` + 2K PBR maps if a downstream team needs it inside Unreal, Godot, or a web viewer.

## 3. Honest Limits
- **Don't push raw SDF count to 500 unbatched primitives in one `kind`:** Split static world chunks into separate `emit` rows/kinds so GPU culling (`cull_indirect`) skips off-screen structures and keeps frame times under 10 ms.
- **Ultra-dense hero foliage (e.g., 50,000 individual birch leaves):** Better handled via instanced `Surface`/card geometry or `Draw::Mesh` foliage clusters scattered by the Data Pipeline (`probe` terrain heights → emit instance table), not 50,000 SDF unions.
