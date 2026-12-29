# Tier 3A skin and eye optics

## Worker 4 integration contract

**Geometry calibration from Worker 1.** Scale the centered eye position by `12.6 / 16.223` before both eye calls. Leave directions at unit length. Worker 2's `t2_unpack_dome_oil` returns amplitude, scale, oil and roughness. Decode each packed texel before mixing. Use `Tier2Albedo.y` directly as ln_hemo.

Use the exact signatures from the master contract. Import the two modules separately.

```wgsl
//@import "../tier3_optics/tier3_voronoi_skin.wgsl" as skin
//@import "../tier3_optics/tier3_caustic_eye.wgsl" as eye
```

1. Supply unit vectors, mm and linear RGB. For skin pass **neutral head-local** position and frame to the domes before posing. Use `aa = skin::t3_skin_footprint(mm_per_pixel, dot(N_macro,V))` with `mm_per_pixel = 2.0 * half_height_mm / 1024.0` at the camera target. Multiply dome amplitude by `aa.x` and pore mask by `aa.y` when calling `skin::t3_voronoi_skin_domes`. No fragment derivatives. The returned xy are **additive normal components**. Use `d = domes.xy - tier2_relief.xy` for height derivatives in mm/mm, then `N_micro = normalize(N_macro + T*d.x + B*d.y)` in the lighting frame. Apply tangent sign to B once. Multiply the other AO factors by domes.z and add domes.w to roughness.
2. Call `skin::t3_shade_skin_nobody` with these values. Put only its RGB on Plate. Store `key_col * key_vis * cavity_ao * skin::t3_skin_spec_dual_lobe(N_macro,N_micro,V,L_key,rough,oil,region_id)` on SpecPlate. The helper already includes the cosine. The fourth channel of the first call is the luminance of that product. Light colors are incident irradiance, with white Lambertian radiance equal to irradiance divided by π.
3. Globe center is the local origin. Use the Tier 1 manifest center and transform P, N, V and L to the same eye axes. For the right globe mirror their x components together to put the nasal corner at negative x. +Y is up and +Z is gaze. Use `q = eye::t3_eye_refracted_iris_uv(P_local_mm,V_local,7.8,9.55)` (apex z 12.6, axial depth 3.05). Compute `g = eye::t3_sample_caustic_lut_coords(q.xy,5.9,L_key_local) * vec3f(63,63,15)`. Floor g and interpolate the eight adjacent Quad rows, clamping high indices to (63,63,15), with index `(z*64u+y)*64u+x`. Use the RGB directly in `eye::t3_shade_eye_nobody` with linear iris base (suggested 0.115,0.051,0.021 for subject 0 and 0.145,0.202,0.222 for subject 1) and lid visibility 1 open. The table includes transmission and projected area. Keep the whole eye off the skin blur path.
4. In finish call `skin::t3_sss_screen_weights(i)` for i = 0u through 3u. RGB is the **total** band mass and w is the radius in mm (0, 0.45, 1.2, 3.5). Use the center once, then average rotated opposing pairs or Vogel taps per ring at w / mm_per_pixel. Reject off-skin and discontinuous depth taps. Renormalize per channel over accepted weights. Add SpecPlate once **after** diffusion, then resolve hair and apply the display transform.

The scene source inspected here uses group 1 binding 8 for `CorneaCausticLUT`, just like the harness. It uses tissue IDs in Plate.w, zero for eyes, and 8 samples per noncentral ring. The skin specular hint is optional. The scene further attenuates SpecPlate under the hair roots. No optics helper reads a binding, clock or derivative. Use the master contract's subject, component and region IDs unchanged.

## Exact shader API

```wgsl
fn t3_skin_footprint(mm_per_pixel: f32, n_dot_v: f32) -> vec2f

fn t3_voronoi_skin_domes(
    p_rest_mm: vec3f, n_macro: vec3f, t_macro: vec3f, b_macro: vec3f,
    dome_amp_mm: f32, dome_scale_01: f32, pore_mask: f32, strain: f32
) -> vec4f

fn t3_skin_spec_dual_lobe(
    N_macro: vec3f, N_micro: vec3f, V: vec3f, L: vec3f,
    rough_base: f32, oil_mask: f32, region_id: u32
) -> vec3f

fn t3_shade_skin_nobody(
    P: vec3f, N_macro: vec3f, N_micro: vec3f, V: vec3f, L_key: vec3f,
    key_col: vec3f, key_vis: f32, fill_col: vec3f, rim_col: vec3f,
    albedo_lin: vec3f, ln_hemo: f32, rough_base: f32, oil_mask: f32,
    cavity_ao: f32, thickness_mm: f32, region_id: u32
) -> vec4f

fn t3_sss_screen_weights(tap_idx: u32) -> vec4f

fn t3_eye_refracted_iris_uv(
    P_local_mm: vec3f, V_local: vec3f, cornea_r_mm: f32, iris_plane_z_mm: f32
) -> vec4f

fn t3_sample_caustic_lut_coords(iris_xy_mm: vec2f, iris_r_mm: f32, L_local: vec3f) -> vec3f

fn t3_shade_eye_nobody(
    P_local_mm: vec3f, N_local: vec3f, V_local: vec3f, L_key_local: vec3f,
    key_col: vec3f, key_vis: f32, caustic_rgb: vec3f, iris_col_base: vec3f,
    subj: u32, lid_ao: f32
) -> vec3f
```

## Surface math

Nobody's `src/hucre/kubbe.wgsl` provides the PCG lattice, weighted soft Voronoi and pore profile. The two finite-support windows below let us differentiate through stencil changes. A local change in width must keep the seed positions fixed. Replacing the pitch by an interpolated value inside `p_rest_mm / pitch` would produce jumps across the head.

For unit rest tangent e, signed strain s clamped to [−1,1], and scale l = 0.86 + 0.28 × dome_scale_01, define A = 1.06 + 0.24s and M = A^(2/3) [I + (A^−2 − 1) eeᵀ]. This metric has determinant one. Tangential compression narrows and raises the relief. Let H(a,b,x) denote smoothstep.

* **Domes.** At pitch S = 0.55 mm, use 27 neighboring 3D cells. The site is cell + 0.08 + 0.84 PCG3(cell,201). For site offset v = site − p/S and random size z = fract(61.7 r.y + 17.3 r.z), use k = 5.5/l² and W = exp(−k(vᵀMv − 0.55z)). The window U is the product of 1 − H(1.15,1.5,|cᵢ|) over the three cell-center offsets c. With D = 10⁻⁷ + Σ WU the dome height factor is 1 + 2.2 ln(D)/k and its gradient is 2.2 Σ W(2k U Mv + ∇U)/(S k D), where ∇U differentiates with respect to p/S. The height multiplier is 1.25 × amp with amp = clamp(dome_amp_mm,0,0.05)(1 − 0.24s).
* **Pores.** Sample eight sites from the independent 0.22 mm lattice with seed 509, jittered into [0.22,0.78]³. For radius b = (0.23 + 0.15 ξ)l in cell units, q = vᵀMv/b², height in mm is −0.20 × 0.22 b × density × [1 − H(0.25,0.72²,vᵀv)] × [1.28 exp(−q) − 0.28 exp(−q/2.4)]. Density is H(0.52,0.77,η) with ξ,η from the same PCG site. The derivative includes the rim and support window. Occlusion uses only the Gaussian center. Mask pores away on vermilion, reduce them over lids and dense undercoat.
* **Output.** Multiply pore terms by pore_mask. Let d = saturate(amp/0.009), C = H(0.62,1.25,height factor), G = 1 − H(0,0.62,height factor), and O be masked pore occlusion. Return the negative tangent and bitangent projections of the combined height gradient, visibility 1 − d(0.18G + 0.38O) and roughness delta d(0.069G + 0.058O − 0.037C). An amplitude of zero bypasses both lattices and gives (0,0,1,0).
* **Footprint.** At f = |mm_per_pixel| / max(|N·V|,0.15), the gains are 1 − H(0.075,0.225,f) and 1 − H(0.047,0.125,f). The front-facing portrait at 0.308594 mm/px has gains (0,0), the eye crop at 0.085938 has (0.9848,0.5012), and the hairline crop at 0.113281 has (0.8379,0.0609). The maximum is 35 PCG site evaluations per skin pixel, zero when the amplitude is off.

### Separate reflection and transmission

The two GGX evaluations follow Nobody's `src/cizici/yuzey.wgsl` and `temel.wgsl`. For roughness r, use a² = r⁴ + 0.0036, D = a² / [π(1 + (a²−1)(N·H)²)²] and correlated visibility 0.5 / [nl √(a² + (1−a²)nv²) + nv √(a² + (1−a²)nl²)]. Multiply by nl and Schlick Fresnel with F₀ = 0.028(0.8 + 0.4 oil). The finite source variance bounds the sharp lobe. Broad r = clamp(rough_base + 0.10,0.48,0.65) uses N_macro. Sharp r = clamp(0.35 + 0.32(rough_base−0.46) − 0.11 oil − 0.02 wet,0.22,0.36) uses N_micro. Wet is 0.68 on regions 1 and 2, 0.36 on 10, otherwise 0. Oil mixes toward 1 by wet. The sharp lobe fraction is 0.15 + 0.27 oil.

The ABI supplies one light direction. The directional LTC for vellus uses a determinant-one shear q = L + 1.15 nl(V − nv N), density nl/(π |q|⁴), and grazing factor (1 − nv)⁴ + 0.32(1 − nl)⁴. Oil suppresses fuzz. The warm specular tint is fixed because the spec helper takes no pigment. The soft rim uses √albedo for the local melanin tint. Nobody's textured LTC rectangle integral and explicit hair visibility are outside this interface.

For hemoglobin h = clamp(exp(ln_hemo),0.004,0.15)/0.02, the channel radii are (3.5,1.2,0.45) × h^(−0.13,−0.37,−0.27) mm. Use Burley length d = radius/6 and radial survival S(x) = ¼ exp(−x/d) + ¾ exp(−x/(3d)). Differences of S at 0, 0.225, 0.825, 2.35 and infinity give the four masses. The center uses max(0, mix(N_macro·L,N_micro·L,0.42)). Each remaining band wraps with w = r/(5+r) and max(0,N_macro·L+w)/(1+w)² for ring radius r. Thin tissue uses exp(−thickness_mm/radius) × (0.55,0.25,0.10), scaled by 1 for ears and nose, 0.12 elsewhere, with back illumination and rim. P is reserved for the ABI. Directional illumination needs no position falloff.

Screen filtering uses the reference h = 1. RGB masses sum to (1,1,1) in the CPU float32 check.

| Band | Radius mm | R | G | B |
|---:|---:|---:|---:|---:|
| 0 | 0 | 0.170496 | 0.403370 | 0.711644 |
| 1 | 0.45 | 0.300647 | 0.402960 | 0.269181 |
| 2 | 1.20 | 0.328583 | 0.178738 | 0.019153 |
| 3 | 3.50 | 0.200274 | 0.014932 | 0.000022 |

## Eye math and table ABI

The MIT notice for Ediz Ege Mercan's Nobody is in `LICENSE.Nobody`. The bake and view shader share the quadrics, smooth union, vector Snell and unpolarized dielectric Fresnel from `src/goz/{kostik.ts,olcu.ts,goz.wgsl}`. The original uses IOR 1.336, a default pupil of 1.65 mm, axial depth 3.10 mm, a vertically compressed aperture, a Cartesian table, uniformly spaced degrees and irradiance plus entry coordinates. This slice uses the requested IOR 1.376, pupil 1.75 mm, depth 3.05 mm, rotational symmetry, RGB plus sharpness and uniformly spaced **cosines**. Do not bind Nobody's source table here.

1. For p in optical mm use sag s = 12.6 − p.z, globe distance a = |p| − 11.6 and asphere b = (p.x² + p.y² + 0.8s²)/(2×7.8) − s. Q = −0.2. With w = saturate(0.5 + 2(a−b)), surface F = mix(a,b,w) − 0.25w(1−w). Find the first quadratic intersection and refine F = 0 with four Newton updates using the blended gradient. The view ray uses signed distances from the cage so the mesh only supplies coverage.
2. With external direction d = −L or −V, c = −d·N, index n, g = √(n² − 1 + c²), the transmitted direction is [d + (c−g)N]/n. Fresnel is ½[(g−c)/(g+c)]²[1 + ((c(g+c)−1)/(c(g−c)+1))²]. At axial incidence F = 0.025042796 for n = 1.376. The eye helper returns xy in mm, |xy|/5.9 and F. Rays missing the aperture return a finite radius beyond the iris.
3. Both paths solve z = 9.55 − 0.25ρ − 0.40ρ(1−ρ) with ρ = saturate((r−1.75)/(5.9−1.75)). This keeps the reference's 0.25 mm rim recession and adds a 0.10 mm concave stromal bowl. Four Newton steps include dz/dr. The baker uses RGB indices (1.372,1.376,1.384). The view uses the central index.
4. Each slice uses 1536² midpoint rays over ±8.2 mm in a plane perpendicular to L = (√(1−μ²),0,μ). Trace half by mirror symmetry. The reflected half is included in the flux 2(16.4/1536)²(1−F)[1−H(5.5,6.3,r_entry)]. Keep forward hits in the iris annulus. Bilinearly splat weighted rays at (63r/5.9,63φ/π), φ = atan2(|y|,x). A +X light focuses toward **−X**, the φ = π edge. At runtime use φ = acos(clamp(dot(xy,L.xy)/max(10⁻⁸,|xy| |L.xy|),−1,1)). The center is masked and the axial slice is azimuthally constant.
5. Rows are `(lz * 64 + iy) * 64 + ix` with ix = 0…63 for r/5.9, iy = 0…63 for φ/π and lz = 0…15 for (μ−0.05)/0.95. Coordinates include both endpoints. `read_cornea` in the harness caps the low index at (62,62,14) and computes fractions **after** capping. The last row is 65535. The shader fades direct transmission below μ = 0.05.
6. The exact area of the folded bilinear basis is 2 Δφ Δr² Aᵢ Bⱼ, with A = [1/6,1,2,…,62,63/2−1/6] and B = [½,1,…,1,½]. This integrates to π × 5.9². Apply the same Gaussian to flux and area (σφ = 0.85, σr = 1.05 nodes), divide, mask the pupil, then restore each channel's accepted ray flux. This avoids bright polar seams.
7. The gold color combines the slight physical dispersion with a deliberate adaptation of Nobody's opposite-side enhancement. Before final normalization multiply RGB by 1 + (1.06,0.48,−0.50) × H(0.10,0.90,−cosφ) × H(1.85,3+1.15μ,r) × [1−H(4.45,5.55,r)] × √(1−μ²) × H(0,0.82,Y). This moves the tint toward the pupil at grazing incidence without adding light to unlit texels. The fourth value is max(0,Y−meanY)/max(Y,10⁻⁸), with meanY = accepted luminance flux / π(5.9²−1.75²). It is a diagnostic concentration measure. Never multiply RGB by it.
8. The eye shading adapts `goz.wgsl` and `iris.ts` to the binding-free interface. Circular noise coordinates avoid angular seams in the fiber bundles. Scalloped gold collarettes, crypts, contraction furrows, limbal absorption and subject palettes are procedural. The sclera uses globe arc length, vessel absorption and a nasal caruncle. The moving lids in Nobody use extra geometry and textures. Here the upper shadow and lower tear arc use local parabolas and lid_ao. The softbox is a tilted rectangle in reflection space. Full skin diffusion must exclude this entire result.

## Verification log

```sh
OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 PYTHONPATH="$HOME/.cache/uv/wheels-v6/pypi/scipy/1.18.1-cp312-cp312-macosx_14_0_arm64" "$HOME/.local/share/uv/tools/mflux/bin/python" -B -u out/tier_pyramid_v1/tier3_optics/bake_cornea_caustic_lut.py
target/lab/loft wgsl-check --forbid-holes --json out/tier_pyramid_v1/tier3_optics
```

The shared wrapper could not open its cache lock in this sandbox. The small single-threaded CPU bake ran directly in 64-row batches. No GPU execution, Rust changes or scene edits.

* `CorneaCausticLUT.bin` has 65,536 Quads, exactly **1,048,576 bytes**, raw little-endian f32. SHA-256 `249c44f8c333b01f801a97199abe66f0e69e69e2f85986377bb19e37db8bbf46`. The readback is bit-identical to the emitted array. Zero nonfinite values. All four minima are zero and maxima are (1.3191241, 1.1916094, 1.2040434, 0.8489969). The baker rejects RGB above 4.0. Axial azimuthal range is zero. All 65,536 trilinear node addresses agree with the serialized layout.
* Largest relative error over 16 × 3 area integrals versus accepted bundle flux was **2.172 × 10⁻⁹**. Mean annular RGB at μ = 0.05 was (0.155604, 0.155112, 0.154126) and at μ = 1 was (0.943613, 0.943086, 0.941931). The measured integrated Y sequence in increasing μ was 15.47383, 18.61850, 22.04906, 25.76455, 29.77162, 34.07915, 38.70430, 43.66620, 48.99247, 54.72147, 60.90074, 67.43155, 74.09275, 80.77867, 87.43866, 94.06407 mm² per unit incident irradiance.
* A separate 768² beam check at slices 0, 3, 10, 14 and 15 differed from the final 1536² result by at most 0.00121 RMS RGB per slice and 0.0311% integrated channel flux. A CPU ray audit at 0°, 15°, 45°, 75° and 87° found maximum |length²−1| of 4.45 × 10⁻¹⁶ and maximum accepted iris depth residual 4.01 × 10⁻⁷ mm. A float64 central-difference check at 512 rest positions including stencil boundaries, step 10⁻⁶ mm, found maximum absolute slope differences of 8.71 × 10⁻⁹ for 0.012 mm domes and 4.03 × 10⁻⁹ for pores. These are checks on the equations.
* The 1120 × 516 WebP at quality 95 uses equal exposure (linear RGB / 1.50 followed by sRGB). It samples the binary by trilinear interpolation. At the brightest radius along −X, compare Y to the same radius along +X.

| Angle | Fractional slice | Radius mm | RGB at −X | Y(−X) / Y(+X) |
|---:|---:|---:|---|---:|
| 15° | 14.4620 | 2.997 | 1.1844, 1.1480, 1.0802 | 1.044 |
| 45° | 10.3754 | 3.278 | 1.2894, 1.0874, 0.6797 | 1.297 |
| 75° | 3.2971 | 2.903 | 1.1805, 0.9446, 0.4735 | 1.955 |

Loft reported `checked=3`, `failed=0`, `ok=true` with holes forbidden. All three have empty required-feature lists. The harness imports both modules and exposes `test_tier3_fs`. Only the harness binds the single read-only table. The two libraries contribute zero bindings and 0 B of workgroup storage. The sibling `tier_pyramid_compare.wgsl` also passed a read-only check with the two imports and nine entry points at the time of verification. Metal appearance, temporal shimmer and timing remain for the Orchestrator's live gate.
