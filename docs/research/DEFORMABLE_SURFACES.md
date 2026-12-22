# How the saddle should take weight

22 December 2026 · Loft at `f6b28df9` · [Standing rider](../../scenes/fired_hearth/NORTH_STAR.md) · [Try the cross-section](../../scenes/fired_hearth/review/satin/index.html#pad) · [Bram study](../../scenes/bram/README.md)

**Spend the next shot on one planted step, one load transfer and one release.** Pin the tree to the moving back. Watch the felt squeeze sideways past the nearer girth, the free hem arrive late, and the leather stay taut over the changing surface. Keep the rider's boots planted and the existing gait. Compare the same beat in side light, silhouette and close-up. One motion cache should drive all three views.

The physical distinction matters. A strap resists lengthening. A thick pad can lose thickness and recover slowly. A loose panel can buckle, slide, double back and touch itself. A single thin cloth model cannot express all three economically. Start with a constrained thickness field for the pad, two connected rails for each girth and a small free panel at the hem. Save learned optimization for the panel where it can be measured.

## Mounted stride results

[Play the synchronized review](../../scenes/fired_hearth/review/stride/index.html). The first implementation takes advantage of the repeating drive in `onDeck`. The proposed grid and contact cache below remain a plan for motion that can change or stop. For a steady walk we can solve the equilibrium cycle directly, so a seek, a shutter sample and the shadow pass see the same state. No extra passes, buffers, neural weights or pre-roll are needed. Evaluating the response adds arithmetic to field queries. Its Metal cost has not been measured.

[The shared function](../../stdlib/motion/springs.loft) solves two equal unit masses driven harmonically on the first coordinate. Given a complex acceleration F at angular frequency ω, solve

```text
(K − ω² I + i ω C) X = (F, 0)
```

The instantaneous displacements are the real components. The [force-balance test](../../tests/queue8_motion.rs) substitutes the answer into the time-domain equations at peak and quarter period. [The scene](../../scenes/fired_hearth/colossal_rhino_deck.loft) uses this twice.

- The forward and aft loads use the deck's heave and pitch, plus opposing authored rider transfer. For each girth the displacement d from 45 mm preload and the raised shoulder y have potential per unit mass `(850 d² + 408 (y − 0.68 d)²)/2`. Damping rates are 33 and 20 per second. At 1.94 m per one-second stride the two load cycles give ω = 4π. The predicted shoulder lag is `atan2(20ω, 408 − ω²)/ω` or 62.7 ms. The strap, roller and frame share one displaced bed. The existing rigid tree gap still governs the upper pad.
- The hanging portion has springs of 490 and 560 per second squared. The lower section follows the upper one. The relative displacement approaches a 70 mm travel limit smoothly, with zero travel in the pinned centre of each band. Piping and plumes follow the hem. The [woven surface](../../scenes/fired_hearth/standing_rider_finish.wgsl) uses the same shifted arc as the stitched field and attenuates fine fuzz under compression.

**Measured on the CPU translation of the compiled shaders.** The reference take covers 120 ticks at 1.94 m per stride. The 24 delivered poses use every fifth tick. Lengths below are field measurements. Stiffness, transfer and damping are art settings without material calibration.

| Probe | Result |
| --- | --- |
| Constant strap bed outside the tree, front and rear | Front thickness 55.24–100.76 mm, rear 71.77–84.23 mm. The front peak was tick 14 and the corresponding bulge peaked at tick 22. Both lags were eight ticks, within one tick of prediction. |
| 65 × 16 samples at 121 phases for stride lengths 1.94, 3.22 and 4.50 m | Maximum slip 55.84 mm, zero in the pinned core. Largest displacement difference between phase 0 and 1 was under 0.0001 mm. |
| Both sides at 24 poses | The saddle covered all 27,048 interior hide samples. No empty path above 0.1 mm in 8,208 sampled paths between the hide and tree, with 11 samples per path. Minimum sampled tree-to-hide field distance 36.29 mm. These are discrete tests and give no swept collision guarantee. |
| 129 near-side samples at 2.19 m arc × 120 ticks | With `pad_motion=0` the prior archived shader and current thickness agreed within 0.001 mm. With it enabled the RMS change was 10.85 mm and the largest local change was 42.28 mm. |

The rendered difference reads most clearly in the gold trim and the small folds flanking the forward strap. The full-body silhouette changes little. Next, hold the gait after a hard braking step and compare the periodic version to a stateful release. That test will expose the value of time integration, friction and a flexible strap. The current buckle follows a prescribed band chart. It cannot slide, shear independently or pull the rider off balance. There is no self-colliding cloth mesh in this take.

## What came over from the character branch

`feature/loft-characters` through `b13fd8bf` entered main in `f6b28df9`. Both feature commits are ancestors. The branch already supplies the most expensive part of a neural experiment. See the [character team's research](../CHARACTER_RESEARCH.md) and [design](../CHARACTERS.md).

| Use now | What to change for the rhino |
| --- | --- |
| [Bram's CPU bake](../../tools/loft-verify/mhr/scarf.py) predicts motion, tries two updates, accepts a lower energy, then enforces length and a simple seated coat boundary. | Replace the static proxy with moving hide and strap surfaces. Use relative contact velocity. Keep metres internally. Bram's exported positions are in cm. |
| [Bram's schedule](../../scenes/bram/main.loft) shares 96 cached scarf poses between the light and camera. The table is 96 × 189 × 16 = 290,304 bytes. | Share a time sample across silhouette, light, camera and material evaluation. Interpolate between samples and project against bounds again. Bram selects the nearest 30 Hz pose. |
| [NeDO in Loft](../../stdlib/physics/nedo.loft) runs encode, graph aggregation and direction/scale heads. It has 113,574 f32 weights, 189 vertices, nine input channels, up to eight neighbours and one global control row. | First test a 21 × 9 free hem so the net is unchanged. Independent panels need independent pooling. Larger or irregular meshes require new addressing, adjacency and reductions. |
| [Curve attachment and coverage](../../stdlib/groom/curve.wgsl) and [animated glTF](../../extras/loft-gltf/CHARACTER.md) | Attach tassels to a moving local frame. For implicit hide, transport a tangent along a rest-space curve. Use triangle barycentrics on meshed pieces. Feather vanes still need their own geometry and optics. Keep human-specific face and skin models outside the animal rig. |

[Bram's network audit](../../scenes/bram/cloth.loft) tests inference separately. The branch reports a CPU comparison at three ticks. The displayed scarf is baked. Generating features, computing energies, enforcing contact and maintaining history still happen on the CPU. No live neural cloth loop runs on the mounted rhino.

## What the experiments tell us

**NeDO mattered more for motion than for stretch.** At eight iterations, adding learned proposals took the free tip's Z excursion from 3.94 to 29.31 mm. Maximum strain fell just 0.21 percentage points. Of 1,536 choices, 1,101 accepted a learned update. Both stock runs reproduced the stored positions byte for byte. All cases reported zero penetration against the simple coat proxy.

| CPU scarf run | Peak absolute strain | Tip Z span, mm | RMS vs 512, mm | Worst vs 512, mm |
| --- | ---: | ---: | ---: | ---: |
| Conventional 8 | 6.37% | 3.94 | 13.01 | 33.56 |
| **Hybrid 8** | **6.16%** | **29.31** | **6.56** | **36.55** |
| Conventional 16 | 8.66% | Rejected | — | — |
| Conventional 32 | 8.81% | Rejected | — | — |
| Conventional 64 | 7.84% | 20.97 | 7.64 | 30.35 |
| Conventional 128 | 6.61% | 25.43 | 5.18 | 22.40 |
| Conventional 256 | 7.12% | 32.18 | 2.07 | 10.53 |
| Conventional 512 | 7.67% | 37.86 | Reference | Reference |

**Interpretation.** The hybrid roughly halves RMS deviation from the 512-step take at equal outer iteration count versus conventional eight, yet has a worse single largest deviation. Conventional 128 already beats hybrid eight on both trajectory measures. The 256 and 512 runs still differ by 2.07 mm RMS. Treat 512 as a sensitivity comparison. Convergence, real cloth accuracy and speedup remain unproven. Each hybrid iteration does additional work.

**Method.** CPU, PyTorch 2.16.0, one thread. In scratch copies of [scarf.py](../../tools/loft-verify/mhr/scarf.py) vary only the conventional outer loop count from 8 through 512 by doubling. Keep the 12 local/global projections, wind, damping, anchors and 192 ticks at 60 Hz fixed. Record the existing 8% strain gate failures before export. For successful exports compare Euclidean distance over 96 × 180 moving vertices at matching times, converting cm to mm. Tip is the centre vertex of the last row. Peak strain uses every tick. A better next test would also compare residuals at identical starting states, before trajectories diverge.

The [pad solver](../../scenes/fired_hearth/review/satin/pad.js) is a separate equilibrium experiment. It has 65 samples over 2.04 m at 31.875 mm spacing. Girth centres are at ±415 mm. At 45 mm indentation the 123 mm unloaded section is 78 mm under each strap. Its quadratic energy penalizes displacement, second differences and the mean displacement over 13 neighbours. Bounds enforce clearance and painted travel around the compressed carrier. A pinned point moves with that carrier.

Rerunning [the table check](../../tools/loft-verify/saddle-pad.cjs) gave 90,090 point comparisons per map. The 37,570-byte table had 0.057 mm RMS and 1.383 mm worst error on the default map, 0.039 and 1.395 mm on the painted map. Those are interpolation errors against the static solve. They say nothing about physical calibration, hysteresis or the mounted shot. The original [blanket](../../scenes/fired_hearth/colossal_rhino_deck.loft) made folds procedurally from pose, gap and slip.

## Papers worth implementing, in order of fit

| Question | Strongest starting point | Transfer to Loft |
| --- | --- | --- |
| How do we keep soft constraints consistent as we change the timestep? | [XPBD](https://mmacklin.com/xpbd.pdf) and [Small Steps](https://mmacklin.com/smallsteps.pdf) | Store the multiplier through iterations within a substep. Compare smaller substeps at equal constraint work. [Discrete Shells](https://multires-1.cms.caltech.edu/pubs/ds.pdf) supplies a rest curvature model for shaped leather. |
| How do we stop the smooth carved valleys? | [Dynamic Wrinkling on Coarsely Meshed Cloth](https://doi.org/10.1111/cgf.70564) and [Mechanics-Aware Modeling of Cloth Appearance](https://arxiv.org/abs/1904.11116) | Couple coarse compression to wrinkle amplitude and frequency. Carry phase in material coordinates. Use geometry for silhouette and actual overlapping lips. The yarn paper motivates mapping strain to shading. A first one-way detail pass would implement only part of this. |
| Where does learning pay? | [Neural Deformable Optimizer](https://zhoujingyu.com/nedo/) and [its experiments](https://zhoujingyu.com/nedo.pdf#page=18) | Keep the energy, pins, friction and collision tests visible. Try a learned direction and step. The paper reports 64.98 effective fps for a two-layer case at 300 Hz and five iterations on an RTX 4090. Its breakdancing case needed more iterations. This is a simulation rate for a particular workload. It gives no Mac rendering budget. |
| Which learned models address layers or general motion? | [HOOD](https://arxiv.org/abs/2212.07242), [ContourCraft](https://arxiv.org/abs/2405.09522) and [ClothTransformer](https://arxiv.org/abs/2605.27852) | HOOD is a useful multiscale graph baseline. ContourCraft targets intersections and untangling in layered clothing. ClothTransformer explores autoregressive latent dynamics. None of these results establish calibrated recovery of compressed saddle felt. |
| Can we add cheap fine folds after the solve? | [Neural Garment Dynamic Super-Resolution](https://arxiv.org/abs/2412.06285) | Best learned detail experiment after coarse contact works. Train or evaluate residual geometry on held-out turns and load reversals. Clamp detail at contacts. Reject flicker, silhouette crawl and volume loss. |
| What should we compare contact against? | [Vertex Block Descent](https://www.cemyuksel.com/research/papers/vbd-siggraph2024.pdf), [C-IPC](https://ipc-sim.github.io/C-IPC/) and [DAT](https://ankachan.github.io/Projects/DAT/) | VBD is a conventional iterative baseline. C-IPC is a useful high-quality offline reference for strained sheets. Study collision-aware displacement truncation when fast sliding defeats endpoint projection. A learned optimizer alone gives no collision guarantee. |

## Which libraries to borrow from

**Keep Loft's port. Fork none for this shot.** Match a small numerical kernel against a pinned upstream revision when the weights or output convention depend on it. Keep an independent CPU comparison and record the asset digest and licence. A repository licence alone does not settle distribution of checkpoints or datasets.

- [Official NeDO](https://github.com/zhojyu/nedo) is the reference for graph features, ordering, normalization, history and scale. Keep the CUDA/Warp stack outside the runtime. Compare [NeDO-Web-Sim](https://github.com/scottstts/NeDO-Web-Sim) and [three-drape](https://github.com/serdarozturk/three-drape) for WebGPU buffer layouts and collision search before writing new kernels. A second network port adds little.
- [Newton](https://github.com/newton-physics/newton) has the most useful model/state/solver separation. Study its [VBD](https://newton-physics.github.io/newton/latest/solvers/vbd.html) and [Style3D](https://newton-physics.github.io/newton/latest/solvers/style3d.html) backends. [PositionBasedDynamics](https://github.com/InteractiveComputerGraphics/PositionBasedDynamics) is a smaller constraints reference. Use [IPC Toolkit](https://github.com/ipc-sim/ipc-toolkit) for offline proximity and continuous collision checks on selected frames.
- Copy the authoring principle of [Chaos max-distance maps](https://dev.epicgames.com/documentation/unreal-engine/API/Plugins/ChaosClothAssetEngine/FClothEngineTools/GetMaxDistanceWeightMap) and [Vellum constraints](https://www.sidefx.com/docs/houdini/nodes/sop/vellumconstraints.html) plus [Vellum IO](https://www.sidefx.com/docs/houdini/nodes/sop/vellumio.html). Paint travel, stiffness and friction independently. Save enough constraint state to resume. The public [Unreal NeDO integration](https://github.com/e-choness/unreal-nedo) is a related reference. Its identity with the cited UE 5.8 MetaCloth project is unverified.

## How far Loft already goes

The existing [v2.1 schedule](../spec_cards/schedule.md) has modular kernels, table aliases, repeated passes, dirty triggers, external tables, ping-pong state and indirect dispatch. [Salt Maw](../../scenes/salt_maw/story.loft) shows repeated physics passes. The [runner](../../crates/loft-runner/src/frame.rs) and [native motion path](../../crates/loft-native/src/motion.rs) provide useful stepping and restore machinery. Use Loft for dataflow, contact geometry and material functions. Keep workgroup synchronization and neighbour reductions in bounded WGSL kernels.

Offline checks and 320 × 180 WebGPU baseline package builds passed for cloth_physics_demo, frontier_volfield_cloth, hero_astra62, fired_hearth/standing_rider, bake_load_fixture, bram/cloth and bram/main (3, 13, 20, 32, 5, 4 and 10 passes respectively). These checks cover compilation and scheduling. They do not execute a device or establish deterministic simulation.

**Fix before reusing the existing cloth paths**

1. [Field cloth](../../stdlib/field/vol_cloth.wgsl) and [custom field cloth](../../stdlib/field/vol_cloth_custom.wgsl) share a diagonal write hazard. On a 24 × 20 grid, cell 0 updates (0,25) while cell 24 updates (25,48) in the same parity phase. Both can write free node 25. Enumerating endpoint owners gives 432 and 396 shared nodes for even and odd x. Separate the two diagonal orientations with uniform barriers for each parity. Recounting gives zero overlaps. Add a regression for that indexing before comparing GPU hashes. This review leaves both shaders unchanged.
2. Both consume a sculpted field. Separate layers sampling that field still need mutual contact. After initialization each dispatch advances 8 × 8 ms or 8 × 7.8 ms. A 60 Hz render interval is 16.67 ms. Drive the physical clock explicitly.
3. [Garment drape](../../stdlib/physics/cloth_drape.wgsl) declares 1,536 shared vec4 values, 24,576 bytes against the [16 KiB baseline](https://www.w3.org/TR/webgpu/#limits). Provide a smaller tile or storage path. A package build can succeed before device validation.
4. [Constraint helpers](../../stdlib/physics/xpbd.loft) cover tethers, capsule contact, friction and distance corrections. The distance correction lacks accumulated multipliers. For compliance α, substep h, inverse masses w and constraint C use a per-constraint λ, initialized to zero at the start of a substep. With a nonnegative gap constraint clamp the **updated** λ at zero and apply only the difference.

```text
a = α / h²
Δλ = (−C − a λ) / (Σᵢ wᵢ |∇ᵢC|² + a)
λ' = λ + Δλ                 equality
λ' = max(0, λ + Δλ)         contact
Δxᵢ = wᵢ ∇ᵢC (λ' − λ)
```

## First mounted experiment

**Our proposed reduction** uses the stable coordinates already present on the deck. Follow 16 arc stations across the pad, each with 65 longitudinal samples. Store displacement d from unloaded felt along the moving normal. A single height per point cannot represent an overhang. Hand the free edge to a meshed strip where folds need to double back.

1. **Bake the drive.** Sample the existing gait, hide, rider load and deck at 120 Hz. Record the moving base, normal, surface velocity and strap clearance in metres. Test a hold, abrupt load, release and asymmetric stride. Keep a fixed root ID and material coordinate per sample.
2. **Compress and recover.** Start with the cross-section energy U and add a squared difference between adjacent arc stations. For each tick minimize the following over feasible thickness and painted travel. M is lumped mass, B is damping relative to the moving base, and a is external acceleration relative to that base. Use consistent SI coefficients. The sketch's dimensionless weights need calibration.

```text
p = d₀ + h v₀ + h² a
E(d) = ½ (d−p)ᵀ M (d−p) / h² + ½ (d−d₀)ᵀ B (d−d₀) / h + U(d)
v = (d−d₀) / h
```

   Use bounded sweeps with the previous solution as a starting point. Flag contradictory bounds. Use contact reaction per area as a pressure estimate after calibration. Fit stiffness from indentation under known loads and damping from release footage. Until then, label these as art controls.
3. **Couple the girth.** Solve both rails, width ties, rest curvature, pins and unilateral contact. Exchange pad and strap reactions within the same tick. Constrain tangential impulse by μ times normal impulse in the moving frame. Keep [rod mechanics](../../stdlib/motion/cosserat.loft) for reins. Test drag, stick, slip and reversal with the same load.
4. **Render once per sample.** Publish the solved tables before `cast_hide` in [the studio](../../scenes/fired_hearth/colossal_rhino_studio.loft). Thread them through both `cast_hide` and `sculpt`. Replace the blanket's low-frequency fullness once. Preserve seams, hem trim, casting clearance and authored rest asymmetry. Bound displacement gradients for conservative field tracing. Never run a solver per traced ray.
5. **Let motion change the surface.** Compute in-plane strain from rest and deformed panel tangents, bend from adjacent normals and slip from relative travel. Align crests across the compressive direction. Keep fibre and grain coordinates on the rest chart. Pressure can flatten nap temporarily. Accumulated rubbing can burnish [leather](../../stdlib/materials/continuum_leather.loft). Check [woven cloth](../../stdlib/materials/woven_cloth.loft) at the same lamp angles. Thickness alone cannot determine tangential strain or permanent wear.

### Bake, replay and resume

```text
rest mesh + maps + driven motion → contact samples → fixed substeps → solved state
                                                        ↓
                                      interpolate and recheck clearance
                                         ↙             ↓             ↘
                                   shadow depth    camera depth    material inputs
```

One 16 × 65 signed 16-bit height field costs 2,080 bytes per tick, or 2,496,000 bytes for ten seconds at 120 Hz. At 0.01 mm per unit it covers ±327.67 mm with at most 0.005 mm rounding error in range. Check overflow. This excludes panel positions, rails, materials and restart data.

- **Playback** needs sampled geometry and any history-dependent appearance. Generate once, reuse on camera, lamp and sample-count changes. A shutter sample must never advance the world. Version by rest geometry, dependencies, topology, units, maps, solver, step, input motion and weights.
- **Resume** needs the tick, positions, velocities, moving contacts, retained friction and constraint state, history, seeds and table parity. The current checkpoint path restores one declared state table. Pack the first experiment into one table. If several consumers need it, add coordinated snapshot and restore of a declared table set to the generic runner. Verify seek against uninterrupted replay.
- **Library boundary** keeps maps, constraints, contact queries, state sampling and strain extraction reusable. Leave the tree, girth cuts, gait and standing load in Fired Hearth. Add general graph operations only after a second case exposes the same limitation. Larger panels will need stable adjacency, segmented reductions, broad phase, collision pairs with capacity checks and multi-dispatch synchronization. No creature-specific compiler change is indicated.

### Proposed acceptance criteria

| Run | Pass condition before scaling up |
| --- | --- |
| Static section and hold | Preserve the 45 mm indentation fixture within 1.5 mm at the strap centres. No travel-bound violations. A hold settles without drift. |
| Ten strides and abrupt unload | Maximum sampled penetration ≤1 mm and attachment error ≤0.5 mm. No cumulative walking of pins. Report peak rail strain, hem lag and recovery time. Check swept contacts separately. |
| Same take at 24, 30 and 60 fps | Identical state hashes at common simulation ticks on the same deterministic backend, including seek and shutter resampling. Inspect for daylight under the tree and detached shadows. |
| Conventional vs hybrid hem | Compare eight-step variants and a converged conventional reference on identical drives. Score projected residual, strain, contact, phase lag and tip travel. Measure total bake cost or exclusive GPU p95 at matched error, including features, transfers and contact. Keep the learned pass only if it earns its cost. |

The first review above shows the mounted loop, measured thickness and relative travel. A pressure readout needs calibrated contact forces. Keep that distinction in the next cutaway.
