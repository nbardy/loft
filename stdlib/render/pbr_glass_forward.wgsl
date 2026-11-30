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
    return unit_or((cofactor * n) * select(-1.0, 1.0, dot(x, cofactor_x) >= 0.0), vec3f(0.0, 1.0, 0.0));
}

@group(3) @binding(0) var SceneDepth: texture_depth_2d;
@group(3) @binding(1) var OpaqueColor: texture_2d<f32>;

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
    let blur = 0.10 * roughness * roughness;
    let sky_weight = smoothstep(-0.12 - blur, 0.06 + blur, dir.y);
    // Warm-grey asphalt receives skylight and Lambertian bounce from the low sun.
    let ground_light = max(f.sky_horizon_pad.rgb, vec3f(0.0)) +
        max(f.sun_color_wetness.rgb, vec3f(0.0)) * (max(f.sun_dir_intensity.w, 0.0) * max(sun_dir.y, 0.0) / PI);
    let ground = vec3f(0.10, 0.092, 0.082) * ground_light *
        mix(1.0, 0.65, clamp(f.sun_color_wetness.w, 0.0, 1.0));
    if sky_weight == 0.0 { return ground; }
    return mix(ground, sky_radiance(dir, sun_dir, roughness, 0.0), sky_weight);
}

fn eval_sky(dir: vec3f, sun_dir: vec3f) -> vec3f {
    return sky_radiance(dir, sun_dir, 0.0, 1.0);
}

fn sky_reflection(dir: vec3f, sun_dir: vec3f, roughness: f32) -> vec3f {
    // The direct GGX term owns the solar disk; the environment retains its warm glow.
    let sharp = environment_radiance(dir, sun_dir, roughness);
    let broad = environment_radiance(unit_or(dir + vec3f(0.0, 0.65, 0.0), dir), sun_dir, 1.0);
    return mix(sharp, broad, roughness * roughness);
}

fn ndc_uv(p: vec2f) -> vec2f { return p * vec2f(0.5, -0.5) + 0.5; }

fn to_pixel(uv: vec2f, size: vec2u) -> vec2i {
    return clamp(vec2i(uv * vec2f(size)), vec2i(0), vec2i(size) - 1);
}

struct RaySample {
    uv: vec2f,
    gap: f32,
    valid: bool,
}

fn reflection_sample(p: vec3f, size: vec2u) -> RaySample {
    let f = PbrFrame[0].uniforms;
    let clip = f.view_proj * vec4f(p, 1.0);
    if clip.w <= 1e-8 { return RaySample(vec2f(0.0), 0.0, false); }
    let ndc = clip.xyz / clip.w;
    let uv = ndc_uv(ndc.xy);
    if any(uv <= vec2f(0.0)) || any(uv >= vec2f(1.0)) || ndc.z <= 0.0 || ndc.z >= 1.0 {
        return RaySample(uv, 0.0, false);
    }
    let pixel = to_pixel(uv, size);
    let z = textureLoad(SceneDepth, pixel, 0);
    if z >= 1.0 { return RaySample(uv, -1000.0, true); }
    let sample_uv = (vec2f(pixel) + 0.5) / vec2f(size);
    let h = f.inv_view_proj * vec4f((sample_uv - 0.5) * vec2f(2.0, -2.0), z, 1.0);
    if abs(h.w) <= 1e-8 { return RaySample(uv, 0.0, false); }
    let surface = h.xyz / h.w;
    return RaySample(uv, distance(f.eye_time.xyz, p) - distance(f.eye_time.xyz, surface), true);
}

// xy contains the hit UV and z contains confidence, including screen-edge fade.
fn march_reflection(origin: vec3f, dir: vec3f, roughness: f32) -> vec3f {
    if roughness >= 0.72 { return vec3f(0.0); }
    let size = textureDimensions(SceneDepth);
    let start_sample = reflection_sample(origin, size);
    let start_pixel = to_pixel(start_sample.uv, size);
    var previous_t = 0.0;
    var previous_gap = -1e-4;
    for (var i = 1; i <= 32; i++) {
        let t = 0.14 + 0.055 * f32(i * i);
        var hit = reflection_sample(origin + dir * t, size);
        if !hit.valid { break; }
        if previous_gap < 0.0 && hit.gap >= 0.0 {
            var low = previous_t;
            var high = t;
            for (var refine = 0; refine < 4; refine++) {
                let mid = (low + high) * 0.5;
                let sample_at_mid = reflection_sample(origin + dir * mid, size);
                if sample_at_mid.valid && sample_at_mid.gap >= 0.0 {
                    high = mid;
                    hit = sample_at_mid;
                } else {
                    low = mid;
                }
            }
            let thickness = 0.14 + 0.014 * high;
            if hit.gap <= thickness && any(to_pixel(hit.uv, size) != start_pixel) {
                let edge = min(hit.uv, 1.0 - hit.uv);
                let fade = smoothstep(0.0, 0.10, min(edge.x, edge.y));
                return vec3f(hit.uv, fade * (1.0 - smoothstep(0.28, 0.72, roughness)) *
                    (1.0 - smoothstep(42.0, 57.0, high)));
            }
        }
        previous_t = t;
        previous_gap = hit.gap;
    }
    return vec3f(0.0);
}

struct GlassVertex {
    @builtin(position) position: vec4f,
    @location(0) world: vec3f,
    @location(1) normal: vec3f,
    @location(2) @interpolate(flat) draw_index: u32,
}

fn project_glass(v: VertexInput, draw_index: u32) -> GlassVertex {
    let model = PbrDraws[draw_index].instance.model;
    let world = model * vec4f(v.pos, 1.0);
    return GlassVertex(PbrFrame[0].uniforms.view_proj * world, world.xyz,
        world_normal(model, v.normal), draw_index);
}

@vertex fn vs_mesh(v: VertexInput, @builtin(instance_index) draw_index: u32) -> GlassVertex {
    return project_glass(v, draw_index);
}

@vertex fn vs_pull(@builtin(vertex_index) i: u32) -> GlassVertex {
    let limits = PbrFrame[0].limits;
    if i < limits.x || i >= min(limits.y, arrayLength(&PbrCorners)) {
        return GlassVertex(vec4f(0.0, 0.0, 2.0, 1.0), vec3f(0.0), vec3f(0.0, 1.0, 0.0), 0u);
    }
    let corner = PbrCorners[i];
    return project_glass(vertex_input(corner.x), corner.y);
}

@fragment fn fs_glass(g: GlassVertex, @builtin(front_facing) front: bool) -> @location(0) vec4f {
    // Tokuyoshi (2019) Geometric Specular AA on glass curvature; MUST precede the manual depth
    // `discard` below to satisfy WGSL uniform-control-flow rules for `dpdx`/`dpdy`.
    let n_raw = unit_or(g.normal, vec3f(0.0, 1.0, 0.0));
    let n = select(-n_raw, n_raw, front);
    let dx = dpdx(n);
    let dy = dpdy(n);
    let variance = 0.25 * (dot(dx, dx) + dot(dy, dy));
    let draw = PbrDraws[g.draw_index].instance;
    let r = clamp(draw.pbr_params.x, 0.02, 0.05);
    let glass_roughness = sqrt(clamp(r * r + min(1.5 * variance, 0.14), 0.001, 1.0));

    let pixel = vec2i(g.position.xy);
    // M2 cannot bind a sampled attachment as read-only depth. Test against opaque depth explicitly.
    if g.position.z >= textureLoad(SceneDepth, pixel, 0) { discard; }

    let f = PbrFrame[0].uniforms;
    let v = unit_or(f.eye_time.xyz - g.world, n);
    let nv = max(dot(n, v), 1e-4);
    let sun_dir = unit_or(f.sun_dir_intensity.xyz, vec3f(0.0, 1.0, 0.0));
    // Air-to-glass reflectance for IOR 1.52 (0.04258 at normal incidence).
    let ratio = (1.52 - 1.0) / (1.52 + 1.0);
    let f0 = vec3f(ratio * ratio);
    let fresnel_raw = schlick(nv, f0).x;
    // Looking out from inside a cockpit: cap grazing Fresnel, suppress unshadowed sun glare,
    // attenuate fallback sky and interior SSR bounce, and halve tint absorption for clarity.
    let fresnel = select(min(fresnel_raw, 0.22), fresnel_raw, front);
    let refl = reflect(-v, n);
    let hit = march_reflection(g.world + n * 0.035, refl, glass_roughness);
    var reflected = sky_reflection(refl, sun_dir, glass_roughness) * select(0.15, 1.0, front);
    if hit.z > 0.0 {
        let p = to_pixel(hit.xy, textureDimensions(OpaqueColor));
        let bounce = textureLoad(OpaqueColor, p, 0).rgb * select(0.35, 1.0, front);
        reflected = mix(reflected, bounce, hit.z);
    }
    let nl = max(dot(n, sun_dir), 0.0);
    var sun = vec3f(0.0);
    if front && nl > 0.0 && f.sun_dir_intensity.w > 0.0 {
        let h = unit_or(v + sun_dir, n);
        // The finite sun disk broadens the otherwise subpixel GGX highlight.
        let spec = schlick(dot(v, h), f0) *
            ggx(nv, nl, clamp(dot(n, h), 0.0, 1.0), max(glass_roughness, 0.055));
        sun = f.sun_color_wetness.rgb * f.sun_dir_intensity.w * (nl * min(spec, vec3f(16.0)));
    }
    let tint_alpha = clamp(draw.base_color.a, 0.0, 0.8) * select(0.5, 1.0, front);
    let absorption = (1.0 - fresnel) * tint_alpha;
    let material_alpha = fresnel + absorption;
    // Floor output alpha to 0.14 so TAA's `glass_damp = smoothstep(0.02, 0.25, max_alpha)` detects
    // every windshield/window border pixel (forward glass skips MotionVec); the extra background
    // term below mathematically cancels the floored alpha during straight-alpha blending so visual
    // glass transmittance stays physically exact.
    let alpha = clamp(material_alpha, 0.14, 1.0);
    let background = textureLoad(OpaqueColor, pixel, 0).rgb;
    // Return the extra background removed by the TAA alpha floor during straight-alpha blending.
    let transmitted = background * (absorption * draw.base_color.rgb + (alpha - material_alpha));
    let color = (fresnel * reflected + sun + transmitted) / alpha;
    return vec4f(clamp(color, vec3f(0.0), vec3f(65000.0)), alpha);
}
