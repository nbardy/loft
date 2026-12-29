// SPDX-License-Identifier: Apache-2.0
//@import "../noise/bcc_field.wgsl"
//@import "karst.wgsl"

// One table, 64³ through 1³, X contiguous. On load bind it as KarstSolidOut
// for the base dispatch and each successive reduction. Readers bind KarstSolid.
const KS_DIM0: u32 = 64u;
const KS_TOTAL_VOXELS: u32 = 299593u;
const KS_DEFAULT_TILE_M: f32 = 0.512;

struct KarstVoxel { w0: u32, w1: u32 }
struct KarstSolidSample {
    r: f32,             // relief in [-0.50, 1.20], before material amplitude
    g: f32,             // cavity visibility
    b: f32,             // mineral fabric
    inclusion: f32,     // quartz and calcite fill
    dissolution: f32,
    ochre: f32,
    lost_0: f32,        // unresolved tangent slope variance in base voxel units
    grad_ws: vec3f,     // gradient of r, per metre
}

@group(1) @binding(3) var<storage, read> KarstSolid: array<KarstVoxel>;
@group(2) @binding(3) var<storage, read_write> KarstSolidOut: array<KarstVoxel>;

fn ks_offset(mip: u32) -> u32 {
    let d = KS_DIM0 >> mip;
    // The remaining geometric series has floor(8*d³/7) rows.
    return KS_TOTAL_VOXELS - (8u * d * d * d) / 7u;
}

fn ks_idx(c: vec3u, mip: u32) -> u32 {
    let d = KS_DIM0 >> mip;
    let p = c & vec3u(d - 1u);
    return ks_offset(mip) + p.x + d * (p.y + d * p.z);
}

// Low bits first: R12 G10 B10 | I10 D8 ochre8 sqrt(lost_0)6.
fn ks_pack(r_norm: f32, g: f32, b: f32, inclusion: f32, d: f32, ochre: f32, lost_0: f32) -> KarstVoxel {
    let rgb = vec3u(round(saturate(vec3f(r_norm, g, b)) * vec3f(4095, 1023, 1023)));
    let rms = sqrt(max(0.0, lost_0)) / 1.5;
    let aux = vec4u(round(saturate(vec4f(inclusion, d, ochre, rms)) * vec4f(1023, 255, 255, 63)));
    return KarstVoxel(rgb.x | (rgb.y << 12u) | (rgb.z << 22u),
                      aux.x | (aux.y << 10u) | (aux.z << 18u) | (aux.w << 26u));
}

fn ks_unpack(v: KarstVoxel) -> KarstSolidSample {
    let rms = f32(v.w1 >> 26u) * (1.5 / 63.0);
    return KarstSolidSample(
        f32(v.w0 & 4095u) * (1.70 / 4095.0) - 0.50,
        f32((v.w0 >> 12u) & 1023u) / 1023.0, f32(v.w0 >> 22u) / 1023.0,
        f32(v.w1 & 1023u) / 1023.0, f32((v.w1 >> 10u) & 255u) / 255.0,
        f32((v.w1 >> 18u) & 255u) / 255.0, rms * rms, vec3f(0.0));
}

// Positions are in the unit tile. Only the seed wraps, including the -1
// neighbour, so a crystal across the boundary keeps its local distance.
fn ks_key(cell: vec3i, period: i32, seed: u32) -> u32 {
    let c = vec3u((cell + period) % vec3i(period));
    return c.x * 0x8da6b343u + c.y * 0xd8163841u + c.z * 0xcb1ab31fu + seed;
}

fn ks_random(key: u32) -> vec3f {
    let ids = vec4u(key) + vec4u(0u, 0x9e3779b9u, 0x85ebca6bu, 0u);
    return 0.5 + 0.5 * km_random(ids).xyz;
}

fn ks_corner(i: u32) -> vec3u {
    return vec3u(i & 1u, (i >> 1u) & 1u, i >> 2u);
}

fn ks_vec_noise(p: vec3f, period: i32, seed: u32) -> vec3f {
    let q = fract(p) * f32(period);
    let base = vec3i(floor(q));
    let f = fract(q);
    let t = f * f * f * (10.0 + f * (6.0 * f - 15.0));
    var sum = vec3f(0.0);
    for (var i = 0u; i < 8u; i++) {
        let c = ks_corner(i);
        let w = select(1.0 - t, t, c != vec3u(0u));
        sum += (w.x * w.y * w.z) * ks_random(ks_key(base + vec3i(c), period, seed));
    }
    return sum;
}

// Nearest distance, gap to the runner-up and two independent site attributes.
fn ks_worley3(p: vec3f, period: i32, seed: u32) -> vec4f {
    let q = fract(p) * f32(period);
    let base = vec3i(floor(q));
    var best = vec2f(16.0);
    var winner = 0u;
    for (var i = 0; i < 27; i++) {
        let c = vec3i(i % 3, (i / 3) % 3, i / 9) - 1;
        let key = ks_key(base + c, period, seed);
        let d = fract(q) - vec3f(c) - (0.135 + 0.73 * ks_random(key));
        let r2 = dot(d, d);
        if r2 < best.x {
            best = vec2f(r2, best.x);
            winner = key;
        } else {
            best.y = min(best.y, r2);
        }
    }
    let dist = sqrt(best);
    return vec4f(dist.x, dist.y - dist.x, ks_random(winner + 0x27d4eb2du).xy);
}

fn ks_deposit(id: vec3u) {
    if any(id >= vec3u(KS_DIM0)) { return; }
    let index = ks_idx(id, 0u);
    let p = (vec3f(id) + 0.5) / f32(KS_DIM0);
    let bed = ks_vec_noise(p, 4, 31u);
    let mid = ks_vec_noise(p + 0.572, 21, 83u);
    let fine = ks_vec_noise(p, 29, 193u);
    let u = p + 0.054 * (bed - 0.5) + 0.012 * (mid - 0.5) + 0.0038 * (fine - 0.5);
    let crystal = ks_worley3(u, 9, 1071u);
    let shard = ks_worley3(u + 0.006 * (mid.zyx - 0.5), 23, 641u);

    // Widen the fault to one voxel. Each unit of calcite fill displaces
    // one unit of open joint, raising R by .44381 and visibility by .64.
    let fault = 0.86 * (1.0 - smoothstep(0.004, 0.145, crystal.y));
    let split = fault * smoothstep(0.142, 0.790, crystal.w);
    let fill = split * smoothstep(0.438, 0.611, bed.z);
    let joint = split - fill;
    let cement = 1.0 - smoothstep(0.055, 0.340, shard.y);
    let d = smoothstep(0.348, 0.620, 0.56 * bed.y + 0.29 * mid.y + 0.15 * fine.y);
    let pore = (1.0 - smoothstep(0.140, 0.493, shard.x)) * smoothstep(0.680, 0.931, shard.w) * d;
    let quartz = smoothstep(0.671, 0.923, shard.z) * (1.0 - cement);
    let ev = ks_random(index + 569u);
    let fabric = 0.272 * bed.x + 0.203 * crystal.z + 0.146 * mid.x
               + 0.194 * shard.z + 0.113 * fine.z + 0.072 * ev.x;
    let inclusion = 0.56 * quartz + 0.59 * fill;
    let r = fabric - 0.35 * joint - 0.12 * cement * d - 0.54 * pore + 0.159 * inclusion;
    let g = 1.0 - 0.79 * pore - 0.64 * joint - 0.39 * cement * d;
    let b = 0.374 * shard.z + 0.219 * crystal.z + 0.165 * bed.x + 0.161 * mid.z + 0.081 * ev.y;
    let iron = smoothstep(0.18, 0.73, 1.16 * (bed.x - 0.5) - 1.58 * (mid.x - 0.5) + 0.46 * (crystal.z - 0.5));
    let ochre = 0.64 * iron + 0.54 * joint * (1.0 - d);
    KarstSolidOut[index] = ks_pack((r + 0.50) / 1.70, g, b, inclusion, d, ochre, 0.0);
}

// Dispatch either base entry at (16,16,16), then m1..m6 at (512,64,8,1,1,1)
// X workgroups respectively. Each pass reads a disjoint, completed level.
@compute @workgroup_size(4, 4, 4) fn ks_bake_cs(@builtin(global_invocation_id) id: vec3u) { ks_deposit(id); }
@compute @workgroup_size(4, 4, 4) fn ks_bake_l0(@builtin(global_invocation_id) id: vec3u) { ks_deposit(id); }

fn ks_variance(d: vec4f) -> f32 {
    let residual = d - dot(d, vec4f(0.25));
    return 0.25 * dot(residual, residual);
}

fn ks_reduce(index: u32, mip: u32) {
    let dim = KS_DIM0 >> mip;
    if index >= dim * dim * dim { return; }
    let base = 2u * vec3u(index % dim, (index / dim) % dim, index / (dim * dim));
    let src = mip - 1u;
    var r: array<f32, 8>;
    var sum = vec4f(0.0);
    var aux = vec3f(0.0);
    for (var i = 0u; i < 8u; i++) {
        let s = ks_unpack(KarstSolidOut[ks_idx(base + ks_corner(i), src)]);
        r[i] = s.r;
        sum += vec4f(s.r, s.g, s.b, s.inclusion);
        aux += vec3f(s.dissolution, s.ochre, s.lost_0);
    }

    // Remove the mean of the four parallel edges on each axis. A tilted
    // plane contributes no variance. Project the trace onto two tangent axes.
    let lo = vec4f(r[0], r[1], r[2], r[3]);
    let hi = vec4f(r[4], r[5], r[6], r[7]);
    let dx = vec4f(lo.yw - lo.xz, hi.yw - hi.xz);
    let dy = vec4f(lo.zw - lo.xy, hi.zw - hi.xy);
    let trace = ks_variance(dx) + ks_variance(dy) + ks_variance(hi - lo);
    let lost = aux.z * 0.125 + (2.0 / 3.0) * trace / f32(1u << (2u * src));
    let mean = sum * 0.125;
    KarstSolidOut[ks_offset(mip) + index] = ks_pack((mean.x + 0.50) / 1.70, mean.y, mean.z,
                                                    mean.w, aux.x * 0.125, aux.y * 0.125, lost);
}

@compute @workgroup_size(64, 1, 1) fn ks_reduce_m1(@builtin(global_invocation_id) id: vec3u) { ks_reduce(id.x, 1u); }
@compute @workgroup_size(64, 1, 1) fn ks_reduce_m2(@builtin(global_invocation_id) id: vec3u) { ks_reduce(id.x, 2u); }
@compute @workgroup_size(64, 1, 1) fn ks_reduce_m3(@builtin(global_invocation_id) id: vec3u) { ks_reduce(id.x, 3u); }
@compute @workgroup_size(64, 1, 1) fn ks_reduce_m4(@builtin(global_invocation_id) id: vec3u) { ks_reduce(id.x, 4u); }
@compute @workgroup_size(64, 1, 1) fn ks_reduce_m5(@builtin(global_invocation_id) id: vec3u) { ks_reduce(id.x, 5u); }
@compute @workgroup_size(64, 1, 1) fn ks_reduce_m6(@builtin(global_invocation_id) id: vec3u) { ks_reduce(id.x, 6u); }

fn ks_load(c: vec3u, mip: u32) -> KarstSolidSample {
    return ks_unpack(KarstSolid[ks_idx(c, mip)]);
}

// One Horner step and its product rule. Reuse the height difference for
// the new partial and interpolate the partials from the preceding axes.
fn ks_mix(a: KarstSolidSample, b: KarstSolidSample, t: f32, dt: vec3f) -> KarstSolidSample {
    let dr = b.r - a.r;
    let grad = a.grad_ws + t * (b.grad_ws - a.grad_ws) + dr * dt;
    return KarstSolidSample(a.r + t * dr, mix(a.g, b.g, t), mix(a.b, b.b, t),
                            mix(a.inclusion, b.inclusion, t), mix(a.dissolution, b.dissolution, t),
                            mix(a.ochre, b.ochre, t), mix(a.lost_0, b.lost_0, t), grad);
}

// u is in tile units. The half-voxel offset puts the seam between samples
// 63 and 0 at L0. Both sides interpolate the same pair, including at u < 0.
fn ks_sample_mip(u: vec3f, mip: u32, tile_m: f32, basis: mat3x3f) -> KarstSolidSample {
    let dim = f32(KS_DIM0 >> mip);
    let p = fract(u) * dim - 0.5;
    let c = vec3u(vec3i(floor(p)));
    let f = fract(p);
    let dx = vec3f(1, 0, 0);
    let dy = vec3f(0, 1, 0);
    let x00 = ks_mix(ks_load(c, mip), ks_load(c + vec3u(1,0,0), mip), f.x, dx);
    let x10 = ks_mix(ks_load(c + vec3u(0,1,0), mip), ks_load(c + vec3u(1,1,0), mip), f.x, dx);
    let x01 = ks_mix(ks_load(c + vec3u(0,0,1), mip), ks_load(c + vec3u(1,0,1), mip), f.x, dx);
    let x11 = ks_mix(ks_load(c + vec3u(0,1,1), mip), ks_load(c + vec3u(1,1,1), mip), f.x, dx);
    let y0 = ks_mix(x00, x10, f.y, dy);
    let y1 = ks_mix(x01, x11, f.y, dy);
    var s = ks_mix(y0, y1, f.z, vec3f(0, 0, 1));
    // Heights are already decoded. Only voxel pitch and local-to-world rotation remain.
    s.grad_ws = (dim / tile_m) * (basis * s.grad_ws);
    return s;
}

// The columns of basis are the stone's orthonormal axes in world space.
// At fixed footprint a second eight-corner read is needed only during the fade.
fn ks_sample_grad(p_ws: vec3f, origin_ws: vec3f, basis: mat3x3f, tile_m: f32,
                  fp_m: f32, seed: u32) -> KarstSolidSample {
    let local_m = transpose(basis) * (p_ws - origin_ws);
    let u = local_m / tile_m;
    let pitch_m = tile_m / f32(KS_DIM0);
    let lod = clamp(log2(max(1.0, fp_m / pitch_m)) - 0.55, 0.0, 6.0);
    let t = smoothstep(0.30, 0.70, fract(lod));
    let mip = u32(lod) + select(0u, 1u, t == 1.0);
    var s = ks_sample_mip(u, mip, tile_m, basis);
    if t > 0.0 && t < 1.0 {
        s = ks_mix(s, ks_sample_mip(u, mip + 1u, tile_m, basis), t, vec3f(0.0));
    }

    // Evaluate fine grain in unwrapped metres so it continues across tile edges.
    let keep = 1.0 - smoothstep(0.002, 0.008, fp_m);
    let frequency = 96.0;
    let height = 0.011;
    if keep > 0.0 {
        let grain = bcc_noise(local_m * frequency + vec3f(0.317, 0.626, 0.193), seed + 923u);
        s.r += keep * height * grain.x;
        s.grad_ws += (keep * height * frequency) * (basis * grain.yzw);
        s.b = saturate(s.b * (1.0 + keep * 0.14 * grain.x));
    }
    // km_band's .58471454 is per axis. Two tangent axes survive projection.
    // Convert to base-voxel units before combining with the pyramid variance.
    let slope_0 = height * frequency * pitch_m;
    s.lost_0 += 2.0 * 0.58471454 * slope_0 * slope_0 * (1.0 - keep * keep);
    return s;
}

// Default world-aligned cut. Return the surface gradient for the supplied
// unit normal. Use ks_sample_grad for the full 3D gradient or a rotated cut.
fn ks_sample(p_m: vec3f, n_geo: vec3f, fp_m: f32) -> KarstSolidSample {
    let basis = mat3x3f(1,0,0, 0,1,0, 0,0,1);
    var s = ks_sample_grad(p_m, vec3f(0.0), basis, KS_DEFAULT_TILE_M, fp_m, 0u);
    s.grad_ws = km_tangent(s.grad_ws, n_geo);
    return s;
}

// Normal and roughness are light-independent. Apply ks_micro_horizon to
// direct light separately so the same surface can be lit by several suns.
fn ks_apply_surface(s: KarstSolidSample, n_geo: vec3f, amp_m: f32, tile_m: f32,
                    base_rough: f32, sun_dir: vec3f) -> vec4f {
    let n = normalize(n_geo - amp_m * km_tangent(s.grad_ws, n_geo));
    let scale = amp_m * f32(KS_DIM0) / tile_m;
    return vec4f(n, km_rough(base_rough, scale * scale * s.lost_0));
}

fn ks_micro_horizon(s: KarstSolidSample, amp_m: f32, sun_dir: vec3f) -> f32 {
    let rise = max(0.0, -dot(amp_m * s.grad_ws, sun_dir));
    return mix(1.0, saturate(0.35 + 0.95 * s.g - 0.35 * rise), 0.65);
}
