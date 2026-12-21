// SPDX-License-Identifier: Apache-2.0
// GPU 33x33x33 RGB10 3D LUT baker (35,937 nodes, 562 workgroups @ 64 threads, <0.05 ms).
{{STOCKS}}

@group(1) @binding(0) var<storage, read_write> Lut3dGrade: array<u32>;

@compute @workgroup_size(64)
fn bake_lut3d(@builtin(global_invocation_id) id: vec3u) {
    let i = id.x;
    if i >= 35937u { return; }
    let p = vec3f(vec3u(i % 33u, (i / 33u) % 33u, i / 1089u)) / 32.0;
    let stock_idx = u32(max(round(f32({{STOCK}})), 0.0));
    let q = vec3u(round(1023.0 * saturate(lut3d_stock_eval(p, stock_idx))));
    Lut3dGrade[i] = q.x | (q.y << 10u) | (q.z << 20u);
}
