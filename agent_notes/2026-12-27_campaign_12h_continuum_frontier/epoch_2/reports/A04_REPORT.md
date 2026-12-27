# A04 · Live light on a moving jaw

[Proof plate](a04_live_visibility_proof.webp) · [Measurements](metrics_a04.json) · [Speech and roar](a04_speech_roar.loft) · [Optical bench](a04_iris_caustics.loft) · [WGSL](a04_live_visibility.wgsl)

**The CPU point estimates pass the lift, release, passivity, contraction and optical gates. The 2.20 ms M4 Metal p95 remains open.** All images here are CPU studies. Device compilation, timing and rendered parity belong to the central capture.

## Scored intervention

| Quantity | Measured | Gate |
|---|---:|---:|
| Worst jaw lift error | 2.534% | ≤3% |
| Mean jaw lift error | 1.400% | <4.456% first return |
| Worst indirect collar error | 9.346% | ≤10% |
| Worst jaw after spread | 2.455% | reported separately |
| Release lag | 0 vertices | 0 |
| Unit diffuse furnace | 1.000000119 | ≤1 + 0.000002 |
| Largest physical \(q\) over the ten frames | 0.747245 | <1 |
| Largest certified observation error over the ten frames | 1.442 × 10⁻⁵ | ≤10⁻⁴ |
| Integrated iris flux, worst RGB channel | 1.54% | ≤5% |
| Integrated flux on the isolated gaze bench | 0.453% | ≤5% |

Each row below uses **262,144 paired paths per region**, 5,242,880 pairs total. The [independent tracer](reference.py) chooses a visible point inside the original material-space mask, samples both lamps and traces continuous cosine paths, sharing all paths between 0.04 and 0.82. Russian roulette starts after the fourth surface. The reference never reads the site map, live hits or solution. The metric is the absolute relative difference of **mean linear luminance changes**. For the collar, subtract each estimator's own direct change before taking the ratio. Otherwise direct cloth brightness hides the indirect error. The jaw gate is applied before SSS. The plate uses 16 paths per visible vertex for the separate, noisier picture of the reference.

| Phase | Jaw ° | Yaw ° | Pull mm | Jaw, first | Jaw, full | Collar, indirect |
|---:|---:|---:|---:|---:|---:|---:|
| 0 | 8.75 | −6 | 0 | 4.89% | 2.02% | 8.41% |
| 0.5 | 13.125 | −20.5 | 0 | 5.37% | 2.27% | 7.82% |
| 1 | 17.5 | −35 | 0 | 4.01% | 0.64% | 6.51% |
| 2 | 4.375 | +13 | 0 | 3.49% | 0.38% | 7.79% |
| 3 | 26.25 | +35 | 0 | 3.98% | 0.04% | 7.31% |
| 3.5 | 30.625 | +11.5 | 0 | 5.54% | 2.53% | 7.89% |
| 4 | 35 | −12 | 0 | 3.51% | 0.73% | 7.43% |
| 5 | 13.125 | −8 | 0 | 4.86% | 2.12% | 9.35% |
| 6 | 13.125 | −8 | 30 | 5.23% | 2.35% | 7.94% |
| 7 | 13.125 | −8 | 0 | 3.68% | 0.90% | 8.42% |

The full solve improves jaw error in all ten frames. The frozen A01 jaw baseline reaches 120.79% error. The collar remains consistently dim. The reported gates use MC means. Replacing each denominator by the less favorable endpoint of its marginal 95% MC interval raises the worst jaw and collar errors to **3.27% and 10.86%**. These trials do not establish a 95% guarantee. The ablations below used these same comparison frames. They were unseen by A03's four visibility tables, though they are development cases for A04.

Phases 5 and 7 reproduce the same geometry with different reference seeds. On 6 → 7 the aperture increases at 372 sites, with 494 changes in the membership of the extra sampling set. The recovered fine blockage and all 64,712 reconstructed irradiances for each shirt match phase 5 exactly. No site goes completely open in that particular transition. Across the other transitions 101 site transitions go from blocked to fully open, and every open site receives exactly its current direct term before spread. Substituting a previous blocked fraction additively into the furnace would reach 1.625.

## Scope and prediction

H03 fixes the ray allocation and the conditional operator. A03 supplies the carrier, material-space masks and pose model. A02 supplies its revised two finite discs, affine dome, corneal proportions, pupil and gaze. The diffuse field uses A03's vertex reflectance priors and floor. The A01 comparison uses the original neutral polynomial on the same IDs, including its original lights. Part of the difference from frozen is therefore a lighting change. The first-return ablation uses the current lamps, pose and samples.

The prediction was that an open mouth would expose the teeth on the current frame, that the first return would miss several percent of the paired jaw lift, and that a pulled collar would release without stale light. A closed row is the difficult case for a passive iteration. A row that opens completely is the easy case for the observation because it must lose its entire return immediately.

## Device work

| Samples | Per frame |
|---|---:|
| 4,096 fine sites × 8 | 32,768 |
| 512 patches × 64 | 32,768 |
| 512 current contact winners × 16 | 8,192 |
| 4,096 sites × 2 discs × 2 antithetic points | 16,384 |
| 2 globes × 2 discs × 256 launches × 2 segments | 2,048 |
| Maximum segment count | **92,160** |

The [carrier](carrier.py) stores nine mandible-only geometry keys sampled from A03's screw, nod and soft-tissue trajectory. Phase interpolates jaw opening, heading and front pull independently. The device evaluates the angular blend, four midpoint steps of neck twist, and a 30 mm garment pull with a 10.5 mm rise. There are no per-pose visibility, irradiance, transfer, solved color or previous-frame tables. The geometry is a lighting stress test. The stretched oral tissue has no collision or anatomical certification.

The [BVH](bvh.py) has five disjoint roots and 32,041 nodes. Every frame recomputes leaf bounds from current vertices, expands each face range by 0.002 mm and reduces seven internal levels. The 115,481 opaque triangles and 3,200 floor triangles all participate. Preorder escape indices replace a per-ray stack. A triangle's hit weights use two downward-rounded coordinates and their complement. All three corners map to material-compatible sites. The CPU instrument traverses the same packed nodes with f32 arithmetic, including a full nearest-hit walk for lamp rays where the shader may terminate at any hit.

The M4 target requires **41.89 million segments/s** before refit or shading overhead. In the ten CPU replays, 90,112 scene probes per pose visit 9.35–10.76 million nodes and test 3.60–3.89 million triangles. Those counts include the full lamp walks. The optical paths use analytic intersections. Compare the visibility timestamps with the full elapsed span to identify the cost of the rest of the graph. The packed traversal agreed on hit/miss and triangle ID with the independent f64 tracer in all 20,480 random spot checks. These counts cannot establish GPU throughput.

Eight sites form a patch. Each contributes eight coarse directions. Reusing those exact hits in the fine observation doubles the base angular support without additional segments. Each of 512 disjoint candidate pairs compares its deformed distance to a witness on the opposing surface, breaking ties by ID. The closer site receives a further 16 directions. This decision uses geometry before sampling to avoid preferentially resampling rows that happened to hit something. Interpolation back to the draw uses four convex weights. The degree of angular and spatial approximation is measured by continuous-surface paths.

### The rolled edge

At a cloth vertex the smooth normal can miss the opposite wall of the fold across most of the adjacent triangle. The [quadrature](footprint.py) integrates over the actual linear reconstruction support. For corner \(v\) of triangle \(T\), choose the pair with probability proportional to its site weight times \(\max(|A_T\cdot v_{\rm camera}|,\|A_T\|/16)\), using the rest area vector. Sample barycentrics with Dirichlet parameters (2,1,1) around that corner. The factor of two samples the linear shape function. The packed records hold geometry only, with affine position and interpolated normal endpoints for the pull. This fixed-camera approximation avoids rebuilding the quadrature on the GPU. Disc rays still originate at the sites.

For each cloth octet, two directions integrate the outer 1/16 of the projected cosine disc and six integrate the other 15/16. Their masses in units of one nominal ray are 0.25 and 1.25 respectively. All other sites use unit masses. This is importance sampling of the original cosine integral. No additional segments or reflected energy are introduced.

| Cumulative change | Worst indirect collar error |
|---|---:|
| [Vertex origins](vertex_ablation.json) | 21.73% |
| [Triangle sectors](sector_ablation.json) | 13.81% |
| [Linear reconstruction support](shape_ablation.json) | 11.40% |
| [Grazing strata](grazing_ablation.json) | 11.01% |
| [Conditional first moment, 12 steps](twelve_step_ablation.json) | 9.35% |
| Conditional first moment, 8 steps | 9.35% |

## Conditional transfer

Let \(b=1-V\) and \(b_c=1-V_c\). The coarse histogram \(H\) collects 64 directions per patch with 256 integer quarter-votes, including the mass spent on misses. The largest hit barycentric chooses the patch for each blocked vote. The fine gather \(G\) keeps the full barycentric split. A patch's direct light and reflectance are area-weighted restrictions of the current fine rows. Patch areas approximate current Voronoi areas by multiplying rest areas by one-ring dilation.

Use \(t_i=A_i b_{c,i}\). The inherited symmetric seed is

\[
 C_{ij}=\frac{A_iA_j}{A_i+A_j}(H_{ij}+H_{ji})+0.0005\,t_i\delta_{ij}.
\]

The bitmask records both directed supports with integer OR. Integer histogram additions are exact. In increasing column order, start with \(x_i=[t_i>0]\), perform eight simultaneous \(x_i\gets x_i\sqrt{t_i/(x_i(Cx)_i)}\) scalings on blocked rows and then multiply by the ratio capped at one. Shrinking both endpoints preserves power symmetry and ensures the off-diagonal sum fits. Put remaining power on the diagonal. In exact arithmetic this gives reciprocal \(A_i F_{c,ij}=A_jF_{c,ji}\) with \(F_c\mathbf{1}=b_c\). The implementation stores \(K=B_c^+F_c\) directly. Open rows vanish. Finite precision off-diagonal rounding transfers mass to the local patch, with the resulting power defect measured separately.

Starting from \(u=0\), each of eight steps applies \(u\gets K R_c(D_c+B_cu)\). The stored intermediate is the outgoing source. The last step also retains \(u\) itself. The observation is

\[
 E_{obs}=D+GR(D+B P u).
\]

The new prolongation matches the **first conditional luminance** at a fine site. Let \(m=Y(KR_cD_c)\), \(y_i=Y((GRD)_i)/b_i\), and let \(p\) be its parent. Choose \(j\) at the bright end of \(m\) when \(y_i>m_p\), otherwise at the dark end. Use \(P_i=(1-w)e_p^T+w e_j^T\), with \(w=\mathrm{clamp}((y_i-m_p)/(m_j-m_p),0,1)\). Use the parent alone for an open site, a vanishing span or the furnace. Packed extrema order the top 23 float bits and break ties by ID. The weights use the original values. This stencil fixes the first-return contrast lost by parent averaging and costs a second read of the current hits. It can borrow hue from a distant patch. It is convex, common to RGB and fixed for each intervention before evaluating the final field. Neither MC estimates nor a previous solution enter it.

For each RGB channel, positivity makes the induced infinity norms maxima of row sums. The inverse exists for \(q=\|K R_c B_c\|_\infty<1\). The Neumann series and the actual returned residual give

\[
 \|E^*_{obs}-E_{obs}\|_\infty\le
 \|G R B P\|_\infty\frac{\|K R_c(D_c+B_cu)-u\|_\infty}{1-q}.
\]

The shader reduces these three nonnegative maxima with integer atomics over ordered float bit patterns. Failure of either physical check marks the portrait magenta. The verifier independently reevaluates the stored-coefficient residual in binary64 and compares with a sparse direct solve. This certificate controls iteration error only. It cannot certify geometric sampling, visibility noise or Metal compiler arithmetic.

The largest returned residual in the scored frames is \(4.722\times10^{-6}\). The observed difference from the direct solve is below \(6.70\times10^{-7}\). The 10–13 open coarse rows per frame have zero response. The maximum row closure error is zero. Downward rounding of off-diagonal \(K\) to multiples of \(2^{-23}\), after a \(1-2^{-15}\) reserve, leaves a maximum relative power asymmetry \(\sum|AF_c-(AF_c)^T|/\sum AF_c\) of \(3.148\times10^{-6}\). The ideal exchange is reciprocal, while the stored operator has this small, measured defect.

The [motion sweep](motion_sweep.json) checks all 300 profiling times with a second f64 BVH, the same 90,112 scene launches, both shirts and all three channels. It recomputes geometry, visibility and the operator at each time. Across 1,800 channel solves the largest \(q\) is **0.747746** at frame 103 and the largest error bound is **0.00001485** at frame 237, rounded upward. This sweep tests the operator between the ten MC cases. Only the ten cases have independent lift estimates.

For the diffuse furnace use \(R=R_c=I,D=V,D_c=V_c\). A conditional field in [0,1] maps into [0,1] by positivity, row closure and convex prolongation. Then \(V+G\mathbf{1}=1\) bounds the observation. This argument also holds when \(q=1\), without asserting uniqueness. The declared f32 furnace allowance is 0.000002. Skin receives one normalized irradiance spread with a unit center, eight oriented skin neighbors, 3.75/1.48/0.72 mm exponential lengths and 0.656 mixing. Its weights sum to one per channel. Pigment, specular reflection and caustics bypass the diffusion filter.

## Corneal transport

The [eye instrument](iris.py) uses an exposed cap for both the standalone bench and the portrait. The head basis rotates the disc axes into the current eye frame in the portrait. The bench fixes the head and varies gaze. Like A02 the cap center is 0.555 globe radii from the globe center, its radius is 0.535, the iris plane lies at 0.87 and the refractive index is 1.376. The aperture excludes the pupil. This is an isolated caustic measurement. It excludes external lid and hair shadows, multiple refractive interfaces and wave optics.

For projected incidence cosine \(\mu\), set \(\eta=1/1.376\), \(c=\sqrt{1-\eta^2(1-\mu^2)}\), \(\beta=c-\eta\mu\) and \(h=0.315/0.535\). For unit direction \(d\) toward a point on a lamp disc, Snell gives the transmitted direction \(-\eta d-\beta n\) at entry normal \(n\). In cap radii the iris-plane hit at distance \(s\) satisfies

\[
 r^2=1-h^2-2cs+s^2,\qquad n_z=(h+s\eta d_z)/(1-s\beta).
\]

The pupil and outer radius delimit two intervals of admissible azimuth. Integrating their widths analytically removes the high variance of rejecting launches at the pupil. The sampled azimuth still determines the actual sphere hit and refracted deposition point. Flux includes projected area, the finite-disc tangent-plane Jacobian and one minus unpolarized Fresnel. Cubic B-splines wrap over 24 sectors and mirror across eight equal-area annuli. The image reads this density once and adds a separate reflected lobe. The independent estimator instead draws uniform cap area and uniform lamp area, constructs the transmitted tangent, intersects the plane and rejects outside the annulus. It draws 262,144 samples per lamp per orientation. The gate uses the worst relative error of the integrated RGB channels after summing both sources, separately for each eye. A dark rim is not scored by dividing by a nearly zero individual lamp response.

On the [1024² bench](iris.webp), the first eye's integrated green flux falls from 181.85 through 174.34 to 166.47 as horizontal gaze moves from −0.08 through zero to +0.08. Independent estimates are 182.39, 175.07 and 167.22 in the same linear \(E/\pi\) times mm² units. The maximum CPU footprint sum error is \(1.56\times10^{-15}\). The optical gate compares integrated incident flux before pigment, reflection, exposure and tone mapping. The CPU macro uses the density field from the central gaze.

## Reproduction

From the Loft root, use the existing completed A01–A03 lanes and their original carrier assets. The verifier writes only in A04, including its library compiled from A03's read-only C++ path tracer. It regenerates the tables, concatenates the three WGSL sources, runs the checks, measures the hypotheses and assembles the proof. The reference cache is keyed by source, camera, rig, seeds, geometry, materials and masks.

The [WGSL check](live_visibility_check.json) passes with holes forbidden. The [portrait](speech_roar_check.json) and [bench](iris_caustics_check.json) report 33/33 and 3/3 deterministic records, zero workgroup storage and peaks of 6 and 2 explicit storage buffers per stage. The shared live-parameter binding brings the worst case to seven. Table allocations are 32.45 and 0.02 MiB. Both scenes use the same alphabetically ordered parameters. The offline checker also verifies initial buffer lengths and scans the shipped WGSL and scenes for species tokens. It found zero.

```sh
D=out/campaign_12h_continuum_frontier/epoch_2/A04_live_visibility
bash "$D/cpu.sh" verify_a04_visibility.py
target/lab/loft wgsl-check --forbid-holes --json "$D/a04_live_visibility.wgsl"
target/lab/loft check "$D/a04_speech_roar.loft" --offline --json
target/lab/loft check "$D/a04_iris_caustics.loft" --offline --json
```

## Central Apple M4 Metal handoff

Only the orchestrator runs [metal.sh](metal.sh). The capture command records the black/white intervention, the diagnostic modes, three gaze offsets and isolated irradiance. The timing command collects three exclusive blocks and runs [timing.py](timing.py), rejecting contended runs. Do not set a fixed time for profiling. The default phase of −1 advances through all eight intervals over 300 frames at 60 Hz. At fixed time, a nonnegative phase pins the pose. The actor modes are 0 direct, 1 through first, 2 full, 3 diffuse furnace and 4 aperture. Eye mode 4 isolates the deposited light.

```sh
D=out/campaign_12h_continuum_frontier/epoch_2/A04_live_visibility
bash "$D/metal.sh" capture
bash "$D/metal.sh" timing
```

Equivalent individual capture commands and a single timing block follow.

```sh
R=$(mktemp -d "$D/metal.XXXXXX")
tools/gpu_lock.sh --cpu-cores 1 -- target/lab/loft render "$D/a04_speech_roar.loft" \
  --size 1024x1024 --variant det-only --time 0 --live pose_phase=4 \
  --live mode=2 --live shirt_albedo=0.82 --out "$R/roar.png"
tools/gpu_lock.sh --cpu-cores 1 -- target/lab/loft render "$D/a04_iris_caustics.loft" \
  --size 1024x1024 --variant det-only --time 0 --live gaze_x=0.08 --out "$R/iris.png"
tools/gpu_lock.sh --zero-contention --cpu-cores 1 --timing-json "$R/gate.json" -- \
  target/lab/loft profile "$D/a04_speech_roar.loft" --size 1024x1024 --variant det-only \
  --timestamps immediate --warmup 30 --frames 300 --json "$R/profile.json"
```

Use the median of three block p95s. Each is the 285th sorted elapsed time from earliest start to latest end over refit through iris deposition, including all visibility, balance, solve, certification and SSS work. Report the additional deformation and whole-scene spans too. The target is 2.20 ms for transport. The A03 profile stored beside its demo marks itself contended and does not establish an exclusive baseline.

The timing reducer folds the 31 authored labels into 29 timestamp pairs because each two-pass repeat occupies one encoder. It checks elapsed nanoseconds against the runner's own whole-frame time and rejects missing timestamps, a frozen or mismatched time sequence, inconsistent shader hashes and contended blocks.

The capture script writes 31 lossless PNGs for comparisons inside a fresh lane subdirectory. The [capture audit](capture_audit.py) compares decoded RGB at phases 5 and 7 for each shirt and requires phase 6 to differ. It also checks that the unpinned 2.5 s frame exactly matches phase 4, that the shirt, modes and gaze controls change the images, and that no magenta failure marker appears. These checks catch a disconnected clock or stale inputs. They do not measure linear transport accuracy from tone-mapped images. The scripts write capture_checks.json and timing.json in their respective output directories. No device measurements are included in the CPU scores.
