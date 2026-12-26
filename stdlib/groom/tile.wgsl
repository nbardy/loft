//@import "../core/frame_uniform.wgsl" as sys
//@import "curve.wgsl" as fiber

const TILE_SIZE: u32 = 8u;
const MAX_TILES_X: u32 = 128u;
const MAX_TILES_Y: u32 = 128u;
const NUM_TILES: u32 = 16384u;
const MAX_SCREEN_SEGS: u32 = 472000u;
const MAX_TILE_REFS: u32 = 6291456u; // 24 MiB (0% overflow even at 8x8 tile granularity)
const MAX_REPLAY_PIXELS: u32 = 1048576u; // 1024x1024
const CACHE_SIZE: u32 = 64u;         // 64 * 80 B = 5,120 B (5.0 KiB <= 16 KiB)
const REPLAY_CACHE_SIZE: u32 = 32u;  // 32 * 80 B = 2,560 B (2.5 KiB -> fast empty-tile retire)
const SIGMA_PX: f32 = 0.56;
const INV_SIGMA_PX: f32 = 1.78571429;
const PAD_EXTRA: f32 = 1.456; // 2.6 * SIGMA_PX (keeps 0..90 deg coverage wobble < 1.1%)
const LONG_FAST: f32 = 1.568; // 2.8 * SIGMA_PX (single-tanh endcap window)
const REPLAY_NEG_THRESH: f32 = 0.15;
const REPLAY_PEAK_THRESH: f32 = 0.22;
const TAU_Q_SCALE: f32 = 32768.0;
const RAD_Q_SCALE: f32 = 4096.0;
const TZ_REL_SCALE: f32 = 65536.0;
const TLZ_REL_SCALE: f32 = 32768.0;

// ScreenSegs layout: 3 x vec4f per segment (48 B TileSeg).
//   w0 = (a.x, a.y, a.z, a.w), w1 = (b.x, b.y, b.z, b.w)
//   w2 = bitcast vec4f of packed half2 (r0,g0), (b0,r1), (g1,b1) and stable u32 ID.
@group(1) @binding(0) var<storage, read> ScreenSegs: array<vec4f>;
@group(1) @binding(1) var<storage, read> MetaIn: array<u32>;
@group(1) @binding(2) var<storage, read> CountsIn: array<u32>;
@group(1) @binding(3) var<storage, read> OffsetsIn: array<u32>;
@group(1) @binding(4) var<storage, read> IdsIn: array<u32>;
@group(1) @binding(5) var<storage, read> ReplayFlagsIn: array<u32>;
@group(1) @binding(6) var<storage, read> ReplayStateIn: array<vec4f>;
@group(2) @binding(0) var<storage, read_write> TileCounts: array<atomic<u32>>;
@group(2) @binding(1) var<storage, read_write> TileOffsets: array<u32>;
@group(2) @binding(2) var<storage, read_write> TileCursors: array<atomic<u32>>;
@group(2) @binding(3) var<storage, read_write> TileSegIds: array<u32>;
// Active segments, total refs, peak occupancy, overflow tiles, replays, dropped refs.
@group(2) @binding(4) var<storage, read_write> BinMeta: array<atomic<u32>>;
@group(2) @binding(5) var<storage, read_write> ReplayStateOut: array<vec4f>;
@group(3) @binding(0) var Z: texture_depth_2d;
@group(3) @binding(1) var HairResolved: texture_storage_2d<rgba16float, write>;

fn grid_size() -> vec2u {
    return min((sys::frame.size.xy + (TILE_SIZE - 1u)) / TILE_SIZE, vec2u(MAX_TILES_X, MAX_TILES_Y));
}

fn bounds(a: vec4f, b: vec4f) -> vec4f {
    let pad = max(a.w, b.w) + PAD_EXTRA;
    return vec4f(min(a.xy, b.xy) - pad, max(a.xy, b.xy) + pad);
}

fn tile_range_ab(a: vec4f, b: vec4f, grid: vec2u) -> vec4u {
    let box = bounds(a, b);
    return vec4u(clamp(floor(box / f32(TILE_SIZE)), vec4f(0.0), vec4f(grid.xyxy - 1u)));
}

// Conservative exact line-to-tile-box distance test: strips diagonal corner tiles
// that a thin segment AABB overlaps without ever touching a single pixel in them.
fn seg_line_normal(a: vec2f, b: vec2f) -> vec2f {
    let ab = b - a;
    let len2 = dot(ab, ab);
    if len2 <= 1e-8 { return vec2f(0.0); }
    return vec2f(-ab.y, ab.x) * inverseSqrt(len2);
}

@compute @workgroup_size(64)
fn clear_bins(@builtin(global_invocation_id) gid: vec3u) {
    let i = gid.x;
    if i < NUM_TILES {
        atomicStore(&TileCounts[i], 0u);
        TileOffsets[i] = 0u;
    }
    if i == 0u { TileOffsets[NUM_TILES] = 0u; }
    if i < 16u { atomicStore(&BinMeta[i], 0u); }
}

@compute @workgroup_size(64)
fn bin_count(@builtin(global_invocation_id) gid: vec3u) {
    if gid.x >= min(MetaIn[0], MAX_SCREEN_SEGS) { return; }
    let a = ScreenSegs[3u * gid.x];
    if a.w < 0.0 { return; }
    let b = ScreenSegs[3u * gid.x + 1u];
    let grid = grid_size();
    let box = tile_range_ab(a, b, grid);
    let n = seg_line_normal(a.xy, b.xy);
    let pad = max(a.w, b.w) + PAD_EXTRA;
    let max_n = 4.0 * (abs(n.x) + abs(n.y)) + pad;
    let multi = (box.x < box.z) && (box.y < box.w);
    for (var y = box.y; y <= box.w; y++) {
        let ty = f32(y) * f32(TILE_SIZE) + 4.0;
        for (var x = box.x; x <= box.z; x++) {
            if multi {
                let tc = vec2f(f32(x) * f32(TILE_SIZE) + 4.0, ty);
                if abs(dot(tc - a.xy, n)) > max_n { continue; }
            }
            atomicAdd(&TileCounts[y * grid.x + x], 1u);
        }
    }
}

var<workgroup> sums: array<u32, 256>;

@compute @workgroup_size(256)
fn tile_scan(@builtin(local_invocation_index) lane: u32) {
    // 256 threads x 64 tiles/thread = 16,384 tiles in 1 workgroup (1 KiB shmem!).
    let first = lane * 64u;
    var subtotal = 0u;
    var peak = 0u;
    for (var k = 0u; k < 64u; k++) {
        let count = CountsIn[first + k];
        subtotal += count;
        peak = max(peak, count);
    }
    atomicMax(&BinMeta[2], peak);
    sums[lane] = subtotal;
    workgroupBarrier();
    for (var d = 1u; d < 256u; d *= 2u) {
        let i = (lane + 1u) * (2u * d) - 1u;
        if i < 256u { sums[i] += sums[i - d]; }
        workgroupBarrier();
    }
    if lane == 0u {
        TileOffsets[NUM_TILES] = sums[255];
        atomicStore(&BinMeta[1], sums[255]);
        sums[255] = 0u;
    }
    workgroupBarrier();
    for (var d = 128u; d > 0u; d /= 2u) {
        let i = (lane + 1u) * (2u * d) - 1u;
        if i < 256u {
            let left = sums[i - d];
            sums[i - d] = sums[i];
            sums[i] += left;
        }
        workgroupBarrier();
    }
    var running = sums[lane];
    for (var k = 0u; k < 64u; k++) {
        TileOffsets[first + k] = running;
        atomicStore(&TileCursors[first + k], running);
        running += CountsIn[first + k];
    }
}

@compute @workgroup_size(64)
fn bin_scatter(@builtin(global_invocation_id) gid: vec3u) {
    if gid.x >= min(MetaIn[0], MAX_SCREEN_SEGS) { return; }
    let a = ScreenSegs[3u * gid.x];
    if a.w < 0.0 { return; }
    let b = ScreenSegs[3u * gid.x + 1u];
    let grid = grid_size();
    let box = tile_range_ab(a, b, grid);
    let n = seg_line_normal(a.xy, b.xy);
    let pad = max(a.w, b.w) + PAD_EXTRA;
    let max_n = 4.0 * (abs(n.x) + abs(n.y)) + pad;
    let multi = (box.x < box.z) && (box.y < box.w);
    for (var y = box.y; y <= box.w; y++) {
        let ty = f32(y) * f32(TILE_SIZE) + 4.0;
        for (var x = box.x; x <= box.z; x++) {
            if multi {
                let tc = vec2f(f32(x) * f32(TILE_SIZE) + 4.0, ty);
                if abs(dot(tc - a.xy, n)) > max_n { continue; }
            }
            let tile = y * grid.x + x;
            // Never publish a partial tile. The rasterizer scans the source instead.
            if OffsetsIn[tile + 1u] <= MAX_TILE_REFS {
                let pos = atomicAdd(&TileCursors[tile], 1u);
                TileSegIds[pos] = gid.x;
            }
        }
    }
}

// Compact 5.0 KiB SoA workgroup cache for tile_raster (no redundant w1.xy storage!).
var<workgroup> seg_box: array<vec4f, 64>;   // (lo.x, lo.y, hi.x, hi.y)
var<workgroup> seg_line: array<vec4f, 64>;  // (a.x, a.y, dir.x, dir.y)
var<workgroup> seg_dat: array<vec4f, 64>;   // (len_px, inv_len, max_d, min_z)
var<workgroup> seg_zw: array<vec4f, 64>;    // (a.z, b.z - a.z, a.w, b.w - a.w)
var<workgroup> seg_col: array<vec4f, 64>;   // packed w2
var<workgroup> tile_needs_replay: atomic<u32>;
var<workgroup> tile_z_max_u: atomic<u32>;
var<workgroup> tile_batch_n: atomic<u32>;

// Compact 2.5 KiB SoA workgroup cache for tile_replay (faster empty-tile launch/retire).
var<workgroup> r_box: array<vec4f, 32>;
var<workgroup> r_line: array<vec4f, 32>;
var<workgroup> r_dat: array<vec4f, 32>;
var<workgroup> r_zw: array<vec4f, 32>;
var<workgroup> r_col: array<vec4f, 32>;
var<workgroup> r_z_max_u: atomic<u32>;
var<workgroup> r_batch_n: atomic<u32>;

struct Hit {
    z: f32,
    id: u32,
    rg: u32,
    ba: u32,
}

fn closer(a: Hit, b: Hit) -> bool {
    return a.z < b.z || (a.z == b.z && a.id < b.id);
}

fn closer_zi(za: f32, ida: u32, zb: f32, idb: u32) -> bool {
    return za < zb || (za == zb && ida < idb);
}

fn fast_tau(alpha: f32) -> f32 {
    if alpha < 0.35 {
        return alpha * (1.0 + alpha * (0.5 + alpha * (0.33333334 + 0.25 * alpha)));
    }
    return min(10.0, -log(max(1.0 - alpha, 0.00004539993)));
}

// Quantizes (col, alpha) to portable f16 on entry so K=8 evictions and direct tail hits
// agree bit-for-bit regardless of bin_scatter atomic arrival order!
fn sample_soa(line: vec4f, sm: vec4f, zw: vec4f, w2: vec4f, center: vec2f, face_z: f32) -> Hit {
    let miss = Hit(2.0, 0xffffffffu, 0u, 0u);
    if sm.w >= face_z + 0.00012 { return miss; }
    let delta = center - line.xy;
    let d_line = abs(delta.x * line.w - delta.y * line.z);
    if d_line >= sm.z { return miss; }
    let s_px = dot(delta, line.zw);
    if s_px < -PAD_EXTRA || s_px > sm.x + PAD_EXTRA { return miss; }

    let t = clamp(s_px * sm.y, 0.0, 1.0);
    let z = zw.x + zw.y * t;
    if z >= face_z + 0.00012 { return miss; }

    let d_end = max(max(-s_px, s_px - sm.x), 0.0);
    let d_perp2 = d_line * d_line + d_end * d_end;
    let radius = zw.z + zw.w * t;
    let max_d = radius + PAD_EXTRA;
    if d_perp2 >= max_d * max_d { return miss; }

    var cov: f32;
    if radius <= 0.45 {
        let s_eff2 = 0.3136 + radius * radius * 0.33333334;
        let peak = min(1.0, 0.79788456 * radius * inverseSqrt(s_eff2));
        cov = min(1.0, peak * exp(-0.5 * d_perp2 / s_eff2));
    } else {
        cov = fiber::coverage_gauss(sqrt(d_perp2), radius, SIGMA_PX);
    }
    if cov < 0.002 { return miss; }

    let c_hi = select(1.0, fiber::gauss_cdf((sm.x - s_px) * INV_SIGMA_PX), (sm.x - s_px) < LONG_FAST);
    let c_lo = select(0.0, fiber::gauss_cdf(-s_px * INV_SIGMA_PX), s_px < LONG_FAST);
    let w_long = clamp(c_hi - c_lo, 0.0, 1.0);
    let alpha = cov * w_long;
    if alpha < 0.002 { return miss; }

    let packed = bitcast<vec4u>(w2);
    let br = fiber::unpack_half2(packed.y);
    let c0 = vec3f(fiber::unpack_half2(packed.x), br.x);
    let c1 = vec3f(br.y, fiber::unpack_half2(packed.z));
    let col = max(mix(c0, c1, t), vec3f(0.0));
    return Hit(z, packed.w, fiber::pack_half2(col.rg), fiber::pack_half2(vec2f(col.b, alpha)));
}

fn rgba(hit: Hit) -> vec4f {
    return vec4f(fiber::unpack_half2(hit.rg), fiber::unpack_half2(hit.ba));
}

fn moments(col: vec3f, alpha: f32) -> vec4u {
    let tau = fast_tau(alpha);
    return vec4u(round(vec4f(min(tau * col, vec3f(40.0)) * RAD_Q_SCALE, tau * TAU_Q_SCALE)));
}

fn resolve_moments(q: vec4u) -> vec4f {
    let m0 = f32(q.w) / TAU_Q_SCALE;
    let tr = exp(-m0);
    return vec4f((1.0 - tr) * (vec3f(q.xyz) / RAD_Q_SCALE / max(m0, 1e-6)), tr);
}

fn store_main_soa(pos: u32, a: vec4f, b: vec4f, w2: vec4f, box: vec4f) {
    seg_box[pos] = box;
    let ab = b.xy - a.xy;
    let len2 = dot(ab, ab);
    let inv_len = inverseSqrt(max(len2, 1e-8));
    let len_px = len2 * inv_len;
    seg_line[pos] = vec4f(a.xy, ab * inv_len);
    seg_dat[pos] = vec4f(len_px, inv_len, max(a.w, b.w) + PAD_EXTRA, min(a.z, b.z));
    seg_zw[pos] = vec4f(a.z, b.z - a.z, a.w, b.w - a.w);
    seg_col[pos] = w2;
}

fn load_batch_main(base: u32, count: u32, start: u32, lane: u32, overflow: bool, z_limit: f32, origin: vec2f) -> u32 {
    let batch = min(CACHE_SIZE, count - base);
    if overflow {
        if lane == 0u { atomicStore(&tile_batch_n, 0u); }
        workgroupBarrier();
    }
    if lane < batch {
        var s = base + lane;
        if !overflow { s = IdsIn[start + s]; }
        let a = ScreenSegs[3u * s];
        let b = ScreenSegs[3u * s + 1u];
        if overflow {
            if a.w >= 0.0 && min(a.z, b.z) < z_limit {
                let box = bounds(a, b);
                if all(box.zw >= origin) && all(box.xy <= origin + f32(TILE_SIZE)) {
                    let pos = atomicAdd(&tile_batch_n, 1u);
                    store_main_soa(pos, a, b, ScreenSegs[3u * s + 2u], box);
                }
            }
        } else if a.w < 0.0 || min(a.z, b.z) >= z_limit {
            seg_box[lane] = vec4f(1e9, 1e9, -1e9, -1e9);
        } else {
            store_main_soa(lane, a, b, ScreenSegs[3u * s + 2u], bounds(a, b));
        }
    }
    workgroupBarrier();
    if overflow { return atomicLoad(&tile_batch_n); }
    return batch;
}

fn store_replay_soa(pos: u32, a: vec4f, b: vec4f, w2: vec4f, box: vec4f) {
    r_box[pos] = box;
    let ab = b.xy - a.xy;
    let len2 = dot(ab, ab);
    let inv_len = inverseSqrt(max(len2, 1e-8));
    let len_px = len2 * inv_len;
    r_line[pos] = vec4f(a.xy, ab * inv_len);
    r_dat[pos] = vec4f(len_px, inv_len, max(a.w, b.w) + PAD_EXTRA, min(a.z, b.z));
    r_zw[pos] = vec4f(a.z, b.z - a.z, a.w, b.w - a.w);
    r_col[pos] = w2;
}

fn load_batch_replay(base: u32, count: u32, start: u32, lane: u32, overflow: bool, z_limit: f32, origin: vec2f) -> u32 {
    let batch = min(REPLAY_CACHE_SIZE, count - base);
    if overflow {
        if lane == 0u { atomicStore(&r_batch_n, 0u); }
        workgroupBarrier();
    }
    if lane < batch {
        var s = base + lane;
        if !overflow { s = IdsIn[start + s]; }
        let a = ScreenSegs[3u * s];
        let b = ScreenSegs[3u * s + 1u];
        if overflow {
            if a.w >= 0.0 && min(a.z, b.z) < z_limit {
                let box = bounds(a, b);
                if all(box.zw >= origin) && all(box.xy <= origin + f32(TILE_SIZE)) {
                    let pos = atomicAdd(&r_batch_n, 1u);
                    store_replay_soa(pos, a, b, ScreenSegs[3u * s + 2u], box);
                }
            }
        } else if a.w < 0.0 || min(a.z, b.z) >= z_limit {
            r_box[lane] = vec4f(1e9, 1e9, -1e9, -1e9);
        } else {
            store_replay_soa(lane, a, b, ScreenSegs[3u * s + 2u], bounds(a, b));
        }
    }
    workgroupBarrier();
    if overflow { return atomicLoad(&r_batch_n); }
    return batch;
}

// Pass A: Front K=8 + associative u32 1-pass linear-gradient tail closure.
// Empty tiles exit BEFORE Z texture load and BEFORE any workgroupBarrier!
@compute @workgroup_size(8, 8, 1)
fn tile_raster(@builtin(workgroup_id) wg: vec3u, @builtin(local_invocation_index) lane: u32,
               @builtin(global_invocation_id) gid: vec3u) {
    let grid = grid_size();
    if any(wg.xy >= grid) { return; }
    let tile = wg.y * grid.x + wg.x;
    let start = OffsetsIn[tile];
    let end = OffsetsIn[tile + 1u];
    let valid = all(gid.xy < sys::frame.size.xy);
    if end == start {
        if lane == 0u { atomicStore(&TileCursors[tile], 0u); }
        if valid { textureStore(HairResolved, vec2i(gid.xy), vec4f(0.0)); }
        return;
    }

    let center = vec2f(gid.xy) + 0.5;
    let origin = vec2f(wg.xy * TILE_SIZE);
    var face_z = 1.0;
    if valid { face_z = textureLoad(Z, vec2i(gid.xy), 0); }
    atomicMax(&tile_z_max_u, bitcast<u32>(face_z));
    if lane == 0u { atomicStore(&tile_needs_replay, 0u); }
    workgroupBarrier();
    if lane == 0u {
        var n = end - start;
        let overflow = end > MAX_TILE_REFS;
        if overflow {
            atomicAdd(&BinMeta[3], 1u);
            n = min(atomicLoad(&BinMeta[0]), MAX_SCREEN_SEGS);
        }
        let far_z = bitcast<f32>(atomicLoad(&tile_z_max_u));
        seg_box[0] = vec4f(f32(n), select(0.0, 1.0, overflow), far_z, 0.0);
    }
    let stream = workgroupUniformLoad(&seg_box[0]);
    let count = u32(stream.x);
    let overflow = stream.y > 0.0;
    let z_limit = stream.z + 0.00012;

    let empty = Hit(2.0, 0xffffffffu, 0u, 0u);
    var f0 = empty; var f1 = empty; var f2 = empty; var f3 = empty;
    var f4 = empty; var f5 = empty; var f6 = empty; var f7 = empty;
    var tail = vec4u(0u);
    var tz_q = 0u;
    var tlz_q = 0u;
    var lum_min = 65504.0;
    var lum_max = 0.0;
    var z_min = 2.0;
    var z_max = 0.0;

    for (var base = 0u; base < count; base += CACHE_SIZE) {
        let cached = load_batch_main(base, count, start, lane, overflow, z_limit, origin);
        if valid {
            for (var j = 0u; j < cached; j++) {
                let box = seg_box[j];
                if any(center < box.xy) || any(center > box.zw) { continue; }
                var hit = sample_soa(seg_line[j], seg_dat[j], seg_zw[j], seg_col[j], center, face_z);
                if hit.z >= 1.5 { continue; }
                if closer(hit, f7) {
                    let ev = f7;
                    if closer(hit, f3) {
                        f7 = f6; f6 = f5; f5 = f4; f4 = f3;
                        if closer(hit, f1) {
                            f3 = f2; f2 = f1;
                            if closer(hit, f0) { f1 = f0; f0 = hit; } else { f1 = hit; }
                        } else {
                            if closer(hit, f2) { f3 = f2; f2 = hit; } else { f3 = hit; }
                        }
                    } else {
                        if closer(hit, f5) {
                            f7 = f6; f6 = f5;
                            if closer(hit, f4) { f5 = f4; f4 = hit; } else { f5 = hit; }
                        } else {
                            if closer(hit, f6) { f7 = f6; f6 = hit; } else { f7 = hit; }
                        }
                    }
                    hit = ev;
                    if hit.z >= 1.5 { continue; }
                }
                let ce = rgba(hit);
                let tau = fast_tau(ce.a);
                let tc = min(tau * ce.rgb, vec3f(40.0));
                let d_rel = saturate((z_limit - hit.z) * 2.0);
                let lum = dot(ce.rgb, vec3f(0.2126, 0.7152, 0.0722));
                let tl = min(tau * lum, 40.0);
                tail += vec4u(round(vec4f(tc * RAD_Q_SCALE, tau * TAU_Q_SCALE)));
                tz_q += u32(round(tau * d_rel * TZ_REL_SCALE));
                tlz_q += u32(round(tl * d_rel * TLZ_REL_SCALE));
                lum_min = min(lum_min, lum);
                lum_max = max(lum_max, lum);
                z_min = min(z_min, hit.z);
                z_max = max(z_max, hit.z);
            }
        }
        workgroupBarrier();
    }

    var c_front = vec3f(0.0);
    var t_k = 1.0;
    if valid {
        var c = rgba(f0); c_front += t_k * c.a * c.rgb; t_k *= 1.0 - c.a;
        c = rgba(f1); c_front += t_k * c.a * c.rgb; t_k *= 1.0 - c.a;
        c = rgba(f2); c_front += t_k * c.a * c.rgb; t_k *= 1.0 - c.a;
        c = rgba(f3); c_front += t_k * c.a * c.rgb; t_k *= 1.0 - c.a;
        c = rgba(f4); c_front += t_k * c.a * c.rgb; t_k *= 1.0 - c.a;
        c = rgba(f5); c_front += t_k * c.a * c.rgb; t_k *= 1.0 - c.a;
        c = rgba(f6); c_front += t_k * c.a * c.rgb; t_k *= 1.0 - c.a;
        c = rgba(f7); c_front += t_k * c.a * c.rgb; t_k *= 1.0 - c.a;
    }

    // Associative u32 relative-depth 1-pass linear-gradient tail closure + perceptual HDR Pass-B trigger.
    let m0 = f32(tail.w) / TAU_Q_SCALE;
    let tr = exp(-m0);
    let inv_m0 = 1.0 / max(m0, 1e-6);
    let c_bar = (vec3f(tail.xyz) / RAD_Q_SCALE) * inv_m0;
    let luma_w = vec3f(0.2126, 0.7152, 0.0722);
    let lum_bar = dot(c_bar, luma_w);
    let dz = z_max - z_min;
    let d_hi = saturate((z_limit - z_min) * 2.0);
    let d_lo = saturate((z_limit - z_max) * 2.0);
    let dd = d_hi - d_lo;
    var delta_l = 0.0;
    var c_eff = c_bar;
    if m0 > 1e-4 && dd > 1e-5 && (lum_max - lum_min) > 1e-4 {
        let d_bar = (f32(tz_q) / TZ_REL_SCALE) * inv_m0;
        let raw_cov = (f32(tlz_q) / TLZ_REL_SCALE) * inv_m0 - lum_bar * d_bar;
        let cov_lim = 0.5 * dd * (lum_max - lum_min);
        let cov_ld = clamp(raw_cov, -cov_lim, cov_lim);
        let slope_d = cov_ld / max(dd * dd * (1.0 / 12.0), 1e-10);
        let mean_u_bl = (1.0 - (1.0 + m0) * tr) / max(m0 * (1.0 - tr), 1e-6);
        let d_eff = d_hi - dd * mean_u_bl;
        delta_l = slope_d * (d_eff - d_bar);
        let lb = max(lum_bar, 1e-5);
        let scale = clamp(1.0 + delta_l / lb, lum_min / lb, lum_max / lb);
        c_eff = c_bar * scale;
    }
    let lum_eff = dot(c_eff, luma_w);
    let lum_front = dot(c_front, luma_w);
    let w_tail = t_k * (1.0 - tr);
    let denom = max(lum_front + w_tail * lum_eff, 0.22);
    let need_backlit = ((-delta_l) * w_tail / denom) > REPLAY_NEG_THRESH;
    let need_spike = ((min(lum_max, 1.4) - max(lum_eff, lum_bar)) * w_tail / denom) > REPLAY_PEAK_THRESH;
    let replay = valid && m0 > 0.08 && dz > 1e-7 && (need_backlit || need_spike);
    if replay { atomicStore(&tile_needs_replay, 1u); }
    workgroupBarrier();
    if lane == 0u {
        let flag = atomicLoad(&tile_needs_replay);
        atomicStore(&TileCursors[tile], flag);
        if flag != 0u { atomicAdd(&BinMeta[4], 1u); }
        seg_box[0] = vec4f(f32(flag));
    }
    let any_replay = workgroupUniformLoad(&seg_box[0]).x > 0.0;

    if valid {
        let back_rgb = (1.0 - tr) * c_eff;
        let result = vec4f(c_front + t_k * back_rgb, clamp(1.0 - t_k * tr, 0.0, 1.0));
        textureStore(HairResolved, vec2i(gid.xy), select(vec4f(0.0), result, abs(result) <= vec4f(65504.0)));
        if any_replay {
            let px_idx = gid.y * 1024u + gid.x;
            if px_idx < MAX_REPLAY_PIXELS {
                if replay {
                    ReplayStateOut[2u * px_idx] = vec4f(f7.z, bitcast<f32>(f7.id), z_min, z_max);
                    ReplayStateOut[2u * px_idx + 1u] = vec4f(c_front, t_k);
                } else {
                    ReplayStateOut[2u * px_idx] = vec4f(2.0, 0.0, 2.0, 0.0);
                }
            }
        }
    }
}

// Pass B: Selective local-metric-depth 8-bin ordered tail histogram ONLY (2.5 KiB shmem, zero f0..f7).
@compute @workgroup_size(8, 8, 1)
fn tile_replay(@builtin(workgroup_id) wg: vec3u, @builtin(local_invocation_index) lane: u32,
               @builtin(global_invocation_id) gid: vec3u) {
    let grid = grid_size();
    if any(wg.xy >= grid) { return; }
    let tile = wg.y * grid.x + wg.x;
    if ReplayFlagsIn[tile] == 0u { return; }

    let start = OffsetsIn[tile];
    let end = OffsetsIn[tile + 1u];
    let valid = all(gid.xy < sys::frame.size.xy);
    let center = vec2f(gid.xy) + 0.5;
    let origin = vec2f(wg.xy * TILE_SIZE);
    var face_z = 1.0;
    if valid { face_z = textureLoad(Z, vec2i(gid.xy), 0); }
    atomicMax(&r_z_max_u, bitcast<u32>(face_z));
    workgroupBarrier();
    if lane == 0u {
        var n = end - start;
        let overflow = end > MAX_TILE_REFS;
        if overflow && n != 0u { n = min(MetaIn[0], MAX_SCREEN_SEGS); }
        let far_z = bitcast<f32>(atomicLoad(&r_z_max_u));
        r_box[0] = vec4f(f32(n), select(0.0, 1.0, overflow), far_z, 0.0);
    }
    let stream = workgroupUniformLoad(&r_box[0]);
    let count = u32(stream.x);
    let overflow = stream.y > 0.0;
    let z_limit = stream.z + 0.00012;
    if count == 0u { return; }

    let px_idx = gid.y * 1024u + gid.x;
    var st0 = vec4f(2.0, 0.0, 2.0, 0.0);
    var st1 = vec4f(0.0);
    if valid && px_idx < MAX_REPLAY_PIXELS {
        st0 = ReplayStateIn[2u * px_idx];
        st1 = ReplayStateIn[2u * px_idx + 1u];
    }
    let replay = valid && st0.x < 1.5 && (st0.w - st0.z) > 1e-7;
    let cut_z = st0.x;
    let cut_id = bitcast<u32>(st0.y);
    let z_min = st0.z;
    let inv_span = 8.0 / max(st0.w - st0.z, 1e-7);

    var b0 = vec4u(0u); var b1 = vec4u(0u); var b2 = vec4u(0u); var b3 = vec4u(0u);
    var b4 = vec4u(0u); var b5 = vec4u(0u); var b6 = vec4u(0u); var b7 = vec4u(0u);
    for (var base = 0u; base < count; base += REPLAY_CACHE_SIZE) {
        let cached = load_batch_replay(base, count, start, lane, overflow, z_limit, origin);
        if replay {
            for (var j = 0u; j < cached; j++) {
                let box = r_box[j];
                if any(center < box.xy) || any(center > box.zw) { continue; }
                let hit = sample_soa(r_line[j], r_dat[j], r_zw[j], r_col[j], center, face_z);
                if hit.z >= 1.5 || !closer_zi(cut_z, cut_id, hit.z, hit.id) { continue; }
                let bi = min(7u, u32(clamp((hit.z - z_min) * inv_span, 0.0, 7.9999)));
                let ce = rgba(hit);
                let m = moments(ce.rgb, ce.a);
                switch bi {
                    case 0u: { b0 += m; }
                    case 1u: { b1 += m; }
                    case 2u: { b2 += m; }
                    case 3u: { b3 += m; }
                    case 4u: { b4 += m; }
                    case 5u: { b5 += m; }
                    case 6u: { b6 += m; }
                    default: { b7 += m; }
                }
            }
        }
        workgroupBarrier();
    }

    if replay {
        var back = vec4f(0.0, 0.0, 0.0, 1.0);
        var lr = resolve_moments(b0); back = vec4f(back.rgb + back.w * lr.rgb, back.w * lr.w);
        lr = resolve_moments(b1); back = vec4f(back.rgb + back.w * lr.rgb, back.w * lr.w);
        lr = resolve_moments(b2); back = vec4f(back.rgb + back.w * lr.rgb, back.w * lr.w);
        lr = resolve_moments(b3); back = vec4f(back.rgb + back.w * lr.rgb, back.w * lr.w);
        lr = resolve_moments(b4); back = vec4f(back.rgb + back.w * lr.rgb, back.w * lr.w);
        lr = resolve_moments(b5); back = vec4f(back.rgb + back.w * lr.rgb, back.w * lr.w);
        lr = resolve_moments(b6); back = vec4f(back.rgb + back.w * lr.rgb, back.w * lr.w);
        lr = resolve_moments(b7); back = vec4f(back.rgb + back.w * lr.rgb, back.w * lr.w);
        let result = vec4f(st1.rgb + st1.w * back.rgb, clamp(1.0 - st1.w * back.w, 0.0, 1.0));
        textureStore(HairResolved, vec2i(gid.xy), select(vec4f(0.0), result, abs(result) <= vec4f(65504.0)));
    }
}
