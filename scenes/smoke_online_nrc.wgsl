// SPDX-License-Identifier: Apache-2.0
// Cornell / Roman-Arch 2D Smoke Scene for Loft Execution v4 Online NRC.
// Left panel: analytic multi-bounce Cornell/arch reference field.
// Right panel: persistent ping-pong NrcHistory cached & trained online by `stdlib/lighting/online_nrc`.
// Bottom strip: live AdamW training loss curve from NrcStats[4..64] (0 NaNs, decreasing across frames).

struct NrcSample {
    px: f32,
    py: f32,
    dx: f32,
    dy: f32,
    tr: f32,
    tg: f32,
    tb: f32,
    w: f32,
}

const SMOKE_NRC_SAMPLES: u32 = 1024u;
const SMOKE_NRC_TOTAL_PARAMS: u32 = 8736u;

@group(1) @binding(0) var<storage, read> {{STATS_RD}}: array<f32>;
@group(1) @binding(1) var {{HIST_RD}}: texture_2d<f32>;

@group(2) @binding(0) var<storage, read_write> {{QUEUE_WR}}: array<NrcSample>;
@group(2) @binding(1) var<storage, read_write> {{ARGS_WR}}: array<u32>;

fn smoke_sd_box(p: vec2f, b: vec2f) -> f32 {
    let d = abs(p) - b;
    return length(max(d, vec2f(0.0))) + min(max(d.x, d.y), 0.0);
}

// Smooth analytic multi-bounce Cornell box with central stone arch and warm overhead ceiling lamp.
fn smoke_cornell_arch(uv_in: vec2f) -> vec3f {
    let uv = clamp(uv_in, vec2f(0.0), vec2f(1.0));
    let p = vec2f(uv.x, 1.0 - uv.y); // p.y = 1 at ceiling, 0 at floor

    // Overhead warm area lamp glow.
    let lamp_d = length((p - vec2f(0.5, 0.90)) * vec2f(1.4, 2.8));
    let lamp_glow = 1.65 * exp(-lamp_d * lamp_d * 5.0);

    // Terracotta/red left wall & sage/teal right wall indirect color bleed.
    let left_bleed = vec3f(0.92, 0.24, 0.14) * pow(clamp(1.0 - p.x, 0.0, 1.0), 1.9) * (0.35 + 0.65 * smoothstep(0.0, 0.85, p.y));
    let right_bleed = vec3f(0.14, 0.68, 0.56) * pow(clamp(p.x, 0.0, 1.0), 1.9) * (0.35 + 0.65 * smoothstep(0.0, 0.85, p.y));

    // Soft cream floor bounce and ceiling fill.
    let floor_fill = vec3f(0.32, 0.28, 0.24) * exp(-p.y * 2.2) * (1.0 - 0.35 * abs(p.x - 0.5));
    let key_fill = vec3f(0.95, 0.86, 0.72) * (0.14 + 0.55 * lamp_glow);

    // Central Roman stone arch silhouette with warm rim and soft dark cavity pocket.
    let arch_base = smoke_sd_box(p - vec2f(0.5, 0.28), vec2f(0.24, 0.28));
    let arch_cut_rect = smoke_sd_box(p - vec2f(0.5, 0.18), vec2f(0.13, 0.18));
    let arch_cut_circ = length(p - vec2f(0.5, 0.36)) - 0.13;
    let arch_opening = min(arch_cut_rect, arch_cut_circ);
    let arch_solid = max(arch_base, -arch_opening);

    let wall_mask = smoothstep(0.012, -0.008, arch_solid);
    let opening_ao = 0.55 + 0.45 * smoothstep(0.0, 0.18, length(p - vec2f(0.5, 0.28)));
    let arch_rim = exp(-abs(arch_solid) * 42.0) * (0.28 + 0.45 * p.y);
    let stone_col = vec3f(0.52, 0.48, 0.43) * (0.35 + 0.55 * p.y + 0.35 * left_bleed.r + 0.25 * right_bleed.g);

    var rad = (key_fill + 0.52 * left_bleed + 0.52 * right_bleed + floor_fill) * opening_ao;
    rad = mix(rad, stone_col + vec3f(0.24, 0.20, 0.16) * arch_rim, wall_mask);

    // Bright overhead emitter strip inside ceiling.
    let lamp_bar = smoothstep(0.025, 0.008, smoke_sd_box(p - vec2f(0.5, 0.94), vec2f(0.14, 0.02)));
    rad = mix(rad, vec3f(2.2, 1.95, 1.55), lamp_bar);

    return clamp(rad, vec3f(0.0), vec3f(3.0));
}

// Stratified R2 quasi-random sample generator writing compacted batch + indirect dispatch args.
@compute @workgroup_size(256)
fn fill_samples(@builtin(global_invocation_id) gid: vec3u) {
    let i = gid.x;
    if (i < SMOKE_NRC_SAMPLES) {
        let phase = floor(frame.eye.w * 24.0) * 13.0;
        let idx = f32(i) + phase;
        let px = fract(0.5 + idx * 0.754877666);
        let py = fract(0.5 + idx * 0.569840291);
        let tgt = smoke_cornell_arch(vec2f(px, py));
        {{QUEUE_WR}}[i] = NrcSample(px, py, 0.0, 1.0, tgt.r, tgt.g, tgt.b, 1.0);
    }
    if (i == 0u) {
        // Indirect args at byte offset 0: nrc_grad (4 groups x 256 = 1024 samples).
        {{ARGS_WR}}[0u] = (SMOKE_NRC_SAMPLES + 255u) / 256u;
        {{ARGS_WR}}[1u] = 1u;
        {{ARGS_WR}}[2u] = 1u;
        {{ARGS_WR}}[3u] = SMOKE_NRC_SAMPLES;
        // Indirect args at byte offset 16: nrc_adam (35 groups x 256 >= 8736 params).
        {{ARGS_WR}}[4u] = (SMOKE_NRC_TOTAL_PARAMS + 255u) / 256u;
        {{ARGS_WR}}[5u] = 1u;
        {{ARGS_WR}}[6u] = 1u;
        {{ARGS_WR}}[7u] = SMOKE_NRC_TOTAL_PARAMS;
    }
}

@vertex fn vs_screen(@builtin(vertex_index) vi: u32) -> @builtin(position) vec4f {
    let uv = vec2f(f32((vi << 1u) & 2u), f32(vi & 2u));
    return vec4f(uv * 2.0 - 1.0, 0.0, 1.0);
}

@fragment fn fs_present(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let dims = max(vec2f(frame.size.xy), vec2f(1.0));
    let uv = px.xy / dims;

    // Bottom 12%: live loss curve across the 60-step ring buffer in NrcStats[4..64].
    if (uv.y >= 0.88) {
        let plot_v = (uv.y - 0.88) / 0.12; // 0 = top, 1 = bottom
        let total_steps = u32({{STATS_RD}}[2u]);
        let count = min(total_steps, 60u);
        var col = vec3f(0.03, 0.035, 0.045);
        // Horizontal reference grid lines.
        let grid = abs(fract(plot_v * 4.0) - 0.5);
        if (grid > 0.47) { col += vec3f(0.04, 0.05, 0.06); }
        if (count > 0u) {
            let slot_f = uv.x * 60.0;
            let slot = min(u32(floor(slot_f)), 59u);
            if (slot < count) {
                let ring_idx = select(4u + slot, 4u + ((total_steps - count + slot) % 60u), total_steps > 60u);
                let first_loss = max({{STATS_RD}}[3u], 1.0e-4);
                let loss = max({{STATS_RD}}[ring_idx], 0.0);
                let norm_l = clamp(loss / first_loss, 0.0, 1.0);
                let y_line = 1.0 - norm_l;
                let fill = smoothstep(y_line - 0.03, y_line + 0.01, plot_v);
                let stroke = smoothstep(0.055, 0.015, abs(plot_v - y_line));
                col = mix(col, vec3f(0.08, 0.30, 0.28), fill * 0.65);
                col = mix(col, vec3f(0.28, 0.96, 0.78), stroke);
            }
        }
        return vec4f(col, 1.0);
    }

    // Split view: left = analytic Cornell/arch reference, right = live online NRC NrcHistory.
    let split_x = 0.5;
    let scene_v = uv.y / 0.88;
    let panel_u = select((uv.x - split_x) / (1.0 - split_x), uv.x / split_x, uv.x < split_x);
    let scene_uv = clamp(vec2f(panel_u, scene_v), vec2f(0.0), vec2f(1.0));

    var linear = vec3f(0.0);
    if (uv.x < split_x) {
        linear = smoke_cornell_arch(scene_uv);
    } else {
        let hdims = max(textureDimensions({{HIST_RD}}), vec2u(1u));
        let hpx = clamp(vec2i(scene_uv * vec2f(hdims)), vec2i(0), vec2i(hdims) - vec2i(1));
        linear = max(textureLoad({{HIST_RD}}, hpx, 0).rgb, vec3f(0.0));
    }

    var rgb = {{DISPLAY}}(linear);
    let seam = smoothstep(0.0025, 0.0005, abs(uv.x - split_x));
    let bar_sep = smoothstep(0.003, 0.0005, abs(uv.y - 0.88));
    rgb = mix(rgb, vec3f(0.92, 0.94, 0.96), max(seam, bar_sep) * 0.8);
    return vec4f(clamp(rgb, vec3f(0.0), vec3f(1.0)), 1.0);
}
