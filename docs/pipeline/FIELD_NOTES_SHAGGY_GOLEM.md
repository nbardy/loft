# Field Notes: Building Real GPU Cloth, Hair, and a Spindly Shaggy Cave Golem in Loft

*Real-world engineering & look-dev notes collected while building `scenes/boss_heron_v16.loft` (3-garment shared-memory XPBD cloth, iterated through v18), `scenes/hair_groom_demo.loft` (96 XPBD guides -> 4,032 Marschner child strands, iterated through v4), and `scenes/hairy_golem.loft` (spindly hunched subterranean cave creature with 256 XPBD guides -> 9,216 shaggy Marschner fur strands, iterated through v3).*

---

## 1. What Held Up Remarkably Well (Genuine Wins)

1. **The ~10k LOC Meta-Engine Core + Generic Frame Graph (`+62 net LOC` in `crates/`):**
   - Adding only **+62 net lines** of completely generic engine capability across `crates/` (`draw(..., vertices: N)`, stock render targets `ColorHdr`/`Vis64`/`DepthBuf`/`ShadowMap`, `ShadowMap`/`ShadowSampler` reads, `read_png`, and passing `Program.compute` into `bundle::lower_program`) unlocked **live GPU cloth, hair, and full-body fur** with **zero physics, cloth, hair, or creature special-casing in Rust**.
   - Every WGSL shader (`cloth_drape.wgsl`, `hair_sim.wgsl`, `fur_sim.wgsl`, plus their `*_draw.wgsl` renderers) validated through Naga on CPU via `loft check` + `loft build` in `< 100 ms`, catching reserved-word (`meta`), type, and stride bugs before ever queuing for GPU time.
2. **Tier-1 Hybrid Physics (24 KB Shared-Memory XPBD Guides + Procedural GPU Amplification):**
   - Fitting `1,536` particles (`48×32` cloth, `96×16` hair, or `128×12` fur per workgroup) inside `24 KB` of `var<workgroup>` memory eliminated cross-workgroup races, gave us race-free Red-Black Gauss-Seidel / Follow-the-Leader projection, and enabled **120–150 warm-start settling substeps on Frame 0** (`~2–4 ms`) so single-frame `loft still` captures render physically settled drapery and fur with zero external baking pipeline.
   - **Measured Apple M4 GPU throughput (1280×720 HD):**
     - `boss_heron_v16.loft` (3 XPBD garments, `24,354` cloth verts + 5 SDF kinds + 2048px shadows + GTAO): `142–287 ms/frame` (`18.5 s` for 120-frame HD MP4!).
     - `hair_groom_demo.loft` (`96` XPBD guides → `4,032` Marschner strands / `387,072` verts + 2048px shadows): `111–217 ms/frame` (`13.9 s` for 120-frame HD MP4!).
     - `hairy_golem.loft` (`256` XPBD guides → `9,216` shaggy Marschner strands / `552,960` verts + 2 SDF kinds + 2048px shadows): `97–192 ms/frame` (`11.5 s` for 120-frame HD MP4!).
3. **`loft-tools` Single-Session DAG + `slice` + `Silhouette`/`Clay` AOVs + `diff`:**
   - One `loft-tools run` DAG rendered 21–26 steps (AOV strips + hero stills + 3 visual diff heat-maps + 4 120-frame HD MP4 clips across 3 distinct scenes) in **~74 seconds** on a single Metal device without re-initializing GPU state or recompiling unchanged scenes.
   - `loft-tools slice` immediately caught millimeter-scale SDF issues on CPU in `< 1 s` with zero GPU wait: (a) a 6 cm floating capelet collar & back-hood collision on Boss Heron v13, (b) a pinched chin and bulky lower mantle folds on `GroomBust`, and (c) confirmed `0 mm` toe-to-plinth ground contact on `CaveGolem`.
   - `loft-tools diff` (3-panel `[Before | 4× Amplified Heat-Map | After]`) + `silhouette`/`clay` AOVs made every iteration objective — instantly verifying the v16→v17 XPBD hood collapse, the v1→v2 Marschner whiteout/FTL fixes, and the v2→v3 eye-clearance & root-emergence improvements.

---

## 2. Real Shader & Physics Failure Modes Hit in the Trenches (and Exact Fixes)

These four bugs were NOT obvious from static checks — they only appeared on first GPU visual inspection and are now permanently baked into our `stdlib/physics/` defaults:

1. **Unnormalized Marschner Gaussian Whiteout (`hair_draw.wgsl`, `fur_draw.wgsl`):**
   - *Symptom:* First GPU renders of both Hair Groom and Spindly Cave Golem clipped to bleached-white cotton candy.
   - *Cause:* Our `hair_gaussian` helper peaked at `1.0` (instead of energy-conserving `1 / (β√2π)`), so multiplying by `R = 1.45`, `TRT = 0.82`, `TT = 1.35` under `3.6–6.2` directional studio/fissure lights pushed HDR luminance to `6–12` before ACES tonemapping.
   - *Fix:* Scaled `R`/`TRT`/`TT` lobes ~10× down to energy-conserving physical weights (`0.14–0.16` / `0.10–0.12` / `0.16–0.22`), immediately restoring deep glossy mahogany-chestnut hair and rich damp charcoal-peat + moss-green cave fur.
2. **Follow-the-Leader (FTL) Whip Instability & Sub-Nyquist Curl Aliasing (`hair_sim.wgsl`, `fur_sim.wgsl`, `*_draw.wgsl`):**
   - *Symptom:* Strands exploded outward in a tangled afro and showed sharp sawtooth kinks.
   - *Cause:* Two compounding math bugs: (a) `l_prev[j-1] -= corr * 0.42` injected artificial impulse momentum into FTL chains under gusty wind, and (b) procedural `micro_ang = 24 rad` across only `10–16` ribbon segments stepped `~137°/segment` (way past the Nyquist limit!), aliasing helices into jagged zig-zags.
   - *Fix:* Replaced FTL impulse coupling with overdamped projection (`l_prev[j] = mix(l_prev[j], p, 0.18..0.22)`), calmed wind magnitudes for gravity-dominated drape, and clamped procedural wave frequencies safely below Nyquist (`4.6–5.2 rad` macro, `5.8–9.5 rad` micro).
3. **`min_aa_w` Clamping Past `root_taper` (`hair_draw.wgsl`, `fur_draw.wgsl`):**
   - *Symptom:* In close-up (`hairy_golem_v2_closeup.png`, `hair_groom_v2_closeup.png`), strand roots at `s = 0` appeared as flat chopped wooden rectangles hovering above the skull.
   - *Cause:* `half_w = max(base_half_w, min_aa_w)` clamped the tapered root width right back up to the full screen-space AA floor at `s = 0`, while radial `clump_rad` lifted child roots off curved skull geometry.
   - *Fix:* Multiplied `min_aa_w` by `root_taper` (`0.14 -> 1.0` over `s = 0..0.16`) AND gently embedded `s = 0` `5–6 mm` along `-t_base`, producing seamless pointed root emergence right out of the skin.
4. **Unpinned Narrow-Skull Hood Slip (`cloth_drape.wgsl`):**
   - *Symptom:* On Boss Heron v16, the physically simulated hood slipped backwards off the narrow, smooth avian cranium onto the shoulders like a thrown-back cowl.
   - *Fix:* Added a tiny live head-tracking crown-apex tack (center ~3 particles following `rig_head_pivot`/`yaw`/`pitch`/`roll`) while leaving 99% of the temples, cheeks, brow sides, and cowl tail 100% free-draping under XPBD gravity — eliminating the old wide analytical arch and producing tight, authentic gravity creases.

---

## 3. Where Loft Tooling Struggled — Shipped Fixes & Proposed v1.1 Upgrades

### Pain Point A: `bundle::lower_program` Dropped Authored Compute Tables (**FIXED!**)
- **What happened:** `loft check` and `loft build` passed on `boss_heron_v16.loft`, yet `loft still` / `loft-tools` failed at GPU load time (`missing authored table ClothUniform`) because `bundle::lower_program` passed `&AuthoredCompute::default()`.
- **Shipped fix:** Stored `pub compute: AuthoredCompute` on `Program` and passed `&program.compute` in `bundle::lower_program`.
- **Proposed v1.1 upgrade:** Add `--validate-bundle` (or make `loft check` run `bundle::lower_program` CPU dry-run validation automatically — ~15 ms) so table/attachment wiring errors can never slip past `loft check`.

### Pain Point B: Duplicated Rig Kinematics & Colliders Between `.loft` (SDF) and `.wgsl` (XPBD)
- **What happened:** On all three scenes, we had to duplicate `idle_head_yaw/pitch/roll`, `breath`, and collider capsule/ellipsoid coordinates in both `.loft` and `.wgsl` — and nearly shipped an inverted rotation bug because `prelude.wgsl`'s `loft_rot_x`/`loft_rot_z` use `(cos·i + sin·j, cos·j - sin·i)`.
- **Proposed v1.1 upgrade:** Allow a `pass` to splice a compiled Loft function into a `{{RIG}}` or `{{COLLIDE}}` WGSL hole (reusing `emit::fn_symbol` just like `sky:`/`light:`), OR let `build { ... }` populate a typed `Collider` table directly from `.loft` so `.loft` is the single source of truth for both SDF rendering and GPU physics collision.

### Pain Point C: `loft-tools inspect` Was Blind to Shadow Casters & Authored GPU Budgets (**FIXED!**)
- **Shipped fix:** Upgraded `tools/loft-tools/src/inspect.rs` to compute `shadow_radius_m` & `shadow_mm_per_texel` strictly from `Pass::Shadow(ids)` casters and emit `gpu_table_kib`, `gpu_tables`, and `authored_passes` (entry points, vertex budgets, attachments).
- **Proposed v1.1 upgrade:** Also surface per-kind `derive_s` and `bound_evals` in `inspect` (with an optional `max_derive_s` gate) — monolithic `GroomBust` took `10.7 s` (`4,480` evals) before cleanup vs `2.33 s` + `0.44 s` when `CaveGolem` and `CavernPlinth` were split into 2 clean kinds.

### Pain Point D: No Silhouette Readability Check or Visual Iteration Diff (**FIXED!**)
- **Shipped fix:** Added the `"silhouette"` AOV channel (`aov: ["silhouette", "clay", "normal", "beauty"]`, zero extra GPU passes, reports `silhouette_fill_pct`) AND `loft-tools diff` (CLI + DAG step, outputs `mae`/`rmse`/`psnr_db`/`changed_pct` + 3-panel `[Before | 4× Heat-Map | After]` PNG).

### Pain Point E: `loft-tools slice` Only Evaluates CPU SDFs, Not GPU Physics Buffers
- **What happened:** CPU `slice` is instantaneous for SDFs (`CaveGolem`, `GroomBust`, `WardenHead`), but cannot overlay GPU-simulated `ClothNodes` / `FurGuideNodes` onto the 2D cross-section.
- **Proposed v1.1 upgrade:** Add `loft-tools slice --gpu` (read back `ClothNodes` / `HairGuideNodes` / `FurGuideNodes` after Frame 0 — only `192–288 KB`!), compute exact SDF penetration (`max_penetration_mm`, `min_clearance_mm`), and draw the settled physics curve directly over the SDF cross-section!

---

## 4. Standard Library & Tooling Additions Shipped

| Path | Role | Verified |
|---|---|---|
| `stdlib/sdf/creature.loft` | Exact `L = 1.0000` gaunt/organic creature & cavern primitives (`bony_limb`, `hunched_spine`, `rib_arch`, `clawed_digit`, `stalagmite`, `cave_mushroom`) | `loft check` + GPU rendered |
| `stdlib/physics/xpbd.loft` | Shared pure-Loft XPBD primitives (capsule/ellipsoid/torus colliders, asymmetric distance, LRA tether, FTL step, curl wind, clumping, Catmull-Rom) | `loft check` verified |
| `stdlib/physics/cloth.{loft, _drape.wgsl, _draw.wgsl}` | Shared-memory Red-Black Gauss-Seidel XPBD multi-garment cloth (`48×32`, 150 warm-start substeps, `ShadowMap` + `ColorHdr`/`Vis64`/`DepthBuf` + AOVs) | `boss_heron_v16` (v18) stills + HD MP4s |
| `stdlib/physics/hair.{loft, _sim.wgsl, _draw.wgsl}` | Two-tier GPU hair groom (`96` XPBD guides → `4,032` Catmull-Rom Marschner `R`/`TRT`/`TT` strands / `387k` verts) | `hair_groom_demo` (v4) stills + HD MP4 |
| `stdlib/physics/fur.{loft, _sim.wgsl, _draw.wgsl}` | Multi-workgroup full-body shaggy pelt (`256` XPBD guides → `9,216` mossy Marschner strands / `553k` verts) | `hairy_golem` (v3) stills + HD MP4 |
| `tools/loft-tools/src/{inspect.rs, render.rs, diff.rs, main.rs}` | Shadow-caster `inspect` + GPU table/pass budgets, `silhouette` AOV channel, and `loft-tools diff` 3-panel heat-map tool | Built, linted (0 warnings), used in DAGs |
