// SPDX-License-Identifier: Apache-2.0
// Reciprocal Holographic Radiance Cascades (R-HRC) — 2D/2.5D Global Illumination.
// Exact adjoint/transpose Crofton-measure solver after Orion Reed (2025/2026):
//   - Analytic Gauss-Legendre Crofton cone measure (exact to f32 precision, no cones.bin)
//   - Configurable 3-tap tent filter (0.125, 0.75, 0.125) vs plain HRC binary spokes
//   - Continuous Beer-Lambert participating media with Taylor-safe extinction & g(x)
//   - Strictly reciprocal & PSD multi-bounce diffuse GI via RhrcSurface / rhrc_bounce
//   - Row-major pixel layout: index = y * N + x  (x in [0, N), y in [0, N))
//   - Max 6 storage buffers per compute pass (<= 8 WebGPU limit).

const RHRC_N: i32 = {{N}};
const RHRC_ROWS: i32 = {{N}} + 1;
// Optimal Chebyshev linear chord fit c0 + (c1 - c0) * |tan(theta)| to sec(theta) on [-pi/4, pi/4].
const RHRC_CHORD: vec2f = vec2f(0.96043387, 1.3582586);
const RHRC_PI: f32 = 3.14159265;
const RHRC_TWO_PI: f32 = 6.2831853;

struct RhrcRay { F: vec3f, B: vec3f, T: f32 }
struct RhrcAdjoint { g: vec3f, h: vec3f }
struct RhrcHalf { radiance: vec3f, T: f32, slope: f32 }

// Group 1: read-only storage bindings (only entry-point-referenced bindings are active per pass).
@group(1) @binding(0) var<storage, read> {{SCENE_RD}}: array<vec4f>;
@group(1) @binding(1) var<storage, read> {{LEAVES_RD}}: array<vec2u>;
@group(1) @binding(2) var<storage, read> {{KEPT_RD}}: array<vec2u>;
@group(1) @binding(3) var<storage, read> {{CONES_RD}}: array<f32>;
@group(1) @binding(4) var<storage, read> {{IN_BUF}}: array<u32>;
@group(1) @binding(5) var<storage, read> {{FLUENCE_RD}}: array<vec4f>;
@group(1) @binding(6) var<storage, read> {{SURF_RD}}: array<vec4f>;
@group(1) @binding(7) var<storage, read> RhrcEmit: array<vec4f>;
@group(1) @binding(8) var<storage, read> RhrcAlbedo: array<vec4f>;

// Group 2: read_write storage bindings.
@group(2) @binding(0) var<storage, read_write> {{SCENE_WR}}: array<vec4f>;
@group(2) @binding(1) var<storage, read_write> {{LEAVES_WR}}: array<vec2u>;
@group(2) @binding(2) var<storage, read_write> {{KEPT_WR}}: array<vec2u>;
@group(2) @binding(3) var<storage, read_write> {{CONES_WR}}: array<f32>;
@group(2) @binding(4) var<storage, read_write> {{OUT_BUF}}: array<u32>;
@group(2) @binding(5) var<storage, read_write> {{FLUENCE_WR}}: array<vec4f>;
@group(2) @binding(6) var<storage, read_write> {{SURF_WR}}: array<vec4f>;

// Shared workgroup table for exact Crofton cone weight build (<= 1031 floats = 4.1 KiB).
var<workgroup> rhrc_wg_cones: array<f32, 1032>;

// Portable IEEE-754 binary16 codec (round-to-nearest-even + subnormals, no SHADER_FLOAT16_IN_FLOAT32 required).
fn rhrc_f32_to_f16(x: f32) -> u32 {
    let bits = bitcast<u32>(clamp(x, 0.0, 65000.0));
    let mag = bits & 0x7fffffffu;
    if (mag < 0x38800000u) {
        if (mag <= 0x33000000u) { return 0u; }
        let shift = 126u - (mag >> 23u);
        let mant = (mag & 0x7fffffu) | 0x800000u;
        let bias = (1u << (shift - 1u)) - 1u;
        return (mant + bias + ((mant >> shift) & 1u)) >> shift;
    }
    let rounded = mag + 0xfffu + ((mag >> 13u) & 1u);
    return (rounded - 0x38000000u) >> 13u;
}

fn rhrc_f16_to_f32(h: u32) -> f32 {
    let mag = h & 0x7fffu;
    if (mag < 0x400u) { return f32(mag) * (1.0 / 16777216.0); }
    return bitcast<f32>((mag << 13u) + 0x38000000u);
}

fn rhrc_pack_f16x2(v: vec2f) -> u32 {
    return rhrc_f32_to_f16(v.x) | (rhrc_f32_to_f16(v.y) << 16u);
}

fn rhrc_unpack_f16x2(w: u32) -> vec2f {
    return vec2f(rhrc_f16_to_f32(w & 0xffffu), rhrc_f16_to_f32(w >> 16u));
}

fn rhrc_unpack_word(w: vec2u) -> vec4f {
    return vec4f(rhrc_unpack_f16x2(w.x), rhrc_unpack_f16x2(w.y));
}

fn rhrc_pack_word(v: vec4f) -> vec2u {
    return vec2u(rhrc_pack_f16x2(v.xy), rhrc_pack_f16x2(v.zw));
}

fn rhrc_get_adjoint(i: i32) -> RhrcAdjoint {
    let j = u32(3 * i);
    let a = rhrc_unpack_f16x2({{IN_BUF}}[j]);
    let b = rhrc_unpack_f16x2({{IN_BUF}}[j + 1u]);
    let c = rhrc_unpack_f16x2({{IN_BUF}}[j + 2u]);
    return RhrcAdjoint(vec3f(a, b.x), vec3f(b.y, c));
}

fn rhrc_set_adjoint(i: i32, v: RhrcAdjoint) {
    let j = u32(3 * i);
    {{OUT_BUF}}[j] = rhrc_pack_f16x2(v.g.xy);
    {{OUT_BUF}}[j + 1u] = rhrc_pack_f16x2(vec2f(v.g.z, v.h.x));
    {{OUT_BUF}}[j + 2u] = rhrc_pack_f16x2(v.h.yz);
}

fn rhrc_wrap(row: i32) -> i32 {
    return (row + 2 * RHRC_ROWS) % RHRC_ROWS;
}

fn rhrc_slot(length: i32, block: i32, rise: i32, row: i32) -> i32 {
    return (block * (2 * length + 1) + rise + length) * RHRC_ROWS + row;
}

fn rhrc_level_count(length: i32) -> u32 {
    return u32((RHRC_N / length) * (2 * length + 1) * RHRC_ROWS);
}

fn rhrc_len_from_groups(gx: u32) -> i32 {
    var l = 2;
    loop {
        if ((rhrc_level_count(l) + 255u) / 256u == gx || l >= RHRC_N / 2) { break; }
        l *= 2;
    }
    return l;
}

// Closed-form offset of cascade level `length` (L = 2, 4, ..., N/2) inside packed RhrcKept.
fn rhrc_kept_offset(length: i32) -> i32 {
    let k = i32(firstTrailingBit(u32(length)));
    return (RHRC_N * (2 * k - 1) - 2 * (RHRC_N / length)) * RHRC_ROWS;
}

// Base index of level `length` (L = 1, 2, ..., N) inside RhrcCones.
fn rhrc_cone_base(length: i32) -> i32 {
    return 2 * length - 2 + i32(firstTrailingBit(u32(length)));
}

fn rhrc_cone(length: i32, rise: i32) -> f32 {
    return {{CONES_RD}}[u32(rhrc_cone_base(length) + rise + length)];
}

// Exact R-HRC prolongation/restriction weight (tent = false: binary HRC; tent = true: 1/8, 3/4, 1/8).
fn rhrc_weight(length: i32, rise: i32, bend: i32, tent_on: bool) -> f32 {
    if (abs(rise) > length || ((rise - bend) & 1) != 0) { return 0.0; }
    let tented = tent_on && abs(rise) >= 2 && abs(rise) <= length - 2;
    let k = abs(bend);
    if (k == 0) { return select(1.0, 0.75, tented); }
    if (k == 1) { return 0.5; }
    return select(0.0, 0.125, k == 2 && tented);
}

fn rhrc_material(column: i32, row: i32, orient: i32) -> vec4f {
    let idx = select(row * RHRC_N + column, column * RHRC_N + row, orient == 0);
    return {{SCENE_RD}}[u32(idx)];
}

// Beer-Lambert optical extinction -ln(1 - opacity) with 6-term Taylor series for small opacity.
fn rhrc_extinction(opacity: f32) -> f32 {
    let o = clamp(opacity, 0.0, 0.999999);
    if (o < 0.05) {
        return o * (1.0 + o * (1.0 / 2.0 + o * (1.0 / 3.0 + o * (1.0 / 4.0 + o * (1.0 / 5.0 + o / 6.0)))));
    }
    return -log(1.0 - o);
}

fn rhrc_pixel_half(column: i32, chord: i32, row: i32, orient: i32) -> RhrcHalf {
    let p = rhrc_material(column, row, orient);
    if (p.w >= 1.0) { return RhrcHalf(p.xyz, 0.0, 0.0); }
    let l = 0.5 * RHRC_CHORD[chord];
    let x = rhrc_extinction(p.w) * l;
    let T = exp(-x);
    var g = (1.0 - T) / max(x, 1e-8);
    if (x < 0.1) {
        g = 1.0 - x / 2.0 * (1.0 - x / 3.0 * (1.0 - x / 4.0 * (1.0 - x / 5.0 * (1.0 - x / 6.0))));
    }
    return RhrcHalf(p.xyz * (x * g), T, l * g);
}

fn rhrc_load_half(column: i32, chord: i32, row: i32) -> RhrcHalf {
    if (row == RHRC_N) { return RhrcHalf(vec3f(0.0), 0.0, 0.0); }
    let v = rhrc_unpack_word({{LEAVES_RD}}[u32((chord * RHRC_N + column) * RHRC_N + row)]);
    return RhrcHalf(v.xyz, v.w, 0.0);
}

// Porter-Duff two-sided ray composition (forward F, backward B, transmittance T).
fn rhrc_over(p: RhrcRay, q: RhrcRay) -> RhrcRay {
    return RhrcRay(q.F + q.T * p.F, p.B + p.T * q.B, p.T * q.T);
}

fn rhrc_leaf_ray(column: i32, rise: i32, row: i32) -> RhrcRay {
    let p = rhrc_load_half(column, abs(rise), row);
    let q = rhrc_load_half(column, abs(rise), rhrc_wrap(row + rise));
    return rhrc_over(RhrcRay(p.radiance, p.radiance, p.T), RhrcRay(q.radiance, q.radiance, q.T));
}

// 8-point Gauss-Legendre quadrature for Crofton measure bin `rise` in [-N, N] at top level N.
fn rhrc_crofton_half_gl8(n_f: f32, edge_rise: f32, sign_slope: f32, theta_a: f32, theta_b: f32) -> f32 {
    const GL_X = array<f32, 8>(
        -0.9602898565, -0.7966664774, -0.5255324099, -0.1834346425,
         0.1834346425,  0.5255324099,  0.7966664774,  0.9602898565
    );
    const GL_W = array<f32, 8>(
         0.1012285363,  0.2223810345,  0.3137066459,  0.3626837834,
         0.3626837834,  0.3137066459,  0.2223810345,  0.1012285363
    );
    let mid = 0.5 * (theta_a + theta_b);
    let hw = 0.5 * (theta_b - theta_a);
    var acc = 0.0;
    for (var q = 0; q < 8; q++) {
        let theta = mid + hw * GL_X[q];
        let slope = tan(theta);
        let hat = sign_slope * (n_f * slope - edge_rise);
        let chord = RHRC_CHORD.x + (RHRC_CHORD.y - RHRC_CHORD.x) * abs(slope);
        acc += GL_W[q] * (hat / chord);
    }
    return hw * acc;
}

fn rhrc_crofton_bin(n: i32, rise: i32) -> f32 {
    let n_f = f32(n);
    let r_f = f32(rise);
    let th_m = atan(r_f / n_f);
    var total = 0.0;
    if (rise > -n) {
        let th_l = atan((r_f - 1.0) / n_f);
        total += rhrc_crofton_half_gl8(n_f, r_f - 1.0, 1.0, th_l, th_m);
    }
    if (rise < n) {
        let th_r = atan((r_f + 1.0) / n_f);
        total += rhrc_crofton_half_gl8(n_f, r_f + 1.0, -1.0, th_m, th_r);
    }
    return total;
}

// Pass 0: build exact Crofton cone weights for levels 1..N in a single workgroup.
@compute @workgroup_size(256)
fn rhrc_build_cones(@builtin(local_invocation_id) lid: vec3u) {
    let tent_on = {{TENT}}() > 0.5;
    let top_count = u32(2 * RHRC_N + 1);
    let top_base = u32(rhrc_cone_base(RHRC_N));
    for (var k = lid.x; k < top_count; k += 256u) {
        rhrc_wg_cones[top_base + k] = 2.0 * rhrc_crofton_bin(RHRC_N, i32(k) - RHRC_N);
    }
    workgroupBarrier();

    var len = RHRC_N;
    loop {
        if (len <= 1) { break; }
        let half_len = len / 2;
        let child_count = u32(2 * half_len + 1);
        let parent_base = u32(rhrc_cone_base(len));
        let child_base = u32(rhrc_cone_base(half_len));
        for (var idx = lid.x; idx < child_count; idx += 256u) {
            let rise_c = i32(idx) - half_len;
            var acc = 0.0;
            for (var bend = -2; bend <= 2; bend++) {
                let r = 2 * rise_c + bend;
                let w = rhrc_weight(len, r, bend, tent_on);
                if (w != 0.0) {
                    acc += w * rhrc_wg_cones[parent_base + u32(r + len)];
                }
            }
            rhrc_wg_cones[child_base + idx] = acc;
        }
        workgroupBarrier();
        len = half_len;
    }

    let total_cones = top_base + top_count;
    for (var i = lid.x; i < total_cones; i += 256u) {
        {{CONES_WR}}[i] = rhrc_wg_cones[i];
    }
}

// Pass 1 (per orientation): precompute half-chord Beer-Lambert leaves for chord in {0, 1}.
fn rhrc_leaf_impl(i: u32, orient: i32) {
    if (i >= u32(2 * RHRC_N * RHRC_N)) { return; }
    let row = i32(i) % RHRC_N;
    let column = (i32(i) / RHRC_N) % RHRC_N;
    let chord = i32(i) / (RHRC_N * RHRC_N);
    let h = rhrc_pixel_half(column, chord, row, orient);
    {{LEAVES_WR}}[i] = rhrc_pack_word(vec4f(h.radiance, h.T));
}

@compute @workgroup_size(256)
fn rhrc_leaf_0(@builtin(global_invocation_id) gid: vec3u) { rhrc_leaf_impl(gid.x, 0); }

@compute @workgroup_size(256)
fn rhrc_leaf_1(@builtin(global_invocation_id) gid: vec3u) { rhrc_leaf_impl(gid.x, 1); }

// Pass 2a (per orientation, L = 2): upward merge directly from leaf rays.
@compute @workgroup_size(256)
fn rhrc_up_leaf(@builtin(global_invocation_id) gid: vec3u) {
    let i = gid.x;
    if (i >= rhrc_level_count(2)) { return; }
    let tent_on = {{TENT}}() > 0.5;
    let length = 2;
    let row = i32(i) % RHRC_ROWS;
    let rest = i32(i) / RHRC_ROWS;
    let rise = rest % 5 - 2;
    let block = rest / 5;
    var sum = RhrcRay(vec3f(0.0), vec3f(0.0), 0.0);
    for (var bend = -2; bend <= 2; bend++) {
        let w = rhrc_weight(length, rise, bend, tent_on);
        if (w == 0.0) { continue; }
        let a = (rise - bend) / 2;
        let r = rhrc_over(
            rhrc_leaf_ray(2 * block, a, row),
            rhrc_leaf_ray(2 * block + 1, rise - a, rhrc_wrap(row + a))
        );
        sum = RhrcRay(sum.F + w * r.F, sum.B + w * r.B, sum.T + w * r.T);
    }
    let first = (block & 1) == 0;
    {{KEPT_WR}}[u32(rhrc_kept_offset(length) + i32(i))] = rhrc_pack_word(vec4f(select(sum.B, sum.F, first), sum.T));
    let other_w = rhrc_pack_word(vec4f(select(sum.F, sum.B, first), 0.0));
    {{OUT_BUF}}[i * 2u] = other_w.x;
    {{OUT_BUF}}[i * 2u + 1u] = other_w.y;
}

fn rhrc_child_kept(h: i32, block: i32, rise: i32, row: i32) -> RhrcRay {
    let idx = rhrc_slot(h, block, rise, row);
    let k = rhrc_unpack_word({{KEPT_WR}}[u32(rhrc_kept_offset(h) + idx)]);
    let oi = u32(idx) * 2u;
    let other = rhrc_unpack_word(vec2u({{IN_BUF}}[oi], {{IN_BUF}}[oi + 1u])).xyz;
    if ((block & 1) == 0) { return RhrcRay(k.xyz, other, k.w); }
    return RhrcRay(other, k.xyz, k.w);
}

// Pass 2b (per orientation, L = 4 .. N/4): upward merge between cascade levels.
@compute @workgroup_size(256)
fn rhrc_up(@builtin(global_invocation_id) gid: vec3u, @builtin(num_workgroups) nwg: vec3u) {
    let i = gid.x;
    let length = rhrc_len_from_groups(nwg.x);
    if (i >= rhrc_level_count(length)) { return; }
    let tent_on = {{TENT}}() > 0.5;
    let h = length / 2;
    let row = i32(i) % RHRC_ROWS;
    let rest = i32(i) / RHRC_ROWS;
    let rise = rest % (2 * length + 1) - length;
    let block = rest / (2 * length + 1);
    var sum = RhrcRay(vec3f(0.0), vec3f(0.0), 0.0);
    for (var bend = -2; bend <= 2; bend++) {
        let w = rhrc_weight(length, rise, bend, tent_on);
        if (w == 0.0) { continue; }
        let a = (rise - bend) / 2;
        let r = rhrc_over(
            rhrc_child_kept(h, 2 * block, a, row),
            rhrc_child_kept(h, 2 * block + 1, rise - a, rhrc_wrap(row + a))
        );
        sum = RhrcRay(sum.F + w * r.F, sum.B + w * r.B, sum.T + w * r.T);
    }
    let first = (block & 1) == 0;
    {{KEPT_WR}}[u32(rhrc_kept_offset(length) + i32(i))] = rhrc_pack_word(vec4f(select(sum.B, sum.F, first), sum.T));
    let other_w = rhrc_pack_word(vec4f(select(sum.F, sum.B, first), 0.0));
    {{OUT_BUF}}[i * 2u] = other_w.x;
    {{OUT_BUF}}[i * 2u + 1u] = other_w.y;
}

// Pass 2c (per orientation, L = N/2): top-level upward merge (does not write Other).
@compute @workgroup_size(256)
fn rhrc_up_top(@builtin(global_invocation_id) gid: vec3u) {
    let i = gid.x;
    let length = RHRC_N / 2;
    if (i >= rhrc_level_count(length)) { return; }
    let tent_on = {{TENT}}() > 0.5;
    let h = length / 2;
    let row = i32(i) % RHRC_ROWS;
    let rest = i32(i) / RHRC_ROWS;
    let rise = rest % (2 * length + 1) - length;
    let block = rest / (2 * length + 1);
    var sum = RhrcRay(vec3f(0.0), vec3f(0.0), 0.0);
    for (var bend = -2; bend <= 2; bend++) {
        let w = rhrc_weight(length, rise, bend, tent_on);
        if (w == 0.0) { continue; }
        let a = (rise - bend) / 2;
        let r = rhrc_over(
            rhrc_child_kept(h, 2 * block, a, row),
            rhrc_child_kept(h, 2 * block + 1, rise - a, rhrc_wrap(row + a))
        );
        sum = RhrcRay(sum.F + w * r.F, sum.B + w * r.B, sum.T + w * r.T);
    }
    let first = (block & 1) == 0;
    {{KEPT_WR}}[u32(rhrc_kept_offset(length) + i32(i))] = rhrc_pack_word(vec4f(select(sum.B, sum.F, first), sum.T));
}

fn rhrc_sibling_kept(length: i32, block: i32, rise: i32, row: i32) -> vec4f {
    return rhrc_unpack_word({{KEPT_RD}}[u32(rhrc_kept_offset(length) + rhrc_slot(length, block, rise, row))]);
}

// Pass 3a (per orientation, L = N/2): top-level adjoint downward pass (zero parent adjoint).
@compute @workgroup_size(256)
fn rhrc_down_top(@builtin(global_invocation_id) gid: vec3u) {
    let i = gid.x;
    let length = RHRC_N / 2;
    if (i >= rhrc_level_count(length)) { return; }
    let tent_on = {{TENT}}() > 0.5;
    let P = 2 * length;
    let row = i32(i) % RHRC_ROWS;
    let rest = i32(i) / RHRC_ROWS;
    let a = rest % (2 * length + 1) - length;
    let block = rest / (2 * length + 1);
    var out = RhrcAdjoint(vec3f(0.0), vec3f(0.0));
    if ((block & 1) == 0) {
        for (var bend = -2; bend <= 2; bend++) {
            let rise = 2 * a + bend;
            let w = rhrc_weight(P, rise, bend, tent_on);
            if (w == 0.0) { continue; }
            let q = rhrc_sibling_kept(length, block + 1, rise - a, rhrc_wrap(row + a));
            out.g += w * rhrc_cone(P, rise) * q.xyz;
        }
    } else {
        for (var bend = -2; bend <= 2; bend++) {
            let rise = 2 * a + bend;
            let w = rhrc_weight(P, rise, bend, tent_on);
            if (w == 0.0) { continue; }
            let start = rhrc_wrap(row - (rise - a));
            let p = rhrc_sibling_kept(length, block - 1, rise - a, start);
            out.h += w * rhrc_cone(P, rise) * p.xyz;
        }
    }
    rhrc_set_adjoint(i32(i), out);
}

// Pass 3b (per orientation, L = N/4 .. 2): adjoint downward cascade propagation.
@compute @workgroup_size(256)
fn rhrc_down(@builtin(global_invocation_id) gid: vec3u, @builtin(num_workgroups) nwg: vec3u) {
    let i = gid.x;
    let length = rhrc_len_from_groups(nwg.x);
    if (i >= rhrc_level_count(length)) { return; }
    let tent_on = {{TENT}}() > 0.5;
    let P = 2 * length;
    let row = i32(i) % RHRC_ROWS;
    let rest = i32(i) / RHRC_ROWS;
    let a = rest % (2 * length + 1) - length;
    let block = rest / (2 * length + 1);
    var out = RhrcAdjoint(vec3f(0.0), vec3f(0.0));
    if ((block & 1) == 0) {
        for (var bend = -2; bend <= 2; bend++) {
            let rise = 2 * a + bend;
            let w = rhrc_weight(P, rise, bend, tent_on);
            if (w == 0.0) { continue; }
            let q = rhrc_sibling_kept(length, block + 1, rise - a, rhrc_wrap(row + a));
            let m = rhrc_get_adjoint(rhrc_slot(P, block / 2, rise, row));
            out.g += w * (rhrc_cone(P, rise) * q.xyz + q.w * m.g);
            out.h += w * m.h;
        }
    } else {
        for (var bend = -2; bend <= 2; bend++) {
            let rise = 2 * a + bend;
            let w = rhrc_weight(P, rise, bend, tent_on);
            if (w == 0.0) { continue; }
            let start = rhrc_wrap(row - (rise - a));
            let p = rhrc_sibling_kept(length, block - 1, rise - a, start);
            let m = rhrc_get_adjoint(rhrc_slot(P, block / 2, rise, start));
            out.g += w * m.g;
            out.h += w * (rhrc_cone(P, rise) * p.xyz + p.w * m.h);
        }
    }
    rhrc_set_adjoint(i32(i), out);
}

// Pass 3c (per orientation, L = 1): leaf-level adjoint downward pass using RhrcLeaves.
@compute @workgroup_size(256)
fn rhrc_down_leaf(@builtin(global_invocation_id) gid: vec3u) {
    let i = gid.x;
    if (i >= rhrc_level_count(1)) { return; }
    let tent_on = {{TENT}}() > 0.5;
    let length = 1;
    let P = 2;
    let row = i32(i) % RHRC_ROWS;
    let rest = i32(i) / RHRC_ROWS;
    let a = rest % 3 - 1;
    let block = rest / 3;
    var out = RhrcAdjoint(vec3f(0.0), vec3f(0.0));
    if ((block & 1) == 0) {
        for (var bend = -2; bend <= 2; bend++) {
            let rise = 2 * a + bend;
            let w = rhrc_weight(P, rise, bend, tent_on);
            if (w == 0.0) { continue; }
            let lr = rhrc_leaf_ray(block + 1, rise - a, rhrc_wrap(row + a));
            let q = vec4f(lr.B, lr.T);
            let m = rhrc_get_adjoint(rhrc_slot(P, block / 2, rise, row));
            out.g += w * (rhrc_cone(P, rise) * q.xyz + q.w * m.g);
            out.h += w * m.h;
        }
    } else {
        for (var bend = -2; bend <= 2; bend++) {
            let rise = 2 * a + bend;
            let w = rhrc_weight(P, rise, bend, tent_on);
            if (w == 0.0) { continue; }
            let start = rhrc_wrap(row - (rise - a));
            let lr = rhrc_leaf_ray(block - 1, rise - a, start);
            let p = vec4f(lr.F, lr.T);
            let m = rhrc_get_adjoint(rhrc_slot(P, block / 2, rise, start));
            out.g += w * m.g;
            out.h += w * (rhrc_cone(P, rise) * p.xyz + p.w * m.h);
        }
    }
    rhrc_set_adjoint(i32(i), out);
}

// Pass 4 (per orientation): gather exact R-HRC fluence into RhrcFluence and boundary fluence into RhrcSurface.
fn rhrc_pixels_impl(i: u32, orient: i32) {
    if (i >= u32(RHRC_N * RHRC_N)) { return; }
    let column = i32(i) / RHRC_N;
    let row = i32(i) % RHRC_N;
    var sum = vec3f(0.0);
    var surf_sum = vec3f(0.0);
    var mine = array<RhrcHalf, 2>(
        rhrc_pixel_half(column, 0, row, orient),
        rhrc_pixel_half(column, 1, row, orient)
    );
    for (var a = -1; a <= 1; a++) {
        let k = {{CONES_RD}}[u32(a + 1)];
        let m = rhrc_get_adjoint(rhrc_slot(1, column, a, row));
        let next = rhrc_load_half(column, abs(a), rhrc_wrap(row + a));
        let left = k * next.radiance + next.T * m.g + m.h;
        let start = rhrc_wrap(row - a);
        let n = rhrc_get_adjoint(rhrc_slot(1, column, a, start));
        let before = rhrc_load_half(column, abs(a), start);
        let right = n.g + k * before.radiance + before.T * n.h;
        sum += (left + right) * mine[abs(a)].slope;
        // Exact incident boundary fluence on opaque walls (zero self-emission, zero wall leak):
        // sum over both orientations equals pi on a lit flat wall face and 2*pi on an isolated post.
        surf_sum += (m.h + n.g) * (0.5 * RHRC_CHORD[abs(a)]);
    }
    var own = 0.0;
    for (var chord = 0; chord < 2; chord++) {
        let k = select({{CONES_RD}}[0u] + {{CONES_RD}}[2u], {{CONES_RD}}[1u], chord == 0);
        own += k * 4.0 * (0.5 * RHRC_CHORD[chord] - mine[chord].slope);
    }
    let mat = rhrc_material(column, row, orient);
    let world = u32(select(row * RHRC_N + column, column * RHRC_N + row, orient == 0));
    var value = 0.5 * (sum + own * mat.xyz);
    var surf_val = select(value, surf_sum, mat.w >= 1.0);
    if (orient == 1) {
        value += {{FLUENCE_WR}}[world].xyz;
        surf_val += {{SURF_WR}}[world].xyz;
    }
    {{FLUENCE_WR}}[world] = vec4f(value, dot(value, vec3f(0.2126, 0.7152, 0.0722)));
    {{SURF_WR}}[world] = vec4f(surf_val, dot(surf_val, vec3f(0.2126, 0.7152, 0.0722)));
}

@compute @workgroup_size(256)
fn rhrc_pixels_0(@builtin(global_invocation_id) gid: vec3u) { rhrc_pixels_impl(gid.x, 0); }

@compute @workgroup_size(256)
fn rhrc_pixels_1(@builtin(global_invocation_id) gid: vec3u) { rhrc_pixels_impl(gid.x, 1); }

// Multi-bounce diffuse feedback pass:
//   opaque walls (opacity >= 1): RhrcScene.rgb = RhrcEmit.rgb + gain * RhrcAlbedo.rgb * RhrcSurface.rgb / PI
//   media        (opacity <  1): RhrcScene.rgb = RhrcEmit.rgb + gain * RhrcAlbedo.rgb * RhrcFluence.rgb / (2*PI)
@compute @workgroup_size(256)
fn rhrc_bounce(@builtin(global_invocation_id) gid: vec3u) {
    let i = gid.x;
    if (i >= u32(RHRC_N * RHRC_N)) { return; }
    let emit = RhrcEmit[i];
    let albedo = RhrcAlbedo[i].rgb;
    let gain = max(0.0, {{BOUNCE_GAIN}}());
    let is_wall = emit.w >= 1.0;
    let inc = select({{FLUENCE_RD}}[i].rgb, {{SURF_RD}}[i].rgb, is_wall);
    let norm = select(RHRC_TWO_PI, RHRC_PI, is_wall);
    let bounced = emit.rgb + gain * albedo * inc / norm;
    {{SCENE_WR}}[i] = vec4f(bounced, emit.w);
}
