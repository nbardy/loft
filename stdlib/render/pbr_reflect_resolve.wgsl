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

@group(3) @binding(0) var GBufferAlbedo: texture_2d<f32>;
@group(3) @binding(1) var GBufferNormal: texture_2d<f32>;
@group(3) @binding(2) var GBufferCoat: texture_2d<f32>;
@group(3) @binding(3) var MotionVec: texture_2d<f32>;
@group(3) @binding(4) var SceneDepth: texture_depth_2d;
@group(3) @binding(5) var PbrShadowMap: texture_depth_2d;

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
fn eval_sky(dir: vec3f, sun_dir: vec3f) -> vec3f {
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
    let ground = 0.12 * f.sky_horizon_pad.rgb;
    return mix(ground, sky + disc * daylight * sun_transmit * 12.0, smoothstep(-0.14, 0.02, dir.y));
}

fn sky_reflection(dir: vec3f, sun_dir: vec3f, roughness: f32) -> vec3f {
    // The GGX direct term accounts for the sun disk; keep the environment sample off it.
    let off_disk = unit_or(dir + 0.008 * unit_or(dir - sun_dir, vec3f(1.0, 0.0, 0.0)), dir);
    let broad = eval_sky(unit_or(dir + vec3f(0.0, 0.65, 0.0), dir), sun_dir);
    return mix(eval_sky(off_disk, sun_dir), broad, roughness * roughness);
}

fn ndc_uv(p: vec2f) -> vec2f { return p * vec2f(0.5, -0.5) + 0.5; }

fn world_at(uv: vec2f, z: f32) -> vec3f {
    let p = PbrFrame[0].uniforms.inv_view_proj * vec4f((uv - 0.5) * vec2f(2.0, -2.0), z, 1.0);
    return p.xyz / p.w;
}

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
    if clip.w <= 0.0 { return RaySample(vec2f(0.0), 0.0, false); }
    let ndc = clip.xyz / clip.w;
    let uv = ndc_uv(ndc.xy);
    if any(uv <= vec2f(0.0)) || any(uv >= vec2f(1.0)) || ndc.z <= 0.0 || ndc.z >= 1.0 {
        return RaySample(uv, 0.0, false);
    }
    let pixel = to_pixel(uv, size);
    let z = textureLoad(SceneDepth, pixel, 0);
    if z >= 1.0 { return RaySample(uv, -1000.0, true); }
    let surface = world_at((vec2f(pixel) + 0.5) / vec2f(size), z);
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

struct Material {
    albedo: vec3f,
    f0: vec3f,
    metal: f32,
    n: vec3f,
    roughness: f32,
    coat: f32,
    coat_roughness: f32,
    emission: vec3f,
}

fn material_at(p: vec2i) -> Material {
    let a = textureLoad(GBufferAlbedo, p, 0);
    let n = textureLoad(GBufferNormal, p, 0);
    let c = textureLoad(GBufferCoat, p, 0);
    return Material(a.rgb, mix(vec3f(0.04), a.rgb, a.a), a.a, normalize(n.xyz), n.w,
        c.a, textureLoad(MotionVec, p, 0).w, c.rgb);
}

fn sun_visibility(world: vec3f, n: vec3f, sun_dir: vec3f) -> f32 {
    let light = PbrFrame[0].light_view_proj * vec4f(world + n * 0.025, 1.0);
    if light.w <= 0.0 { return 1.0; }
    let ndc = light.xyz / light.w;
    let uv = ndc_uv(ndc.xy);
    if any(uv <= vec2f(0.0)) || any(uv >= vec2f(1.0)) || ndc.z <= 0.0 || ndc.z >= 1.0 {
        return 1.0;
    }
    let size = textureDimensions(PbrShadowMap);
    let p = to_pixel(uv, size);
    let bias = mix(0.00045, 0.00008, max(dot(n, sun_dir), 0.0));
    var light_sum = 0.0;
    for (var y = -1; y <= 1; y++) {
        for (var x = -1; x <= 1; x++) {
            let tap = clamp(p + vec2i(x, y), vec2i(0), vec2i(size) - 1);
            light_sum += select(0.0, 1.0, ndc.z - bias <= textureLoad(PbrShadowMap, tap, 0));
        }
    }
    return light_sum / 9.0;
}

fn direct_and_diffuse(m: Material, world: vec3f, v: vec3f, sun_dir: vec3f) -> vec3f {
    let f = PbrFrame[0].uniforms;
    let nv = max(dot(m.n, v), 1e-4);
    let nl = max(dot(m.n, sun_dir), 0.0);
    let fc_view = m.coat * schlick(nv, vec3f(0.04)).x;
    let diffuse = m.albedo * (1.0 - m.metal) * (1.0 - m.f0);
    let ambient = diffuse * mix(f.sky_horizon_pad.rgb, f.sky_zenith_exposure.rgb, 0.5 + 0.5 * m.n.y);
    var color = m.emission + ambient * ((1.0 - fc_view) / PI);
    if nl > 0.0 && f.sun_dir_intensity.w > 0.0 {
        let h = unit_or(sun_dir + v, m.n);
        let nh = clamp(dot(m.n, h), 0.0, 1.0);
        let vh = max(dot(v, h), 0.0);
        let fresnel = schlick(vh, m.f0);
        let fc = m.coat * schlick(vh, vec3f(0.04)).x;
        let base = (1.0 - fresnel) * (1.0 - m.metal) * m.albedo / PI +
            fresnel * ggx(nv, nl, nh, max(m.roughness, 0.058));
        let layered = base * (1.0 - fc) + fc * ggx(nv, nl, nh, max(m.coat_roughness, 0.058));
        color += layered * f.sun_color_wetness.rgb * (f.sun_dir_intensity.w * nl *
            sun_visibility(world, m.n, sun_dir));
    }
    return color;
}

// A host ray-query implementation can return the same linear radiance here.
fn trace_reflection(world_pos: vec3f, refl_dir: vec3f, roughness: f32) -> vec3f {
    let f = PbrFrame[0].uniforms;
    let sun_dir = unit_or(f.sun_dir_intensity.xyz, vec3f(0.0, 1.0, 0.0));
    let sky = sky_reflection(refl_dir, sun_dir, roughness);
    let hit = march_reflection(world_pos, refl_dir, roughness);
    if hit.z <= 0.0 { return sky; }
    let size = textureDimensions(SceneDepth);
    let p = to_pixel(hit.xy, size);
    let hit_world = world_at((vec2f(p) + 0.5) / vec2f(size), textureLoad(SceneDepth, p, 0));
    // Evaluate reflected hit color from its G-buffer. This avoids feeding the current resolve back into SSR.
    let m = material_at(p);
    let facing = smoothstep(0.02, 0.25, dot(m.n, -refl_dir));
    return mix(sky, direct_and_diffuse(m, hit_world, -refl_dir, sun_dir), hit.z * facing);
}

@vertex fn vs_screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    let vertices = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
    return vec4f(vertices[i], 0.0, 1.0);
}

struct LitColor {
    @location(0) opaque: vec4f,
    @location(1) composite: vec4f,
}

@fragment fn fs_resolve(@builtin(position) p: vec4f) -> LitColor {
    let pixel = vec2i(p.xy);
    let uv = p.xy / vec2f(textureDimensions(SceneDepth));
    let z = textureLoad(SceneDepth, pixel, 0);
    let f = PbrFrame[0].uniforms;
    let sun_dir = unit_or(f.sun_dir_intensity.xyz, vec3f(0.0, 1.0, 0.0));
    var radiance = vec3f(0.0);
    if z >= 1.0 {
        if f.sky_zenith_exposure.a > 0.0 {
            // A point before infinity works with finite and infinite far projections.
            radiance = eval_sky(normalize(world_at(uv, 0.9999) - f.eye_time.xyz), sun_dir);
        }
    } else {
        let world = world_at(uv, z);
        let m = material_at(pixel);
        let v = normalize(f.eye_time.xyz - world);
        let nv = max(dot(m.n, v), 0.0);
        let dir = reflect(-v, m.n);
        let roughness = mix(m.roughness, min(m.roughness, m.coat_roughness), smoothstep(0.0, 0.4, m.coat));
        let reflected = trace_reflection(world + m.n * 0.045, dir, roughness);
        let grazing = 0.18 * (1.0 - nv) * (1.0 - m.roughness);
        let base_f = schlick(nv, m.f0) * (1.0 + grazing) * (1.0 - 0.45 * m.roughness);
        let coat_f = m.coat * schlick(nv, vec3f(0.04)).x;
        let base_reflect = mix(reflected, sky_reflection(dir, sun_dir, m.roughness),
            clamp((m.roughness - roughness) * 1.5, 0.0, 1.0));
        radiance = direct_and_diffuse(m, world, v, sun_dir) +
            (1.0 - coat_f) * base_f * base_reflect + coat_f * reflected;
    }
    let color = vec4f(clamp(radiance, vec3f(0.0), vec3f(65000.0)), 0.0);
    return LitColor(color, color);
}
