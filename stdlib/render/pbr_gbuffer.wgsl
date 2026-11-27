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

struct VertexInput {
    @location(0) pos: vec3f,
    @location(1) normal: vec3f,
    @location(2) uv: vec2f,
    @location(3) tangent: vec4f,
}

@group(1) @binding(1) var<storage, read> PbrDraws: array<DrawRow>;
@group(1) @binding(2) var<storage, read> PbrVertices: array<PackedVertex>;
@group(1) @binding(3) var<storage, read> PbrCorners: array<vec2u>;

fn vertex_input(index: u32) -> VertexInput {
    let v = PbrVertices[index];
    return VertexInput(v.position_normal_x.xyz, vec3f(v.position_normal_x.w, v.normal_yz_uv.xy),
                       v.normal_yz_uv.zw, v.tangent);
}

// Cofactors give the inverse transpose up to determinant magnitude.
fn world_normal(model: mat4x4f, n: vec3f) -> vec3f {
    let x = model[0].xyz;
    let y = model[1].xyz;
    let z = model[2].xyz;
    let cofactor_x = cross(y, z);
    let cofactor = mat3x3f(cofactor_x, cross(z, x), cross(x, y));
    return normalize((cofactor * n) * select(-1.0, 1.0, dot(x, cofactor_x) >= 0.0));
}

@group(1) @binding(4) var<storage, read> PbrAlbedoTexels: array<u32>;

struct Geometry {
    @builtin(position) position: vec4f,
    @location(0) world: vec3f,
    @location(1) normal: vec3f,
    @location(2) uv: vec2f,
    @location(3) current_clip: vec4f,
    @location(4) previous_clip: vec4f,
    @location(5) @interpolate(flat) draw_index: u32,
}

fn project_vertex(v: VertexInput, draw_index: u32) -> Geometry {
    let f = PbrFrame[0].uniforms;
    let draw = PbrDraws[draw_index].instance;
    let p = draw.model * vec4f(v.pos, 1.0);
    let clip = f.view_proj * p;
    return Geometry(clip, p.xyz, world_normal(draw.model, v.normal), v.uv, clip,
        f.prev_view_proj * draw.prev_model * vec4f(v.pos, 1.0), draw_index);
}

@vertex fn vs_mesh(v: VertexInput, @builtin(instance_index) draw_index: u32) -> Geometry {
    return project_vertex(v, draw_index);
}

@vertex fn vs_pull(@builtin(vertex_index) i: u32) -> Geometry {
    if i >= min(PbrFrame[0].limits.x, arrayLength(&PbrCorners)) {
        let outside = vec4f(0.0, 0.0, 2.0, 1.0);
        return Geometry(outside, vec3f(0.0), vec3f(0.0, 1.0, 0.0), vec2f(0.0), outside, outside, 0u);
    }
    let corner = PbrCorners[i];
    return project_vertex(vertex_input(corner.x), corner.y);
}

struct GBuffer {
    @location(0) albedo_metal: vec4f,
    @location(1) normal_rough: vec4f,
    @location(2) coat_emissive: vec4f,
    @location(3) motion_vec: vec4f,
}

fn to_linear(srgb: vec3f) -> vec3f {
    return select(srgb / 12.92, pow((srgb + 0.055) / 1.055, vec3f(2.4)), srgb > vec3f(0.04045));
}

// Mips are tightly packed, largest first, in sRGB RGBA8. Decode before interpolating.
fn albedo_texel(uv: vec2f, footprint: vec2f, image: vec4u) -> vec3f {
    if image.w == 0u { return vec3f(1.0); }
    var size = image.yz;
    var base = image.x;
    let rho = max(footprint.x * f32(size.x), footprint.y * f32(size.y));
    let lod = min(u32(floor(log2(max(1.0, rho)) + 0.5)), image.w - 1u);
    for (var mip = 0u; mip < lod; mip++) {
        base += size.x * size.y;
        size = max(size / 2u, vec2u(1u));
    }
    let p = clamp(uv, vec2f(0.0), vec2f(1.0)) * vec2f(size) - 0.5;
    let q = vec2i(floor(p));
    let hi = vec2i(size) - 1;
    var color = vec3f(0.0);
    let t = fract(p);
    for (var y = 0; y < 2; y++) {
        for (var x = 0; x < 2; x++) {
            let c = vec2u(clamp(q + vec2i(x, y), vec2i(0), hi));
            let rgba = unpack4x8unorm(PbrAlbedoTexels[base + c.y * size.x + c.x]);
            color += to_linear(rgba.rgb) * select(1.0 - t.x, t.x, x == 1) * select(1.0 - t.y, t.y, y == 1);
        }
    }
    return color;
}

fn road_wave(p: vec2f) -> f32 {
    return sin(dot(p, vec2f(1.00, 0.63))) * cos(dot(p, vec2f(-0.71, 1.27)));
}

fn clip_uv(clip: vec4f) -> vec2f {
    return clip.xy / clip.w * vec2f(0.5, -0.5) + 0.5;
}

@fragment fn fs_gbuffer(v: Geometry) -> GBuffer {
    let row = PbrDraws[v.draw_index];
    let draw = row.instance;
    let dx = dpdx(v.world.xz);
    let dy = dpdy(v.world.xz);
    let uv_dx = dpdx(v.uv);
    let uv_dy = dpdy(v.uv);
    var albedo = draw.base_color.rgb * albedo_texel(v.uv, max(abs(uv_dx), abs(uv_dy)), row.albedo);
    var n = normalize(v.normal);
    var roughness = draw.pbr_params.x;
    var coat = draw.pbr_params.zw;
    if (u32(draw.emissive_flags.w) & 1u) != 0u {
        let p = v.world.xz;
        let scale = 175.0;
        let weight = 1.0 - smoothstep(0.6, 2.0, scale * max(length(dx), length(dy)));
        let grit = road_wave(p * scale);
        let grad = vec2f(road_wave(p * scale + vec2f(0.12, 0.0)) - grit,
                         road_wave(p * scale + vec2f(0.0, 0.12)) - grit);
        let wetness = clamp(PbrFrame[0].uniforms.sun_color_wetness.w, 0.0, 1.0);
        let basin = 0.56 + 0.44 * road_wave(p * 0.37);
        let puddle = smoothstep(0.43, 0.72, basin * wetness);
        n = normalize(n - vec3f(grad.x, 0.0, grad.y) * (0.58 * weight * (1.0 - 0.90 * puddle)));
        albedo *= (1.0 + 0.12 * grit * weight) * mix(1.0, 0.53, wetness);
        roughness = mix(roughness, 0.16, 0.75 * wetness);
        coat = mix(coat, vec2f(1.0, 0.045), puddle);
    }
    var motion = vec2f(0.0);
    var previous_depth = 0.0;
    if v.previous_clip.w > 0.0 {
        motion = clip_uv(v.previous_clip) - clip_uv(v.current_clip);
        previous_depth = log2(1.0 + v.previous_clip.w);
    }
    return GBuffer(vec4f(albedo, clamp(draw.pbr_params.y, 0.0, 1.0)),
        vec4f(n, clamp(roughness, 0.028, 1.0)),
        vec4f(draw.emissive_flags.rgb, clamp(coat.x, 0.0, 1.0)),
        vec4f(motion, previous_depth, clamp(coat.y, 0.028, 1.0)));
}
