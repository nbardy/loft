// SPDX-License-Identifier: Apache-2.0
// Four words per vertex. The low 20 bits hold XYZ and the low end of the tag.
struct PackedMeshVert { x: u32, y: u32, z: u32, w: u32 }

struct PackedVertBounds {
    origin: vec3f,  // Centre of the world-space cube in metres.
    inv_span: f32,  // Positive reciprocal of the full side length.
}

struct UnpackedMeshVert {
    p: vec3f,
    n: vec3f,
    uv: vec2f,
    tag: u32,       // 22 bits
}

const PV_MASK: u32 = 0xfffffu;
const PV_STEPS: f32 = 1048576.0;

fn pv_default_bounds() -> PackedVertBounds {
    return PackedVertBounds(vec3f(0.), 1. / 32.768);
}

fn pv_oct_pack12(n: vec3f) -> vec2u {
    let q = n.xy / max(dot(abs(n), vec3f(1.)), 1e-10);
    // A zero component folds toward the positive edge, including at the south pole.
    let side = select(vec2f(-1.), vec2f(1.), q >= vec2f(0.));
    let oct = select(q, (1. - abs(q.yx)) * side, n.z < 0.);
    return vec2u(round(saturate(.5 + .5 * oct) * 4095.));
}

fn pv_oct_unpack12(q: vec2u) -> vec3f {
    let xy = vec2f(q) / 4095. * 2. - 1.;
    let z = 1. - abs(xy.x) - abs(xy.y);
    let side = select(vec2f(-1.), vec2f(1.), xy >= vec2f(0.));
    return normalize(vec3f(xy - side * max(-z, 0.), z));
}

fn pv_pack(v: UnpackedMeshVert, b: PackedVertBounds) -> PackedMeshVert {
    // The fern_bank lattice has 2^20 steps (31.25 um by default). Clamp in
    // float so the upper face cannot wrap to zero or spill into the normal.
    let grid = (v.p - b.origin + .5 / b.inv_span) * (PV_STEPS * b.inv_span);
    let xyz = vec3u(round(clamp(grid, vec3f(0.), vec3f(f32(PV_MASK)))));
    let oct = pv_oct_pack12(v.n);
    let uv = vec2u(round(saturate(v.uv) * 2047.));
    // Only bit 31 is free in each UV word. Keep tag bit 20 out of UV.y.
    let high = v.tag >> 20u;
    return PackedMeshVert(
        xyz.x | (oct.x << 20u),
        xyz.y | (oct.y << 20u),
        xyz.z | (uv.x << 20u) | ((high & 1u) << 31u),
        (v.tag & PV_MASK) | (uv.y << 20u) | ((high & 2u) << 30u)
    );
}

fn pv_unpack(raw: PackedMeshVert, b: PackedVertBounds) -> UnpackedMeshVert {
    let xyz = vec3u(raw.x, raw.y, raw.z) & vec3u(PV_MASK);
    let p = b.origin + (vec3f(xyz) * (1. / (PV_STEPS * b.inv_span)) - .5 / b.inv_span);
    let n = pv_oct_unpack12(vec2u(raw.x, raw.y) >> vec2u(20u));
    let uv = (vec2u(raw.z, raw.w) >> vec2u(20u)) & vec2u(2047u);
    let high = (raw.z >> 31u) | ((raw.w >> 30u) & 2u);
    return UnpackedMeshVert(p, n, vec2f(uv) / 2047., (raw.w & PV_MASK) | (high << 20u));
}
