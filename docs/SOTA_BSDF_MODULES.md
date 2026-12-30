# Specialized BSDFs

All three evaluators take unit view and light directions pointing away from the
interaction, with colors in linear RGB. The local surface normal is +Z. Each
evaluator returns a BSDF in inverse steradians. Multiply by the incident
projected cosine when integrating light. For hair, use the absolute cosine or
call `hair_scattering` to get the projected response directly.

Import the Loft functions and insert the matching WGSL fragment into the pass.
WGSL callers can include each fragment on its own and call the same functions.
The modules expose evaluation for direct lighting. A path tracer supplies its
own sampling distribution and PDF.

## Fiber hair and fur

In [Chiang et al. (2016)](https://www.disneyanimation.com/publications/a-practical-and-controllable-hair-and-fur-model-for-production-path-tracing/)
and [PBRT-v4 §9.9](https://www.pbr-book.org/4ed/Reflection_Models/Scattering_from_Hair),
the scattering from a cylinder is `S = Σ M_p A_p N_p`. For each order, let
`a = cos(theta_i) cos(theta_o')/v_p` and
`b = sin(theta_i) sin(theta_o')/v_p`. Then
`M_p = exp(-b) I0(a)/(2 v_p sinh(1/v_p))`. The shader evaluates the scaled
logarithm of the Bessel function and combines the remaining exponent terms
before exponentiating. R, TT and TRT shift the outgoing angle by
`(-2, 1, 4) * alpha_rad` and use variances `(1, 1/4, 4) * v_R`.

The azimuthal lobe is a logistic PDF trimmed to ±π around
`2p gamma_t - 2 gamma_o + pπ`. For exact dielectric Fresnel `F` and
Beer transmission `T` across the refracted chord, the attenuations are
`F`, `(1-F)^2 T`, `(1-F)^2 T(FT)`, and
`(1-F)^2 T(FT)^2/(1-FT)`. The last term uses a uniform azimuth and the
unshifted TRT variance.

`beta_m` and `beta_n` control longitudinal and azimuthal width. They are
clamped to [0.01, 1] to keep the lobes finite. `h` is the signed projected
ribbon offset in fiber radii, from −1 to +1. `eta` defaults to 1.55, and
`alpha_rad` defaults to 2°. `hair_sigma_from_melanin(eumelanin,pheomelanin)`
uses PBRT's two RGB absorption spectra. `hair_sigma_from_reflectance(c,beta_n)`
uses the fitted squared log inversion. Decode encoded sRGB to linear RGB before
passing it to that function. Both converters return absorption per fiber radius.

Use +X root to tip. `hair_eval_world` builds a view-facing ribbon from the
nonzero world-space tangent and the view direction. Use `hair_eval` with your
own frame when the geometry supplies the ribbon normal.

```wgsl
var p = hair_defaults();
p.sigma_a = hair_sigma_from_melanin(0.45, 0.18);
let fiber = hair_eval_world(p, tangent, view, light);
```

## Stochastic GGX glints

[Deliot and Belcour (2023)](https://ggx-research.github.io/publication/2023/06/09/publication-glints.html)
replace `D(h)` in the Cook–Torrance BRDF with
`D(n) Σ B(n_j, R D(h)/D(n)) / (N R)`. The footprint area is
`A = abs(det(duv_dx,duv_dy))`, with facet count `N = max(1, A rho)`.
The footprint's area, aspect and orientation select adjacent virtual grids.
Each grid receives its share `n_j` of the trials before sampling. The
spatial simplex and angular lattice share deterministic seeds across edges.

The shader uses the paper's gated normal count with a softened quantile edge
and a slope-space angular grid. These choices keep the filtered count
continuous as a grid's trial share vanishes. The normal approximation and
the spatial/angular interpolation affect the exact count distribution. When
the expected reflecting count at the NDF peak grows from 12 to 64, the result
fades into continuous GGX with Filament/Turquin multiple-scattering compensation.
The directional white single-scatter integral is estimated with 64
visible-normal samples. At and above 64 the response is independent of the UV
and grid seeds.

`roughness` is perceptual GGX roughness, `f0` is normal-incidence reflectance,
and `glint_log_density` is log₂ of facets per square metre. `glint_roughness`
controls the slope-space correlation width and sets the paper's reflectivity
ratio `R = glint_roughness²`. Use a continuous metric UV chart and pass
screen-space derivatives taken before material branches, or ray differentials.
The simpler `glint_eval(p,wo,wi,uv,footprint_m)` expects the width of a square
pixel footprint in metres.

```loft
use stdlib::materials::glint_ggx::{glint_defaults,glint_eval}
pub fn mica(wo: v3, wi: v3, uv_m: v2, pixel_width_m: f) -> rgb {
  glint_eval(glint_defaults(),wo,wi,uv_m,pixel_width_m)
}
```

## Woven yarns

[Sadeghi et al. (2013)](https://doi.org/10.1145/2451236.2451240) model each
yarn as a dielectric cylinder. The surface response is
`F_r cos(phi_d/2) g(gamma_s,theta_h)`. The tinted volume response is
`A F_ti F_to ((1-k_d) g(gamma_v,theta_h)+k_d)/(cos(theta_i)+cos(theta_o))`.
The sum is divided by `cos²(theta_d)`. Correlated azimuthal masking and
longitudinal projection use the paper's Gaussian interpolation between the
product and the minimum of the two directional terms. Projected yarn coverage
and gaps supply its patch normalization.

The warp and weft have orthogonal in-plane axes (+X and +Y). Each family is
integrated at two symmetric tangent tilts. Colors, paired Gaussian widths
`gamma_s` and `gamma_v` in radians, and paired isotropic fractions `k_d`
are independent. Use `a_warp` and `a_weft` for mean coverage; a sum below
one leaves gaps. `warp_mask = 0.5` keeps those proportions. A filtered weave
map can move the local proportion toward warp (1) or weft (0) at fixed total
coverage. A fitted [Zeltner et al. (2022) LTC](https://github.com/tizian/ltc-sheen)
adds grazing fuzz controlled by `sheen_color` and `sheen_roughness`. This is
a two-tangent-per-yarn specialization of the cylinder model, with a separate
fuzz layer. [Irawan–Marschner](https://www.graphics.cornell.edu/pubs/2006/IM06.pdf)
and [Khungurn et al.](https://research.cs.cornell.edu/ctcloth/) describe spatial
weave and fiber-scale models for applications requiring explicit yarn geometry.

```wgsl
var p = woven_defaults();
p.warp_color = vec3f(0.025,0.22,0.31);
p.weft_color = vec3f(0.35,0.045,0.08);
let silk = woven_eval(p,view_in_yarn_frame,light_in_yarn_frame,filtered_warp_mask);
```

## Comparison scene

`scenes/smoke_sota_lobes.loft` shows copper-toned fiber, silver-blue mica
and two-tone silk in that order. The hair is shaded as a sparse fiber shell
over a sphere. The weave is a filtered 2/2 twill. Rotate the key and golden
rim with `light_angle`, turn the camera with `camera_angle`, and change
the footprint with `zoom`.

```sh
loft play scenes/smoke_sota_lobes.loft
loft render scenes/smoke_sota_lobes.loft --live light_angle=0.5 --size 1440x760 --out sota_lobes.png
cwebp -q 95 -m 6 sota_lobes.png -o sota_lobes.webp
```

For repeated comparisons, open one `loft-tools serve` session and vary
the values in each render request.

```sh
loft-tools serve scenes/smoke_sota_lobes.loft --port 7742 --size 1440x760
# In another terminal
curl -fsS http://127.0.0.1:7742/render \
  -d '{"set":{"light_angle":0.5,"camera_angle":0.15,"zoom":1.2},"out":"twill-rim.webp"}'
```
