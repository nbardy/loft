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
    limits: vec4u, // End of opaque corners, end of glass corners, history epoch, flags.
}

@group(1) @binding(0) var<storage, read> PbrFrame: array<FrameRow>;

@group(2) @binding(0) var<storage, read_write> PbrHistory: array<vec2u>;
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
    if exp == 0u { return f32(mant) / 16777216.0; }
    return bitcast<f32>(((exp + 112u) << 23u) | (mant << 13u));
}

fn pack_f16x2(v: vec2f) -> u32 { return f32_to_f16(v.x) | (f32_to_f16(v.y) << 16u); }
fn unpack_f16x2(p: u32) -> vec2f { return vec2f(f16_to_f32(p & 0xffffu), f16_to_f32(p >> 16u)); }

fn previous_color(uv: vec2f, expected_depth: f32, size: vec2u, still: bool) -> vec4f {
    let p = uv * vec2f(size) - 0.5;
    let base = vec2i(floor(p));
    let fraction = fract(p);
    var color = vec4f(0.0);
    for (var y = 0; y < 2; y++) {
        for (var x = 0; x < 2; x++) {
            let q = vec2u(clamp(base + vec2i(x, y), vec2i(0), vec2i(size) - 1));
            let packed = PbrHistory[1u + q.y * size.x + q.x];
            let blue_depth = unpack_f16x2(packed.y & 0x7fffffffu);
            let delta = abs(blue_depth.y - expected_depth);
            // Coverage may alternate between a spoke and the dash. Both
            // must be still. A fast departure leaves positive depth and
            // must fail the usual depth test even on a static background.
            let visible = (1.0 - smoothstep(0.013, 0.045, delta)) * select(0.0, 1.0, blue_depth.y > 0.0);
            let depth_match = select(visible, 1.0, still && (packed.y & 0x80000000u) != 0u);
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

fn rgb_to_ycocg(c: vec3f) -> vec3f {
    let co = c.r - c.b;
    let t = c.b + co * 0.5;
    let cg = c.g - t;
    return vec3f(t + cg * 0.5, co, cg);
}

fn ycocg_to_rgb(c: vec3f) -> vec3f {
    let t = c.x - c.z * 0.5;
    let g = c.z + t;
    let b = t - c.y * 0.5;
    return max(vec3f(b + c.y, g, b), vec3f(0.0));
}

// Clip along the ray from the neighbourhood mean to history. Independent
// component clamps can invent colours, e.g. at a bright red lamp over asphalt.
// One common scale keeps all three components on the original colour line.
fn clip_history(mean: vec3f, extent: vec3f, previous: vec3f) -> vec3f {
    let delta = previous - mean;
    let distance_in_box = abs(delta) / max(extent, vec3f(1e-5));
    let peak = max(max(distance_in_box.x, distance_in_box.y), distance_in_box.z);
    return mean + delta / max(1.0, peak);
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
    // The motion buffer already removes camera jitter. Keep the accumulated
    // image on the output grid. Resampling the history every time the
    // sample moves blurs stationary detail and shakes it at the jitter rate.
    // Opt in with limits.w bit 17 only for jitter-free motion vectors.
    let fixed_grid = (PbrFrame[0].limits.w & 0x20000u) != 0u;
    let prev_uv = uv + motion.xy + select(jitter_delta_pixels() / vec2f(size), vec2f(0.0), fixed_grid);
    if motion.z <= 0.0 || any(prev_uv < vec2f(0.0)) || any(prev_uv >= vec2f(1.0)) {
        return current;
    }
    let speed_px = length(motion.xy * vec2f(size));
    // On-axis approach has almost no screen motion. Also bound the change
    // in log2(1 + w) to about 0.2% in (1 + w) per frame.
    let still = fixed_grid && speed_px < 0.08 && abs(log_depth - motion.z) < 0.003;
    let depth_tag = select(log_depth, -log_depth, still);
    let history = previous_color(prev_uv, motion.z, size, still);
    if history.a <= 1e-4 { return vec4f(now.rgb, depth_tag); }

    // Clip history against the current 3x3 neighborhood in luma and chroma.
    var m1 = rgb_to_ycocg(now.rgb);
    var m2 = m1 * m1;
    for (var y = -1; y <= 1; y++) {
        for (var x = -1; x <= 1; x++) {
            if x == 0 && y == 0 { continue; }
            let q = clamp(pixel + vec2i(x, y), vec2i(0), vec2i(size) - 1);
            let c = rgb_to_ycocg(textureLoad(HdrColor, q, 0).rgb);
            m1 += c;
            m2 += c * c;
        }
    }
    m1 /= 9.0;
    let sigma = sqrt(max(m2 / 9.0 - m1 * m1, vec3f(0.0)));
    let gamma = mix(1.25, 0.75, clamp(speed_px * 0.15, 0.0, 1.0));
    let previous = rgb_to_ycocg(history.rgb / history.a);
    // limits.w bit 11 opts into hue-preserving variance clipping. No new taps.
    var clipped = clamp(previous, m1 - gamma * sigma, m1 + gamma * sigma);
    if (PbrFrame[0].limits.w & 0x800u) != 0u {
        clipped = clip_history(m1, gamma * sigma, previous);
    }
    let hist = ycocg_to_rgb(clipped);
    // Thresholded glass damping keeps TAA active through low-alpha cockpit windshields
    // while suppressing ghosting on heavy exterior reflections.
    let glass_damp = smoothstep(0.28, 0.72, clamp(now.a, 0.0, 1.0));
    let weight = 0.92 * history.a * exp(-0.055 * speed_px) * (1.0 - 0.88 * glass_damp);
    return vec4f(mix(now.rgb, hist, weight), depth_tag);
}

// After the temporal draw, commit this frame's linear history with a size/epoch tag.
fn store_history(id: vec3u) {
    let size = textureDimensions(HistoryColor);
    let epoch = PbrFrame[0].limits.z;
    if any(id.xy >= size) || epoch == 0u || !history_fits(size) { return; }
    if all(id.xy == vec2u(0u)) {
        PbrHistory[0] = vec2u(dimensions_tag(size), epoch);
    }
    let color = textureLoad(HistoryColor, vec2i(id.xy), 0);
    // pack_f16x2 stores non-negative magnitudes. The otherwise unused sign
    // bit of the depth half records whether a sample was stationary.
    let depth = pack_f16x2(vec2f(color.b, abs(color.a))) | (bitcast<u32>(color.a) & 0x80000000u);
    PbrHistory[1u + id.y * size.x + id.x] = vec2u(pack_f16x2(color.rg), depth);
}

fn aces_fit(x: vec3f) -> vec3f {
    return clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), vec3f(0.0), vec3f(1.0));
}

fn srgb(x: vec3f) -> vec3f {
    return select(12.92 * x, 1.055 * pow(x, vec3f(1.0 / 2.4)) - 0.055, x > vec3f(0.0031308));
}

@fragment fn fs_tonemap(@builtin(position) p: vec4f) -> @location(0) vec4f {
    // HDR hosts own exposure, vignette and the display transform. Keep
    // radiance above the ACES white point for bloom and motion integration.
    if (PbrFrame[0].limits.w & 0x10000u) != 0u {
        return vec4f(max(textureLoad(HistoryColor, vec2i(p.xy), 0).rgb, vec3f(0.0)), 1.0);
    }
    let uv = p.xy / vec2f(textureDimensions(HistoryColor));
    let radius = length((uv - 0.5) * 2.0);
    let vignette = 1.0 - 0.15 * smoothstep(0.45, 1.41, radius);
    let exposure = max(PbrFrame[0].uniforms.sky_zenith_exposure.a, 0.0);
    let linear = aces_fit(max(textureLoad(HistoryColor, vec2i(p.xy), 0).rgb, vec3f(0.0)) * exposure * vignette);
    // Set bit 0 for an sRGB attachment, which performs the transfer itself.
    let encode = (PbrFrame[0].limits.w & 1u) == 0u;
    return vec4f(select(linear, srgb(linear), encode), 1.0);
}

@group(1) @binding(1) var<storage, read> PbrRtHistory: array<vec2u>;
@group(3) @binding(4) var RawReflection: texture_2d<f32>;
@group(3) @binding(5) var GBufferNormal: texture_2d<f32>;
@group(3) @binding(6) var RtReflectColor: texture_storage_2d<rgba16float, write>;

fn full_pixel(q: vec2u) -> vec2u {
    return min(q * 2u + 1u, textureDimensions(SceneDepth) - 1u);
}

@compute @workgroup_size(8, 8) fn rt_reflect_denoise(@builtin(global_invocation_id) id: vec3u) {
    let size = textureDimensions(RtReflectColor);
    if any(id.xy >= size) { return; }
    let center = textureLoad(RawReflection, id.xy, 0);
    if center.a <= 0.0 {
        textureStore(RtReflectColor, id.xy, vec4f(0));
        return;
    }
    let p = full_pixel(id.xy);
    let guide = textureLoad(GBufferNormal, p, 0);
    // Crisp mirrors bypass 3x3 spatial blur and temporal history blend to eliminate motion ghosting.
    if guide.w <= 0.035 {
        textureStore(RtReflectColor, id.xy, center);
        return;
    }
    let n0 = normalize(guide.xyz);
    var sum = vec3f(0.0);
    var total = 0.0;
    var low = center.rgb;
    var high = center.rgb;
    for (var y = -1; y <= 1; y++) {
        for (var x = -1; x <= 1; x++) {
            let q = vec2i(id.xy) + vec2i(x, y);
            if any(q < vec2i(0)) || any(q >= vec2i(size)) { continue; }
            let tap = textureLoad(RawReflection, q, 0);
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
    let full_size = textureDimensions(SceneDepth);
    let epoch = PbrFrame[0].limits.z;
    if epoch != 0u && size.x <= (arrayLength(&PbrRtHistory) - 1u) / size.y &&
        all(PbrRtHistory[0] == vec2u(dimensions_tag(full_size), epoch)) {
        let motion = textureLoad(MotionVec, p, 0);
        let full = vec2f(textureDimensions(SceneDepth));
        let prev_uv = (vec2f(p) + 0.5 + jitter_delta_pixels()) / full + motion.xy;
        if motion.z > 0.0 && all(prev_uv >= vec2f(0)) && all(prev_uv < vec2f(1)) {
            let q = vec2u(prev_uv * full) / 2u;
            let words = PbrRtHistory[1u + q.y * size.x + q.x];
            let prev = vec4f(unpack_f16x2(words.x), unpack_f16x2(words.y));
            let depth_match = 1.0 - smoothstep(0.012, 0.045, abs(prev.a - motion.z));
            if prev.a > 0.0 {
                color = mix(color, clamp(prev.rgb, low, high), 0.85 * depth_match);
            }
        }
    }
    textureStore(RtReflectColor, id.xy, vec4f(color, center.a));
}

@compute @workgroup_size(8, 8) fn save_history(@builtin(global_invocation_id) id: vec3u) {
    store_history(id);
}

@group(2) @binding(1) var<storage, read_write> PbrHiZ: array<u32>;
var<workgroup> tile_far: atomic<u32>;

@compute @workgroup_size(8, 8) fn save_history_cull(@builtin(global_invocation_id) id: vec3u,
        @builtin(local_invocation_index) lane: u32, @builtin(workgroup_id) block: vec3u) {
    store_history(id);
    let size = textureDimensions(SceneDepth);
    let tiles = (size + 7u) / 8u;
    if tiles.x > (arrayLength(&PbrHiZ) - 18u) / tiles.y {
        if all(id.xy == vec2u(0)) { PbrHiZ[16] = 0u; }
        return;
    }
    if lane == 0u { atomicStore(&tile_far, 0u); }
    workgroupBarrier();
    if all(id.xy < size) {
        // Nonnegative IEEE depth has the same ordering as its unsigned bits.
        atomicMax(&tile_far, bitcast<u32>(textureLoad(SceneDepth, id.xy, 0)));
    }
    workgroupBarrier();
    if lane == 0u {
        PbrHiZ[18u + block.y * tiles.x + block.x] = atomicLoad(&tile_far);
        if all(block.xy == vec2u(0)) {
            let vp = PbrFrame[0].uniforms.view_proj;
            for (var col = 0u; col < 4u; col++) {
                for (var row = 0u; row < 4u; row++) {
                    PbrHiZ[4u * col + row] = bitcast<u32>(vp[col][row]);
                }
            }
            PbrHiZ[16] = size.x;
            PbrHiZ[17] = size.y;
        }
    }
}
