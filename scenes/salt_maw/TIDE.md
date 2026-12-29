# The roof gives way

The first thing to move is a line in the sunlit face. A shelf of sand runs out of support, drops, and breaks into a heavy amber curtain. One side catches the light as the high lip lifts it. Across the gap the deep red interior stays legible. Grains roll off the low lip into darkness while the shoulder drives the pale dust into the sky.

[Control film](../../out/sandworm_atlas/ingestion/Ingestion.html) · [Direction](NORTH_STAR.md) · [Previous solver](DRAWDOWN.md)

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
