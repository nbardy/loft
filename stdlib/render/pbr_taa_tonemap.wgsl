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

@group(1) @binding(1) var<storage, read_write> PbrHistory: array<vec2u>;
@group(3) @binding(0) var HdrColor: texture_2d<f32>;
@group(3) @binding(1) var MotionVec: texture_2d<f32>;
@group(3) @binding(2) var SceneDepth: texture_depth_2d;
@group(3) @binding(3) var HistoryColor: texture_2d<f32>;

@vertex fn vs_screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    let vertices = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
    return vec4f(vertices[i], 0.0, 1.0);
}

fn dimensions_tag(size: vec2u) -> u32 { return size.x | (size.y << 16u); }

fn history_fits(size: vec2u) -> bool {
    return all(size < vec2u(65536u)) && size.x <= (arrayLength(&PbrHistory) - 1u) / size.y;
}

fn f32_to_f16(x: f32) -> u32 {
    let b = bitcast<u32>(clamp(x, 0.0, 65504.0));
    let exp = (b >> 23u) & 0xffu;
    let mant = b & 0x7fffffu;
    if exp <= 112u { return 0u; }
    return ((exp - 112u) << 10u) | (mant >> 13u);
}

fn f16_to_f32(h: u32) -> f32 {
    let exp = (h >> 10u) & 0x1fu;
    let mant = h & 0x3ffu;
    if exp == 0u { return 0.0; }
    return bitcast<f32>(((exp + 112u) << 23u) | (mant << 13u));
}

fn pack_f16x2(v: vec2f) -> u32 { return f32_to_f16(v.x) | (f32_to_f16(v.y) << 16u); }
fn unpack_f16x2(p: u32) -> vec2f { return vec2f(f16_to_f32(p & 0xffffu), f16_to_f32(p >> 16u)); }

fn previous_color(uv: vec2f, expected_depth: f32, size: vec2u) -> vec4f {
    let p = uv * vec2f(size) - 0.5;
    let base = vec2i(floor(p));
    let fraction = fract(p);
    var color = vec4f(0.0);
    for (var y = 0; y < 2; y++) {
        for (var x = 0; x < 2; x++) {
            let q = vec2u(clamp(base + vec2i(x, y), vec2i(0), vec2i(size) - 1));
            let packed = PbrHistory[1u + q.y * size.x + q.x];
            let blue_depth = unpack_f16x2(packed.y);
            let delta = abs(blue_depth.y - expected_depth);
            let depth_match = (1.0 - smoothstep(0.013, 0.045, delta)) * select(0.0, 1.0, blue_depth.y > 0.0);
            let w = depth_match * select(1.0 - fraction.x, fraction.x, x == 1) *
                select(1.0 - fraction.y, fraction.y, y == 1);
            color += vec4f(unpack_f16x2(packed.x), blue_depth.x, 1.0) * w;
        }
    }
    return color;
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

@fragment fn fs_temporal(@builtin(position) p: vec4f) -> @location(0) vec4f {
    let size = textureDimensions(HdrColor);
    let pixel = vec2i(p.xy);
    let uv = p.xy / vec2f(size);
    let now = textureLoad(HdrColor, pixel, 0);
    let z = textureLoad(SceneDepth, pixel, 0);
    if z >= 1.0 { return vec4f(now.rgb, 0.0); }

    let f = PbrFrame[0].uniforms;
    let h = f.inv_view_proj * vec4f((uv - 0.5) * vec2f(2.0, -2.0), z, 1.0);
    let log_depth = log2(1.0 + 1.0 / max(h.w, 1e-8));
    let current = vec4f(now.rgb, log_depth);
    let epoch = PbrFrame[0].limits.z;
    if epoch == 0u || !history_fits(size) ||
        any(PbrHistory[0] != vec2u(dimensions_tag(size), epoch)) {
        return current;
    }

    let motion = textureLoad(MotionVec, pixel, 0);
    let prev_uv = uv + motion.xy + jitter_delta_pixels() / vec2f(size);
    if motion.z <= 0.0 || any(prev_uv < vec2f(0.0)) || any(prev_uv >= vec2f(1.0)) {
        return current;
    }
    let history = previous_color(prev_uv, motion.z, size);
    if history.a <= 1e-4 { return current; }

    var low = now.rgb;
    var high = now.rgb;
    for (var y = -1; y <= 1; y++) {
        for (var x = -1; x <= 1; x++) {
            let q = clamp(pixel + vec2i(x, y), vec2i(0), vec2i(size) - 1);
            let sample_color = textureLoad(HdrColor, q, 0).rgb;
            low = min(low, sample_color);
            high = max(high, sample_color);
        }
    }
    let clamped = clamp(history.rgb / history.a, low, high);
    let speed = length(motion.xy * vec2f(size));
    let weight = 0.92 * history.a * exp(-0.055 * speed) * (1.0 - 0.88 * clamp(now.a, 0.0, 1.0));
    return vec4f(mix(now.rgb, clamped, weight), log_depth);
}

// After the temporal draw, commit this frame's linear history with a size/epoch tag.
@compute @workgroup_size(8, 8) fn save_history(@builtin(global_invocation_id) id: vec3u) {
    let size = textureDimensions(HistoryColor);
    let epoch = PbrFrame[0].limits.z;
    if any(id.xy >= size) || epoch == 0u || !history_fits(size) { return; }
    if all(id.xy == vec2u(0u)) {
        PbrHistory[0] = vec2u(dimensions_tag(size), epoch);
    }
    let color = textureLoad(HistoryColor, vec2i(id.xy), 0);
    PbrHistory[1u + id.y * size.x + id.x] = vec2u(pack_f16x2(color.rg), pack_f16x2(color.ba));
}

fn aces_fit(x: vec3f) -> vec3f {
    return clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), vec3f(0.0), vec3f(1.0));
}

fn srgb(x: vec3f) -> vec3f {
    return select(12.92 * x, 1.055 * pow(x, vec3f(1.0 / 2.4)) - 0.055, x > vec3f(0.0031308));
}

@fragment fn fs_tonemap(@builtin(position) p: vec4f) -> @location(0) vec4f {
    let uv = p.xy / vec2f(textureDimensions(HistoryColor));
    let radius = length((uv - 0.5) * 2.0);
    let vignette = 1.0 - 0.15 * smoothstep(0.45, 1.41, radius);
    let exposure = max(PbrFrame[0].uniforms.sky_zenith_exposure.a, 0.0);
    let linear = aces_fit(max(textureLoad(HistoryColor, vec2i(p.xy), 0).rgb, vec3f(0.0)) * exposure * vignette);
    // Set bit 0 for an sRGB attachment, which performs the transfer itself.
    let encode = (PbrFrame[0].limits.w & 1u) == 0u;
    return vec4f(select(linear, srgb(linear), encode), 1.0);
}
