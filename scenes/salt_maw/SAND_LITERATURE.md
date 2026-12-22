# How a dune breaks

Salt Maw · Research review · 22 December 2026 · Keel at `0a2206cd`

**Keep Keel as the movement target. Test the bank in a box before building a bigger desert.** The first question is whether a loaded ridge can push sand backward while the jaw stays steady. The second is whether the unsupported crest breaks into falling pieces. A good solver must answer both before we spend time shading individual grains.

[Watch Keel](../../out/sandworm_atlas/keel.html) · [Matched comparison](../../out/sandworm_atlas/keel/both.mp4) · [Source settings](keel.json) · [Motion and volume records](../../out/sandworm_atlas/keel/meter/checks.json)

## 01 · What Loft already does

![Four frames of emergence above four frames of reentry](../../out/sandworm_atlas/keel/sand.webp)

These are archived renders and measurements. I reviewed the implementation and recomputed the scale estimates below. The proposed experiments have no results yet.

| Take | Peak turn magnitude | Swept volume | Launched volume |
|---|---:|---:|---:|
| Slipstream | 105 rpm | 39,491 m³ | 8,495 m³ |
| Keel, zero starts | 0 rpm | 5,426 m³ | 1,563 m³ |
| Keel, left-handed | 7.99 rpm | 5,254 m³ | 1,486 m³ |
| Keel, right-handed | 7.99 rpm | 5,298 m³ | 1,479 m³ |
| Keel, shorter lead | 11.99 rpm | 6,063 m³ | 1,990 m³ |

Sources are the [Slipstream](../../out/sandworm_atlas/glide/meter/checks.json) and [Keel](../../out/sandworm_atlas/keel/meter/checks.json) Fossil and control rows. Volumes are accumulated model outputs. The same material can move more than once. Several settings changed between films. Even the zero-start control changes the ridge shape. **The present results do not establish that the ridges produce net thrust.** The zero-start version actually launches about 5% more material than the selected take. A spray volume score would reward the wrong property.

**Three different sources of stretch deserve separate tests.**

1. **Bed.** [The scene](story.loft) uses 2.4 m cells over 64 × 48 sites. [The surface](sculpt.wgsl) combines a single elevation per site, a 1.15 m pre-lift and a soft limit on displayed height. [Sampling](../../stdlib/physics/sand_patch_sample.wgsl) at half the 24 Hz clock gives 12 updates/s. At 25.2 m/s the jaw travels 2.10 m per update, nearly one cell. Filtering can soften a moving ramp but cannot open an air gap underneath it. Render bed alone with the pre-lift and height limit toggled separately.
2. **Loose material.** [The launcher](leap_spray.wgsl) distributes a volume budget over up to 147,456 packets. They receive impulses, gravity, wind and drag, then return volume at landing. They cannot support one another or form a failing arch. [The renderer](grains.wgsl) adds up to four optical flecks per visible clod and limits streaks. Check parent centroids with a closed shutter before changing fragment count.
3. **Body.** [Runout](runout.wgsl) and [the spine](leap_spine.wgsl) prescribe the path. The 192 m trunk advances at 25.2 m/s, the jaw holds its bank, and each loaded section turns about 53° per bank. The turn is keyed to distance from the openings. No torque measurement makes that decision. Render material bands on the dark trunk to reveal forward travel when the silhouette stands still.

## 02 · What the motion costs

The old 105 rpm followed directly from 25.2 × 60 / (3 × 4.8). Keel spreads its three starts over a 63 m pitch. One full turn advances 189 m **in an ideal matching groove**. The 8 rpm peak is the corresponding geometric rate. It applies only at peak contact. At a nominal 8 m radius that peak gives about 6.7 m/s of tangential speed, compared with 88 m/s for Slipstream.

**Gravity gives us a second diagnostic.** The current path uses a launch angle of 0.683 rad. A freely launched point starts at 25.2 m/s and has a horizontal speed of 19.55 m/s at the apex. The path radius there is 38.95 m. Running the same curve at constant 25.2 m/s requires 16.30 m/s² downward, about 1.66 g. Gravity contributes 9.81. The remaining 6.49 m/s² must come from internal tension or another load. The buried ends could supply tension. The current rig supplies it implicitly.

I would hold speed through the **two contacts**, give the exposed middle gravity and bending stiffness, then measure what load holds the shot together. Preserve the constant-speed take for comparison. Exact constant speed, the present arc and a passive ballistic flight cannot all hold simultaneously.

## 03 · Families of sand simulation

The material law describes how sand resists deformation. The numerical method determines how we track it. A material point can represent thousands of grains. A render grain can represent a highlight. Treating those counts as equivalent makes comparisons misleading.

| Family | What it can answer | Where it breaks down here | Baseline |
|---|---|---|---|
| Height field and slope relaxation | Where does the displaced bed settle? | One height cannot represent the roof and floor of a tunnel. | Loft [sand patch](../../stdlib/physics/sand_patch.loft) and [bed](../../stdlib/physics/sand_bed.loft) |
| Ballistic packets and a dust volume | Where do loose clumps land and how long does haze linger? | No dense contact network. | Keel, with dust hidden and visible |
| Discrete element method (DEM) | What contact forces, friction, rolling and slip occur between grains and ridges? | Contact stiffness and grain count make full-scale dry sand impractical here. Coarse grains need calibration. | [Chrono DEM-Engine](https://arxiv.org/abs/2311.04648) |
| Position-based particles (PBD or XPBD) | Can coarse frictional clumps separate, collide and pile cheaply? | Residual penetration and pile creep depend on resolution, timestep and solver effort. Check force estimates independently. | [Macklin et al. 2014](https://mmacklin.com/uppfrta_preprint.pdf) and [XPBD 2016](https://mmacklin.com/xpbd.pdf) |
| Material point method (MPM) | Can dense sand carry load, yield, shed its roof and flow past moving boundaries? | Transfer diffusion, grid alignment, friction and stress integration need tests. | [Klár et al. 2016](https://mass.math.ucdavis.edu/~jteran/papers/KGPSJT16.pdf), [Daviet & Bertails-Descoubes 2016](https://gdaviet.fr/files/mpm/mpmGranular.pdf) |
| Smoothed particle hydrodynamics (SPH) | Can a mesh-free soil model handle large deformation and failure? | Kernel support near free boundaries and stress stability add tuning. A water preset lacks soil shear strength. | [Bui et al. 2008](https://doi.org/10.1002/nag.688) |
| Hybrid regions | Can we concentrate work where the material changes state? | Conversion must conserve volume and momentum without seams, duplicate impulses or popping. | [Hybrid Grains](https://www.cs.columbia.edu/~smith/hybrid_grains/) and [multiscale earthmoving](https://arxiv.org/abs/2011.00459) |

**The first material to try is dry and cohesionless.** Confinement should increase shear resistance. Opening a gap should remove tensile stress. A Drucker–Prager yield surface is a practical starting point. A frictional contact formulation is a useful comparison if piles creep or a roof stretches. If dense flow changes systematically with shear rate, test [Jop, Forterre & Pouliquen’s inertial-number law](https://www.nature.com/articles/nature04801). Fit a second model only when a measured failure justifies the extra parameters.

**Two recent papers change the reference implementation.** [Numerical Homogenization of Sand from Grain-level Simulations, 2025](https://visualcomputing.ist.ac.at/publications/2025/HomogenizedSand/) shows how grain ensembles can inform continuum material behavior. That gives the small DEM box a second use. [Mixed Material Point Methods for Stiff Elastoplasticity, 2026](https://research.nvidia.com/labs/prl/mixed_mpm/) describes an implicit GPU approach with two-way interaction and a Newton implementation. This is a strong high-end reference. Its published hardware timings do not predict performance on this Mac.

[Hu et al. 2018](https://doi.org/10.1145/3197517.3201293) is the bridge from particle-grid transfer to moving solid boundaries. Its compatibility treatment is relevant if sand leaks across a thin lip. First test a thick closed head so geometry errors cannot masquerade as a material failure.
## 04 · Can the ridges propel it?

**Start with [Thoesen, Ramirez & Marvi, 2019](https://doi.org/10.1002/aic.16517).** They measured a submerged double helix in glass beads across three pitches and six speeds. In their 30–120 rpm range the DEM thrust estimates ran 5–20% high. Summing isolated blade contributions missed interactions in the disturbed material. Our geometry has three interrupted ridges on a thick trunk. Test a connected section alongside one isolated rib. Their numerical errors are not uncertainty bounds for our animal.

[Darbois Texier et al. 2017](https://arxiv.org/abs/1707.03305) explain how anisotropic resistance lets a rotating helix translate. The experiments motivate a handedness control. [Maladen et al. 2009](https://pubmed.ncbi.nlm.nih.gov/19608917/) show a sandfish using a traveling body wave below the surface. This suggests a second source of thrust with the head held steady. A buried lateral wave and a rotating ridge should compete in the same experiment. Neither experiment validates this scale, speed or anatomy.

For inexpensive feedback, start with [3D resistive force theory](https://arxiv.org/abs/2205.14920). Integrate forces over the loaded surface and sum moments about each local spine axis. For speed dependence, [Agarwal et al. 2021](https://arxiv.org/abs/2005.10976) describe a momentum-flux correction and a change in the effective free surface. [Katsuragi & Durian](https://www.nature.com/articles/nphys583) provide a simpler depth and speed dependent impact baseline. A plate law needs calibration against the full rib test. A recently cleared channel should load the next ridge differently from untouched sand.

Loft already has [flank integration and a sleeve model](../../stdlib/physics/screw_traction.wgsl). Keep it as the inexpensive prediction. Log net axial force, axial torque, buried area, head drag and change in granular momentum separately. At zero spin, compare signed speeds directly. Never divide by the nominal screw advance there. A driven-pass test can measure the towing force required. Only a release test with finite drive torque can show self-propulsion.

## 05 · The spine and the tail

[Discrete Elastic Rods](https://www.cs.columbia.edu/cg/rods/index.html) separates bending of the centerline from twist around it. That is the right distinction for a lip that stays down as the body turns. [Deul et al. 2018](https://doi.org/10.1111/cgf.13326) provide an efficient direct position-based treatment of stiff rods with bending and twist. [PositionBasedDynamics](https://github.com/InteractiveComputerGraphics/PositionBasedDynamics) is a useful code reference.

Loft has [XPBD constraints](../../stdlib/physics/xpbd.loft) and a [station sampler](../../stdlib/motion/burrow.wgsl). Keep the skin attachment. Compare a gravity-driven, nearly inextensible centerline with an orientation-bearing rod. Apply drive only to buried sections, allow released sections to coast, and let the tail lose support one segment at a time. At 8 m radius and 39 m bend radius the thickness matters. Check inside compression, outer plate spacing and lip intersections even if the centerline length is perfect.

## 06 · The missing billows

[Open the original tunnel](../../out/sandworm_atlas/wind.html) · [Four moving wakes](../../out/sandworm_atlas/flow-lab/cones.mp4) · [Earlier eruption comparison](../../out/sandworm_atlas/flow-lab/eruption.mp4)

![Fibre and Roll above Pockets and Combined](../../out/sandworm_atlas/spindrift/side.webp)

The [bronze cone](cone.loft) is the isolated flow study I located. [Fibre](fibre.wgsl) transports texture along wandering strands. [Roll](collar.wgsl) curls the rim under. [Pockets](cells.wgsl) opens cavities between eddies. The [combined field](turbulence.wgsl) deforms the coordinates before applying the strand pattern. Compare the hollow center and the shadows cast across the next fold.

**What survived the transfer?** [The tunnel](aerosol.wgsl) evaluates the volumetric field around the entire test body. In [the desert pass](lift_dust.wgsl), the shader first samples existing airborne mass. If it is nearly zero, the shader immediately returns zero. The same noise can shape a cloud there but cannot push its boundary out into clear air. The field is recalculated from the current source. The additional shaft-following pattern gets a 0.12 blend in Keel. That value is a mix of patterns, not a fraction of simulated sand. Slipstream used 0.66 and a wake opacity of 3.0. Keel uses 1.9. Both use Pockets.

### Matched wake test

[View full board](../../out/sandworm_atlas/keel/wake-test.webp) · Columns from left to right are the released Keel, Combined alone, and Combined with stronger settings. The four rows run from launch through burial.

![Matched renders of the three configurations](../../out/sandworm_atlas/keel/wake-test.webp)

I rendered 40 new 1280 × 640 stills using [the existing Loft capture tool](../../tools/loft-verify/salt_maw/negative.py). The [wake plan](../../out/sandworm_atlas/tmp/keelwake/input.json) covers Pockets, the disabled fine wake, Fibre, Roll, Combined and a Pockets replay. The [second plan](../../out/sandworm_atlas/tmp/keelwidth/input.json) tests widths 0.5 and 1.8, shaft blend 1.0 and the stronger combination. Camera, pose, exposure and sand launch settings match within each row. Replayed Pockets and the archived lossless frames match exactly at all four times. Apple M4, shared 48% GPU allocation, one CPU core. Observed request p95 was 561 ms for 24 images and 557 ms for 16 images. These are contended measurements.

| Frame at 24 fps | Pockets → Combined | Width 1.06 → 1.8 | Shaft mix 0.12 → 1 | Stronger combination |
|---|---:|---:|---:|---:|
| 40 · jaw appears | 804 | 1,566 | 11,297 | 11,251 |
| 62 · jaw clear | 2,325 | 174 | 15,229 | 21,529 |
| 150 · impact plume | 19,890 | 16,034 | 32,133 | 45,258 |
| 199 · after impact | 2,889 | 3,696 | 23,054 | 31,305 |

Numbers count pixels where at least one RGB channel differs from Keel by 8 or more out of 255 before WebP compression. This measures visibility of a change, not cloud area. Stronger uses model 4, shaft mix 0.8, opacity 4 and fray 0.97. It brightens the impact and adds texture over the body. **None of these settings produces a large rolling front ahead of the jaw.** In the desert, width affects the [smoothing of the seed density](diffuse_grains.wgsl). Both calls to the shared fog function in the lift pass use a fixed width of one.

### How to get the big curl

My proposed first experiment is a persistent, moving dust volume around the launch bank. Emit fines from the advancing fracture rim and exposed skin. Give them the local release velocity, entrain surrounding air, carry density forward from previous ticks, and let a slower outer roll turn over the fast sheet. Keep coarse sand ballistic. Return settling fines to the bed and track escaped mass. Do not let each new frame erase the cloud where the worm just was. Carry optical detail with the flow and use the cone's strands for the final breakup.

Compare a ring of advected vortex particles with a local velocity grid driven by the same source. A cheaper control is [Bridson et al.’s curl noise](https://doi.org/10.1145/1275808.1276435) in the moving rim frame. Curl noise provides a controllable velocity perturbation. It supplies neither dust mass nor a pressure response. For shading, [Disney’s multiscale grain rendering](https://studios.disneyresearch.com/2015/07/27/multi-scale-modeling-and-rendering-of-granular-materials/) motivates separating resolved grains from aggregate appearance.

For the first study hold total fine mass and lighting fixed. Compare the projected area above 10% dust opacity, the height and horizontal distance of the leading curl, and the time it survives after its source clears. Record dust-only transmittance, a side view and a quarter turn. As an art target try a rolling lobe one head diameter across that survives at least 0.5 s after release. Allow a brief occlusion, then recover the three lips. This is a proposed shot target, not a literature constant.

## 07 · Implementations worth running

| Baseline | Reproduce | What to borrow |
|---|---|---|
| [Blender Molecular Plus](https://github.com/u3dreal/molecular-plus) | One wedge through loose grains, self-collision enabled and bonds disabled | Rapid coarse contact study and spatial neighbor search. The add-on reports GPL-3.0-or-later and uses a compiled core. Use as a comparison tool. |
| [Chrono DEM](https://arxiv.org/abs/2311.04648) | One rib, then a multi-rib section under controlled load | Contact forces, torque, sensitivity to shape and packing. First reproduce a measured test to calibrate it. |
| [Houdini MPM](https://www.sidefx.com/docs/houdini/mpm/overview.html) | A sand crest splitting around a rigid nose | Artist-facing reference for bed failure. This review did not use a commercial seat. |
| [Newton granular example](https://github.com/newton-physics/newton/blob/main/newton/examples/mpm/example_mpm_granular.py) and [render grain example](https://github.com/newton-physics/newton/blob/main/newton/examples/mpm/example_mpm_grain_rendering.py) | Same crest with a coarse solver and fine render samples | The examples separate MPM state from the many grains used in the picture. The example files carry Apache-2.0 headers. No Mac performance assumption. |
| [Taichi Elements](https://github.com/taichi-dev/taichi_elements/blob/master/engine/mpm_solver.py) | Small transfer and stress update reference | Trace data flow through particles and grid. Verify the chosen material and boundaries. |
| Native Loft | Keep the present full shot and build one small contact comparison | [Particle sort](../../stdlib/physics/particle_sort.wgsl) and [FLIP](../../stdlib/physics/particle_flip.wgsl) demonstrate a 65,536-particle layout and transfers. A granular stress model and new boundary tests are still needed. |

Only the Loft comparisons were run here. No external solver was installed or copied. The [production interview on worm riding](https://beforesandafters.com/2025/01/02/i-still-have-red-dust-on-my-motion-base/) describes beginning with very large proxy particles to judge scale and motion before refining. It also describes accepting temporary obscuration. It does not establish which numerical solver made a particular shot.

## 08 · Experiments in order

1. **Billows first.** Use the archived Keel spray as the input. Test current, procedural curl, moving vortex rings and a small advected grid at two release strengths. Eight runs. Keep the head, LUT and camera identical. Reject a result that only darkens the same patch. Check visibility again at normal playback speed.
2. **Make the bank fail.** Reproduce a [cylindrical column collapse](https://www.ipgp.fr/~lajeunes/download/2004-pof-spreading.pdf) at two height-to-radius ratios before adding the animal. Match the reference geometry and material. Compare final runout, collapse time, rest slope and settling drift. Then drive a capsule through the bank. Compare the existing height field, frictional particles and dry MPM in section with dust disabled. Check for a detached curtain and an open void that collapses behind the body.
3. **Measure propulsion.** Tow a segment at fixed speed with the same geometry at zero and both spin signs. Test left and right hands, two burial depths and three packings. That gives 36 runs. Add a smooth segment and equal-height rings as controls. A mirrored hand and reversed spin should preserve mean axial force in a symmetric bed and reverse torque. Repeat with an extended segment to test neighboring blade interference. Log required tow power, grain momentum and the reduction in towing force relative to zero spin.
4. **Release the tail.** Compare the prescribed path, a gravity-loaded chain and a bending and twisting rod. Use identical contact timing targets. Plot centerline strain, head roll, tail acceleration, entry speed and work supplied by each actuator. Any speed controller must report its work. The body should keep moving through first contact without a second start.
5. **Join the winners.** Drive a local sand region from skin velocity and apply its measured reaction once to the rod. Keep the surrounding terrain coarse. Transfer departing material into packets and dust by mass fraction. Match the isolated force and volume traces before judging the graded shot.

A starting size for a single moving box is 32 × 24 × 24 m at 0.25 m. That is 1,179,648 cells and at most 4,718,592 material points at four per filled cell. At 96 bytes per point, just the point state is 432 MiB before grid, sorting or copies. The nose travels one cell in 9.9 ms. A half-cell motion budget already requires at least nine substeps per 24 fps frame. Use the highest relative speed and the material stability bound when choosing the actual step. Start at 0.5 m and halve it once for convergence. The current 12 Hz ledger can remain an output format.

**Decision rule.** Choose the cheapest method that passes the relevant test. If the coarse bed and a persistent dust simulation give the shot its scale, reserve MPM for close views of rupture. If the sand still stretches with the atmosphere disabled, solve dense failure next. The strongest immediate evidence points to the missing airborne volume.
