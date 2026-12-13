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
    limits: vec4u, // End of opaque corners, end of glass corners, history epoch, frame flags.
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

// Masked draws may set bit 4 to supply alphaCutoff / baseColorFactor.a in
// base_color.a (0 for unconditional coverage, >1 for unconditional discard).
// The original bit-1 encoding reserves the endpoints for its 0.5 default.
fn mask_cutoff(draw: DrawInstance) -> f32 {
    let a = draw.base_color.a;
    if (u32(draw.emissive_flags.w) & 16u) != 0u { return a; }
    return select(0.5, a, a > 0.0 && a < 1.0);
}

struct PackedVertex {
    position_normal_x: vec4f,
    normal_yz_uv: vec4f,
    tangent: vec4f,
}

@group(1) @binding(1) var<storage, read> PbrDraws: array<DrawRow>;
@group(1) @binding(2) var<storage, read> PbrVertices: array<PackedVertex>;
@group(1) @binding(3) var<storage, read> PbrCorners: array<vec2u>;

@group(1) @binding(4) var<storage, read> PbrAlbedoTexels: array<u32>;

struct ShadowVertex {
    @builtin(position) position: vec4f,
    @location(0) uv: vec2f,
    @location(1) @interpolate(flat) draw_index: u32,
    @location(2) tile_x: f32,
}

// The host supplies an orthographic far projection. Both passes snap the near
// center in absolute light space so a moving far projection cannot move its grid.
fn near_shadow_xy(world: vec3f) -> vec2f {
    let light = PbrFrame[0].light_view_proj;
    let right = normalize(vec3f(light[0].x, light[1].x, light[2].x));
    let up = normalize(vec3f(light[0].y, light[1].y, light[2].y));
    let eye = PbrFrame[0].uniforms.eye_time.xyz;
    let texel = 36.0 / vec2f(1024.0, 2048.0);
    let center = round(vec2f(dot(right, eye), dot(up, eye)) / texel) * texel;
    return (vec2f(dot(right, world), dot(up, world)) - center) / 18.0;
}

// limits.w bit 8 enables two side-by-side cascades. Instance 0 writes the
// camera-centered near tile and instance 1 writes the host's far projection.
fn shadow_vertex(i: u32, cascade: u32) -> ShadowVertex {
    let flags = PbrFrame[0].limits.w;
    // A warm far tile was restored before this draw. Keeping a two-instance
    // indirect command is safe; using one instance also saves vertex work.
    if (cascade != 0u && (flags & 0x300u) == 0x300u) ||
        i >= min(PbrFrame[0].limits.x, arrayLength(&PbrCorners)) {
        return ShadowVertex(vec4f(0, 0, 2, 1), vec2f(0), 0u, 0.0);
    }
    let corner = PbrCorners[i];
    let v = PbrVertices[corner.x];
    let world = PbrDraws[corner.y].instance.model * vec4f(v.position_normal_x.xyz, 1.0);
    var clip = PbrFrame[0].light_view_proj * world;
    var tile_x = 0.0;
    if (flags & 0x100u) != 0u {
        if cascade == 0u { clip = vec4f(near_shadow_xy(world.xyz) * clip.w, clip.zw); }
        tile_x = clip.x / clip.w;
        clip.x = 0.5 * (clip.x + select(-clip.w, clip.w, cascade != 0u));
    }
    return ShadowVertex(clip, v.normal_yz_uv.zw, corner.y, tile_x);
}

struct OpaqueShadow {
    @builtin(position) position: vec4f,
    @location(2) tile_x: f32,
}

@vertex fn vs_mesh(@location(0) pos: vec3f, @builtin(instance_index) draw_index: u32) -> OpaqueShadow {
    return OpaqueShadow(PbrFrame[0].light_view_proj * PbrDraws[draw_index].instance.model * vec4f(pos, 1), 0.0);
}

@vertex fn vs_pull(@builtin(vertex_index) i: u32, @builtin(instance_index) cascade: u32) -> OpaqueShadow {
    let v = shadow_vertex(i, cascade);
    return OpaqueShadow(v.position, v.tile_x);
}

// Separate near and far caster lists can both draw indirectly with
// first_instance zero, including on devices without INDIRECT_FIRST_INSTANCE.
@vertex fn vs_pull_far(@builtin(vertex_index) i: u32) -> OpaqueShadow {
    let v = shadow_vertex(i, 1u);
    return OpaqueShadow(v.position, v.tile_x);
}

@fragment fn fs_depth(v: OpaqueShadow) {
    if abs(v.tile_x) > 1.0 { discard; }
}

@vertex fn vs_pull_mask(@builtin(vertex_index) i: u32, @builtin(instance_index) cascade: u32) -> ShadowVertex {
    return shadow_vertex(i, cascade);
}

fn alpha_level(uv: vec2f, size: vec2u, base: u32) -> f32 {
    let p = clamp(uv, vec2f(0.0), vec2f(1.0)) * vec2f(size) - 0.5;
    let q = vec2i(floor(p));
    let hi = vec2i(size) - 1;
    var alpha = 0.0;
    let t = fract(p);
    for (var y = 0; y < 2; y++) {
        for (var x = 0; x < 2; x++) {
            let c = vec2u(clamp(q + vec2i(x, y), vec2i(0), hi));
            let rgba = unpack4x8unorm(PbrAlbedoTexels[base + c.y * size.x + c.x]);
            alpha += rgba.a * select(1.0 - t.x, t.x, x == 1) * select(1.0 - t.y, t.y, y == 1);
        }
    }
    return alpha;
}

// The packed atlas requests linear mip filtering. Rounding LOD made a tiny
// footprint change switch every pixel on a face to another mip in one frame.
fn shadow_alpha(uv: vec2f, dx: vec2f, dy: vec2f, image: vec4u) -> f32 {
    if image.w == 0u { return 1.0; }
    var size = image.yz;
    var base = image.x;
    let extent = vec2f(size);
    let rho = max(length(dx * extent), length(dy * extent));
    let lod = clamp(log2(max(1.0, rho)), 0.0, f32(image.w - 1u));
    for (var mip = 0u; mip < u32(lod); mip++) {
        base += size.x * size.y;
        size = max(size / 2u, vec2u(1u));
    }
    let fine = alpha_level(uv, size, base);
    let weight = fract(lod);
    if weight == 0.0 { return fine; }
    let coarse = alpha_level(uv, max(size / 2u, vec2u(1u)), base + size.x * size.y);
    return mix(fine, coarse, weight);
}

@fragment fn fs_depth_mask(v: ShadowVertex) {
    let uv_dx = dpdx(v.uv);
    let uv_dy = dpdy(v.uv);
    // The atlas transform moves the hardware X clip planes. Restore each tile's
    // original clip boundary before a crossing triangle can write its neighbor.
    if abs(v.tile_x) > 1.0 { discard; }
    let row = PbrDraws[v.draw_index];
    let draw = row.instance;
    if (u32(draw.emissive_flags.w) & 2u) != 0u {
        if shadow_alpha(v.uv, uv_dx, uv_dy, row.albedo) < mask_cutoff(draw) { discard; }
    }
}

// The first depth writer clears the atlas each frame. Restore only a valid far
// tile; the near half is still clear for moving casters. Bit 9 is host-owned:
// reset it on resize, light/projection, far-caster transform/mesh/alpha changes.
@group(1) @binding(5) var<storage, read> PbrFarDepth: array<f32>;
@group(3) @binding(0) var PbrShadowMap: texture_depth_2d;

@vertex fn vs_restore_far(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    if (PbrFrame[0].limits.w & 0x300u) != 0x300u { return vec4f(0, 0, 2, 1); }
    let triangle = array(vec2f(0, -1), vec2f(2, -1), vec2f(0, 3));
    return vec4f(triangle[i], 0, 1);
}

@fragment fn fs_restore_far(@builtin(position) p: vec4f) -> @builtin(frag_depth) f32 {
    let q = vec2u(p.xy);
    return PbrFarDepth[q.y * 1024u + (q.x - 1024u)];
}
