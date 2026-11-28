enable wgpu_ray_query;

// Dispatch both entries over ceil(full_size / 2), in separate compute passes.
// One BLAS geometry per draw, ordered like its packed corners. Custom data is
// the draw index. Mark alpha-tested BLAS geometry nonopaque for candidate tests.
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

@group(1) @binding(1) var<storage, read> PbrDraws: array<DrawRow>;
@group(1) @binding(2) var<storage, read> PbrVertices: array<PackedVertex>;
@group(1) @binding(3) var<storage, read> PbrCorners: array<vec2u>;
@group(1) @binding(4) var<storage, read> PbrAlbedoTexels: array<u32>;
// Upload the first packed corner of each draw (after opaque/glass partitioning).
@group(1) @binding(5) var<storage, read> PbrFirstCorner: array<u32>;
@group(3) @binding(0) var GBufferNormal: texture_2d<f32>;
@group(3) @binding(1) var GBufferCoat: texture_2d<f32>;
@group(3) @binding(2) var SceneDepth: texture_depth_2d;
@group(3) @binding(3) var SceneTlas: acceleration_structure;
@group(3) @binding(4) var RawReflection: texture_storage_2d<rgba16float, write>;
@group(3) @binding(5) var ReflectionInput: texture_2d<f32>;
@group(3) @binding(6) var MotionVec: texture_2d<f32>;
@group(3) @binding(7) var ReflectionHistory: texture_2d<f32>;
@group(3) @binding(8) var FilteredReflection: texture_storage_2d<rgba16float, write>;

// Double the step for subsequent spatial passes. Apply history only on the last
// pass. Clear both half-resolution history textures when the size or epoch changes.
override atrous_step: u32 = 1u;
override history_weight: f32 = 0.85;

const PI: f32 = 3.14159265359;

fn unit_or(v: vec3f, fallback: vec3f) -> vec3f {
    return select(fallback, v * inverseSqrt(max(dot(v, v), 1e-20)), dot(v, v) > 1e-20);
}

fn schlick(cosine: f32, f0: vec3f) -> vec3f {
    let x = 1.0 - clamp(cosine, 0.0, 1.0);
    let x2 = x * x;
    return f0 + (1.0 - f0) * x2 * x2 * x;
}

// GGX D with height-correlated Smith visibility, returning D * G / (4 N.V N.L).
fn ggx(nv: f32, nl: f32, nh: f32, roughness: f32) -> f32 {
    let a = roughness * roughness;
    let a2 = a * a;
    let d = (1.0 - nh * nh) + nh * nh * a2;
    let lambda_v = nl * sqrt(a2 + (1.0 - a2) * nv * nv);
    let lambda_l = nv * sqrt(a2 + (1.0 - a2) * nl * nl);
    return a2 / (PI * d * d) * (0.5 / max(lambda_v + lambda_l, 1e-5));
}

// Single scattering in a finite atmosphere. The phase functions are Rayleigh and
// Cornette-Shanks Mie; the Chapman-like air mass controls optical depth near the horizon.
fn cloud_hash(p: vec2f) -> f32 {
    let q = fract(vec3f(p.xyx) * 0.1031);
    let r = q + dot(q, q.yzx + 33.33);
    return fract((r.x + r.y) * r.z);
}

fn cloud_noise(p: vec2f) -> f32 {
    let cell = floor(p);
    let t = fract(p);
    let u = t * t * (3.0 - 2.0 * t);
    return mix(mix(cloud_hash(cell), cloud_hash(cell + vec2f(1.0, 0.0)), u.x),
        mix(cloud_hash(cell + vec2f(0.0, 1.0)), cloud_hash(cell + vec2f(1.0)), u.x), u.y);
}

fn sky_radiance(dir: vec3f, sun_dir: vec3f, roughness: f32, disk_strength: f32) -> vec3f {
    let f = PbrFrame[0].uniforms;
    let mu = clamp(dot(dir, sun_dir), -1.0, 1.0);
    let y = max(dir.y, 0.0);
    let air = 1.0 / (y + 0.15 * pow(3.885 + y * 90.0, -1.253));
    let sun_air = 1.0 / (max(sun_dir.y, 0.02) + 0.04);
    let rayleigh = vec3f(0.055, 0.13, 0.28);
    let mie = vec3f(0.024);
    let extinction = rayleigh + mie;
    let scatter = (1.0 - exp(-extinction * air)) / extinction;
    let sun_transmit = exp(-extinction * sun_air * 0.3);
    let phase_r = (3.0 / (16.0 * PI)) * (1.0 + mu * mu);
    let g = 0.76;
    let phase_m = (3.0 / (8.0 * PI)) * (1.0 - g * g) * (1.0 + mu * mu) /
        ((2.0 + g * g) * pow(1.0 + g * g - 2.0 * g * mu, 1.5));
    let gradient = mix(f.sky_horizon_pad.rgb, f.sky_zenith_exposure.rgb, sqrt(y));
    let daylight = max(f.sun_dir_intensity.w, 0.0) * max(f.sun_color_wetness.rgb, vec3f(0.0));
    let disc = smoothstep(0.999984, 0.999990, mu);
    let sky = 0.2 * gradient + scatter * (rayleigh * phase_r + mie * phase_m) * sun_transmit * daylight;
    // Thin cirrus: three low-frequency octaves stretched along the prevailing wind.
    let cloud_p = dir.xz / max(dir.y, 0.08) * vec2f(0.32, 0.85);
    let cloud = 0.57 * cloud_noise(cloud_p) + 0.29 * cloud_noise(cloud_p * 2.03 + 7.1) +
        0.14 * cloud_noise(cloud_p * 4.11 - 3.7);
    let wisps = smoothstep(0.57, 0.78, cloud) * smoothstep(0.08, 0.35, dir.y);
    let glow = pow(max(mu, 0.0), 12.0) * vec3f(0.28, 0.15, 0.065);
    var color = sky + daylight * (glow + disk_strength * disc * sun_transmit * 12.0);
    color = mix(color, color + 0.22 * f.sky_horizon_pad.rgb, wisps * (1.0 - 0.6 * roughness));

    return color;
}

fn environment_radiance(dir: vec3f, sun_dir: vec3f, roughness: f32) -> vec3f {
    let f = PbrFrame[0].uniforms;
    let blur = 0.0015 + 0.10 * roughness * roughness;
    let sky_weight = smoothstep(-0.04 - blur, -0.02 + blur, dir.y);
    let ground = vec3f(0.035, 0.039, 0.042) * max(f.sky_horizon_pad.rgb, vec3f(0)) *
        mix(1.0, 0.65, clamp(f.sun_color_wetness.w, 0.0, 1.0));
    if sky_weight == 0.0 { return ground; }
    return mix(ground, sky_radiance(dir, sun_dir, roughness, 0.0), sky_weight);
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

fn to_linear(srgb: vec3f) -> vec3f {
    return select(srgb / 12.92, pow((srgb + 0.055) / 1.055, vec3f(2.4)), srgb > vec3f(0.04045));
}

// Mips are tightly packed, largest first, in sRGB RGBA8. Decode before interpolating.
fn albedo_texel(uv: vec2f, level: u32, image: vec4u) -> vec4f {
    if image.w == 0u { return vec4f(1.0); }
    var size = image.yz;
    var base = image.x;
    let lod = min(level, image.w - 1u);
    for (var mip = 0u; mip < lod; mip++) {
        base += size.x * size.y;
        size = max(size / 2u, vec2u(1u));
    }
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

fn jitter_delta_pixels() -> vec2f {
    let flags = PbrFrame[0].limits.w;
    if (flags & 2u) == 0u { return vec2f(0.0); }
    let samples = array(vec2f(0.0), vec2f(-0.25, -1.0 / 6.0),
        vec2f(0.25, 7.0 / 18.0), vec2f(-0.375, 1.0 / 18.0),
        vec2f(0.125, -5.0 / 18.0), vec2f(-0.125, 5.0 / 18.0),
        vec2f(0.375, -1.0 / 18.0), vec2f(-0.4375, -7.0 / 18.0));
    return samples[(flags >> 5u) & 7u] - samples[(flags >> 2u) & 7u];
}

fn hash32(input: u32) -> u32 {
    let state = input * 747796405u + 2891336453u;
    let word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return (word >> 22u) ^ word;
}

fn full_pixel(p: vec2u) -> vec2u {
    return min(2u * p + 1u, textureDimensions(SceneDepth) - 1u);
}

// Sample the GGX distribution of visible normals in the stretched view frame.
fn ggx_direction(n: vec3f, v: vec3f, roughness: f32, xi: vec2f) -> vec3f {
    let axis = select(vec3f(0, 0, 1), vec3f(0, 1, 0), abs(n.z) > 0.99);
    let t = normalize(cross(axis, n));
    let basis = mat3x3f(t, cross(n, t), n);
    let alpha = max(0.001, roughness * roughness);
    let view = transpose(basis) * v;
    let vh = normalize(vec3f(alpha * view.xy, max(view.z, 1e-5)));
    let t1 = unit_or(vec3f(-vh.y, vh.x, 0), vec3f(1, 0, 0));
    let r = sqrt(xi.x);
    let x = r * cos(2.0 * PI * xi.y);
    let y = mix(sqrt(max(0.0, 1.0 - x*x)), r * sin(2.0 * PI * xi.y), 0.5 * (1.0 + vh.z));
    let nh = t1 * x + cross(vh, t1) * y + vh * sqrt(max(0.0, 1.0 - x*x - y*y));
    let h = basis * normalize(vec3f(alpha * nh.xy, max(nh.z, 0.0)));
    return reflect(-v, h);
}

struct HitTriangle {
    a: PackedVertex, b: PackedVertex, c: PackedVertex, weights: vec3f,
}

fn hit_triangle(hit: RayIntersection) -> HitTriangle {
    let first = PbrFirstCorner[hit.instance_custom_data] + 3u * hit.primitive_index;
    let bc = hit.barycentrics;
    return HitTriangle(PbrVertices[PbrCorners[first].x], PbrVertices[PbrCorners[first + 1u].x],
        PbrVertices[PbrCorners[first + 2u].x], vec3f(1.0 - bc.x - bc.y, bc));
}

fn hit_uv(tri: HitTriangle) -> vec2f {
    return tri.a.normal_yz_uv.zw * tri.weights.x + tri.b.normal_yz_uv.zw * tri.weights.y +
        tri.c.normal_yz_uv.zw * tri.weights.z;
}

fn hit_radiance(hit: RayIntersection, origin: vec3f, sun_dir: vec3f, mirror: bool) -> vec3f {
    let tri = hit_triangle(hit);
    let w = tri.weights;
    let row = PbrDraws[hit.instance_custom_data];
    let draw = row.instance;
    let pos_nx = tri.a.position_normal_x * w.x + tri.b.position_normal_x * w.y + tri.c.position_normal_x * w.z;
    let nyz = tri.a.normal_yz_uv.xy * w.x + tri.b.normal_yz_uv.xy * w.y + tri.c.normal_yz_uv.xy * w.z;
    let world = (draw.model * vec4f(pos_nx.xyz, 1)).xyz;
    let v = unit_or(origin - world, vec3f(0, 1, 0));
    let normal = world_normal(draw.model, vec3f(pos_nx.w, nyz));
    let n = select(-normal, normal, dot(normal, v) >= 0.0);
    let dist = distance(origin, world);
    let mip = select(2u, min(u32(floor(log2(max(1.0, dist * 0.25)))), 3u), mirror);
    let albedo = draw.base_color.rgb * albedo_texel(hit_uv(tri), mip, row.albedo).rgb;
    let f = PbrFrame[0].uniforms;
    let metal = draw.pbr_params.y;
    let diffuse = albedo * (1.0 - metal) / PI;
    let ambient = mix(f.sky_horizon_pad.rgb, f.sky_zenith_exposure.rgb, 0.5 + 0.5 * n.y);
    let h = unit_or(sun_dir + v, n);
    let nl = max(dot(n, sun_dir), 0.0);
    let fresnel = schlick(dot(v, h), mix(vec3f(0.04), albedo, metal));
    let spec = fresnel * ggx(max(dot(n, v), 1e-4), nl, clamp(dot(n, h), 0.0, 1.0), max(0.058, draw.pbr_params.x));
    return draw.emissive_flags.rgb + diffuse * ambient + ((1.0 - fresnel) * diffuse + spec) *
        (nl * f.sun_dir_intensity.w) * f.sun_color_wetness.rgb;
}

fn trace_half(id: vec3u) {
    if any(id.xy >= textureDimensions(RawReflection)) { return; }
    let p = full_pixel(id.xy);
    let z = textureLoad(SceneDepth, p, 0);
    if z >= 1.0 {
        textureStore(RawReflection, id.xy, vec4f(0));
        return;
    }
    let nr = textureLoad(GBufferNormal, p, 0);
    let coat = textureLoad(GBufferCoat, p, 0).a;
    if nr.w >= 0.45 && coat <= 0.1 {
        textureStore(RawReflection, id.xy, vec4f(0));
        return;
    }
    let f = PbrFrame[0].uniforms;
    let uv = (vec2f(p) + 0.5) / vec2f(textureDimensions(SceneDepth));
    let point = f.inv_view_proj * vec4f((uv - 0.5) * vec2f(2, -2), z, 1);
    let world = point.xyz / point.w;
    let v = normalize(f.eye_time.xyz - world);
    let n = normalize(nr.xyz);
    let rough = mix(nr.w, min(nr.w, textureLoad(MotionVec, p, 0).w), smoothstep(0.0, 0.4, coat));
    let mirror = rough <= 0.035;
    var dir = reflect(-v, n);
    if !mirror {
        let seed = hash32(id.x + id.y * textureDimensions(RawReflection).x) ^
            hash32(bitcast<u32>(f.eye_time.w) ^ PbrFrame[0].limits.w);
        let xi = vec2f(vec2u(hash32(seed), hash32(seed ^ 0x9e3779b9u)) >> vec2u(8u)) / 16777216.0;
        let glossy = ggx_direction(n, v, rough, xi);
        dir = select(dir, glossy, dot(n, glossy) > 0.0);
    }
    let origin = world + n * select(0.015, 0.005, mirror);
    let t_min = select(0.001, 0.002, mirror);
    var radiance = vec3f(0.0);
    let sun_dir = unit_or(f.sun_dir_intensity.xyz, vec3f(0, 1, 0));
    var query: ray_query;
    rayQueryInitialize(&query, SceneTlas, RayDesc(0u, 0xffu, t_min, 10000.0, origin, dir));
    while rayQueryProceed(&query) {
        let candidate = rayQueryGetCandidateIntersection(&query);
        if candidate.kind == RAY_QUERY_INTERSECTION_TRIANGLE {
            let row = PbrDraws[candidate.instance_custom_data];
            if (u32(row.instance.emissive_flags.w) & 2u) == 0u ||
                albedo_texel(hit_uv(hit_triangle(candidate)), 0u, row.albedo).a >= mask_cutoff(row.instance) {
                rayQueryConfirmIntersection(&query);
            }
        }
    }
    let hit = rayQueryGetCommittedIntersection(&query);
    if hit.kind == RAY_QUERY_INTERSECTION_TRIANGLE {
        radiance = hit_radiance(hit, origin, sun_dir, mirror);
    } else {
        // The sampled GGX direction already integrates the rough lobe over time.
        radiance = environment_radiance(dir, sun_dir, 0.0);
    }
    // Positive log clip depth doubles as validity for filtering and disocclusion.
    let log_depth = log2(1.0 + 1.0 / point.w);
    textureStore(RawReflection, id.xy, vec4f(clamp(radiance, vec3f(0), vec3f(65000)), log_depth));
}

fn denoise_half(id: vec3u) {
    let size = textureDimensions(FilteredReflection);
    if any(id.xy >= size) { return; }
    let center = textureLoad(ReflectionInput, id.xy, 0);
    if center.a <= 0.0 {
        textureStore(FilteredReflection, id.xy, vec4f(0));
        return;
    }
    let p = full_pixel(id.xy);
    let guide = textureLoad(GBufferNormal, p, 0);
    // Crisp mirrors bypass spatial blur and temporal history blend to avoid motion ghosting.
    if guide.w <= 0.035 {
        textureStore(FilteredReflection, id.xy, center);
        return;
    }
    let n0 = normalize(guide.xyz);
    var sum = vec3f(0.0);
    var total = 0.0;
    var low = center.rgb;
    var high = center.rgb;
    for (var y = -1; y <= 1; y++) {
        for (var x = -1; x <= 1; x++) {
            let q = vec2i(id.xy) + vec2i(x, y) * i32(atrous_step);
            if any(q < vec2i(0)) || any(q >= vec2i(size)) { continue; }
            let tap = textureLoad(ReflectionInput, q, 0);
            if tap.a <= 0.0 { continue; }
            let g = textureLoad(GBufferNormal, full_pixel(vec2u(q)), 0);
            let n1 = normalize(g.xyz);
            let spatial = f32((2 - abs(x)) * (2 - abs(y)));
            let weight = spatial * pow(max(dot(n0, n1), 0.0), 32.0) *
                exp(-48.0 * abs(tap.a - center.a) - 12.0 * abs(g.w - guide.w));
            sum += weight * tap.rgb;
            total += weight;
            if weight > 0.05 { low = min(low, tap.rgb); high = max(high, tap.rgb); }
        }
    }
    var color = sum / max(total, 1e-6);
    if history_weight > 0.0 && PbrFrame[0].limits.z != 0u {
        let motion = textureLoad(MotionVec, p, 0);
        let full = vec2f(textureDimensions(SceneDepth));
        let prev_uv = (vec2f(p) + 0.5 + jitter_delta_pixels()) / full + motion.xy;
        if motion.z > 0.0 && all(prev_uv >= vec2f(0)) && all(prev_uv < vec2f(1)) {
            let prev = textureLoad(ReflectionHistory, vec2u(prev_uv * full) / 2u, 0);
            let depth_match = 1.0 - smoothstep(0.012, 0.045, abs(prev.a - motion.z));
            if prev.a > 0.0 {
                color = mix(color, clamp(prev.rgb, low, high), clamp(history_weight, 0.0, 1.0) * depth_match);
            }
        }
    }
    textureStore(FilteredReflection, id.xy, vec4f(color, center.a));
}

@compute @workgroup_size(8, 8) fn rt_reflect_trace(@builtin(global_invocation_id) id: vec3u) {
    trace_half(id);
}

@compute @workgroup_size(8, 8) fn rt_reflect_denoise(@builtin(global_invocation_id) id: vec3u) {
    denoise_half(id);
}

@compute @workgroup_size(8, 8) fn rt_reflect_half(@builtin(global_invocation_id) id: vec3u) {
    trace_half(id);
}

@compute @workgroup_size(8, 8) fn denoise_reflect_half(@builtin(global_invocation_id) id: vec3u) {
    denoise_half(id);
}
