# D02 · One ray, four crossings

**Metal timing is open.** The orchestrator owns the first Metal run. No render, profile or other GPU job ran in this lane. The CPU proof uses Naga's translation of the live WGSL with binary32 host intrinsics and a separate outward interval reference.

[Live scene](solid_triptych.loft) · [Shader](d02_solid_triptych.wgsl) · [Proof sheet](d02_solid_triptych_proof.webp) · [Metrics](metrics_d02.json) · [Intervals](intervals.json) · [Predictions](PLAN.md)

![Four views, depth layers and axial sections](d02_solid_triptych_proof.webp)

## Geometry results

All **384/384** section rays have four or more ordered crossings. Each asset passes on a contiguous 32-pixel strip in **every** view. Independent complete-ray certification isolated 1,706 events. The verifier also traces the nearest real raster row for each section and compares its first four depths with intervals from the unpruned field. The three axial rows in the sheet are the D01 rows. Some oblique and side sections pass through additional solids.

| Slot | Base | Axial y | Minimum air gap ≥ | Front pixels with ≥4 events | Pixels in certified open apertures |
|---|---:|---:|---:|---:|---:|
| Basalt | 0 | .120 | .27135 | 94,428 | 110 |
| Tree | 21 | −.790 | .85843 | 8,183 | 450 |
| Intake | 43 | .240 | .52389 | 43,427 | 34 |

The six daylight boxes cover z from −2 to 2. All 594 pixel centers inside those boxes saw background. Their weakest field lower bound is greater than .0002378. Full-width projections cover 168 scanlines. The nearest-rank p95 bounds for 162 inner edges and 336 outer edges are **.009766 px** and **.012208 px** at actual panel scale, rounded up. At D01's double scale the respective bounds are .019532 and .024415 px. These compare the midpoint-cone contour proposal with exhaustive interval strips. They measure geometry before filtering.

The full-raster replay covers **6,291,456 rays** and **10,800,202 events** restricted to the first four per ray. There were zero unmatched or unresolved rays. Depth ordering and membership in the certified cells agree at all six panels of all four views. The aperture, section and outline controls use the unpruned oracle. The full-raster cell references share the pruning code with the accelerator.

The 12 live pixel strips contain 1,536 compared depths. The largest strip p95 error was 0.046625 px and the largest absolute error was 0.065965 px against independent full-program intervals. A second spot check evaluated all four bands without pruning at 4,096 intersections in each of the 24 panels. Across these 98,304 samples, the largest panel p95 absolute field residual was 2.9196e-5 and the largest residual was 3.2054e-5 in field units.

| Yaw | Visible samples | Samples with ≥4 crossings | Mean candidate cells per beauty pixel |
|---|---:|---:|---:|
| 0° | 955,071 | 463,926 | 2.975 |
| +63° | 892,516 | 483,054 | 2.643 |
| 90° | 758,571 | 436,330 | 2.222 |
| 180° | 944,989 | 465,644 | 2.619 |

Both [WGSL validation](wgsl_check.json) and [offline scene validation](loft_check.json) pass. The shader and scene have zero forbidden domain-name hits. All four passes are deterministic with 0 B workgroup memory. Peak storage is six declared buffers plus one live parameter buffer. Table allocation is 70.69 MiB. The 23,781,184-byte accelerator contains 98,304 packet headers, 1,077,172 depth cells, 625 distinct instruction lists and 307,974 near-zero sign records. The builder split 130,977 ambiguous cells. A retained cell uses 2.98 instructions on average, at most 11.

## Reading the frames

The top triptych is orthographic, 2.4 model units per 512 pixels. The three lower crops sample the same volumes at the same yaw with 31°, 12° and 16° elevation and widths 1.34, 1.30 and 1.68 respectively. This lets the front camera retain the exact D01 axial convention while exposing the horizontal ledges in the same 1536 × 1024 frame. Geometry is stationary. The light rotates in camera space.

| Uniform row | Control | Meaning |
|---|---|---|
| 3 | azimuth | Key direction in degrees, default 132 |
| 4 | channel | 0 beauty, 1 clay, 2 depth and crossings, 3 curvature and deposits |
| 5 | view | 0 front, 1 +63°, 2 +90°, 3 rear |
| 6 | weather | 0 to 1, default 1. Rebuilds the cavity responses on change |

In channel 2 cyan marks at least four crossings. Blue denotes one interval. Brightness encodes front depth and amber measures the gap. In channel 3 positive curvature is orange, negative curvature is blue, exposed chips add red, settled material adds green and soot adds blue. Magenta indicates an unresolved query. Both the proof sheet and the extra WebPs are CPU evidence.

## Traversal

**From D01.** The unmodified 6,144 bytes are in [d01_programs.bin](d01_programs.bin). The first three headers sit at record indices 0, 21 and 43. Offsets in the WGSL are in vec4 rows. D01 supplies the primitive equations, scalar warp, smooth CSG, residual bands, global slope bounds, interval operations and directional derivative enclosures. No mesh, image texture, layered displacement slab or domain dispatch participates.

**New here.** [cells.cpp](cells.cpp) builds a hierarchy of camera-aligned 3D boxes from a fixed film and four orthographic cameras. It excludes the infinite tails, descends from t ∈ [−3,3], discards strictly signed boxes on both sides and shares each remaining depth list across 64 pixel centers. The initial depth cell width is 6/256. Where operands are separated by more than their blend radius the dominated operand has exactly zero influence. Distributing a removed subtraction through its right subtree preserves the sign. Re-pruning on a box enlarged by 0.01401 per axis covers the 0.0135 shading stencil. Deduplication shares the surviving instructions.

A strictly signed derivative on the whole cell or all eight subboxes in agreement proves monotonicity. Otherwise the builder isolates transverse events recursively for each ray with interval values and derivatives. Two events on any ray split the shared cell. An unresolved contact or unsigned boundary aborts the build. The resulting certificate says **at most one crossing for each pixel center in each retained cell**. This permits one strict endpoint comparison after a cone stalls. The near sign propagates continuously from the preceding cell through the excluded complement. There is no minimum step. The live scene reads programs and bounds. It solves the intersections every frame. The verifier alone reads a separate stream of enclosing cell indices.

At the far endpoint test the cone back toward the eye, first on prefix 1 then on prefix 4. For cell width w the permitted distance is

```text
d = max(0, |f̂k| − εeval − Σomitted|ai|) / L4
advance = min(w, max(0, 0.999995 d − 1.2e−7))
```

The shader accepts cone exclusion only if the proposal reaches the other endpoint. Short proposals switch to the single-crossing certificate. Equal signs exclude the whole cell. Opposite signs prove one transverse event, so refinement can probe inside that fixed bracket. Refinement uses three false-position probes, then bisects any surviving bracket. This limits the effect of a sharp slope change holding one endpoint fixed. The shader never uses uncertain signs to exclude a subinterval. Coefficients and the dyadic t bounds are stored in f32. Travel uses absolute t, avoiding accumulation. The camera builder checks eye speed within 2 × 10⁻⁷ of unity. The amplitude sum has a factor of 1.000002 for upward guard.

The 3.2 × 10⁻⁵ field allowance covers position and evaluation. The verifier bounds each coordinate on retained cells by 1.5 and the header slope by 2.50. Here is the arithmetic budget, conditional on binary32 basic round-to-nearest operations, division and square root within 2.5 ulps and no unbounded reassociation. Let u = 2⁻²⁴. Directions and compressed inputs are the stored binary32 values.

| Source | Field budget, 10⁻⁶ | Derivation |
|---|---:|---|
| Position | 3 | Pixel offsets are exact half-integers. Projecting two plane axes of length ≤1.2 and depth ≤3, four roundings on the plane and two on depth give norm error below 1.2 × 10⁻⁶ before multiplying by L₄. |
| Rational warp | 5 | With absolute twist ≤.104, bend ≤.053 and t ≤.156 in magnitude, the rotation numerator has norm ≤2.18 and denominator ≥1. Allow 18u × 2.18 for rotation and bend, then the pre-warp field slope below 1.8. |
| Leaf | 10 | After rotation the coordinate norm is below 2.73. Relative leaf vectors have length below 4.3. For the projection onto a tapered segment, the two 3-term dots and division contribute ≤12u × 4.3 to the projected vector even on short segments. Multiply by 1.3 to include the radius change. The remaining allowance covers the residual subtraction, norm, and radius interpolation. The box, prism and scaled norm need no projection division. |
| CSG | 9 | At most 20 merges. Convex derivatives transmit the larger child error. Allow one 6u absolute rounding per merge for the final sum and 1.5u for the correction, whose amplitude is ≤.16/6. |
| Bands and summation | 5 | Each fold is one-Lipschitz in its scalar argument. The total per-axis amplitude-frequency products are ≤.166. Apply dot and multiply error before folding, then allow three more roundings on the accumulated field. |

The shader uses this budget for sign decisions. At a boundary within 6.8 × 10⁻⁵ of zero the builder stores a strict outward sign keyed by cell and ray. Only uncertain device signs consult it. Missing entries and odd terminal state fail visibly. The error allocation is a device assumption pending Metal replay. The interval certificates are for the real field of the packed numbers. The full CPU comparison tests every camera pixel against those certificates. It establishes event containment in the correct cells, with subpixel outline errors measured independently on complete scanlines. It does not establish a uniform depth error near grazing incidence.

The certificate is tied to this D01 table, the pixel centers and exact camera rows. Changing projection, geometry or sampling requires rebuilding the cells. Changing light, diagnostic, weather or selecting one of the four views does not. The fullscreen resolve scales the fixed film for another output size.

## Surface and light

Central differences of F₁ and F₄ provide a filtered normal. A normalized distance Laplacian supplies a signed curvature proxy and F₄ − F₂ gives the signed fine residual. The curvature estimate weights the full-field Laplacian by 0.22 times the squared normal blend weight. This keeps the highest-frequency folds from printing a periodic pattern across coarse surfaces. This is an optical wear model. It leaves the scalar field untouched. The stock and infill colors, relief weights, collection rates, conductor data and cavity dimensions live in eight rows per recipe. Only independent mineral grains use a nearest-primitive seed. Fibres follow a continuous cross section q.xz / √(1 + 7.8 y²) in warped coordinates with the vertical origin shifted by .092. This removes the change in grain direction at a nearest-primitive boundary. A sloping opening and a depth range define where inward-facing walls collect soot. Cavity exchange records 5, 17 and 29, projected port weights and the nine-wall RGB Cholesky solver come from Lane 33. A dirty pass keyed on Recipes and weather maps 3 × 228 B inputs to 3 × 3 × 336 B of symmetric six-port responses. The flat Lane 10 cavity binary is absent in this checkout. [The audit](cavity_audit.py) reads the original payload from `case_scores.npz`, verifies SHA-256 against the archived flat-file digest and checks all 171 embedded words. All 81 color-channel solves passed the independent transport bounds. The maximum error relative to the fine reference was .6663 percentage points, within its 1.6686-point certificate.

The new substrate uses anisotropic single-scatter GGX and a convex diffuse allocation. Apertures replace part of that allocation. The optical test swaps both directions of the full local BRDF and integrates it before display lighting. Room strips, screen-space horizon shadows, approximate ambient return and the display shoulder are outside that BRDF.

### Material checks

At weather 1, the replay sampled 12,000 accepted front-view hits per material across both rows. The table gives means of the optical masks. H is the filtered signed curvature proxy in inverse model units.

| Mask | Surface region | Mean | Control region | Mean |
|---|---|---:|---|---:|
| Ochre dust | nᵧ > .65 | 51.848% | abs(nᵧ) < .24 | 0.388% |
| Moss | H < −6 | 42.233% | H > 8 | 10.283% |
| Exposed edge | H > 6 | 31.921% | abs(H) < 2 | 0.049% |

The intake soot mask peaked at 100.000%. Its conductor fraction spanned 0.00 to 1.00. These measurements test the intended material response. They do not modify the crossing counts.

The full shader BRDF returned a maximum of **0.726946** in the white furnace at 29 selected sites, 9 viewing directions and 12,800 incident samples per view. The 3,200-direction check peaked at 0.774673. The largest pointwise difference between the quadratures was 0.090199. These are sampled results. Maximum reciprocity error was **0** over 29,783 pairs, including grazing directions. Separately, the binary64 matrix reference differed from its transpose by up to 1.214e-17.

For an energy bound in real arithmetic, the specular fraction is .22 + .78 m for conductor fraction m. It exceeds or equals every channel of the mixed normal-incidence reflectance, so the normalized Fresnel factor stays within [0,1]. Under reflection from a visible GGX microfacet, the incident cosine integral of the single-scatter lobe is the integral of Fresnel times the incident Smith masking factor against the unit-mass visible-normal distribution over valid reflections. Both factors are at most one. The diffuse term uses the complementary fraction and clamped albedo. The cavity footprint has nonnegative weights summing to one with projected masses W. Its integral is a convex average of port row returns, which peaked at 0.451610 across the audited caches. Aperture weights sum to s/(1+s) for nonnegative s. Thus the substrate and cavity components share a unit budget.

## Reproduction

Run from the Loft checkout. The CPU script uses a single light slot, a local build cache and the installed offline uv environment. A matching geometry cache is reused only if input, output and reference digests agree.

```sh
D=out/campaign_12h_continuum_frontier/epoch_1/D02_solid_3d_triptych_metal
bash "$D/cpu.sh" verify_d02_triptych.py
target/lab/loft wgsl-check --forbid-holes --json "$D/d02_solid_triptych.wgsl"
target/lab/loft check --offline --json "$D/solid_triptych.loft"
```

## Orchestrator only · Apple M4 Metal

Keep the lossless PNGs for pixel comparisons. Both arms request f32 explicitly to match the error allowance and the replay. The first capture uses the default parameter values. Each command sets channel and view explicitly. Confirm the absence of magenta, inspect the through-gaps and compare the cyan occupancy masks with the CPU plate.

```sh
set -eu
export WGPU_BACKEND=metal
D=out/campaign_12h_continuum_frontier/epoch_1/D02_solid_3d_triptych_metal
for v in 0 1 2 3; do
  for c in 0 1 2 3; do
    tools/gpu_lock.sh target/lab/loft render "$D/solid_triptych.loft" \
      --size 1536x1024 --time 0 --precision f32 --variant det-only --live view="$v" --live channel="$c" \
      --out "$D/metal_${v}_${c}.png"
  done
done
```

Record the adapter, resolution, scene, overrides and exclusivity. Use the default front beauty for the timing arm. Replace any contended block. The frame gate is the median of three 285th sorted elapsed samples from three uncontended blocks of 300, each after 30 warmups. The scorer checks ticks, serials, sample time, precision, adapter, shader agreement and contention. It reports maximum end minus minimum start, and individual query spans separately. The 7/4/1 ms allocations are traversal, shading and resolve. Overlapping spans need not add up to elapsed time. The steady-state blocks exclude the initial recipe solve.

```sh
set -eu
export WGPU_BACKEND=metal
D=out/campaign_12h_continuum_frontier/epoch_1/D02_solid_3d_triptych_metal
for block in 1 2 3; do
  ~/.local/bin/agent-build --zero-contention -- target/lab/loft profile "$D/solid_triptych.loft" \
    --size 1536x1024 --time 0 --precision f32 --variant det-only --warmup 30 --frames 300 \
    --json "$D/profile_${block}.json"
done
bash "$D/cpu.sh" score_metal.py
```

The score goes to `metal_score.json`. Keep it separate from the CPU evidence.
