# Faithful 1-to-1 Loft v1 + Meta Render Engine Port: Reefback Titan 5-Crab Dancing Lineup

## 1. Mission & Quality Bar
Port the complete Phase-5 TypeScript **Reefback Titan 5-Crab Dancing Lineup** (`examples/bosses/crab_lineup.ts`, `examples/bosses/reefback_titan.ts`, `examples/bosses/lineup_shots.ts`, and all 37 modules under `examples/bosses/titan/` & `examples/bosses/lib/`) **faithfully 1-to-1** into modern **Loft v1** + **Meta Render Engine** (`scenes/reefback_lineup/`).

**Zero shortcuts, zero toy simplifications:**
- Every crab's **exact proportions, dimensions, angles, back architecture, face sculpture, claws, legs, and `n.ink` color palette** from `examples/bosses/titan/` MUST be ported faithfully into pure `.loft` SDFs and materials.
- Upgrade flat TS woodblock shading to **Meta Render Engine PBR** (`Vis64` + `ShadowMap` + `sun_sky` + `tonemap_aces` + `stdlib::materials::chitin` + `stdlib::textures::chitin_warp` + `stdlib::materials::bsdf::{lambert, ggx, coat, film, sss, emit_lobe, sheen}`), so every crab has wet chitin clearcoat, micro-granule bump, conformal body-warped shell/carapace/claw coordinates, realistic mortar-brick / granite cliff / urushi black lacquer / glowing paper lantern / pine foliage materials, while keeping the unmistakable **Reefback Titan** silhouettes and `n.ink` palettes!
- **0 LOC in `crates/`** — pure `.loft` in `scenes/reefback_lineup/` (plus additive helpers in `stdlib/` only if cleanly reusable).

## 2. Exact Shared Coordinate System & Module Contract
Every module under `scenes/reefback_lineup/` MUST follow the exact Reefback Titan crab-local coordinate system (`examples/bosses/titan/numbers.ts`):
- **`+x`**: forward (bow / nose, facing toward camera in the lineup!)
- **`+y`**: up from still water (`y = 0.0` is still ocean surface; `ride = 1.35`, `floor = -1.7`)
- **`+z`**: crab's right flank (camera's left in `lineup_shots.ts`, where every great fiddler/crusher claw stands on `+z`!)
- **Units**: 1 Loft unit = 1 Reefback Titan unit (`carapace: from = -1.6..5.0, width = 4.1, height = 1.25`).

### Exact `pub fn` Interface Contract (Zero-Collision Integration)
Each crab module `scenes/reefback_lineup/<name>.loft` exports TWO public functions with this exact signature so `scenes/reefback_lineup/main.loft` can compose all 5 crabs cleanly on the first merge:

```loft
pub fn <name>_sdf(
  p: v3,
  t: f,
  pose_y: f,
  lean_z: f,
  roll: f,
  yaw: f,
  claw_lift: f,
  claw_out: f,
  small_lift: f,
  slam_phase: f,
  click_phase: f
) -> f

pub fn <name>_mat(
  p: v3,
  n: rgb,
  t: f,
  pose_y: f,
  lean_z: f,
  roll: f,
  yaw: f,
  claw_lift: f,
  claw_out: f,
  small_lift: f,
  slam_phase: f,
  click_phase: f
) -> Bsdf
```

Where `<name>` is one of:
- `fiddler` -> `scenes/reefback_lineup/fiddler.loft`
- `mask` -> `scenes/reefback_lineup/mask.loft`
- `islander` -> `scenes/reefback_lineup/islander.loft`
- `bruiser` -> `scenes/reefback_lineup/bruiser.loft`
- `stilt` -> `scenes/reefback_lineup/stilt.loft`

And `stage_ocean_dance_rig` exports:
- `scenes/reefback_lineup/dance_rig.loft`: exact `120 BPM` / `64-count` (`32 s`) choreography (`PLACES` for `V`, `line`, `diagonal`, `diagonalLeft`, `solo0..4`; `dance_pose(member: u, t: f)` returning body/claw/slam/click channels; exact `GROUP.wide` & `SINGLE` cameras from `lineup_shots.ts`).
- `scenes/reefback_lineup/ocean_stage.loft`: `ocean_sdf(p: v3, t: f, slam_t: f) -> f`, `ocean_mat(p: v3, n: rgb, t: f, slam_t: f) -> Bsdf`, `sailboat_sdf(p: v3, t: f) -> f`, `sailboat_mat(p: v3, n: rgb) -> Bsdf`, and `stage_sun_sky` warm golden sunset Meta Render Engine schedule.

### Exact TS `n.ink` Palette Reference (`examples/bosses/titan/numbers.ts`)
- `black`: `[0.075, 0.07, 0.09]`, `indigo`: `[0.13, 0.20, 0.37]`, `cream`: `[0.93, 0.88, 0.75]`
- `brick`: `[0.66, 0.22, 0.13]`, `brickDark`: `[0.42, 0.12, 0.09]`
- `fiddler.brick`: `[0.34, 0.14, 0.14]`, `fiddler.brickDark`: `[0.16, 0.09, 0.11]`, `fiddler.accent`: `[0.78, 0.22, 0.12]`
- `moss`: `[0.47, 0.56, 0.24]`, `mossDeep`: `[0.20, 0.32, 0.17]`
- `stone`: `[0.70, 0.63, 0.50]`, `bark`: `[0.30, 0.20, 0.14]`, `coral`: `[0.86, 0.56, 0.46]`
- `lacquer`: `[0.14, 0.10, 0.12]`
- `straw`: `[0.86, 0.79, 0.58]`, `strawDark`: `[0.52, 0.43, 0.27]`
- `thorn`: `[0.34, 0.31, 0.20]`, `thornDark`: `[0.15, 0.13, 0.09]`
- `shrine`: `[0.80, 0.16, 0.10]`, `shrineDark`: `[0.42, 0.07, 0.06]`, `paper`: `[0.97, 0.86, 0.60]`
- `mussel`: `[0.15, 0.19, 0.31]`, `kelp`: `[0.43, 0.46, 0.17]`, `coralDeep`: `[0.80, 0.33, 0.27]`
- `maw`: `[0.25, 0.06, 0.08]`, `tongue`: `[0.70, 0.30, 0.30]`

## 3. Loft v1 Compiler & Lipschitz Soundness Rules
1. **Single-line `use` imports**: `use stdlib::materials::chitin::{carapace, limb, wet, granules}` (never split `{...}` across multiple lines).
2. **`in lo..hi` only on `param`**, never on `kind` fields; clamp dynamic inputs inside functions/traces.
3. **Keep `derived L <= 2.5` (target `1.0000`)**:
   - Feed moving joints ONLY into `capsule`, `sphere`, `ellipsoid`, or rigid rotation/translation transforms around constant-endpoint primitives (`round_cone`, `round_box`, `torus`, `capped_cylinder`, `smin`).
   - Intersect animated `trace` bodies with a finite `box_sdf` bound (`max(body_d, box_sdf(...))`).
4. **Reuse Loft stdlibs**:
   - `stdlib::materials::chitin::{carapace, limb, wet, granules}`
   - `stdlib::textures::chitin_warp::{carapace_dome_warp, spiral_shell_coords, claw_arc_warp, shell_whorl_ribs, barnacle_crust}`
   - `stdlib::materials::bsdf::{lambert, ggx, coat, film, sss, emit_lobe, sheen}`
   - `stdlib::geometry::analytic` / `shell` / `eyes` / `growth` where helpful
5. **Standalone verification harness**: Every study MUST include a small `scenes/reefback_lineup/test_<study>.loft` (Meta Render Engine `Vis64` + `ShadowMap` + `sun_sky` + `tonemap_aces`) and pass `./target/lab/loft check` with **0 errors**!

## 4. Visual Verification Rule (CPU-First, Zero GPU Stalls!)
- The host GPU queue may be saturated by long training jobs. **Do NOT hang waiting on `agent-build --gpu`.**
- Instead, build a fast Python/NumPy CPU raymarcher script inside your worktree (e.g. `scenes/reefback_lineup/preview_<name>.py`) that evaluates the **EXACT SAME SDF & PBR material equations** as your `.loft` file (zero proxy geometry!), renders a **high-res 4-panel turnaround `.webp`** (`1280x960` or `1600x900`: front hero, 3/4 hero, back architecture, animated dance/slam pose), and **visually inspect the rendered `.webp` yourself** against the TypeScript design before finishing!
- Verify every single iconic landmark reads unmistakably from both hero and close-up distances!
