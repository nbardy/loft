// SPDX-License-Identifier: Apache-2.0
// Split Radiance Cascades (SRC) 3D Diffuse Global Illumination
// Freeman, Sannikov, Pitt-Francis (arXiv:2607.20384):
//   - N = 4 cascades, l = 4 length scaling, K = 4 angular branching
//   - Equal-area spherical mapping (Algorithm 2) in hierarchical Morton order
//   - Sparse 3D lockless GPU hashmap with Chebyshev LODs & 0.9 overlap blend
//   - Hierarchical R2 low-discrepancy ray generation (Algorithm 3)
//   - Ray splitting deposits (Section 5) + top-down Eq. 7 cascade merging
//   - 6x6 octahedral Lambertian irradiance baking + sparse trilinear shading (Section 6)
//   - Optional temporal accumulation and previous-frame multibounce cache

const SRC_PI: f32 = 3.14159265359;
const SRC_TAU: f32 = 6.28318530718;

// Cascade configuration: Theta_0 = 2 => 8, 32, 128, 512 directions (K = 4, l = 4).
const SRC_MAX_C0: u32 = 16384u;
const SRC_MAX_C1: u32 = 4096u;
const SRC_MAX_C2: u32 = 1024u;
const SRC_MAX_C3: u32 = 512u;
const SRC_TOTAL_PROBES: u32 = 22016u;

const SRC_PROBE_BASE_0: u32 = 0u;
const SRC_PROBE_BASE_1: u32 = 16384u;
const SRC_PROBE_BASE_2: u32 = 20480u;
const SRC_PROBE_BASE_3: u32 = 21504u;

const SRC_DIRS_0: u32 = 8u;
const SRC_DIRS_1: u32 = 32u;
const SRC_DIRS_2: u32 = 128u;
const SRC_DIRS_3: u32 = 512u;

// Bucket offsets across the 655,360 total directional buckets.
const SRC_BUCKET_BASE_0: u32 = 0u;
const SRC_BUCKET_BASE_1: u32 = 131072u;
const SRC_BUCKET_BASE_2: u32 = 262144u;
const SRC_BUCKET_BASE_3: u32 = 393216u;
const SRC_TOTAL_BUCKETS: u32 = 655360u;

// Open-addressing hashmap: 65,536 slots x 2 u32 words (key, val_plus_1).
const SRC_HASH_CAP: u32 = 65536u;
const SRC_HASH_MASK: u32 = 65535u;
const SRC_HASH_MAX_PROBE: u32 = 64u;

// SrcMeta layout (total 66,064 u32 words):
//   [0..3]: count_c0..count_c3
//   [4]: frame_idx
//   [5]: reset_flag (1 = cleared this frame)
//   [6]: prev_valid (1 = previous frame irradiance is valid for multibounce)
//   [7]: global_r2_offset
//   [16 .. 16 + 22016): probe keys
//   [22032 .. 22032 + 22016): num_rays[p]
//   [44048 .. 44048 + 22016): r2_offset[p]
const SRC_META_FRAME_IDX: u32 = 4u;
const SRC_META_RESET_FLAG: u32 = 5u;
const SRC_META_PREV_VALID: u32 = 6u;
const SRC_META_GLOBAL_R2: u32 = 7u;
const SRC_META_KEYS_OFF: u32 = 16u;
const SRC_META_RAYS_OFF: u32 = 22032u;
const SRC_META_OFFS_OFF: u32 = 44048u;

// Fixed-point radiance accumulator scale: 1024 units per 1.0 HDR radiance.
const SRC_FP_SCALE: f32 = 1024.0;
const SRC_FP_INV_SCALE: f32 = 0.0009765625;
const SRC_RAD_CLAMP: f32 = 64.0;
const SRC_OCT_SIDE: u32 = 6u;
const SRC_OCT_TEXELS: u32 = 36u;

// Scene-supplied parameters filled by schedule holes.
const SRC_BASE_SPACING: f32 = f32({{BASE_SPACING}});
const SRC_BASE_T0: f32 = f32({{BASE_SPACING}}) * 1.6;
const SRC_LOD0_DIST: f32 = f32({{LOD0_DIST}});
const SRC_RAYS_PER_PIXEL: u32 = u32({{RAYS_PER_PIXEL}});

struct SrcGBuffer {
    pos_t: vec4f,
    norm_r: vec4f,
    albedo: vec4f,
    direct: vec4f,
}

struct SrcRayHit {
    t: f32,
    radiance: vec3f,
    hit: u32,
}

struct SrcGBufOut {
    @location(0) pos_t: vec4f,
    @location(1) norm_r: vec4f,
    @location(2) albedo: vec4f,
    @location(3) direct: vec4f,
}

// Persistent storage buffers (5 total; every pass uses <= 4 storage buffers).
@group(1) @binding(0) var<storage, read_write> SrcMeta: array<atomic<u32>>;
@group(1) @binding(1) var<storage, read_write> SrcHashTable: array<atomic<u32>>;
@group(1) @binding(2) var<storage, read_write> SrcAccum: array<atomic<u32>>;
@group(1) @binding(3) var<storage, read_write> SrcCones: array<vec4f>;
@group(1) @binding(4) var<storage, read_write> SrcIrradiance: array<vec4f>;

// G-buffer sampled textures and HDR output target.
@group(2) @binding(0) var SrcGBufPos: texture_2d<f32>;
@group(2) @binding(1) var SrcGBufNorm: texture_2d<f32>;
@group(2) @binding(2) var SrcGBufAlbedo: texture_2d<f32>;
@group(2) @binding(3) var SrcGBufDirect: texture_2d<f32>;
@group(2) @binding(4) var hdr: texture_storage_2d<rgba16float, write>;
@group(2) @binding(5) var hdr_tex: texture_2d<f32>;

// Cascade metadata helpers.
fn src_max_probes(c: u32) -> u32 {
    switch c {
        case 0u: { return SRC_MAX_C0; }
        case 1u: { return SRC_MAX_C1; }
        case 2u: { return SRC_MAX_C2; }
        default: { return SRC_MAX_C3; }
    }
}

fn src_probe_base(c: u32) -> u32 {
    switch c {
        case 0u: { return SRC_PROBE_BASE_0; }
        case 1u: { return SRC_PROBE_BASE_1; }
        case 2u: { return SRC_PROBE_BASE_2; }
        default: { return SRC_PROBE_BASE_3; }
    }
}

fn src_dir_count(c: u32) -> u32 {
    return 8u << (2u * c);
}

fn src_bucket_base(c: u32) -> u32 {
    switch c {
        case 0u: { return SRC_BUCKET_BASE_0; }
        case 1u: { return SRC_BUCKET_BASE_1; }
        case 2u: { return SRC_BUCKET_BASE_2; }
        default: { return SRC_BUCKET_BASE_3; }
    }
}

fn src_spacing(lod: u32, c: u32) -> f32 {
    return SRC_BASE_SPACING * exp2(f32(lod + c));
}

fn src_t0(lod: u32) -> f32 {
    return SRC_BASE_T0 * exp2(f32(lod));
}

// Hash utility for deterministic jitter and open-addressing probe slots.
fn src_hash_u32(x_in: u32) -> u32 {
    var x = x_in;
    x ^= x >> 16u;
    x *= 0x7feb352du;
    x ^= x >> 15u;
    x *= 0x846ca68bu;
    x ^= x >> 16u;
    return x;
}

fn src_hash_f(x: u32) -> f32 {
    return f32(src_hash_u32(x) >> 8u) * (1.0 / 16777216.0);
}

// Exact 32-bit integer R2 low-discrepancy sequence (Roberts 2018):
//   a1 = 1/phi_2   = 0.7548776662466927 => 0xC13FA9A9 / 2^32
//   a2 = 1/phi_2^2 = 0.5698402909980532 => 0x91E10DA6 / 2^32
fn src_r2_uv(idx: u32) -> vec2f {
    let u = f32((idx * 0xC13FA9A9u) >> 8u) * (1.0 / 16777216.0);
    let v = f32((idx * 0x91E10DA6u) >> 8u) * (1.0 / 16777216.0);
    return vec2f(u, v);
}

// 32-bit collision-free probe key:
//   bits  0..8 : ix in [1..511] (signed [-255..255] + 256; never 0)
//   bits  9..17: iy in [1..511]
//   bits 18..26: iz in [1..511]
//   bits 27..29: lod in [0..7]
//   bits 30..31: cascade in [0..3]
// Key 0u is strictly reserved as EMPTY.
fn src_pack_key(v: vec3i, lod: u32, c: u32) -> u32 {
    let bx = u32(clamp(v.x, -255, 255) + 256);
    let by = u32(clamp(v.y, -255, 255) + 256);
    let bz = u32(clamp(v.z, -255, 255) + 256);
    return bx | (by << 9u) | (bz << 18u) | ((lod & 7u) << 27u) | ((c & 3u) << 30u);
}

fn src_unpack_pos(key: u32) -> vec3i {
    let ix = i32(key & 511u) - 256;
    let iy = i32((key >> 9u) & 511u) - 256;
    let iz = i32((key >> 18u) & 511u) - 256;
    return vec3i(ix, iy, iz);
}

fn src_unpack_lod(key: u32) -> u32 {
    return (key >> 27u) & 7u;
}

// Chebyshev distance LOD with 0.9 overlap blend (Paper Section 4.1).
// LOD 0 covers [0, D0], LOD L (L >= 1) covers [0.9 * D0 * 2^(L-1), D0 * 2^L].
// Returns vec2f(f32(lod), overlap_blend in [0, 1]) blending smoothly from lod -> lod + 1.
fn src_chebyshev_lod(p: vec3f) -> vec2f {
    let dv = abs(p - frame.eye.xyz);
    let d = max(dv.x, max(dv.y, dv.z));
    var lod = 0u;
    if d > SRC_LOD0_DIST {
        lod = min(u32(floor(log2(d / SRC_LOD0_DIST))) + 1u, 7u);
    }
    let hi = SRC_LOD0_DIST * exp2(f32(lod));
    let lo = hi * 0.9;
    let blend = select(0.0, clamp((d - lo) / max(hi - lo, 1e-5), 0.0, 1.0), lod < 7u && d >= lo);
    return vec2f(f32(lod), blend);
}

fn src_pixel_ray_lod(px: vec2u, x: vec3f, frame_idx: u32) -> u32 {
    let lb = src_chebyshev_lod(x);
    let lod = u32(lb.x);
    if lb.y <= 0.0 || lod >= 7u {
        return lod;
    }
    let h = src_hash_f(px.x + px.y * 4099u + frame_idx * 16777619u);
    return select(lod, lod + 1u, h < lb.y);
}

fn src_nearest_coord(x: vec3f, lod: u32, c: u32) -> vec3i {
    let ds = src_spacing(lod, c);
    return vec3i(floor(x / ds));
}

fn src_parent_coord(v: vec3i) -> vec3i {
    return vec3i(floor((vec3f(v) + 0.5) * 0.5));
}

// Lockless open-addressing hashmap insert (called only in init passes; no concurrent reads of val).
fn src_hash_insert(key: u32, c: u32) {
    if key == 0u {
        return;
    }
    let max_p = src_max_probes(c);
    var slot = src_hash_u32(key) & SRC_HASH_MASK;
    for (var step = 0u; step < SRC_HASH_MAX_PROBE; step++) {
        let res = atomicCompareExchangeWeak(&SrcHashTable[slot * 2u], 0u, key);
        if res.exchanged {
            let idx = atomicAdd(&SrcMeta[c], 1u);
            if idx < max_p {
                atomicStore(&SrcHashTable[slot * 2u + 1u], idx + 1u);
                atomicStore(&SrcMeta[SRC_META_KEYS_OFF + src_probe_base(c) + idx], key);
            } else {
                atomicStore(&SrcHashTable[slot * 2u + 1u], 0u);
            }
            return;
        }
        if res.old_value == key {
            return;
        }
        slot = (slot + 1u) & SRC_HASH_MASK;
    }
}

// Read-only hashmap lookup returning probe index in [0, max_p), or LOFT_EMPTY if absent.
fn src_hash_lookup(v: vec3i, lod: u32, c: u32) -> u32 {
    let key = src_pack_key(v, lod, c);
    var slot = src_hash_u32(key) & SRC_HASH_MASK;
    for (var step = 0u; step < SRC_HASH_MAX_PROBE; step++) {
        let k = atomicLoad(&SrcHashTable[slot * 2u]);
        if k == key {
            let vp1 = atomicLoad(&SrcHashTable[slot * 2u + 1u]);
            return select(LOFT_EMPTY, vp1 - 1u, vp1 > 0u);
        }
        if k == 0u {
            return LOFT_EMPTY;
        }
        slot = (slot + 1u) & SRC_HASH_MASK;
    }
    return LOFT_EMPTY;
}

// Algorithm 2: Equal-Area Spherical Mapping (Paper Section 4, Alg. 2).
fn src_encode_dir(w: vec3f) -> vec2f {
    let phi = atan2(w.y, w.x);
    let u = fract(phi / SRC_TAU);
    let v = clamp((w.z + 1.0) * 0.5, 0.0, 0.999999);
    return vec2f(u, v);
}

fn src_decode_dir(uv: vec2f) -> vec3f {
    let phi = uv.x * SRC_TAU;
    let z = clamp(2.0 * uv.y - 1.0, -1.0, 1.0);
    let r = sqrt(max(0.0, 1.0 - z * z));
    return vec3f(r * cos(phi), r * sin(phi), z);
}

// Morton 2D bit interleave for 4-bit coordinates (up to 16x16 per half-sphere).
fn src_part1by1(n_in: u32) -> u32 {
    var n = n_in & 0x0000ffffu;
    n = (n | (n << 8u)) & 0x00ff00ffu;
    n = (n | (n << 4u)) & 0x0f0f0f0fu;
    n = (n | (n << 2u)) & 0x33333333u;
    n = (n | (n << 1u)) & 0x55555555u;
    return n;
}

// Hierarchical Morton direction index m_c(w):
//   Cascade c has width = 4<<c, height = 2<<c.
//   The 4 child directions of d in cascade c are ALWAYS 4*d + 0..3 in cascade c+1!
fn src_dir_index(w: vec3f, c: u32) -> u32 {
    let uv = src_encode_dir(w);
    let height = 2u << c;
    let width = height << 1u;
    let u = min(u32(floor(uv.x * f32(width))), width - 1u);
    let v = min(u32(floor(uv.y * f32(height))), height - 1u);
    let half_bit = u >> (c + 1u);
    let mask = height - 1u;
    let morton = src_part1by1(u & mask) | (src_part1by1(v & mask) << 1u);
    return (half_bit << (2u * (c + 1u))) | morton;
}

// Exact center unit direction for c0 Morton index d in 0..7 (4x2 equal-area grid).
fn src_c0_dir(d: u32) -> vec3f {
    let half_bit = d >> 2u;
    let u_loc = d & 1u;
    let v_loc = (d >> 1u) & 1u;
    let u = (half_bit << 1u) | u_loc;
    let uv = vec2f((f32(u) + 0.5) * 0.25, (f32(v_loc) + 0.5) * 0.5);
    return src_decode_dir(uv);
}

// Octahedral [0,1]^2 <-> S^2 mapping (Engelhardt & Dachsbacher 2008) for 6x6 irradiance maps.
fn src_oct_decode(uv: vec2f) -> vec3f {
    let f = uv * 2.0 - 1.0;
    var n = vec3f(f.x, f.y, 1.0 - abs(f.x) - abs(f.y));
    let t = max(-n.z, 0.0);
    n.x += select(t, -t, n.x >= 0.0);
    n.y += select(t, -t, n.y >= 0.0);
    return normalize(n);
}

fn src_oct_encode(n_in: vec3f) -> vec2f {
    let n = n_in / (abs(n_in.x) + abs(n_in.y) + abs(n_in.z) + 1e-8);
    var uv = n.xy;
    if n.z < 0.0 {
        let sx = select(-1.0, 1.0, uv.x >= 0.0);
        let sy = select(-1.0, 1.0, uv.y >= 0.0);
        uv = (1.0 - abs(uv.yx)) * vec2f(sx, sy);
    }
    return uv * 0.5 + 0.5;
}

fn src_oct_wrap(c_in: vec2i) -> vec2u {
    var c = c_in;
    if c.x < 0 {
        c.x = -1 - c.x;
        c.y = 5 - c.y;
    } else if c.x >= 6 {
        c.x = 11 - c.x;
        c.y = 5 - c.y;
    }
    if c.y < 0 {
        c.y = -1 - c.y;
        c.x = 5 - c.x;
    } else if c.y >= 6 {
        c.y = 11 - c.y;
        c.x = 5 - c.x;
    }
    return vec2u(clamp(c, vec2i(0), vec2i(5)));
}

// Bilinear sample of a c0 probe's 6x6 octahedral normalized irradiance (E / pi).
fn src_sample_probe_irrad(probe_idx: u32, n: vec3f) -> vec4f {
    let uv = src_oct_encode(n);
    let g = uv * 6.0 - 0.5;
    let i0 = vec2i(floor(g));
    let f = g - vec2f(i0);
    let base = probe_idx * SRC_OCT_TEXELS;

    var sum = vec3f(0.0);
    var w_sum = 0.0;
    for (var dy = 0; dy < 2; dy++) {
        let wy = select(1.0 - f.y, f.y, dy == 1);
        for (var dx = 0; dx < 2; dx++) {
            let wx = select(1.0 - f.x, f.x, dx == 1);
            let tc = src_oct_wrap(i0 + vec2i(dx, dy));
            let val = SrcIrradiance[base + tc.y * SRC_OCT_SIDE + tc.x];
            if val.w > 0.0 {
                let w = wx * wy;
                sum += val.rgb * w;
                w_sum += w;
            }
        }
    }
    if w_sum > 1e-5 {
        return vec4f(sum / w_sum, 1.0);
    }
    return vec4f(0.0);
}

// Sparse trilinear lookup of c0 octahedral irradiance at one LOD (max 8 probes).
fn src_eval_irrad_lod(x: vec3f, n: vec3f, lod: u32) -> vec4f {
    let ds = src_spacing(lod, 0u);
    let q = x / ds - 0.5;
    let base = vec3i(floor(q));
    let f = q - vec3f(base);

    var sum = vec3f(0.0);
    var w_sum = 0.0;
    for (var dz = 0; dz < 2; dz++) {
        let wz = select(1.0 - f.z, f.z, dz == 1);
        for (var dy = 0; dy < 2; dy++) {
            let wy = select(1.0 - f.y, f.y, dy == 1);
            for (var dx = 0; dx < 2; dx++) {
                let wx = select(1.0 - f.x, f.x, dx == 1);
                let pid = src_hash_lookup(base + vec3i(dx, dy, dz), lod, 0u);
                if pid != LOFT_EMPTY {
                    let s = src_sample_probe_irrad(pid, n);
                    if s.w > 0.0 {
                        let w = wx * wy * wz;
                        sum += s.rgb * w;
                        w_sum += w;
                    }
                }
            }
        }
    }
    if w_sum > 1e-5 {
        return vec4f(sum / w_sum, 1.0);
    }
    return vec4f(0.0);
}

// Public multibounce & shading irradiance query (returns normalized irradiance E / pi).
// Blends seamlessly across Chebyshev LOD 0.9 overlap intervals.
fn src_query_irradiance(x: vec3f, n: vec3f) -> vec3f {
    let lb = src_chebyshev_lod(x);
    let lod = u32(lb.x);
    let blend = lb.y;
    let s0 = src_eval_irrad_lod(x, n, lod);
    if blend > 0.0 && lod < 7u {
        let s1 = src_eval_irrad_lod(x, n, lod + 1u);
        if s0.w > 0.0 && s1.w > 0.0 {
            return mix(s0.rgb, s1.rgb, blend);
        }
        if s1.w > 0.0 {
            return s1.rgb;
        }
    }
    return s0.rgb;
}

// Previous-frame irradiance query for multibounce inside caller's src_trace_ray.
fn src_query_prev_irradiance(x: vec3f, n: vec3f) -> vec3f {
    if atomicLoad(&SrcMeta[SRC_META_PREV_VALID]) == 0u {
        return vec3f(0.0);
    }
    return src_query_irradiance(x, n);
}

// Caller-supplied scene geometry, G-buffer, and secondary ray tracer.
{{WORLD}}

// -----------------------------------------------------------------------------
// Pass 1: Fullscreen G-buffer pass (0 storage buffers, 4 MRT attachments)
// -----------------------------------------------------------------------------
@vertex
fn src_screen_vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    let pos = array<vec2f, 3>(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
    return vec4f(pos[i], 0.0, 1.0);
}

@fragment
fn src_gbuffer_fs(@builtin(position) pos: vec4f) -> SrcGBufOut {
    let px = vec2u(clamp(vec2i(pos.xy), vec2i(0), vec2i(frame.size.xy) - 1));
    let g = src_gbuffer_pixel(px);
    return SrcGBufOut(g.pos_t, g.norm_r, g.albedo, g.direct);
}

// -----------------------------------------------------------------------------
// Passes 2-5: Frame state update, hashmap clear / persistence, accumulator decay
// -----------------------------------------------------------------------------
@compute @workgroup_size(1)
fn src_begin_frame() {
    let cfg = {{CONFIG}}();
    let temporal = clamp(cfg.y, 0.0, 0.95);
    let multibounce = clamp(cfg.z, 0.0, 1.0);
    let frame_idx = atomicLoad(&SrcMeta[SRC_META_FRAME_IDX]);

    let c0 = atomicLoad(&SrcMeta[0u]);
    let c1 = atomicLoad(&SrcMeta[1u]);
    let c2 = atomicLoad(&SrcMeta[2u]);
    let c3 = atomicLoad(&SrcMeta[3u]);
    let overflow = (c0 > 13926u) || (c1 > 3481u) || (c2 > 870u) || (c3 > 435u);

    let reset = (frame_idx == 0u) || (temporal <= 0.001 && multibounce <= 0.001) || overflow;
    atomicStore(&SrcMeta[SRC_META_RESET_FLAG], select(0u, 1u, reset));
    atomicStore(&SrcMeta[SRC_META_PREV_VALID], select(1u, 0u, reset));
    atomicStore(&SrcMeta[SRC_META_GLOBAL_R2], 0u);
    if reset {
        atomicStore(&SrcMeta[0u], 0u);
        atomicStore(&SrcMeta[1u], 0u);
        atomicStore(&SrcMeta[2u], 0u);
        atomicStore(&SrcMeta[3u], 0u);
    }
    atomicStore(&SrcMeta[SRC_META_FRAME_IDX], frame_idx + 1u);
}

@compute @workgroup_size(256)
fn src_clear_hash(@builtin(global_invocation_id) gid: vec3u) {
    let tid = gid.x;
    if tid < SRC_TOTAL_PROBES {
        atomicStore(&SrcMeta[SRC_META_RAYS_OFF + tid], 0u);
        atomicStore(&SrcMeta[SRC_META_OFFS_OFF + tid], 0u);
    }
    if tid < SRC_HASH_CAP && atomicLoad(&SrcMeta[SRC_META_RESET_FLAG]) != 0u {
        atomicStore(&SrcHashTable[tid * 2u], 0u);
        atomicStore(&SrcHashTable[tid * 2u + 1u], 0u);
    }
}

@compute @workgroup_size(256)
fn src_clear_irrad(@builtin(global_invocation_id) gid: vec3u) {
    let tid = gid.x;
    if tid >= SRC_MAX_C0 * SRC_OCT_TEXELS {
        return;
    }
    if atomicLoad(&SrcMeta[SRC_META_RESET_FLAG]) != 0u {
        SrcIrradiance[tid] = vec4f(0.0);
    }
}

@compute @workgroup_size(256)
fn src_decay_accum(@builtin(global_invocation_id) gid: vec3u) {
    let tid = gid.x;
    if tid >= SRC_TOTAL_BUCKETS {
        return;
    }
    let b = tid * 4u;
    let temporal = clamp({{CONFIG}}().y, 0.0, 0.95);
    let reset = atomicLoad(&SrcMeta[SRC_META_RESET_FLAG]) != 0u;
    if reset || temporal <= 0.001 {
        atomicStore(&SrcAccum[b], 0u);
        atomicStore(&SrcAccum[b + 1u], 0u);
        atomicStore(&SrcAccum[b + 2u], 0u);
        atomicStore(&SrcAccum[b + 3u], 0u);
        return;
    }
    // Bounded-window temporal accumulation: exact equal weight up to target_max samples,
    // then exponential rescaling so counts and fixed-point sums never overflow.
    let packed = atomicLoad(&SrcAccum[b + 3u]);
    let count = packed & 0xffffu;
    let target_max = u32(clamp(8.0 / max(1.0 - temporal, 0.05), 8.0, 256.0));
    if count > target_max {
        let scale = f32(target_max) / f32(count);
        let r = u32(f32(atomicLoad(&SrcAccum[b])) * scale + 0.5);
        let g = u32(f32(atomicLoad(&SrcAccum[b + 1u])) * scale + 0.5);
        let bl = u32(f32(atomicLoad(&SrcAccum[b + 2u])) * scale + 0.5);
        let beta = min(target_max, u32(f32(packed >> 16u) * scale + 0.5));
        atomicStore(&SrcAccum[b], r);
        atomicStore(&SrcAccum[b + 1u], g);
        atomicStore(&SrcAccum[b + 2u], bl);
        atomicStore(&SrcAccum[b + 3u], (beta << 16u) | target_max);
    }
}

// -----------------------------------------------------------------------------
// Passes 6-9: Algorithm 1 Sparse Probe Initialization (c0 from G-buffer, c0->c1->c2->c3)
// -----------------------------------------------------------------------------
@compute @workgroup_size(8, 8)
fn src_init_c0(@builtin(global_invocation_id) gid: vec3u) {
    if any(gid.xy >= frame.size.xy) {
        return;
    }
    let pos_t = textureLoad(SrcGBufPos, vec2i(gid.xy), 0);
    if pos_t.w <= 0.0 {
        return;
    }
    let x = pos_t.xyz;
    let lb = src_chebyshev_lod(x);
    let lod = u32(lb.x);
    let v0 = src_nearest_coord(x, lod, 0u);
    src_hash_insert(src_pack_key(v0, lod, 0u), 0u);
    if lb.y > 0.0 && lod < 7u {
        let v_hi = src_nearest_coord(x, lod + 1u, 0u);
        src_hash_insert(src_pack_key(v_hi, lod + 1u, 0u), 0u);
    }
}

fn src_propagate_parent(tid: u32, child_c: u32) {
    let n_child = min(atomicLoad(&SrcMeta[child_c]), src_max_probes(child_c));
    if tid >= n_child {
        return;
    }
    let key = atomicLoad(&SrcMeta[SRC_META_KEYS_OFF + src_probe_base(child_c) + tid]);
    if key == 0u {
        return;
    }
    let pv = src_parent_coord(src_unpack_pos(key));
    let lod = src_unpack_lod(key);
    src_hash_insert(src_pack_key(pv, lod, child_c + 1u), child_c + 1u);
}

@compute @workgroup_size(64)
fn src_init_c1(@builtin(global_invocation_id) gid: vec3u) { src_propagate_parent(gid.x, 0u); }

@compute @workgroup_size(64)
fn src_init_c2(@builtin(global_invocation_id) gid: vec3u) { src_propagate_parent(gid.x, 1u); }

@compute @workgroup_size(64)
fn src_init_c3(@builtin(global_invocation_id) gid: vec3u) { src_propagate_parent(gid.x, 2u); }

// -----------------------------------------------------------------------------
// Passes 10-17: Algorithm 3 Hierarchical R2 Ray Counting & Prefix Offsets
// -----------------------------------------------------------------------------
@compute @workgroup_size(8, 8)
fn src_count_rays(@builtin(global_invocation_id) gid: vec3u) {
    if any(gid.xy >= frame.size.xy) {
        return;
    }
    let pos_t = textureLoad(SrcGBufPos, vec2i(gid.xy), 0);
    if pos_t.w <= 0.0 {
        return;
    }
    let frame_idx = atomicLoad(&SrcMeta[SRC_META_FRAME_IDX]);
    let lod = src_pixel_ray_lod(gid.xy, pos_t.xyz, frame_idx);
    let pid = src_hash_lookup(src_nearest_coord(pos_t.xyz, lod, 0u), lod, 0u);
    if pid != LOFT_EMPTY {
        atomicAdd(&SrcMeta[SRC_META_RAYS_OFF + pid], SRC_RAYS_PER_PIXEL);
    }
}

fn src_r2_up_level(tid: u32, child_c: u32) {
    let n_child = min(atomicLoad(&SrcMeta[child_c]), src_max_probes(child_c));
    if tid >= n_child {
        return;
    }
    let child_idx = src_probe_base(child_c) + tid;
    let rays = atomicLoad(&SrcMeta[SRC_META_RAYS_OFF + child_idx]);
    if rays == 0u {
        return;
    }
    let key = atomicLoad(&SrcMeta[SRC_META_KEYS_OFF + child_idx]);
    let parent_v = src_parent_coord(src_unpack_pos(key));
    let lod = src_unpack_lod(key);
    let p_id = src_hash_lookup(parent_v, lod, child_c + 1u);
    if p_id != LOFT_EMPTY {
        let local_off = atomicAdd(&SrcMeta[SRC_META_RAYS_OFF + src_probe_base(child_c + 1u) + p_id], rays);
        atomicStore(&SrcMeta[SRC_META_OFFS_OFF + child_idx], local_off);
    }
}

fn src_r2_down_level(tid: u32, child_c: u32) {
    let n_child = min(atomicLoad(&SrcMeta[child_c]), src_max_probes(child_c));
    if tid >= n_child {
        return;
    }
    let child_idx = src_probe_base(child_c) + tid;
    let key = atomicLoad(&SrcMeta[SRC_META_KEYS_OFF + child_idx]);
    let parent_v = src_parent_coord(src_unpack_pos(key));
    let lod = src_unpack_lod(key);
    let p_id = src_hash_lookup(parent_v, lod, child_c + 1u);
    if p_id != LOFT_EMPTY {
        let parent_off = atomicLoad(&SrcMeta[SRC_META_OFFS_OFF + src_probe_base(child_c + 1u) + p_id]);
        atomicAdd(&SrcMeta[SRC_META_OFFS_OFF + child_idx], parent_off);
    }
}

@compute @workgroup_size(64)
fn src_r2_up_0(@builtin(global_invocation_id) gid: vec3u) { src_r2_up_level(gid.x, 0u); }

@compute @workgroup_size(64)
fn src_r2_up_1(@builtin(global_invocation_id) gid: vec3u) { src_r2_up_level(gid.x, 1u); }

@compute @workgroup_size(64)
fn src_r2_up_2(@builtin(global_invocation_id) gid: vec3u) { src_r2_up_level(gid.x, 2u); }

@compute @workgroup_size(64)
fn src_r2_down_3(@builtin(global_invocation_id) gid: vec3u) {
    let n3 = min(atomicLoad(&SrcMeta[3u]), SRC_MAX_C3);
    if gid.x >= n3 {
        return;
    }
    let idx = SRC_PROBE_BASE_3 + gid.x;
    let rays = atomicLoad(&SrcMeta[SRC_META_RAYS_OFF + idx]);
    let base = atomicAdd(&SrcMeta[SRC_META_GLOBAL_R2], rays);
    atomicStore(&SrcMeta[SRC_META_OFFS_OFF + idx], base);
}

@compute @workgroup_size(64)
fn src_r2_down_2(@builtin(global_invocation_id) gid: vec3u) { src_r2_down_level(gid.x, 2u); }

@compute @workgroup_size(64)
fn src_r2_down_1(@builtin(global_invocation_id) gid: vec3u) { src_r2_down_level(gid.x, 1u); }

@compute @workgroup_size(64)
fn src_r2_down_0(@builtin(global_invocation_id) gid: vec3u) { src_r2_down_level(gid.x, 0u); }

// -----------------------------------------------------------------------------
// Pass 18: Section 5 Ray Splitting Trace & Atomic Deposit
// -----------------------------------------------------------------------------
fn src_deposit_transparent(x: vec3f, w: vec3f, lod: u32, c: u32) {
    let pid = src_hash_lookup(src_nearest_coord(x, lod, c), lod, c);
    if pid == LOFT_EMPTY {
        return;
    }
    let dir_i = src_dir_index(w, c);
    let bucket = src_bucket_base(c) + pid * src_dir_count(c) + dir_i;
    let b = bucket * 4u;
    let cur = atomicLoad(&SrcAccum[b + 3u]) & 0xffffu;
    if cur < 32767u {
        atomicAdd(&SrcAccum[b + 3u], (1u << 16u) | 1u);
    }
}

fn src_deposit_hit(x: vec3f, w: vec3f, rad: vec3f, lod: u32, c: u32) {
    let pid = src_hash_lookup(src_nearest_coord(x, lod, c), lod, c);
    if pid == LOFT_EMPTY {
        return;
    }
    let dir_i = src_dir_index(w, c);
    let bucket = src_bucket_base(c) + pid * src_dir_count(c) + dir_i;
    let b = bucket * 4u;
    let cur = atomicLoad(&SrcAccum[b + 3u]) & 0xffffu;
    if cur < 32767u {
        let clamped = clamp(rad, vec3f(0.0), vec3f(SRC_RAD_CLAMP));
        let fp = vec3u(clamped * SRC_FP_SCALE + 0.5);
        atomicAdd(&SrcAccum[b], fp.r);
        atomicAdd(&SrcAccum[b + 1u], fp.g);
        atomicAdd(&SrcAccum[b + 2u], fp.b);
        atomicAdd(&SrcAccum[b + 3u], 1u);
    }
}

@compute @workgroup_size(8, 8)
fn src_trace_and_deposit(@builtin(global_invocation_id) gid: vec3u) {
    if any(gid.xy >= frame.size.xy) {
        return;
    }
    let pos_t = textureLoad(SrcGBufPos, vec2i(gid.xy), 0);
    if pos_t.w <= 0.0 {
        return;
    }
    let norm_r = textureLoad(SrcGBufNorm, vec2i(gid.xy), 0);
    let x = pos_t.xyz;
    let n = normalize(norm_r.xyz);
    let cfg = {{CONFIG}}();
    let multibounce = clamp(cfg.z, 0.0, 1.0);
    let frame_idx = atomicLoad(&SrcMeta[SRC_META_FRAME_IDX]);

    let lod = src_pixel_ray_lod(gid.xy, x, frame_idx);
    let p0 = src_hash_lookup(src_nearest_coord(x, lod, 0u), lod, 0u);
    if p0 == LOFT_EMPTY {
        return;
    }

    let t0 = src_t0(lod);
    let t1 = t0 * 4.0;
    let t2 = t0 * 16.0;
    let t3 = t0 * 64.0;
    let ds0 = src_spacing(lod, 0u);
    let origin = x + n * max(0.0025, 0.006 * ds0);

    // Global 2D temporal R2 jitter (Algorithm 3).
    let jitter = src_r2_uv(frame_idx * 17u + 1u);
    let base_r2 = atomicAdd(&SrcMeta[SRC_META_OFFS_OFF + p0], SRC_RAYS_PER_PIXEL);

    for (var s = 0u; s < SRC_RAYS_PER_PIXEL; s++) {
        let uv = fract(src_r2_uv(base_r2 + s) + jitter);
        var w = src_decode_dir(uv);
        let ndw = dot(w, n);
        if ndw < 0.0 {
            w = -w;
        }
        if abs(ndw) < 0.02 {
            w = normalize(w + n * 0.05);
        }

        let res = src_trace_ray(origin, w, t3, multibounce);
        if res.hit != 0u {
            var hit_c = 3u;
            if res.t <= t0 {
                hit_c = 0u;
            } else if res.t <= t1 {
                hit_c = 1u;
            } else if res.t <= t2 {
                hit_c = 2u;
            }
            for (var k = 0u; k < hit_c; k++) {
                src_deposit_transparent(x, w, lod, k);
            }
            src_deposit_hit(x, w, res.radiance, lod, hit_c);
        } else {
            // Sky miss: transparent in c0..c2, environment radiance in c3.
            src_deposit_transparent(x, w, lod, 0u);
            src_deposit_transparent(x, w, lod, 1u);
            src_deposit_transparent(x, w, lod, 2u);
            src_deposit_hit(x, w, res.radiance, lod, 3u);
        }
    }
}

// -----------------------------------------------------------------------------
// Passes 19-22: Top-Down Cascade Merging (Exact Equation 7)
// -----------------------------------------------------------------------------
fn src_merge_cascade(tid: u32, c: u32) {
    let dirs = src_dir_count(c);
    let probe_idx = tid / dirs;
    let dir_idx = tid % dirs;
    let n_probes = min(atomicLoad(&SrcMeta[c]), src_max_probes(c));
    if probe_idx >= n_probes {
        return;
    }

    let bucket = src_bucket_base(c) + probe_idx * dirs + dir_idx;
    let b = bucket * 4u;
    let packed = atomicLoad(&SrcAccum[b + 3u]);
    let count = packed & 0xffffu;
    let beta_sum = packed >> 16u;

    var J = vec3f(0.0);
    var beta = 1.0;
    if count > 0u {
        let inv_c = 1.0 / f32(count);
        let r = f32(atomicLoad(&SrcAccum[b]));
        let g = f32(atomicLoad(&SrcAccum[b + 1u]));
        let bl = f32(atomicLoad(&SrcAccum[b + 2u]));
        J = vec3f(r, g, bl) * (inv_c * SRC_FP_INV_SCALE);
        beta = f32(beta_sum) * inv_c;
    }

    if c == 3u {
        if count > 0u {
            SrcCones[bucket] = vec4f(J, 1.0);
        } else {
            SrcCones[bucket] = vec4f(0.0);
        }
        return;
    }

    // Lookup 8 sparse trilinear neighbors in cascade c + 1 once, then merge 4 contiguous Morton child cones.
    let key = atomicLoad(&SrcMeta[SRC_META_KEYS_OFF + src_probe_base(c) + probe_idx]);
    let v_n = src_unpack_pos(key);
    let lod = src_unpack_lod(key);
    let p_world = (vec3f(v_n) + 0.5) * src_spacing(lod, c);

    let c_hi = c + 1u;
    let ds_hi = src_spacing(lod, c_hi);
    let q = p_world / ds_hi - 0.5;
    let base_hi = vec3i(floor(q));
    let f = q - vec3f(base_hi);

    var nbr_pid: array<u32, 8>;
    var nbr_w: array<f32, 8>;
    for (var corner = 0u; corner < 8u; corner++) {
        let dx = i32(corner & 1u);
        let dy = i32((corner >> 1u) & 1u);
        let dz = i32((corner >> 2u) & 1u);
        nbr_pid[corner] = src_hash_lookup(base_hi + vec3i(dx, dy, dz), lod, c_hi);
        let wx = select(1.0 - f.x, f.x, dx == 1);
        let wy = select(1.0 - f.y, f.y, dy == 1);
        let wz = select(1.0 - f.z, f.z, dz == 1);
        nbr_w[corner] = wx * wy * wz;
    }

    let dirs_hi = src_dir_count(c_hi);
    let bucket_base_hi = src_bucket_base(c_hi);
    var far_sum = vec3f(0.0);
    var far_valid = 0.0;
    for (var sub = 0u; sub < 4u; sub++) {
        let child_dir = dir_idx * 4u + sub;
        var c_sum = vec3f(0.0);
        var c_w = 0.0;
        for (var corner = 0u; corner < 8u; corner++) {
            let pid_hi = nbr_pid[corner];
            if pid_hi != LOFT_EMPTY {
                let cone_hi = SrcCones[bucket_base_hi + pid_hi * dirs_hi + child_dir];
                if cone_hi.w > 0.0 {
                    let w = nbr_w[corner];
                    c_sum += cone_hi.rgb * w;
                    c_w += w;
                }
            }
        }
        if c_w > 1e-6 {
            far_sum += c_sum / c_w;
            far_valid += 1.0;
        }
    }

    let far_rad = select(vec3f(0.0), far_sum / far_valid, far_valid > 0.0);
    if count > 0u {
        SrcCones[bucket] = vec4f(J + beta * far_rad, 1.0);
    } else if far_valid > 0.0 {
        SrcCones[bucket] = vec4f(far_rad, 1.0);
    } else {
        SrcCones[bucket] = vec4f(0.0);
    }
}

@compute @workgroup_size(64)
fn src_merge_c3(@builtin(global_invocation_id) gid: vec3u) { src_merge_cascade(gid.x, 3u); }

@compute @workgroup_size(64)
fn src_merge_c2(@builtin(global_invocation_id) gid: vec3u) { src_merge_cascade(gid.x, 2u); }

@compute @workgroup_size(64)
fn src_merge_c1(@builtin(global_invocation_id) gid: vec3u) { src_merge_cascade(gid.x, 1u); }

@compute @workgroup_size(64)
fn src_merge_c0(@builtin(global_invocation_id) gid: vec3u) { src_merge_cascade(gid.x, 0u); }

// -----------------------------------------------------------------------------
// Pass 23: Section 6 6x6 Octahedral Lambertian Irradiance Baking (1 WG per c0 probe)
// -----------------------------------------------------------------------------
var<workgroup> wg_c0_cones: array<vec4f, 8>;

@compute @workgroup_size(36)
fn src_bake_irradiance(
    @builtin(workgroup_id) wid: vec3u,
    @builtin(local_invocation_id) lid: vec3u,
) {
    let probe_idx = wid.x;
    let n_c0 = min(atomicLoad(&SrcMeta[0u]), SRC_MAX_C0);
    let is_active = probe_idx < n_c0;
    if is_active && lid.x < 8u {
        wg_c0_cones[lid.x] = SrcCones[probe_idx * 8u + lid.x];
    }
    workgroupBarrier();
    if !is_active {
        return;
    }

    let tx = lid.x % SRC_OCT_SIDE;
    let ty = lid.x / SRC_OCT_SIDE;
    let uv = (vec2f(f32(tx), f32(ty)) + 0.5) / f32(SRC_OCT_SIDE);
    let n = src_oct_decode(uv);

    var rad_sum = vec3f(0.0);
    var cos_sum = 0.0;
    for (var d = 0u; d < 8u; d++) {
        let cone = wg_c0_cones[d];
        if cone.w > 0.0 {
            let w = src_c0_dir(d);
            let ndw = max(dot(w, n), 0.0);
            if ndw > 0.0 {
                rad_sum += cone.rgb * ndw;
                cos_sum += ndw;
            }
        }
    }

    var out = vec4f(0.0);
    if cos_sum > 1e-4 {
        out = vec4f(rad_sum / cos_sum, 1.0);
    } else {
        // Fallback average if all upper-hemisphere cones were unfilled.
        var avg = vec3f(0.0);
        var valid_n = 0.0;
        for (var d = 0u; d < 8u; d++) {
            let cone = wg_c0_cones[d];
            if cone.w > 0.0 {
                avg += cone.rgb;
                valid_n += 1.0;
            }
        }
        if valid_n > 0.0 {
            out = vec4f(avg / valid_n, 1.0);
        }
    }
    SrcIrradiance[probe_idx * SRC_OCT_TEXELS + lid.x] = out;
}

// -----------------------------------------------------------------------------
// Pass 24: Final Shading (Sparse Trilinear Octahedral Irradiance + Diagnostic Modes)
// -----------------------------------------------------------------------------
fn src_lod_debug_color(lod: u32) -> vec3f {
    switch lod {
        case 0u: { return vec3f(0.18, 0.92, 0.42); }
        case 1u: { return vec3f(0.15, 0.72, 0.96); }
        case 2u: { return vec3f(0.96, 0.76, 0.18); }
        default: { return vec3f(0.94, 0.25, 0.78); }
    }
}

@compute @workgroup_size(8, 8)
fn src_shade(@builtin(global_invocation_id) gid: vec3u) {
    if any(gid.xy >= frame.size.xy) {
        return;
    }
    let p = vec2i(gid.xy);
    let pos_t = textureLoad(SrcGBufPos, p, 0);
    let direct = textureLoad(SrcGBufDirect, p, 0).rgb;

    let cfg = {{CONFIG}}();
    let mode = i32(floor(cfg.x + 0.5));
    let gi_gain = max(cfg.w, 0.0);

    if pos_t.w <= 0.0 {
        let sky_out = select(direct, vec3f(0.0), mode == 2);
        textureStore(hdr, p, vec4f(sky_out, 1.0));
        return;
    }

    let x = pos_t.xyz;
    let n = normalize(textureLoad(SrcGBufNorm, p, 0).xyz);
    let albedo = textureLoad(SrcGBufAlbedo, p, 0).rgb;
    let irr = src_query_irradiance(x, n) * gi_gain;

    var color = direct;
    if mode == 0 {
        color = direct;
    } else if mode == 1 {
        color = direct + albedo * irr;
    } else if mode == 2 {
        color = irr;
    } else {
        // Mode 3: Probe-grid / Chebyshev LOD diagnostic overlay.
        let lb = src_chebyshev_lod(x);
        let lod = u32(lb.x);
        let ds = src_spacing(lod, 0u);
        let cell = src_nearest_coord(x, lod, 0u);
        let center = (vec3f(cell) + 0.5) * ds;
        let dist_probe = length(x - center) / ds;
        let has_probe = src_hash_lookup(cell, lod, 0u) != LOFT_EMPTY;
        let lod_col = mix(src_lod_debug_color(lod), src_lod_debug_color(min(lod + 1u, 3u)), lb.y);
        let grid_f = abs(fract(x / ds) - 0.5);
        let edge = max(grid_f.x, max(grid_f.y, grid_f.z));
        let wire = smoothstep(0.46, 0.495, edge);
        let dot_mask = select(0.0, smoothstep(0.22, 0.12, dist_probe), has_probe);
        let base_lit = direct + albedo * irr;
        color = mix(base_lit * 0.45 + lod_col * 0.14, lod_col * 1.4, max(wire * 0.45, dot_mask * 0.95));
    }

    textureStore(hdr, p, vec4f(max(color, vec3f(0.0)), 1.0));
}

// -----------------------------------------------------------------------------
// Pass 25: Fullscreen Present / Tonemap to Swapchain (0 storage buffers)
// -----------------------------------------------------------------------------
@fragment
fn src_present_fs(@builtin(position) pos: vec4f) -> @location(0) vec4f {
    let p = clamp(vec2i(pos.xy), vec2i(0), vec2i(frame.size.xy) - 1);
    let c = textureLoad(hdr_tex, p, 0).rgb;
    return vec4f({{TONEMAP}}(c), 1.0);
}
