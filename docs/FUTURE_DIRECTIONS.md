# Loft: Future Directions & Roadmap

> Companion to [PHILOSOPHY.md](PHILOSOPHY.md) and [LOFT_QUICKSTART.md](LOFT_QUICKSTART.md). Grounded in our `v0.10` engine audit (`rework/v3-vir` @ `3803b544`) and controlled `gpt-6.2-astra` Loft vs. Free-3D empirical benchmarks.

---

## 1. North Star & Philosophy Alignment

Loft exists to be a **meta-engine** for both **Rendering** and **Motion**: an engine for writing, forking, and recursively improving engines.

- **Defend the ~10k LOC core; grow uncapped `stdlib/` meta-engines.** On `rework/v3-vir`, `crates/*/src/` currently sits at `24,512` non-test `.rs` LOC vs. our `~10k` LOC target (`PHILOSOPHY.md` §6). Every new rendering, lighting, mesh, and motion capability below keeps `crates/` delta at **0–120 LOC** (strictly generic plumbing or bug fixes) while living as ordinary, readable, forkable `.loft`/`.wgsl` modules in `stdlib/`.
- **Stylized appeal + movie-grade finish, never generic noisy hyper-realism.** Loft's artistic target is the unmistakable silhouette, bold proportion, and expressive charm of *Pixar / Studio Ghibli / Shadow of the Colossus / Arcane / FromSoftware* — paired with physically credible soft shadows, crevice ambient occlusion, multi-temperature bounce lighting, and tactile surface contrast. Lighting and geometry tools exist to **serve character appeal and focal hierarchy**, never to bury clean shapes in uniform procedural noise.
- **One shared world for render, light, and motion.** Sculpted `VolField` volumes, analytic `Traced` SDFs, procedural GPU meshes (`MeshSweeps`/`MeshSheets`), imported `.glb` assets, XPBD cloth/hair, local emissive lights, and articulated motion controllers all live in the same `@Space`, read the same typed GPU `table(...)`s, and share the same soft shadows and light transport.

---

## 2. Empirical Findings: Loft vs. Free-3D (`gpt-6.2-astra` Side-by-Side) & How Loft Wins in Fewer Tokens

To test Loft honestly without confirmation bias, we ran matched 7-step adaptive `gpt-6.2-astra` (`xhigh`) side-by-side controls on identical art briefs (*Ash-Marsh Heron Sovereign* and *Moss-Shaggy Bog Golem*): **Loft v0.10+** vs. clean-room **Free-3D** ("use any 3D stack you want; genuine 3D geometry and multi-angle cameras only").

### What Happened (Verified Data)
- **Loft v0.10+** produced real-time GPU heroes: **Heron `8.2/10`** (`16.8–21.4 ms` GPU at 768px, `131,529` output tokens / `74m 43s`) and **Golem `8.3/10`** (`60.6 ms` GPU, `177,353` output tokens / `121m 08s`), with strong hollow-orbit anatomy, real-time interactive ZBrush sculpting, and deterministic replay.
- **Free-3D** independently built a bespoke modular Python triangle-mesh generator + arm64 C++ BVH CPU raytracer (`417k–1M+` triangles) and reached **`8.3–9.1/10`** in visual finish — at **`~8.5 s/view` offline CPU** (~400× slower per frame than Loft's real-time GPU).

### Why Free-3D Scored `8.3–9.1/10` (Honest Diagnosis)
1. **Multi-light raytraced area shadows + 36–100 spp anti-aliasing:** Clean soft penumbras from every light source (dusk key, moon rim, local chest/staff lantern) with zero shadow-map aliasing.
2. **True 3D hemisphere ambient occlusion + local lantern shadows & bounce:** Instant collector-maquette resin clay depth from Frame 1, plus real warm GI bounce onto stone, bone, and wool.
3. **Unrestricted procedural triangle mesh topology:** High-resolution pleated cloth hems, fluted ruined arches, articulated limbs, and branching props built in compact parametric Python generators.
4. **Per-material 3D micro-bump relief:** Clean tangent-space stone pitting, woven wool grain, and feathered micro-barbs integrated directly in the raytracer.
5. **Zero out-of-distribution (OOD) friction:** Models already have billions of Python/C++ training tokens, whereas Loft is a brand-new language and stdlib.

### How Loft Captures Every One of Those Qualities — in Fewer Tokens & 100–400× Faster
1. **Step-0 Crusher (Shipped on `rework/v3-vir`):**
   - `stdlib/lighting/gtao_gi.loft` (`gtao_gi(0.22, 0.68, 0.25)` — `~0.94 ms` GPU Jiménez multi-horizon GTAO + bent-normal sky/ground GI).
   - **Resin-AO Clay** in `tools/loft-tools/src/render.rs` (depth-aware multi-direction horizon AO + soft studio area key so every `"clay": true` render reads like a museum maquette from Frame 1).
   - `stdlib/mesh/mesh.loft` (`MeshSweeps` & `MeshSheets` data-driven GPU procedural triangle meshes via `POST /table` & `POST /pick` — matching Free-3D's pleated drapery, fluted columns, horns, fingers, and weapons at real-time GPU speed).
   - `stdlib/engines/studio_lookdev.loft` (forkable batteries-included default look-dev schedule), 1-call `"preset": "aaa_plate"` (Front | Hero 3/4 | 90° Profile | Resin-AO Clay + auto `*_gray_thumb.png` + focal-contrast metrics), `loft-tools export --glb`, and the 1-page [LOFT_QUICKSTART.md](LOFT_QUICKSTART.md).
2. **Next — Model-Attached Local Lights & Programmatic Emissives (`stdlib/lighting/local_lights.loft`):** Real shadowed point/spot/capsule lightbars and glowing emissive bounce across `VolField`, `Traced` SDFs, and GPU meshes (§3).
3. **Next — GPU Stratified Multi-Light Studio Meta-Engine (`stdlib/engines/studio_ray.loft`):** A forkable progressive 16–64 spp multi-area-light GPU studio schedule delivering Free-3D's exact raytraced area shadows, 3D hemisphere AO, and crisp AA at **`~100 ms` GPU** instead of `~8.5 s` CPU.
4. **Eliminating the OOD Tax Permanently (`out/tinker_rollouts/`):** Every verified Loft rollout is archived into immutable Tinker-ready multimodal SFT + VLM router datasets (`raw_session.jsonl`, `tinker_sft.jsonl`, `tinker_router_sft.jsonl`, SHA-256 `manifest.json`). Open-sourcing verified rollouts lets future models train natively on Loft — and because Loft renders at `15–60 ms` GPU instead of `~8.5 s` CPU, visual RL and self-play rollouts are **100–400× cheaper** to run.

---

## 3. Model-Attached Lights, Dynamic Programmatic Emissives & Multi-Light Shadows

### Current Reality (Code-Verified Audit)
Model-attached dynamic lights (`examples/light/{lure,lantern_night}.ts`), shadowed local lamps (`examples/light/heron_lamp.ts`), and procedural light fields (`examples/light/road.ts`) existed in the pre-Rust Phase 5 TypeScript archive, but were never ported to the v0.10 real-time raster/VolField stack:

- **`PointLamp` is frozen at Stage 0 and ignored by `light:` mode:** `crates/loft-passes/src/pipeline/stage0.rs:123, 131-152` only collects `PointLamp` for `screen_pass` or `shade:` mode, and bakes positions once at compile time (impossible to attach to a swaying lantern, moving car lightbar, or animated creature).
- **Single directional `ShadowMap`:** `crates/loft-passes/src/bundle.rs:265-274` allocates one orthographic sun depth texture (`frame.light_vp`).
- **Silent compiler gap (`emit.rs:440`):** `crates/loft-check/src/world.rs` type-checks pure-`.loft` `light()` / `pick_light()` / `material()`, but `crates/loft-emit/src/emit.rs:440` has an empty `Material { .. } | Light { .. } => {}` arm.
- **Unshadowed `emit_lobe` workaround:** In raster `light:` mode, `emit_lobe` is camera-visible self-glow only; hero scenes (`boss_heron_v16.loft`, `hairy_golem.loft`) had to duplicate unshadowed point-light math inside `emit_lobe(...)` across every material and `.wgsl` layer, leaking light straight through cloaks, skulls, and stone.
- **Cross-representation isolation:** `VolField`, `MeshSweeps`/`MeshSheets`, `VolHairLocks`, and `RasterPbr` cannot query `PointLamp` or `emit_lobe` emitters.

### Exact Zero-Core-Bloat Plan (`stdlib/lighting/local_lights.loft`)
Loft already has every GPU primitive needed (`table(...)`, `target ... depth32f`, `pass`, `blend: additive`, `VolField`, `Vis64`, `DepthBuf`). We ship unified shadowed local lighting with **0 LOC required in `crates/`** (plus an optional `~35 LOC` compiler polish):

1. **Unified 64-byte `LocalLight` GPU table (`table(SceneLights, row: LocalLight, capacity: 64)`):**
   - `pos_a_radius: v4` (world position / tube endpoint A + emitter radius for soft penumbra)
   - `pos_b_reach: v4` (tube endpoint B + max attenuation reach)
   - `color_type: v4` (linear HDR intensity + type: `0=point`, `1=spot`, `2=capsule/lightbar`, `3=emissive VPL`)
   - `dir_cos_shadow: v4` (spot/hemisphere axis + packed `cos_outer` & shadow atlas tile index)
   - A lightweight `pass update_lights` (`~0.01 ms`) evaluates a scene's `fn scene_lights(t: f, idx: u) -> LocalLight` (or reads `JointPalette` / vehicle transforms) every frame so lanterns, glowing eyes, and LED lightbars stay locked to moving models.
   - A `~0.06 ms` compute pass `extract_emissive_vpls` harvests up to 16 temporally EMA-smoothed hemispherical VPLs from glowing `emit_lobe` / `VolField` emissive regions (with minimum-distance clamping to prevent fireflies), while hero lightbars use analytic **Karis representative-point capsule lights** (zero Monte Carlo noise, crisp elongated speculars).
2. **Two-Tier Soft Shadows:**
   - **Tier A (Analytic + Screen-Space):** 12–16 step IQ soft cone shadow march through `VolField` (penumbra width scaled by emitter radius) + 6-step `DepthBuf`/`Vis64` screen-space contact shadows so lashes, hair, and cloth folds cast crisp micro-shadows from local lights.
   - **Tier B (`LocalShadowAtlas`):** `target LocalShadowAtlas: depth32f 2048x2048` partitioned into `4×4` `512²` tiles (`table(LocalLightVps, capacity: 16)`) reusing existing `vol_shadow`, `mesh_sweeps_shadow`, `mesh_sheets_shadow`, `vol_hair_locks_shadow`, and `pbr_shadow` casters.
3. **Shared Accumulation + Bilateral GTAO Denoise:**
   - One shared `stdlib/lighting/eval_local_lights.wgsl` helper (with optional Pixar/Ghibli warm terminator SSS & wrapped rim per light) included by `VolField`, `MeshSweeps`/`MeshSheets`, `VolHairLocks`, and `RasterPbr`, plus an additive deferred pass for `Traced` SDFs.
   - Pair with a **3×3 edge-aware bilateral denoise pass** in `stdlib/lighting/gtao_gi.wgsl` to make 0.94 ms GTAO/GI silky-smooth at 4× macro crops.
   - *Optional ~35 LOC `crates/` polish:* wire `WorldQuery::Light`/`Material` in `crates/loft-emit/src/emit.rs:440` and allow `shade_tiles(..., light: fn)` to accept an optional 7th `p: p3@World` parameter + named `table(...)` reads.

---

## 4. The 4-Pillar Motion Meta-Engine Vision & Honest Scorecard

Loft's motion goal mirrors its rendering philosophy: replace monolithic animation state machines with a **composable, forkable `stdlib/motion/` meta-engine** where adaptive physics, expressive Disney appeal, and frontier geometric mechanics compose cleanly on any body.

### Honest Pillar-by-Pillar Scorecard (`rework/v3-vir`)

| Pillar | Status | Verified Reality & Exact Gaps |
|---|---|---|
| **1. Spore-style adaptive physics locomotion** | **65%** | One body-independent gait law (`body.loft`, `gait.loft`, `legs.loft`) compiles for 2–8 legs; 4/6/8-legged walkers (`crab`, `hexapod`, `quadruped`) pass all 5 GPU truth checks (`planted`, `margin_held`, `upright`, `no_slide`, `cadence`) with `0 mm` foot slide and 120 Hz bit-exact GPU↔CPU determinism. **Gaps:** ≤3-legged walkers (`biped`, `heron`, `tripod`) fall at mid-run reversals; flat `y = 0` ground only; hardcoded `commanded(time)` script; startup foot bunching. |
| **2. Disney-style expressive & mood motion** | **35%** | Strong standalone math exists (`mood.loft`: 10-channel `Mood`, 6 presets, `mood_prior`; `springs.loft`: damped springs, 4-link lag chain, volume-preserving `squash_stretch`, `anticipation_overshoot`, `strike_envelope`; `act.loft`). **Gaps:** zero wiring into physics gaits (`gait.loft`/`legs.loft`); `scenes/showcase/mood_springs.loft` is broken in CLI (`still`/`clip`/`render`) because `crates/loft-native/src/motion.rs:42-51` (`scalar_writes`) rejects `v4` law writes. |
| **3. Frontier Geometry / Gauge / Fiber-Bundle Motion Engine** | **0%** *(motion)* | **Not yet implemented in `stdlib/motion/`** (gauge/fiber math currently lives only in static `VolField`/hair geometry). Missing: $SE(3)$ / $SO(3)$ Lie-group pose & twist algebra, principal fiber bundle $Q = G \times B$ decomposition, Shapere–Wilczek / Marsden–Ostrowski mechanical connection $\mathcal{A}(r) = \mathbb{I}(r)^{-1}\mathbb{A}(r)$ & geometric phase $\mathcal{F} = d\mathcal{A} + [\mathcal{A}, \mathcal{A}]$ (cat-righting, recoil, limbless/serpentine propulsion), Riemannian inertia metrics $M(q)$, and $SO(3)$ Cosserat elastic rods (surpassing Spore mathematically!). |
| **4. Motion as a Forkable Meta-Engine** | **35%** | Zero hardcoded character rigs in `crates/` (clean win). **Gaps:** scalar-only readback + full-CPU-recompile-per-frame in `loft clip`; rigid fused 120 Hz `run_laws` isolated from `table`/`pass` pipelines (forcing copy-pasted `idle_head_yaw(t)` in `.wgsl`); frozen Stage-0 culling AABBs in `play`; no universal `JointPalette` skinning to drive `VolField`, `Mesh`, XPBD cloth/hair, or model-attached `SceneLights`. |

### Phased Motion Roadmap (~110 LOC `crates/` Plumbing + 0 LOC Core Thereafter)

```
Intent (live velocity / gaze / Mood / beat cues)
  ──► Planner (2-step DCM footstep + braking-step + terrain SDF/VolField contact)
  ──► Physics (SE(3) trunk + mechanical connection A(r) + XPBD / Cosserat constraints)
  ──► Expression (Mood modulation + anticipation/overshoot + per-part spring/squash mask)
  ──► Output (table(JointPalette, row: DualQuat, capacity: 256) + GPU Truth Checks)
```

- **Phase 0 — Unblock Core Plumbing (`~110 LOC` in `crates/`, 0 new keywords):**
  1. Replace scalar-only `f32` motion readback (`crates/loft-native/src/motion.rs:42-67`, `stage0.rs:98-105`) with raw multi-word `Vec<u32>` `(field_name, word_offset, word_width)` — immediately fixing `mood_springs.loft` and collapsing `Walker`'s 64 scalar columns into vectors/quaternions.
  2. Step `loft clip` incrementally on GPU (matching `play.rs`) and add a `stdlib/core/update_bounds.wgsl` pass refreshing moving `Instances` AABBs before `cull_indirect`.
  3. Allow `law`s to read `ParamsBuf` (live steering/mood inputs) and named `table(...)`s, and allow authored compute/draw passes (`vol_trace`, `mesh_*`, `cloth_drape`, `hair_sim`, `update_lights`) to bind `JointPalette`.
- **Phase 1 — Unified Composable `stdlib/motion/` Pipeline (`0 LOC` in `crates/`):**
  - Add `stdlib/motion/dcm.loft` (2-step Divergent Component of Motion planner + automatic braking-step targeting + lateral sway `d = 2a / (e^{T/τ} + 1)`) so **6/6 bodies (`crab`, `hexapod`, `quadruped`, `tripod`, `biped`, `heron`) pass all 5 truth checks** through sudden mid-stride reversals.
  - Replace hardcoded `commanded(time)` with a live `MotionIntent` table + terrain SDF/`VolField` touchdown queries for uneven slopes/stairs.
  - Wire `mood.loft` + `springs.loft` + `act.loft` directly into `Trunk`/`Leg` with per-part expression masks (so a boss holds its gaze steady while its tail, cloak, and shoulders react organically).
- **Phase 2 — Frontier Geometric & Fiber-Bundle Motion Math (`0 LOC` in `crates/`):**
  - `stdlib/motion/lie.loft`: $\text{Spin}(3) \to SO(3)$ unit quaternions, $SE(3)$ transforms & $\mathfrak{se}(3)$ twists, exact Rodrigues $\exp/\log$, adjoint $\text{Ad}_g$, and `DualQuat` skinning (replacing 2D `yaw` + 1D shear, adding bone-axis twist to IK).
  - `stdlib/motion/bundle.loft`: Principal fiber bundle $Q = G \times B$ locked inertia tensor $\mathbb{I}(r)$ & local mechanical connection $\mathcal{A}(r) = \mathbb{I}(r)^{-1}\mathbb{A}(r)$ — giving mid-air righting, heavy-limb counter-rotation recoil ($\dot{g}g^{-1} = -\mathcal{A}(r)\dot{r} + \mathbb{I}(r)^{-1}\mu$), and geometric-phase limbless/aquatic propulsion ($\mathcal{F} = d\mathcal{A} + [\mathcal{A}, \mathcal{A}]$) with zero neural training.
  - `stdlib/motion/cosserat.loft`: XPBD Cosserat $SO(3)$ elastic rods blending active Disney muscle rest-curvature $\Omega_0(s, t)$ with passive inertial follow-through for S-necks, tails, wings, and braids.
- **Phase 3 — Universal `JointPalette` Skinning (`0 LOC` in `crates/`):**
  - Standardize `table(JointPalette, row: DualQuat, capacity: 256)` as the universal motion output driving: (a) `RasterPbr` / `.glb` vertex-pull DQS skinning, (b) `VolField` inverse-pose tubular pullback $\Psi_t^{-1}(p)$ without per-frame voxel re-baking, (c) XPBD cloth/hair/fur collision & attachment, and (d) model-attached `SceneLights`!

---

## 5. Queued `gpt-6.2-astra` Implementation Pipeline (Neon Architecture & Review Gates)

Every queued item runs through our verified spec → `codex exec -s workspace-write -m gpt-6.2-astra` → Gemini 4 Neon Chief-Architect review gate:

| Queue | Initiative | Primary Deliverables | `crates/` Budget | Hard Acceptance Gate |
|---|---|---|---|---|
| **#1** | **Model-Attached Local Lights, Capsule Lightbars & Shadowed Emissives + Bilateral GTAO** | `stdlib/lighting/local_lights.loft` (`SceneLights`, `update_lights`, `extract_emissive_vpls`, `LocalShadowAtlas`, `eval_local_lights.wgsl`), 3×3 edge-aware bilateral denoise in `stdlib/lighting/gtao_gi.wgsl`, optional `emit.rs:440` + 7-arg `light:` polish | `0` LOC *(or `~35` LOC optional polish)* | Swinging lantern & glowing chest core cast real soft shadows + warm bounce across `VolField`, `MeshSheets`, `VolHairLocks`, and `Traced` SDFs with `< 2.5 ms` added GPU cost, `0%` fireflies, clean 4× macro GTAO. |
| **#2** | **GPU Multi-Light Stratified Studio Meta-Engine (`studio_ray`)** | `stdlib/engines/studio_ray.loft` + progressive stratified multi-area-light WGSL pass (16–64 spp jittered area shadows + 3D hemisphere AO + tangent bump finish) | `0` LOC | Matches Free-3D `9.0+/10` raytraced area-shadow & AO finish on a clean-room hero at `~100 ms` GPU (vs. `~8.5 s` CPU), 100% forkable in `stdlib/`, and `loft-tools serve` interactive preview compatible. |
| **#3** | **Motion Meta-Engine Phase 0–1 (Plumbing, 2-Step DCM & Mood-Wired Gaits)** | Multi-word `v4` law readback (`crates/loft-native/src/motion.rs`, `stage0.rs`), incremental GPU `clip` + `update_bounds.wgsl`, `ParamsBuf`/`table` bridge; `stdlib/motion/dcm.loft`, `MotionIntent`, terrain queries, `mood`/`springs`-wired `Trunk`/`Leg` | `~110` LOC | `mood_springs.loft` passes `loft still`/`clip`; **6/6 bodies** (`crab`, `hexapod`, `quadruped`, `tripod`, `biped`, `heron`) pass all 5 GPU truth checks through mid-stride reversals with live `Mood` blending & `0 mm` foot slide. |
| **#4** | **Motion Meta-Engine Phase 2–3 (Lie/Bundle/Cosserat & Universal `JointPalette`)** | `stdlib/motion/{lie,bundle,cosserat}.loft`, `table(JointPalette, row: DualQuat)` driving `VolField` $\Psi_t^{-1}(p)$ pullback, `Mesh` DQS, XPBD cloth/hair, and model-attached `SceneLights` | `0` LOC | Zero-angular-momentum aerial righting & serpentine geometric-phase demo verified; animated `VolField` + `MeshSheets` + `SceneLights` hero runs live with zero duplicated `.wgsl` kinematics and clean 4×2 filmstrip audit. |
