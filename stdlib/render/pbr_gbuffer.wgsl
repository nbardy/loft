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

fn unit_normal(n: vec3f) -> vec3f {
    let n2 = dot(n, n);
    return select(vec3f(0.0, 1.0, 0.0), n * inverseSqrt(max(n2, 1e-20)), n2 > 1e-20);
}

// Cofactors give the inverse transpose up to determinant magnitude.
fn world_normal(model: mat4x4f, n: vec3f) -> vec3f {
    let x = model[0].xyz;
    let y = model[1].xyz;
    let z = model[2].xyz;
    let cofactor_x = cross(y, z);
    let cofactor = mat3x3f(cofactor_x, cross(z, x), cross(x, y));
    return unit_normal((cofactor * n) * select(-1.0, 1.0, dot(x, cofactor_x) >= 0.0));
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

fn project_vertex(v: VertexInput, draw_index: u32, model: mat4x4f, prev_model: mat4x4f) -> Geometry {
    let f = PbrFrame[0].uniforms;
    let p = model * vec4f(v.pos, 1.0);
    let clip = f.view_proj * p;
    return Geometry(clip, p.xyz, world_normal(model, v.normal), v.uv, clip,
        f.prev_view_proj * prev_model * vec4f(v.pos, 1.0), draw_index);
}

@vertex fn vs_mesh(v: VertexInput, @builtin(instance_index) draw_index: u32) -> Geometry {
    let draw = PbrDraws[draw_index].instance;
    return project_vertex(v, draw_index, draw.model, draw.prev_model);
}

@vertex fn vs_pull(@builtin(vertex_index) i: u32) -> Geometry {
    if i >= min(PbrFrame[0].limits.x, arrayLength(&PbrCorners)) {
        let outside = vec4f(0.0, 0.0, 2.0, 1.0);
        return Geometry(outside, vec3f(0.0), vec3f(0.0, 1.0, 0.0), vec2f(0.0), outside, outside, 0u);
    }
    let corner = PbrCorners[i];
    let draw = PbrDraws[corner.y].instance;
    return project_vertex(vertex_input(corner.x), corner.y, draw.model, draw.prev_model);
}

struct MeshProto {
    lod0: vec2u, lod1: vec2u, lod2: vec2u, local_sphere: array<vec2f, 2>,
    base_vertex: u32, material_id: u32,
}
struct InstanceRow {
    model: mat4x4f, prev_model: mat4x4f,
    proto_id: u32, material_override: u32, flags: u32, pad: u32,
}
@group(1) @binding(5) var<storage, read> VisibleInstanceIds: array<u32>;
@group(1) @binding(6) var<storage, read> Instances: array<InstanceRow>;
@group(1) @binding(7) var<storage, read> MeshProtos: array<MeshProto>;

@vertex fn vs_instanced(@builtin(vertex_index) vertex: u32, @builtin(instance_index) visible: u32) -> Geometry {
    let inst = Instances[VisibleInstanceIds[visible]];
    let material = select(inst.material_override, MeshProtos[inst.proto_id].material_id,
        inst.material_override == 0xffffffffu);
    return project_vertex(vertex_input(vertex), material, inst.model, inst.prev_model);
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
fn albedo_level(uv: vec2f, size: vec2u, base: u32) -> vec4f {
    let p = clamp(uv, vec2f(0.0), vec2f(1.0)) * vec2f(size) - 0.5;
    let q = vec2i(floor(p));
    let hi = vec2i(size) - 1;
    var color = vec4f(0.0);
    let t = fract(p);
    for (var y = 0; y < 2; y++) {
        for (var x = 0; x < 2; x++) {
            let c = vec2u(clamp(q + vec2i(x, y), vec2i(0), hi));
            let rgba = unpack4x8unorm(PbrAlbedoTexels[base + c.y * size.x + c.x]);
            color += vec4f(to_linear(rgba.rgb), rgba.a) * select(1.0 - t.x, t.x, x == 1) * select(1.0 - t.y, t.y, y == 1);
        }
    }
    return color;
}

// The packed atlas requests linear mip filtering. Rounding LOD made a tiny
// footprint change switch every pixel on a face to another mip in one frame.
fn albedo_texel(uv: vec2f, dx: vec2f, dy: vec2f, image: vec4u) -> vec4f {
    if image.w == 0u { return vec4f(1.0); }
    var size = image.yz;
    var base = image.x;
    let extent = vec2f(size);
    let rho = max(length(dx * extent), length(dy * extent));
    let lod = clamp(log2(max(1.0, rho)), 0.0, f32(image.w - 1u));
    for (var mip = 0u; mip < u32(lod); mip++) {
        base += size.x * size.y;
        size = max(size / 2u, vec2u(1u));
    }
    let fine = albedo_level(uv, size, base);
    let weight = fract(lod);
    if weight == 0.0 { return fine; }
    let coarse = albedo_level(uv, max(size / 2u, vec2u(1u)), base + size.x * size.y);
    return mix(fine, coarse, weight);
}

fn stone_hash(p: vec2f) -> f32 {
    let q = fract(vec3f(p.xyx) * 0.1031);
    let r = q + dot(q, q.yzx + 33.33);
    return fract((r.x + r.y) * r.z);
}

// Value and analytic gradient of the same C1 height field, continuous across world tiles.
fn road_noise(p: vec2f) -> vec3f {
    let cell = floor(p);
    let t = fract(p);
    let u = t * t * (3.0 - 2.0 * t);
    let du = 6.0 * t * (1.0 - t);
    let a = stone_hash(cell);
    let b = stone_hash(cell + vec2f(1.0, 0.0));
    let c = stone_hash(cell + vec2f(0.0, 1.0));
    let d = stone_hash(cell + vec2f(1.0));
    return vec3f(mix(mix(a, b, u.x), mix(c, d, u.x), u.y),
        du.x * mix(b - a, d - c, u.y), du.y * mix(c - a, d - b, u.x));
}

// Opt-in via limits.w bit 1; bit 0 retains the sRGB attachment contract.
// Values are in screen pixels (Y down), matching the host's NDC jitter sequence.
fn jitter_delta_pixels() -> vec2f {
    let flags = PbrFrame[0].limits.w;
    if (flags & 2u) == 0u { return vec2f(0.0); }
    let samples = array(vec2f(0.0), vec2f(-0.25, -1.0 / 6.0),
        vec2f(0.25, 7.0 / 18.0), vec2f(-0.375, 1.0 / 18.0),
        vec2f(0.125, -5.0 / 18.0), vec2f(-0.125, 5.0 / 18.0),
        vec2f(0.375, -1.0 / 18.0), vec2f(-0.4375, -7.0 / 18.0));
    return samples[(flags >> 5u) & 7u] - samples[(flags >> 2u) & 7u];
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
    let current_uv = clip_uv(v.current_clip);
    // clip_uv is normalized screen position even under perspective interpolation.
    // Take derivatives before divergent material branches; no resolution field is needed.
    let pixel_uv = vec2f(dpdx(current_uv.x), dpdy(current_uv.y));
    // Tokuyoshi & Kaplanyan (2019) Geometric Specular AA:
    // Estimate sub-pixel normal variance sigma^2 = 0.25 * (|dn/dx|^2 + |dn/dy|^2) via 2x2 quad
    // derivatives and fold it into squared GGX roughness below. MUST execute before any divergent
    // alpha-mask `discard` so WGSL/Metal uniform-control-flow validation holds and quad lanes agree.
    let vn = unit_normal(v.normal);
    let dndu = dpdx(vn);
    let dndv = dpdy(vn);
    let variance = 0.25 * (dot(dndu, dndu) + dot(dndv, dndv));
    let tex = albedo_texel(v.uv, uv_dx, uv_dy, row.albedo);
    let flags = u32(draw.emissive_flags.w);
    if (flags & 2u) != 0u && tex.a < mask_cutoff(draw) { discard; }
    var albedo = draw.base_color.rgb * tex.rgb;
    var n = vn;
    var roughness = draw.pbr_params.x;
    var coat = draw.pbr_params.zw;
    if (flags & 1u) != 0u {
        let p = v.world.xz;
        let footprint = length(dx) + length(dy);
        let coarse = road_noise(p * 0.14).x;
        let medium = road_noise(p * 1.45 + vec2f(17.3, -8.1)).x;
        let aggregate = road_noise(p * 32.0 + vec2f(-5.2, 11.4));
        let basin = 0.65 * coarse + 0.35 * medium;
        let wetness = clamp(PbrFrame[0].uniforms.sun_color_wetness.w, 0.0, 1.0);
        let local_wet = clamp(wetness * (0.35 + 1.05 * basin), 0.0, 1.0);
        // Water collects only in localized low basins; dry/damp tarmac keeps fine-grain aggregate texture.
        let puddle = smoothstep(0.52, 0.78, local_wet);
        let stone = road_noise(p * 95.0);
        let agg_weight = 1.0 - smoothstep(0.45, 1.5, 32.0 * footprint);
        let stone_weight = 1.0 - smoothstep(0.35, 1.2, 95.0 * footprint);
        let slope = 0.045 * aggregate.yz * agg_weight + 0.065 * stone.yz * stone_weight;
        let perturb = vec3f(slope.x, 0.0, slope.y);
        n = unit_normal(n - (perturb - n * dot(n, perturb)) * (1.0 - puddle));
        n = unit_normal(mix(n, vec3f(0.0, 1.0, 0.0), puddle));
        var rubber = 0.0;
        if (flags & 4u) != 0u {
            let lateral = v.uv.y * 8.0;
            let line = 0.55 * sin(v.uv.x * 0.17) + 0.25 * sin(v.uv.x * 0.43);
            rubber = (1.0 - smoothstep(0.65, 2.2, abs(lateral - line))) * (0.65 + 0.35 * medium);
        }
        let patch_var = 0.88 + 0.22 * coarse + 0.10 * (aggregate.x - 0.5) * agg_weight + 0.12 * (stone.x - 0.5) * stone_weight;
        albedo *= patch_var * mix(1.0, 0.56, local_wet) * (1.0 - 0.24 * rubber);
        let damp_rough = mix(max(roughness, 0.80), 0.50, smoothstep(0.15, 0.65, local_wet));
        roughness = mix(damp_rough + 0.06 * (0.5 - aggregate.x) * agg_weight, 0.055, puddle);
        coat = mix(coat, vec2f(0.95, 0.055), puddle);
    } else if (flags & 8u) != 0u {
        // Terrain grass/meadow multi-scale organic variation.
        let p = v.world.xz;
        let footprint = length(dx) + length(dy);
        let macro_patch = road_noise(p * 0.08).x;
        let tuft = road_noise(p * 1.8 + vec2f(9.1, -3.4));
        let blades = road_noise(p * 11.0);
        let tuft_w = 1.0 - smoothstep(0.45, 1.8, 1.8 * footprint);
        let blade_w = 1.0 - smoothstep(0.35, 1.3, 11.0 * footprint);
        let perturb = vec3f(tuft.y * 0.14 * tuft_w + blades.y * 0.16 * blade_w, 0.0,
            tuft.z * 0.14 * tuft_w + blades.z * 0.16 * blade_w);
        n = unit_normal(n - (perturb - n * dot(n, perturb)));
        let tint = mix(vec3f(0.84, 0.90, 0.76), vec3f(1.08, 1.02, 0.86), macro_patch);
        albedo *= tint * (1.0 + 0.14 * (tuft.x - 0.5) * tuft_w + 0.10 * (blades.x - 0.5) * blade_w);
        roughness = max(roughness, 0.92);
    } else if (flags & 16u) != 0u {
        // Organic foliage canopy leaf-cluster breakup (eliminates plastic sheen on trees).
        let p3 = v.world.xz + vec2f(v.world.y * 0.73, -v.world.y * 0.59);
        let leaf_a = road_noise(p3 * 1.9);
        let leaf_b = road_noise(p3 * 6.5 + vec2f(13.7, -4.2));
        let dapple = 0.72 + 0.42 * leaf_a.x + 0.18 * (leaf_b.x - 0.5);
        let perturb = vec3f(leaf_a.y * 0.32 + leaf_b.y * 0.18, 0.15 * (leaf_a.x - 0.5),
            leaf_a.z * 0.32 + leaf_b.z * 0.18);
        n = unit_normal(n + perturb);
        albedo *= dapple;
        roughness = max(roughness, 0.88);
    }
    var motion = vec2f(0.0);
    var previous_depth = 0.0;
    if v.previous_clip.w > 0.0 {
        // Velocity excludes subpixel sampling motion. TAA restores the jitter delta only
        // for history addressing, so stationary surfaces have zero motion speed.
        motion = clip_uv(v.previous_clip) - current_uv - jitter_delta_pixels() * pixel_uv;
        previous_depth = log2(1.0 + v.previous_clip.w);
    }
    // Fold isotropic normal variance into GGX alpha^2 (Tokuyoshi 2019 Eq. 12) to kill 1-px bevel
    // and brake-rotor specular staircasing at 1 spp. Caps (0.18 base / 0.14 coat) prevent hard
    // polygon creases from turning matte; floors (0.002 / 0.0009) keep GGX D numerically bounded.
    let r_sq = clamp(roughness * roughness + min(2.0 * variance, 0.18), 0.002, 1.0);
    let cr_sq = clamp(coat.y * coat.y + min(1.5 * variance, 0.14), 0.0009, 1.0);
    coat.y = select(clamp(coat.y, 0.028, 1.0), sqrt(cr_sq), coat.x > 0.0);
    return GBuffer(vec4f(albedo, clamp(draw.pbr_params.y, 0.0, 1.0)),
        vec4f(n, sqrt(r_sq)),
        vec4f(draw.emissive_flags.rgb, clamp(coat.x, 0.0, 1.0)),
        vec4f(motion, previous_depth, coat.y));
}
