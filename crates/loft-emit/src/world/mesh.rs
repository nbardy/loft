//! WGSL for the portable mesh draw and traversal.
pub(crate) fn draw() -> (String, String, String) {
    (
        concat!(include_str!("../slab.wgsl"), include_str!("../mesh.wgsl")).to_string(),
        "  let base = bitcast<u32>(luts[row.r_asset * 8u]);\n  let a = mesh_position(base, 3u * v.y);\n  let ab = mesh_position(base, 3u * v.y + 1u) - a;\n  let ac = mesh_position(base, 3u * v.y + 2u) - a;\n  let local_n = normalize(cross(ab, ac));\n  let raw_n = loft_xf_vec(pose, local_n);\n  let n = select(raw_n, -raw_n, dot(raw_n, rd) > 0.0);\n  let t = dot(loft_xf_pt(pose, a) - frame.eye.xyz, n) / dot(rd, n);\n  let p = frame.eye.xyz + t * rd;\n  let b = mesh_material(row, v.y);\n  let ao = 1.0;\n".into(),
        "  let ro = loft_xf_pt(xf, a.xyz);\n  let rd = normalize(loft_xf_vec(xf, d.xyz));\n  let hit = mesh_intersect(row, ro, rd, vec2f(0.0, 1e30), false);\n  let o0 = vec4f(0.0, hit.t, 0.0, 0.0);\n  let o2 = vec4f(0.0);\n  let o3 = vec4f(0.0);\n  let nw = normalize(d.xyz);\n  let bs = mesh_material(row, select(0u, hit.triangle, hit.t >= 0.0));\n".into(),
    )
}
