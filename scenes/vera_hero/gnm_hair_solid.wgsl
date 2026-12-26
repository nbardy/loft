//@import "../../stdlib/core/frame_uniform.wgsl" as sys
//@import "../../stdlib/groom/curve.wgsl" as fiber
//@import "../../stdlib/materials/hair_marschner.wgsl" as hair
//@import "./gnm_shared_scene.wgsl" as scene

// Solid Depth-Tested Chiang 2016 / PBRT-v4 Hair BSDF Shader (48,000-strand GNM Groom)
// Two-stage depth-tested hair render:
//   1. Dedicated HairLight (1536x1536) chromatic Beer-Lambert volumetric shadow map
//      (separate from face Light; group 5 eyelashes excluded from HairLight).
//   2. Solid opaque depth-tested core pass (fs_hair_solid -> HairSolid + hardware HairZ)
//      with unbiased 0.5 coverage cut and physical radius scaling.
//   3. Front-only AA edge & wispy tip fringe pass (fs_hair_fringe -> HairFringe)
//      strictly depth-gated against both Z (face) and HairZ (solid hair core).
//
// Shared camera, lighting rigs, and shadow projections live in gnm_shared_scene.wgsl.
// Per-strand layout: 16 control points, 15 segments x 6 verts = 90 vertices per strand
// (48,000 x 90 = 4,320,000 vertices total).
// Combed / Fibers layout (48 vec4f per strand = 16 CPs x 3 vec4f):
//   [h * 48u + u * 3u + 0u] = vec4f(p.xyz, width_cm)
//   [h * 48u + u * 3u + 1u] = vec4f(L_key.rgb, group_id)
//   [h * 48u + u * 3u + 2u] = vec4f(L_env.rgb, height_above_scalp_cm)

@group(1) @binding(0) var<storage, read> Body: array<vec4f>;
@group(1) @binding(1) var<storage, read> Rest: array<vec4f>;
@group(1) @binding(2) var<storage, read> OpaqueDraw: array<vec4f>;
@group(1) @binding(3) var<storage, read> Groom: array<vec4f>;      // 48000 x 16 = 768000 vec4f
@group(1) @binding(4) var<storage, read> Lens: array<vec4f>;       // 3 vec4f
@group(1) @binding(5) var<storage, read> Style: array<vec4f>;      // 12 vec4f (Style[2].w = rig_id)
@group(1) @binding(6) var<storage, read> Fibers: array<vec4f>;     // 48000 x 16 x 3 = 2304000 vec4f

@group(2) @binding(0) var<storage, read_write> Combed: array<vec4f>; // 2304000 vec4f

@group(3) @binding(0) var Z: texture_depth_2d;          // Face opaque depth
@group(3) @binding(1) var HairZ: texture_depth_2d;      // Solid hair core depth (fs_hair_fringe only)
@group(3) @binding(2) var Light: texture_depth_2d;      // Face key shadow map (1536x1536)
@group(3) @binding(3) var HairLight: texture_depth_2d;  // Dedicated hair key shadow map (1536x1536)
@group(3) @binding(4) var RimLight: texture_depth_2d;   // Face-only rim shadow map (1536x1536)

const NUM_STRANDS: u32 = 48000u;
const NUM_CPS: u32 = 16u;
const GROOM_STRIDE: u32 = 16u;
const FIBER_STRIDE: u32 = 48u;
const VERTS_PER_STRAND: u32 = 90u; // 15 segments x 6 verts
const HAIR_DEG2RAD: f32 = 0.01745329252;
const SHADOW_MAP_WORLD_CM: f32 = 52.0; // 2 * 26.0 cm orthographic frustum

fn noise_u(i: u32) -> f32 {
    let k = i * 747796405u + 2891336453u;
    let j = ((k >> ((k >> 28u) + 4u)) ^ k) * 277803737u;
    return f32((j >> 22u) ^ j) / 4294967296.0;
}

fn palette_base_color(pal: i32) -> vec3f {
    if pal == 1 {
        // Palette 1: Espresso
        return vec3f(0.014, 0.0095, 0.0075);
    } else if pal >= 2 {
        // Palette 2: Orc Obsidian
        return vec3f(0.012, 0.0118, 0.0115);
    }
    // Palette 0: Chestnut
    return vec3f(0.060, 0.030, 0.018);
}

// -----------------------------------------------------------------------------
// Hoisted 12-Node Midpoint Azimuthal Chiang 2016 / PBRT-v4 Hair BSDF
// Evaluates key, fill, and rim simultaneously while hoisting longitudinal M_p,
// fiber optics (gamma_o, gamma_t, T, Fresnel, residual), and logistic norm.
// -----------------------------------------------------------------------------
struct Hair3LightS {
    k: vec3f,
    f: vec3f,
    r: vec3f,
}

fn np_fast(phi: f32, order_term: f32, gamma_o: f32, s: f32, inv_s_norm: f32) -> f32 {
    let delta = phi - (order_term - 2.0 * gamma_o);
    let wrapped = delta - hair::HAIR_TAU * floor((delta + hair::HAIR_PI) / hair::HAIR_TAU);
    let e = exp(-abs(wrapped) / s);
    let inv_1pe = 1.0 / (1.0 + e);
    return e * inv_1pe * inv_1pe * inv_s_norm;
}

fn eval_hair_12pt_3lights(
    p_base: hair::HairParams,
    wo: vec3f,
    wi_k: vec3f,
    wi_f: vec3f,
    wi_r: vec3f,
) -> Hair3LightS {
    let eta = max(p_base.eta, 1.0001);
    let bm = clamp(p_base.beta_m, 0.01, 1.0);
    let bn = clamp(p_base.beta_n, 0.01, 1.0);
    let sigma_a = max(p_base.sigma_a, vec3f(0.0));

    let width = 0.726 * bm + 0.812 * bm * bm + 3.7 * pow(bm, 20.0);
    let variance = width * width;
    let s = 0.626657069 * (0.265 * bn + 1.194 * bn * bn + 5.372 * pow(bn, 22.0));
    let norm = hair::hair_logistic_cdf(hair::HAIR_PI, s) - hair::hair_logistic_cdf(-hair::HAIR_PI, s);
    let inv_s_norm = 1.0 / max(s * norm, 1e-20);

    let so = clamp(wo.x, -1.0, 1.0);
    let co = sqrt(max(0.0, 1.0 - so * so));
    let theta_o = asin(so);
    let yo = select(wo.y, 1.0, co == 0.0);
    let phi_o = atan2(wo.z, yo);

    let st = so / eta;
    let inv_denom_t = inverseSqrt(max(1.0 - st * st, 1e-12));
    let inv_eta_so = inverseSqrt(max(eta * eta - so * so, 1e-12));

    let shifts = vec3f(-2.0, 1.0, 4.0) * p_base.alpha_rad;
    let sa0 = sin(theta_o + shifts.x);
    let ca0 = abs(cos(theta_o + shifts.x));
    let sa1 = sin(theta_o + shifts.y);
    let ca1 = abs(cos(theta_o + shifts.y));
    let sa2 = sin(theta_o + shifts.z);
    let ca2 = abs(cos(theta_o + shifts.z));
    let var1 = variance * 0.25;
    let var2 = variance * 4.0;

    // Key light longitudinal terms & azimuth (hoisted out of h loop)
    let si_k = clamp(wi_k.x, -1.0, 1.0);
    let ci_k = sqrt(max(0.0, 1.0 - si_k * si_k));
    let phi_k = atan2(wi_k.z, select(wi_k.y, 1.0, ci_k == 0.0)) - phi_o;
    let mp0_k = hair::hair_mp(si_k, ci_k, sa0, ca0, variance);
    let mp1_k = hair::hair_mp(si_k, ci_k, sa1, ca1, var1);
    let mp2_k = hair::hair_mp(si_k, ci_k, sa2, ca2, var2);
    let mptr_k = hair::hair_mp(si_k, ci_k, so, co, var2) / hair::HAIR_TAU;

    // Fill light longitudinal terms & azimuth (hoisted out of h loop)
    let si_f = clamp(wi_f.x, -1.0, 1.0);
    let ci_f = sqrt(max(0.0, 1.0 - si_f * si_f));
    let phi_f = atan2(wi_f.z, select(wi_f.y, 1.0, ci_f == 0.0)) - phi_o;
    let mp0_f = hair::hair_mp(si_f, ci_f, sa0, ca0, variance);
    let mp1_f = hair::hair_mp(si_f, ci_f, sa1, ca1, var1);
    let mp2_f = hair::hair_mp(si_f, ci_f, sa2, ca2, var2);
    let mptr_f = hair::hair_mp(si_f, ci_f, so, co, var2) / hair::HAIR_TAU;

    // Rim light longitudinal terms & azimuth (hoisted out of h loop)
    let si_r = clamp(wi_r.x, -1.0, 1.0);
    let ci_r = sqrt(max(0.0, 1.0 - si_r * si_r));
    let phi_r = atan2(wi_r.z, select(wi_r.y, 1.0, ci_r == 0.0)) - phi_o;
    let mp0_r = hair::hair_mp(si_r, ci_r, sa0, ca0, variance);
    let mp1_r = hair::hair_mp(si_r, ci_r, sa1, ca1, var1);
    let mp2_r = hair::hair_mp(si_r, ci_r, sa2, ca2, var2);
    let mptr_r = hair::hair_mp(si_r, ci_r, so, co, var2) / hair::HAIR_TAU;

    var sum_k = vec3f(0.0);
    var sum_f = vec3f(0.0);
    var sum_r = vec3f(0.0);

    // 12-node midpoint quadrature on h in [-1, 1]
    for (var k = 0; k < 12; k++) {
        let h = -1.0 + (f32(k) + 0.5) / 6.0;
        let gamma_o = asin(h);
        let sg = h * co * inv_eta_so;
        let gamma_t = asin(clamp(sg, -1.0, 1.0));
        let path = 2.0 * sqrt(max(0.0, 1.0 - sg * sg)) * inv_denom_t;
        let trans = exp(-sigma_a * path);
        let fr = hair::hair_fresnel(co * sqrt(max(0.0, 1.0 - h * h)), eta);
        let bounce = fr * trans;
        let escape = 1.0 - fr;

        let att0 = vec3f(fr);
        let att1 = escape * escape * trans;
        let att2 = att1 * bounce;
        let att3 = att2 * bounce;
        let residual = att3 / max(vec3f(escape) + fr * (1.0 - trans), vec3f(1e-20));

        let ot1 = 2.0 * gamma_t + hair::HAIR_PI;
        let ot2 = 4.0 * gamma_t + hair::HAIR_TAU;

        sum_k += att0 * (mp0_k * np_fast(phi_k, 0.0, gamma_o, s, inv_s_norm))
               + att1 * (mp1_k * np_fast(phi_k, ot1, gamma_o, s, inv_s_norm))
               + att2 * (mp2_k * np_fast(phi_k, ot2, gamma_o, s, inv_s_norm))
               + residual * mptr_k;

        sum_f += att0 * (mp0_f * np_fast(phi_f, 0.0, gamma_o, s, inv_s_norm))
               + att1 * (mp1_f * np_fast(phi_f, ot1, gamma_o, s, inv_s_norm))
               + att2 * (mp2_f * np_fast(phi_f, ot2, gamma_o, s, inv_s_norm))
               + residual * mptr_f;

        sum_r += att0 * (mp0_r * np_fast(phi_r, 0.0, gamma_o, s, inv_s_norm))
               + att1 * (mp1_r * np_fast(phi_r, ot1, gamma_o, s, inv_s_norm))
               + att2 * (mp2_r * np_fast(phi_r, ot2, gamma_o, s, inv_s_norm))
               + residual * mptr_r;
    }

    let inv12 = 1.0 / 12.0;
    return Hair3LightS(
        min(sum_k * inv12, vec3f(6.0)),
        min(sum_f * inv12, vec3f(6.0)),
        min(sum_r * inv12, vec3f(6.0)),
    );
}

// -----------------------------------------------------------------------------
// Rim Light Visibility (face-only 1536x1536 RimLight, 2x2 bilinear PCF)
// Prevents rim light from shining through the skull onto front hair.
// -----------------------------------------------------------------------------
fn eval_rim_vis(p: vec3f, rim_dir: vec3f) -> f32 {
    let sc = scene::light_clip_dir(p, rim_dir).xyz;
    let uv = vec2f(0.5 + 0.5 * sc.x, 0.5 - 0.5 * sc.y);
    if any(uv <= vec2f(0.004)) || any(uv >= vec2f(0.996)) {
        return 1.0;
    }
    let dims = vec2i(textureDimensions(RimLight));
    let max_coord = dims - vec2i(1);
    let fcoord = uv * vec2f(dims) - vec2f(0.5);
    let base = vec2i(floor(fcoord));
    let frac = fract(fcoord);
    let d00 = textureLoad(RimLight, clamp(base + vec2i(0, 0), vec2i(0), max_coord), 0);
    let d10 = textureLoad(RimLight, clamp(base + vec2i(1, 0), vec2i(0), max_coord), 0);
    let d01 = textureLoad(RimLight, clamp(base + vec2i(0, 1), vec2i(0), max_coord), 0);
    let d11 = textureLoad(RimLight, clamp(base + vec2i(1, 1), vec2i(0), max_coord), 0);
    let v00 = smoothstep(-0.0045, 0.0010, d00 - sc.z);
    let v10 = smoothstep(-0.0045, 0.0010, d10 - sc.z);
    let v01 = smoothstep(-0.0045, 0.0010, d01 - sc.z);
    let v11 = smoothstep(-0.0045, 0.0010, d11 - sc.z);
    return mix(mix(v00, v10, frac.x), mix(v01, v11, frac.x), frac.y);
}

@compute @workgroup_size(64)
fn comb(@builtin(global_invocation_id) id: vec3u) {
    let h = id.x;
    if h >= NUM_STRANDS {
        return;
    }
    let g_base = h * GROOM_STRIDE;
    let root = Groom[g_base];
    let face = u32(root.x) * 3u;
    let i = u32(OpaqueDraw[face].x);
    let j = u32(OpaqueDraw[face + 1u].x);
    let k = u32(OpaqueDraw[face + 2u].x);

    let a = Body[i].xyz;
    let b = Body[j].xyz;
    let c = Body[k].xyz;
    let start = a + (b - a) * root.y + (c - a) * root.z;

    let ra = Rest[3u * i].xyz;
    let rb = Rest[3u * j].xyz;
    let rc = Rest[3u * k].xyz;

    let surface_frame = fiber::basis(a, b, c);
    let rotate = surface_frame * transpose(fiber::basis(ra, rb, rc));

    let eye = scene::camera_eye(Lens[0], Lens[1]);
    let rig = scene::get_rig_lights(u32(round(Style[2].w)));
    let root_n = surface_frame[2];

    let wrap_k = clamp(0.35 + 0.65 * dot(root_n, rig.key_dir), 0.0, 1.0);
    let wrap_f = clamp(0.40 + 0.60 * dot(root_n, rig.fill_dir), 0.0, 1.0);
    let wrap_r = clamp(0.25 + 0.75 * dot(root_n, rig.rim_dir), 0.0, 1.0);
    let dome = mix(rig.dome_bot, rig.dome_top, 0.5 + 0.5 * root_n.y);

    let group_id = floor(root.w + 0.5);
    let is_lash = group_id > 4.5;
    let is_brow = group_id > 3.5 && group_id < 4.5;

    // Reflectance-based linear volume color palettes (Chiang 2016 / PBRT-v4):
    //   0 = Chestnut     (0.060, 0.030,  0.018)
    //   1 = Espresso     (0.014, 0.0095, 0.0075)
    //   2 = Orc Obsidian (0.012, 0.0118, 0.0115)
    let pal = i32(round(Lens[2].y));
    let is_orc = select(0.0, 1.0, pal >= 2);
    let base_c = palette_base_color(pal);
    let strand_var = mix(0.80, 1.20, noise_u(h));
    let is_orc_grey = (pal >= 2) && (noise_u(h + 19037u) > 0.96) && !is_brow && !is_lash;
    let grey_var = mix(0.88, 1.12, noise_u(h + 4447u));

    let beta_m = mix(0.32, 0.42, is_orc);
    let beta_n = mix(0.38, 0.48, is_orc);
    let alpha_rad = 2.5 * HAIR_DEG2RAD;

    let f_base = h * FIBER_STRIDE;
    var p = start;
    var offset = vec3f(0.0);

    for (var u = 0u; u < NUM_CPS; u++) {
        let g = Groom[g_base + max(1u, u)];
        let t = f32(u) / f32(NUM_CPS - 1u);
        let segment = rotate * (g.xyz - offset);
        let tangent = fiber::safely(segment, scene::UP);
        if u > 0u {
            p = p + segment;
            offset = g.xyz;
        }

        // Physical height above the scalp root in cm (drives hairline-safe root AO)
        let height_cm = length(p - start);

        // Subtle root-to-tip volume color variation (roots richer 0.85 -> tips 1.05)
        var C = base_c * strand_var * mix(0.85, 1.05, t);
        if is_orc_grey {
            C = vec3f(0.30, 0.29, 0.28) * grey_var;
        }
        if is_brow {
            C = C * 0.70;
        } else if is_lash {
            C = min(C, vec3f(0.008));
        }
        C = clamp(C, vec3f(1e-4), vec3f(0.95));

        var params = hair::hair_defaults();
        params.beta_m = beta_m;
        params.beta_n = beta_n;
        params.alpha_rad = alpha_rad;
        params.sigma_a = hair::hair_sigma_from_reflectance(C, params.beta_n);

        let view = scene::unit3(eye - p);
        let right = fiber::safely(cross(view, tangent), surface_frame[0]);
        let local = transpose(mat3x3f(tangent, right, cross(tangent, right)));
        let wo = local * view;

        let s_all = eval_hair_12pt_3lights(
            params,
            wo,
            local * rig.key_dir,
            local * rig.fill_dir,
            local * rig.rim_dir,
        );

        let rim_vis = eval_rim_vis(p, rig.rim_dir);

        // Separate key and environment radiance so key shadows never crush fill/rim/dome.
        let L_key = rig.key_col * (1.822 * s_all.k + 0.58 * C * wrap_k);
        let L_env = rig.fill_col * (0.947 * s_all.f + 0.30 * C * wrap_f)
                  + rig.rim_col * (0.911 * s_all.r) * wrap_r * rim_vis
                  + dome * 0.95 * C;

        let cp_idx = f_base + u * 3u;
        Combed[cp_idx + 0u] = vec4f(p, g.w);
        Combed[cp_idx + 1u] = vec4f(L_key, group_id);
        Combed[cp_idx + 2u] = vec4f(L_env, height_cm);
    }
}

// -----------------------------------------------------------------------------
// Ribbon Geometry Expansion & Depth-Tested Shadow/Camera Passes
// -----------------------------------------------------------------------------
struct StrandOut {
    @builtin(position) pos: vec4f,
    @location(0) l_key: vec3f,
    @location(1) l_env: vec3f,
    @location(2) extent: vec2f,  // (signed_x_px, radius_px)
    @location(3) shadow: vec3f,  // light_clip_dir(center, key_dir).xyz
    @location(4) strand_info: vec3f, // (group_id, height_above_scalp_cm, phys_scale)
}

@vertex fn vs_hair_shadow(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    let h = i / VERTS_PER_STRAND;
    let base = FIBER_STRIDE * h;
    let group_id = Fibers[base + 1u].w;
    // Exclude group 5 eyelashes from HairLight to prevent bruise-like under-eye shadows.
    if Lens[2].x < 0.5 || group_id > 4.5 {
        return vec4f(2.0, 2.0, 2.0, 1.0);
    }
    let rem = i % VERTS_PER_STRAND;
    let k = rem % 6u;
    let u = rem / 6u + select(0u, 1u, k == 2u || k >= 4u);
    let side = select(-1.0, 1.0, k == 1u || k == 2u || k == 4u);

    let g = Fibers[base + 3u * u + 0u];
    let p_next = Fibers[base + 3u * min(u + 1u, NUM_CPS - 1u)].xyz;
    let p_prev = Fibers[base + 3u * (max(u, 1u) - 1u)].xyz;

    let rig = scene::get_rig_lights(u32(round(Style[2].w)));
    let axis = fiber::safely(cross(p_next - p_prev, rig.key_dir), vec3f(1.0, 0.0, 0.0));
    let shadow_px_cm = SHADOW_MAP_WORLD_CM / 1536.0;
    let phys_rad_px = 0.5 * g.w / max(shadow_px_cm, 1e-5);
    let radius_px = max(phys_rad_px, 0.52);
    let x = side * (radius_px + 0.55);
    let q = g.xyz + x * shadow_px_cm * axis;
    return scene::light_clip_dir(mix(g.xyz, q, 0.30), rig.key_dir);
}

@fragment fn fs_hair_shadow() {}

@vertex fn vs_hair_camera(@builtin(vertex_index) i: u32) -> StrandOut {
    if Lens[2].x < 0.5 {
        return StrandOut(vec4f(2.0, 2.0, 2.0, 1.0), vec3f(0.0), vec3f(0.0), vec2f(0.0), vec3f(0.0), vec3f(0.0));
    }
    let h = i / VERTS_PER_STRAND;
    let rem = i % VERTS_PER_STRAND;
    let k = rem % 6u;
    let u = rem / 6u + select(0u, 1u, k == 2u || k >= 4u);
    let side = select(-1.0, 1.0, k == 1u || k == 2u || k == 4u);

    let base = FIBER_STRIDE * h;
    let g = Fibers[base + 3u * u + 0u];
    let lk = Fibers[base + 3u * u + 1u];
    let le = Fibers[base + 3u * u + 2u];
    let p_next = Fibers[base + 3u * min(u + 1u, NUM_CPS - 1u)].xyz;
    let p_prev = Fibers[base + 3u * (max(u, 1u) - 1u)].xyz;

    let rig = scene::get_rig_lights(u32(round(Style[2].w)));
    let eye = scene::camera_eye(Lens[0], Lens[1]);
    let view = scene::unit3(eye - g.xyz);
    let axis = fiber::safely(cross(p_next - p_prev, view), vec3f(1.0, 0.0, 0.0));

    let size_xy = sys::frame.size.xy;
    let c0 = scene::project_pt(g.xyz, Lens[0], Lens[1], size_xy);
    let pixel_cm = 2.0 * max(Lens[0].z, 1.0) * (c0.w / scene::CAM_DIST) / max(f32(size_xy.y), 1.0);

    // Exact physical radius with 0.35 px raster support floor and energy-conserving coverage scale.
    let phys_rad_px = 0.5 * g.w / max(pixel_cm, 1e-5);
    let radius_px = max(phys_rad_px, 0.35);
    let phys_scale = min(1.0, phys_rad_px / max(radius_px, 1e-5));
    let x = side * (radius_px + 0.55);
    let q = g.xyz + x * pixel_cm * axis;

    return StrandOut(
        scene::project_pt(q, Lens[0], Lens[1], size_xy),
        lk.xyz,
        le.xyz,
        vec2f(x, radius_px),
        scene::light_clip_dir(g.xyz, rig.key_dir).xyz,
        vec3f(lk.w, le.w, phys_scale),
    );
}

// -----------------------------------------------------------------------------
// Chromatic RGB Exponential Hair Self-Shadowing (Face Light + HairLight)
// -----------------------------------------------------------------------------
fn eval_hair_shadow_rgb(sc: vec3f) -> vec4f {
    let uv = vec2f(0.5 + 0.5 * sc.x, 0.5 - 0.5 * sc.y);
    if any(uv <= vec2f(0.004)) || any(uv >= vec2f(0.996)) {
        return vec4f(1.0, 1.0, 1.0, 1.0);
    }
    let c_base = palette_base_color(i32(round(Lens[2].y)));
    let absorb_rgb = 92.0 * (vec3f(1.0) - sqrt(c_base));

    let max_coord = vec2i(textureDimensions(HairLight)) - vec2i(1);
    let max_face = vec2i(textureDimensions(Light)) - vec2i(1);
    let base = vec2i(uv * vec2f(textureDimensions(HairLight)));
    var face_sum = 0.0;
    var hair_trans_sum = vec3f(0.0);
    for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
            let at_face = clamp(base + vec2i(dx, dy), vec2i(0), max_face);
            let d_face = textureLoad(Light, at_face, 0);
            face_sum += smoothstep(-0.0032, 0.0005, d_face - sc.z);

            let at_hair = clamp(base + vec2i(dx, dy), vec2i(0), max_coord);
            let d_hair = textureLoad(HairLight, at_hair, 0);
            let dz_hair = max(0.0, sc.z - d_hair - 0.0014);
            hair_trans_sum += exp(-dz_hair * absorb_rgb);
        }
    }
    let inv9 = 1.0 / 9.0;
    return vec4f(face_sum * inv9, hair_trans_sum * inv9);
}

fn shade_hair_fragment(a: StrandOut) -> vec3f {
    let sh = eval_hair_shadow_rgb(a.shadow);
    let face_vis = sh.x;
    let hair_trans_rgb = sh.yzw;

    // Height-above-scalp root AO (prevents black hairline stubs on short hairs)
    let is_brow_lash = a.strand_info.x > 3.5;
    let root_ao = select(
        mix(0.58, 1.0, smoothstep(0.0, 0.85, a.strand_info.y)),
        mix(0.82, 1.0, smoothstep(0.0, 0.25, a.strand_info.y)),
        is_brow_lash,
    );

    return a.l_key * hair_trans_rgb * face_vis + a.l_env * root_ao;
}

// Pass 1: Opaque depth-tested solid hair core (writes HairSolid + hardware HairZ)
@fragment fn fs_hair_solid(a: StrandOut) -> @location(0) vec4f {
    let max_z = vec2i(textureDimensions(Z)) - vec2i(1);
    let at = clamp(vec2i(a.pos.xy), vec2i(0), max_z);
    if a.pos.z >= textureLoad(Z, at, 0) + 0.00012 {
        discard;
    }
    let cover = fiber::coverage(a.extent.x, a.extent.y) * a.strand_info.z;
    // Unbiased 0.5 coverage cut: thin lashes & fine brow tips fall cleanly to fs_hair_fringe.
    if cover < 0.5 {
        discard;
    }
    return vec4f(shade_hair_fragment(a), 1.0);
}

// Pass 2: Front-only AA edge & wispy tip fringe (blend: additive into HairFringe)
@fragment fn fs_hair_fringe(a: StrandOut) -> @location(0) vec4f {
    let max_z = vec2i(textureDimensions(Z)) - vec2i(1);
    let at = clamp(vec2i(a.pos.xy), vec2i(0), max_z);
    if a.pos.z >= textureLoad(Z, at, 0) + 0.00012 {
        discard;
    }
    let max_hz = vec2i(textureDimensions(HairZ)) - vec2i(1);
    let at_hz = clamp(vec2i(a.pos.xy), vec2i(0), max_hz);
    if a.pos.z >= textureLoad(HairZ, at_hz, 0) + 0.00035 {
        discard;
    }
    let cover = fiber::coverage(a.extent.x, a.extent.y) * a.strand_info.z;
    if cover <= 0.002 {
        discard;
    }
    return fiber::layer(shade_hair_fragment(a), clamp(cover * 0.92, 0.0, 0.96));
}

// -----------------------------------------------------------------------------
// Sprint 2E. Adaptive groom, directional opacity and per-CP camera radiance.
// GroomMeta[2*h] is the legacy root (face, barycentric b/c, group).
// GroomMeta[2*h+1].xy is (first CP, segment count), including a CP at the root.
// -----------------------------------------------------------------------------
@group(1) @binding(7) var<storage, read> GroomMeta: array<vec4f>;
@group(1) @binding(8) var<storage, read> GroomCPs: array<vec4f>;
@group(1) @binding(9) var<storage, read> DeformedCPs: array<vec4f>;
@group(1) @binding(10) var<storage, read> SegLinks: array<vec4f>;
@group(1) @binding(11) var<storage, read> StrandShade: array<vec4f>;
@group(2) @binding(1) var<storage, read_write> DeformedOut: array<vec4f>;
@group(2) @binding(2) var<storage, read_write> LinksOut: array<vec4f>;
@group(2) @binding(3) var<storage, read_write> ScreenSegs: array<vec4f>;
@group(2) @binding(4) var<storage, read_write> BinMeta: array<atomic<u32>>;
@group(2) @binding(5) var<storage, read_write> StrandShadeOut: array<vec4f>;
@group(3) @binding(5) var HairOpac: texture_2d<f32>;

const MAX_SCREEN_SEGS: u32 = 472000u;
const SIGMA_PX: f32 = 0.56;
const NUM_SHADE_SAMPLES: u32 = 192000u; // 48,000 strands x 4 samples/strand

fn root_vertices(root: vec4f) -> vec3u {
    let f = 3u * u32(root.x);
    return vec3u(u32(OpaqueDraw[f].x), u32(OpaqueDraw[f+1u].x), u32(OpaqueDraw[f+2u].x));
}

@compute @workgroup_size(64)
fn comb_deform(@builtin(global_invocation_id) gid: vec3u) {
    let h = gid.x;
    if h >= NUM_STRANDS { return; }
    let root = GroomMeta[2u*h];
    let span = vec2u(GroomMeta[2u*h + 1u].xy);
    let first = span.x;
    let n = span.y;
    let tri = root_vertices(root);
    let a = Body[tri.x].xyz;
    let b = Body[tri.y].xyz;
    let c = Body[tri.z].xyz;
    let origin = a + (b-a)*root.y + (c-a)*root.z;
    let rest_frame = fiber::basis(Rest[3u*tri.x].xyz, Rest[3u*tri.y].xyz, Rest[3u*tri.z].xyz);
    let rotate = fiber::basis(a,b,c) * transpose(rest_frame);

    // Emit full deformed CPs, and compact max-3 ShadowLinks (half shadow/opacity verts!).
    // Exclude group 5 eyelashes from shadow links completely.
    let shadow_base = h * 3u;
    var s_out = 0u;
    for (var u = 0u; u <= n; u++) {
        let cp = first + u;
        let g = GroomCPs[cp];
        DeformedOut[cp] = vec4f(origin + rotate * g.xyz, g.w);
    }
    if root.w <= 4.5 {
        let step_u = select(4u, 5u, n >= 13u);
        var u = 0u;
        while u < n && s_out < 3u {
            let u_next = min(u + step_u, n);
            LinksOut[shadow_base + s_out] = vec4f(f32(first + u), f32(first + u_next), f32(h), root.w);
            s_out += 1u;
            u = u_next;
        }
    }
    while s_out < 3u {
        LinksOut[shadow_base + s_out] = vec4f(0.0);
        s_out += 1u;
    }
}

struct OpacityVertex {
    @builtin(position) pos: vec4f,
    @location(0) extent: vec2f,
}

fn light_ribbon(i: u32, resolution: f32, opacity: bool) -> OpacityVertex {
    let link = SegLinks[i / 6u];
    if link.y == 0.0 || link.w > 4.5 || Lens[2].x < 0.5 {
        return OpacityVertex(vec4f(2.0, 2.0, 2.0, 1.0), vec2f(0.0));
    }
    let k = i % 6u;
    let side = select(-1.0, 1.0, k == 1u || k == 2u || k == 4u);
    let a = DeformedCPs[u32(link.x)];
    let b = DeformedCPs[u32(link.y)];
    let cp = select(a, b, k == 2u || k >= 4u);
    let rig = scene::get_rig_lights(u32(round(Style[2].w)));
    let axis = fiber::safely(cross(b.xyz - a.xyz, rig.key_dir), vec3f(1,0,0));
    let cm = SHADOW_MAP_WORLD_CM / resolution;
    let radius = 0.5 * cp.w / cm;
    let shadow_floor = select(0.28, 0.18, link.w > 1.5);
    let x = side * select(max(radius, shadow_floor), radius + 0.5, opacity);
    let p = scene::light_clip_dir(cp.xyz + axis * (x * cm), rig.key_dir);
    return OpacityVertex(p, vec2f(x, radius));
}

@vertex fn vs_hair_shadow_adaptive(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return light_ribbon(i, 1536.0, false).pos;
}

@vertex fn vs_hair_opac_adaptive(@builtin(vertex_index) i: u32) -> OpacityVertex {
    return light_ribbon(i, 512.0, true);
}

// Each 512x512 opacity texel covers a 3x3 block of the 1536x1536 HairLight front depth map.
fn opacity_front(at: vec2i) -> f32 {
    let dims = vec2i(textureDimensions(HairLight)) - vec2i(1);
    let p = clamp(3 * at + vec2i(1, 1), vec2i(0), dims);
    return textureLoad(HairLight, p, 0);
}

@fragment fn fs_hair_opac(a: OpacityVertex) -> @location(0) vec4f {
    let alpha_light = fiber::coverage(a.extent.x, a.extent.y);
    // Scale 48k light-space optical depth to match 100k biological scalp density for deep chromatic self-shadowing.
    let tau = -log(max(1.0 - alpha_light, 0.05)) * 2.6;
    let dz = max(0.0, (a.pos.z - opacity_front(vec2i(a.pos.xy))) * 68.0);
    let edge = smoothstep(vec3f(1.6,4.2,9.5), vec3f(2.0,4.8,10.5), vec3f(dz));
    return tau * vec4f(1.0 - edge.x, edge.x - edge.y, edge.y - edge.z, edge.z);
}

fn cumulative_tau_with_front(at: vec2i, z: f32, z_front: f32) -> f32 {
    let dz = max(0.0, (z - z_front) * 68.0);
    let w = saturate((vec4f(dz) - vec4f(0.0,1.8,4.5,10.0)) / vec4f(1.8,2.7,5.5,10.0));
    let max_op = vec2i(textureDimensions(HairOpac)) - vec2i(1);
    return dot(w, textureLoad(HairOpac, clamp(at, vec2i(0), max_op), 0));
}

fn eval_rim_vis_fast(p: vec3f, rim_dir: vec3f) -> f32 {
    let sc = scene::light_clip_dir(p, rim_dir).xyz;
    let uv = vec2f(0.5 + 0.5 * sc.x, 0.5 - 0.5 * sc.y);
    if any(uv <= vec2f(0.004)) || any(uv >= vec2f(0.996)) { return 1.0; }
    let dims = vec2i(textureDimensions(RimLight));
    let at = clamp(vec2i(uv * vec2f(dims)), vec2i(0), dims - vec2i(1));
    return smoothstep(-0.0045, 0.0010, textureLoad(RimLight, at, 0) - sc.z);
}

fn key_transmission(sc: vec3f, absorb: vec3f, backlight: f32) -> vec3f {
    let uv = vec2f(0.5 + 0.5 * sc.x, 0.5 - 0.5 * sc.y);
    if any(uv <= vec2f(0.004)) || any(uv >= vec2f(0.996)) { return vec3f(1.0); }
    let ldims = vec2i(textureDimensions(Light));
    let l_at = clamp(vec2i(uv * vec2f(ldims)), vec2i(0), ldims - vec2i(1));
    let vis = smoothstep(-0.0032, 0.0005, textureLoad(Light, l_at, 0) - sc.z);

    let hdims = vec2i(textureDimensions(HairLight));
    let z_front = textureLoad(HairLight, clamp(vec2i(uv * vec2f(hdims)), vec2i(0), hdims - vec2i(1)), 0);
    let odims = vec2i(textureDimensions(HairOpac));
    let o_at = clamp(vec2i(uv * vec2f(odims)), vec2i(0), odims - vec2i(1));
    let tau_dir = cumulative_tau_with_front(o_at, sc.z, z_front);

    let direct = exp(-tau_dir * absorb);
    let forward = (1.0 - direct) * (0.14 * backlight) * exp(-0.28 * tau_dir * absorb);
    return vis * (direct + forward);
}

// Two-range polynomial approximation to log(I0(x)) - x, x >= 0.
fn hair_log_i0_scaled_fast(x: f32) -> f32 {
    if x < 3.75 {
        let t = x / 3.75;
        let y = t * t;
        let p = 1.0 + y*(3.5156229 + y*(3.0899424 + y*(1.2067492 +
                y*(0.2659732 + y*(0.0360768 + y*0.0045813)))));
        return log(p) - x;
    }
    let y = 3.75 / x;
    let p = 0.39894228 + y*(0.01328592 + y*(0.00225319 + y*(-0.00157565 +
            y*(0.00916281 + y*(-0.02057706 + y*(0.02635537 + y*(-0.01647633 + y*0.00392377)))))));
    return log(p * inverseSqrt(x));
}

struct StrandOptics {
    color: vec3f,
    sigma_a: vec3f,
    absorb: vec3f,
    shifts: vec3f,
    variances: vec4f,
    s: f32,
    inv_s_norm: f32,
}

fn strand_optics(h: u32, group_id: f32, pal: i32) -> StrandOptics {
    let orc = pal >= 2;
    var color = palette_base_color(pal) * mix(0.80, 1.20, noise_u(h));
    if group_id > 4.5 {
        color = min(color, vec3f(0.008));
    } else if group_id > 3.5 {
        color *= 0.70;
    } else if orc && noise_u(h + 19037u) > 0.96 {
        color = vec3f(0.30,0.29,0.28) * mix(0.88,1.12,noise_u(h + 4447u));
    }
    // Precomputed exact Chiang roughness constants for human (bm=0.32, bn=0.38) and orc (bm=0.42, bn=0.48).
    let bn = select(0.38, 0.48, orc);
    let variance = select(0.09952056, 0.20084461, orc);
    let s = select(0.17114857, 0.25210296, orc);
    let inv_s_norm = select(5.84287687, 3.96666401, orc);
    let sigma_a = hair::hair_sigma_from_reflectance(color, bn);
    return StrandOptics(color, sigma_a, 0.45 + 1.25*sigma_a,
                        vec3f(-2,1,4)*(2.5*HAIR_DEG2RAD), variance*vec4f(1,0.25,4,4), s, inv_s_norm);
}

struct LobeWeights {
    mp: vec4f,
    phi: f32,
}

fn longitudinal(wi: vec3f, phi_o: f32, so: vec4f, co: vec4f, v: vec4f) -> LobeWeights {
    let si = clamp(wi.x, -1.0, 1.0);
    let ci = sqrt(max(0.0, 1.0 - si*si));
    let phi = atan2(wi.z, select(wi.y, 1.0, ci == 0.0)) - phi_o;
    let x = ci*co/v;
    let log_i0 = vec4f(hair_log_i0_scaled_fast(x.x), hair_log_i0_scaled_fast(x.y),
                       hair_log_i0_scaled_fast(x.z), hair_log_i0_scaled_fast(x.w));
    let dc = ci - co;
    let ds = si + so;
    let mp = exp(log_i0 - 0.5*(dc*dc + ds*ds)/v) / (v*(1.0 - exp(-2.0/v)));
    return LobeWeights(vec4f(mp.xyz, mp.w/hair::HAIR_TAU), phi);
}

fn np_vec(phi: f32, offsets: vec3f, s: f32, inv_s_norm: f32) -> vec3f {
    let delta = phi - offsets;
    let wrap = delta - hair::HAIR_TAU * floor((delta + hair::HAIR_PI) / hair::HAIR_TAU);
    let e = exp(-abs(wrap) / s);
    return inv_s_norm * e / ((1.0 + e) * (1.0 + e));
}

// Exact 8-node midpoint quadrature in 4 half-iterations exploiting even symmetry of Fresnel/Beer-Lambert in +-h.
// Integrates projected S directly (no additional projected cosine at the caller).
fn scatter_sym_4x2(m: StrandOptics, wo: vec3f, key: vec3f, fill: vec3f, rim: vec3f, dv: vec3f) -> Hair3LightS {
    let so = clamp(wo.x, -1.0, 1.0);
    let co = sqrt(max(0.0, 1.0 - so*so));
    let phi_o = atan2(wo.z, select(wo.y, 1.0, co == 0.0));
    let angles = asin(so) + m.shifts;
    let sa = vec4f(sin(angles), so);
    let ca = vec4f(abs(cos(angles)), co);
    let k = longitudinal(key, phi_o, sa, ca, m.variances + dv.x);
    let f = longitudinal(fill, phi_o, sa, ca, m.variances + dv.y);
    let r = longitudinal(rim, phi_o, sa, ca, m.variances + dv.z);
    let eta = 1.55;
    let inv = inverseSqrt(eta*eta - so*so);
    let pi_shift = vec3f(0.0, hair::HAIR_PI, hair::HAIR_TAU);
    var lk = vec3f(0.0);
    var lf = vec3f(0.0);
    var lr = vec3f(0.0);
    for (var j = 0u; j < 4u; j++) {
        let h = (f32(j) + 0.5) * 0.25; // +0.125, +0.375, +0.625, +0.875 paired with -h
        let sg = h * co * inv;
        let gt = asin(sg);
        let go = asin(h);
        let base_off = vec3f(0.0, 2.0 * gt, 4.0 * gt) - 2.0 * go;
        let offs_p = base_off + pi_shift;
        let offs_m = -base_off + pi_shift;
        let path = 2.0 * sqrt(1.0 - sg * sg) * eta * inv;
        let trans = exp(-m.sigma_a * path);
        let fr = hair::hair_fresnel(co * sqrt(1.0 - h * h), eta);
        let bounce = fr * trans;
        let escape = 1.0 - fr;
        let tt = escape * escape * trans;
        let trt = tt * bounce;
        let residual = trt * bounce / max(vec3f(escape) + fr * (1.0 - trans), vec3f(1e-20));
        let att = mat4x3f(vec3f(fr), tt, trt, residual);

        let np_k = np_vec(k.phi, offs_p, m.s, m.inv_s_norm) + np_vec(k.phi, offs_m, m.s, m.inv_s_norm);
        let np_f = np_vec(f.phi, offs_p, m.s, m.inv_s_norm) + np_vec(f.phi, offs_m, m.s, m.inv_s_norm);
        let np_r = np_vec(r.phi, offs_p, m.s, m.inv_s_norm) + np_vec(r.phi, offs_m, m.s, m.inv_s_norm);
        lk += att * (k.mp * vec4f(np_k, 2.0));
        lf += att * (f.mp * vec4f(np_f, 2.0));
        lr += att * (r.mp * vec4f(np_r, 2.0));
    }
    return Hair3LightS(min(lk * 0.125, vec3f(6.0)), min(lf * 0.125, vec3f(6.0)), min(lr * 0.125, vec3f(6.0)));
}

fn cp_potentially_visible(p: vec3f, l0: vec4f, l1: vec4f, size: vec2u, margin: f32) -> bool {
    let clip = scene::project_pt(p, l0, l1, size);
    if clip.w < scene::Z_NEAR || clip.w > scene::Z_FAR { return false; }
    let ndc = clip.xyz / max(clip.w, 1e-5);
    let xy = (0.5 + ndc.xy * vec2f(0.5, -0.5)) * vec2f(size);
    if any(xy < vec2f(-48.0)) || any(xy > vec2f(size) + 48.0) { return false; }
    let px = clamp(vec2i(xy), vec2i(0), vec2i(size) - 1);
    return ndc.z < textureLoad(Z, px, 0) + margin;
}

fn sample_cp_index(s: u32, n: u32) -> u32 {
    if s == 0u { return 0u; }
    if s == 1u { return n / 3u; }
    if s == 2u { return (2u * n) / 3u; }
    return n;
}

// Runs BEFORE actor (zero Z dependency!) so Metal overlaps with TBDR and never stalls on actor Z.
// 48,000 strands x uniform 4-sample loop hoists strand_optics, surface_frame, rig, and dome once/strand!
@compute @workgroup_size(64)
fn comb_shade(@builtin(global_invocation_id) gid: vec3u) {
    let h = gid.x;
    if h >= NUM_STRANDS { return; }
    let out_base = 4u * h;
    if Lens[2].x <= 0.5 {
        StrandShadeOut[out_base + 0u] = vec4f(0.0);
        StrandShadeOut[out_base + 1u] = vec4f(0.0);
        StrandShadeOut[out_base + 2u] = vec4f(0.0);
        StrandShadeOut[out_base + 3u] = vec4f(0.0);
        return;
    }
    let root = GroomMeta[2u * h];
    let span = vec2u(GroomMeta[2u * h + 1u].xy);
    let first = span.x;
    let n = span.y;
    if n == 0u { return; }

    let size = sys::frame.size.xy;
    let l0 = Lens[0];
    let l1 = Lens[1];
    let eye = scene::camera_eye(l0, l1);
    let tri = root_vertices(root);
    let surface_frame = fiber::basis(Body[tri.x].xyz, Body[tri.y].xyz, Body[tri.z].xyz);
    let root_n = surface_frame[2];
    let rig = scene::get_rig_lights(u32(round(Style[2].w)));
    let pal = i32(round(Lens[2].y));
    let m = strand_optics(h, root.w, pal);

    let wrap_k = saturate(0.35 + 0.65 * dot(root_n, rig.key_dir));
    let wrap_f = saturate(0.40 + 0.60 * dot(root_n, rig.fill_dir));
    let wrap_r = saturate(0.25 + 0.75 * dot(root_n, rig.rim_dir));
    let dome = mix(rig.dome_bot, rig.dome_top, 0.5 + 0.5 * root_n.y);
    let cm_scale = 2.0 * max(l0.z, 1.0) / (scene::CAM_DIST * f32(size.y));

    for (var s = 0u; s < 4u; s++) {
        let u = sample_cp_index(s, n);
        let p = DeformedCPs[first + u].xyz;
        let p_prev = DeformedCPs[first + select(0u, u - 1u, u > 0u)].xyz;
        let p_next = DeformedCPs[first + min(u + 1u, n)].xyz;
        let p_after = DeformedCPs[first + min(u + 2u, n)].xyz;
        let tangent = fiber::safely(select(p_next - p, p - p_prev, u == n), scene::UP);
        let prev_t = fiber::safely(select(p - p_prev, tangent, u == 0u), tangent);
        let next_t = fiber::safely(select(p_after - p_next, tangent, u + 1u >= n), tangent);
        let ds = (length(p_next - p) + length(p - p_prev)) * select(0.5, 1.0, u == 0u || u == n);

        let clip = scene::project_pt(p, l0, l1, size);
        let pixel_cm = max(abs(clip.w) * cm_scale, 1e-5);
        let view = scene::unit3(eye - p);
        let right = fiber::safely(cross(view, tangent), surface_frame[0]);
        let local = transpose(mat3x3f(tangent, right, cross(tangent, right)));
        let dv = vec3f(
            fiber::curvature_var(prev_t, tangent, next_t, ds, view, rig.key_dir, pixel_cm, SIGMA_PX),
            fiber::curvature_var(prev_t, tangent, next_t, ds, view, rig.fill_dir, pixel_cm, SIGMA_PX),
            fiber::curvature_var(prev_t, tangent, next_t, ds, view, rig.rim_dir, pixel_cm, SIGMA_PX),
        );
        let bsdf = scatter_sym_4x2(m, local * view, local * rig.key_dir, local * rig.fill_dir, local * rig.rim_dir, dv);

        let sc = scene::light_clip_dir(p, rig.key_dir).xyz;
        let trans = key_transmission(sc, m.absorb, saturate(0.5 - 0.5 * dot(view, rig.key_dir)));
        let key = rig.key_col * (1.822 * bsdf.k + 0.58 * m.color * wrap_k) * trans;
        let env = rig.fill_col * (0.947 * bsdf.f + 0.30 * m.color * wrap_f)
                + rig.rim_col * (0.911 * bsdf.r) * wrap_r * eval_rim_vis_fast(p, rig.rim_dir)
                + dome * 0.95 * m.color;

        StrandShadeOut[out_base + s] = vec4f(max(key + env, vec3f(0.0)), 1.0);
    }
}

fn emit_proj_seg(
    slot: u32,
    a: vec4f, b: vec4f,
    ca: vec3f, cb: vec3f,
    dep_a: f32, dep_b: f32,
    occ_a: bool, occ_b: bool,
    size_f: vec2f,
    stable_id: u32,
) {
    if slot >= MAX_SCREEN_SEGS { return; }
    let pad = max(a.w, b.w) + 2.6 * SIGMA_PX;
    let lo = min(a.xy, b.xy) - pad;
    let hi = max(a.xy, b.xy) + pad;
    let off_screen = any(hi < vec2f(0.5)) || any(lo > size_f - 0.5)
                  || max(dep_a, dep_b) < scene::Z_NEAR || min(dep_a, dep_b) > scene::Z_FAR;
    let dxy = b.xy - a.xy;
    let occluded = occ_a && occ_b && dot(dxy, dxy) < 144.0;
    if off_screen || occluded {
        ScreenSegs[3u * slot] = vec4f(0.0, 0.0, 2.0, -1.0);
    } else {
        ScreenSegs[3u * slot] = a;
        ScreenSegs[3u * slot + 1u] = b;
        ScreenSegs[3u * slot + 2u] = bitcast<vec4f>(vec4u(
            fiber::pack_half2(ca.rg),
            fiber::pack_half2(vec2f(ca.b, cb.r)),
            fiber::pack_half2(cb.gb),
            stable_id,
        ));
    }
}

// Pass 2 of projection: lean 48k-strand projector with 1-tap per-CP Z cull, exact per-CP root AO,
// portrait-distance sub-pixel (<0.35 px chord error) interior scalp pair-merging, and zero-atomic bijection.
@compute @workgroup_size(64)
fn project_segs(@builtin(global_invocation_id) gid: vec3u) {
    let h = gid.x;
    if h >= NUM_STRANDS { return; }
    let root = GroomMeta[2u * h];
    let span = vec2u(GroomMeta[2u * h + 1u].xy);
    let first = span.x;
    let n = span.y;
    let seg_base = first - h;
    if h == 0u {
        if Lens[2].x <= 0.5 {
            atomicStore(&BinMeta[0], 0u);
        } else {
            let last = vec2u(GroomMeta[2u * NUM_STRANDS - 1u].xy);
            let total_segs = min(last.x + last.y + 1u - NUM_STRANDS, MAX_SCREEN_SEGS);
            atomicStore(&BinMeta[0], total_segs);
        }
    }
    if Lens[2].x <= 0.5 || n == 0u { return; }

    let size = sys::frame.size.xy;
    let size_f = vec2f(size);
    let max_px = vec2i(size) - 1;
    let l0 = Lens[0];
    let l1 = Lens[1];

    let p0_w = DeformedCPs[first].xyz;
    let p1_w = DeformedCPs[first + n / 2u].xyz;
    let p2_w = DeformedCPs[first + n].xyz;
    if !cp_potentially_visible(p0_w, l0, l1, size, 0.022)
        && !cp_potentially_visible(p1_w, l0, l1, size, 0.022)
        && !cp_potentially_visible(p2_w, l0, l1, size, 0.022) {
        for (var u = 0u; u < n; u++) {
            let slot = seg_base + u;
            if slot < MAX_SCREEN_SEGS { ScreenSegs[3u * slot] = vec4f(0.0, 0.0, 2.0, -1.0); }
        }
        return;
    }

    let c0 = StrandShade[4u * h + 0u].rgb;
    let c1 = StrandShade[4u * h + 1u].rgb;
    let c2 = StrandShade[4u * h + 2u].rgb;
    let c3 = StrandShade[4u * h + 3u].rgb;
    let u1 = n / 3u;
    let u2 = (2u * n) / 3u;

    let pal = i32(round(Lens[2].y));
    let scalp_boost = select(2.55, 3.15, pal >= 2);
    let cm_scale = 2.0 * max(l0.z, 1.0) / (scene::CAM_DIST * size_f.y);
    let is_scalp = root.w < 1.5;
    let is_beard = root.w >= 1.5 && root.w < 2.5;
    let is_brow_lash = root.w > 3.5;
    let allow_merge = is_scalp && n >= 8u;
    // Crown-part polish: keep top-crown scalp roots lush while preserving razor-fine forehead hairline.
    let crown_w = select(0.0, smoothstep(37.2, 39.0, p0_w.y) * (1.0 - smoothstep(5.5, 8.0, p0_w.z)), is_scalp);

    var prev_scr = vec4f(0.0);
    var prev_col = vec3f(0.0);
    var prev_dep = 0.0;
    var prev_occ = false;
    var hold_scr = vec4f(0.0);
    var hold_col = vec3f(0.0);
    var hold_dep = 0.0;
    var hold_occ = false;
    var has_hold = false;

    for (var u = 0u; u <= n; u++) {
        let cp = DeformedCPs[first + u];
        let p = cp.xyz;
        let clip = scene::project_pt(p, l0, l1, size);
        let pixel_cm = max(clip.w * cm_scale, 1e-5);
        let height = length(p - p0_w);
        let r_phys = 0.5 * max(cp.w, 0.0) / pixel_cm;
        let subpx_w = 1.0 - smoothstep(0.14, 0.30, r_phys);
        var clump_mul = 1.0;
        if is_scalp {
            let interior_w = max(smoothstep(0.02, 0.45, height), 0.72 * crown_w);
            clump_mul = mix(1.0, scalp_boost, subpx_w * interior_w);
        } else if is_beard {
            clump_mul = mix(1.0, 1.50, subpx_w * smoothstep(0.05, 0.45, height));
        }
        let taper = select(1.0, mix(0.55, 0.90, crown_w), u == 0u && height < 0.2);
        let radius = r_phys * clump_mul * taper;
        let ndc = clip.xyz / max(clip.w, 1e-5);
        let xy = (0.5 + ndc.xy * vec2f(0.5, -0.5)) * size_f;
        let scr = vec4f(xy, ndc.z, radius);
        let dep = clip.w;
        let px = clamp(vec2i(xy), vec2i(0), max_px);
        let curr_occ = (dep < scene::Z_NEAR) || (dep > scene::Z_FAR)
                    || (ndc.z >= textureLoad(Z, px, 0) + 0.0045);

        // Piecewise-linear interpolation of the 4 shaded colors + exact per-CP height AO.
        var base_col: vec3f;
        if u <= u1 {
            base_col = mix(c0, c1, f32(u) / max(f32(u1), 1.0));
        } else if u <= u2 {
            base_col = mix(c1, c2, f32(u - u1) / max(f32(u2 - u1), 1.0));
        } else {
            base_col = mix(c2, c3, f32(u - u2) / max(f32(n - u2), 1.0));
        }
        let ao = select(
            select(mix(0.68, 1.0, smoothstep(0.0, 0.35, height)),
                   mix(0.84, 1.0, smoothstep(0.0, 0.25, height)), is_brow_lash),
            mix(0.46, 1.0, smoothstep(0.0, 1.10, height)),
            is_scalp,
        );
        let col = base_col * ao;

        if u == 0u {
            prev_scr = scr;
            prev_col = col;
            prev_dep = dep;
            prev_occ = curr_occ;
        } else if has_hold {
            // Decide whether to merge (prev -> hold -> scr) into one segment if portrait-distance
            // midpoint screen chord error < 0.65 px (preserves 100% of curls & close-ups!).
            let mid_xy = 0.5 * (prev_scr.xy + scr.xy);
            let dev_xy = hold_scr.xy - mid_xy;
            let dev_z = abs(hold_scr.z - 0.5 * (prev_scr.z + scr.z));
            if dot(dev_xy, dev_xy) < 0.4225 && dev_z < 0.0025 {
                emit_proj_seg(seg_base + (u - 2u), prev_scr, scr, prev_col, col, prev_dep, dep, prev_occ, curr_occ, size_f, h * 16u + (u - 2u));
                if seg_base + (u - 1u) < MAX_SCREEN_SEGS {
                    ScreenSegs[3u * (seg_base + (u - 1u))] = vec4f(0.0, 0.0, 2.0, -1.0);
                }
            } else {
                emit_proj_seg(seg_base + (u - 2u), prev_scr, hold_scr, prev_col, hold_col, prev_dep, hold_dep, prev_occ, hold_occ, size_f, h * 16u + (u - 2u));
                emit_proj_seg(seg_base + (u - 1u), hold_scr, scr, hold_col, col, hold_dep, dep, hold_occ, curr_occ, size_f, h * 16u + (u - 1u));
            }
            has_hold = false;
            prev_scr = scr;
            prev_col = col;
            prev_dep = dep;
            prev_occ = curr_occ;
        } else if allow_merge && r_phys < 0.18 && u >= 2u && u < n {
            // Defer interior portrait scalp midpoint to test collinear pair-merge at u + 1.
            hold_scr = scr;
            hold_col = col;
            hold_dep = dep;
            hold_occ = curr_occ;
            has_hold = true;
        } else {
            emit_proj_seg(seg_base + (u - 1u), prev_scr, scr, prev_col, col, prev_dep, dep, prev_occ, curr_occ, size_f, h * 16u + (u - 1u));
            prev_scr = scr;
            prev_col = col;
            prev_dep = dep;
            prev_occ = curr_occ;
        }
    }
}
