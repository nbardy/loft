// SPDX-License-Identifier: Apache-2.0
// Fragment-only dpdx/dpdy wrappers for stdlib/materials/edge_optics.wgsl.
// Call unconditionally in uniform fragment control flow before divergent exits.
//@import "edge_optics.wgsl" as eo

fn edge_spec_aa_frag(
    alpha_xy: vec2f,
    n_in: vec3f,
    t_in: vec3f,
    b_in: vec3f,
    strength: f32,
    max_trace: f32
) -> EdgeFilterResult {
    let dn_dx = dpdx(n_in);
    let dn_dy = dpdy(n_in);
    let frame = eo::edge_orthonormal_frame(n_in, t_in);
    let t0 = frame[0];
    let n0 = frame[2];
    let handed = select(-1.0, 1.0, dot(cross(t0, b_in), n0) >= 0.0);
    let b0 = frame[1] * handed;
    let gx = vec2f(dot(t0, dn_dx), dot(b0, dn_dx));
    let gy = vec2f(dot(t0, dn_dy), dot(b0, dn_dy));
    return eo::edge_filter_footprint(alpha_xy, n0, t0, b0, gx, gy, strength, max_trace);
}

fn edge_mesh_shape_frag(
    t: vec3f,
    b: vec3f,
    p_world: vec3f,
    n_world: vec3f
) -> EdgeShapeOp {
    let dp_dx = dpdx(p_world);
    let dp_dy = dpdy(p_world);
    let dn_dx = dpdx(n_world);
    let dn_dy = dpdy(n_world);
    return eo::edge_mesh_shape_op(t, b, dp_dx, dp_dy, dn_dx, dn_dy);
}
