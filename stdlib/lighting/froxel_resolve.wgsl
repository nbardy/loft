// SPDX-License-Identifier: Apache-2.0
// Standalone frustum-aligned froxel integration & composite passes (Wronski, SIGGRAPH 2014).
// Companion to `froxel_fog.wgsl` (which stays template-based for `.loft` medium/light callbacks).
// Per-entry `naga::compact` strips unused bindings between `integrate` and `composite`.
//@import "../core/frame_uniform.wgsl" as core


// 0=far
@group(1) @binding(5) var<storage, read> FroxelControls: array<f32>;
@group(1) @binding(0) var FroxelCells: texture_2d<f32>;
@group(1) @binding(1) var FroxelLutRd: texture_2d<f32>;
@group(1) @binding(2) var AaaGuide: texture_2d<f32>;
@group(1) @binding(3) var OpaqueLit: texture_2d<f32>;
@group(2) @binding(0) var FroxelLutWr: texture_storage_2d<rgba16float, write>;

const froxel_grid = vec2i(80, 45);
const froxel_slices = 32;

// Evaluate derived parameter expression inside functions (WGSL forbids `const X = f(OVERRIDE)`).
fn froxel_log_extent() -> f32 {
    return log2(1.0 + FroxelControls[0]);
}

fn froxel_depth_face(k: i32) -> f32 {
    return exp2(f32(k) * froxel_log_extent() / f32(froxel_slices)) - 1.0;
}

fn froxel_forward() -> vec3f {
    return core::loft_ray(vec2f(core::frame.size.xy) * 0.5);
}

fn froxel_cell_ray(q: vec2i) -> vec3f {
    return core::loft_ray((vec2f(q) + vec2f(0.5)) * vec2f(core::frame.size.xy) / vec2f(froxel_grid));
}

@vertex fn screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0))[i], 0.0, 1.0);
}

@compute @workgroup_size(8, 8) fn integrate(@builtin(global_invocation_id) gid: vec3u) {
    let q = vec2i(gid.xy);
    if any(q >= froxel_grid) { return; }
    let slope = 1.0 / dot(froxel_cell_ray(q), froxel_forward());
    var light = vec3f(0.0);
    var trans = 1.0;
    var near = 0.0;
    for (var k = 0; k < froxel_slices; k++) {
        let xy = q + vec2i(0, k * froxel_grid.y);
        let cell = textureLoad(FroxelCells, xy, 0);
        let far = froxel_depth_face(k + 1);
        let ds = (far - near) * slope;
        let dt = exp(-cell.w * ds);
        let integral = select(ds, (1.0 - dt) / max(cell.w, 1e-8), cell.w * ds > 0.0001);
        light += trans * cell.rgb * integral;
        trans *= dt;
        textureStore(FroxelLutWr, xy, vec4f(light, trans));
        near = far;
    }
}

fn froxel_face(q: vec2i, k: i32) -> vec4f {
    if k < 0 { return vec4f(0.0, 0.0, 0.0, 1.0); }
    return textureLoad(FroxelLutRd, clamp(q, vec2i(0), froxel_grid - vec2i(1)) + vec2i(0, k * froxel_grid.y), 0);
}

fn froxel_plane(uv: vec2f, k: i32) -> vec4f {
    let coord = uv * vec2f(froxel_grid) - vec2f(0.5);
    let p = vec2i(floor(coord));
    let w = fract(coord);
    return mix(
        mix(froxel_face(p, k), froxel_face(p + vec2i(1, 0), k), w.x),
        mix(froxel_face(p + vec2i(0, 1), k), froxel_face(p + vec2i(1, 1), k), w.x),
        w.y,
    );
}

@fragment fn composite(@builtin(position) pixel: vec4f) -> @location(0) vec4f {
    let p = vec2i(pixel.xy);
    let ray_depth = textureLoad(AaaGuide, p, 0).w;
    let z = clamp(select(FroxelControls[0], ray_depth * dot(core::loft_ray(pixel.xy), froxel_forward()), ray_depth > 0.0), 0.0, FroxelControls[0]);
    let k = min(31, i32(log2(z + 1.0) * 32.0 / froxel_log_extent()));
    let f = (z - froxel_depth_face(k)) / (froxel_depth_face(k + 1) - froxel_depth_face(k));
    let uv = pixel.xy / vec2f(core::frame.size.xy);
    let fog = mix(froxel_plane(uv, k - 1), froxel_plane(uv, k), f);
    return vec4f(textureLoad(OpaqueLit, p, 0).rgb * fog.w + fog.rgb, 1.0);
}
