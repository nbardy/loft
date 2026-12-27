# A03 · Shirt light on a moving face

[Proof plate](a03_moving_radiosity_proof.webp) · [Measurements](metrics_a03.json) · [Operator](a03_moving_radiosity.py) · [Verifier](verify_a03_moving.py) · [Shader](a03_moving_radiosity.wgsl) · [Demo](a03_moving_demo.loft)

**The CPU lift gate passes across 11 frames and 22 region comparisons. Metal timing and promotion remain open.** The largest full-solve error was **2.00% at the jaw** and **0.64% at the rolled collar**. The worst frozen jaw result was off by 148.48%. The moving solution stayed within 2.96% even when scored against the less favorable endpoint of each marginal Monte Carlo 95% interval.

At +35° yaw, the frozen field returned 0.024514 of jaw lift against a fresh reference of 0.009866. A03 returned 0.009810. The 30 mm pull reduced predicted jaw lift by 40%. It recovered on the first released frame. The light field responded to both geometric motion and material switches. Neutral visits recovered the same predicted jaw lift to within 1.1×10⁻¹⁶.

| Over 11 frames, absolute relative error | Mean jaw | Worst jaw | Mean collar | Worst collar | Misses above 10% |
|---|---:|---:|---:|---:|---:|
| Frozen A01 | 28.92% | 148.48% | 2.28% | 5.49% | 4 / 22 |
| Dynamic through first | 4.04% | 4.99% | 0.79% | 0.94% | 0 / 22 |
| Dynamic A03 | **0.93%** | **2.00%** | **0.51%** | **0.64%** | **0 / 22** |

**Recurrence earns an accuracy improvement, though the simpler first return already passes the requested gate.** A03 reduces mean jaw error by 77%, improving all 11 jaw estimates. At the 35° opening, fresh paths assign 0.0007250 to later bounces, **3.80% of total lift**. A03 assigns 0.0005834, or **3.07%**. The same tail is 4.41% in the first collar pull, where A03 assigns 6.33%. Small total error coexists with a systematic underestimate at the open jaw and an overestimate near the pulled edge. The Monte Carlo share spans 3.80–5.14% across the trajectory. Relative to the first-only value, A03 itself adds 3.02–6.75%. Repeated states count separately in these frame statistics.

**What the stress test establishes**

* A fresh 262,144 paired paths per region give 5,767,168 paired regional paths, separate from the 3,711,744 paths used for the three illustrative crops. Removing the cloth's direct term from both estimates gives a tougher diagnostic. Across all frames the largest relative difference in the **indirect collar lift** is 9.04% on frame 09. This is a point estimate. Its uncertainty is not given by the interval on total lift.
* There were 112,106 aperture increases, including 1,464 complete openings, and 59,215 newly visible triangle events. These counts include repeated IDs across transitions. Direct and observed fields agree exactly wherever V=1. The worst excess a stale *additive* return would give is 0.765625. The conditional furnace peak is **1.000000000000**, with **zero overshoots**. At the combined release and turn, 12,781 vertices gained aperture and the stale control peaked at 1.609375.
* **Zero frames of lag** means every pose uses its own visibility in the same update, with zero vertices differing by more than 10⁻⁹ in E_obs from a history-free solve on the same current discretization. The largest difference is 1.75×10⁻¹¹ or less, 1.60×10⁻¹¹ on vertices gaining aperture and 1.54×10⁻¹¹ on newly visible triangle vertices. This does not establish temporal smoothness between the sampled poses.
* All 328 reported Jacobi iterates satisfy the posterior bound. Even adding the reference residual bound and the 4×10⁻¹⁴ allowance to the discrepancy, the largest ratio to its bound is 0.763. The maximum physical q is 0.819718. White takes 14–18 steps and black 9–13. Peak final residual is 5.494×10⁻¹¹ and peak posterior bound 9.137×10⁻¹¹. At 24 steps the largest f64 difference from the dense solve is 9.91×10⁻¹⁵. Tiny residuals can round to zero there.
* F and G close to the measured blocked mass with **zero binary64 row error**. Maximum |AᵢFᵢⱼ−AⱼFⱼᵢ| is 2.08×10⁻¹¹ mm². Local diagonal closure accounts for 0.301–0.354% of blocked power. Each frame includes 16–17 fully open coarse patches.
* The measured lower-to-upper arch rotation reaches 35.000° and the lip witness separates from 1.08 to 56.53 mm. The upper arch reaches both ±35° yaw endpoints. The largest rigid fit error is below 6×10⁻¹³ mm. At full opening triangle area ratios range from 0.084 to 28.595. The extension is a demanding illumination fixture, with substantial local stretch and no claim of anatomically validated tissue motion or collision freedom.

### Jaw lift in linear Y

| Frame | Motion | Frozen | Through first | A03 | Monte Carlo ± 1 SE | Frozen error | First error | A03 error |
|---:|---|---:|---:|---:|---:|---:|---:|---:|
| 00 | Neutral | 0.020534 | 0.019796 | 0.020437 | 0.020525 ± 0.000074 | 0.05% | 3.55% | 0.43% |
| 01 | Open 17.5° | 0.021426 | 0.020542 | 0.021191 | 0.021298 ± 0.000076 | 0.60% | 3.55% | 0.50% |
| 02 | Open 35° | 0.022593 | 0.018393 | 0.018977 | 0.019093 ± 0.000073 | 18.33% | 3.67% | 0.61% |
| 03 | Yaw −35° | 0.014671 | 0.012890 | 0.013278 | 0.013457 ± 0.000065 | 9.02% | 4.21% | 1.33% |
| 04 | Yaw 0° | 0.020534 | 0.019796 | 0.020437 | 0.020602 ± 0.000075 | 0.33% | 3.91% | 0.80% |
| 05 | Yaw +35° | 0.024514 | 0.009445 | 0.009810 | 0.009866 ± 0.000051 | 148.48% | 4.26% | 0.57% |
| 06 | Reset | 0.020534 | 0.019796 | 0.020437 | 0.020609 ± 0.000075 | 0.36% | 3.95% | 0.83% |
| 07 | Pull 30 mm | 0.020534 | 0.011564 | 0.012345 | 0.012104 ± 0.000058 | 69.66% | 4.46% | 2.00% |
| 08 | Release | 0.020534 | 0.019796 | 0.020437 | 0.020661 ± 0.000075 | 0.61% | 4.19% | 1.08% |
| 09 | Pull 30 mm | 0.020534 | 0.011564 | 0.012345 | 0.012171 ± 0.000058 | 68.72% | 4.99% | 1.43% |
| 10 | Release, yaw −25° | 0.015316 | 0.015058 | 0.015525 | 0.015629 ± 0.000068 | 2.00% | 3.65% | 0.66% |

### Front collar lift in linear Y

| Frame | Motion | Frozen | Through first | A03 | Monte Carlo ± 1 SE | Frozen error | First error | A03 error |
|---:|---|---:|---:|---:|---:|---:|---:|---:|
| 00 | Neutral | 1.38377 | 1.37738 | 1.38155 | 1.38875 ± 0.00149 | 0.36% | 0.82% | 0.52% |
| 01 | Open 17.5° | 1.38377 | 1.37249 | 1.37657 | 1.38371 ± 0.00150 | 0.00% | 0.81% | 0.52% |
| 02 | Open 35° | 1.38377 | 1.39395 | 1.39777 | 1.40546 ± 0.00146 | 1.54% | 0.82% | 0.55% |
| 03 | Yaw −35° | 1.38379 | 1.43053 | 1.43635 | 1.44312 ± 0.00131 | 4.11% | 0.87% | 0.47% |
| 04 | Yaw 0° | 1.38377 | 1.37738 | 1.38155 | 1.39051 ± 0.00149 | 0.48% | 0.94% | 0.64% |
| 05 | Yaw +35° | 1.39109 | 1.45959 | 1.46322 | 1.47185 ± 0.00138 | 5.49% | 0.83% | 0.59% |
| 06 | Reset | 1.38377 | 1.37738 | 1.38155 | 1.38689 ± 0.00149 | 0.22% | 0.69% | 0.38% |
| 07 | Pull 30 mm | 1.40942 | 1.46323 | 1.46530 | 1.47264 ± 0.00143 | 4.29% | 0.64% | 0.50% |
| 08 | Release | 1.38377 | 1.37738 | 1.38155 | 1.38876 ± 0.00149 | 0.36% | 0.82% | 0.52% |
| 09 | Pull 30 mm | 1.40942 | 1.46323 | 1.46530 | 1.47314 ± 0.00143 | 4.33% | 0.67% | 0.53% |
| 10 | Release, yaw −25° | 1.38377 | 1.42883 | 1.43451 | 1.44030 ± 0.00137 | 3.92% | 0.80% | 0.40% |

Frames 07→08 isolate release. Frames 09→10 release the same collar while turning the head. The proof plate shows the latter. The bare globes, mouth and skin are diffuse transport surfaces, without the A01 optical finish.

## Question and test design

Can a moving actor keep the correct change in radiance when a black shirt becomes white, even if only 32,768 new rays are available for **coarse recurrence**? [H01, experiment 2](../../consults/H01_MID_EPOCH1_CONSULT.md) supplies the split. [A01](../A01_albedo_multibounce_lighting/REPORT.md) measured 0.0197545 through one return and 0.0205344 after recurrence at the neutral jaw. That makes later returns 3.80% of the total, or 3.95% on top of the one-return value. A 10% tolerance alone cannot distinguish a useful recurrence from one omitted altogether.

The prior prediction is that a conditional return will keep each positive lift within 10% of its fresh paired reference and the furnace peak at one. A frozen pose should miss the lift threshold on at least one motion. One bounce may already pass on broad receivers. The separate test of recurrence measures the correction in both the estimator and the path tracer. No pose or region has a fitted lighting factor.

### Theorem A3

Write irradiance divided by π as E and outgoing diffuse radiance as R E. R is diagonal per channel. Let b and b_c denote 1−V and 1−V_c from the **current** geometry. Assume nonnegative F_c and G, with F_c 1 = b_c, G 1 = b, and nonnegative row-stochastic P. Elementwise products below use ⊙.

    E_c = D_c + F_c R_c E_c
    u_i = (E_c,i − D_c,i)/b_c,i    if b_c,i > 0, else 0
    E_obs = D + G R [D + b ⊙ (P u)]

**White furnace.** Take D=V, D_c=V_c and R=R_c=I. For any previous conditional field in [0,1], initializing E⁰_c=V_c+b_c⊙u_old gives V_c≤E⁰_c≤1. Jacobi preserves this interval since 0≤F_c E_c≤F_c 1=b_c. Thus 0≤u≤1 at every step and at the passive limit. A zero blocked row carries no return. Convexity gives 0≤P u≤1, hence V+b⊙P u≤1. Applying G once gives E_obs≤V+G 1=1. At V_i=1 the new inner and observed values both equal one immediately. This proof needs no strict contraction and allows a closed white component. It does not assert uniqueness there. A switch from bright physical lighting into the furnace resets history to the furnace supersolution.

There is a simple failure witness. In a furnace, transporting the old additive bounce unchanged can give V_new+1−V_old at the newly exposed point. Every increase in aperture becomes excess. The conditional operator charges that inherited intensity only against the current blocked fraction. This is an upper bound. A partially exposed receiver can still be too dark if interpolation misestimates the conditional field.

**Iteration error.** Set T=F_c R_c and r=D_c+T E_c−E_c. For a nonnegative matrix the infinity norm is its largest row sum. Take q=max over rows and RGB channels of F_c ρ_c. If q<1, the convergent Neumann series gives a unique solution and

    (I−T)(E*_c−E_c) = r
    ‖E_c−E*_c‖∞ ≤ ‖(I−T)⁻¹‖∞ ‖r‖∞ ≤ ‖r‖∞ / (1−q).

The verifier evaluates r on the very iterate returned. It compares each bound with a separate binary64 dense linear solve and records that solve's residual certificate too. The comparison allows the latter bound plus 4×10⁻¹⁴ for roundoff. These are floating-point checks of a real-arithmetic theorem. Normalizing by a small b_c can amplify an error in E_c. The recorded observation error therefore passes the actual difference through the entire prolongation and gather. No part of this bound controls spatial bias.

### Discrete construction

* The input is the original 63,031-vertex Lane 31 Elba carrier plus the 1,681-vertex diffuse floor. All 115,481 opaque actor triangles and 3,200 floor triangles participate. Transparent caps and groom are excluded as in the A01 diffuse experiment. The same optical priors, two extended discs, affine sky, 370 mm gate and 8°/−2° camera apply throughout.
* The [pose module](a03_pose.py) uses [Lane 28](../../../overnight_continuum_shape_3x4/wave_b/lane_28_diffeo_expr_transport/METHODS.md) material correspondences, its dark roar track, measured screw axis and the Lane 31 fine stencils. The recorded arch rotation is only 15.88°. The extension to 35° includes 14 mm of forward slide, a −18° cranial nod and a tapered soft-tissue residual. Yaw integrates a neck twist relative to fixed clothing. A front pull of 30 mm curls the two walls of the rolled edge upward by 10.5 mm. These are new stress motions. They do not inherit Lane 28's collision certificate. The verifier measures the angles from fitted rigid upper and lower arches and rebuilds changed normals, areas and the entire BVH.
* Every frame recomputes **G, D and V** with 64 rotated cosine directions at each of 64,712 vertices, 4,141,568 fine rays before disc visibility. A01's f64 kernel integrates both projected discs on 24 spokes with radial edge refinement. Misses also integrate the affine sky. The hit triangle receives the entire sample by barycentric splitting. Rounding two coordinates downward to a dyadic grid and assigning their complement to the third makes the fine row sum exact.
* Split by material and rest position, then by weighted median in position and 32 mm times normal. There are 232 skin, 184 shirt, 32 internal and ocular, and 64 floor patches. This allocates extra resolution near contact. Identity is fixed while area and centers move. Per patch, permute 64 equal strata of the current lumped vertex-area distribution against 64 cosine directions. Hits deposit barycentric mass into H. Escapes measure V_c and the vertical sky moment. D_c uses that sky integral and the current area average of fine disc irradiance. R_c uses the same area restriction.
* The symmetric power seed from A01 is Cᵢⱼ=AᵢAⱼ(Hᵢⱼ+Hⱼᵢ)/(Aᵢ+Aⱼ), plus 0.0005 Aᵢ b_c,i on its diagonal. For target t=A⊙b_c initialize x=1 on blocked rows and zero elsewhere. Apply 16 simultaneous x←x⊙√(t/(x⊙Cx)) updates on positive rows, then one x←x⊙min(1,t/(x⊙Cx)) cap. Scaling **both** endpoints preserves symmetry and guarantees xᵢ(Cx)ᵢ≤tᵢ after the cap. Divide by Aᵢ and put any row deficit on the same patch. Off-diagonal entries round down to multiples of 2⁻⁵² with exact diagonal closure. The ideal power matrix is symmetric. The report measures the absolute reciprocity defect introduced by finite precision.
* The four nearest current centers within each material partition receive normalized inverse-square weights. Dyadic closure enforces P 1=1. Carry only the previous conditional field and start at D_c+b_c⊙u_old. The live timeline alternates 0.82 and 0.04, with both interventions initialized from the same previous live state. The f64 solve stops at a certified 10⁻¹⁰. The separate 24-step test measures the fixed dispatch budget.

### Reference and registration

The frozen arm reads A01's actual packed polynomial on the same material vertex IDs. It follows current geometry in the camera and retains its neutral illumination. The dynamic single-return arm evaluates D+GRD. All three arms use the same camera hit, interpolated reflectance and current triangle barycentrics. At the jaw, changing the shirt contributes exactly zero direct skin lift. The rolled collar is itself cloth, so its outgoing response includes the direct reflectance change. Jaw lift is the cleaner test of indirect transport.

First resolve the frontmost triangle at 1024² in the inherited CPU rasterizer. Evaluate region cuts on the rest-space attributes of that current hit. The jaw is A01 skin with |x|<53, 170<y<210, z>85 and nᵧ<−0.50. The collar is the front garment band with |x|<75, y>130 and z>55, all distances in mm. Neither region enters lighting. Lift is the mean white minus black outgoing linear Y with coefficients (0.2126, 0.7152, 0.0722), before exposure.

The [paired path tracer](a03_paths.cpp) draws 262,144 registered camera samples per frame and region. Each continuation samples both discs in area independently, samples one cosine direction, traces on continuous triangles and uses compensated 0.67 survival from the fourth continuation. At every cloth hit the two path weights use 0.04 and 0.82. The path tracer shares geometry, emitter parameters, materials and the BVH. It reads no transfer, disc quadrature, P or solved illumination. The two shirts share random paths. Standard errors use per-path differences. Marginal 95% intervals cover sampling uncertainty only. Repeated neutral and pulled frames have new random seeds. The proof portraits use a separate 48 paths per visible vertex and interpolate the samples for display. Only the independent regional runs score the gate.

## Deterministic compute handoff

[Loft scene](a03_moving_demo.loft) · [WGSL](a03_moving_radiosity.wgsl) · [Packing and replay](a03_device.py) · [WGSL check](wgsl_check.json) · [Loft check](scene_check.json)

The scene stores **four sets of unsolved pose data**. Change `state_index` to select 0 for a 35° opening, 1 for −35° yaw, 2 for a 30 mm collar pull, or 3 for release with −25° yaw. `shirt_albedo` varies continuously from 0.04 to 0.82. `bounce_order` selects direct (0), through first (1), full (2), or the unit diffuse furnace (3). The neutral A01 solution and the reference images never enter the scene.

The host supplies per-pose [coarse rows](coarse.bin), [symmetric seeds](seed.bin), [fine rows](fine.bin) and [gather rows](gather.bin), plus one [triangle index list](corners.bin). Seed and gather tables begin with four absolute CSR headers. A seed edge uses a u32 column and the bits of a float32 weight. A fine edge uses one u32. Its low 16 bits are the vertex ID and high 16 bits are its positive count in 1/65,536 units minus one. Rounding cumulative mass and differencing adjacent rounded values leaves each row total unchanged. The decoder verifies this against V. This saves half the original bytes per edge.

Only the initial history comes from the load table. Each frame rebalances the current symmetric seed, carries forward the previous conditional return, solves 24 RGB Jacobi steps, writes per-row residual and row norm diagnostics, prolongs, gathers and draws the current triangles. Each CSR reduction uses 32 lanes in fixed stride order followed by a fixed 16/8/4/2/1 tree. There are no floating-point atomics. The shader takes J=E_c−D_c directly from the incoming sum before adding D_c, avoiding cancellation, and explicitly handles a zero denominator. A multiplicative reserve of 1−2⁻¹⁵ on the two f32 transport matrices protects against roundoff. The f64 operator closes exactly. The CPU replay uses the actual serialized files and emulates that tree, including the reserve. It cannot certify compiler fusion, device reproducibility or Metal timing.

This is a host/device split. The CPU verifier traces newly deformed geometry for every sample of the sequence. The standalone demo switches among four captured visibility inputs and solves on demand. It does not build the acceleration structure, trace arbitrary live deformations on the GPU or upload changing topology. A production host would have to refresh all four inputs together, keeping patch IDs stable. The demo output is diffuse only. Neither the optical finish nor the groom is included.

Both requested checks pass with no diagnostics or spatial warnings. All 16 static schedule records, including the two loops, report deterministic execution. Maximum storage count is five, or at most six counting the live-parameter table separately. Workgroup scratch peaks at 512 bytes. The four-input demo reports 85.97 MiB of tables. The shader and scene pass the inherited species-token scan with zero matches, and the scene contains no double-slash comments.

The four packed poses replayed in binary32 at both albedo endpoints with maximum |ΔE_obs| of 7.06×10⁻⁵ and maximum per-pose RMS 5.05×10⁻⁶ relative to the converged binary64 fields. The largest physical 24-step residual was 5.96×10⁻⁸, giving a reported posterior estimate up to 3.31×10⁻⁷. The packed furnace peaked at exactly 1, with maximum conditional intensity 0.999969. The test concerns passivity, not convergence to a unique white solution.

### Timing model

For K symmetric seed edges including L stored diagonals, count logical accesses after row-uniform broadcasts. One-time history load is 32×512 bytes. Per frame the warm pass uses 84×512, 16 scaling sweeps and the cap use 17(12K+56×512), symmetric closure uses 20K+12L+44×512+8, Jacobi uses 24(24K+80×512)+16×512 and the residual check uses 64K+80×512. Total **B=864K+12L+3096×512+8 bytes** over 44 coarse dispatches. This counts logical payload, not cache misses. The 24 sweeps perform 24K RGB multiply-accumulates. Fine prolongation and observation add at most 184×64,712+20M bytes for M uncompressed fine edges. Drawing adds 52×346,443 bytes before render targets. Parameter traffic, cache reuse, shared memory and occupancy effects are outside these counts.

For an assumed net ray rate r in millions/s, effective bandwidth w in decimal GB/s, and scheduling cost d in µs per dispatch, the serial coarse estimate in ms is

    t = 32768/(1000 r) + B/(10⁶ w) + 44 d/1000.

The ray rate would have to include the cost of producing the seed for this to model the whole coarse stage. This bandwidth model omits extra arithmetic and barrier stalls unless already reflected in w. Rate triples are sensitivity assumptions, never measurements. It excludes fine visibility, acceleration updates, host transfers, display and all other frame passes.

### What the 0.4 ms budget requires

The measured sparsity gives **10,462–12,973 seed entries**, 251,088–311,352 RGB edge multiply-accumulates for Jacobi, and 10,630,280–12,799,772 logical coarse bytes per frame. These 32,768 rays are in addition to the fine gather. For a prospective M4 Metal implementation the model gives these conditional estimates.

| Effective GB/s | M rays/s | µs per dispatch | Coarse ms | Fine prolongation + gather ms, before visibility |
|---:|---:|---:|---:|---:|
| 200 | 400 | 1 | 0.179–0.190 | 0.451–0.487 |
| 120 | 200 | 2 | 0.340–0.359 | 0.753–0.812 |
| 80 | 100 | 3 | 0.593–0.620 | 1.130–1.218 |

At 120 GB/s and 2 µs per dispatch the worst sampled pose needs **more than 159.6 M coarse rays/s** with seed generation included to stay under 0.4 ms. At 200 M rays/s the fine cosine rays alone would cost 20.71 ms. Even allowing zero time for disc shadows, acceleration maintenance, uploads or other work, budgeting the middle row's upper estimates plus about 0.15 ms of index and vertex traffic leaves about 10.68 ms, requiring roughly 388 M fine rays/s. **The 12 ms frame target is unverified.** The high-value next experiment is to measure or reduce fine visibility cost while preserving the first-return accuracy. No GPU render, profile or timing run was performed.

## Reproduce

From the Loft workspace root, with the original completed A01 lane and Lane 28/31/35 assets available, run the following. The wrapper holds the host light lock, uses the specified one-core agent-build and offline uv environment, disables bytecode writes, and directs its temporary files to this lane. The only compiled helper is the local C++ path tracer including A01's read-only BVH. The verifier runs both offline checks as part of finalization. The commands below also show how to repeat them separately.

```sh
D=out/campaign_12h_continuum_frontier/epoch_1/A03_dynamic_moving_radiosity
bash "$D/cpu.sh" verify_a03_moving.py
target/lab/loft wgsl-check --forbid-holes --json "$D/a03_moving_radiosity.wgsl"
target/lab/loft check "$D/a03_moving_demo.loft" --offline --json
```

The lossless frame arrays and [per-frame log](frames.json) precede plate composition. Use `bash "$D/cpu.sh" verify_a03_moving.py --finish` to repeat packing validation and plate composition with those results and the retained reference arrays. The q95 WebP is for publication only.
