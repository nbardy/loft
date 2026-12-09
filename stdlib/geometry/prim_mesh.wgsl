// SPDX-License-Identifier: Apache-2.0
// Triangle meshes for capsules, spheres and slabs, generated from the vertex
// index. The authored draw() has no vertex or index buffers to bind, so a mesh
// is a function: vertex k of primitive -> position and normal. The triangles
// are ordinary opaque geometry: no discard and no frag_depth, so the hardware
// rejects hidden fragments before shading them.
struct PrimVertex { pos: vec3f, normal: vec3f }

const PRIM_QUAD = array(vec2f(0, 0), vec2f(1, 0), vec2f(0, 1), vec2f(0, 1), vec2f(1, 0), vec2f(1, 1));

// A closed tube of `sides` faces from a to b with a pyramid cap at each end:
// 4 * sides triangles, 12 * sides vertices. Normals are radial on the rims and
// axial at the tips, so it shades as a capsule. With a == b it is a sphere.
fn prim_capsule_vertex(a: vec3f, b: vec3f, r: f32, k: u32, sides: u32) -> PrimVertex {
    let axis = b - a;
    let len = length(axis);
    let u = select(vec3f(0, 1, 0), axis / max(len, 1e-6), len > 1e-5);
    let helper = select(vec3f(1, 0, 0), vec3f(0, 0, 1), abs(u.x) > 0.8);
    let e1 = normalize(cross(u, helper));
    let e2 = cross(u, e1);
    let tri = k / 3u;
    let corner = k % 3u;
    var step_at = 0u;
    var far_end = false;
    var tip = false;
    if tri < 2u * sides {
        let q = PRIM_QUAD[(tri % 2u) * 3u + corner];
        step_at = tri / 2u + u32(q.x);
        far_end = q.y > 0.5;
    } else {
        far_end = tri >= 3u * sides;
        step_at = (tri - select(2u, 3u, far_end) * sides) + u32(corner == 2u);
        tip = corner == 1u;
    }
    let end = select(a, b, far_end);
    let out = select(-u, u, far_end);
    if tip { return PrimVertex(end + out * r, out); }
    let angle = 6.2831853 * f32(step_at) / f32(sides);
    let radial = e1 * cos(angle) + e2 * sin(angle);
    return PrimVertex(end + radial * r, radial);
}

// A box with axis a..b, half-width vector `side` and half-thickness r: 36 vertices, flat normals.
fn prim_slab_vertex(a: vec3f, b: vec3f, side: vec3f, r: f32, k: u32) -> PrimVertex {
    let c = 0.5 * (a + b);
    let hu = 0.5 * (b - a);
    let u = hu / max(length(hu), 1e-6);
    let s = normalize(side - u * dot(side, u) + vec3f(1e-6, 0, 0));
    let hs = s * max(length(side), 1e-5);
    let w = cross(u, s);
    let hw = w * r;
    let face = k / 6u;
    let q = PRIM_QUAD[k % 6u] * 2.0 - 1.0;
    let sgn = select(-1.0, 1.0, (face & 1u) == 1u);
    if face / 2u == 0u { return PrimVertex(c + sgn * hu + q.x * hs + q.y * hw, sgn * u); }
    if face / 2u == 1u { return PrimVertex(c + q.x * hu + sgn * hs + q.y * hw, sgn * s); }
    return PrimVertex(c + q.x * hu + q.y * hs + sgn * hw, sgn * w);
}

// Vertex k of a primitive that owns 12 * sides vertices. shape 0 capsule, 1 slab, 2 sphere.
// A slab uses its first 36 and collapses the rest.
fn prim_vertex(shape: u32, a: vec3f, b: vec3f, r: f32, side: vec3f, k: u32, sides: u32) -> PrimVertex {
    if shape == 1u {
        if k >= 36u { return PrimVertex(a, vec3f(0, 1, 0)); }
        return prim_slab_vertex(a, b, side, r, k);
    }
    return prim_capsule_vertex(a, select(b, a, shape == 2u), r, k, sides);
}
