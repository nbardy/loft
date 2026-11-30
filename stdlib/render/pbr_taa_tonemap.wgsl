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

fn history_tap(q: vec2i, expected_depth: f32, size: vec2u) -> vec4f {
    let px = vec2u(clamp(q, vec2i(0), vec2i(size) - 1));
    let packed = PbrHistory[1u + px.y * size.x + px.x];
    let blue_depth = unpack_f16x2(packed.y);
    let delta = abs(blue_depth.y - expected_depth);
    let depth_match = (1.0 - smoothstep(0.013, 0.045, delta)) * select(0.0, 1.0, blue_depth.y > 0.0);
    return vec4f(unpack_f16x2(packed.x), blue_depth.x, 1.0) * depth_match;
}

fn previous_color(uv: vec2f, expected_depth: f32, size: vec2u) -> vec4f {
    let p = uv * vec2f(size) - 0.5;
    let base = vec2i(floor(p));
    let a = history_tap(base, expected_depth, size);
    let b = history_tap(base + vec2i(1, 0), expected_depth, size);
    let c = history_tap(base + vec2i(0, 1), expected_depth, size);
    let d = history_tap(base + vec2i(1, 1), expected_depth, size);
    var t = fract(p);
    if min(min(a.a, b.a), min(c.a, d.a)) == 1.0 {
        // Bias toward the nearer texel without negative lobes or extra history reads.
        t = mix(t, t * t * (3.0 - 2.0 * t), 0.25);
    }
    return mix(mix(a, b, t.x), mix(c, d, t.x), t.y);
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

    // 3x3 closest-depth velocity dilation (StandardZeroToOne: smaller z = nearer surface) paired
    // with Salvi (2016) YCoCg 1st/2nd moment accumulation and glass-alpha min/max tracking:
    // - Foreground edges (A-pillars, wings, mirrors) borrow their own velocity instead of background
    //   track velocity, preventing silhouette smearing.
    // - Forward glass does not write MotionVec; tracking alpha across the 3x3 lets glass_damp catch
    //   both low-alpha borders (0.02..0.25) and opaque trim pixels adjacent to glass.
    var best_px = pixel;
    var nearest = z;
    var m1 = rgb_to_ycocg(now.rgb);
    var m2 = m1 * m1;
    var min_alpha = now.a;
    var max_alpha = now.a;
    for (var y = -1; y <= 1; y++) {
        for (var x = -1; x <= 1; x++) {
            if x == 0 && y == 0 { continue; }
            let q = clamp(pixel + vec2i(x, y), vec2i(0), vec2i(size) - 1);
            let depth = textureLoad(SceneDepth, q, 0);
            if depth < nearest {
                nearest = depth;
                best_px = q;
            }
            let tap = textureLoad(HdrColor, q, 0);
            let c = rgb_to_ycocg(tap.rgb);
            m1 += c;
            m2 += c * c;
            min_alpha = min(min_alpha, tap.a);
            max_alpha = max(max_alpha, tap.a);
        }
    }
    // Motion.xy and its expected previous log depth belong to the same surface.
    let motion = textureLoad(MotionVec, best_px, 0);
    let prev_uv = uv + motion.xy + jitter_delta_pixels() / vec2f(size);
    if motion.z <= 0.0 || any(prev_uv < vec2f(0.0)) || any(prev_uv >= vec2f(1.0)) {
        return current;
    }
    let history = previous_color(prev_uv, motion.z, size);
    if history.a <= 1e-4 { return current; }

    // Salvi (2016) YCoCg variance clipping: motion-adaptive sigma radius `gamma` tightens from
    // 1.25 (static AA) to 0.75 (fast motion) to reject ghosting without RGB box color bleed.
    m1 /= 9.0;
    let sigma = sqrt(max(m2 / 9.0 - m1 * m1, vec3f(0.0)));
    let speed_px = length(motion.xy * vec2f(size));
    let gamma = mix(1.25, 0.75, clamp(speed_px * 0.15, 0.0, 1.0));
    let previous = rgb_to_ycocg(history.rgb / history.a);
    let hist = ycocg_to_rgb(clamp(previous, m1 - gamma * sigma, m1 + gamma * sigma));
    let glass_edge = clamp((max_alpha - min_alpha) * 4.0, 0.0, 1.0);
    let glass_damp = max(smoothstep(0.02, 0.25, max_alpha), glass_edge);
    let alpha = 0.92 * history.a * exp(-0.055 * speed_px) * (1.0 - 0.85 * glass_damp);

    // Rational Karis/Lottes luma-weighted temporal blend (kills 1-px specular/rotor fireflies):
    // Multiplying `w_now = (1-a)/(1+L_now)` and `w_hist = a/(1+L_hist)` by `(1+L_now)(1+L_hist)`
    // cancels the common denominator so `w_now + w_hist >= 1.0` unconditionally for any HDR luma.
    let luma = vec3f(0.2126, 0.7152, 0.0722);
    let w_now = (1.0 - alpha) * (1.0 + dot(hist, luma));
    let w_hist = alpha * (1.0 + dot(now.rgb, luma));
    let color = (now.rgb * w_now + hist * w_hist) / (w_now + w_hist);
    return vec4f(min(color, vec3f(65504.0)), log_depth);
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

@group(1) @binding(1) var<storage, read> PbrRtHistory: array<vec2u>;
@group(3) @binding(4) var RawReflection: texture_2d<f32>;
@group(3) @binding(5) var GBufferNormal: texture_2d<f32>;
@group(3) @binding(6) var RtReflectColor: texture_storage_2d<rgba16float, write>;

fn guide_normal(n: vec3f) -> vec3f {
    return n * inverseSqrt(max(dot(n, n), 1e-20));
}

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
    let n0 = guide_normal(guide.xyz);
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
            let n1 = guide_normal(g.xyz);
            let spatial = f32((2 - abs(x)) * (2 - abs(y)));
            let weight = spatial * pow(max(dot(n0, n1), 0.0), 32.0) *
                exp(-48.0 * abs(tap.a - center.a) - 12.0 * abs(g.w - guide.w));
            sum += weight * tap.rgb;
            total += weight;
            if weight > 0.05 { low = min(low, tap.rgb); high = max(high, tap.rgb); }
        }
    }
    var color = select(center.rgb, sum / max(total, 1e-6), total > 0.0);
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
