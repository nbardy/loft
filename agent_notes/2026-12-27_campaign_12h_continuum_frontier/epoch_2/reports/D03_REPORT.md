# D03 · Four solids in free orbit

[CPU proof sheet](d03_free_camera_proof.webp) · [Native triptych](d03_triptych_cpu.webp) · [Hero](d03_rhino_cpu.webp) · [Four clay views](d03_clay_cpu.webp) · [Measurements](metrics_d03.json)

**Apple M4 Metal timing is open.** The orchestrator owns all GPU work. The images here except the labeled D02 crop are CPU evaluations of the live WGSL through Naga and binary32 host intrinsics. The 12 ms gate needs three uncontended blocks of 300 frames each after 30 warmups. The budget and preflight predictions are in [PLAN.md](PLAN.md).

## Results

The serialized [atlas](d03_solid.bin) is **62,528 bytes**. The 950 BVH nodes occupy 15,200 bytes. Another 47,328 bytes covers all programs, transforms, bounds metadata, contact footprints and finish recipes. The complete input uses 2.98% of the 2 MiB budget. The default CPU frame visited 29.46 nodes per center ray on average.

| Gate | Measured on CPU |
|---|---|
| Legacy coordinates | 384/384 with at least four crossings, 2,628 events |
| Free orbit | 24 directions × 4 objects × 192 rays, 42,274 events, zero missed or unresolved |
| Exact-contact controls | 9/9 matched closed-form depths for a sphere, a parallel generator and an in-plane ray. Each fixture includes one binary32 step to either side of contact |
| Rhino | 32 adjacent rays with six events each, ≥0.02563 first air gap |
| Global plate clearance | ≥0.0239849 model units from the packed shapes |
| Moving banks | 32 adjacent four-crossing rays at each of 16 angles, ≥0.47750 first air gap |
| Axial transmission | 491,520 probes, zero leaks at 0°, 6° and 12°. Worst open relative error 2.911% at 18°. At 90° measured 91.699% against 91.667% analytic |
| Outline p95 | 0.00417 px for each triptych subject, 0.00834 px for hero |
| White furnace | Peak 0.765199 across 21 palette rows, 3 roughness cases and 11 outgoing directions, 18,432 incident directions each |
| Metal elapsed p95 | OPEN |

The section test imports all 384 original (slot, yaw, u, y) tuples. The free-orbit test cycles 16 hinge angles with non-cardinal yaw and elevation reaching about ±78°. It compares ordered event counts and every depth with the complete interval program. The mismatch threshold is 0.0001 model units, and the largest observed orbit depth difference was 0.00001793. No view data is supplied to the builder. For contours, 80 scanlines span four yaws and five heights across four solids. Two independent eight-step searches refine each bracketing pair of samples. The reported error includes both final bracket widths. The 310 measured edges include internal openings. Features smaller than a scanline sample can fall between probes.

### Grazing-edge controls

All entries measure mean absolute linear Y error against the same corrected 8 × 8 reference. The last column counts pixels at or below 0.00243 linear Y in the delivered replay.

| Film | Rim pixels | Both enabled | No normal correction | No horizon | Neither | Near black |
|---|---:|---:|---:|---:|---:|---:|
| Full | 13,587 | 0.002124 | 0.003135 | 0.003492 | 0.004363 | 0 |
| Detail | 6,677 | 0.002440 | 0.008940 | 0.003672 | 0.009669 | 0 |

Before correction 305 of 6,740 full-view boundary hits and 826 of 3,358 detail hits had back-facing perturbed normals. The change in the detail view is largest when normal correction is disabled. This isolates effects in D03. The historical D02 Metal crop and the new CPU crop show different geometry and cameras, so no paired device error is inferred from those two crops.

## Runtime contract

The [triptych](d03_free_triptych.loft) uses a 1536 × 1024 film. Three full views sit above two details and a fourth full view. The [hero](d03_rhino_hero.loft) uses a 1024 × 1024 film. One [WGSL module](d03_free_camera.wgsl) serves both. Loft's static checks find deterministic traversal, shading and resolve, 0 bytes of workgroup memory and at most three scene storage buffers per stage plus live parameters. Two framebuffer-sized float4 tables account for 48 MiB in the triptych and 32 MiB in the hero. Neither is an acceleration table. Both are overwritten every frame. There are no mesh, texture, prior-frame or view-specific acceleration inputs.

| Param | Control |
|---|---|
| azimuth | Camera-relative key direction in degrees |
| channel | 0 beauty, 1 clay, 2 first four crossings, 3 shading normal, 4 uncorrected backface in red, key visibility in green and ambient visibility in blue |
| elevation | Continuous orbit, −90° through +90° |
| louver | Absolute hinge angle in degrees, 0 sealed through 90 fully open |
| preset | 0 editorial triptych, 1 reverse details, 2 axial calibration with 90° lower views. The hero stays on slot four with a tighter lens at 2. |
| yaw | Continuous orbit, −360° through +360° |
| zoom | Orthographic magnification from 0.5× through 4× |

The hero defaults to yaw −24° and elevation 8°. The triptych defaults to 16° and 13°. Positive z faces the eye at zero yaw and zero elevation. For axial strips use preset 2, elevation 0, zoom 1. Cyan in channel 2 means the first two occupied components are separated. Magenta signals failure. The domain scan applies D02's pattern to WGSL, with the explicitly requested public parameter `louver` reserved in the scene declarations. No domain token selects a shader branch.

## What changed

D01 supplied the solid vocabulary and D02 the axial convention, ray coordinates, host intrinsics, optical test and validation approach. D03 reauthors the geometry. The requested sections test crossing counts at the old coordinates. Individual depths change. Neither D01's smooth field programs nor D02's camera cells are runtime dependencies. The restricted algebra trades smooth CSG for terminal solves of degree at most two.

Each slot stores a contiguous program and a stackless surface-area hierarchy. The builder splits on sorted centers and stores both children in preorder. The first three scalars in a node each hold two 12-bit outward coordinates. The last is a forward escape row or the negative start of a leaf program. All integers fit exactly in binary32. A positive child skip bypasses a full subtree only when slab bounds are disjoint or cannot reach the component being extended. Camera and angle changes touch zero accelerator bytes.

[Support audit](audit_bounds.py) checks all 477 leaf supports, escape nesting and one-to-one coverage of program rows after serialization. For six axis directions it takes nonnegative combinations of half-spaces. If the target normal differs by e in L1, add e times the infinity norm of the point to the support. The worst coordinate first proves the norm below 2. A second application proves all six inequalities. The proof evaluates the proposed multipliers with rational arithmetic. For quadrics the audit bounds each row norm of the inverse using exact cofactors. A linear-radius sweep stays in the convex envelope of its two endpoint balls. Rotating boxes use their entire circular yz sweep and a trigonometric allowance. Support checks retain more than 2⁻¹⁵ model units of guard on every side after quantization.

The shader forms rays from stored binary32 direction, origin and sine/cosine data. Normalize neither the transformed parameter nor its t coordinate. A basic operation error below 3 ulps on the object-scale slab differences, reciprocal and product costs under 8 × 10⁻⁶ at |t| ≤ 3. The guard is applied in object coordinates before division. A near-parallel component below 10⁻²⁵ cannot travel the guard. Normals are analytic at the winning point. Optical neighbors use their own full queries, so no field stencil ever relies on a pruned neighboring leaf.

For a plane, intersect a half-line in t. For an ellipsoid, apply its inverse axes and split at closest approach. Subtracting a second interval leaves at most two occupied intervals. For a sweep let p(t) be the ray relative to endpoint A, v the segment and k the radius change. Minimize

```text
Q(t,s) = |p(t) − s v|² − (r + s k)²,     0 ≤ s ≤ 1
M = dot(v,v) − k² > 0
s* = (dot(p(t),v) + r k) / M
```

The constrained ends are spheres. On the interior, substitute s* into Q to obtain a quadratic in t. Its derivative changes sign only at its vertex. The conjugate pair gives the two solutions on the monotone pieces and avoids subtracting nearly equal quantities. A double solution has one contact depth. Retain only solutions on the valid segment. The union is convex, so the extreme endpoints suffice. The coverage pass uses the greatest t. Diagnostics grow each connected occupied component until its lower endpoint stops changing. Each strict step consumes a new endpoint. Exhaustion reports failure.

The [independent reference](intervals.cpp) walks the unpruned program using outward binary64 interval operators, tests derivative signs on isolated solutions and rejects unproved event order. Shared opposing planes have an exact face-identity test. An ambiguous discriminant, endpoint or seam fails the comparison. The live shader uses binary32 analytic endpoints inside the outward BVH. The interval evidence covers the reported rays. It is not a proof that all possible floating-point camera inputs or device math modes reproduce real arithmetic at a multiple contact.

## Surface and motion

- The basalt columns come from a perturbed cooling front. An edge flip produces five- and seven-neighbor cells among the six-sided ones. Inclined joint planes, broken oblique crowns, chipped corners and footing fragments replace horizontal shelves. Each cap uses its local xz mineral chart.
- Six root paths form arches. The crown divides into thinner leaders, secondary forks and fine tapered sprays. One flared cross section carries the grain across segment changes. C3's two-frequency wandering grooves, secondary splits and fine grain change both optical slope and pigment.
- The duct has separate swept fairings, a return, a dark recessed lining, a bright perimeter, fins, actual round-shank fasteners, and two ranks of three blades. The shader rotates both the ray origin about the hinge and its direction into the blade's rest frame. The optical brushing follows that frame.
- The head has two curved tapered horns, inset ears, nostrils, eyes and lids. The mantle has ten overlapping, trimmed, hollow solids. Parallel cuts bound the front of the armor and rear of the head. For all underlying concentric chest pieces the outer skin radii fit inside a common ellipsoid. The inner cut on every plate strictly contains it. The minimum of the plane separation and the scaled minimum radius gives a global Euclidean separation. The verifier recomputes both from serialized coefficients.
- C3's gradient noise and two-nearest-site kernel are reused. Larger leather cells and a 3.18× secondary network modulate pigment, normal and shelter. The surface relief is optical. It cannot alter the plate gap. Each direct-light evaluation uses a convex allocation between Lambert and separable Smith GGX with Schlick Fresnel. The normalized diffuse term integrates to at most its allocation. For the single-scatter part, the Fresnel and incident masking factors under the visible-normal distribution are bounded by one. The room, emission, contact shadows and display transform are outside the white-furnace integral.
- The floor is a separate analytic plane at y = −0.96 above the underside view. Soft contact attenuation comes from object-space elliptical footprints with a broad displaced lobe and a tighter core. These are approximate shadows. Screen-space directional horizon and local ambient visibility use only valid hits. The illumination shader projects a back-facing perturbed normal onto the visible hemisphere. Eight distributed subpixel rays at a four-neighbor silhouette transition each shade a valid hit or integrate the sky or ground. The error test includes the wider eight-neighbor boundary, uses an 8 × 8 grid, and measures linear display luminance before sRGB transfer.

The axial flux control uses a uniform parallel beam through |x| ≤ .39 and |y| ≤ .36. Both banks project to the same y-intervals. With pitch .24, chord .2425, thickness .020 and rotation θ the open fraction is max(0, 1 − (.2425 cos θ + .020 sin θ)/.24). Five x stations and 6,144 y samples per station probe the entire assembly, including both banks. This measures geometric transmission through the core aperture. Off-axis scattered power is outside this control.

## CPU reproduction

```sh
D=out/campaign_12h_continuum_frontier/epoch_2/D03_free_camera_solids
bash "$D/cpu.sh" verify_d03_free.py
target/lab/loft wgsl-check --forbid-holes --json "$D/d03_free_camera.wgsl"
target/lab/loft check --offline --json "$D/d03_free_triptych.loft"
target/lab/loft check --offline --json "$D/d03_rhino_hero.loft"
```

The verifier regenerates both scene files and the common atlas, checks the serialized hierarchy, runs the Loft checks, translates the shader with Naga, and calls the CPU implementation of the same camera, traversal and lighting functions. The independent interval code reads the geometry section directly. The read-only inputs include D02's interval coordinates, archived beauty crop and D01 domain pattern, plus Lane 10's CPU implementation of Metal builtins. The [builder](d03_bvh_builder.py) itself has no prior-epoch dependency.

## Apple M4 handoff

Run from the checkout root when the GPU gate permits exclusive captures. A shared host policy can refuse these jobs. Keep the gate closed in that case and leave the timing field open. Never use the minimum from a contended trace.

```sh
set -eu
export WGPU_BACKEND=metal
D=out/campaign_12h_continuum_frontier/epoch_2/D03_free_camera_solids
for c in 0 1 2 3 4; do
  tools/gpu_lock.sh target/lab/loft render "$D/d03_free_triptych.loft" \
    --size 1536x1024 --precision f32 --variant det-only --time 0 --live channel="$c" \
    --out "$D/metal_triptych_$c.png"
  tools/gpu_lock.sh target/lab/loft render "$D/d03_rhino_hero.loft" \
    --size 1024x1024 --precision f32 --variant det-only --time 0 --live channel="$c" \
    --out "$D/metal_hero_$c.png"
done
for a in 0 6 12 18 24 30 36 42 48 54 60 66 72 78 84 90; do
  tools/gpu_lock.sh target/lab/loft render "$D/d03_free_triptych.loft" \
    --size 1536x1024 --precision f32 --variant det-only --time 0 --live yaw=0 \
    --live elevation=0 --live louver="$a" --out "$D/metal_angle_$a.png"
done
for y in 0 63 90 180 -57 88 161; do
  tools/gpu_lock.sh target/lab/loft render "$D/d03_free_triptych.loft" \
    --size 1536x1024 --precision f32 --variant det-only --time 0 --live preset=2 \
    --live yaw="$y" --live elevation=0 --live channel=2 --out "$D/metal_section_$y.png"
done
```

Keep PNGs lossless for comparisons. Look for magenta query failures on the depth channel and inspect the cylinder heads, thin tips, through-duct and air under the mantle. Check the silhouette on the default tree against the CPU replay. Use channel 4 for back-facing normals and occlusion. The exact section ordinates live between raster samples.

```sh
set -eu
export WGPU_BACKEND=metal
D=out/campaign_12h_continuum_frontier/epoch_2/D03_free_camera_solids
for block in 1 2 3; do
  ~/.local/bin/agent-build --zero-contention -- target/lab/loft profile "$D/d03_free_triptych.loft" \
    --size 1536x1024 --precision f32 --variant det-only --time 0 --warmup 30 --frames 300 \
    --json "$D/profile_$block.json"
  ~/.local/bin/agent-build --zero-contention -- target/lab/loft profile "$D/d03_rhino_hero.loft" \
    --size 1024x1024 --precision f32 --variant det-only --time 0 --warmup 30 --frames 300 \
    --json "$D/hero_profile_$block.json"
done
bash "$D/cpu.sh" score_metal.py
```

Both arms use scene defaults. The 12 ms gate is on the triptych. Record the adapter, scene, dimensions, overrides and exclusivity. Replace any contended block. Rank per-frame max end minus min start and take sample 285 of each sorted 300. The final score is the median of the three p95s. Per-pass percentiles are diagnostic and cannot be added to infer elapsed p95.
