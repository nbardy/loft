//@import "../../../stdlib/core/frame_uniform.wgsl" as sys
//@import "../../../stdlib/groom/curve.wgsl" as curve
//@import "../../../stdlib/materials/hair_marschner.wgsl" as chiang
//@import "../../astra_ultra_cook_6/m08_unified_hero/m08_shared.wgsl" as scene
//@import "./hair_layout.wgsl" as layout

// Body is in cm, the groom and both decoded depths in mm. FrameData follows M08.
// Color, full-frame pair diagnostics and fixed readback probes are different entry points.
@group(1) @binding(0) var<storage, read> Body: array<vec4f>;
@group(1) @binding(1) var<storage, read> Faces: array<u32>;
@group(1) @binding(2) var<storage, read> FrameData: array<vec4f>;
@group(1) @binding(3) var<storage, read> Roots: array<vec4f>;
@group(1) @binding(4) var<storage, read> Knots: array<vec4f>;
@group(1) @binding(5) var<storage, read> Live: array<vec4f>;
@group(1) @binding(6) var<storage, read> Links: array<vec4f>;
@group(1) @binding(7) var<storage, read> Segments: array<vec4u>;
@group(1) @binding(8) var<storage, read> Masks: array<u32>;
@group(1) @binding(9) var<storage, read> Deep: array<u32>;
@group(1) @binding(10) var<storage, read> HairChiangLUT: array<vec4f>;
@group(1) @binding(11) var<storage, read> LockVisibilityLUT: array<u32>;
@group(1) @binding(12) var<storage, read> Lit: array<vec4f>;
@group(1) @binding(13) var<storage, read> DomeAlbedo: array<vec4f>;

@group(2) @binding(0) var<storage, read_write> LiveOut: array<vec4f>;
@group(2) @binding(1) var<storage, read_write> SegmentOut: array<vec4u>;
@group(2) @binding(2) var<storage, read_write> MaskOut: array<atomic<u32>>;
@group(2) @binding(3) var<storage, read_write> DeepOut: array<u32>;
@group(2) @binding(4) var<storage, read_write> LitOut: array<vec4f>;
@group(2) @binding(5) var<storage, read_write> GapOut: array<u32>;

@group(3) @binding(0) var KeyZ: texture_depth_2d;
@group(3) @binding(1) var Z: texture_depth_2d;
@group(3) @binding(2) var HairSolidZ: texture_depth_2d;
@group(3) @binding(3) var FineOut: texture_storage_2d<rgba16float, write>;
@group(1) @binding(14) var<storage, read> ShadowLinks: array<vec4f>;
@group(1) @binding(15) var<storage, read> KeyFaces: array<u32>;
@group(1) @binding(16) var<storage, read> Normals: array<vec4f>;
@group(1) @binding(17) var<storage, read> Gap: array<u32>;
@group(1) @binding(18) var<storage, read> Probe: array<vec4f>;
@group(1) @binding(19) var<storage, read> GapReference: array<u32>;
@group(2) @binding(6) var<storage, read_write> Verdict: array<vec4f>;
@group(3) @binding(4) var Fine: texture_2d<f32>;
@group(3) @binding(5) var Plate: texture_2d<f32>;
@group(3) @binding(6) var HairSolid: texture_2d<f32>;
@group(3) @binding(7) var Light: texture_depth_2d;

// 16x16 parent: 1024 transposed words, sixteen 32-word directories, then
// 64 triples of page, column and row masks for 2x2 microtiles. The baker
// enforces the 32^3 span limit. A hot microtile cannot drop any of them.
const CAMERA_STRIDE = 1728u;
const LIGHT_BASE = 4096u * CAMERA_STRIDE;
const LIGHT_STRIDE = 1089u;

fn rig() -> scene::RigEnvironment { return scene::get_rig_env(u32(round(FrameData[2].w))); }
fn eye() -> vec3f { return scene::camera_eye(FrameData[12], FrameData[13]) * 10.0; }
fn camera(p: vec3f) -> vec4f {
    return scene::project_pt(p * 0.1, FrameData[12], FrameData[13], vec2u(1024u));
}
fn light(p: vec3f) -> vec4f { return scene::light_clip_dir(p * 0.1, rig().key.dir); }
fn raster(c: vec4f, half_size: f32) -> vec2f {
    return (1.0 + vec2f(c.x, -c.y) / c.w) * half_size;
}
fn lag() -> vec2f {
    return clamp(FrameData[scene::FD_HAIR_CTRL].yz, vec2f(-1.0), vec2f(1.0));
}

fn load_face_depth_at_1024(px1024: vec2i) -> f32 {
    let dims = vec2i(textureDimensions(Z));
    let uv = (vec2f(px1024) + 0.5) / 1024.0;
    let at = clamp(vec2i(floor(uv * vec2f(dims))), vec2i(0), dims - vec2i(1));
    return textureLoad(Z, at, 0);
}

fn transport(n: vec3f, a: vec3f, b: vec3f) -> vec3f {
    let v = cross(a, b);
    let c = dot(a, b);
    var q = n;
    if c > -0.99999 { q += cross(v, n) + cross(v, cross(v, n)) / (1.0 + c); }
    return normalize(q - b * dot(q, b));
}

@compute @workgroup_size(64)
fn comb_guides(@builtin(global_invocation_id) id: vec3u) {
    if id.x >= layout::ROOT_COUNT { return; }
    let h = 3u * id.x;
    let f = vec3u(Roots[h].xyz);
    let start = u32(Roots[h].w);
    let bc = Roots[h + 1u].xyz;
    let count = u32(Roots[h + 1u].w);
    let a = Body[f.x].xyz;
    let b = Body[f.y].xyz;
    let c = Body[f.z].xyz;
    let frame = curve::basis(a, b, c);
    let root = (a * bc.x + b * bc.y + c * bc.z) * 10.0;
    let wind = vec3f(clamp(FrameData[scene::FD_HAIR_CTRL].x, -5.0, 5.0), 0.0, 0.0);
    var points: array<vec3f, 16>;
    points[0] = root;
    for (var k = 1u; k < count; k++) {
        let local = Knots[start + k].xyz;
        if count > 6u && wind.x != 0.0 {
            let step = frame * (local - Knots[start + k - 1u].xyz);
            let w = f32(2u * k - 1u) / f32((count - 1u) * (count - 1u));
            points[k] = curve::follow(points[k - 1u], step, wind * w);
        } else {
            points[k] = root + frame * local;
        }
    }
    var last = normalize(points[1] - root);
    var n = frame * Roots[h + 2u].xyz;
    let seed = f32((id.x * 2654435761u) >> 16u) / 65535.0;
    let pigment = select(0.18 + 0.24 * seed, 0.32 + 0.62 * seed, count > 6u);
    let surface = frame[2] * sign(dot(frame[2], last));
    let env = rig();
    for (var k = 0u; k < count; k++) {
        let t = normalize(points[min(k + 1u, count - 1u)] - points[max(1u, k) - 1u]);
        n = transport(n, last, t);
        last = t;
        let u = f32(k) / f32(count - 1u);
        let horizon = 0.11 * sqrt(max(0.0, dot(points[k] - root, surface)));
        let fill = smoothstep(-0.25, 0.22, dot(surface, env.fill.dir) + horizon);
        let rim = smoothstep(-0.18, 0.24, dot(surface, env.rim.dir) + horizon);
        let j = 3u * (start + k);
        LiveOut[j] = vec4f(points[k], Knots[start + k].w);
        LiveOut[j + 1u] = vec4f(t, pigment * (0.68 + 0.32 * u));
        LiveOut[j + 2u] = vec4f(n, round(fill * 255.0) + 256.0 * round(rim * 255.0));
    }
}

const CIRCLE = array<vec2f, 8>(
    vec2f(1.0, 0.0), vec2f(0.70710678, 0.70710678), vec2f(0.0, 1.0),
    vec2f(-0.70710678, 0.70710678), vec2f(-1.0, 0.0), vec2f(-0.70710678, -0.70710678),
    vec2f(0.0, -1.0), vec2f(0.70710678, -0.70710678)
);

struct Ring { p: vec3f, knot: u32, uv: vec2f }

fn ring_scaled(j: u32, rad_scale: f32, taper_root: bool) -> Ring {
    let cell = j % 768u;
    let v = cell % 6u;
    var cp = cell / 48u + u32(v == 2u || v >= 4u);
    var side = cell / 6u % 8u + u32(v == 1u || v == 2u || v == 4u);
    var scale = rad_scale;
    if cell >= 720u {
        cp = select(0u, 15u, cell >= 744u);
        side = (cell / 3u) % 8u + u32(cell % 3u == 2u);
        scale = select(rad_scale, 0.0, cell % 3u == 0u);
    }
    if taper_root && cp == 0u {
        scale *= 0.45;
    }
    let i = (j / 768u) * 16u + cp;
    let p = Live[3u * i];
    let t = Live[3u * i + 1u].xyz;
    let n = Live[3u * i + 2u].xyz;
    let q = CIRCLE[side & 7u];
    let offset = n * q.x + 0.62 * cross(t, n) * q.y;
    return Ring(p.xyz + p.w * scale * offset, i, vec2f(f32(side) * 0.125, f32(cp) / 15.0));
}

// At the light's 2.03 mm pitch, five joined quads replace a closed tube.
// Evaluate the support of the transported ellipse transverse to the key ray.
// The forward offset approximates the visible wall without changing its width.
fn strip_vertex(j: u32) -> vec4f {
    let key = rig().key.dir;
    let v = j % 6u;
    let cp = ((j % 30u) / 6u + u32(v == 2u || v >= 4u)) * 3u;
    let k = 3u * (16u * (j / 30u) + cp);
    let p = Live[k];
    let t = Live[k + 1u].xyz;
    let n = Live[k + 2u].xyz;
    let side = scene::safe_norm3(cross(key, t), n);
    let minor = 0.62 * cross(t, n);
    let width = length(vec2f(dot(side, n), dot(side, minor)));
    let depth = length(vec2f(dot(key, n), dot(key, minor)));
    let sign_x = select(-1.0, 1.0, v == 1u || v == 2u || v == 4u);
    return scene::light_clip_dir((p.xyz + p.w * (sign_x * width * side + 0.70 * depth * key)) * 0.1, key);
}

@vertex fn vs_key(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    if i < layout::KEY_INDICES {
        return scene::light_clip_dir(Body[KeyFaces[i]].xyz, rig().key.dir);
    }
    return strip_vertex(i - layout::KEY_INDICES);
}

// The integrated rig already draws the same key-space head into Light.
@vertex fn vs_key_strips(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return strip_vertex(i);
}
@fragment fn fs_depth() {}

struct Projection {
    a: vec4f, b: vec4f,
    axis: vec4f,
    cuts: vec4f,
}

fn projected(p: vec4f, sun: bool) -> vec4f {
    if sun {
        let c = light(p.xyz);
        return vec4f(raster(c, 128.0), 680.0 * c.z, p.w * (256.0 / 520.0));
    }
    let c = camera(p.xyz);
    return vec4f(raster(c, 512.0), 10.0 * c.w, p.w * 512.0 * 9.5 / (max(1.0, FrameData[12].z) * c.w));
}

fn direction(p: vec3f, t: vec3f, sun: bool) -> vec2f {
    let d = projected(vec4f(p + t, 1.0), sun).xy - projected(vec4f(p - t, 1.0), sun).xy;
    return d * inverseSqrt(max(dot(d, d), 1e-12));
}

fn project_span(info: vec4f, end: u32, sun: bool) -> Projection {
    let j = u32(info.x) * 3u;
    let p = Live[j];
    let q = Live[3u * end];
    let a = projected(p, sun);
    let b = projected(q, sun);
    let d = b.xy - a.xy;
    let inv = 1.0 / max(dot(d, d), 1e-12);
    let v = d * sqrt(inv);
    var row = -1.0;
    if info.w >= 0.0 {
        let t = normalize(q.xyz - p.xyz);
        let n0 = Live[j + 2u].xyz + Live[3u * end + 2u].xyz;
        let n = normalize(n0 - t * dot(t, n0));
        let view = select(eye() - 0.5 * (p.xyz + q.xyz), rig().key.dir, sun);
        let transverse = cross(view, t);
        let theta = atan2(dot(transverse, cross(t, n)), dot(transverse, n) + 1e-18);
        row = 512.0 * info.w + f32(u32(floor(512.0 * fract(theta / scene::PI) + 0.5)) & 511u);
    }
    let c0 = select(direction(p.xyz, Live[j + 1u].xyz, sun), v, info.y > 0.5);
    let c1 = select(direction(q.xyz, Live[3u * end + 1u].xyz, sun), v, info.z > 0.5);
    return Projection(a, b, vec4f(-v.y, v.x, row, inv), vec4f(c0, c1));
}

fn along(s: Projection, p: vec2f) -> f32 {
    return saturate(dot(p - s.a.xy, s.b.xy - s.a.xy) * s.axis.w);
}

fn norm1(n: vec2f) -> f32 { return abs(n.x) + abs(n.y); }

fn touches(s: Projection, c: vec2f, h: f32) -> bool {
    return abs(dot(c - s.a.xy, s.axis.xy)) <= max(s.a.w, s.b.w) + h * norm1(s.axis.xy)
        && dot(c - s.a.xy, s.cuts.xy) >= -h * norm1(s.cuts.xy)
        && dot(c - s.b.xy, s.cuts.zw) <= h * norm1(s.cuts.zw);
}

@compute @workgroup_size(256)
fn clear_visibility(@builtin(global_invocation_id) tid: vec3u) {
    atomicStore(&MaskOut[tid.x], 0u);
}

struct Tile { base: u32, dir: u32, micro: u32 }

fn camera_tile(px: vec2u) -> Tile {
    let tile = CAMERA_STRIDE * ((px.x >> 4u) + 64u * (px.y >> 4u));
    let local = px & vec2u(15u);
    let mid = (local.x >> 2u) + 4u * (local.y >> 2u);
    let micro = (local.x >> 1u) + 8u * (local.y >> 1u);
    return Tile(tile, tile + 1024u + 32u * mid, tile + 1536u + 3u * micro);
}

fn bin_camera(i: u32, shift: vec2f, pair: bool) {
    let info = Links[i];
    let s = project_span(info, u32(info.x) + 1u, false);
    let j = 3u * i;
    // 48 B, including the lighting index. Put depth first for a single-load reject.
    let cuts = vec2u(pack2x16snorm(s.cuts.xy), pack2x16snorm(s.cuts.zw));
    SegmentOut[j] = bitcast<vec4u>(vec4f(s.a.zw, s.b.zw));
    SegmentOut[j + 1u] = bitcast<vec4u>(vec4f(s.a.xy, s.b.xy));
    SegmentOut[j + 2u] = vec4u(cuts, u32(s.axis.z + 1.0), u32(info.x));
    // Bin the same quantized end planes that the resolve tests at each pixel.
    let c = Projection(s.a, s.b, s.axis, vec4f(unpack2x16snorm(cuts.x), unpack2x16snorm(cuts.y)));
    let pad = vec2f(1.0 + 1.5 * max(s.a.w, s.b.w)) + abs(shift);
    let lo = max(vec2i(0), vec2i(floor((min(s.a.xy, s.b.xy) - pad) * 0.5)));
    let hi = min(vec2i(511), vec2i(floor((max(s.a.xy, s.b.xy) + pad) * 0.5)));
    let page = i >> 10u;
    let column = i & 31u;
    for (var y = lo.y; y <= hi.y; y++) {
        for (var x = lo.x; x <= hi.x; x++) {
            let center = vec2f(f32(x), f32(y)) * 2.0 + 1.0;
            if !touches(c, center, 1.0) && (!pair || !touches(c, center + shift, 1.0)) { continue; }
            let tile = camera_tile(2u * vec2u(u32(x), u32(y)));
            // Sharing the words between children can add candidates, never lose them.
            atomicOr(&MaskOut[tile.base + 32u * page + column], 1u << ((i >> 5u) & 31u));
            atomicOr(&MaskOut[tile.dir + page], 1u << column);
            atomicOr(&MaskOut[tile.micro], 1u << page);
            atomicOr(&MaskOut[tile.micro + 1u], 1u << column);
            atomicOr(&MaskOut[tile.micro + 2u], 1u << ((i >> 5u) & 31u));
        }
    }
}

fn bin_light(i: u32) {
    let link = ShadowLinks[i];
    let caps = u32(link.z);
    let info = vec4f(link.x, f32(caps & 1u), f32(caps >> 1u), link.w);
    let l = project_span(info, u32(link.y), true);
    let j = 3u * layout::SPANS + 4u * i;
    SegmentOut[j] = bitcast<vec4u>(l.a);
    SegmentOut[j + 1u] = bitcast<vec4u>(l.b);
    SegmentOut[j + 2u] = bitcast<vec4u>(l.axis);
    SegmentOut[j + 3u] = bitcast<vec4u>(l.cuts);
    let ext = 1.0 + 1.5 * max(l.a.w, l.b.w);
    let low = max(vec2i(0), vec2i(floor((min(l.a.xy, l.b.xy) - ext) / 8.0)));
    let high = min(vec2i(31), vec2i(floor((max(l.a.xy, l.b.xy) + ext) / 8.0)));
    for (var y = low.y; y <= high.y; y++) {
        for (var x = low.x; x <= high.x; x++) {
            if !touches(l, vec2f(f32(x), f32(y)) * 8.0 + 4.0, 4.0) { continue; }
            let tile = LIGHT_BASE + LIGHT_STRIDE * u32(x + 32 * y);
            let t = tile + 1u + (i & 63u);
            atomicOr(&MaskOut[tile], 1u);
            atomicOr(&MaskOut[t], 1u << (i >> 11u));
            atomicOr(&MaskOut[t + 64u + 64u * (i >> 11u)], 1u << ((i >> 6u) & 31u));
        }
    }
}

@compute @workgroup_size(64)
fn expand_and_bin(@builtin(global_invocation_id) tid: vec3u) {
    if tid.x < layout::SPANS { bin_camera(tid.x, vec2f(0.0), false); }
    if tid.x < layout::SHADOW_SPANS { bin_light(tid.x); }
}

@compute @workgroup_size(64)
fn expand_for_gap(@builtin(global_invocation_id) tid: vec3u) {
    if tid.x < layout::SPANS { bin_camera(tid.x, lag(), true); }
    if tid.x < layout::SHADOW_SPANS { bin_light(tid.x); }
}

fn bounds(i: u32) -> vec2f {
    let v = LockVisibilityLUT[i];
    return vec2f(f32(v & 65535u), f32(v >> 16u)) * (2.0 / 65535.0) - 1.0;
}

fn cdf(x: vec4f, ab: vec2f) -> vec4f {
    let s = max(vec4f(0.0), 0.5 * (ab.x + ab.y) - abs(x));
    let t = min(s, vec4f(ab.y));
    let tail = (0.5 * t * t / max(ab.y, 1e-8) + s - t) / max(ab.x, 1e-8);
    return select(tail, 1.0 - tail, x >= vec4f(0.0));
}

fn widths(n: vec2f) -> vec2f {
    let v = abs(n);
    return vec2f(max(v.x, v.y), min(v.x, v.y));
}

fn shadow_box(s: Projection, p: vec2f, r: f32) -> f32 {
    let d = dot(p - s.a.xy, s.axis.xy);
    let ab = widths(s.axis.xy);
    let c0 = dot(p - s.a.xy, s.cuts.xy);
    let c1 = dot(p - s.b.xy, s.cuts.zw);
    let length_weight = saturate(0.5 + c0) - saturate(0.5 + c1);
    if length_weight <= 0.0 { return 0.0; }
    if s.axis.z < 0.0 {
        let f = cdf(vec4f(-r - d, r - d, 0.0, 0.0), ab);
        return length_weight * (f.y - f.x);
    }
    let row = u32(s.axis.z);
    var sum = 0.0;
    // Integrate two sorted intervals per vec4 CDF. A zero-width final
    // interval contributes exactly zero, including at the last LUT row.
    let end = LockVisibilityLUT[row + 1u];
    for (var i = LockVisibilityLUT[row]; i < end; i += 2u) {
        var uv = vec4f(bounds(i), 0.0, 0.0);
        if i + 1u < end {
            let second = bounds(i + 1u);
            uv.z = second.x;
            uv.w = second.y;
        }
        let f = cdf(uv * r - d, ab);
        sum += (f.y - f.x) + (f.w - f.z);
    }
    return saturate(length_weight * sum);
}

var<workgroup> bins: array<atomic<u32>, 320>;

fn deposit(pixel: u32, z: f32, opacity: f32) {
    let tau = u32(round(2047.0 * min(8.0, -log(max(1e-5, 1.0 - opacity)))));
    if tau == 0u { return; }
    let depth = u32(clamp(round(z * 256.0), 0.0, 262142.0));
    var event = (depth << 14u) | tau;
    for (var i = 0u; i < 3u; i++) {
        let old = atomicMin(&bins[pixel + i * 64u], event);
        if old == 0xffffffffu { return; }
        event = max(event, old);
    }
    atomicMin(&bins[pixel + 192u], event >> 14u);
    atomicAdd(&bins[pixel + 256u], event & 16383u);
}

fn clip_row(x: vec2f, dx: f32, v: f32) -> vec2f {
    if abs(dx) < 1e-12 { return select(vec2f(1.0, 0.0), x, v >= -1e-6); }
    let b = -v / dx;
    if dx > 0.0 { return vec2f(max(x.x, b), x.y); }
    return vec2f(x.x, min(x.y, b));
}

fn scan_rows(s: Projection, origin: vec2f) {
    let a = s.a.xy - origin;
    let b = s.b.xy - origin;
    let n = s.axis.xy;
    let r = max(s.a.w, s.b.w);
    let ext = 1.0 + 1.5 * r;
    let reach = r + 0.5 * norm1(n);
    let lo = max(vec2f(0.0), min(a, b) - ext);
    let hi = min(vec2f(7.0), max(a, b) + ext);
    for (var y = i32(ceil(lo.y)); y <= i32(floor(hi.y)); y++) {
        let row = vec2f(0.0, f32(y));
        let d = dot(row - a, n);
        var x = clip_row(vec2f(lo.x, hi.x), n.x, reach + d);
        x = clip_row(x, -n.x, reach - d);
        x = clip_row(x, s.cuts.x, dot(row - a, s.cuts.xy) + 0.5);
        x = clip_row(x, -s.cuts.z, 0.5 - dot(row - b, s.cuts.zw));
        for (var k = i32(ceil(x.x)); k <= i32(floor(x.y)); k++) {
            let p = origin + vec2f(f32(k), f32(y));
            let t = along(s, p);
            let alpha = shadow_box(s, p, mix(s.a.w, s.b.w, t));
            if alpha > 0.0 { deposit(u32(k + 8 * y), mix(s.a.z, s.b.z, t), alpha); }
        }
    }
}

// An empty tile still writes its clear sentinel. Otherwise a moving lock
// leaves its optical tail in a later frame. Lane 0 broadcasts a uniform branch
// before the two barriers that guard the shared insertion cascade.
var<workgroup> occupied: u32;

@compute @workgroup_size(64)
fn deep_opacity(@builtin(workgroup_id) tile: vec3u, @builtin(local_invocation_index) lane: u32) {
    let base = LIGHT_BASE + LIGHT_STRIDE * (tile.x + 32u * tile.y);
    let origin = tile.xy * 8u;
    let dst = 5u * (origin.x + (lane & 7u) + 256u * (origin.y + (lane >> 3u)));
    if lane == 0u { occupied = Masks[base]; }
    if workgroupUniformLoad(&occupied) == 0u {
        for (var k = 0u; k < 4u; k++) { DeepOut[dst + k] = 0xffffffffu; }
        DeepOut[dst + 4u] = 0u;
        return;
    }
    for (var k = 0u; k < 4u; k++) { atomicStore(&bins[lane + 64u * k], 0xffffffffu); }
    atomicStore(&bins[lane + 256u], 0u);
    workgroupBarrier();
    let t = base + 1u + lane;
    var directory = Masks[t];
    while directory != 0u {
        let page = firstTrailingBit(directory);
        directory &= directory - 1u;
        var bits = Masks[t + 64u + 64u * page];
        while bits != 0u {
            let id = lane + 64u * firstTrailingBit(bits) + 2048u * page;
            bits &= bits - 1u;
            let j = 3u * layout::SPANS + 4u * id;
            let s = Projection(bitcast<vec4f>(Segments[j]), bitcast<vec4f>(Segments[j + 1u]),
                               bitcast<vec4f>(Segments[j + 2u]), bitcast<vec4f>(Segments[j + 3u]));
            scan_rows(s, vec2f(origin) + 0.5);
        }
    }
    workgroupBarrier();
    for (var k = 0u; k < 5u; k++) { DeepOut[dst + k] = atomicLoad(&bins[lane + 64u * k]); }
}

fn key_visibility(p: vec3f, slope: vec2f) -> f32 {
    let sc = light(p);
    let px = raster(sc, 128.0) - 0.5;
    let origin = vec2i(floor(px));
    let frac = fract(px);
    var sum = 0.0;
    for (var j = 0u; j < 4u; j++) {
        let d = vec2i(i32(j & 1u), i32(j >> 1u));
        let texel = clamp(origin + d, vec2i(0), vec2i(255));
        let w = select(1.0 - frac, frac, d == vec2i(1));
        let receiver = 680.0 * sc.z + dot(slope, vec2f(d) - frac);
        let threshold = u32(max(0.0, (receiver - 0.055) * 256.0));
        let base = 5u * u32(texel.x + texel.y * 256);
        var tau = 0u;
        for (var k = 0u; k < 3u; k++) {
            let event = Deep[base + k];
            tau += select(0u, event & 16383u, (event >> 14u) < threshold);
        }
        tau += select(0u, Deep[base + 4u], Deep[base + 3u] < threshold);
        let opaque = smoothstep(-1.35, -0.045, 680.0 * textureLoad(KeyZ, texel, 0) - receiver);
        sum += w.x * w.y * opaque * exp(-f32(tau) / 2047.0);
    }
    return sum;
}

fn fetch_q(uv: vec2f, channel: u32) -> vec4f {
    let cell = min(vec2u(uv), vec2u(511u, 255u));
    let f = uv - vec2f(cell);
    let i = (cell.y * 513u + cell.x) * 3u + channel;
    return mix(mix(HairChiangLUT[i], HairChiangLUT[i + 3u], f.x),
               mix(HairChiangLUT[i + 1539u], HairChiangLUT[i + 1542u], f.x), f.y);
}

fn apply_palette_scatter(reflection: vec3f, internal_raw: vec3f, pal: u32, pigment_u: f32) -> vec3f {
    if pal == 1u {
        // Dark Human: deep rich espresso-black melanin (cancels HairChiangLUT warm chestnut bias, keeps crisp neutral R sheen)
        let esp_dye = mix(vec3f(0.012, 0.016, 0.028), vec3f(0.042, 0.046, 0.062), pigment_u);
        return reflection * 0.85 + esp_dye * internal_raw;
    } else if pal == 2u {
        // Aged 70 Human: realistic salt-and-pepper silver-grey using achromatic unabsorbed transmission envelope
        let salt = smoothstep(0.22, 0.72, pigment_u);
        let ag_gain = mix(0.14, 0.92, salt);
        let achromatic = vec3f(internal_raw.r) * vec3f(0.95, 0.97, 1.03);
        return reflection * mix(0.88, 1.10, salt) + achromatic * ag_gain;
    }
    // Fair Human (default): exact Lane 2 layered chestnut
    let dye = mix(vec3f(0.085, 0.062, 0.048), vec3f(0.86, 0.53, 0.34), pigment_u);
    return reflection + dye * internal_raw;
}

fn scattering(t: vec3f, v: vec3f, l: vec3f, pigment_u: f32, pal: u32) -> vec3f {
    let so = clamp(dot(t, v), -1.0, 1.0);
    let si = clamp(dot(t, l), -1.0, 1.0);
    let vo = v - so * t;
    let li = l - si * t;
    let co = min(1.0, length(vo));
    let ci = min(1.0, length(li));
    let phi = atan2(abs(dot(cross(vo, li), t)), dot(vo, li) + 1e-16);
    let uv = vec2f(clamp(phi / scene::PI, 0.0, 1.0) * 512.0, co * 256.0);
    let theta = atan2(so, co);
    let angle = vec3f(theta) + vec3f(-2.0, 1.0, 4.0) * (2.5 * scene::PI / 180.0);
    let s = sin(angle);
    let c = abs(cos(angle));
    let width = 0.726 * 0.32 + 0.812 * 0.32 * 0.32 + 3.7 * pow(0.32, 20.0);
    let variance = width * width;
    let m = vec4f(chiang::hair_mp(si, ci, s.x, c.x, variance),
                  chiang::hair_mp(si, ci, s.y, c.y, 0.25 * variance),
                  chiang::hair_mp(si, ci, s.z, c.z, 4.0 * variance),
                  chiang::hair_mp(si, ci, so, co, 4.0 * variance)) * vec4f(1.0, vec3f(co * co));
    let q0 = fetch_q(uv, 0u);
    let q1 = fetch_q(uv, 1u);
    let q2 = fetch_q(uv, 2u);
    let reflection = m.x * vec3f(q0.x, q1.x, q2.x);
    let internal_raw = vec3f(dot(m.yzw, q0.yzw), dot(m.yzw, q1.yzw), dot(m.yzw, q2.yzw));
    return apply_palette_scatter(reflection, internal_raw, pal, pigment_u);
}

@compute @workgroup_size(64)
fn prelight(@builtin(global_invocation_id) tid: vec3u) {
    shade_knot(tid.x, KeyZ, false);
}

@compute @workgroup_size(64)
fn prelight_shared(@builtin(global_invocation_id) tid: vec3u) {
    shade_knot(tid.x, Light, true);
}

fn head_visibility(p: vec3f, head: texture_depth_2d) -> f32 {
    // Filter the existing head map at native pitch. Rounding coarse texels
    // to a 6x grid would bias self-shadowing on short facial hairs.
    let sc = light(p);
    let dims = vec2i(textureDimensions(head));
    let px = raster(sc, f32(dims.x) * 0.5) - 0.5;
    let f = fract(px);
    var sum = 0.0;
    for (var i = 0u; i < 4u; i++) {
        let d = vec2i(i32(i & 1u), i32(i >> 1u));
        let w = select(1.0 - f, f, d == vec2i(1));
        let at = clamp(vec2i(floor(px)) + d, vec2i(0), dims - vec2i(1));
        let delta = 680.0 * (textureLoad(head, at, 0) - sc.z);
        sum += w.x * w.y * smoothstep(-1.35, -0.045, delta);
    }
    return sum;
}

fn shade_knot(k: u32, head: texture_depth_2d, separate_head: bool) {
    if k >= layout::KNOTS { return; }
    let p_rad = Live[3u * k];
    let p = p_rad.xyz;
    let t = Live[3u * k + 1u];
    let packed = u32(Live[3u * k + 2u].w);
    let fill = max(f32(packed & 255u) / 255.0, 0.14);
    let rim = max(f32(packed >> 8u) / 255.0, 0.06);
    let pal = u32(clamp(round(FrameData[scene::FD_HAIR_CTRL].w), 0.0, 2.0));
    let env = rig();
    let v = normalize(eye() - p);
    // Offset core-lock shadow query to the key-facing exterior wall so
    // solid ring() tubes in KeyZ never self-shadow their own centerline to black!
    let is_core = k < layout::CORE_KNOTS;
    let p_vis = p + env.key.dir * select(0.0, p_rad.w + 0.65, is_core);
    var key_vis = key_visibility(p_vis, vec2f(0.0));
    if separate_head { key_vis *= head_visibility(p_vis, head); }
    let key_l = scene::PI * scene::emitter_irradiance(env.key) * key_vis;
    let fill_l = scene::PI * scene::emitter_irradiance(env.fill) * fill;
    let rim_l = 0.30 * scene::emitter_irradiance(env.rim) * rim;
    let co = min(1.0, length(cross(t.xyz, v))) * 256.0;
    let row = min(255u, u32(co));
    let rho = mix(DomeAlbedo[row], DomeAlbedo[row + 1u], co - f32(row));
    let dome_scatter = apply_palette_scatter(vec3f(rho.w), rho.rgb, pal, t.w);
    let dome_rad = 0.20 * env.dome_top + 0.12 * env.dome_bot;
    // Physical multi-scattering floor prevents deep core tubes from crushing to black under PBR Neutral toe
    let ms_key = select(0.0, 0.12 * (0.28 + 0.72 * key_vis), is_core);
    let sky = (dome_rad + scene::emitter_irradiance(env.key) * ms_key) * dome_scatter;
    let color = sky + key_l * scattering(t.xyz, v, env.key.dir, t.w, pal)
              + fill_l * scattering(t.xyz, v, env.fill.dir, t.w, pal)
              + rim_l * scattering(t.xyz, v, env.rim.dir, t.w, pal);
    LitOut[k] = vec4f(color, t.w);
}

// Dedicated lock_cores pass: renders inset solid core tubes into
// HairSolid + HairSolidZ while depth-gating against face Z. Zero SSS bleed!
struct CoreVert {
    @builtin(position) clip: vec4f,
    @location(0) lit: vec3f,
    @location(1) uv: vec2f,
    @location(2) @interpolate(flat) seed: f32,
}

@vertex fn vs_lock_cores(@builtin(vertex_index) i: u32) -> CoreVert {
    // Inset core radius to 0.84x and taper root cap so solid tubes stay tucked cleanly
    // inside the wispy fringe without scalloped silhouette pokes at yaw = -0.24.
    let r = ring_scaled(i, 0.84, true);
    return CoreVert(camera(r.p), Lit[r.knot].xyz, r.uv, fract(0.61803399 * f32(r.knot / 16u)));
}

@fragment fn fs_lock_cores(v: CoreVert) -> @location(0) vec4f {
    // At portrait distance the finest band usually filters away. Keep two
    // broader bundles along each lock and wrap all three at the ring seam.
    let w = v.uv.x + 0.009 * sin(6.2831853 * (v.uv.x * 3.0 + v.uv.y + v.seed));
    let phase = vec3f(9.0, 23.0, 53.0) * w + vec3f(1.0, 3.0, 5.0) * v.seed;
    let fade = 1.0 - smoothstep(vec3f(0.25), vec3f(0.55), fwidth(phase));
    let face_z = load_face_depth_at_1024(vec2i(v.clip.xy));
    if v.clip.z >= face_z { discard; }
    let streak = 0.54 + dot(vec3f(0.089, 0.113, 0.096) * fade, cos(6.2831853 * phase));
    return vec4f(v.lit * streak, 1.0);
}

fn quadrants(n: vec2f) -> vec4f {
    return 0.25 * vec4f(-n.x - n.y, n.x - n.y, -n.x + n.y, n.x + n.y);
}

fn end_mask(s: Projection, p: vec2f, z: f32, opaque: f32) -> vec4f {
    let start = dot(p - s.a.xy, s.cuts.xy) + quadrants(s.cuts.xy);
    let end = dot(p - s.b.xy, s.cuts.zw) + quadrants(s.cuts.zw);
    if z >= opaque { return vec4f(0.0); }
    return select(vec4f(0.0), vec4f(1.0), (start >= vec4f(0.0)) & (end < vec4f(0.0)));
}

fn integral(interval: vec2f, q: vec4f, w: vec2f) -> vec4f {
    return cdf(interval.y - q, w) - cdf(interval.x - q, w);
}

struct PairHit { a: vec4f, both_clear: vec4f }

fn same_span(s: Projection, dist: vec2f, r: vec2f, ca: vec4f, cb: vec4f) -> PairHit {
    let q = quadrants(s.axis.xy);
    let w = 0.5 * widths(s.axis.xy);
    var a = vec4f(0.0);
    var b = vec4f(0.0);
    var overlap = vec4f(0.0);
    if s.axis.z < 0.0 {
        let lo = -r - dist;
        let hi = r - dist;
        let a0 = cdf(lo.x - q, w);
        let a1 = cdf(hi.x - q, w);
        let b0 = cdf(lo.y - q, w);
        let b1 = cdf(hi.y - q, w);
        a = a1 - a0;
        b = b1 - b0;
        overlap = max(vec4f(0.0), min(a1, b1) - max(a0, b0));
    } else {
        let row = u32(s.axis.z);
        let first = LockVisibilityLUT[row];
        let end = LockVisibilityLUT[row + 1u];
        var j = first;
        let extent = w.x + w.y;
        for (var i = first; i < end; i++) {
            let uv = bounds(i);
            let u = uv * r.x - dist.x;
            let v = uv * r.y - dist.y;
            if min(u.x, v.x) > extent { break; }
            if v.y >= -extent && v.x <= extent { b += integral(v, q, w); }
            if u.y < -extent || u.x > extent { continue; }
            a += integral(u, q, w);
            while j < end {
                let y = bounds(j) * r.y - dist.y;
                if y.x >= u.y { break; }
                let lr = vec2f(max(y.x, u.x), min(y.y, u.y));
                if lr.x < lr.y { overlap += integral(lr, q, w); }
                if y.y > u.y { break; }
                j++;
            }
        }
    }
    a = saturate(a) * ca;
    b = saturate(b) * cb;
    return PairHit(a, saturate(1.0 - a - b + clamp(overlap, vec4f(0.0), min(a, b))));
}

// Color needs only the first marginal of same_span. Once projected onto
// the pixel normal, disjoint sorted intervals outside the box integrate to zero.
fn marginal(s: Projection, d: f32, r: f32) -> vec4f {
    let q = quadrants(s.axis.xy);
    let w = 0.5 * widths(s.axis.xy);
    if s.axis.z < 0.0 { return integral(vec2f(-r, r) - d, q, w); }
    let row = u32(s.axis.z);
    let end = LockVisibilityLUT[row + 1u];
    let extent = w.x + w.y;
    var sum = vec4f(0.0);
    for (var i = LockVisibilityLUT[row]; i < end; i++) {
        let u = bounds(i) * r - d;
        if u.x > extent { break; }
        if u.y >= -extent { sum += integral(u, q, w); }
    }
    return sum;
}

fn camera_span(xy: vec4f, zr: vec4f, packed: vec4u) -> Projection {
    let d = xy.zw - xy.xy;
    let inv = 1.0 / max(dot(d, d), 1e-12);
    let axis = vec4f(vec2f(-d.y, d.x) * sqrt(inv), f32(packed.z) - 1.0, inv);
    let cuts = vec4f(unpack2x16snorm(packed.x), unpack2x16snorm(packed.y));
    return Projection(vec4f(xy.xy, zr.xy), vec4f(xy.zw, zr.zw), axis, cuts);
}

fn opaque_mm(pixel: vec2i) -> f32 {
    return scene::linear_depth_mm(min(load_face_depth_at_1024(pixel), textureLoad(HairSolidZ, pixel, 0)));
}

fn within(s: Projection, p: vec2f) -> bool {
    let reach = 1.0 + 1.5 * max(s.a.w, s.b.w);
    return all(p >= min(s.a.xy, s.b.xy) - reach) && all(p <= max(s.a.xy, s.b.xy) + reach);
}

@compute @workgroup_size(8, 8)
fn resolve_hair_locks(@builtin(global_invocation_id) tid: vec3u) {
    let tile = camera_tile(tid.xy);
    var pages = Masks[tile.micro];
    let pixel = vec2i(tid.xy);
    if pages == 0u {
        textureStore(FineOut, pixel, vec4f(0.0));
        return;
    }
    let columns = Masks[tile.micro + 1u];
    let rows = Masks[tile.micro + 2u];
    let p = vec2f(tid.xy) + 0.5;
    let limit = opaque_mm(pixel);
    var tr = vec4f(1.0);
    var nearest = 1e9;
    var front = vec4f(0.0);
    var nearest_rgb = vec3f(0.0);
    var tail = vec4f(0.0);
    while pages != 0u {
        let page = firstTrailingBit(pages);
        pages &= pages - 1u;
        var words = Masks[tile.dir + page] & columns;
        while words != 0u {
            let column = firstTrailingBit(words);
            words &= words - 1u;
            var bits = Masks[tile.base + 32u * page + column] & rows;
            while bits != 0u {
                let id = 1024u * page + 32u * firstTrailingBit(bits) + column;
                bits &= bits - 1u;
                let j = 3u * id;
                let zr = bitcast<vec4f>(Segments[j]);
                if min(zr.x, zr.z) >= limit { continue; }
                let xy = bitcast<vec4f>(Segments[j + 1u]);
                let packed = Segments[j + 2u];
                let s = camera_span(xy, zr, packed);
                if !within(s, p) { continue; }
                let t = along(s, p);
                let z = zr.x + (zr.z - zr.x) * t;
                let r = zr.y + (zr.w - zr.y) * t;
                let d = dot(p - s.a.xy, s.axis.xy);
                if z >= limit || abs(d) > r + 0.5 * norm1(s.axis.xy) { continue; }
                let caps = end_mask(s, p, z, limit);
                if !any(caps > vec4f(0.0)) { continue; }
                var alpha = saturate(marginal(s, d, r)) * caps;
                if !any(alpha > vec4f(0.0)) { continue; }
                let knot = packed.w;
                let weight = t * s.a.z / mix(s.b.z, s.a.z, t);
                var rgb = mix(Lit[knot].xyz, Lit[knot + 1u].xyz, weight);
                if z < nearest {
                    let saved = nearest_rgb;
                    let prev = front;
                    nearest_rgb = rgb;
                    nearest = z;
                    front = alpha;
                    rgb = saved;
                    alpha = prev;
                }
                tr *= 1.0 - alpha;
                tail += vec4f(rgb, 1.0) * dot(alpha, vec4f(0.25));
            }
        }
    }
    let remain = 1.0 - front;
    let rgb = nearest_rgb * dot(front, vec4f(0.25))
            + tail.rgb * (dot(remain, 1.0 - tr) * 0.25 / max(tail.w, 1e-8));
    textureStore(FineOut, pixel, vec4f(rgb, 1.0 - 0.25 * dot(remain, tr)));
}

// The two diagnostics below share the same ray intersection and joint CDF.
fn pair_clear(s: Projection, p: vec2f, b: vec2f, limit: vec2f) -> vec4f {
    let t = vec2f(along(s, p), along(s, b));
    let z = vec2f(s.a.z) + (s.b.z - s.a.z) * t;
    let ca = end_mask(s, p, z.x, limit.x);
    let cb = end_mask(s, b, z.y, limit.y);
    if !any((ca + cb) > vec4f(0.0)) { return vec4f(1.0); }
    let d = vec2f(dot(p - s.a.xy, s.axis.xy), dot(b - s.a.xy, s.axis.xy));
    let r = vec2f(s.a.w) + (s.b.w - s.a.w) * t;
    return same_span(s, d, r, ca, cb).both_clear;
}

@compute @workgroup_size(8, 8)
fn resolve_gap(@builtin(global_invocation_id) tid: vec3u) {
    let tile = camera_tile(tid.xy);
    var pages = Masks[tile.micro];
    let dst = tid.x + 1024u * tid.y;
    if pages == 0u { GapOut[dst] = bitcast<u32>(1.0); return; }
    let columns = Masks[tile.micro + 1u];
    let rows = Masks[tile.micro + 2u];
    let p = vec2f(tid.xy) + 0.5;
    let other = p + lag();
    let limit = vec2f(opaque_mm(vec2i(tid.xy)), opaque_mm(clamp(vec2i(floor(other)), vec2i(0), vec2i(1023))));
    var joint = vec4f(1.0);
    while pages != 0u {
        let page = firstTrailingBit(pages);
        pages &= pages - 1u;
        var words = Masks[tile.dir + page] & columns;
        while words != 0u {
            let column = firstTrailingBit(words);
            words &= words - 1u;
            var bits = Masks[tile.base + 32u * page + column] & rows;
            while bits != 0u {
                let j = 3u * (1024u * page + 32u * firstTrailingBit(bits) + column);
                bits &= bits - 1u;
                let s = camera_span(bitcast<vec4f>(Segments[j + 1u]), bitcast<vec4f>(Segments[j]), Segments[j + 2u]);
                if !within(s, p) && !within(s, other) { continue; }
                joint *= pair_clear(s, p, other, limit);
            }
        }
    }
    GapOut[dst] = bitcast<u32>(dot(joint, vec4f(0.25)));
}

@compute @workgroup_size(64)
fn probe_pairs(@builtin(global_invocation_id) tid: vec3u) {
    let bank = tid.x / 512u;
    let shift = f32(1u << (bank & 3u)) * 0.125;
    let offset = select(vec2f(shift, 0.0), vec2f(0.0, shift), bank >= 4u);
    let base = 13u * (tid.x & 511u);
    let h = Probe[base];
    var clear = vec4f(1.0);
    for (var k = 0u; k < 3u; k++) {
        let j = base + 1u + 4u * k;
        let s = Projection(Probe[j], Probe[j + 1u], Probe[j + 2u], Probe[j + 3u]);
        clear *= pair_clear(s, h.xy, h.xy + offset, h.zw);
    }
    GapOut[tid.x] = bitcast<u32>(dot(clear, vec4f(0.25)));
}

@compute @workgroup_size(8)
fn compare_pairs(@builtin(local_invocation_index) bank: u32) {
    var worst = 0.0;
    var index = 0u;
    var failures = 0u;
    for (var i = 0u; i < 512u; i++) {
        let j = 512u * bank + i;
        let g = bitcast<f32>(Gap[j]);
        let e = select(1.0, abs(g - bitcast<f32>(GapReference[j])), g >= 0.0 && g <= 1.0);
        if e > worst { worst = e; index = i; }
        failures += u32(!(e < 0.005));
    }
    Verdict[bank] = vec4f(worst, f32(index), f32(failures), f32(failures == 0u));
}

// Neutral CPU-baked head for the standalone scene. Solid hair has its own
// pair of targets, preserving the M08 separation of skin and hair.
struct Actor {
    @builtin(position) clip: vec4f,
    @location(0) p: vec3f, @location(1) normal: vec3f,
    @location(2) ao: f32, @location(3) kind: f32,
}
@vertex fn vs_opaque(@builtin(vertex_index) i: u32) -> Actor {
    let id = Faces[i];
    let p = Body[id];
    return Actor(camera(p.xyz * 10.0), p.xyz * 10.0, Normals[id].xyz, Normals[id].w, p.w);
}
@fragment fn fs_opaque(v: Actor) -> @location(0) vec4f {
    let n = normalize(v.normal);
    let view = normalize(eye()-v.p);
    var albedo = mix(vec3f(.43,.203,.136),vec3f(.36,.096,.078),smoothstep(3.9,5.,v.kind));
    albedo *= 1.-v.ao;
    var gloss = .035;
    if v.kind>.5 && v.kind<4.5 {
        albedo = mix(vec3f(.60,.56,.50),vec3f(.067,.044,.025),smoothstep(.886,.926,n.z));
        albedo *= 1.-.92*smoothstep(.979,.993,n.z);
        gloss = .55;
    }
    let env = rig();
    let right = normalize(cross(vec3f(0,1,0),env.key.dir));
    let down = cross(right,env.key.dir);
    let slope = (520./256.)*vec2f(dot(n,right),dot(n,down))/max(.12,dot(n,env.key.dir));
    let vis = key_visibility(v.p+n*.28,slope);
    let diff = mix(env.dome_bot,env.dome_top,.5+.5*n.y)
             + scene::emitter_irradiance(env.fill)*max(0.,dot(n,env.fill.dir))
             + scene::emitter_irradiance(env.key)*max(0.,dot(n,env.key.dir))*vis;
    let spec = gloss*vis*pow(max(dot(n,normalize(env.key.dir+view)),0.),55.);
    let glint = gloss*pow(max(dot(n,normalize(env.fill.dir+view)),0.),220.);
    return vec4f(albedo*diff+spec+glint,1.);
}

@vertex fn screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(vec2f(f32(i & 1u), f32(i >> 1u)) * 4.0 - 1.0, 0.0, 1.0);
}
@fragment fn expose(@builtin(position) p: vec4f) -> @location(0) vec4f {
    let uv = p.xy / vec2f(sys::frame.size.xy);
    let px = clamp(vec2i(uv * 1024.0), vec2i(0), vec2i(1023));
    let sky = mix(vec3f(0.29,0.33,0.40), vec3f(0.067,0.081,0.108), uv.y);
    let plate = select(textureLoad(Plate, px, 0).rgb, sky, textureLoad(Z, px, 0) >= 1.0);
    let core = textureLoad(HairSolid, px, 0);
    let bg = mix(plate, core.rgb, core.a);
    let f = textureLoad(Fine, px, 0);
    let rgb = max(vec3f(0.0), f.rgb + bg * (1.0 - f.a));
    return vec4f(pow(rgb / (1.0 + 0.43 * rgb), vec3f(1.0 / 2.2)), 1.0);
}
@fragment fn expose_gap(@builtin(position) p: vec4f) -> @location(0) vec4f {
    let px = min(vec2u(p.xy * 1024.0 / vec2f(sys::frame.size.xy)), vec2u(1023u));
    return vec4f(vec3f(bitcast<f32>(Gap[px.x + 1024u * px.y])), 1.0);
}
