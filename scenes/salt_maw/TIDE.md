# The roof gives way

The first thing to move is a line in the sunlit face. A shelf of sand runs out of support, drops, and breaks into a heavy amber curtain. One side catches the light as the high lip lifts it. Across the gap the deep red interior stays legible. Grains roll off the low lip into darkness while the shoulder drives the pale dust into the sky.

[Watch Tide](../../out/sandworm_atlas/tide/Tide.html) · [The first bite](../../out/sandworm_atlas/tide/Breakout.html) · [Control film](../../out/sandworm_atlas/ingestion/Ingestion.html) · [Direction](NORTH_STAR.md) · [Previous solver](DRAWDOWN.md)

## What would change the shot

The control is Ingestion on the source tree at `72e1bb98`. The scene itself was last changed in `0f1bccbf`. The original lens crops the lower lip before the top of the head appears. In frames 13–19 the dune develops several thumbprints. At 20–21 a flat triangular remnant of ground cuts through the throat. At 23 the dark gap behind the teeth and the pale bank above the head are both worth keeping.

Lock the sun, camera, seed, 46° opening shutter, Oasis grade, zero clod fraction and the 25.2 m/s drive to compare mechanics. Judge the lens separately on frames 13, 18, 20, 23 and 28. Hold out the oblique view after the cut, the first hidden impact and the return to a pose after a backward seek. Numerical conservation alone says nothing about how much light reached the throat.

## Guesses to test

### Where the surface goes

A diameter of 15.6 m passes in 0.619 s at 25.2 m/s. A grain starting from rest in that interval falls 1.88 m. Dropping 4.2 m from rest requires 0.925 s. At 24 Hz gravity alone moves a newly released grain 8.52 mm during its first interval. Treating the full swept depth as an immediate change in surface elevation would pin the surface to the moving mouth. A single height field also cannot represent a hanging layer.

Keep the grains between the top of a cavity and the visible surface separate from the **empty space** under them. At each column, write the upper surface as substrate plus material thickness plus open gap. During a substep, bottom interception can reduce thickness by the same distance that the gap grows. Gravity and the previous vertical velocity close the gap, lowering the surface even after the mouth has passed. Weight transfer occurs through the material only. The gap has zero mass and must never be a source for another grain. The null case is a rising blade in zero gravity. Until a column empties its upper surface must stay fixed even as the blade consumes its bottom.

A second test probes a dry, stationary slope. The original face limiter caps each component at 3.24 m/s for a Courant number of 0.1875. A critical slope judged on the two coordinate axes alone can hold a diagonal at up to √2 times its physical threshold. Compare a bank parallel to the grid with one at 45°. An improvement should reduce the bias without creating an initially moving dune.

### When the spray is allowed to leave

The Ingestion ledger ends with 10,549,023 integer units of 1/4096 m³ each. Dividing that total among 147,456 slots gives 79,647 shares of 72 units and the rest of 71. The first nonempty step pays 184 units. The three packet centres at 36, 108 and 180 all fit, but their shares total 216. The first step therefore borrows 32 units. No landing has yet occurred. The error can vanish by the final tick.

Predict a prefix error of +32 units at tick 18 and −35 at tick 20. At fixed launch conditions, changing the impact impulse 4.7 s later should leave both the early integer charges and the actual world-space launch records unchanged. Test all prefixes including empty ones, and compare launch positions, velocities and times. Reproducing the total alone is insufficient.

## Research decisions

* Su and colleagues, [Real-time Height-field Simulation of Sand and Water Mixtures](https://kuiwuchn.github.io/RTWaterAndSand.pdf), §3.3, Eqs. 5–6, distinguish depth conservation from the velocity update. The water and cohesion terms would change the brief. Keep dry support and explicitly account for transfer to the airborne phase.
* Daviet, [Mixed Material Point Methods for Stiff Elastoplasticity](https://research.nvidia.com/labs/prl/mixed_mpm/files/mixed_mpm.pdf), Fig. 12 and Eq. 14, distinguishes contact sampling near thin moving teeth from the coarser stress solve. Retain the measured moving enamel in Loft. Evaluate the normal reaction relative to the contact surface. The prescribed spine has no dynamic rigid-body inertia solve.
* Wang, Feng, Li and Zhu, [Cirrus](https://wang-mengdi.github.io/proj/25-cirrus/cirrus-preprint.pdf), §3.3, Eqs. 6a–b, transport a deformation gradient along a path. For a falling sheet the useful local question is how rapidly neighbouring grains separate. A fold or a capture creates a visibility discontinuity. Interpolating a single long chord across that discontinuity draws a false filament.
* Lube and colleagues, [Axisymmetric collapses of granular columns](https://www.cambridge.org/core/journals/journal-of-fluid-mechanics/article/abs/axisymmetric-collapses-of-granular-columns/63A4EB819D115C4BD6123708E454BBE7), compare spread at different initial aspect ratios. Their free collapse is a useful limiting case. Its empirical runout is inapplicable to an actively driven aperture.

## Findings from the first pass

The impact toggle kept every early coarse impulse fixed and still moved the record count before tick 30 from 49,685 to 50,385 on the original graph. The first debit matched the predicted error of 32 units. With 20 litre samples the working graph issued exactly the charged volume at all 313 ticks and the first 44,987 records were bit-identical. The preset resolved 13,561 active donors in 137,513 slots. Zero litres selects the original stratification for older takes and for welded clods.

The old holdout head illustrates a dangerous distinction. A volume of 1,718 m³ sat behind the plane of the widening projected mouth. Only 123 m³ crossed into the aperture. On the actual revised jaw, a static test of the 4.2 m layer gave about 324 m³. A falling-column test gave 313 m³. The coupled GPU take gave 273.81 m³ including surface flux, jaw reaction, the deformed substrate and changing material support. These are different experiments. Do not drive any of them toward a chosen total.

Each vertical subinterval now contributes its length, first height moment and time moment only where the signed lead went from positive to negative inside the moving edge. Intersect the sweep with the solid remnants on either side of the old hole. The early prototype subtracted two moments. Two almost empty intervals in the actual footage produced bogus centroids below ground. Integrating the two remaining lengths directly avoids the cancellation.

The gap stores no sand. Its upper boundary can travel ballistically and closes on impact. A single equivalent interval retains mass and the first moment but cannot represent two disconnected caves. The one-way crossing gate matters. A retreating, repeatedly biting jaw would need additional contact history.

The first images still show a small black puncture in the centre of the dune and some conspicuously bright spray against the dark throat. Before the first withdrawal a 0.5 m depression is already present. At tick 49 the loose material rises by 1.17 m beside a depression 0.83 m deep. The next experiment changes how the load reaches the bed.

## Integrating the pressure footprint

Reydellet and Clément measured [the response of a granular layer to a local load](https://arxiv.org/abs/cond-mat/0012083). The full width at half maximum scaled with depth, at about 0.94 times depth in their setup. The elastic half-space prediction is 1.13. Martínez and colleagues [measured an impact response](https://fis.ucv.cl/gvaras/resources/Articles/Publication_18.pdf) in a different geometry. The rising, moving, hollow actuator here is an extrapolation. The width ratio is a prior for an experiment.

For a unit load at depth h use the normalized kernel

    K(r) = 3h³ / [2π (h² + |r|²)^(5/2)].

The application here is to the measured moving outline. Integrate over both cross-sections, from mantle row 400 to inner roll row 416. Whole-polygon integration avoids an angular singularity at the centre. For s = sqrt(h² + |r|²), set

    Q(r) = [1/(s(s+h)) + h/s³] / (2π).

In two dimensions div(r Q) = K. Hence an oriented edge from a to b contributes its cross product times the integral of Q along the segment parameter from 0 to 1. For a reference with no quadrature, write u = s(a), v = s(b), D = uv + h² + dot(a,b), c = cross(a,b). The edge gives

    [2 atan2(c, D + h(u+v)) + h c (u+v)/(uvD)] / (2π).

The two terms integrate solid angle and the additional dipole term. A direct 48 × 48 Gauss area integral over a rectangle agreed to 2.2e-12 in double precision. On nine captured inner outlines, two Gauss points per edge and all 80 edges gave at most 0.00040 absolute difference at depth 0.72 m. Taking every other vertex instead moved a shallow edge by up to 0.031 in fractional response. Keep all 80.

Integrate the vertical impulse of the loaded annulus on a moving layer. In a fixed historical pose sequence, a layer loading depth of 4.2 m predicts 0.25 m peak heave. The 2.35 m mobile layer predicts 2.44 m. A fully coupled run will have a different jaw. Look for a broad lifting shelf, an inward fall, a visible contact line and no recoil off the floor. Reject a brighter frame if the crest still looks punctured or floating.

## Following one parcel through a camera exposure

The original strand joined two releases 41.67 ms apart. The moving lip can deflect one and miss the other. Connecting the two endpoints draws a wire through empty space. Collapsing this secant to a point with its original area makes a bright speck. Neither is the path of a grain. Trace a single release twice, at the two times bounding its shutter. In the 46° shot with five taps this spans 1.065 ms per tap.

The progressive allocation uses a 7-bit spatial Sobol prefix in each solid column. A scrambler belongs to its cell, so adding a neighbouring donor does not move existing sites. Reserve up to 24 samples per active column. Distribute the rest of 7,680 slots proportionally to withdrawal in increments of 1/32 m, limited to 128 units of weight and 128 samples per cell. Empty excess slots stay dark. Each live sample represents the exact cell debit divided by the live count. Quantization changes only how many samples see the flow.

On the first measured sweep 707 cells contributed across 12 intervals. Peak sample size fell from 134.47 to 16.98 L. The 95th percentile fell from 34.32 to 10.81 L. This costs 52,796 sites instead of 32,144. The previous uniform grid jumped from 64 samples per cell to 16 when the count crossed 120. A uniform progressive prefix removed the cliff but still peaked at 38.17 L.

For a debit of thickness D with centroid m, the naive interval m ± D/2 overlapped 1.869 m³ of empty space in the first take. Here is the compact alternative. The remaining void begins at l and has height g after gravitational closure and before the current debit. Squeeze the void to zero thickness and fit a contiguous interval of length D in that chart. The fraction below the void and the physical height for a uniform quantile u are

    f = clamp((l + D/2 + g − m)/(D + g), 0, 1)
    h(u) = m + (u − 1/2)D + g(f − 1[u < f]).

The last term integrates to zero and h never samples the open void. This also handles a column spanning two solid layers. It cannot represent two separated cuts in a continuous solid. Applied to all 707 recorded donor cells the recovered mean agreed to 3×10⁻¹⁰ m in double precision. The largest endpoint overshoot was 1.24 µm.

The aperture weights refer to a finite patch. A sample from a partly covered cell may not have crossed the rolled edge during the charged time. In a CPU replay with 16 samples per donor, a single site found a valid crossing for 210.1 of the 273.8 m³. Retrying the opposite site, then both orthogonal rotations, brought coverage to 266.5 m³. A secant correction cut the 99th-percentile axial error on the first attempt from 48.7 to 4.6 mm. Keep the unresolvable remainder in the intake budget. It supplies no separate visible particle.

For the moving teeth the chord of a free trajectory sags below the trajectory by 8.52 mm over 1/12 s. The collision broad phase has only 6 mm of spare clearance. A translating tip initially 43 mm above the grain, of radius 2 mm, with 34 mm grain tolerance, sweeps 1 m horizontally. A matched 12 m/s grain with upward velocity 0.40875 m/s remains below the swept box on a chord. On its parabola it first touches after 24.088 ms at 0.17244 m/s closing speed. For each endpoint of the moving taper solve the separating-plane quadratic over the remaining knot. Advance to the earlier root. This still approximates enamel by four tapered segments per tooth and bounds the iteration count.

### Measured on the coupled shot

The mobile layer peaks at 1.744 m of lift and 4.771 m/s upward. The first dark puncture vanishes in the matched view. The bank gives up 272.957 m³. Muting the second impact leaves exactly 44,910 identical early flight records. These are observations with the pressure plate and the first single-void reconstruction.

At frame 28 in the first parcel trial 50,910 samples contribute, 847 register a tooth contact and 840 change trajectory under the tooth control. All 21 contacted fangs follow their five measured sections within 2 μm. The longest chord across this frame's 5.324 ms exposure is 0.173 m. The early slide and jaw response are weak. At frame 18 the median in-plane travel among cells depleted by at least 25 cm is 0.51 mm. The peak increase in reach is 20 mm. Both fail the existing motion checks. Keep those checks.

## Light inside falling sand

A bright rim is a poor estimate of the light a grain receives half a metre inside a sheet. Compare the same grains and shutter, changing only their projected area and solar response. Keep the pale bank behind the head and a dark core behind the fangs.

Use a local plane-parallel slab along the sun. The two measurements are optical depth at the grain x and total depth T on that same column. Take the direct beam as exp(−x). Approximate the diffuse field by forward and backward hemispheres with a two-stream quadrature. Use a phase function with spherical mean one, p(μ) = 0.76 + 0.96 ((1+μ)/2)³. The first moment is 0.144 and the fraction of the beam scattered backwards is 0.395. For each channel of the albedo ω, use

    a = √3 (1 − 0.572 ω)
    b = √3 (0.428 ω)
    D' = −a D + b U + 0.605 ω exp(−x)
    U' =  a U − b D − 0.395 ω exp(−x)
    D(0) = U(T) = 0

Solve both boundaries together with modes decaying inward, eigenvalues ±√(a²−b²). The green mode decays almost as fast as the direct beam. Use the divided difference in that limit. The two-colour additive target fits nonnegative coefficients for the returned RGB. The slab has no lateral transfer between neighbouring columns. It cannot repair a silhouette.

The reference integrator agreed with the modes to 3.6e-6. The matched shot at frame 22 loses the bright gold flecks over the upper jaw. A hard triangular blade survives in the middle. Follow that defect into the surface intersection.

## One cut for the camera and the sun

The rasterizer uses a signed distance interpolated over the triangle. The older indirect-light rays accepted or rejected the entire triangle based on its centre. An all-or-nothing decision at this stage varies with triangulation. A single 36 cm square split diagonally can contribute different shadows on each side of the diagonal.

For every partial eight-triangle leaf, store the three signed distances per triangle in the unused vertex rows of the empty tiles. There are 184,320 free rows and at most 131,072 rows of distances. Tag the count word of the leaf. At a candidate hit use unnormalized barycentric coordinates to test the interpolant before accepting, tightening the depth or returning a shadow. Equality is solid. Refit preserves the address and counts only triangles. Standard leaves retain their original layout.

The test places one triangle at 1 m and a second at 2 m. Three probes at x = 0.25, 0.50 and 0.75 m should respectively find the rear, front and front triangles. Only the last two should block a 1.5 m shadow ray. All six comparisons pass on the device. The full mesh exchange must load the same version of the intersection code as the camera and the probe.

## Fresh faces, carried by the bed

Sort the material removed in each column into a surface-connected interval and a buried deficit. Uncovering the surface makes it recede. The buried deficit opens a cavity. Once the last grains leave the top, the lower face is exposed. No open height remains where there is no material to bridge it. A column can drop by the entire height of a previous void as that surface ceases to exist. This is a change of the visible surface. The free grains themselves still fall under gravity.

Texture coordinates follow the moving sand by integrating back through the same staggered velocities that moved its volume. Use a quadratic spline along a face's velocity axis and a linear one across it. Differentiation of the quadratic gives a difference of linear splines. The resulting divergence is the bilinear interpolation of the discrete flux differences. Integrate a full step with Heun and take only the fraction of the last step elapsed at the shutter time.

With each face bounded by 0.1875 cell per step, the velocity increment has Lipschitz bound k ≤ 4 × 0.1875 = 0.75. If a difference of unit length e advances in two Euler steps to u and v, then

    e·v ≥ e·u − k |u| ≥ (1 + |u|² − k²)/2 − k |u| ≥ 1/2 − k²
    e·(e + v)/2 ≥ 3/4 − k²/2 ≥ 0.46875

The bound is for one continuous update. Also test the actual triangles after composition. In five views of the first fully lit take, there were zero flipped triangles. Independent integration differed by at most 0.008 mm in material position and 0.020 mm in the transported erosion signal. The corner case at a disappearing cap needs a separate check of layer identity.

Use [EON rough diffuse reflection](https://jcgt.org/published/0014/01/06/paper-lowres.pdf) in Loft's existing OpenPBR library. Convert the albedo to the convention of the evaluator, use the same strata in the indirect-light mesh and filter narrow ripples along the surface footprint. Where detail disappears into the footprint, add its variance to roughness.

## Dust at first contact

[Royer and colleagues](https://arxiv.org/abs/1012.2399) and the [X-ray experiments by Homan and colleagues](https://arxiv.org/abs/1412.2907) informed the distinction between moving bed, detached sand and entrained gas. The sizes and loading conditions in those experiments differ from the shot. The following approximation is specific to this scene.

In the first plume study, issue the near-field spray from the most recent *completed* release. Split the optical area over two surface steps. Weight the donors by their compression, predict the rising surface to each random birth time and deposit the grains in the same folded volume the camera and lights sample.

Use a rolling parcel of air with excess velocity decaying on a carrier time τ. With age t, the cumulative drift time is b = τ (1−exp(−t/τ)). A turn rate per unit distance 1/L gives a total turn θ = b |v| / L. The displacement over that arc is the velocity rotated by half the turn and multiplied by b sinc(θ/2). The wind takes over during t−b and the fine grains settle relative to the air. This is an analytic local approximation to entrainment. It does not solve pore pressure.

At packing fraction 0.56, diameter 50 μm and extinction efficiency 2, projected area per cubic metre of bulk sand is 3 × 0.56 × 2 / (2 × 50 μm) times the suspended volume fraction. Thus each ppm contributes 0.0336 m²/m³ before residence and aperture losses. Treat this as an effective fine fraction for the near-field model.

In a 42 × 44 m region up to 19 m above the bank, frame 18's integrated extinction rose from 84.4 m² to 324.9 m² at 52 ppm. By frame 56 the corresponding measurements were 2,991.5 and 3,009.9 m². The stronger layer clouds the first appearance of the lip. Compare 0, 10.12, 52 and 107 ppm with the same motion. Measure the shadowed volume after a full render, since a compute-only pass omits the sun map.

## What the jaw can actually feel

With the vertical solver alone, the median horizontal displacement of the deeply excavated surface was less than a millimetre. The oblique mouth was lifting sand but transmitting almost no traction. Measure at the previous and current ends of the step whether each column is bearing on its floor. Average the two fractions across each face. For a lip direction **n** with positive vertical component, the impulse delivered horizontally per unit vertical impulse is

    nₓ𝓏 min(1/nᵧ, μ/|nₓ𝓏|).

Here μ is the skin friction already used for launching grains. Divide by exactly the moving depth that takes the vertical impulse. A detached slab keeps its horizontal velocity in flight. The grid flux bound still refers to the full interval. Gate each endpoint of the pressure difference before subtracting. Otherwise pressure underneath one floating column can still pull on its attached neighbour.

For the jaw, measure the change in *supported* load. Use the folded tip of the current stroke, even if the actuator is open. Look up only the previous completed pose of the first, uncoupled solve. The local change in overburden height is the change in inventory minus the thickness of any falling cap, bounded below by minus the static depth of the probe. Average it with the same vertical stress kernel used to spread pressure from the rim. The unloaded part beyond the simulated patch contributes zero change. This is one correction of the stroke, with the resulting time series used for a second sand solve.

The first oblique test gave 0.227 m of travel and 0.170 m of additional jaw reach. The independently integrated load differed by at most 0.00000016 m. Both of the outstanding motion checks passed. Separating the endpoint pressures subsequently changed the intake from 282.32 to 281.32 m³. With that correction, removing the entire landing left the same 44,803 early flights.

## The triangle at frame 22

Trace the pixels through the actual lens. The upper left blade was a visible piece of bed. In the original 768 × 384 view, pixel (330,224) saw about 35 cm of sand with 3.64 m of empty space underneath. Across the same remnant at (320,190) the thickness was about 1.46 m. The leading surface was still 1.85 m in front of the lip. Moving the cut a few pixels or adding motion blur could leave that entire area opaque.

Instead, separate the unsupported layer as the free span opens. Preserve the column in the solver until the sand is irreversibly charged to the mouth. In a terminal interval where the last material disappears, advance the old upper surface under gravity while reducing its occupied thickness. A new floor may appear metres below that surface in a single frame. No grain has that velocity.

## How the floor, grains and light meet

There are two different clocks. The void in a rendered terrain triangle varies linearly between the two recorded surfaces. The unsupported slab itself falls on a parabola. Using the parabola twice put the floor 2.13 mm too low halfway through an ordinary 24 Hz fall. A gap can also close and reopen between two positive endpoint heights. Solve the time of the first collision with the moving floor before deciding whether the new release has happened. A ramp that starts at the beginning of the tick showed the opening up to 10.85 ms early.

A column of upper thickness h loses a fraction q of its support as the gap opens. Lower its drawn surface by q times the sum of h and the *interpolated* air gap. Distribute qh × 0.72² cubic metres among the suspended samples. The first pass used the bed’s tent basis in the ground plane, with an independent depth stratum. Ebb uses a quadratic spline for both removal and release. Foothold bounds the local removal where the surface and the spline disagree. Evaluate the top at the free-flight time. The sample can scatter over only the part of the shutter for which it exists. It still owns all of its mass.

The initial contour erased the surface even where the remaining sand should have hidden the sky. Keep a recessed floor and cut the opening only inside both the aperture and the swept lining near the thin edge. Inset it by half a column diagonal. The same signed clearance reaches the camera, shadow map and ray intersections. Check the diagnostic colour IDs on lossless PNGs. Chroma subsampling near blue tooth edges produced false misses in the WebP previews.

### How much light gets through a sheet

A compact bundle with optical depth z intercepts a fraction 1 − exp(−z) of its projected area. Independent grains in the same volume would sum to z. Use the ratio to adjust the optical contribution while leaving the solver's mass untouched. Stretch divides the initial bundle length by 1 + age × launch speed / 0.72 m. This is an unresolved coverage model. A 32 cm initial bundle is a shot assumption. It does not prescribe a sand grain diameter.

The exponential bridge also appears in [Sundqvist and colleagues' treatment of clumped media](https://astro.swarthmore.edu/~cohen/papers/sundqvist_accepted.pdf#page=3). The distinction between freely spreading and clustered granular streams comes from [Waitukaitis and colleagues](https://arxiv.org/abs/1006.1371). Neither paper calibrates the fabric of this dune.

Each 25 cm voxel receives projected area. Its extinction is stored once at full precision for both light paths. In the sun direction, integrate a direct beam and two diffuse fluxes through the finite column. Evaluate decaying modes from opposite ends so a thick cell never needs a growing exponential. The green mode nearly coincides with the direct beam. A series expansion for their divided difference avoids a subtraction of near-equals. The first camera pass read the same extinction and a packed RGB source. Integrate the source over each viewing interval in transmittance order with the other dust. The 128³ source and extinction array occupies 16 MiB. The two diffuse fluxes approximate multiple scattering and do not transport light sideways between columns.

### The crest

In a six-way omission test, removing the high crest suppressed the paired bright wings at frame 46. Removing the shoulder layer left them intact. The filtered vertical impulses in opposite sectors of the launch differed by more than an order of magnitude in the first few tenths of a second. A common flight time was hiding that difference.

Read the filtered impulse J after four discharge ticks, or at the present instant for a younger front. Compare it with the momentum J₀ of a one-tick slice of the curtain at the existing front speed. On a ray of height h, set the extra distance for the flight clock to

    0.75 (J₀ − J)/(J₀ + J) × h²/(h + 2R/k)

Here R = 8.1 m and k = 0.59 is the expansion slope. A sector widening with height entrains an extra mass proportional to h. Its integrated delay therefore begins quadratically. The denominator limits the derivative of the correction to ±0.75 at fixed impulse, so the front travels monotonically up that ray. Both the advancing curl and its feed read this clock. This bounded delay is our approximation for the shape of the upper cloud. It leaves the donor accounting and the second bank alone.

## Contact in Ebb

The first full render hid three problems in a bright ring. On the left a steep sheet looked like a sliver of wood. On the right the lower lip seemed to float. Across the falling sand, narrow diagonal stripes moved with the light. Keep the backlit crest. Follow each defect to its own source.

### A face that can crumble

A released column contributes its physical volume times a separable quadratic B-spline. The basis samples in each dimension are ¾ − r² for |r| below ½ and ½(1½ − |r|)² up to 1½ cell widths. Use the same weights to lower the surface and the inverse of their cumulative distribution to place the grains. A second row of samples represents packed sand exposed on the steep side of a cut. It carries no free-flight velocity. Where a neighbour loses more support, expose up to half the step exceeding the friction slope, limited by the extra drop and the solid material still present. Take the maximum over the eight neighbours so a corner pays once. This is a change in how the existing bank is drawn. The mass of the packed row stays in the bank.

An early implementation got every vertex right and the volume wrong. Changing the mesh pitch from 36 to 72 cm inside a spline footprint gave the two adjacent columns 31/32 and 33/32 of their intended integrated weights. The existing 257 × 193 mesh has enough knots for a 36 cm pitch over the entire 64 × 48 contact patch and its support. The outer knots spread into the distance. Anchor the packed samples to the actual deformed triangles with the same diagonal and signed cut used in the camera. A second estimate of that height buried grains in the solid or left them floating at a crest.

### One supply of spray

The broad shoulder pressure falls before the lip clears the sand. A test at solver tick 55 found 27 closing contacts on the leading edge. The previous pressure gate excluded 24, including a site with over 4 m of material. Lowering the pressure threshold would still miss those with no broad pressure.

Each of the 80 moving crown points now projects onto at most 16 nearby bed cells. Take the positive closing velocity c along a site’s separation vector d. Soften the direction over half a cell and taper by max(0, 1 − |d|²/1.44²) with distances in metres. The largest contribution at each site wins. Use the larger of c²/2 and broad pressure per unit density. These estimate the same load. Compare with the weight per unit density of 2.35 m of loose sand. An empty column and a site within the exposed bore cannot launch a sheet.

Divide the previous completed release into 64 sectors. Distribute a cell’s demand over its eight nearest sectors with a cubic B-spline. Use these same links in reverse to return each sector’s share. For normalized occupancy x capped at 2, the available fraction is x(1 − x/4). Pressure redistributes that fraction. An unspent share stays behind. At each site, surface rise, erosion and the edge sweeping over a cell set the chance of a grain escaping. With settling speed 0.198 m/s, interval Δt = 1/24 s and spacing Δx = 0.72 m, use

    1 − exp(−(rise + erosion)/(0.198 Δt) − c Δt/Δx)

For the direct component, match the crown’s local normal velocity and limit frictional pickup along the tangent to 0.62 times that speed. Blend with the bulk jet by the ratio of the local ram pressure to the sum of the two pressure estimates. Carry the spray through the fraction of the interval between measurement and emission. Without this displacement fast grains begin behind the lip. The final near-field setting is 72 ppm. That number is an artistic choice for this lighting.

The air on the outside clears the measured 80-ray outline of the three lobes. The cylindrical approximation resumes behind the head. At the skin, sample the contact history of the material point on the lip. A grain which has slipped by d = g t²/2 metres since contact retains a fraction max(0, 1 − d/1.44)². Only the stronger of this surface coverage and the deposited dry load changes the reflection. This is a coating model and creates no extra physical release.

### The stripes came from sunlight

The principle of integrating optical response over a segment appears in [Engel, Kraus and Ertl](https://cgl.ethz.ch/teaching/scivis_common/Literature/Engel2001.pdf#page=2). Here the incoming light depends on the depth of a second ray through moving sand. Four times as many eye samples left the stripes intact. Removing the direct solar contribution removed them. The projected solar lattice predicted a 6.80 pixel period and −34.7° tangent. The measured period was 6.76 pixels at −33.69°.

Store the direct and sky visibility in two bytes, the solar prefix in a 16-bit positive float with a rebased exponent, and extinction as a full float. A clear cell still has an upstream shadow. Across a solar step of length h, linearly interpolate cumulative depth and add ½ h u (1 − u)(σ₀ − σ₁) at fractional distance u, the exact correction for a linearly varying extinction. Apply a quadratic filter on the projected vertical axis. Evaluate the two diffuse fluxes at this reconstructed depth. Apply the full extinction when tracing the sun and the chosen volume fraction when tracing the eye.

For frame 20 at 768 × 384, fit a quadratic background plus sine and cosine in four 55 × 55 windows. Use an 8 pixel Gaussian weight on the residuals. Centres (285,215), (290,210), (299,201), (306,192) use respective periods 6.89, 6.80, 6.70, 6.67 pixels at −34.7°. The mean fitted amplitude and the standard deviation over the wider patch are in 8-bit luma codes from the lossless images.

| Solar reconstruction | Stripe amplitude | Wider contrast |
| --- | ---: | ---: |
| Interpolate shaded cells | 3.64 | 25.50 |
| Shade after interpolation | 2.01 | 25.60 |
| Also reconstruct vertical density quadratically | 0.68 | 25.49 |

For the final moving lip, refine the mineral response over four equal subintervals of each occupied camera step. A variable subdivision count derived from the first jittered density introduced bias. Against a 16-subinterval replay, it raised error in the illuminated sheet. On frames 19, 20 and 21, fixed four reduced the RMS differences from 1.06, 1.04, 0.89 to 0.22, 0.21, 0.20 luma codes respectively. Each comparison uses the union of pixels changed by either estimate relative to this reference. All three share the same initial occupancy test, so they cannot measure a missed thin feature between steps.

### Scope of the checks

The body path is authored. Its measured motion loads the cover and the returning load changes the mouth opening. The bank evolves on a grid. The free grains use ballistic arcs, contact and a rolling approximation for airborne dust. The optical model has no lateral multiple scattering between solar columns. This is a shot-specific approximation. Neither the drive nor the dust solves a complete coupled three-dimensional continuum problem.

## The first bite

At the centre of frame 16 only four columns in Ebb had begun to break up. Weighted by released volume, the average upper layer was 3.66 m deep, the average opening under it was 0.453 m and the average age of the fall was 29.8 ms. Gravity moves a particle starting from rest just 4.4 mm in that time. The mouth can cut a large pocket before the sand above it has had time to pull apart. Ebb scattered 3.09 m³ at this instant. That small bright thumbprint preceded the main failure.

### A bank that has time to break

Let h be the upper layer depth, g the opening underneath and t the time since that particular patch lost support. Use the motion of the bed to date the event, including a second separation after contact. The gap first makes a fraction of the material eligible to fall. A second factor limits how much has broken into visible grains. In metres and seconds,

```
L = 0.12 + 0.08 h
q = smoothstep(0.5 L, 1.5 L, g)
H = max(0.018, h)
ε = 4.905 t² / H
C = smoothstep(0.16, 0.49, g / H)
released depth = h q [1 − (1 − C) exp(−100 ε)]
```

The exponential assumes a distribution of failure strains with a mean of 1%. This is an artistic calibration. The dimensionless fall distance estimates separation within a column. A deep enough undercut opens it even at short times. The unreleased fraction remains in the surface. None of this changes the measured intake. In particular, an increase in suspended sand does not provide an additional source of dust.

| Film frame | Time from start | In the falling sheet | Taken by the mouth so far |
| --- | ---: | ---: | ---: |
| 16 | 0.688 s | 0.35 m³ | 1.35 m³ |
| 18 | 0.771 s | 27.80 m³ | 22.23 m³ |
| 19 | 0.813 s | 38.63 m³ | 54.21 m³ |
| 21 | 0.896 s | 86.10 m³ | 163.47 m³ |
| 23 | 0.979 s | 56.41 m³ | 253.42 m³ |
| 30 | 1.271 s | 30.06 m³ | 281.32 m³ |

Frames start at zero. Times refer to the centre of the shutter. Add 1.25 s for the time on the simulation clock. The values are read from the GPU. The instantaneous sheet includes sand that can still settle back onto the bank.

### Keeping the floor under the shelf

The bed's linear interpolation and the grains' quadratic footprint agree in total volume. At a particular knot one can still remove more than the other holds. A global change to the bed basis made untouched slopes move when the first grain fell. Instead, apply a local correction only to the material removed.

On an integer axis the quadratic weights are 1, 6, 1 divided by 8. On a half step both bases use equal halves. For each tensor product term with contributing column j, take the central index on integer axes and j on half axes to form the local index i. Treat mineral thickness and void depth separately. H is available depth, W is the requested removal and 0 ≤ W ≤ H. Use

```
T(i,j) = min(Hᵢ, Wⱼ) + max(0, Wᵢ − Hⱼ)
```

When the second term is positive, the first is at most Hⱼ, so the total is at most Wᵢ. Otherwise the total is at most Hᵢ. Exchanging i and j gives T(i,j) + T(j,i) = Wᵢ + Wⱼ. The reverse contribution has the same weight and integrated triangle area. Ghost columns carry the original 4.2 m of material with no gap or request. The sums therefore agree across the edge, too. An untouched bed receives exactly zero correction.

In 12 sampled exposures the original reconstruction overdrew a knot by as much as 0.4584 m. In Foothold the new maximum was 1.91 µm, with at most 1.799 m³ reassigned in a single exposure. The test integrates the actual triangles as well as checking each knot.

### What happens at a sharp face

In Repose, frame 16, 106 of the 1,024 falling samples began below the retained surface. The worst missed it by 55.6 mm. The test for packed grains had passed. In Foothold the source column is raised just enough to clear the actual triangle while preserving all the vertical separations. After a lateral kick, a grain that ends inside another retained triangle sticks there. The signed aperture still lets it fall through the open bore. This checks endpoints. A fast grain can still cross a thin obstacle between endpoints.

### Why a diagonal line survived

In Foothold, the remaining line in frame 19 lay on the upper left of the hole. A reconstruction of the grazing camera ray put the background almost three metres behind the foreground shelf in adjacent pixels. The signed clearance was positive on both faces. Increasing the number of light samples could never remove that discontinuity.

The steep face was represented by one row of packed granular material. In Talus, share that representation with supported neighbours before building the drawing surface. Let P be the represented thickness, R the remaining unrepresented solid thickness and D the drop from the opening. For each neighbour, update Pᵢ with a contribution

```
s = 1 − smoothstep(0, 0.62 × 0.72, max(Dᵢ, Dⱼ))
Δᵢⱼ = wᵢⱼ s clamp(Pⱼ − Pᵢ, −Rⱼ, Rᵢ)
```

Use the same old values in both directions. The weight is ⅛ across a side and 1/16 across a corner. Swapping the indices reverses the sign. The sum of the eight weights is ¾, so no column spends all its thickness or receives more than its capacity. At a fully supported straight edge one quarter moves to the next row. At frame 19 the central sample went from a single 1.86 m step to 1.39 m followed by 0.46 m. A deeper undercut closes the exchange. The falling layer and its velocity are untouched. This stencil represents the visible breadth of the granular edge. It does not diffuse actual sand back across the hole.

For a before and after test, use a 1920 × 960 centre exposure at frame 19. Follow x = 847 + 0.85(y − 440) for rows 400 to 465. Subtract the mean in the central nine pixels from the mean of two strips 10 to 20 pixels on either side. Search ±24 pixels horizontally so sliding the edge does not count as removing it. The strongest signal went from 10.63 to 3.67 luma codes. At the original trace it fell from 10.03 to 1.38. Across frames 14–30, 38, 45 and 63, the falling buffers were identical and the largest packed-volume difference was 2.39 × 10⁻⁷ m³.

The five-sample film shutter gave 10.72 and 3.68 luma codes on the same test. Across the first 72 film frames, only frames 16–46 changed. At frame 18, the largest change, 1.61% of pixels differed by more than three luma codes. The largest increase in RMS difference between successive frames of a continuous shot was 0.79%. This screen-space measure can flag a discontinuity. It cannot rule out a local flicker.

### Wind across the unbroken dune

The grid on the undisturbed slope disappeared when the wind ripples were disabled. Removing grain or bounce light left it visible. Four gently diverging wave directions now contribute to one complex phase z = ½ Σ exp(iθⱼ). Normalize softly with w = z / √(|z|² + 0.45²) so ripples die away where directions cancel. Three harmonics share that crest. Their frequencies and strengths vary with the local slope and exposure.

A common phase derivative rotates the entire sum. Differences between derivatives also change its amplitude. Account for both when a pixel spans several ripples. For the resolved reference, take independent uniform relative phases and average ½ m² |w|²⁽ᵐ⁻¹⁾ |dw|² for harmonic m. Permutation symmetry leaves just the common derivative and the zero-mean subspace. Evaluate the latter on (√2, −√2, 0, 0), which has unit mean square. The three coefficients for squared mean are (0.3553401, 1.1119895, 2.0342575). For variance they are (0.5096640, 0.8704919, 1.1674952). Uniform quadrature on 32³ and 48³ angular samples agreed to seven decimal places. Redistribution of unresolved energy at partially filtered pixels is approximate.

In a 1536 × 768 frame 13, take two 240 × 200 windows at (62, 512) and (1092, 395). Subtract a cubic background, apply a Hann window and use a 256 × 256 Fourier transform. In the band with wavelengths of 6–36 pixels, measure the fraction of energy within 2.2/200 cycles per pixel of either peak of the strongest conjugate pair. It fell from 45.6% to 22.7% on the left and from 49.1% to 25.1% on the right. RMS contrast in that band rose from 2.23 to 2.45 and 1.79 to 2.14 luma codes. The new surface has less repetition at slightly higher contrast.

### Seeking in the gallery

A previous exposure could leave a vent age 1.6875 s out of date when the gains were muted. At exactly 0.5 transport the lighting could also read old density. Switching the preceding frame changed 24,645 toe columns and 751,429 density voxels in the diagnostic. All three discrepancies are now zero. The graph clears the list of falling columns at 6 s even after a backward seek into an active plume.

## Reproduce the shot

From the workspace root, run a fresh take into a new directory whenever the shaders or solver change. The resume check compares the plan. It has no knowledge of source edits.

```sh
bash tools/loft-verify/salt_maw/drawdown.sh out/sandworm_atlas/tide-master --tide
```

The 348 frames use 24 fps and a shared simulation origin of 1.25 s. The travelling opening lasts 31 frames, the portrait 41, then the profile 276. Shoot five, four and two linear-light samples per frame respectively. Grade once with Oasis. The outer contour is three lobes, the interior uses oblique branching folds, and the wet lip loses its clear reflection where exposed grit dries it. Leave rigid clods disabled.

The first full-length negative used scene revision `809a21f2`. The graph passed 110 checks with the Tide plan. In five sampled frames (17, 19, 21, 22 and 28), 530 active donors showed no premature release. Peak age error was 0.364 µs. The largest discrepancy across all 49,601 bed vertices was 5.90 µm against an unparted replay. Peak relative suspended-volume error was 3.25 × 10⁻⁸. All 107,530 nonempty sampled voxels matched between the camera and the sun. Those checks catch disagreement between representations. They cannot validate an optical model against real footage.

The second negative used revision `4d05ab0c`. Its 117 scene checks cover an intake of 281.318 m³. Over frames 17, 19, 21, 22, 24, 26 and 28 the verifier found 858 active falling donors and no premature openings. The peak sampled falling and packed volumes were 105.16 and 37.94 m³ respectively. It found no buried packed samples within a 50 µm tolerance. Maximum vertex error was 4.11 µm. Integrating the actual triangles gave a maximum geometric volume error of 2.82 × 10⁻⁵ m³ including the air gap, and a mineral debit discrepancy of 8.01 × 10⁻⁶ m³ against the particle buffer. These compare the rendered surfaces before clipping. All 208,320 occupied voxel comparisons agreed. A separate replay on frames 18, 23 and 28 checked 26,751 lip vertices against their contact histories.

Foothold uses revision `9dc3ea46`. All 123 scene checks passed. Across frames 16 through 24, 26, 28 and 30, the independent replay saw 1,310 active release observations, no premature openings and a maximum age discrepancy of 0.379 µs. All 47,979 falling samples over retained terrain cleared it within 50 µm. Maximum geometric volume error was 4.05 × 10⁻⁵ m³ and mineral debit error was 1.87 × 10⁻⁵ m³. All 319,240 sampled nonempty voxel comparisons agreed between the camera and the sun.

The release uses Talus at `9125558d`. All 123 scene checks passed again. Over the same 12 instants there were 44,675 falling samples over retained triangles and no buried samples. More exposed cells divide the same finite pool of samples. The maximum geometric and mineral volume errors were 3.92 × 10⁻⁵ m³ and 2.19 × 10⁻⁵ m³. All 339,509 sampled occupied voxels agreed.

The last two checks bring the total to 125. Reconstruct the steep edge on the uncut mesh in double precision, visit each of its undirected links once and transfer equal amounts in opposite directions. This catches a double charge that could get past the mesh test if both the grains and the mesh used the same faulty amount. Across the 12 exposures the largest discrepancy was 1.18 µm locally and 7.26 × 10⁻⁶ m³ for total packed volume.

For the release print, only the first 114 frames can run the two changed passes. At simulation time 6 s the graph clears the active list and stops parting the bed. The shutter of frame 114 opens at 6.01713 s. The release uses all 114 fresh frames and six independently rendered witnesses at frames 114, 124, 165, 230, 255 and 347. Each witness matched the Repose source PNG byte for byte. The other 228 frames use that common source. See Frame sources in the gallery for per-frame origins and checksums.

### Large prints

The film is 1920 × 960, 24 fps, 10-bit AV1 with 48 kHz stereo audio. The four prints are new 3072 × 1536 exposures on the same shutter intervals. Frames 23 and 28 use 12 temporal samples each, frame 46 uses 16 and frame 165 uses 10. Increasing the output resolution does not increase the underlying simulation grid. Fine fangs and the wet edge benefit most. The large cloud shapes still come from the same atmospheric field.
