// SPDX-License-Identifier: Apache-2.0
const DUAL_EMPTY = 0xffffffffu;
struct DualCorner { xyz: vec3f, uv: u32 }
struct DualPatch { p: array<DualCorner,4>, n: array<vec4f,4> }
struct DualNode { lo: vec3f, link: u32, hi: vec3f, id: u32 }
struct DualHit {
    t: f32, id: u32, material: u32, uv: vec2f,
    position: vec3f, normal: vec3f, geometric: vec3f,
}
struct DualSurface { albedo: vec3f, emission: vec3f }

@group(1) @binding(0) var<storage,{{PATCH_ACCESS}}> DualPatches: array<DualPatch>;
@group(1) @binding(1) var<storage,{{NODE_ACCESS}}> DualNodes: array<DualNode>;

// A quad is split on the 0–2 diagonal. Supply consistently wound nondegenerate
// triangles and nonzero normals in the same space as the positions. UVs are [0,1].
fn dual_quad(p: array<vec3f,4>, n: array<vec3f,4>, uv: array<vec2f,4>, material: u32) -> DualPatch {
    var row: DualPatch;
    for (var i = 0u; i < 4u; i++) {
        row.p[i] = DualCorner(p[i],pack2x16unorm(uv[i]));
        row.n[i] = vec4f(n[i], 0);
    }
    row.n[0].w = f32(material + 1u);
    return row;
}
fn dual_empty_patch() -> DualPatch { var row: DualPatch; return row; }
// Axes are orthogonal, nonzero scaled basis vectors. Signed scales are allowed.
fn dual_instance(origin: vec3f, axes: mat3x3f, prototype: u32) -> DualPatch {
    var row: DualPatch;
    row.p = array<DualCorner,4>(DualCorner(origin,0u), DualCorner(axes[0],0u), DualCorner(axes[1],0u), DualCorner(axes[2],0u));
    row.n[0].w = -f32(prototype + 1u);
    return row;
}
fn dual_axes(p: DualPatch) -> mat3x3f {
    return mat3x3f(p.p[1].xyz, p.p[2].xyz, p.p[3].xyz);
}
fn dual_inverse_transpose(m: mat3x3f) -> mat3x3f {
    return mat3x3f(m[0]/dot(m[0],m[0]), m[1]/dot(m[1],m[1]), m[2]/dot(m[2],m[2]));
}
fn dual_material_id(p: DualPatch) -> u32 { return u32(p.n[0].w) - 1u; }
fn dual_proto(p: DualPatch) -> u32 { return u32(-p.n[0].w) - 1u; }
fn dual_slots() -> u32 { return DualNodes[0].link; }
fn dual_leaf_slots() -> u32 { return DualNodes[0].id; }
// Heap indices start at one. Child links are absolute within DualNodes.
fn dual_blas_base(proto: u32) -> u32 { return 2u*(dual_slots() + proto*dual_leaf_slots()); }
fn dual_empty_node() -> DualNode { return DualNode(vec3f(1e30),0u,vec3f(-1e30),DUAL_EMPTY); }
fn dual_join(a: DualNode, b: DualNode, link: u32) -> DualNode {
    return DualNode(min(a.lo,b.lo),link,max(a.hi,b.hi),DUAL_EMPTY);
}
fn dual_bounds(lo: vec3f, hi: vec3f, id: u32) -> DualNode {
    let pad = 2e-6*(vec3f(1) + max(abs(lo),abs(hi)));
    return DualNode(lo-pad,0u,hi+pad,id);
}
fn dual_patch_bounds(p: DualPatch, id: u32) -> DualNode {
    if p.n[0].w == 0. { return dual_empty_node(); }
    let a = p.p[0].xyz; let b = p.p[1].xyz; let c = p.p[2].xyz; let d = p.p[3].xyz;
    return dual_bounds(min(min(a,b),min(c,d)),max(max(a,b),max(c,d)),id);
}
fn dual_instance_bounds(p: DualPatch, id: u32) -> DualNode {
    let b = DualNodes[dual_blas_base(dual_proto(p))+1u];
    if any(b.lo > b.hi) { return dual_empty_node(); }
    let axes = dual_axes(p);
    let center = p.p[0].xyz + axes*(.5*(b.lo+b.hi));
    let e = .5*(b.hi-b.lo);
    let radius = abs(axes[0])*e.x + abs(axes[1])*e.y + abs(axes[2])*e.z;
    return dual_bounds(center-radius,center+radius,id);
}
