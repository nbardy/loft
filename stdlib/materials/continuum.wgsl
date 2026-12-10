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

fn continuum_reconstruct_moments(t: ContinuumTexel) -> ContinuumMoments {
    let mu = t.slope_height_r4.xy;
    // A single stored uv entry represents both symmetric off-diagonal entries.
    var c = t.second_mask.xyz - mu.xxy * mu.xyy;
    let mid = 0.5 * (c.x + c.z);
    let delta = vec2f(0.5 * (c.x - c.z), c.y);
    let radius = length(delta);
    if mid <= -radius {
        c = vec3f(0);
    } else if mid < radius {
        // Project onto the positive eigenspace, retaining its eigenvalue.
        let half_lambda = 0.5 * (mid + radius);
        let d = delta / radius;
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
    let r_eff = pow(max(t.slope_height_r4.w + 0.5 * (c.x + c.z), 1e-6), 0.25);
    return ContinuumMoments(mu, c, r_eff, normalize(vec3f(-mu, 1)));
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
    let f = mix(f0, vec3f(1), pow(saturate(1.0-dot(v,h)), 5.0));
    return f * (a2 * vis / (3.14159265359 * d*d));
}
fn continuum_fast_far_brdf(v: vec3f, l: vec3f, albedo: vec3f, r: f32, f0: vec3f) -> vec3f {
    if min(v.z, l.z) <= 0.0 { return vec3f(0); }
    return albedo * (1.0-f0) / 3.14159265359 + continuum_smooth_ggx_lobe(v,l,r,f0);
}
