# A01 · How much light comes back from the shirt?

**CPU Gate A passes. Metal image verification and timing remain open.** The white shirt raises diffuse radiance under the jaw by **0.0205344**, compared with **0.0022154** in the superior orbital sockets. That is a **9.27×** difference in response. An independent paired path trace estimates a 9.29× ratio. Both observed lifts fall inside the corresponding Monte Carlo 95% intervals.

[Proof sheet](a01_multibounce_proof.webp) · [Numerical record](metrics_a01.json) · [White scene](jaw_return.loft) · [Black scene](jaw_return_black.loft) · [Shader](a01_multibounce.wgsl) · [CPU verifier](a01_multibounce_verify.py) · [Triangle kernel](transport.cpp)

| Visible skin | Pixels | Black Y | White Y | Lift | MC lift ± 1 SE | Relative error |
|---|---:|---:|---:|---:|---:|---:|
| Under jaw | 9,268 | 0.0382209 | 0.0587553 | +0.0205344 | 0.0204891 ± 0.0000608 | 0.22% |
| Upper sockets | 945 | 0.0433694 | 0.0455848 | +0.0022154 | 0.0022053 ± 0.0000215 | 0.46% |

The reference used 393,216 paired paths per region. The unchanged direct skin term has exactly zero lift. At the jaw, the first bounce contributes 0.0197545 and later bounces contribute 0.0007799, or 3.80% of the total lift. In the sockets those terms are 0.0020206 and 0.0001948. Shirt solid angle under cosine weighting is 25.34% at the jaw and 2.69% in the sockets. The sky aperture separately averages 73.54% over the cheeks, 41.69% in the sockets and 28.27% at the nostrils. These are measured intersections. No sky, floor or shirt multiplier depends on an anatomical label.

| Registered display test | Face Y ≤ 8 | Frame p1 | Far cheek p90 − p10 |
|---|---:|---:|---:|
| Required full solution | ≤ 2.00% | 3–20 | ≥ 40 |
| Archived M12.5, WebP control | 14.55% | 0.71 | 69.40 |
| CPU white, direct only | 2.46% | 7.50 | 49.36 |
| CPU white, through first bounce | 0.51% | 12.43 | 42.59 |
| **CPU white, full** | **0.48%** | **12.50** | **42.44** |
| **CPU black, full** | **0.70%** | **10.57** | **44.97** |

The direct arm misses the face threshold at the same exposure and tone curve. The full white arm has 540 dark pixels out of 112,225. The narrowest display margin is the white arm's far-cheek span, 2.44 above the threshold. The CPU test cannot certify Metal luma, residual banding, wet-edge motion or performance. The portrait uses a simplified strand and skin finish for this fixed-pose experiment.

The 64,712-node system includes 63,031 carrier vertices and 1,681 floor vertices. It uses 115,481 opaque subject triangles, including 23,680 tee triangles. The reciprocal matrix has 15,037,252 nonzeros. The all-white furnace maximum is **1.000000000000**, the worst power reciprocity discrepancy is 9.10 × 10⁻¹³ mm² and the maximum white-solve residual is 1.93 × 10⁻¹³. The solver took 20 steps for white and 18 for black. About 0.213% of blocked power was closed locally after balancing. Maximum basis compression errors before packing at ρ = 0.04, 0.43 and 0.82 are 8.74 × 10⁻⁹, 6.54 × 10⁻⁵ and zero in E units.

The standalone shader passes `wgsl-check --forbid-holes`. Both `check --offline --json` records report `ok: true`, three deterministic passes each, six storage buffers per stage, 0 B workgroup memory, no diagnostics and no spatial warnings. Counting the built-in live parameter buffer separately gives at most seven. The shader and scene identifiers pass the Lane 35 token scan, excluding inherited asset paths. No tracked file was edited.

Reading `transfer.bin` back and evaluating the WGSL row layout and polynomial using float32 produced a jaw lift of 0.02053444402 and socket lift of 0.00221541979. Both differ from the float64 means by less than 10⁻¹⁰. Maximum absolute vertex error across the two full solutions was 2.53 × 10⁻⁷. This checks the binary handoff before GPU interpolation and target rounding.

The measured corneal key footprints are 48.58 and 68.11 equivalent pixels. The shirt appears only through the rough component, at 0.034 and 0.116 equivalent pixels. The rim is fully occluded in both eyes at this camera. These values describe the six-source visibility model at this particular pose. There are no painted glints.

## Scope and predictions

The intervention changes one scalar, the hemispherical reflectance of the rolled tee, from 0.04 to 0.82. Both arms use the Lane 31 fine pose, triangles, garment, chart, prior atlas and groom, the Lane 35 370 mm gate, 8° yaw, −2° pitch, exposure 2.04 and key axis. I predict positive jaw lift, at least a fivefold jaw-to-socket ratio, zero change in direct diffuse skin radiance, jaw error below 10% and a diffuse furnace maximum of one. The fixed display tests are ≤2% face pixels at Y ≤ 8, frame p1 from 3 to 20, and far-cheek p90 − p10 ≥ 40. The expected cost of the bake scales with the vertex count times 160 hemisphere rays plus at most two 24-spoke source integrals per vertex and sparse matrix passes. The live scene uses a constant number of reads per vertex, without iteration over the mesh or a shadow atlas.

The hypothesis is that directional sky access plus interreflection can open shadows while retaining the gradient across a turned cheek. A constant ambient term cannot explain a skin response to changing only the shirt. The direct-only diffuse arm is the negative control. A second discriminator is the strong spatial dependence of the response. Skin albedo, camera, lamp geometry, exposure and display transform remain identical throughout the intervention.

## Discrete radiance and passivity

All transport math uses binary64, in millimetres and linear RGB. Write E for irradiance divided by π. For a Lambertian substrate the outgoing radiance is B = ρ E. Each active vertex owns one third of the area of each incident triangle. A separate 2.4 m square floor at y = −255 mm has 3,200 triangles, diffuse reflectance (0.15, 0.128, 0.103), and sees the same lamps and sky as the subject. The real garment and all opaque mouth and eye triangles take part. The transparent cap is excluded from opaque occlusion. Intersections use both sides and shading uses the authored outward normals. Fixed-pose transfer omits shadowing by individual hair fibres.

### Hemisphere and penumbra

Cast a Fibonacci spiral under the cosine measure, rotated independently at each vertex. A first hit distributes its mass to the three triangle vertices with nonnegative barycentric weights. Escaping rays define V and the unnormalised first moment M. The bent axis is M / |M| where defined. For the affine sky L(d) = L₀ + dᵧ L₁, the sky integral is exactly V L₀ + Mᵧ L₁ under this quadrature. Retaining |M| avoids treating a broad cone as a single ray. Every ray spends its weight once.

For each disc, let D = k + s(u x + v y), with unit axis k, orthonormal tangents x, y and u² + v² ≤ 1. Light radiance is P |D|⁴ / s². The solid-angle Jacobian s² / |D|³ and the normalisation of the incident cosine cancel that fourth power. The unoccluded contribution to E is P times the average of max(a + b u, 0), with a = n·k and b = s √(1 − a²). This is zero for a ≤ −b, a for a ≥ b, and otherwise

    [a (acos z − z h) + (2/3) b h³] / π,     z = −a/b,  h = √(1 − z²).

Projected blocker coverage uses actual triangles. Along each spoke the primitive is a r²/2 + g r³/3, where g is the directional slope. Clip at the horizon, bracket blocker transitions on two radial intervals and bisect each detected edge six times. Multiply the analytic disc integral by the clear-to-total integral ratio over 24 spokes. This is exact for an unblocked disc and approximate for arbitrary occluders. A thin blocker between probes can be missed. No depth-map sample, quantised light texel, fixed ambient mask or per-region fill participates.

### Reciprocal exchange

Let H be the measured first-hit matrix and A the diagonal lumped area. Form a symmetric exchange measure for each pair

    Cᵢⱼ = Aᵢ Aⱼ (Hᵢⱼ + Hⱼᵢ) / (Aᵢ + Aⱼ).

This weights the estimate from the smaller receiver more heavily. At reciprocity it recovers exactly Aᵢ Hᵢⱼ. Add a 0.05% diagonal seed on blocked mass, then equilibrate C symmetrically to target row powers Aᵢ (1 − Vᵢ). A final symmetric reduction removes row excesses. Place any residual deficit on the same patch. That diagonal is a local, recurrent return within the existing budget. It never increases the aperture. Divide rows by Aᵢ and reserve 2 × 10⁻¹³ of hit mass for roundoff. Unreferenced vertices have no exchange.

With R = diag(ρ), T = F R, and D the sky plus both area sources, the solution is

    E = D + T D + T² (I − T)⁻¹ D.

The three terms are direct, first and all later orders. Since F ≥ 0, A F is symmetric and F 1 ≤ 1 − V, the total reflected power is bounded by incident power. Per channel q = ‖T‖∞ ≤ 0.82. The Neumann series converges to the unique solution. The solver stops when ‖Eₖ₊₁ − Eₖ‖∞ / (1 − q) < 10⁻¹¹. For a unit environment replace the entire incident field by one, hence D = V. If E ≤ 1 componentwise, V + F R E ≤ V + F 1 ≤ 1. Starting at zero proves the bound at all orders, including the perfectly white limiting test. The verifier checks the all-white supersolution, reciprocity, and the actual material fixed point without clipping. The furnace certificate applies to diffuse transport. The portrait finish, refractive eye layer and groom are separate.

### Final gather

The original finite-patch comparison overestimated jaw lift by 12.53%. Its full measurements are preserved in `patch_only_control.json`. Symmetric balancing conserves patch power but redistributes the solid angles of the surfaces seen by a point. This matters especially for tiny facial elements looking at a large floor or distant cloth. The revised model retains F for all power transfers and makes a separate observation with the original measured receiver matrix G = H (with the same roundoff reserve).

    E_obs = D + G R D + G R (E − D).

The last term contains all paths with two or more hits. There is no feedback from the observer into the finite surfaces. The sensor has zero area, G is nonnegative, and G 1 ≤ 1 − V, so the same furnace proof applies. The verifier records both the balanced patch value and the observation for each region in the same run. No mask enters the estimator. This correction applies to every vertex.

### Live shirt control

Factor the matrix by the number of tee visits. Let M contain every non-shirt column of T, and N the shirt columns at ρ = 0.82. For t = shirt_albedo / 0.82,

    C₀ = (I − M)⁻¹ D
    Cⱼ₊₁ = (I − M)⁻¹ N Cⱼ
    E(t) = Σ tʲ Cⱼ.

Set R₀ to the material matrix with a black absorber in place of the tee and R₁ to the tee-only matrix at 0.82. The observed coefficients are U₀ = D + G R₀ C₀ and Uⱼ = G (R₀ Cⱼ + R₁ Cⱼ₋₁). The shader evaluates U₀ through U₃ by Horner evaluation and uses t⁴ times the entire remaining white-endpoint tail. Thus white is exact to solver tolerance before packing. For 0 ≤ t ≤ 1 the error of this compression is nonnegative and at most t⁴ times the tail in each channel, and the result cannot exceed the white endpoint. Direct and first bounce use separate coefficients. Both scored arms also get independent full fixed-point solves. The stored coefficients are binary32 per object-space vertex. They can be viewed from the original camera without a screen-space lighting plate. Changing the pose, floor or source rig requires a new bake.

### Reference, optics and display

The independent Monte Carlo walk starts at uniformly chosen registered skin pixels and traces continuous positions on the triangles. At each vertex it samples each disc independently in area, casts visibility rays and draws a cosine-weighted continuation for sky and interreflection. From the fourth continuation the survival probability is 0.67 with inverse-probability compensation. It shares the mesh, BVH, albedos and physical source prescription. It reads no transfer matrix, balanced factors, analytic disc solution or fitted lighting. Common random numbers pair the two shirts, so the standard error is computed on per-path differences. Seed 410271 is used for the jaw, 410272 for the socket. The 95% interval is mean ± 1.96 estimated standard errors. It covers sampling noise only.

The skin masks are fixed geometrically before tracing. The jaw uses |x| < 53, 170 < y < 210, z > 85 and nᵧ < −0.50. The superior socket uses the ipsilateral globe centre, |Δx| < 14, −0.5 < Δy < 13.5, 0 < Δz < 20 and nᵧ < −0.25. Both use the frontmost opaque surface before groom compositing. Each lift is the pixel mean of the unexposed, linear diffuse Y difference with weights (0.2126, 0.7152, 0.0722). The lossless delta field and flattened row-major mask indices are in `intervention.npz`.

The corneal model evaluates six directional contributions from the same scene. Two filtered discs and the affine sky are visible along escaping rays. Skin and other opaque returns, the tee and the ground come from the first surface seen by either of two 128² octahedral probes at the gaze-dependent corneal apices. Occluded directions have no sky. If a source is absent along a ray its contribution is zero. The anterior cap uses an analytic sphere, refracted iris coordinates and a Fresnel mixture. A 0.13 mm Gaussian meniscus follows the closest projected point on the 18 segments of each lower lid. Its variance grows by pixel pitch²/12 and its amplitude shrinks proportionally. The integrated film stays stable without integer-pixel depth searches. Probe parallax across a single eye is approximate.

The sharp reflected rays at this view miss the shirt, even though 69 and 138 directional texels in the two probes see it. A second, rough reflection integrates each measured probe using the GGX distribution and Smith incident masking at the registered view. The filter includes octahedral solid angle, rejects the back hemisphere and normalises each row to unit mass. A 32² table per eye stores the result by path order and cloth power. The smooth and rough returns share one Fresnel budget. Rough weight is 0.06 + 0.44 times the local film coverage and the chosen GGX slope parameter is 0.14. These are look-development assumptions. They apply everywhere on the globe, with no minimum imposed on a particular source. `cornea_source_footprints_px` reports integrated filter weights before Fresnel and groom. Values measure effective pixel coverage. The key and rim overlap the open-sky footprint.

The CPU plate uses the Lane 29 raster and strand footprint routines on the Lane 31 geometry. Actual strand knots contribute optical depth and incident light from their barycentric roots. The shader uses additive ribbons and half-float intermediate targets. CPU geometry registration uses the inherited float32 rasterizer. The solver and path estimator use float64. CPU and Metal can differ at triangle edges, in accumulation precision and in display quantisation. The display treatment includes atlas-based gloss and a filtered eye layer, with a fixed rational shoulder x(x + 0.036)/(x² + 0.74x + 0.105) before sRGB. It preserves black. This differs from the M12.5 toe. The shirt comparison isolates transport, while comparing the whole portrait to M12.5 also includes the new finish, hair approximation and lighting rig.

Measure Y from uncompressed 8-bit sRGB pixels using the same weights. The end-exclusive face box is (361,263) to (696,598) from Lane 35. The far cheek is (613,452) to (677,516) from Lane 34. The frame percentile includes the complete 1024² frame. The original 14.6% estimate used hand crops. The control field in the metrics remeasures the archived WebP with the registered boxes. Lossy publication WebPs are never inputs to the new scores.

## Reproduce from the Loft workspace root

The CPU wrapper is inherited from Lane 35. It holds the host light lock while using sandbox-local lock records, an offline uv environment and one CPU core. It invokes `~/.local/bin/agent-build --light --cpu-cores 1 -- uv run --no-project --with numpy --with scipy --with pillow python -B`. The verifier builds the local single-threaded C++ triangle kernel with Apple Clang, writes the two coefficient tables, runs static checks and produces the lossless analysis data, four q95 portraits, proof sheet and metrics. No GPU operation is part of this command.

```sh
D=out/campaign_12h_continuum_frontier/epoch_1/A01_albedo_multibounce_lighting
bash "$D/cpu.sh" a01_multibounce_verify.py
target/lab/loft wgsl-check --forbid-holes --json "$D/a01_multibounce.wgsl"
target/lab/loft check "$D/jaw_return.loft" --offline --json
target/lab/loft check "$D/jaw_return_black.loft" --offline --json
```

The two scene files differ only in the default value of `shirt_albedo`. The allowed range is 0 to 0.82. `bounce_order` selects direct (0), direct plus first (1) or all orders (2). The live diagnostic views bypass groom and display shoulder. The swapchain still encodes sRGB, so values above one saturate in PNG. Use `intervention.npz` for exact linear differences.

| view_mode | Quantity |
|---|---|
| 0 | Beauty |
| 1 | Diffuse radiance at selected order |
| 2 | First return only |
| 3 | Later returns only |
| 4 | Dome escape fraction |
| 5 | Bent direction encoded in [0,1] |
| 6 | Skin-only white minus black diffuse radiance, multiplied by 64 |

## M4 Metal handoff · orchestrator only

The following commands are for the central orchestrator. The lane ran no render or profile. Keep the two full-frame PNGs lossless for pixel comparisons. Check that the black default matches the live override. These commands assume the pinned lab binary and the original Lane 31 and 35 tables are present.

```sh
set -eu
D=out/campaign_12h_continuum_frontier/epoch_1/A01_albedo_multibounce_lighting
capture_a01() {
  scene=$1
  stem=$2
  shift 2
  tools/gpu_lock.sh target/lab/loft render "$D/$scene.loft" \
    --size 1024x1024 --time 0 --variant det-only "$@" --out "$D/$stem.png"
}
capture_a01 jaw_return white
capture_a01 jaw_return_black black
capture_a01 jaw_return black_live --live shirt_albedo=0.04
capture_a01 jaw_return direct --live bounce_order=0
capture_a01 jaw_return through_first --live bounce_order=1
for v in 1 2 3 4 5 6
do
  capture_a01 jaw_return "view_$v" --live view_mode="$v"
done
cmp "$D/black.png" "$D/black_live.png"
bash "$D/cpu.sh" a01_multibounce_verify.py --metal white.png black.png
```

The last command writes `metal_luma.json` separately from CPU evidence. The profile CLI uses scene defaults. Run timed blocks under the exclusive global gate, which includes the GPU slot. Record the adapter and reject a non-M4 or non-Metal result. Replace any contended block before calculating the median of three block p95 values per arm. Each block p95 is the 285th sorted sample of 300 after 30 warmup frames. Use the actor and groom pass times as well as total frame work. The campaign budgets are 4.5 ms for actor, 4 ms for the whole groom and 12 ms for frame, with 10 ms as the stretch target.

```sh
set -eu
D=out/campaign_12h_continuum_frontier/epoch_1/A01_albedo_multibounce_lighting
for block in 1 2 3
do
  for arm in jaw_return jaw_return_black
  do
    ~/.local/bin/agent-build --zero-contention -- target/lab/loft profile "$D/$arm.loft" \
      --size 1024x1024 --time 0 --variant det-only --warmup 30 --frames 300 \
      --json "$D/profile_${arm}_${block}.json"
  done
done
```
