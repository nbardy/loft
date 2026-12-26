// Supply continuum_load(index: u32) -> ContinuumRow in the including template.
// This keeps read-only shading and in-place compute on the same sampling ABI.
struct ContinuumRow { w0: u32, w1: u32, w2: u32, w3: u32, w4: u32 }
struct ContinuumState {
    ready: u32, dirty: u32, generation: u32, seed: u32,
    p0: u32, p1: u32, p2: u32, p3: u32,
    gain_bits: u32, pitch0_bits: u32, pitch1_bits: u32, pad: u32,
}
alias loft_type_ContinuumState = ContinuumState;

// All three planes hold linear observations. second_mask.xyz = (uu, uv, vv).
struct ContinuumTexel { pigment_phase: vec4f, slope_height_r4: vec4f, second_mask: vec4f }
struct ContinuumMoments { mu: vec2f, covariance: vec3f, r_eff: f32, normal_ts: vec3f }
struct ContinuumAnisoRoughness { alpha: vec2f, rough: vec2f, tangent_ts: vec2f }
struct MaterialFootprint { dx_m: vec3f, dy_m: vec3f, width_m: f32, min_axis_m: f32 }
struct ContinuumMacroState {
    d_seam_m: f32, seam_tangent: vec3f, plate_id: u32, flow_dir: vec3f, wear_mask: f32,
    albedo_mean: vec3f, r_base: f32, facies_mix: f32, macro_normal_ws: vec3f, macro_height_m: f32,
}

fn continuum_level_dim(mip: u32) -> u32 { return 256u >> mip; }
fn continuum_level_offset(bank: u32, mip: u32) -> u32 {
    let dim = continuum_level_dim(mip);
    return bank * 87381u + (65536u - dim * dim) * 4u / 3u;
}
// Loft's portable validation tier omits SHADER_FLOAT16_IN_FLOAT32. These
// produce the binary16 layout of pack2x16float, including signed subnormals
// and round-to-nearest-even. The TAA history codec discards signed slopes.
fn continuum_half_bits(x: f32) -> u32 {
    let bits = bitcast<u32>(x);
    let sign_bit = (bits >> 16u) & 0x8000u;
    let mag = bits & 0x7fffffffu;
    if mag >= 0x477ff000u {
        return sign_bit | select(0x7c00u, 0x7e00u, mag > 0x7f800000u);
    }
    if mag < 0x38800000u {
        if mag <= 0x33000000u { return sign_bit; }
        let shift = 126u - (mag >> 23u);
        let mant = (mag & 0x7fffffu) | 0x800000u;
        let bias = (1u << (shift - 1u)) - 1u;
        return sign_bit | ((mant + bias + ((mant >> shift) & 1u)) >> shift);
    }
    let rounded = mag + 0xfffu + ((mag >> 13u) & 1u);
    return sign_bit | ((rounded - 0x38000000u) >> 13u);
}
fn continuum_from_half(h: u32) -> f32 {
    let sign_bit = (h & 0x8000u) << 16u;
    let mag = h & 0x7fffu;
    var bits = (mag << 13u) + 0x38000000u;
    if mag < 0x400u { bits = bitcast<u32>(f32(mag) * (1.0/16777216.0)); }
    if mag >= 0x7c00u { bits = 0x7f800000u | ((mag & 0x3ffu) << 13u); }
    return bitcast<f32>(sign_bit | bits);
}
fn continuum_pack_half2(v: vec2f) -> u32 {
    return continuum_half_bits(v.x) | (continuum_half_bits(v.y) << 16u);
}
fn continuum_unpack_half2(word: u32) -> vec2f {
    return vec2f(continuum_from_half(word & 0xffffu), continuum_from_half(word >> 16u));
}
fn continuum_pack_texel(t: ContinuumTexel, albedo_gain: f32) -> ContinuumRow {
    var bytes = vec3f(128);
    if albedo_gain > 0.0 { bytes += 127.0 * (t.pigment_phase.rgb / albedo_gain); }
    return ContinuumRow(pack4x8unorm(vec4f(bytes / 255.0, t.pigment_phase.a)),
        continuum_pack_half2(t.slope_height_r4.xy), continuum_pack_half2(t.slope_height_r4.zw),
        continuum_pack_half2(t.second_mask.xy), continuum_pack_half2(t.second_mask.zw));
}
fn continuum_unpack_texel(row: ContinuumRow, albedo_gain: f32) -> ContinuumTexel {
    let c = unpack4x8unorm(row.w0);
    let residual = (round(c.rgb * 255.0) - 128.0) * (albedo_gain / 127.0);
    return ContinuumTexel(vec4f(residual, c.a), vec4f(continuum_unpack_half2(row.w1), continuum_unpack_half2(row.w2)),
        vec4f(continuum_unpack_half2(row.w3), continuum_unpack_half2(row.w4)));
}
fn continuum_mix(a: ContinuumTexel, b: ContinuumTexel, w: f32) -> ContinuumTexel {
    return ContinuumTexel(mix(a.pigment_phase, b.pigment_phase, w),
        mix(a.slope_height_r4, b.slope_height_r4, w), mix(a.second_mask, b.second_mask, w));
}
fn continuum_wrap_load(start: u32, dim: u32, xy: vec2i, gain: f32) -> ContinuumTexel {
    // Every mip is a power of two. This is positive modulo even for the -1 neighbor.
    let p = vec2u(xy) & vec2u(dim - 1u);
    return continuum_unpack_texel(continuum_load(start + p.y * dim + p.x), gain);
}
fn continuum_sample_mip(bank: u32, uv: vec2f, mip: u32, gain: f32) -> ContinuumTexel {
    let dim = continuum_level_dim(mip);
    let start = continuum_level_offset(bank, mip);
    let xy = fract(uv) * f32(dim) - 0.5;
    let p = vec2i(floor(xy));
    let f = fract(xy);
    return continuum_mix(
        continuum_mix(continuum_wrap_load(start, dim, p, gain),
                      continuum_wrap_load(start, dim, p + vec2i(1,0), gain), f.x),
        continuum_mix(continuum_wrap_load(start, dim, p + vec2i(0,1), gain),
                      continuum_wrap_load(start, dim, p + vec2i(1,1), gain), f.x), f.y);
}
fn continuum_sample_trilinear(bank: u32, uv: vec2f, lod: f32, gain: f32) -> ContinuumTexel {
    let level = clamp(lod, 0.0, 8.0);
    let a = continuum_sample_mip(bank, uv, u32(level), gain);
    if fract(level) == 0.0 { return a; }
    return continuum_mix(a, continuum_sample_mip(bank, uv, u32(level) + 1u, gain), fract(level));
}

// Both untiling and chart projection change the coordinates of a slope covector.
// Transport the RAW moment first so between-patch slope variance survives the mix.
fn continuum_pullback(t: ContinuumTexel, j: mat2x2f) -> ContinuumTexel {
    let q = mat2x2f(t.second_mask.xy, t.second_mask.yz);
    let pulled = transpose(j) * q * j;
    return ContinuumTexel(t.pigment_phase, vec4f(transpose(j) * t.slope_height_r4.xy, t.slope_height_r4.zw),
        vec4f(pulled[0].x, 0.5 * (pulled[0].y + pulled[1].x), pulled[1].y, t.second_mask.w));
}
fn continuum_hash(value: u32) -> u32 {
    var h = value;
    h = (h ^ (h >> 16u)) * 0x7feb352du;
    h = (h ^ (h >> 15u)) * 0x846ca68bu;
    return h ^ (h >> 16u);
}
fn continuum_sample_meso_tri(bank: u32, uv: vec2f, lod: f32, gain: f32, seed: u32,
                             plate_id: u32, allow_rotate: bool) -> ContinuumTexel {
    // Inverse of the unit equilateral lattice basis [(1,0), (1/2,sqrt(3)/2)].
    let lattice = vec2f(uv.x - uv.y * 0.57735026919, uv.y * 1.15470053838);
    let f = fract(lattice);
    let upper = f.x + f.y > 1.0;
    let cell = vec2i(floor(lattice));
    let vertices = array(cell + select(vec2i(0), vec2i(1), upper), cell + vec2i(1,0), cell + vec2i(0,1));
    let weights = vec3f(abs(1.0 - f.x - f.y), select(f.x, 1.0-f.y, upper), select(f.y, 1.0-f.x, upper));
    let turns = array(vec2f(1,0), vec2f(0,1), vec2f(-1,0), vec2f(0,-1));
    let salt = continuum_hash(seed ^ continuum_hash(plate_id));
    var sum: ContinuumTexel;
    for (var i = 0u; i < 3u; i++) {
        let v = bitcast<vec2u>(vertices[i]);
        let h = continuum_hash(continuum_hash(v.x ^ salt) ^ v.y);
        let shift = vec2f(vec2u(h & 65535u, h >> 16u)) / 65536.0;
        let x = turns[select(0u, continuum_hash(h) & 3u, allow_rotate)];
        let rot = mat2x2f(x, vec2f(-x.y, x.x));
        let t = continuum_pullback(continuum_sample_trilinear(bank, rot * uv + shift, lod, gain), rot);
        sum.pigment_phase += weights[i] * t.pigment_phase;
        sum.slope_height_r4 += weights[i] * t.slope_height_r4;
        sum.second_mask += weights[i] * t.second_mask;
    }
    return sum;
}

// Packed symmetric covariance (uu, uv, vv), including signed cross terms.
fn continuum_project_psd(raw: vec3f) -> vec3f {
    var c = raw;
    let mid = 0.5 * (c.x + c.z);
    let delta = vec2f(0.5 * (c.x - c.z), c.y);
    let radius = length(delta);
    if mid <= -radius {
        c = vec3f(0);
    } else if mid < radius {
        // Project onto the positive eigenspace, retaining its eigenvalue.
        let half_lambda = 0.5 * (mid + radius);
        let d = delta / max(radius, 1e-30);
        c = half_lambda * vec3f(1.0 + d.x, d.y, 1.0 - d.x);
    }
    c.x = max(0.0, c.x);
    c.z = max(0.0, c.z);
    // A rank-one projector can round just outside the PSD cone in f32.
    let limit = sqrt(c.x * c.z);
    if abs(c.y) >= limit {
        let inside = bitcast<f32>(max(bitcast<u32>(limit), 1u) - 1u);
        c.y = sign(c.y) * inside;
    }
    return c;
}

fn continuum_reconstruct_moments(t: ContinuumTexel) -> ContinuumMoments {
    let mu = t.slope_height_r4.xy;
    let c = continuum_project_psd(t.second_mask.xyz - mu.xxy * mu.xyy);
    let r_eff = pow(max(t.slope_height_r4.w + 0.5 * (c.x + c.z), 1e-6), 0.25);
    return ContinuumMoments(mu, c, r_eff, normalize(vec3f(-mu, 1)));
}

fn continuum_aniso_roughness(t: ContinuumTexel, m: ContinuumMoments, c_lost: vec3f) -> ContinuumAnisoRoughness {
    // m.r_eff already includes the covariance trace. Start from the stored
    // fourth moment so each eigenvalue contributes exactly once.
    let r4_base = max(t.slope_height_r4.w, 0.0);
    let c = m.covariance + continuum_project_psd(c_lost);
    let mid = 0.5 * (c.x + c.z);
    let delta = 0.5 * (c.x - c.z);
    let rad = length(vec2f(delta, c.y));
    let lam1 = max(0.0, mid + rad);
    let lam2 = max(0.0, (c.x * c.z - c.y * c.y) / max(lam1, 1e-30));
    let a2 = max(vec2f(1e-6), vec2f(r4_base) + vec2f(lam1, lam2));
    let alpha = clamp(sqrt(a2), vec2f(0.001), vec2f(1.0));
    var tangent_ts = vec2f(1.0, 0.0);
    if rad > 1e-6 * max(mid, 1e-6) {
        // Choose the longer column of C - lambda_min I to avoid cancellation.
        tangent_ts = normalize(select(vec2f(c.y, rad - delta), vec2f(rad + delta, c.y), delta >= 0.0));
    }
    return ContinuumAnisoRoughness(alpha, sqrt(alpha), tangent_ts);
}

// Pass only additional variance lost from the still-resolved residual.
fn continuum_fold_residual_variance(r_base: f32, c_loss_trace: f32) -> f32 {
    let alpha = r_base * r_base;
    return sqrt(sqrt(alpha * alpha + 0.5 * max(0.0, c_loss_trace)));
}

fn continuum_surface_frame(ng: vec3f) -> mat3x3f {
    let ref_axis = select(vec3f(0,0,1), vec3f(0,1,0), abs(ng.z) > 0.9);
    let t = normalize(cross(ref_axis, ng));
    return mat3x3f(t, cross(ng,t), ng);
}
fn continuum_major_axis(xx: f32, xy: f32, yy: f32) -> f32 {
    return sqrt(0.5 * (xx + yy + length(vec2f(xx - yy, 2.0 * xy))));
}
// Supply derivatives of unwrapped position evaluated in uniform control flow.
// width_m/min_axis_m are the singular values of the two tangent columns.
fn continuum_fp_from_grad(dpdx_m: vec3f, dpdy_m: vec3f, ng: vec3f) -> MaterialFootprint {
    let dx = dpdx_m - ng * dot(ng, dpdx_m);
    let dy = dpdy_m - ng * dot(ng, dpdy_m);
    let major = continuum_major_axis(dot(dx,dx), dot(dx,dy), dot(dy,dy));
    let minor = length(cross(dx,dy)) / max(major, 1e-30);
    return MaterialFootprint(dx, dy, major, minor);
}
fn continuum_fp_from_cone(cone_width_m: f32, ng: vec3f, view_dir: vec3f) -> MaterialFootprint {
    let nv = dot(ng, view_dir);
    let projected = view_dir - nv * ng;
    var along = continuum_surface_frame(ng)[0];
    if dot(projected, projected) > 1e-12 { along = normalize(projected); }
    let major = cone_width_m / max(abs(nv), 0.18);
    return MaterialFootprint(along * major, cross(ng,along) * cone_width_m, major, cone_width_m);
}
// Carry the perpendicular width at the last hit. spread_rad is full-width growth
// per metre (small-angle cone convention). Use one GGX alpha per side as the
// rough reflection's additional spread. A mirror preserves the incident spread.
fn continuum_advance_cone(cone_width_m: f32, dist_m: f32, spread_rad: f32, roughness: f32) -> f32 {
    return cone_width_m + dist_m * (spread_rad + 2.0 * roughness * roughness);
}
fn continuum_band_active(min_axis_m: f32, f_min_cpm: f32) -> bool {
    return min_axis_m * f_min_cpm < 1.0;
}
// Supply the post-warp chart footprint. A narrow band has the compact response
// at its projected frequency. For an interval use its uniform-frequency mean;
// Simpson's rule integrates the smoothstep cubic exactly between its knots.
fn continuum_band_gain(min_axis_m: f32, f_min_cpm: f32, f_max_cpm: f32) -> f32 {
    let lo = min_axis_m * f_min_cpm;
    let hi = min_axis_m * f_max_cpm;
    if lo >= 1.0 { return 0.0; }
    if hi <= 0.5 { return 1.0; }
    if hi == lo { return 1.0 - smoothstep(0.5, 1.0, lo); }
    let a = max(lo, 0.5);
    let b = min(hi, 1.0);
    let g = 1.0 - (smoothstep(0.5, 1.0, a) + 4.0 * smoothstep(0.5, 1.0, (a+b)*0.5)
                   + smoothstep(0.5, 1.0, b)) / 6.0;
    return saturate((max(0.0, 0.5-lo) + (b-a)*g) / (hi-lo));
}
// du has zero conditional mean given the meso state (Z=1).
fn continuum_compose_albedo(a0: vec3f, dm: vec3f, km: f32, du: vec3f, ku: f32) -> vec3f {
    return saturate(a0 * (1.0 + km*dm) * (1.0 + ku*du));
}
fn continuum_rnm(base_ts: vec3f, detail_ts: vec3f) -> vec3f {
    let t = base_ts + vec3f(0,0,1);
    if t.z > 1e-4 {
        let u = detail_ts * vec3f(-1,-1,1);
        return normalize(t * (dot(t,u) / t.z) - u);
    }
    // Rodrigues about z cross base remains well conditioned near the south pole.
    let sin_theta = length(base_ts.xy);
    if sin_theta == 0.0 { return detail_ts * vec3f(1,-1,-1); }
    let axis = vec3f(-base_ts.y, base_ts.x, 0) / sin_theta;
    return normalize(detail_ts * base_ts.z + cross(axis, detail_ts) * sin_theta
        + axis * dot(axis, detail_ts) * (1.0 - base_ts.z));
}
fn continuum_tri_weights(ng: vec3f, k: f32) -> vec3f {
    let a = abs(ng);
    let w = pow(a / max(a.x, max(a.y, a.z)), vec3f(k));
    return w / dot(w, vec3f(1));
}
fn continuum_box_basis(axis: u32, ng: vec3f) -> mat3x3f {
    let axes = array(vec3f(1,0,0), vec3f(0,1,0), vec3f(0,0,1));
    let side = select(-1.0, 1.0, ng[axis] >= 0.0);
    return mat3x3f(side * axes[(axis+1u)%3u], axes[(axis+2u)%3u], side * axes[axis]);
}
// pitch_m is level-zero metres/texel. Input and returned slopes are rise/run,
// hence the metric Jacobian contains direction cosines only. Reconstruct in
// continuum_surface_frame(ng). Smoothly fade pruned charts into the reference mix.
fn continuum_tri_sample_meso(bank: u32, p_m: vec3f, ng: vec3f, fp: MaterialFootprint,
    pitch_m: f32, gain: f32, seed: u32, plate_id: u32, allow_rotate: bool, prune: bool) -> ContinuumTexel {
    let frame_ts = continuum_surface_frame(ng);
    var weights = continuum_tri_weights(ng, 4.0);
    if prune {
        weights *= smoothstep(vec3f(0.01), vec3f(0.02), weights);
        weights /= dot(weights, vec3f(1));
    }
    var sum: ContinuumTexel;
    for (var i = 0u; i < 3u; i++) {
        if weights[i] == 0.0 { continue; }
        let b = continuum_box_basis(i, ng);
        let chart = transpose(b);
        let dx = (chart * fp.dx_m).xy / pitch_m;
        let dy = (chart * fp.dy_m).xy / pitch_m;
        let lod = log2(max(1.0, continuum_major_axis(dot(dx,dx), dot(dx,dy), dot(dy,dy))));
        let uv = (chart * p_m).xy / (256.0 * pitch_m);
        let j = mat2x2f((chart * frame_ts[0]).xy, (chart * frame_ts[1]).xy);
        let t = continuum_pullback(continuum_sample_meso_tri(bank, uv, lod, gain, seed, plate_id, allow_rotate), j);
        sum.pigment_phase += weights[i] * t.pigment_phase;
        sum.slope_height_r4 += weights[i] * t.slope_height_r4;
        sum.second_mask += weights[i] * t.second_mask;
    }
    return sum;
}

// Unit directions in the shading frame. Returns f in sr^-1, before N.L.
// Correlated Smith visibility and single-scatter isotropic GGX, with Schlick F.
fn continuum_smooth_ggx_lobe(v: vec3f, l: vec3f, r: f32, f0: vec3f) -> vec3f {
    if min(v.z, l.z) <= 0.0 { return vec3f(0); }
    let h = normalize(v + l);
    let alpha = max(0.001, r*r);
    let a2 = alpha*alpha;
    let d = dot(h.xy,h.xy) + a2*h.z*h.z;
    let vis = 0.5 / (l.z * length(vec3f(alpha*v.xy, v.z)) + v.z * length(vec3f(alpha*l.xy, l.z)));
    let vh = saturate(0.5 * (dot(v, h) + dot(l, h)));
    let f = mix(f0, vec3f(1), pow(1.0 - vh, 5.0));
    return f * (a2 * vis / (3.14159265359 * d*d));
}

// Isotropic Smith GGX (F0, F90), packed low half first, rows by roughness.
const CONTINUUM_ISO_DFG_PACKED = array<u32, 441>(
    0x3bff1018u, 0x3bff111eu, 0x3bf61d1cu, 0x3bde244au, 0x3baf290au, 0x3b652cd9u, 0x3afa3018u, 0x3a6d324cu,
    0x39bf3481u, 0x38f63614u, 0x381a37cbu, 0x367138c8u, 0x34bd39a1u, 0x326d3a65u, 0x2fd63b05u, 0x2c223b7cu,
    0x27163bc7u, 0x20613beeu, 0x15fd3bfdu, 0x03de3c00u, 0x00003c00u, 0x3ba22693u, 0x3b992679u, 0x3aff2482u,
    0x3b75257fu, 0x3b982952u, 0x3b5e2cecu, 0x3af7301du, 0x3a6b324fu, 0x39be3482u, 0x38f63614u, 0x381a37cbu,
    0x367138c8u, 0x34bd39a1u, 0x326d3a65u, 0x2fd63b05u, 0x2c223b7cu, 0x27163bc7u, 0x20613beeu, 0x15fd3bfdu,
    0x03df3c00u, 0x00003c00u, 0x3ba22693u, 0x3b992679u, 0x3aff2482u, 0x3b75257fu, 0x3b982952u, 0x3b5e2cecu,
    0x3af7301du, 0x3a6b324fu, 0x39be3482u, 0x38f63614u, 0x381a37cbu, 0x367138c8u, 0x34bd39a1u, 0x326d3a65u,
    0x2fd63b05u, 0x2c223b7cu, 0x27163bc7u, 0x20613beeu, 0x15fd3bfdu, 0x03df3c00u, 0x00003c00u, 0x3b622c8cu,
    0x3b5f2c87u, 0x3b112be7u, 0x3abb2a7au, 0x3af52b3bu, 0x3b1a2d70u, 0x3adc3044u, 0x3a5f3267u, 0x39b8348au,
    0x38f23619u, 0x381837ceu, 0x366e38c8u, 0x34bc39a2u, 0x326d3a65u, 0x2fd63b05u, 0x2c233b7cu, 0x27173bc7u,
    0x20633beeu, 0x16013bfdu, 0x03e63c00u, 0x00003c00u, 0x3ae3305fu, 0x3ae2305du, 0x3ac33024u, 0x3a802f5cu,
    0x3a4e2ea6u, 0x3a632f45u, 0x3a6d30cfu, 0x3a2732bcu, 0x399b34a4u, 0x38e23628u, 0x381037d7u, 0x366638cau,
    0x34b839a2u, 0x32693a65u, 0x2fd43b05u, 0x2c233b7bu, 0x271b3bc7u, 0x206c3beeu, 0x16193bfdu, 0x04183c00u,
    0x00013c00u, 0x3a3f32f8u, 0x3a3f32f7u, 0x3a3232cdu, 0x3a10326bu, 0x39dd31e7u, 0x39b931a6u, 0x39b33223u,
    0x399d338cu, 0x394834e3u, 0x38b4364eu, 0x37ed37ecu, 0x364a38cfu, 0x34ab39a4u, 0x325f3a64u, 0x2fcf3b03u,
    0x2c253b79u, 0x272a3bc5u, 0x207b3bedu, 0x16453bfcu, 0x046d3bffu, 0x00033bffu, 0x398634f0u, 0x398634f0u,
    0x398034e1u, 0x396e34bcu, 0x394e3481u, 0x39263447u, 0x3903343du, 0x38e73496u, 0x38b63564u, 0x3853369au,
    0x3779380au, 0x360b38d9u, 0x348b39a6u, 0x32433a63u, 0x2fbf3b00u, 0x2c263b76u, 0x27413bc2u, 0x20a03bebu,
    0x16c23bfbu, 0x061a3bffu, 0x000a3bfeu, 0x38c63672u, 0x38c63672u, 0x38c23668u, 0x38b7364du, 0x38a33620u,
    0x388535e8u, 0x386035bfu, 0x383835cfu, 0x380a3640u, 0x378b371eu, 0x36b4382du, 0x359438e7u, 0x344b39a8u,
    0x32093a5du, 0x2f973af8u, 0x2c233b6du, 0x27603bbbu, 0x20d73be5u, 0x17953bf7u, 0x08003bfbu, 0x00173bfcu,
    0x380937edu, 0x380937ecu, 0x380637e5u, 0x37ff37d1u, 0x37e337b0u, 0x37b63782u, 0x37783754u, 0x372b3741u,
    0x36ce376au, 0x365937ecu, 0x35bb3867u, 0x34e538feu, 0x33c339a9u, 0x319d3a52u, 0x2f413ae7u, 0x2c103b5cu,
    0x27793bacu, 0x21243bd9u, 0x185f3beeu, 0x0a1c3bf5u, 0x00343bf7u, 0x36b238a6u, 0x36b238a6u, 0x36ae38a3u,
    0x36a3389cu, 0x368f388fu, 0x366c387du, 0x363a3869u, 0x35f73859u, 0x35a33859u, 0x353c3876u, 0x34bc38bbu,
    0x341a3926u, 0x32ad39aeu, 0x30fd3a42u, 0x2ead3acdu, 0x2bc33b3fu, 0x27773b92u, 0x21763bc4u, 0x19223bddu,
    0x0c7a3be8u, 0x00613becu, 0x35783943u, 0x35783943u, 0x35753941u, 0x356c393bu, 0x355b3930u, 0x353f3922u,
    0x35163910u, 0x34de38ffu, 0x349638f6u, 0x343d38fdu, 0x33a7391eu, 0x32a9395fu, 0x318139bfu, 0x30393a32u,
    0x2ddd3aa9u, 0x2b1d3b14u, 0x27373b68u, 0x21a93ba1u, 0x19f93bc0u, 0x0e5b3bd1u, 0x00a73bd9u, 0x346a39cbu,
    0x346a39cbu, 0x346739c8u, 0x345f39c2u, 0x345139b9u, 0x343939acu, 0x3417399cu, 0x33d0398au, 0x3358397cu,
    0x32c53976u, 0x32153980u, 0x314b39a0u, 0x306739d9u, 0x2edf3a28u, 0x2ce93a83u, 0x2a383adfu, 0x26ab3b2eu,
    0x21a43b6au, 0x1aa73b91u, 0x103e3ba9u, 0x01063bb8u, 0x33113a3bu, 0x33113a3bu, 0x330c3a38u, 0x32fe3a33u,
    0x32e53a29u, 0x32bc3a1cu, 0x32823a0bu, 0x323339f9u, 0x31cf39e7u, 0x315539d9u, 0x30c639d4u, 0x302439dcu,
    0x2ee539f6u, 0x2d6e3a23u, 0x2beb3a5eu, 0x29303aa2u, 0x25db3ae5u, 0x21543b1fu, 0x1aff3b4bu, 0x11373b6bu,
    0x017d3b82u, 0x31a33a97u, 0x31a33a97u, 0x319e3a93u, 0x31923a8du, 0x317b3a82u, 0x31583a73u, 0x31263a61u,
    0x30e33a4cu, 0x308f3a37u, 0x302b3a22u, 0x2f6d3a12u, 0x2e6b3a0au, 0x2d553a0cu, 0x2c363a1du, 0x2a353a3bu,
    0x282b3a64u, 0x24e63a93u, 0x20c13ac2u, 0x1ade3aedu, 0x11e13b11u, 0x02003b2eu, 0x30813adfu, 0x30813adfu,
    0x307c3adbu, 0x30713ad3u, 0x305d3ac7u, 0x303e3ab5u, 0x30123aa0u, 0x2fb13a87u, 0x2f243a6du, 0x2e7d3a52u,
    0x2dbf3a38u, 0x2cf03a23u, 0x2c163a14u, 0x2a713a0eu, 0x28c73a13u, 0x26823a22u, 0x23e23a3au, 0x20063a58u,
    0x1a4c3a78u, 0x12183a99u, 0x027f3ab8u, 0x2f3e3b18u, 0x2f3d3b17u, 0x2f343b13u, 0x2f203b09u, 0x2efa3afau,
    0x2ec23ae5u, 0x2e753acbu, 0x2e123aaeu, 0x2d9a3a8du, 0x2d0d3a6au, 0x2c723a48u, 0x2b943a27u, 0x2a3c3a0au,
    0x28e539f2u, 0x274239e2u, 0x24fb39d9u, 0x222739dau, 0x1e8539e2u, 0x197039f2u, 0x11d63a06u, 0x02e23a1fu,
    0x2de23b43u, 0x2de23b43u, 0x2dd93b3du, 0x2dc53b32u, 0x2da23b1fu, 0x2d6e3b06u, 0x2d2a3ae7u, 0x2cd23ac3u,
    0x2c6a3a9au, 0x2be73a6fu, 0x2ae33a43u, 0x29d33a17u, 0x28c039edu, 0x276939c6u, 0x257939a4u, 0x23863987u,
    0x20b33972u, 0x1d1b3964u, 0x1878395eu, 0x1138395fu, 0x03183968u, 0x2cda3b64u, 0x2cda3b63u, 0x2cd13b5du,
    0x2cbd3b4fu, 0x2c9c3b39u, 0x2c6b3b1bu, 0x2c2c3af5u, 0x2bba3acau, 0x2b043a99u, 0x2a393a64u, 0x295e3a2eu,
    0x287e39f6u, 0x274139bfu, 0x259b398au, 0x241d3958u, 0x21a3392au, 0x1f113901u, 0x1bcd38deu, 0x171038c2u,
    0x106938adu, 0x031938a1u, 0x2c123b7cu, 0x2c123b7cu, 0x2c093b74u, 0x2bea3b64u, 0x2ba83b4au, 0x2b4b3b26u,
    0x2ad53af9u, 0x2a453ac5u, 0x29a23a8bu, 0x28f03a4cu, 0x28363a0au, 0x26f839c6u, 0x258e3982u, 0x243f393fu,
    0x222b38ffu, 0x203338c1u, 0x1d433888u, 0x19da3853u, 0x156b3824u, 0x0f2037f5u, 0x02ea37afu, 0x2af83b8fu,
    0x2af73b8fu, 0x2ae43b85u, 0x2abb3b72u, 0x2a793b53u, 0x2a1f3b29u, 0x29ae3af5u, 0x29283ab8u, 0x28943a73u,
    0x27ed3a29u, 0x26ab39dbu, 0x2570398au, 0x2447393au, 0x227438eau, 0x20a1389cu, 0x1e3f3851u, 0x1bc8380au,
    0x1856378du, 0x14133711u, 0x0d90369eu, 0x02983636u, 0x2a163b9du, 0x2a153b9cu, 0x2a013b92u, 0x29d63b7bu,
    0x29933b58u, 0x29393b27u, 0x28cb3aeau, 0x284d3aa3u, 0x27883a53u, 0x266d39fdu, 0x255339a3u, 0x24463946u,
    0x229e38e9u, 0x20eb388du, 0x1ef63833u, 0x1ca437bau, 0x19bb3716u, 0x1660367bu, 0x120935eau, 0x0c3d3564u,
    0x023434e9u,
);
const CONTINUUM_ISO_DFG_AVG = array<vec2f, 21>(
    vec2f(0.951427, 0.048541),
    vec2f(0.951430, 0.048532),
    vec2f(0.951430, 0.048532),
    vec2f(0.951476, 0.048452),
    vec2f(0.951565, 0.048142),
    vec2f(0.951315, 0.047366),
    vec2f(0.951270, 0.045863),
    vec2f(0.949875, 0.043441),
    vec2f(0.946598, 0.040044),
    vec2f(0.939953, 0.035842),
    vec2f(0.928475, 0.031119),
    vec2f(0.910224, 0.026254),
    vec2f(0.883649, 0.021572),
    vec2f(0.847740, 0.017335),
    vec2f(0.801964, 0.013673),
    vec2f(0.746888, 0.010633),
    vec2f(0.683918, 0.008188),
    vec2f(0.615479, 0.006268),
    vec2f(0.544496, 0.004785),
    vec2f(0.474057, 0.003655),
    vec2f(0.406927, 0.002798),
);

// Invert the grid only to locate the cell. Interpolate in physical mu and r
// so the directional integral agrees with the tabulated hemisphere average.
fn continuum_dfg_row(r: f32) -> vec2f {
    let rough = saturate(r);
    let j = min(floor(20.0 * pow(rough, 2.0 / 3.0)), 19.0);
    let y = vec2f(j, j + 1.0) / 20.0;
    let knots = y * sqrt(y);
    return vec2f(j, saturate((rough - knots.x) / (knots.y - knots.x)));
}

fn continuum_iso_dfg(mu: f32, r: f32) -> vec2f {
    let cosine = clamp(mu, 1e-4, 1.0);
    let i = min(floor(20.0 * pow(cosine, 1.0 / 3.0)), 19.0);
    let t = vec2f(i, i + 1.0) / 20.0;
    let knots = max(t * t * t, vec2f(1e-4));
    let w = saturate((cosine - knots.x) / (knots.y - knots.x));
    let row = continuum_dfg_row(r);
    let k = 21u * u32(row.x) + u32(i);
    let lo = mix(continuum_unpack_half2(CONTINUUM_ISO_DFG_PACKED[k]),
                 continuum_unpack_half2(CONTINUUM_ISO_DFG_PACKED[k + 1u]), w);
    let hi = mix(continuum_unpack_half2(CONTINUUM_ISO_DFG_PACKED[k + 21u]),
                 continuum_unpack_half2(CONTINUUM_ISO_DFG_PACKED[k + 22u]), w);
    return mix(lo, hi, row.y);
}

fn continuum_iso_dfg_avg(r: f32) -> vec2f {
    let row = continuum_dfg_row(r);
    let j = u32(row.x);
    return mix(CONTINUUM_ISO_DFG_AVG[j], CONTINUUM_ISO_DFG_AVG[j + 1u], row.y);
}

// Evaluate the three DFG integrals once for both the missing specular
// energy and the light transmitted through the interface in each direction.
struct continuum_ggx_terms { spec_ms: vec3f, trans_d: vec3f }

fn continuum_ggx_energy(nv: f32, nl: f32, r: f32, f0_c: vec3f) -> continuum_ggx_terms {
    let dfg_v = continuum_iso_dfg(nv, r);
    let dfg_l = continuum_iso_dfg(nl, r);
    let dfg_a = continuum_iso_dfg_avg(r);
    let e_v = saturate(dfg_v.x + dfg_v.y);
    let e_l = saturate(dfg_l.x + dfg_l.y);
    let e_avg = saturate(dfg_a.x + dfg_a.y);
    let f_avg = (vec3f(1.0) + 20.0 * f0_c) * (1.0 / 21.0);
    let lost = 1.0 - e_avg;
    var f_ms = vec3f(0.0);
    var spec_ms = vec3f(0.0);
    if lost > 1e-6 {
        f_ms = (f_avg * f_avg * e_avg) / max(vec3f(1.0) - f_avg * lost, vec3f(1e-6));
        spec_ms = f_ms * (((1.0 - e_v) * (1.0 - e_l)) / (3.14159265359 * lost));
    }

    // Kelemen–Szirmay-Kalos normalization after both orders of reflection.
    let r_spec_v = saturate(f0_c * dfg_v.x + dfg_v.y + f_ms * (1.0 - e_v));
    let r_spec_l = saturate(f0_c * dfg_l.x + dfg_l.y + f_ms * (1.0 - e_l));
    let r_spec_avg = saturate(f0_c * dfg_a.x + dfg_a.y + f_ms * lost);
    let denom = vec3f(1.0) - r_spec_avg;
    let trans_d = select(vec3f(0.0), ((vec3f(1.0) - r_spec_v) * (vec3f(1.0) - r_spec_l))
                         / max(denom, vec3f(1e-5)), denom > vec3f(1e-5));
    return continuum_ggx_terms(spec_ms, trans_d);
}

fn continuum_smooth_ggx_kc(v: vec3f, l: vec3f, r: f32, f0: vec3f) -> vec3f {
    if min(v.z, l.z) <= 0.0 { return vec3f(0); }
    let f0_c = saturate(f0);
    let energy = continuum_ggx_energy(v.z, l.z, r, f0_c);
    return continuum_smooth_ggx_lobe(v, l, r, f0_c) + energy.spec_ms;
}

fn continuum_fast_far_brdf(v: vec3f, l: vec3f, albedo: vec3f, r: f32, f0: vec3f) -> vec3f {
    if min(v.z, l.z) <= 0.0 { return vec3f(0); }
    let f0_c = saturate(f0);
    let energy = continuum_ggx_energy(v.z, l.z, r, f0_c);
    let spec = continuum_smooth_ggx_lobe(v, l, r, f0_c) + energy.spec_ms;
    let diff = albedo * energy.trans_d / 3.14159265359;
    return diff + spec;
}
