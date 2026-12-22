# Salt Maw • Sand from first contact to final light

Design review against Sirocco at 4b966edb. Proposed work. The measurements below come from the archived shot. Numerical limits for the replacement are proposed acceptance tests.

**The first deliverable is the first 72 frames of Crest with the lighting turned off.** A buried body should shove a continuous bank up, open a gap, carry a layer over its shoulder and leave a collapsing edge. Freeze it just before exposure. If a cross section cannot explain what supports each piece, stop there.

Keep the [art direction](NORTH_STAR.md), the [camera](sirocco_front.json), the [wide take](sirocco.json), Oasis and the distance-driven motion fixed. Preserve the bright plume in the fourth reference and the uninterrupted dark underside. The [earlier review](SAND_LITERATURE.md) covers prior techniques. This plan chooses a solver and specifies the exchange between its parts.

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

Use stable IDs and sorted reductions. Carry fractional remainders between steps if quantizing flux. Never round a debit and credit independently. Report the residual per class plus momentum passed to the prescribed collider, air, gravity and boundaries. Use 64-bit sums in the audit. Reject overflow or an exhausted particle pool before advancing.

### Dense sand and the body

Choose a local frictional particle contact solve. The same particles can support each other, detach, fall and rejoin. An active particle represents a coarse clump. Its numerical diameter is independent of optical grain size. Start with a settled 40 × 32 × 16 m bank patch in local slope coordinates, centered on the measured crossing. Wake adjacent tiles before the disturbance reaches them. Keep the resting exterior as immobile contact neighbors and stable mass records. Only sleep a tile after speed and contact residuals stay below threshold for 0.5 s. Never instantiate a fresh dune over a returning cavity.

1. Pre-settle under 9.81 m/s². Start with a dispersed diameter distribution around 0.4 m, packing fraction 0.60 and solid density 2650 kg/m³. These are design assumptions. Use a measured angle of repose from a virtual pour to fit sliding and rolling resistance. Target 32° initially. A coefficient of tan(32°) ≈ 0.625 is a starting guess pending bulk calibration.
2. Sample the same deformed spiral and jaw vertices used for drawing at both substep ends. Sweep their triangles through a tiled broad phase. For contact at barycentric weights b, use surface velocity Σ bᵢ(xᵢ¹−xᵢ⁰)/Δt. Include the lip interior and ridge flanks. Exclude internal seams. Use continuous contact times on the fast faces. A radial cylinder would discard the screw's lateral push.
3. Predict velocity with gravity and drag. For each contact choose normal n from B toward A and signed gap g positive outside. Let u be A's contact velocity minus B's including spin. Solve accumulated impulses with projected Jacobi iterations. For direction e the effective inverse mass is

       k(e) = Σ [1/m + (r × e)ᵀ I⁻¹ (r × e)]
       b = max(−g/Δt, 0) β                     for overlap
       b = −g/Δt                               for separated speculative contacts
       λn' = max(0, λn + ω (b − u·n)/k(n))
       λt' = project_disk(λt − ω Kt⁻¹ ut, μ λn')

   Use β = 0.15 and ω = 0.5 initially. Kt is the two-axis tangential inverse mass. Apply increments only, including equal and opposite torques. Store friction history in the transported tangent frame. Bound rolling torque impulse by μr R λn. Treat the worm as infinite mass in k and record its reaction. Track positive stabilization work separately. Halve Δt and retry on persistent overlap or energy gain in a passive pile.
4. Keep the 192 m body at 25.2 m/s with the head held. Signed lead is −3 × 63 = −189 m, giving −8 rpm at full engagement. Use the actual pose history to fade twist with burial. Control of the trajectory supplies work W = Σ J_on_sand · v_surface. Measure axial reaction and torque separately. This tests displacement by a driven screw. It cannot establish independent propulsion.
5. Reconstruct the connected dense surface from compact kernels normalized by particle volume. Calibrate the iso-level on a flat settled bed so its integral matches the occupied volume. Extract a closed surface with cavities. Carry sparse particles through the optical handoff below. Disable the old cap, projected roof kick and timed color strip in this path. A domain warp cannot make a height field overturn.

For detachment, store mass on moving triangle coordinates only after a low-relative-speed contact. Support it while the required force lies in the friction cone. Release on loss of support or excess shear at the actual surface velocity plus residual slip. Apply the opposite impulse at attachment. This gives the falling curtain a location, thickness and finite lifetime.

### The white roll and the falling curtain

The bright roll should lag behind the jaw. A dense skirt leaves with the bank, drops under gravity and exposes the long flank. Fine material curls over that moving skirt. Give the two populations different response times.

* Track available fines on each clump. Release a fraction 1 − exp(−W_diss/(m E₀)) of its remaining fines using measured dissipated slip and impact energy. E₀ is a fitted specific energy in J/kg. Start with a separate abrasion test. With no slip, impact or stored loose fines there is no new dust. Transfer that mass and momentum to nearby cells with normalized weights. No emitter attached to a clock.
* Solve air on a fixed world-space staggered grid. Impose the displaced volume flux from the moving worm and dense surface, including the change of open cell volume. Match normal velocity at solids and allow outflow at open boundaries. Use cut face areas, merge tiny cut cells, and require the signed open-face air flux plus the change of air volume per second to vanish. Project provisional velocities by subtracting Δt ∇p/ρ_air. Use the same face weights in divergence and gradient. Include the pressure reaction in the work ledger.
* Transport each suspended class with face velocity u_air − w_settle ŷ after fast drag relaxation. For finite relaxation evolve dv/dt = (u_air − v)/τ + g. Over a frozen step use v' = u_air + τg + (v − u_air − τg) exp(−Δt/τ). Do not apply both settling laws to a class. Exchange drag momentum with air. For large mass loading solve the local two-mass exchange implicitly. Deposit inward flux at the bed, keep the opposite sign in air, and return it to the settled fine inventory.
* Update cell mass by shared face fluxes with a slope-limited second-order reconstruction and an outgoing budget per donor. Use a CFL limit of 0.5 on summed outgoing volume fractions. Subcycle finer regions and replace each coarse interface flux with the sum of its fine fluxes. The fine region owns covered cells. Check mass before and after every restriction.
* Preserve the cone's curling edge as a velocity detail. Seed a vector potential along the measured shear layer, advect it with the air and take its discrete curl on grid edges. Limit added kinetic energy to a recorded fraction of dissipated shear work, initially 5%, and project again at walls. No free density. First run without this term. Enable it only if the resolved flow loses the edge roll. A stationary bank in still air must remain still.

### How the same mass catches light

For spherical grains of radius r, extinction area divided by mass is κ = 3 Q_ext / (4 ρ_s r). With illustrative Q_ext = 2 and the density above, 20 μm and 150 μm radii give 28.30 and 3.77 m²/kg. A 10 m path of the finer class reaches optical depth 1 at just 3.53 g/m³. Measure the actual airborne mass before tuning the look. Treat the effective optics of dense aggregates separately from dilute single grains.

**Visibility.** Build one world-space extinction field σt = Σ κᵢ cᵢ from concentrations in kg/m³. Solid coverage terminates the ray. Remove the solid fraction from the dilute estimate. At sparse boundaries split projected cross section between unresolved volume and resolved grains with complementary weights. Integrate each projected kernel to its assigned cross section, including shutter motion, pixel footprint and depth clipping. Subpixel flecks belong in the unresolved field. For the first proof use the volume for all loose sand. Restore individual grains only when their projected diameter exceeds one pixel, blending to fully resolved at two. A resolved grain must still cast a shadow. Deposit its cross section in the light grid once, omit its resolved fraction from the camera volume and integrate its contribution in the correct depth interval.

**Transport.** Sweep a sun-aligned lattice through the full domain, accumulating optical depth at cell centers. Sample solid coverage over a finite sun disk. Average transmittance over rays, never exponentiate a spatial average across a silhouette. Keep optical depth for transparent cells even where local density is zero. The worm, exposed teeth, bed, dense clumps and suspended particles query the same incident sun. Exclude self-intersection on solid surfaces by offsetting along the geometric normal. Use the same sky and dune boundary radiances for surface bounce and volumetric fill.

    T(a,b) = exp(−∫ σt ds)
    S₁ = (σs/σt) [E_sun T_sun p(cos θ) + ∫ p L_boundary T_boundary dΩ]
    L_next = L + T (1 − exp(−σt Δs)) S
    T_next = T exp(−σt Δs)

Use zero contribution in vacuum. Normalize p over the sphere. Begin with p = (1−g²)/(4π(1+g²−2g cos θ)^(3/2)), g = 0.6 as an assumption, with both directions following photon travel. Calculate scattering albedo and phase per class, weighted by scattering coefficient. Start with a second scatter computed from first-order radiance along 12 equal-weight directions on a coarser grid. Integrate along each direction using the same extinction, then convolve with normalized phase weights. Keep direct, sky, ground and second scatter separate. Compare against a small converged multi-order reference crop before accepting two orders. Count boundary illumination once. Apply the Oasis grade after linear integration.

**The flank.** Use [Continuum scute](../../stdlib/materials/continuum_scute.wgsl) for relief, [layers](../../stdlib/materials/layers.loft) for wet porosity, filtered roughness and dielectric reflection, and [two_flux](../../stdlib/materials/two_flux.wgsl) for mineral coat, horn and living tissue in metres. The library's thin_slab suppresses its transmission between 0.15 and 0.55 mm. Applying it to the entire trunk would give the wrong scale. Reserve it for genuinely thin films. Use the measured path to the paired back surface on lips and ridge tips. Reject a ray that exits through another fold or crosses the opaque core. For a symmetric cover A and base B, per channel,

    R = R_A + T_A² R_B / (1 − R_A R_B)
    T = T_A T_B / (1 − R_A R_B).

Use the library limit for perfect reflectors. Compose in reverse for backside incidence. Split energy at the dielectric interface before adding diffuse reflection and transmission. Smooth diffuse irradiance along connected tissue using area-weighted symmetric neighbor exchange, with a shorter diffusion length for blue than red. No filtering across the open throat or between teeth. Keep specular sharp. Thick body curvature comes primarily from sky and dune bounce. Only thinner worn edges should glow against the sun. Replace the timed sand color mix with the measured skin mass per area divided by packed density to obtain coat thickness.

**Dune detail.** Derive normals from the reconstructed surface. Carry a material coordinate with the settled layer and erase old wind marks with accumulated shear. Bend ripple phase by the integrated local wind and two decorrelated, band-limited offsets. Filter each harmonic using the full warped screen derivative. For a locally linear phase use sinc(∂xφ/2) sinc(∂yφ/2) and fade to zero by Nyquist. Add unresolved slope variance to roughness. No regular grooves on freshly exposed sand.

## Cost and sequence

The following are sizing calculations, not measured throughput. For the contact patch at diameter d estimate N = 0.60 × 40 × 32 × 16 / (π d³/6). Limit relative travel to d/4 with adaptive substeps. The 36 m/s design bound includes the rotating surface and padding. Recompute it for fast opposing particles. At 24 fps use ceil(36 × 4 / (24 d)) steps per frame.

| Single active patch | Clumps | Steps/frame | Three unique pairs per clump, eight iterations | State at 128 B each |
|---|---:|---:|---:|---:|
| 0.40 m | 366,693 | 15 | 132 million pair updates/frame | 44.8 MiB |
| 0.20 m | 2,933,544 | 30 | 2.11 billion pair updates/frame | 358 MiB |

A factor of two in spatial detail costs about sixteen times as many contact updates. Start with an 8 × 8 × 4 m loaded ridge test at both resolutions. Use the fine solve only for convergence or a local crop. Cache settled state and deterministic checkpoints. The 12 Hz archived clock moves 2.10 m per tick. Interpolate the continuous drive at solve times and evaluate the actual deforming surface, never hold it fixed for that interval.

Budget an initial air domain of 208 × 112 × 112 at 1 m and two fixed 128³ tiles at 0.25 m around the openings. This is 6,803,456 allocated cells, 415.25 MiB at 64 bytes per cell before pressure scratch, lighting, geometry and contact buffers. Check domain containment against the full path. One dense float per frame for 336 frames costs 8.52 GiB. Keep sparse checkpoints and stream adjacent frames. Use a reduced grid for second scatter. At 1280 × 640 and 160 occupied eye steps the upper budget for that cap is 131 million cell samples per image. Skip empty cells conservatively. Stop the integral at T < 0.001 or a solid. Report actual occupied steps, residuals, peak memory and contended p95 separately for solve, light and render.

Implement the generic contact, conservative flux and optical integrals as composable Loft/WGSL modules under stdlib. Keep the moving surface, shot timing, material maps and grading in scenes/salt_maw. Use story.loft to stage the passes. Author one deterministic bake, then light and photograph its checkpoints. Include geometry, solver settings, initial state, source revision and time step history in the bake key. Cameras and LUTs have no effect on physics. A seek must reproduce a sequential replay. No changes to the Rust runner.

## Acceptance order

1. **Inventory and motion.** In a closed box require exact integer transfer balance and relative floating reconstruction error below 10⁻⁵ of the starting mass. Reject a stationary pile with residual drift above 0.02 m/s after settling. The driven head must remain within 0.025 m/s of 25.2 through both openings. Reverse the helical handedness at matched advance and measure the sign of lateral impulse in a symmetric rig.
2. **First contact.** Inspect the same cross section at scene times 1.6, 1.94, 2.35 and 3.31 s. Track the surface edge, the cavity and the returning curtain. Require 99th percentile overlap below 3% of diameter. On refinement require breach timing within one film frame and integrated ejected mass within 10%. If it fails, change contact scale or solver convergence before shading.
3. **Air.** A uniform translating cloud retains mass and centroid within half a fine cell after one tile crossing. Air volume imbalance per step must be below 0.1% of the swept volume in the moving-wall test. With fines disabled, the displaced dense bank and falling curtain remain visible. With no driver or wind, no roll appears.
4. **Light.** A homogeneous slab of optical depth 1 gives T = 0.367879 and a constant unit source over black gives 0.632121. Require absolute error below 0.001. A white receiver behind it must see the same direct attenuation. Splitting one unresolved packet into eight colocated packets changes integrated optical area by less than 1%. Require R + T ≤ 1 within 10⁻⁵ for each material channel. Double angular and spatial sampling on a crop and inspect the glancing edge as well as mean radiance.
5. **Shot.** Review the first 72 frames, the cut at scene time 4.25 s, first reentry near 6.17 s and final collapse. At fixed exposure inspect the shoulder before and after eye attenuation, then with the LUT. Require a continuous dark flank, warm light inside the roll, a grounded falling sheet, and fine detail that stays attached during the move. Report any failure even when the numerical gates pass. Render the full shot once the sequence passes.

The main risk is that coarse contact clumps create an artificial cobbled surface. The refinement test and unlit close-up decide whether this model earns a full shot. The second risk is that two scattering orders leave the lee side too dark. Use the reference crop to decide how much higher-order transport is needed before changing the palette.
