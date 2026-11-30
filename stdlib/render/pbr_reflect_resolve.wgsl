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

// Karis / Lazarov (UE4 Mobile) analytical split-sum GGX EnvBRDF fit:
// Replaces a 2D BRDF LUT texture fetch with 6 FMAs; preserves grazing energy conservation
// without the ad-hoc `1 - 0.45*roughness` darkening that made car paint look like brushed foil.
fn env_brdf_approx(f0: vec3f, roughness: f32, nv: f32) -> vec3f {
    let c0 = vec4f(-1.0, -0.0275, -0.572, 0.022);
    let c1 = vec4f(1.0, 0.0425, 1.04, -0.04);
    let r = roughness * c0 + c1;
    let a004 = min(r.x * r.x, exp2(-9.28 * nv)) * r.x + r.y;
    let ab = vec2f(-1.04, 1.04) * a004 + r.zw;
    return f0 * ab.x + vec3f(ab.y);
}

// Lagarde & de Rousiers (Frostbite 2014) roughness-dependent Specular Occlusion:
// Tight cones (low roughness) keep reflections at grazing nv while crevices (low ao) suppress
// fake bright sky leakage inside wheel wells, brake calipers, and under side skirts.
fn specular_occlusion(nv: f32, ao: f32, roughness: f32) -> f32 {
    return clamp(pow(max(nv + ao, 0.001), exp2(-16.0 * roughness - 1.0)) - 1.0 + ao, 0.0, 1.0);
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
    // Broaden the cosine-power aureole at constant integrated energy.
    let glow_power = 12.0 / (1.0 + 3.0 * roughness * roughness);
    let glow = pow(max(mu, 0.0), glow_power) * ((glow_power + 1.0) / 13.0) * vec3f(0.28, 0.15, 0.065);
    var color = sky + daylight * (glow + disk_strength * disc * sun_transmit * 12.0);
    color = mix(color, color + 0.22 * f.sky_horizon_pad.rgb, wisps * (1.0 - 0.6 * roughness));

    return color;
}

// Prefiltered procedural hemisphere environment radiance:
// - `blur = 0.018 + 0.24*r^2` avoids the 1-deg black-to-sky step that produced plastic chrome
//   horizon stripes across car doors; width scales with GGX lobe variance r^2.
// - Ground bounce transitions from sunlit horizon tarmac (~0.14 + 0.12*sky_horizon) to dark
//   asphalt nadir (~0.045) via nadir^0.65, darkened when wet.
// - Azimuthal 3-harmonic treeline silhouette gives glossy doors natural scenery breakup.
fn environment_radiance(dir: vec3f, sun_dir: vec3f, roughness: f32) -> vec3f {
    let f = PbrFrame[0].uniforms;
    let r2 = roughness * roughness;
    let blur = 0.018 + 0.24 * r2;
    let sky_weight = smoothstep(-0.04 - blur, -0.02 + blur, dir.y);
    let nadir = clamp(-dir.y, 0.0, 1.0);
    let ground_base = mix(vec3f(0.14, 0.145, 0.155) + f.sky_horizon_pad.xyz * 0.12,
        vec3f(0.042, 0.046, 0.052), pow(nadir, 0.65));
    let wetness = clamp(f.sun_color_wetness.w, 0.0, 1.0);
    let ground = ground_base * mix(1.0, 0.65, wetness);
    if sky_weight == 0.0 { return ground; }
    // Direct GGX owns the reflected solar disk. The atmosphere supplies its aureole.
    var sky = sky_radiance(dir, sun_dir, roughness, 0.0);
    if dir.y > -0.01 - blur * 0.5 && dir.y < 0.095 + blur * 1.4 {
        let az = atan2(dir.z, dir.x);
        let tree_h = 0.045 + 0.025 * sin(az * 5.0 + 0.7) + 0.015 * cos(az * 13.0 - 1.2) + 0.010 * sin(az * 23.0);
        let tree_mask = smoothstep(-0.01 - blur * 0.5, 0.01 + blur * 0.5, dir.y) *
            (1.0 - smoothstep(tree_h - blur, tree_h + blur * 1.4, dir.y));
        let tree_col = mix(vec3f(0.075, 0.095, 0.055), f.sky_horizon_pad.xyz * 0.42, clamp(roughness * 0.75 + 0.15, 0.0, 1.0));
        sky = mix(sky, tree_col, tree_mask * (1.0 - 0.65 * r2));
    }
    return mix(ground, sky, sky_weight);
}

fn eval_sky(dir: vec3f, sun_dir: vec3f) -> vec3f {
    return sky_radiance(dir, sun_dir, 0.0, 1.0);
}

fn ndc_uv(p: vec2f) -> vec2f { return p * vec2f(0.5, -0.5) + 0.5; }

// Reconstruct camera-relative ray/world position when `view_proj` is a standard perspective
// matrix whose camera sits at `eye_time.xyz`, avoiding `f32` cancellation of `eye / near`
// inside `inv_view_proj` at large world coordinates (e.g. VIR ~1 km from origin).
//
// ANTI-REGRESSION (LOFT-BUG-2026-11-30-001, see BUGS.md): do NOT go back to
// `inv_view_proj * vec4(ndc, z, 1)` followed by `xyz / w` for lit pixels. With the eye ~1 km
// from the origin and near = 0.08 m, `inv_view_proj` carries terms of about +/-11562
// (≈ eye / near). These cancel almost completely, so a stationary surface's rebuilt world
// position jitters 15–90 mm per frame for millimetre camera moves. The split-cascade CSM depth
// bias is ~4e-6 NDC, about 10 mm. Whole car panels and guardrails therefore flipped in and out
// of self-shadow every frame (the v8.3 hero-video flicker). Sky rays at z = 0.9999 jitter by
// 0.3–1.3 px for the same reason. Here `eye + ray / hw` uses only small, well-conditioned
// terms; the generic fallback keeps hosts with non-standard projections working.
fn view_ray_dir(uv: vec2f) -> vec3f {
    let f = PbrFrame[0].uniforms;
    let ndc = (uv - 0.5) * vec2f(2.0, -2.0);
    let vp = f.view_proj;
    let ivp = f.inv_view_proj;
    let fwd = vec3f(vp[0].w, vp[1].w, vp[2].w);
    if abs(ivp[0].w) + abs(ivp[1].w) < 1e-6 && abs(dot(fwd, fwd) - 1.0) < 1e-3 &&
        abs(dot(fwd, f.eye_time.xyz) + vp[3].w) < 1e-2 {
        let jx = dot(fwd, vec3f(vp[0].x, vp[1].x, vp[2].x));
        let jy = dot(fwd, vec3f(vp[0].y, vp[1].y, vp[2].y));
        let ray = ivp[0].xyz * (ndc.x - jx) + ivp[1].xyz * (ndc.y - jy) + fwd;
        return unit_or(ray, vec3f(0.0, 1.0, 0.0));
    }
    let p = ivp * vec4f(ndc, 0.9999, 1.0);
    return unit_or(p.xyz / p.w - f.eye_time.xyz, vec3f(0.0, 1.0, 0.0));
}

fn world_at(uv: vec2f, z: f32) -> vec3f {
    let f = PbrFrame[0].uniforms;
    let ndc = (uv - 0.5) * vec2f(2.0, -2.0);
    let vp = f.view_proj;
    let ivp = f.inv_view_proj;
    let fwd = vec3f(vp[0].w, vp[1].w, vp[2].w);
    if abs(ivp[0].w) + abs(ivp[1].w) < 1e-6 && abs(dot(fwd, fwd) - 1.0) < 1e-3 &&
        abs(dot(fwd, f.eye_time.xyz) + vp[3].w) < 1e-2 {
        let jx = dot(fwd, vec3f(vp[0].x, vp[1].x, vp[2].x));
        let jy = dot(fwd, vec3f(vp[0].y, vp[1].y, vp[2].y));
        let ray = ivp[0].xyz * (ndc.x - jx) + ivp[1].xyz * (ndc.y - jy) + fwd;
        let hw = z * ivp[2].w + ivp[3].w;
        return f.eye_time.xyz + ray / hw;
    }
    let p = ivp * vec4f(ndc, z, 1.0);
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
fn march_reflection(origin: vec3f, dir: vec3f) -> vec3f {
    let size = textureDimensions(SceneDepth);
    let start_sample = reflection_sample(origin, size);
    let start_pixel = to_pixel(start_sample.uv, size);
    var previous_t = 0.0;
    var previous_gap = -1e-4;
    for (var i = 1; i <= 20; i++) {
        let t = 0.16 + 0.11 * f32(i * i);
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
            let thickness = 0.16 + 0.016 * high;
            if hit.gap <= thickness && any(to_pixel(hit.uv, size) != start_pixel) {
                let edge = min(hit.uv, 1.0 - hit.uv);
                let fade = smoothstep(0.0, 0.10, min(edge.x, edge.y));
                return vec3f(hit.uv, fade * (1.0 - smoothstep(38.0, 52.0, high)));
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
    return Material(a.rgb, mix(vec3f(0.04), a.rgb, a.a), a.a, unit_or(n.xyz, vec3f(0.0, 1.0, 0.0)), n.w,
        c.a, textureLoad(MotionVec, p, 0).w, c.rgb);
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

fn shadow_pcf(ndc: vec3f, origin: vec2i, tile_size: vec2i, gradient: vec2f, bias: f32, pixel: vec2f) -> f32 {
    let uv = ndc_uv(ndc.xy);
    if any(uv <= vec2f(0.0)) || any(uv >= vec2f(1.0)) || ndc.z <= 0.0 || ndc.z >= 1.0 {
        return 1.0;
    }

    // Stable interleaved gradient noise rotates an equal-area 9-tap Vogel disk per screen pixel (TAA-resolved).
    let rotation = 2.0 * PI * fract(52.9829189 * fract(dot(pixel, vec2f(0.06711056, 0.00583715))));
    var light_sum = 0.0;
    for (var i = 0u; i < 9u; i++) {
        let radius = 1.65 * sqrt((f32(i) + 0.5) / 9.0);
        let angle = rotation + f32(i) * 2.39996323;
        let offset = radius * vec2f(cos(angle), sin(angle));
        let tap = clamp(vec2i(floor(uv * vec2f(tile_size) + offset)), vec2i(0), tile_size - 1) + origin;
        let delta = vec2f(tap - origin) + 0.5 - uv * vec2f(tile_size);
        light_sum += select(0.0, 1.0, ndc.z + dot(gradient, delta) - bias <= textureLoad(PbrShadowMap, tap, 0));
    }
    return light_sum / 9.0;
}

fn sun_visibility(world: vec3f, n: vec3f, sun_dir: vec3f, pixel: vec2f) -> f32 {
    let split = (PbrFrame[0].limits.w & 0x100u) != 0u;
    let receiver = select(world + n * 0.032, world, split);
    let light = PbrFrame[0].light_view_proj * vec4f(receiver, 1.0);
    if light.w <= 0.0 { return 1.0; }
    let far_ndc = light.xyz / light.w;
    let size = vec2i(textureDimensions(PbrShadowMap));
    var tile = size;
    var origin = vec2i(0);
    var near_value = 1.0;
    var far_weight = 1.0;
    var gradient = vec2f(0);
    var bias = mix(0.00055, 0.00014, max(dot(n, sun_dir), 0.0));
    if split {
        tile.x /= 2;
        origin.x = tile.x;
        // Evaluate the receiver plane at each PCF texel center. The Y flip
        // converts light-up to texture-down. Keep the legacy full-map bias above.
        let rows = transpose(PbrFrame[0].light_view_proj);
        let depth_axis = normalize(rows[2].xyz);
        let nz = dot(n, depth_axis);
        let tangent_slope = vec2f(dot(n, normalize(rows[0].xyz)), -dot(n, normalize(rows[1].xyz)));
        let slope = -length(rows[2].xyz) * tangent_slope * sign(nz) / max(abs(nz), 0.10);
        let per_ndc = 2.0 * slope / vec2f(tile);
        gradient = per_ndc / vec2f(length(rows[0].xyz), length(rows[1].xyz));
        bias = 0.000004;
        let xy = near_shadow_xy(receiver);
        far_weight = smoothstep(0.85, 1.0, max(abs(xy.x), abs(xy.y)));
        if far_weight < 1.0 {
            near_value = shadow_pcf(vec3f(xy, far_ndc.z), vec2i(0), tile, 18.0 * per_ndc, bias, pixel);
            if far_weight == 0.0 { return near_value; }
        }
    }
    let edge = smoothstep(0.88, 0.99, max(abs(far_ndc.x), abs(far_ndc.y)));
    let far_value = mix(shadow_pcf(far_ndc, origin, tile, gradient, bias, pixel), 1.0, edge);
    return mix(near_value, far_value, far_weight);
}

// Local 8-tap IGN-rotated Vogel SSAO in world space (0.65 m radius, max darkening 0.58 -> AO in
// [0.42, 1.0]). `radius_px` MUST stay clamped to [3, 48] px: unclamped world projection explodes
// to ~2,000 px on near cockpit dashboards and thrashes Apple Silicon TBDR L1 texture cache.
fn ambient_visibility(world: vec3f, n: vec3f, pixel: vec2i, inv_clip_w: f32) -> f32 {
    let size = textureDimensions(SceneDepth);
    let rot = fract(52.9829189 * fract(dot(vec2f(pixel), vec2f(0.06711056, 0.00583715)))) * 6.2831853;
    let projection_y = transpose(PbrFrame[0].uniforms.view_proj)[1].xyz;
    let radius_px = clamp(0.65 * 0.5 * f32(size.y) * length(projection_y) * abs(inv_clip_w), 3.0, 48.0);
    let axis = vec2f(cos(rot), sin(rot)) * radius_px;
    let disk = mat2x2f(axis, vec2f(-axis.y, axis.x));
    // Equal-area Vogel spiral, sqrt((i + 0.5) / 8) at golden-angle increments.
    let taps = array(vec2f(0.2500000, 0.0000000), vec2f(-0.3192901, 0.2924959),
        vec2f(0.0488725, -0.5568765), vec2f(0.4024445, 0.5249176),
        vec2f(-0.7385351, -0.1306365), vec2f(0.6996049, -0.4450314),
        vec2f(-0.2340042, 0.8704838), vec2f(-0.4462713, -0.8592682));
    var occ = 0.0;
    for (var i = 0u; i < 8u; i++) {
        let off = vec2i(round(disk * taps[i]));
        let q = clamp(pixel + off, vec2i(0), vec2i(size) - 1);
        let z = textureLoad(SceneDepth, q, 0);
        if z < 1.0 {
            let delta = world_at((vec2f(q) + 0.5) / vec2f(size), z) - world;
            occ += smoothstep(0.025, 0.15, dot(n, delta)) *
                (1.0 - smoothstep(0.15 * 0.15, 0.65 * 0.65, dot(delta, delta)));
        }
    }
    occ *= 0.125;
    return clamp(1.0 - occ * 0.58, 0.42, 1.0);
}

fn direct_and_diffuse(m: Material, world: vec3f, v: vec3f, sun_dir: vec3f, pixel: vec2f, ao: f32) -> vec3f {
    let f = PbrFrame[0].uniforms;
    let nv = max(dot(m.n, v), 1e-4);
    let nl = max(dot(m.n, sun_dir), 0.0);
    let fc_view = m.coat * schlick(nv, vec3f(0.04)).x;
    let diffuse = m.albedo * (1.0 - m.metal) * (1.0 - m.f0);
    let ambient = diffuse * mix(f.sky_horizon_pad.rgb, f.sky_zenith_exposure.rgb, 0.5 + 0.5 * m.n.y);
    var color = m.emission + ambient * (ao * (1.0 - fc_view) / PI);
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
            sun_visibility(world, m.n, sun_dir, pixel));
    }
    return color;
}

// Both lobes share the mirror ray and hit shading. Alpha is geometric confidence.
fn screen_reflection(world_pos: vec3f, refl_dir: vec3f, sun_dir: vec3f, roughness: f32) -> vec4f {
    if roughness >= 0.48 { return vec4f(0.0); }
    let hit = march_reflection(world_pos, refl_dir);
    if hit.z <= 0.0 { return vec4f(0.0); }
    let size = textureDimensions(SceneDepth);
    let p = to_pixel(hit.xy, size);
    let hit_world = world_at((vec2f(p) + 0.5) / vec2f(size), textureLoad(SceneDepth, p, 0));
    // Evaluate reflected hit color from its G-buffer. This avoids feeding the current resolve back into SSR.
    let m = material_at(p);
    let facing = smoothstep(0.02, 0.25, dot(m.n, -refl_dir));
    return vec4f(direct_and_diffuse(m, hit_world, -refl_dir, sun_dir, vec2f(p) + 0.5, 1.0), hit.z * facing);
}

// The half-resolution RT producer samples one GGX lobe. Match its sampling roughness
// when distributing the denoised radiance between the two resolve lobes.
fn rt_sample_roughness(m: Material) -> f32 {
    return mix(m.roughness, min(m.roughness, m.coat_roughness), smoothstep(0.0, 0.4, m.coat));
}

fn reflection_lobe(dir: vec3f, sun_dir: vec3f, roughness: f32, hit: vec4f, weight: f32) -> vec3f {
    let confidence = hit.a * weight;
    if confidence >= 1.0 { return hit.rgb; }
    return mix(environment_radiance(dir, sun_dir, roughness), hit.rgb, confidence);
}

@vertex fn vs_screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    let vertices = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
    return vec4f(vertices[i], 0.0, 1.0);
}

struct LitColor {
    @location(0) opaque: vec4f,
    @location(1) composite: vec4f,
}

fn resolve(p: vec4f, rt: vec4f) -> LitColor {
    let pixel = vec2i(p.xy);
    let uv = p.xy / vec2f(textureDimensions(SceneDepth));
    let z = textureLoad(SceneDepth, pixel, 0);
    let f = PbrFrame[0].uniforms;
    let sun_dir = unit_or(f.sun_dir_intensity.xyz, vec3f(0.0, 1.0, 0.0));
    var radiance = vec3f(0.0);
    if z >= 1.0 {
        if f.sky_zenith_exposure.a > 0.0 {
            // Camera-relative ray works with finite and infinite far projections without eye/near cancellation.
            radiance = eval_sky(view_ray_dir(uv), sun_dir);
        }
    } else {
        let h = f.inv_view_proj * vec4f((uv - 0.5) * vec2f(2.0, -2.0), z, 1.0);
        let world = world_at(uv, z);
        let m = material_at(pixel);
        let v = unit_or(f.eye_time.xyz - world, m.n);
        let nv = clamp(dot(m.n, v), 0.0, 1.0);
        let dir = reflect(-v, m.n);
        let lobes = vec2f(m.roughness, m.coat_roughness);
        let coated = m.coat > 0.001;
        var hit = rt;
        var weights = vec2f(1.0);
        if rt.a < 0.0 {
            hit = screen_reflection(world + m.n * 0.045, dir, sun_dir,
                select(m.roughness, min(m.roughness, m.coat_roughness), coated));
            weights = 1.0 - smoothstep(vec2f(0.24), vec2f(0.48), lobes);
        } else if rt.a > 0.0 {
            weights = max(vec2f(0.0), 1.0 - 1.5 * abs(lobes - rt_sample_roughness(m)));
        }
        let ao = ambient_visibility(world, m.n, pixel, h.w);
        let base = reflection_lobe(dir, sun_dir, m.roughness, hit, weights.x);
        let base_f = clamp(env_brdf_approx(m.f0, m.roughness, nv), vec3f(0.0), vec3f(1.0));
        let spec_ao_base = specular_occlusion(nv, ao, m.roughness);
        let coat_f = m.coat * schlick(nv, vec3f(0.04)).x;
        // direct_and_diffuse already applies coat transmission to its ambient diffuse term.
        radiance = direct_and_diffuse(m, world, v, sun_dir, p.xy, ao) + base * base_f * (spec_ao_base * (1.0 - coat_f));
        if coated {
            let coat = reflection_lobe(dir, sun_dir, m.coat_roughness, hit, weights.y);
            let spec_ao_coat = specular_occlusion(nv, ao, m.coat_roughness);
            radiance += coat * (coat_f * spec_ao_coat);
        }
        let dist = length(world - f.eye_time.xyz);
        if f.sky_zenith_exposure.a > 0.0 && dist > 18.0 {
            let haze = clamp((1.0 - exp(-(dist - 18.0) * 0.00055)) * 0.65, 0.0, 0.65);
            let fog_col = eval_sky(normalize(vec3f(-v.x, max(-v.y, 0.02), -v.z)), sun_dir);
            radiance = mix(radiance, fog_col, haze);
        }
    }
    let color = vec4f(clamp(radiance, vec3f(0.0), vec3f(65000.0)), 0.0);
    return LitColor(color, color);
}

@fragment fn fs_resolve(@builtin(position) p: vec4f) -> LitColor {
    return resolve(p, vec4f(0, 0, 0, -1));
}

// Opt-in entry for a host that has run denoise_reflect_half. Only this entry
// uses the additional binding. Glass samples its result through OpaqueColor.
@group(3) @binding(6) var RtReflectColor: texture_2d<f32>;

@fragment fn fs_resolve_rt(@builtin(position) p: vec4f) -> LitColor {
    let pixel = vec2i(p.xy);
    let z = textureLoad(SceneDepth, pixel, 0);
    var rt = vec4f(0);
    if z < 1.0 {
        let nr = textureLoad(GBufferNormal, pixel, 0);
        if nr.w < 0.45 || textureLoad(GBufferCoat, pixel, 0).a > 0.1 {
            let full = vec2i(textureDimensions(SceneDepth));
            let size = vec2i(textureDimensions(RtReflectColor));
            let uv = p.xy / vec2f(full);
            let h = PbrFrame[0].uniforms.inv_view_proj * vec4f((uv - 0.5) * vec2f(2, -2), z, 1);
            let depth = log2(1.0 + 1.0 / h.w);
            // Half texel q traces full pixel min(2*q+1, full-1). At an odd
            // edge the last two representatives are only one full pixel apart.
            let base = clamp(vec2i(floor((p.xy - 1.5) * 0.5)), vec2i(0), size - 1);
            let first = min(2 * base + 1, full - 1);
            let next = min(first + 2, full - 1);
            let t = clamp(vec2f(pixel - first) / vec2f(max(next - first, vec2i(1))), vec2f(0), vec2f(1));
            for (var y = 0; y <= 1; y++) {
                for (var x = 0; x <= 1; x++) {
                    let q = min(base + vec2i(x, y), size - 1);
                    let tap = textureLoad(RtReflectColor, q, 0);
                    if tap.a <= 0.0 { continue; }
                    let g = textureLoad(GBufferNormal, min(2 * q + 1, full - 1), 0);
                    let weight = select(1.0 - t.x, t.x, x == 1) * select(1.0 - t.y, t.y, y == 1) *
                        pow(max(dot(unit_or(nr.xyz, vec3f(0.0)), unit_or(g.xyz, vec3f(0.0))), 0.0), 32.0) *
                        exp(-48.0 * abs(depth - tap.a) - 12.0 * abs(nr.w - g.w));
                    rt += vec4f(tap.rgb, 1) * weight;
                }
            }
            if rt.a > 1e-4 { rt = vec4f(rt.rgb / rt.a, 1); } else { rt = vec4f(0); }
        }
    }
    return resolve(p, rt);
}

@group(2) @binding(0) var<storage, read_write> PbrFarDepth: array<f32>;

// One 8x8 group per far tile block. On a warm frame all lanes exit before
// reading depth. The 1024x2048 tile takes 8 MiB at the atlas's native precision.
@compute @workgroup_size(8, 8) fn save_far(@builtin(global_invocation_id) id: vec3u) {
    if (PbrFrame[0].limits.w & 0x300u) != 0x100u { return; }
    let size = textureDimensions(PbrShadowMap);
    let tile = vec2u(size.x / 2u, size.y);
    if any(id.xy >= tile) { return; }
    PbrFarDepth[id.y * tile.x + id.x] = textureLoad(PbrShadowMap, id.xy + vec2u(tile.x, 0u), 0);
}

@group(3) @binding(7) var RawReflection: texture_storage_2d<rgba16float, write>;

// Portable trace entry for hosts that specialize the lowered pass to the native
// ray-query module, or explicitly select screen-space tracing.
@compute @workgroup_size(8, 8) fn rt_reflect_trace(@builtin(global_invocation_id) id: vec3u) {
    if any(id.xy >= textureDimensions(RawReflection)) { return; }
    let size = textureDimensions(SceneDepth);
    let p = min(id.xy * 2u + 1u, size - 1u);
    let z = textureLoad(SceneDepth, p, 0);
    var sample_color = vec4f(0);
    if z < 1.0 {
        let m = material_at(vec2i(p));
        if m.roughness < 0.45 || m.coat > 0.1 {
            let uv = (vec2f(p) + 0.5) / vec2f(size);
            let f = PbrFrame[0].uniforms;
            let h = f.inv_view_proj * vec4f((uv - 0.5) * vec2f(2, -2), z, 1);
            let world = world_at(uv, z);
            let dir = reflect(unit_or(world - f.eye_time.xyz, -m.n), m.n);
            let roughness = rt_sample_roughness(m);
            let sun_dir = unit_or(f.sun_dir_intensity.xyz, vec3f(0.0, 1.0, 0.0));
            let hit = screen_reflection(world + m.n * 0.045, dir, sun_dir, roughness);
            sample_color = vec4f(reflection_lobe(dir, sun_dir, roughness, hit,
                1.0 - smoothstep(0.24, 0.48, roughness)), log2(1.0 + 1.0 / h.w));
        }
    }
    textureStore(RawReflection, id.xy, clamp(sample_color, vec4f(0), vec4f(65000)));
}

@group(2) @binding(1) var<storage, read_write> PbrRtHistory: array<vec2u>;

// These values have already been rounded by the rgba16float target. Recover
// its two positive binary16 lanes using integer bits, including subnormals.
fn half_pair(v: vec2f) -> u32 {
    let bits = bitcast<vec2u>(v);
    let words = select(vec2u(v * 16777216.0), (bits >> vec2u(13)) - vec2u(112u << 10u),
        v >= vec2f(0.00006103515625));
    return words.x | (words.y << 16u);
}

@compute @workgroup_size(8, 8) fn save_rt_history(@builtin(global_invocation_id) id: vec3u) {
    let size = textureDimensions(RtReflectColor);
    if any(id.xy >= size) || size.x > (arrayLength(&PbrRtHistory) - 1u) / size.y { return; }
    let epoch = PbrFrame[0].limits.z;
    if all(id.xy == vec2u(0)) {
        let full = textureDimensions(SceneDepth);
        PbrRtHistory[0] = vec2u(full.x | (full.y << 16u), epoch);
    }
    if epoch != 0u {
        let tap = textureLoad(RtReflectColor, id.xy, 0);
        PbrRtHistory[1u + id.y * size.x + id.x] = vec2u(half_pair(tap.rg), half_pair(tap.ba));
    }
}
