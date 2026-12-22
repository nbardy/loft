# Salt Maw • Sand from first contact to final light

Second review, 22 December 2026. Sirocco at 4b966edb is the visual control. This replaces the design in 43680aeb. **Research and numerical probes only.** The current scene still runs Sirocco.

**Build the bank with a frictional continuum. Track loose sand with the same material points. Transfer only liberated fines to the air. Light every surface through that one mixture.** Use an accelerated pressure solve only after checking the corrected velocities. [Learned solvers and pressure results](SAND_SOLVERS.md) · [Reproducible scale checks](../../tools/loft-verify/salt_maw/transport_review.py)

The shot needs three different speeds in the same frame. The jaw clears the dune at full speed. A heavy curtain rolls off the shoulder and falls. A pale curling edge keeps rising after the body leaves it. These motions should separate because of contact, inertia and drag. At the next opening the roll starts at the point of impact. It must not transfer across the gap with the head.

Keep the [art direction](NORTH_STAR.md), the [camera](sirocco_front.json), the [wide take](sirocco.json), Oasis and the distance-driven motion fixed. Preserve the bright plume in the fourth reference and the uninterrupted dark underside. The [earlier review](SAND_LITERATURE.md) covers prior techniques. The acceptance sequence at the end sets the build order.

## What the four frames tell us

![Opening sequence](../../out/sandworm_atlas/sirocco/crest.webp)

| Observation | Evidence in the current graph | Decisive diagnostic |
|---|---|---|
| Regular peaks before emergence | [sculpt](sculpt.wgsl) computes a radial pulse around a fixed point, samples noise on a normalized direction, then adds lift independently of bed mass. [sand_shear](sand_shear.wgsl) separately projects a depth band toward the surface for early ticks. | Cut vertically through solid, air and loose sand. Color displaced material by its original depth. Look for an unsupported shelf or a surface with no mass. |
| Fine repeating grid on the slope | [shade](shade.wgsl) draws a sine ripple and [dunes](dunes.wgsl) adds another directional train. The second has warping already. Its filter uses the unwarped axis. | Export geometry normals, base color and filtered slopes separately. Move the camera half a pixel. A traveling beat in base color is aliasing. |
| Mottled flank and bright floating spots | [lift_dust](lift_dust.wgsl) sums a filtered particle field and independent shoulder and bank densities. [daylight](daylight.wgsl) gets coarse cloud transmission and low haze. [air](air.wgsl) also integrates the fine field. The timed veneer in shade replaces already lit color early in the shot. | Save linear surface radiance, sun visibility, eye transmission, in-scattering and grain depth for the same pixels. Follow a fixed point on the scute. Identify which term changes before attributing dark patches to it. |
| Distinct dots below the bright roll | [grains](grains.wgsl) gives parcels finite Gaussian or streak footprints. The camera inserts a grain layer at a representative depth. | Record the projected optical area, depth distribution and fraction of light carried by individual splats. Test conservation when a parcel is split into eight. |

**Quality comparison.** The original four-up film is 1536 × 864, or 768 × 432 per quadrant. Crest is 1280 × 640 with one exposure sample. These are delivery sizes. The cone has a 1/16-unit lattice, about 30 cells across its 1.85-unit core, a 0.048-unit eye step and a cumulative light sweep along every column. Sirocco expands from 0.53 to 1.08 m per fine cell, about 29 down to 14 cells across a 15.36 m trunk. Its sunlight lookup skips 1.67 cells per tap and stops after 30 taps, even inside a larger field. At the opening the relative sampling is close. Light integration, density construction and composition already differ there. A larger output alone cannot correct them. Compare [aerosol](aerosol.wgsl), [tunnel](tunnel.wgsl), [supply](supply.wgsl) and [light_dust](light_dust.wgsl).

## One inventory, several kinds of motion

Use kg, m and seconds. Store coarse and fine **solid mass** separately, including fines still trapped in settled sand. Bulk volume includes voids. A render sample never owns material. For each size class and each substep require

    M_initial + M_in = M_sleeping + M_moving + M_skin + M_air + M_out + M_swallowed.

A grain in free flight is moving. A parcel becomes airborne dust only when it gives mass to the gas grid. A particle may be drawn as a surface, a cloud or a resolved grain. Those are views of its one mass. The old [ledger](../../out/sandworm_atlas/sirocco/meter/checks.json) actually closes for launch packets. 2517.3323 m³ issued equals 2372.7864 returned plus 144.5459 outside. It says nothing about the extra visible cap or shoulder density. Retain that ledger as a regression test for Sirocco. Drop total ejected volume as a quality score.

Use stable IDs and sorted reductions. Never round a debit and credit independently. Report the residual per class plus momentum passed to the prescribed collider, air, gravity and boundaries. Use 64-bit sums in the audit. Reject overflow or an exhausted particle pool before advancing.

Each transfer has one source, destination, timestamp, mass and momentum. Deposits on the skin reduce the donor mass. No simultaneous copy in a splash emitter. Preserve exact integer debits and credits across representations. Use positive conservative floating fluxes within the air and audit their independently summed drift. A single fixed-point unit sized for dune volumes loses small dust transfers. Use separate scales and carry remainders.

## Where the previous design failed

* **Scale.** A 40 cm contact sphere occupies 6.4 pixels at the initial close aim depth. It is 19% of the 2.16 m ridge relief. Contact geometry would set the size of the bumps and voids. Refining to 20 cm takes the old estimate from 132 million to 2.11 billion pair updates per frame. Keep that approach for small reference boxes only.
* **Dynamics.** At nominal diameter D = 15.36 m the Froude number v/√(gD) is 2.05. Fitting static repose alone leaves fast loading unconstrained. [Dynamic intrusion experiments](https://dspace.mit.edu/entities/publication/f2f9c887-6a29-47be-b8c1-0c4baf570aa7) motivate separate measurements of speed-dependent force and surface evolution. Do not add a second empirical impact force on top of a momentum solve.
* **Resolution.** The close aim spans 40 m vertically over 640 pixels. A 300 μm grain would cover 0.0048 px. [grains](grains.wgsl) broadens already enlarged flecks by the cube root of parcel volume. Drawing these representatives as dots magnifies the sampling pattern. At 56° shutter and 24 fps a transverse 25.2 m/s edge moves 2.61 px during the exposure. More spatial detail alone will still shimmer.
* **Optics.** The previous model confused the grid carrying mass, the sampling grid for light, and the final pixel filter. Fix the first two before sharpening the last. The new tests below show why 12 fixed directions and a limited sun ray can both give wrong answers on simple inputs.

## Bank and contact

### One solve around each active opening

Use mixed material point dynamics in a sparse world grid. A point carries position, velocity, affine velocity, solid mass by size, material label and rest volume. A cell owns stress during a solve. Multiple points can share stress while packed and fly separately in free space. Start with 8 points per filled cell and compare 27 on a small box. The 8-point choice is a budget hypothesis.

Use [Daviet 2026, sections 4–7](https://research.nvidia.com/labs/prl/mixed_mpm/files/mixed_mpm.pdf) as the reference for trilinear nodal velocity and cellwise constant stress (Q1–P0). That paper also describes spatial stress variations and stability limits. Its richer collision basis and GPU implementation do not come for free. Require a refinement check before committing. [Chen, Ly and Wojtan 2025](https://visualcomputing.ist.ac.at/publications/2025/HomogenizedSand/) motivate using small confined grain simulations to calibrate yield and dilation. Their method requires actual material inputs. No measured parameters exist for this fictional dune.

**One substep** with tension positive, velocities in m/s and stresses in Pa.

1. Settle before the shot, with the buried volume already displaced. Initialize packing near 0.60 and grain density at 2650 kg/m³, giving 1590 kg/m³ bulk. Fit the critical packing separately. Tag the initial layers so an unlit cross section shows where the roof goes. Activate blocks ahead of swept geometry with a buffer for the stress and transfer stencils. Expand until boundary reaction and the result in the central crop stop changing. Sleeping blocks keep their mass, contact traction and free surface.
2. Scatter to nodes with weights Nᵢ and an affine velocity Cₚ. Accumulate mᵢ = Σ mₚNᵢ and mᵢuᵢ* = Σ mₚNᵢ[vₚ+Cₚ(xᵢ−xₚ)] + Δt mᵢg. Preserve partition of unity and first moments across block boundaries. Use cell-sorted gather or deterministic segmented sums. Test translation and rigid rotation before contact. For nearly singular local affine fits use a conditioned inverse, record when it is needed and audit angular momentum.
3. Let B take the symmetric velocity gradient averaged over a cell, V the cell volume weights, M the nodal masses and J the contact Jacobian. Solve the coupled system

       M(u−u*) = −Δt Bᵀ V σ + Jᵀλ
       σ = −p I + s,   tr(s) = 0,   p ≥ 0,   q = √(s:s/2) ≤ μ p
       0 ≤ p ⟂ tr(Bu) + (φc−φ)/(φc Δt) ≥ 0.

   The last inequality follows from φ_next ≈ φ/(1+Δt div u) ≤ φc. It is our first-order packing closure. A dilute cell permits compression before developing pressure. Limit correction of pre-existing overpacking, record the correction work and retry if packing drift exceeds tolerance. Below yield, deviatoric strain rate vanishes in the rigid limit. During flow, s aligns with dev(Bu) at q = μp. Start without plastic dilation and without cohesion. Fit μ from measured shear and runout, then check dynamic intrusion. Non-associated friction requires a coupled iteration and a complementarity residual. A smaller velocity update by itself cannot certify convergence.
4. Use warm-started local block solves, eight parity colors for cells sharing corners, alternating with surface contact updates. Recheck color conflicts for contact stencils. For signed separation gₙ and outward normal n enforce 0 ≤ λₙ ⟂ gₙ/Δt + (Ju−u_wall)·n ≥ 0 at predicted contacts. Clamp tangential impulse to μ_wall λₙ opposing slip. Evaluate actual swept triangles and barycentric surface velocities at substep times. Separate opposite sides of the lip in transfers if a support spans a thin wall, following [Hu et al. 2018](https://doi.org/10.1145/3197517.3201293). Use continuous crossing checks and correct contact within the substep. Record equal and opposite impulses and torques on the rig.
5. Gather velocity and affine gradient on supported points. Isolated points use free flight with drag and continuous collision until they rejoin. A plain grid average would exchange velocity across two crossing streams in empty air. Switch only the transfer rule, keep the same point ID and mass. Use separate activation and release thresholds below critical packing, require closing motion for reactivation and check transfer work. Do not let separated points transmit tensile force across a gap.
6. Keep support on the shoulder through frictional contact. If recording a thin residual coating on triangle coordinates, release it when required normal support turns tensile or tangential demand exceeds the friction cone. A release uses local surface velocity plus slip. Remove the separate procedural roof, projected depth kick and timed color strip for this solve. Reconstruct the dense boundary from volume-weighted kernels, clip to the actual collider and solve for the local iso-level against occupied volume. Validate concavities and the rejoining surface. No animated noise determines the contact front.

**Prescribed motion.** Retain the 192 m body, held jaw and 25.2 m/s. Signed lead −3 × 63 = −189 m gives −8 rpm at full engagement, with about 8.24 m/s tangential speed at nominal ridge crest. Evaluate the archived drive between ticks. The 12 Hz samples are 2.10 m apart. Record actuator work Σ λ·u_wall on the sand, axial towing force and screw torque. The fixed-speed arc requires drive and tension as well as gravity. A reaction force on this rig cannot establish autonomous propulsion.

## Air, falling grains and the lingering wake

**Separate by response time.** For dilute spheres use [Schiller–Naumann drag](https://api.openfoam.com/2212/twoPhaseEuler_2twoPhaseSystem_2interfacialModels_2dragModels_2SchillerNaumann_2SchillerNaumann_8C_source.html) as a provisional law. With ρ_air = 1.2 kg/m³, dynamic viscosity 1.8×10⁻⁵ Pa s and slip 10 m/s, Re = ρ_air d |slip| / viscosity. The local response time is 4ρ_s d²/(3 viscosity C_D Re). Compare with a 1 m eddy passing in 0.1 s.

| Physical diameter | Re | Local response | Still-air terminal fall | First representation |
|---|---:|---:|---:|---|
| 40 μm | 26.7 | 5.38 ms | 0.120 m/s | Concentration carried with air, plus settling |
| 300 μm | 200 | 109.65 ms | 2.329 m/s | Inertial parcels that fall through the roll |

These are scale tests for isolated spheres. Use the current slip and local eddy time, including at the small edge curls. A tracer approximation fails as the response time approaches the local flow time. In free flight solve nonlinear drag by implicit relative speed, update the gas with opposite impulse and check the terminal-speed fixture. At high packing use the dense law. Never apply independent settling to a point already receiving gravity and drag.

**Liberation.** Carry an available fines mass F on each material point. At an exposed interface release ΔF = F[1−exp(−W_slip/(m E₀))] using dissipative work at actual contacts. Separately measure impact losses, never count stabilization, self-weight or numerical damping as grinding. This is a proposed closure, requiring a separate dust-yield measurement. [Kok et al.](https://iopscience.iop.org/article/10.1088/0034-4885/75/10/106901) review the distinction between moving sand and dust emission. No source in the still-bank control. Debit once, inject momentum with mass, and return settling flux into the bed.

**Air solve.** Use fixed world-space staggered velocities and conservative face fluxes. For the first exterior solve treat the connected dense bed as impermeable, account for displaced volume at the advancing wall and vent to the open boundary. An isolated air pocket changing volume cannot satisfy a closed incompressible solve. Detect connected components, remove constant pressure nullspaces only for compatible closed regions and flag trapped compression for a compressible or porous extension. [Royer et al.](https://arxiv.org/abs/1012.2399) observed different impact responses with initial packing. This exterior approximation cannot validate pore pressure or whole-bed drag. During development measure whether pressure forces relative to granular tractions justify further coupling. [Li et al. 2026](https://arxiv.org/abs/2603.14982) provide a coupled kinetic reference if needed.

For a cell with open volume V, oriented open face areas A and predicted normal velocities u*, assemble

    bᵢ = −[(Vᵢⁿ⁺¹−Vᵢⁿ)/Δt + Σ Aᵢf u*ᵢf]
    (L p)ᵢ = Σ [Δt Aᵢf/(ρ_f ℓ_f)] (pᵢ−pⱼ) = bᵢ.

Use matching face distances ℓ, apertures and densities in the pressure correction. The residual directly measures remaining volume flux in m³/s. The moving boundary is counted once through volume change. Pair small merged cells conservatively. With the same face fluxes transport fine mass using limited reconstruction, positive donor budgets and a summed outgoing CFL ≤ 0.5. Restrict and reflux refined faces before the next projection. An ambient concentration advected past a moving wall must remain uniform under the discrete volume update.

**Keep the curl.** Emit at the breaking edge. Track shear, circulation and particle age after the head leaves. Start with resolved flow. If advection smears the outer roll, test transported fine-scale coordinates in vortical regions following [Cirrus, SIGGRAPH 2025](https://wang-mengdi.github.io/proj/25-cirrus/) and [wavelet turbulence](https://www.cs.cornell.edu/~tedkim/WTURB/). For the cheaper local implementation, store an edge potential on the grid, take its discrete face curl, limit energy including the cross term with existing velocity and project at walls. Reuse the cone's longitudinal detail on advected coordinates only within the measured shear band. This is a suggested approximation. No independent density or light is painted onto the shoulder.

## How the same mass catches light

For spherical grains of radius r, extinction area divided by mass is κ = 3 Q_ext / (4 ρ_s r). With illustrative Q_ext = 2 and the density above, 20 μm and 150 μm radii give 28.30 and 3.77 m²/kg. A 10 m path of the finer class reaches optical depth 1 at just 3.53 g/m³. Measure the actual airborne mass before tuning the look. Treat the effective optics of dense aggregates separately from dilute single grains.

**Visibility.** Start entirely with a dense surface plus unresolved extinction. A physical sand grain needs a close macro lens to be resolved here. Use [Meng et al. on multiscale rendering](https://studios.disneyresearch.com/2015/07/27/multi-scale-modeling-and-rendering-of-granular-materials/) for the distinction between grain and aggregate. Treat the dense connected surface as opaque. Attribute its mass once. Deposit the complementary loose mass per physical size as σt = Σ κᵢ cᵢ with cᵢ in kg/m³. At a transition, preserve projected transmission over a footprint against a supersampled reference. Conserving projected area alone fails for opaque clumps. Splitting one parcel into eight identical colocated children must not change the result. Jittered children can change coverage and must be checked separately.

Only restore visible fragments when a physically justified aggregate spans a pixel and survives the shutter. In that case remove its share from the camera volume, insert coverage at its actual depth and include that share once in the sun field. Retire the single mean-depth composite. Keep distant atmospheric haze as one explicit background medium. Inventory sources in [story.loft](story.loft) so drift, low dust, spray, fines and the old skin overlay cannot all spend the same release.

### One light field, including empty space

The old fine shadow code strides by 1.67 cells for 30 steps and uses a separate 1.47 multiplier. In a synthetic 96-cell uniform column of unit depth its direct factor is 0.461, the camera transmission law gives 0.368 and retaining 1.47 with a full ray would give 0.230. The old factors can partly cancel. Separately, half a pixel clear and half at depth 4 transmits 0.509 on average. Exponentiating its mean depth gives 0.135. This is a mechanism for dark fringes. These are constructed tests, not a measurement of the pixels in Sirocco.

For the first implementation build a sparse version of a [deep shadow map](https://www.graphics.stanford.edu/papers/deepshadows/). March sun columns once through occupied bricks. Include low and high dust in depth order. Preserve cumulative optical depth across empty intervals so a **clear surface behind a cloud** still receives shadow. Record T and opaque intersections as separate queries at the receiver depth. Use the same sun samples for solid coverage and dust attenuation, average their products over the disk. Offset only solid self-tests. An already shadowed beam must never be multiplied by the same shadow in another pass.

At the archived sun a full rotated 1 m box would cost 232 × 165 × 241 = 9.23 million cells for a 2.61 million cell world domain. Use projected active brick lists and compact depth knots, with an explicit overflow path to full integration. Bound interpolation error in transmission, including interior points. Validate against world-grid rays at each receiver type. Resample the field once, since incremental slice-to-slice interpolation can blur narrow shadow gaps.

    T(a,b) = exp(−∫ σt ds)
    S₁ = (σs/σt) [E_sun T_sun p(cos θ) + ∫ p L_boundary T_boundary dΩ]
    L_next = L + T (1 − exp(−σt Δs)) S
    T_next = T exp(−σt Δs)

Use zero contribution in vacuum. Count each boundary source once. The direct disk term above uses an effective disk-averaged phase and visibility product when either changes across the disk. Choose photon travel directions consistently. Normalize the phase over the sphere and weight by per-class scattering, with σs ≤ σt in every channel. Start with [Henyey–Greenstein](https://www.pbr-book.org/4ed/Volume_Scattering/Phase_Functions) at g = 0.6 for a check. For the final dust compare against [measured mineral scattering](https://scattering.iaa.es/en/node/225) with matching size range, wavelength and angular coverage. Explicitly document extrapolation around the unresolved forward peak. If folding a fraction f of scattering into a forward delta, subtract fσs from both σt and σs before normalizing the remaining phase. Keep absorption unchanged.

### Preserve the white curl without patchy fill

The previous plan used 12 equal directions for second scattering. With g = 0.6, even normalizing each row of a symmetric icosahedral rule gives 5.086 or 2.126 in a forward double-scattering check depending on orientation. The correct value is 3.320 in units of 1/(4π). A shadow gap narrower than the angular spacing can disappear completely.

Keep the sun direct. For two scattering events with phase parameters g and h and intermediate direction n, factor the exact angular mass out of the integral. The Legendre moments of HG are gˡ, so convolution gives (gh)ˡ. With incoming sunlight s and outgoing view v,

    K(n) = p_g(s·n) p_h(n·v)
    ∫ K(n) A(n) dΩ = p_(gh)(s·v) E_q[A(n)],    q(n) = K(n) / p_(gh)(s·v).

A contains the path integral of first-event illumination, attenuation and material coefficients with both phase terms removed. For multiple size classes sum compatible pairs. Precompute conditional angular quantiles in the light/view frame. Sample A on a coarse grid using those directions, refine where shadows split the footprint. Keep the exact first scatter on fine density. In the coaxial synthetic bright cap μ > 0.8, 32 equal-probability midpoints give 2.8015 versus 2.8000. Eight give 2.9053. This favorable alignment does not establish accuracy for an oblique occluder. Check rotated cap, off-axis disk and moving partial shadows. Estimate the remaining orders with a converged [volume path tracing reference](https://www.pbr-book.org/4ed/Light_Transport_II_Volume_Rendering/Volume_Scattering_Integrators) on three crops before choosing a cache approximation. Do not treat the angular identity as a spatial solution.

**The flank.** Use [Continuum scute](../../stdlib/materials/continuum_scute.wgsl) for relief, [layers](../../stdlib/materials/layers.loft) for wet porosity, filtered roughness and dielectric reflection, and [two_flux](../../stdlib/materials/two_flux.wgsl) for mineral coat, horn and living tissue in metres. The library's thin_slab suppresses its transmission between 0.15 and 0.55 mm. Applying it to the entire trunk would give the wrong scale. Reserve it for genuinely thin films. Use the measured path to the paired back surface on lips and ridge tips. Reject a ray that exits through another fold or crosses the opaque core. For a symmetric cover A and base B, per channel,

    R = R_A + T_A² R_B / (1 − R_A R_B)
    T = T_A T_B / (1 − R_A R_B).

Use the library limit for perfect reflectors. Compose in reverse for backside incidence. Split energy at the dielectric interface before adding diffuse reflection and transmission. Smooth diffuse irradiance along connected tissue using area-weighted symmetric neighbor exchange, with a shorter diffusion length for blue than red. No filtering across the open throat or between teeth. Keep specular sharp. Check the dielectric energy split against a [layered material reference](https://belcour.github.io/blog/research/publication/2018/05/05/brdf-realtime-layered.html). Thick body curvature comes primarily from sky and dune bounce. Only thinner worn edges should glow against the sun. Replace the timed sand color mix with the measured skin mass per area divided by packed density to obtain coat thickness.

**Dune detail.** Derive normals from the reconstructed surface. Carry a material coordinate with the settled layer and erase old wind marks with accumulated shear. Bend ripple phase by the integrated local wind and two decorrelated, band-limited offsets. Filter each harmonic using the full warped screen derivative. For a locally linear phase use sinc(∂xφ/2) sinc(∂yφ/2) and fade to zero by Nyquist. Add unresolved slope variance to roughness. No regular grooves on freshly exposed sand.

**Shutter and grade.** Sample linear radiance across the shutter before applying exposure, Oasis, film grain or sharpening. For the close-up begin with six midpoint samples on fast edges, which limits nominal transverse spacing to 0.44 px. Adapt to measured screen velocity, including camera motion. Interpolate trajectories and mass transfers at shutter times. Use matching shadow times and test against direct substeps on the fastest frame. Integrating grain streaks and full shutter samples over the same duration would count motion blur twice. Keep grain speckle disabled for the transport review.

## Cost and sequence

[Run the scale checks](../../tools/loft-verify/salt_maw/transport_review.py) with `uv run --offline --no-project python tools/loft-verify/salt_maw/transport_review.py` from the checkout. [Recorded output](../../out/sandworm_atlas/checks/transport/scales.txt). Counts below are per 40 × 32 × 16 m fully active patch, 8 material points per cell, 96 B/point plus 192 B/cell, speed bound 36 m/s, travel limit 0.5 h. These are lower-level payloads and work estimates. They exclude halo, sorting, collision, pressure scratch and the render graph.

| Grid h | Points | Steps per 24 fps frame | Scatter + gather node visits | Cell updates at eight sweeps | Payload |
|---|---:|---:|---:|---:|---:|
| 0.50 m | 1.31 M | 6 | 125.83 M | 7.86 M | 150 MiB |
| 0.25 m | 10.49 M | 12 | 2.01 B | 125.83 M | 1200 MiB |

Stress sweeps must converge. The eight-sweep count is a budgeting example. A pair update, node visit and stress update have different costs. No speed comparison follows from those counts. At 0.5 m a 2.16 m ridge spans only 4.32 cells. Compare against 0.25 m in a small rig. Prefer active blocks and checkpoints before adaptive particle splitting. At 10% occupancy ideal transfer work drops tenfold, subject to actual halo and sorting costs. Do not enlarge the whole domain to fix one lip.

For air, keep the 208 × 112 × 112 m domain at 1 m and reserve two 32 m cubes at 0.5 m near the banks. At 64 B/cell, 3.13 million allocated cells cost 191.25 MiB versus 415.25 MiB for the previous quarter-meter tiles. This saves 54% of that allocation. Reflux coarse/fine interfaces. Refine only the shear band if circulation, rise and transmission fail convergence. Measure high-water bytes for the complete graph before locking the budget.

**Loft integration.** Place generic scatter, stress, conservative face transport and optical routines in stdlib Loft/WGSL modules. Keep collider sampling, cameras and timing in the scene. Use a sequential physics bake with sparse checkpoints. Key it by source revision, geometry and pose streams, solver controls, weights, precision and timestep history. Key lighting separately by optical properties and sun. Reuse the bake for both cameras. A camera change cannot alter a simulation. Compare a seek with sequential replay. Budget each bound buffer against the actual adapter and check workgroup limits before scheduling. No Rust renderer changes.

## Acceptance order

Thresholds below are proposed engineering gates. Archive the exact input, reference, observed error, accepted iterations and rejections for each.

1. **Scalar tests first.** Pressure fixtures and angular integrals run independently of a beauty render. See [solver results](SAND_SOLVERS.md). Distinguish candidate work from total time. Log memory, setup, reductions, transfers, iterations and fallback work. Use exclusive timing only.
2. **Column and ridge.** For a dry axisymmetric column with initial height and radius both 1 m, [Lube et al.](https://www.cambridge.org/core/journals/journal-of-fluid-mechanics/article/abs/axisymmetric-collapses-of-granular-columns/63A4EB819D115C4BD6123708E454BBE7) imply final radius 2.24 m and emplacement time about 0.96 s. Use this as an external sanity check at appropriate fine resolution. Specify floor and release conditions. Require <10% error on both before fitting a larger ridge. Check repose, confined shear, static drift below 0.02 m/s after settling, and impact force versus depth and speed. Reverse handedness under mirrored loading and verify lateral impulse reverses. Rotate and shift the grid half a cell to reveal artificial alignment.
3. **Unlit breach.** Render the first 72 close frames with optical effects disabled. At scene times 1.60, 1.94, 2.35 and 3.31 s show the dense surface and a depth-labeled vertical section. Require driver speed within 0.025 m/s, no unsupported roof, no leakage through thin features, and contact penetration p99 below 0.03 h. Require breach timing within one frame and impulse, ejected mass and height within 10% on refinement. Audit transfers per class to 10⁻⁵ of mobilized mass, with an absolute floor of one fixed-point quantum. Reject negative mass or an unexplained energy gain.
4. **Air and dust.** Closed-box transfers must balance. A translating cloud must retain its mass and centroid within half a fine cell of the analytic path across a tile boundary. Test zero forcing, uniform concentration, full shutdown and a second opening with the first plume still aloft. Check local open-volume residuals and total absolute flux mismatch below 0.1% of wall sweep, using a separate absolute tolerance at rest. Converge circulation, curtain fall time and plume centroid against a refined reference.
5. **Lighting.** Unit depth over black with unit source gives 0.632121 radiance and 0.367879 transmission. Require absolute error below 0.001 for a uniform slab and the same direct attenuation on a white receiver. Check layer R+T ≤ 1 within 10⁻⁵, the split-packet test, angular tests and a sun moving behind the lip. Archive separate direct, eye transmission, in-scatter, indirect and skin terms. Use three linear reference crops at the first fracture, bright shoulder and reentry. Require reference uncertainty below 1% of mean crop luminance, candidate normalized RMS error below 5% and no visible temporal popping on tracked points.
6. **Film.** Review the cut at 4.25 s, first reentry near 6.17 s and collapse through 15 s. Hold the original exposure. Look for the intact dark arc, moving bands of light inside the plume, sand falling in a continuous sheet and wear visible only near the rim. Review the shoulder before and after the LUT. A passing budget never excuses a visibly tiled or flickering result.

The first stop condition is an unstable or grid-aligned bank. If the compact stress basis fails, test richer stress interpolation on the problematic rig. Do not spend more compute on dust until that cross section survives.
