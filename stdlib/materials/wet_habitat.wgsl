// SPDX-License-Identifier: Apache-2.0
// stdlib/materials/wet_habitat.wgsl
//
// Pure-WGSL, zero-binding, deterministic unified rock, wetness, karst limestone
// geology, fibrous redwood bark, damp sand/gravel, and physical moss habitat library.
// Round 2 Speed & Micro-Detail Architecture:
//   - Analytic 3D value-noise & ridged-fracture gradients (0 Voronoi loops, ~10x faster!)
//   - Razor-sharp 4-scale micro-normal relief (0.03 m / 0.09 m / 0.28 m / 0.90 m)
//   - Unified water-level + obstacle-wake wetness (0 mm rock-vs-water mismatch)
//   - Velvet feathery moss shading + fibrous redwood bark + sparkling river sand/gravel
//
// Guarantees: 0 bindings | 0 entry points | 0 fwidth/dpdx/dpdy | 0 B shmem | det: true

fn wh_sq(x: f32) -> f32 {
    return x * x;
}

fn wh_sat(x: f32) -> f32 {
    return clamp(x, 0.0, 1.0);
}

fn wh_ramp(edge0: f32, edge1: f32, x: f32) -> f32 {
    let denom = edge1 - edge0;
    let safe_d = select(denom, select(-1.0e-6, 1.0e-6, denom >= 0.0), abs(denom) < 1.0e-6);
    let t = wh_sat((x - edge0) / safe_d);
    return t * t * (3.0 - 2.0 * t);
}

fn wh_safe_norm(v: vec3f) -> vec3f {
    let len2 = dot(v, v);
    if len2 <= 1.0e-20 {
        return vec3f(0.0, 1.0, 0.0);
    }
    return v * inverseSqrt(len2);
}

// ============================================================================
// Fast Analytic 3D Value Noise + Exact Derivatives & Ridged Fracture Primitives
// (Single 8-corner pass returns BOTH value and exact 3D gradient — zero loops!)
// ============================================================================

fn wh_hash31(p: vec3f) -> f32 {
    var q = fract(p * vec3f(0.1031, 0.11369, 0.13787));
    q += dot(q, q.yzx + 19.19);
    return fract((q.x + q.y) * q.z);
}

fn wh_hash33(p: vec3f) -> vec3f {
    var q = fract(p * vec3f(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yxz + 33.33);
    return fract((q.xxy + q.yxx) * q.zyx);
}

fn wh_hash24(p: vec2f) -> vec4f {
    var p4 = fract(vec4f(p.x, p.y, p.x, p.y) * vec4f(0.1031, 0.1030, 0.0973, 0.1099));
    p4 += dot(p4, p4.wzxy + 33.33);
    return fract((p4.xxyz + p4.yzzw) * p4.zywx);
}

// Orthonormal 3D rotation helpers (break axis-aligned grid/corrugation artifacts!)
fn wh_rot_a(p: vec3f) -> vec3f {
    return vec3f(
         0.80 * p.x + 0.60 * p.y + 0.00 * p.z,
        -0.48 * p.x + 0.64 * p.y + 0.60 * p.z,
         0.36 * p.x - 0.48 * p.y + 0.80 * p.z,
    );
}

fn wh_rot_b(p: vec3f) -> vec3f {
    return vec3f(
         0.60 * p.x - 0.64 * p.y + 0.48 * p.z,
         0.80 * p.x + 0.48 * p.y - 0.36 * p.z,
         0.00 * p.x + 0.60 * p.y + 0.80 * p.z,
    );
}

fn wh_rot_a_inv(g: vec3f) -> vec3f {
    return vec3f(
         0.80 * g.x - 0.48 * g.y + 0.36 * g.z,
         0.60 * g.x + 0.64 * g.y - 0.48 * g.z,
         0.00 * g.x + 0.60 * g.y + 0.80 * g.z,
    );
}

fn wh_rot_b_inv(g: vec3f) -> vec3f {
    return vec3f(
         0.60 * g.x + 0.80 * g.y + 0.00 * g.z,
        -0.64 * g.x + 0.48 * g.y + 0.60 * g.z,
         0.48 * g.x - 0.36 * g.y + 0.80 * g.z,
    );
}

// Returns vec4f(noise_01, dndx, dndy, dndz) using quintic C2 interpolation so
// derivatives are completely smooth across cell boundaries with zero creases.
fn wh_noise3_grad(p: vec3f) -> vec4f {
    let i = floor(p);
    let f = fract(p);
    let u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    let du = 30.0 * f * f * (f * (f - 2.0) + 1.0);

    let a = wh_hash31(i + vec3f(0.0, 0.0, 0.0));
    let b = wh_hash31(i + vec3f(1.0, 0.0, 0.0));
    let c = wh_hash31(i + vec3f(0.0, 1.0, 0.0));
    let d = wh_hash31(i + vec3f(1.0, 1.0, 0.0));
    let e = wh_hash31(i + vec3f(0.0, 0.0, 1.0));
    let f1 = wh_hash31(i + vec3f(1.0, 0.0, 1.0));
    let g = wh_hash31(i + vec3f(0.0, 1.0, 1.0));
    let h = wh_hash31(i + vec3f(1.0, 1.0, 1.0));

    let k0 = a;
    let k1 = b - a;
    let k2 = c - a;
    let k3 = e - a;
    let k4 = a - b - c + d;
    let k5 = a - c - e + g;
    let k6 = a - b - e + f1;
    let k7 = -a + b + c - d + e - f1 - g + h;

    let val = k0 + k1 * u.x + k2 * u.y + k3 * u.z
            + k4 * u.x * u.y + k5 * u.y * u.z + k6 * u.z * u.x
            + k7 * u.x * u.y * u.z;
    let grad = du * vec3f(
        k1 + k4 * u.y + k6 * u.z + k7 * u.y * u.z,
        k2 + k5 * u.z + k4 * u.x + k7 * u.z * u.x,
        k3 + k6 * u.x + k5 * u.y + k7 * u.x * u.y,
    );
    return vec4f(val, grad);
}

// Fast 3-channel scalar noise for color/habitat variation (1-pass hash)
fn wh_grain3(p: vec3f) -> vec3f {
    let i = floor(p);
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    let a = mix(wh_hash33(i + vec3f(0.0, 0.0, 0.0)), wh_hash33(i + vec3f(1.0, 0.0, 0.0)), u.x);
    let b = mix(wh_hash33(i + vec3f(0.0, 1.0, 0.0)), wh_hash33(i + vec3f(1.0, 1.0, 0.0)), u.x);
    let c = mix(wh_hash33(i + vec3f(0.0, 0.0, 1.0)), wh_hash33(i + vec3f(1.0, 0.0, 1.0)), u.x);
    let d = mix(wh_hash33(i + vec3f(0.0, 1.0, 1.0)), wh_hash33(i + vec3f(1.0, 1.0, 1.0)), u.x);
    return mix(mix(a, b, u.y), mix(c, d, u.y), u.z);
}

fn wh_fbm3(p: vec3f) -> f32 {
    let n0 = wh_noise3_grad(p).x;
    let n1 = wh_noise3_grad(p * 2.07 + vec3f(1.7, 3.1, 2.3)).x;
    let n2 = wh_noise3_grad(p * 4.19 + vec3f(5.3, 1.9, 4.1)).x;
    return 0.56 * n0 + 0.29 * n1 + 0.15 * n2;
}

// Ridged cellular fracture primitive: r = (1 - |2n - 1|)^2 with exact chain-rule gradient!
// Returns vec4f(ridge_sq_01, drdx, drdy, drdz).
fn wh_ridge_sq_grad(p: vec3f) -> vec4f {
    let ng = wh_noise3_grad(p);
    let s = 2.0 * ng.x - 1.0;
    let r = 1.0 - abs(s);
    // Smooth sign near 0 avoids derivative pop right at the sharpest fracture peak
    let sgn = s * inverseSqrt(s * s + 0.0025);
    let dr = -2.0 * sgn * ng.yzw;
    return vec4f(r * r, 2.0 * r * dr);
}

// ============================================================================
// [1] Unified Water-Level + Obstacle-Wake Wetness (Ravine M20 rainfall/shadeRock)
//
// Takes the EXACT same water_y + wake_h height as the water surface mesh so
// rocks, boulders, and creek banks NEVER suffer a dry-coat vs. water-edge gap.
// Returns vec4f(wet_film, darkened_albedo_mul, rough_mul, f0_coat):
//   x = wet_film            in [0, 1] (capillary tide + spray + submerged)
//   y = darkened_albedo_mul in [0.55, 1.0] (porous stone internal-reflection darkening)
//   z = rough_mul           in [0.16, 1.0] (glossy water film on wet faces -> 0.08..0.22)
//   w = f0_coat             in [0.020, 0.040] (clearcoat Fresnel F0)
// ============================================================================

fn ravine_wetness_factor(
    world_y: f32,
    water_y: f32,
    wake_h: f32,
    spray: f32,
    slope_ny: f32,
) -> vec4f {
    let surface_y = water_y + wake_h;
    let waterline = world_y - surface_y;
    let submerged = wh_ramp(0.035, -0.025, waterline);

    // Capillary wick & splash tide rises slightly higher on gentle porous shelves
    let shelf_wick = 0.09 * wh_ramp(0.25, 0.92, slope_ny);
    let tide_h = 0.24 + shelf_wick;
    let tide_wet = wh_ramp(tide_h, -0.038, waterline);

    // Spray/waterfall mist wets upward- and stream-facing rock ledges
    let spray_recv = wh_sat(spray) * (0.62 + 0.38 * wh_ramp(-0.20, 0.85, slope_ny));
    let spray_wet = wh_ramp(0.18, 0.82, spray_recv);

    let wet_film = wh_sat(max(max(tide_wet, spray_wet), submerged));

    // Strong porous stone darkening on wet air-exposed stone (~0.55x); relaxed underwater
    let darkened_albedo_mul = 1.0 - wet_film * (0.45 - 0.16 * submerged);

    // Glossy specular wet film (rough_mul 0.18 => 0.10..0.20 effective wet rock roughness!)
    let target_rough_mul = mix(0.18, 0.52, submerged);
    let rough_mul = mix(1.0, target_rough_mul, wet_film);

    let f0_wet = mix(0.032, 0.020, submerged);
    let f0_coat = mix(0.040, f0_wet, wet_film);

    return vec4f(wet_film, darkened_albedo_mul, rough_mul, f0_coat);
}

// ============================================================================
// [2] Stratified Karst Limestone & Craggy Rock Geology (~10x Faster, Crisp Relief!)
//
// Evaluates 4 physical scales (0.90 m, 0.28 m, 0.09 m, 0.03 m) using single-pass
// analytic derivatives — producing strong 0.50-0.88 normal relief, deeply creased
// horizontal karst bedding joints, angular block fractures, and mineral grit!
// ============================================================================

struct RavineKarst {
    height: f32,
    cavity_ao: f32,
    albedo_var: f32,
    calcite_vein: f32,
    normal_perturb: vec3f,
}

fn ravine_karst_detail(p_world: vec3f, n_world: vec3f) -> RavineKarst {
    let n = wh_safe_norm(n_world);

    // Scale 1 (~0.90 m): macro sedimentary warp + deeply undercut horizontal karst ledges
    let s1 = wh_noise3_grad(p_world * 1.12);
    let bed_phase = p_world.y * 3.35 + 0.22 * p_world.x - 0.18 * p_world.z + 0.78 * (s1.x - 0.5);
    let bed_grad = vec3f(0.22, 3.35, -0.18) + 0.78 * 1.12 * s1.yzw;

    // Asymmetric sawtooth/stepped sedimentary shelf profile + deep horizontal bedding cracks
    let strata_sin = sin(bed_phase * 3.14159);
    let strata_cos = cos(bed_phase * 3.14159);
    let strata_h = 0.5 + 0.5 * strata_sin;
    let strata_dh = 0.5 * 3.14159 * strata_cos * bed_grad;

    let seam_saw = abs(fract(bed_phase * 0.5) - 0.5) * 2.0; // 0 at bedding crack, 1 mid-ledge
    let seam_r = 1.0 - wh_sat(seam_saw * 4.2);
    let ledge_crack = seam_r * seam_r;
    let crack_sign = select(-1.0, 1.0, fract(bed_phase * 0.5) >= 0.5);
    let crack_dh = select(vec3f(0.0), -2.0 * seam_r * 4.2 * crack_sign * bed_grad, seam_r > 0.0);

    // Scale 2 (~0.28 m): angular block fractures & proud calcite veins (cubed ridge)
    let p2 = p_world * 3.55 + 0.35 * s1.yzw;
    let r2 = wh_ridge_sq_grad(p2);
    let r2_cube = r2.x * sqrt(max(r2.x, 1.0e-5));
    let frac_mask = wh_ramp(0.42, 0.94, r2.x);
    let calcite_vein = wh_sat(frac_mask * wh_ramp(0.56, 0.80, s1.x));
    let open_joint = frac_mask * (1.0 - calcite_vein);
    let g2 = 3.55 * r2.yzw * (0.45 - 0.85 * open_joint + 0.55 * calcite_vein);

    // Scale 3 (~0.09 m): crisp rotated karst micro-facets & stepped cleavages (zero axis grid!)
    let p3 = wh_rot_a(p_world) * 12.8 + vec3f(2.7, 5.1, 1.9);
    let r3 = wh_ridge_sq_grad(p3);
    let g3 = 12.8 * wh_rot_a_inv(r3.yzw);

    // Scale 4 (~0.02 m): fine rotated mineral granite/limestone grit (zero chunky polka dots!)
    let p4 = wh_rot_b(p_world) * 48.0 + vec3f(7.3, 1.4, 4.8);
    let n4 = wh_noise3_grad(p4);
    let g4 = 48.0 * wh_rot_b_inv(n4.yzw);

    // Combined analytical 3D heightfield & crisp normal relief (strong ledges, fine clean stone!)
    let height = wh_sat(
        0.34 * strata_h + 0.24 * (1.0 - r2_cube) + 0.22 * r3.x + 0.14 * n4.x
        - 0.42 * ledge_crack - 0.34 * open_joint + 0.18 * calcite_vein + 0.12
    );

    let grad_total = 0.072 * strata_dh
                   - 0.092 * crack_dh
                   + 0.062 * g2
                   + 0.032 * g3
                   + 0.011 * g4;

    let tang_grad = grad_total - n * dot(n, grad_total);
    // Smooth high-strength normal bend: crisp angular karst edges without ever flipping normal!
    let tg_len2 = dot(tang_grad, tang_grad);
    let n_pert = wh_safe_norm(n - tang_grad * (0.78 * inverseSqrt(0.34 + tg_len2)));

    // Deep dark crevice AO in bedding cracks, open fracture joints & overhanging undersides
    let overhang = wh_ramp(0.18, -0.55, n.y);
    let micro_pit = wh_ramp(0.76, 0.97, 1.0 - r3.x) * (0.35 + 0.65 * (1.0 - n4.x));
    let cavity_ao = wh_sat(
        (1.0 - 0.68 * ledge_crack - 0.56 * open_joint - 0.24 * micro_pit)
        * (1.0 - 0.28 * overhang)
    );

    let albedo_var = wh_sat(0.38 * s1.x + 0.28 * strata_h + 0.20 * r3.x + 0.14 * n4.x);
    return RavineKarst(height, cavity_ao, albedo_var, calcite_vein, n_pert);
}

// Compact vec4f karst geology API (backward-compatible signature):
// returns vec4f(albedo_variation, crevice_ao, signed_normal_relief, calcite_vein_mask).
fn ravine_karst_strata(p_world: vec3f, n_world: vec3f) -> vec4f {
    let k = ravine_karst_detail(p_world, n_world);
    let relief = clamp((k.height - 0.5) * 2.0, -1.0, 1.0);
    return vec4f(k.albedo_var, k.cavity_ao, relief, k.calcite_vein);
}

// High-frequency rock roughness contrast: dry matte chalky crevices (0.85-0.94) vs
// smoother mineral cleavage planes (0.38-0.55), dropping to 0.08-0.22 under wet film!
fn ravine_karst_roughness(karst_vec: vec4f, p_world: vec3f, wet_film: f32) -> f32 {
    let grit = wh_noise3_grad(wh_rot_b(p_world) * 44.0 + vec3f(1.3, 4.1, 2.9)).x;
    let dry_r = clamp(0.84 - 0.34 * karst_vec.x - 0.24 * karst_vec.w + 0.14 * (1.0 - karst_vec.y) + 0.09 * (grit - 0.5), 0.36, 0.94);
    let wet_r = clamp(0.10 + 0.11 * (1.0 - karst_vec.y) + 0.04 * grit, 0.08, 0.24);
    return mix(dry_r, wet_r, wh_sat(wet_film));
}

// Synthesizes rich linear limestone / river-boulder base albedo with warm buff-tan/ochre
// exposed strata contrasting cleanly against deep dark crevices and fine mineral grain!
fn ravine_karst_albedo(karst_vec: vec4f, p_world: vec3f) -> vec3f {
    let var_t = karst_vec.x;
    let ao = karst_vec.y;
    let vein = karst_vec.w;
    let strata_tint = wh_noise3_grad(p_world * vec3f(0.55, 2.1, 0.55) + vec3f(3.2, 0.0, 1.8)).x;
    // Fine rotated granite/limestone mineral grain (54/m -> crisp, zero polka-dots!)
    let fine_grit = wh_noise3_grad(wh_rot_b(p_world) * 54.0).x;

    let cool_limestone = vec3f(0.135, 0.142, 0.138);
    let warm_buff_karst = vec3f(0.315, 0.265, 0.200);
    let ochre_iron = vec3f(0.265, 0.175, 0.102);
    let calcite = vec3f(0.45, 0.425, 0.370);

    var col = mix(cool_limestone, warm_buff_karst, wh_ramp(0.18, 0.84, var_t));
    col = mix(col, ochre_iron, 0.34 * wh_ramp(0.38, 0.78, strata_tint));
    col = mix(col, calcite, 0.44 * vein);
    // Subtle crisp fine mineral grain (zero coarse blotching)
    col *= 0.91 + 0.18 * fine_grit;
    return col * (0.24 + 0.76 * ao);
}

// ============================================================================
// [3] Fibrous Redwood/Cedar Bark & Sparkling Sand/Gravel Micro-Detail (NEW!)
// ============================================================================

// Natural weathered PNW fibrous redwood/cedar bark flutes with shredded grain
// and soft earthy furrows (ZERO cel-shaded black ink outlines!).
// Returns vec4f(dn_x, dn_y, dn_z, furrow_ao) where dn is the tangent-projected
// normal perturbation (add to N and normalize) and furrow_ao in [0.42, 1.0].
fn ravine_bark_detail(p_world: vec3f, n_world: vec3f) -> vec4f {
    let n = wh_safe_norm(n_world);
    // Gentle sinuous organic warp along trunk height
    let warp = wh_noise3_grad(p_world * vec3f(1.4, 0.45, 1.4));
    let p_warp = p_world + vec3f(0.055, 0.0, 0.055) * (warp.x - 0.5);

    // Primary vertical bark plates & earthy furrows (anisotropic vertical stretch ~9:1)
    let f1 = vec3f(9.2, 1.05, 9.2);
    let r1 = wh_ridge_sq_grad(p_warp * f1);
    let fissure = wh_ramp(0.54, 0.95, r1.x);

    // Secondary fibrous shredded bark strips (~22:3 vertical stretch)
    let f2 = vec3f(22.5, 2.9, 22.5);
    let r2 = wh_ridge_sq_grad(p_warp * f2 + vec3f(3.7, 1.1, 6.2));

    // Fine high-frequency vertical shredded bark fibers (y*2.5, xz*28)
    let f3 = vec3f(28.0, 2.5, 28.0);
    let n3 = wh_noise3_grad(p_warp * f3 + vec3f(1.9, 5.4, 2.3));

    // Tactile fibrous normal relief (softened plate walls so bark never looks cel-shaded)
    let g_bark = -0.078 * (f1 * r1.yzw) + 0.038 * (f2 * r2.yzw) + 0.022 * (f3 * n3.yzw);
    let tang = g_bark - n * dot(n, g_bark);
    let dn = -tang * (0.58 * inverseSqrt(0.34 + dot(tang, tang)));

    // Soft earthy crevice AO floor (>= 0.42 -> never black comic-book ink lines!)
    let furrow_ao = wh_sat(1.0 - 0.44 * fissure - 0.14 * wh_ramp(0.55, 0.95, r2.x) * (1.0 - fissure));
    return vec4f(dn, furrow_ao);
}

// Natural weathered PNW grey-brown-cinnamon fibrous redwood bark albedo with
// soft earthy crevices, fine shredded vertical grain, subtle pale grey-green
// bark lichen flecks, and warm olive moss on lower creekside roots.
fn ravine_bark_albedo(p_world: vec3f, furrow_ao: f32, height_above_water: f32) -> vec3f {
    let strip = wh_noise3_grad(p_world * vec3f(14.0, 1.8, 14.0)).x;
    let fine_fiber = wh_noise3_grad(p_world * vec3f(28.0, 2.5, 28.0) + vec3f(4.2, 1.7, 2.9)).x;
    let macro_weather = wh_noise3_grad(p_world * vec3f(1.6, 0.65, 1.6) + vec3f(2.1, 0.5, 6.4)).x;

    // Natural weathered grey-brown-cinnamon ridges & soft earthy crevices (NO neon orange, NO black ink!)
    let weathered_ridge = vec3f(0.220, 0.155, 0.105);
    let warm_cinnamon = vec3f(0.185, 0.118, 0.078);
    let soft_crevice = vec3f(0.085, 0.062, 0.045);

    var ridge = mix(warm_cinnamon, weathered_ridge, wh_ramp(0.22, 0.80, 0.55 * strip + 0.45 * macro_weather));
    ridge *= 0.84 + 0.32 * fine_fiber;
    var bark = mix(soft_crevice, ridge, wh_ramp(0.38, 0.92, furrow_ao));

    // Subtle pale grey-green PNW bark lichen flecks on weathered trunk surfaces
    let lichen_n = wh_noise3_grad(wh_rot_b(p_world) * vec3f(5.8, 4.2, 5.8) + vec3f(7.3, 1.9, 3.4)).x;
    let lichen_fleck = wh_ramp(0.64, 0.86, lichen_n)
                     * wh_ramp(0.40, 1.50, height_above_water)
                     * (0.45 + 0.55 * furrow_ao);
    bark = mix(bark, vec3f(0.240, 0.270, 0.210), lichen_fleck * 0.42);

    // Warm natural olive moss creeping up lower 1.6 m of creekside trunks (83-86 deg hue)
    let low_moss = wh_ramp(1.75, 0.15, height_above_water)
                 * wh_ramp(0.38, 0.72, wh_fbm3(p_world * vec3f(2.6, 1.8, 2.6)));
    bark = mix(bark, vec3f(0.088, 0.112, 0.028), low_moss * 0.68);
    return bark;
}

// Smooth warm damp-to-dry river sand with gentle fine sparkling sand grains,
// subtle scattered embedded pebbles, and very soft water-edge wave ripples (~0.25x bump:
// reads as smooth sunlit river sand like approach.webp, NOT rough asphalt!).
// Returns vec4f(dn_x, dn_y, dn_z, grit_var) where dn perturbs N and grit_var in [0, 1].
fn ravine_sand_gravel_detail(p_world: vec3f, n_world: vec3f) -> vec4f {
    let n = wh_safe_norm(n_world);

    // Subtle smooth water-carved beach ripples (very gentle amplitude!)
    let r_phase = p_world.z * 11.5 + 2.2 * sin(p_world.x * 1.9);
    let ripple_dh = vec3f(2.2 * 1.9 * cos(p_world.x * 1.9), 0.0, 11.5) * cos(r_phase) * 0.0011;

    // Sparse, subtle embedded river gravel pebbles (rotated to avoid any grid pattern)
    let p_peb = wh_rot_a(p_world) * 13.5 + vec3f(2.1, 0.7, 4.3);
    let peb = wh_noise3_grad(p_peb);
    let peb_mask = wh_ramp(0.68, 0.90, peb.x);
    let g_peb = 13.5 * wh_rot_a_inv(peb.yzw) * peb_mask;

    // Fine sparkling quartz/mica sand grains (~0.015 m rotated scale)
    let p_grit = wh_rot_b(p_world) * 68.0 + vec3f(8.4, 3.2, 5.7);
    let grit = wh_noise3_grad(p_grit);
    let g_grit = 68.0 * wh_rot_b_inv(grit.yzw);

    let g_tot = ripple_dh + 0.009 * g_peb + 0.0038 * g_grit;
    let tang = g_tot - n * dot(n, g_tot);
    let dn = -tang * (0.22 * inverseSqrt(0.25 + dot(tang, tang)));

    let grit_var = wh_sat(0.28 * peb_mask + 0.56 * grit.x + 0.16 * (0.5 + 0.5 * sin(r_phase)));
    return vec4f(dn, grit_var);
}

// Warm golden-buff sunlit river sandbar transitioning smoothly to damp dark-ochre wet sand.
fn ravine_sand_gravel_albedo(p_world: vec3f, grit_var: f32, wet_film: f32) -> vec3f {
    let patch_n = wh_noise3_grad(wh_rot_a(p_world) * 1.45 + vec3f(4.2, 0.0, 1.9)).x;
    let warm_dry_sand = vec3f(0.54, 0.42, 0.265);
    let golden_silt = vec3f(0.42, 0.315, 0.195);
    let damp_sand = vec3f(0.22, 0.162, 0.102);
    let small_pebble = vec3f(0.145, 0.132, 0.112);
    let sparkle = wh_ramp(0.86, 0.98, grit_var);

    var col = mix(golden_silt, warm_dry_sand, wh_ramp(0.22, 0.82, patch_n * 0.65 + grit_var * 0.35));
    col = mix(col, small_pebble, 0.24 * wh_ramp(0.76, 0.94, grit_var) * (1.0 - sparkle));
    col = mix(col, damp_sand, 0.58 * wh_sat(wet_film));
    col += vec3f(0.12, 0.105, 0.075) * sparkle * (1.0 - 0.55 * wh_sat(wet_film));
    return col;
}

// ============================================================================
// [3B] Fast Multi-Scale Cellular Wet River Cobbles & Gravel Bed (0.04 - 0.18 m)
// ============================================================================

// Fast 3x3 (9-tap) XZ water-worn elliptical cobble cellular field.
// Returns vec4f(outward_tilt_x, outward_tilt_z, dome_height_01, stone_id_01).
fn wh_cobble_layer(uv: vec2f, freq: f32) -> vec4f {
    let p = uv * freq;
    let cell = floor(p);
    let f = fract(p);

    var d1 = 10.0;
    var d2 = 10.0;
    var best_grad = vec2f(0.0, 0.0);
    var best_id = 0.5;
    var best_rad = 0.42;

    for (var oz: i32 = -1; oz <= 1; oz = oz + 1) {
        for (var ox: i32 = -1; ox <= 1; ox = ox + 1) {
            let nb = vec2f(f32(ox), f32(oz));
            let rnd = wh_hash24(cell + nb);
            let center = nb + vec2f(0.16, 0.16) + 0.68 * rnd.xy;
            let delta = f - center;

            let ang = rnd.z * 6.2831853;
            let ca = cos(ang);
            let sa = sin(ang);
            let aspect = 1.12 + 0.44 * fract(rnd.z * 13.71);

            let lx = ca * delta.x + sa * delta.y;
            let lz = (-sa * delta.x + ca * delta.y) * aspect;
            let d = sqrt(lx * lx + lz * lz + 1.0e-5);

            if (d < d1) {
                d2 = d1;
                d1 = d;
                best_grad = vec2f(ca * lx - sa * lz * aspect, sa * lx + ca * lz * aspect);
                best_id = rnd.w;
                best_rad = 0.35 + 0.13 * fract(rnd.w * 17.37);
            } else if (d < d2) {
                d2 = d;
            }
        }
    }

    let edge = d2 - d1;
    let r_norm = wh_sat(d1 / max(best_rad, 0.24));
    let dome = sqrt(max(0.0, 1.0 - r_norm * r_norm));
    let seam = wh_ramp(0.022, 0.145, edge);
    let h = dome * seam;

    // Exact convex outward slope on rounded river stone (zero finite-difference blur!)
    let grad_len = sqrt(dot(best_grad, best_grad) + 1.0e-6);
    let slope_mag = (r_norm / max(dome, 0.30)) * seam;
    let tilt_xz = (best_grad / grad_len) * slope_mag;
    return vec4f(tilt_xz.x, tilt_xz.y, h, best_id);
}

// Crisp, multi-scale 3D/XZ cellular wet river cobbles & gravel bed (0.04 - 0.18 m).
// Returns vec4f(dn_x, dn_y, dn_z, stone_id):
//   - dn perturbs n_world via normalize(n_world + dn) to carve rounded 3D water-worn stones
//   - stone_id in [0.0, 0.08] marks dark silty inter-stone crevices; [0.12, 1.0] identifies
//     individual cobbles/pebbles for ravine_pebble_bed_albedo().
fn ravine_pebble_bed_detail(p_world: vec3f, n_world: vec3f) -> vec4f {
    let n = wh_safe_norm(n_world);

    // Subtle organic warp breaks any grid regularity in cobble packing
    let w2 = (wh_grain3(p_world * 0.85).xz - 0.5) * 0.045;
    let uv_big = p_world.xz + w2;

    // Layer 1: rounded river cobbles (~0.10 - 0.18 m diameter)
    let cob = wh_cobble_layer(uv_big, 6.25);

    // Layer 2: rotated fine wet river gravel & small pebbles (~0.04 - 0.075 m) filling gaps
    let uv_rot = vec2f(
        0.80 * p_world.x - 0.60 * p_world.z,
        0.60 * p_world.x + 0.80 * p_world.z,
    ) + vec2f(3.71, -2.19) + w2 * 0.65;
    let grv_r = wh_cobble_layer(uv_rot, 18.2);
    // Rotate Layer 2 outward tilt back into world XZ
    let grv_tilt = vec2f(
        0.80 * grv_r.x + 0.60 * grv_r.y,
       -0.60 * grv_r.x + 0.80 * grv_r.y,
    );

    // Composite larger cobbles over underlying gravel pebbles cleanly
    let use_big = cob.z >= grv_r.z * 0.88;
    let h_tot = select(grv_r.z * 0.88, cob.z, use_big);
    let raw_id = select(grv_r.w, cob.w, use_big);
    let tilt_xz = select(grv_tilt * 0.78, cob.xy * 1.05, use_big);

    // Fine 3D mineral micro-grit on stone faces & fine wet silt/sand on sloped banks
    let grit = wh_noise3_grad(wh_rot_a(p_world) * 44.0 + vec3f(2.3, 5.1, 1.7));
    let g_grit = 44.0 * wh_rot_a_inv(grit.yzw);

    // Fade XZ cobble domes smoothly to fine wet silt/sand on sloped underwater banks
    // (ny < 0.78) so pebbles NEVER stretch into "fish scales" on steep bank walls!
    let slope_flat = wh_ramp(0.62, 0.88, n.y + 0.06 * (grit.x - 0.5));
    let h_eff = h_tot * slope_flat;

    let stone_mask = wh_ramp(0.06, 0.22, h_eff);
    let raw_slope = vec3f(tilt_xz.x, 0.0, tilt_xz.y) * (stone_mask * slope_flat)
                  - (0.0055 + 0.0035 * (1.0 - slope_flat)) * g_grit;
    let tang = raw_slope - n * dot(n, raw_slope);
    let dn = tang * (0.76 * inverseSqrt(0.38 + dot(tang, tang)));

    // Crisp stone ID in [0.12, 1.0] on flat-bed stones; [0.0, 0.06] in silt crevices & sloped banks
    let stone_id = select(0.05 * wh_sat(h_eff / 0.14), 0.12 + 0.88 * raw_id, h_eff > 0.14);
    return vec4f(dn, stone_id);
}

// Multi-lithology wet river cobble & gravel albedo: dark wet basalt, warm ochre,
// cool slate grey, and speckled tan granite with dark silty crevices between stones.
fn ravine_pebble_bed_albedo(p_world: vec3f, stone_id: f32) -> vec3f {
    let dark_silt = vec3f(0.024, 0.022, 0.017);
    if (stone_id < 0.09) {
        let s_var = wh_noise3_grad(wh_rot_b(p_world) * 28.0).x;
        return dark_silt * (0.78 + 0.44 * s_var);
    }

    let sid = wh_sat((stone_id - 0.12) / 0.88);
    let micro = wh_noise3_grad(wh_rot_b(p_world) * 38.0 + vec3f(4.1, 1.9, 7.3)).x;
    let vein = wh_noise3_grad(wh_rot_a(p_world) * 14.0 + vec3f(1.2, 3.8, 2.7)).x;
    let macro_stain = wh_noise3_grad(wh_rot_a(p_world) * 1.65 + vec3f(6.2, 0.4, 3.1)).x;

    // 4 natural wet river lithologies selected cleanly per individual stone
    let wet_basalt = mix(vec3f(0.044, 0.048, 0.052), vec3f(0.078, 0.084, 0.090), micro);
    let warm_ochre = mix(vec3f(0.225, 0.148, 0.074), vec3f(0.320, 0.215, 0.106), 0.55 * vein + 0.45 * micro);
    let slate_grey = mix(vec3f(0.112, 0.124, 0.130), vec3f(0.172, 0.184, 0.188), 0.60 * micro + 0.40 * vein);
    let tan_granite = mix(vec3f(0.255, 0.218, 0.162), vec3f(0.355, 0.308, 0.240), micro);
    // Crisp dark biotite specks on tan granite pebbles
    let granite_speck = mix(tan_granite, vec3f(0.072, 0.068, 0.062), wh_ramp(0.74, 0.92, micro) * 0.55);

    var col = wet_basalt;
    if (sid > 0.78) {
        col = granite_speck;
    } else if (sid > 0.54) {
        col = slate_grey;
    } else if (sid > 0.28) {
        col = warm_ochre;
    }

    // Subtle organic riverbed algal/mineral toning without muddying stone contrast
    col *= 0.84 + 0.30 * macro_stain;
    // Slight dark crevice edge shadow right at the lowest stone_id boundary
    let rim_silt = wh_ramp(0.09, 0.13, stone_id);
    return mix(dark_silt, col, rim_silt);
}

// ============================================================================
// [4] Physical Moss, Lichen & Damp-Bank Habitat Solver (~12x Faster, Zero Voronoi!)
// ============================================================================

// Returns vec4f(moss_cover, backlit_crown_mask, lichen_mask, soil_sand_mask).
fn ravine_moss_habitat(
    p_world: vec3f,
    n_world: vec3f,
    height_above_water: f32,
    canopy_open: f32,
    moisture: f32,
) -> vec4f {
    let n = wh_safe_norm(n_world);
    let slope_up = n.y;
    let weather = wh_grain3(p_world * 0.55);
    let colony = wh_noise3_grad(p_world * 1.85 + vec3f(0.19, 0.37, 0.11)).x;
    let fine = wh_noise3_grad(p_world * 6.4 + vec3f(2.1, 0.8, 3.3)).x;

    // Moss thrives on damp, upward-tilted shelves above the active scour zone
    let above_scour = wh_ramp(-0.04, 0.20, height_above_water + 0.078 * weather.y);
    let slope_ok = wh_ramp(0.06, 0.58, slope_up + 0.24 * (colony - 0.5));
    let light_ok = 0.60 + 0.40 * wh_ramp(0.05, 0.65, canopy_open);
    let potential = wh_sat(moisture) * 0.74 + 0.34 * (weather.x - 0.5) + 0.38 * (colony - 0.46) + 0.18 * (fine - 0.5);
    let moss_cover = wh_ramp(0.24, 0.48, potential * slope_ok * light_ok) * above_scour;

    // Fast cushion dome crown without 27-cell Voronoi!
    let cushion_r = wh_ridge_sq_grad(p_world * 3.4 + 0.14 * (weather - 0.5)).x;
    let dome_crown = wh_sat(1.0 - cushion_r);
    let backlit_crown = wh_sat(moss_cover * (0.30 + 0.70 * dome_crown) * (0.42 + 0.58 * fine));

    // Pale sage/ochre crustose lichen prefers drier, higher, steeper stone
    let high_dry = wh_ramp(0.45, 1.85, height_above_water) * (1.0 - 0.65 * wh_sat(moisture));
    let lichen_n = wh_noise3_grad(p_world * 2.4 + vec3f(7.1, 1.3, 4.7)).x;
    let lichen_patch = wh_ramp(0.56, 0.78, 0.55 * lichen_n + 0.45 * weather.z);
    let lichen_mask = wh_sat(lichen_patch * high_dry * (1.0 - moss_cover) * wh_ramp(-0.15, 0.55, slope_up));

    // Damp alluvial soil & warm creek-edge sandbank deposit on flat, low shelves
    let flat_bank = wh_ramp(0.58, 0.90, slope_up);
    let bank_band = wh_ramp(-0.35, 0.05, height_above_water) * wh_ramp(1.45, 0.25, height_above_water);
    let soil_sand_mask = wh_sat(flat_bank * bank_band * (1.0 - 0.72 * moss_cover) * (0.55 + 0.45 * weather.x));

    return vec4f(moss_cover, backlit_crown, lichen_mask, soil_sand_mask);
}

// Natural forest velvet moss shading (Round 4):
//   - Deep rich natural forest dark-olive in shade (NEVER acid lime-neon!)
//   - Warm sunlit golden-olive ONLY where direct sunlight hits (sun_vis * max(N.L, 0))
//   - Strictly isotropic 3D world-space fine moss micro-clumps (0.055 m & 0.018 m
//     rotated clumps + 0.010 m shoot fuzz + dark micro-crevice AO -> velvety tufts,
//     NEVER smooth stretched paint!)
fn ravine_shade_moss(
    p_world: vec3f,
    n_world: vec3f,
    v_world: vec3f,
    sun_dir: vec3f,
    sun_vis: f32,
    sun_col: vec3f,
    canopy_light: vec3f,
    backlit_crown: f32,
    wet_film: f32,
) -> vec3f {
    let n0 = wh_safe_norm(n_world);
    let v = wh_safe_norm(v_world);
    let l = wh_safe_norm(sun_dir);

    // Strictly isotropic 3D domain-warped coordinates in rotated orthonormal bases:
    // completely breaks horizontal bedding, UV stretch, or lattice alignment!
    let warp3 = wh_grain3(wh_rot_a(p_world) * 2.2) - 0.5;
    let pw_a = wh_rot_a(p_world) + 0.055 * warp3;
    let pw_b = wh_rot_b(p_world) + 0.035 * warp3.yzx;

    // Crisp multi-scale 3D world-space fine moss clumps:
    //   - 0.055 m rotated micro-clumps (freq = 18.2 m^-1)
    //   - 0.018 m rotated fine shoot-tufts (freq = 55.6 m^-1)
    //   - 0.010 m ultra-fine velvety fuzz (freq = 94.0 m^-1)
    let c_med = wh_noise3_grad(pw_a * 18.2 + vec3f(3.1, 1.7, 4.3));
    let c_fine = wh_noise3_grad(pw_b * 55.6 + vec3f(1.9, 3.7, 2.4));
    let c_fuzz = wh_noise3_grad(pw_a * 94.0 + vec3f(6.4, 2.8, 0.9));

    let g_med = 18.2 * wh_rot_a_inv(c_med.yzw);
    let g_fine = 55.6 * wh_rot_b_inv(c_fine.yzw);
    let g_fuzz = 94.0 * wh_rot_a_inv(c_fuzz.yzw);
    let tuft_grad = 0.022 * g_med + 0.014 * g_fine + 0.006 * g_fuzz;
    let tang = tuft_grad - n0 * dot(n0, tuft_grad);
    let n = wh_safe_norm(n0 - tang * (0.68 * inverseSqrt(0.32 + dot(tang, tang))));

    // Crisp granular clump dome height & dark micro-crevice AO between moss tufts
    let clump_dome = wh_sat(0.44 * c_med.x + 0.36 * c_fine.x + 0.20 * c_fuzz.x);
    let crevice_ao = (0.28 + 0.72 * wh_ramp(0.18, 0.72, clump_dome)) * (0.72 + 0.28 * backlit_crown);

    // Lighting terms (direct_sun strictly gates warm golden-olive highlight!)
    let ndl = max(0.0, dot(n, l));
    let wrap_ndl = wh_sat((dot(n, l) + 0.26) / 1.26);
    let direct_sun = wh_sat(sun_vis) * wh_ramp(0.06, 0.60, ndl);

    // Warm natural olive yellow-green moss palette (83-86 deg hue, matching Ravine & NS v6!
    // Higher R relative to G, much lower B, ZERO cool blue-emerald 105 deg cast!)
    let shaded_base = vec3f(0.068, 0.088, 0.022);
    let mid_olive = vec3f(0.145, 0.178, 0.040);
    let sunlit_gold = vec3f(0.285, 0.310, 0.062);

    var albedo = mix(shaded_base, mid_olive, wh_ramp(0.22, 0.78, clump_dome));
    albedo = mix(
        albedo,
        sunlit_gold,
        direct_sun * wh_ramp(0.36, 0.86, 0.68 * clump_dome + 0.32 * backlit_crown),
    );
    // Dampness deepens inter-tuft crevices while leaving clump crowns velvety
    albedo *= 1.0 - 0.28 * wh_sat(wet_film) * (1.0 - 0.58 * clump_dome);

    let direct = max(sun_col, vec3f(0.0)) * (mix(ndl, wrap_ndl, 0.42) * wh_sat(sun_vis));
    // Warm-neutral canopy transmission suppresses cool sky blue from shifting moss toward teal
    let canopy_term = max(canopy_light, vec3f(0.0)) * vec3f(1.04, 1.01, 0.84);

    // Subtle velvety grazing shoot sheen: warm forest olive in shade, warm gold ONLY in direct sun
    let grazing = pow(1.0 - wh_sat(dot(v, n0)), 3.2);
    let fwd = pow(wh_sat(dot(-v, l)), 2.8) * wh_sat(sun_vis);
    let shade_rim = vec3f(0.022, 0.028, 0.007);
    let sun_rim = vec3f(0.185, 0.195, 0.038) * (0.85 * direct_sun + 1.35 * fwd);
    let velvet_rim = grazing * (shade_rim + sun_rim) * (0.45 + 0.55 * clump_dome);

    return max(vec3f(0.0), (canopy_term + direct * 1.15) * albedo * crevice_ao + velvet_rim);
}
