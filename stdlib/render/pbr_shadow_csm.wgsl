// Column-major bytemuck-compatible layouts mirrored by the Loft table rows.
struct FrameUniform {
    view_proj: mat4x4f,
    prev_view_proj: mat4x4f,
    inv_view_proj: mat4x4f,
    eye_time: vec4f,
    sun_dir_intensity: vec4f,
    sun_color_wetness: vec4f,
    sky_zenith_exposure: vec4f,
    sky_horizon_pad: vec4f,
}

struct FrameRow {
    uniforms: FrameUniform,
    light_view_proj: mat4x4f,
    limits: vec4u, // End of opaque corners, end of glass corners, history epoch, reserved.
}

@group(1) @binding(0) var<storage, read> PbrFrame: array<FrameRow>;

struct DrawInstance {
    model: mat4x4f,
    prev_model: mat4x4f,
    base_color: vec4f,
    pbr_params: vec4f, // Perceptual roughness, metallic, clearcoat, clearcoat roughness.
    emissive_flags: vec4f, // Linear emissive RGB; flags in w.
}

struct DrawRow {
    instance: DrawInstance,
    albedo: vec4u, // First texel, width, height, number of mip levels.
}

struct PackedVertex {
    position_normal_x: vec4f,
    normal_yz_uv: vec4f,
    tangent: vec4f,
}

@group(1) @binding(1) var<storage, read> PbrDraws: array<DrawRow>;
@group(1) @binding(2) var<storage, read> PbrVertices: array<PackedVertex>;
@group(1) @binding(3) var<storage, read> PbrCorners: array<vec2u>;

@vertex fn vs_mesh(@location(0) pos: vec3f, @builtin(instance_index) draw_index: u32) -> @builtin(position) vec4f {
    return PbrFrame[0].light_view_proj * PbrDraws[draw_index].instance.model * vec4f(pos, 1.0);
}

@vertex fn vs_pull(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    if i >= min(PbrFrame[0].limits.x, arrayLength(&PbrCorners)) {
        return vec4f(0.0, 0.0, 2.0, 1.0);
    }
    let corner = PbrCorners[i];
    let pos = PbrVertices[corner.x].position_normal_x.xyz;
    return PbrFrame[0].light_view_proj * PbrDraws[corner.y].instance.model * vec4f(pos, 1.0);
}

// M2's draw form requires a fragment entry even for a depth-only attachment.
@fragment fn fs_depth() {}
