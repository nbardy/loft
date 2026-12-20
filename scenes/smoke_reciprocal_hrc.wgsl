// SPDX-License-Identifier: Apache-2.0
// Reciprocal HRC 2D GI Showcase & Verification Scene (N = 256).
// Row-major pixel layout: index = y * 256 + x  (x in [0, 255], y in [0, 255]).

const SMOKE_N: i32 = 256;
const SMOKE_PI: f32 = 3.14159265;
const SMOKE_TWO_PI: f32 = 6.2831853;

@group(1) @binding(0) var<storage, read> {{FLUENCE_RD}}: array<vec4f>;
@group(1) @binding(1) var<storage, read> {{SURF_RD}}: array<vec4f>;
@group(1) @binding(2) var<storage, read> {{EMIT_RD}}: array<vec4f>;
@group(1) @binding(3) var<storage, read> {{ALBEDO_RD}}: array<vec4f>;

@group(2) @binding(0) var<storage, read_write> {{SCENE_WR}}: array<vec4f>;
@group(2) @binding(1) var<storage, read_write> {{EMIT_WR}}: array<vec4f>;
@group(2) @binding(2) var<storage, read_write> {{ALBEDO_WR}}: array<vec4f>;

fn smoke_hash2(p: vec2f) -> f32 {
    let q = fract(p * vec2f(123.34, 456.21));
    let r = q + dot(q, q + 45.32);
    return fract(r.x * r.y);
}

fn smoke_vnoise(p: vec2f) -> f32 {
    let i = floor(p);
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    let a = smoke_hash2(i);
    let b = smoke_hash2(i + vec2f(1.0, 0.0));
    let c = smoke_hash2(i + vec2f(0.0, 1.0));
    let d = smoke_hash2(i + vec2f(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

fn smoke_fbm(p: vec2f) -> f32 {
    var acc = 0.0;
    var amp = 0.5;
    var q = p;
    for (var k = 0; k < 4; k++) {
        acc += amp * smoke_vnoise(q);
        q = mat2x2f(0.8, 0.6, -0.6, 0.8) * q * 2.03 + vec2f(13.7, 9.2);
        amp *= 0.5;
    }
    return acc;
}

fn smoke_sd_box(p: vec2f, b: vec2f) -> f32 {
    let d = abs(p) - b;
    return length(max(d, vec2f(0.0))) + min(max(d.x, d.y), 0.0);
}

fn smoke_sd_segment(p: vec2f, a: vec2f, b: vec2f) -> f32 {
    let pa = p - a;
    let ba = b - a;
    let h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-8), 0.0, 1.0);
    return length(pa - ba * h);
}

fn smoke_sd_arc(p: vec2f, center: vec2f, radius: f32, angle_mid: f32, half_arc: f32) -> f32 {
    let q = p - center;
    let c = cos(angle_mid);
    let s = sin(angle_mid);
    let r = vec2f(c * q.x + s * q.y, -s * q.x + c * q.y);
    let clamped = clamp(atan2(r.y, r.x), -half_arc, half_arc);
    return length(r - vec2f(cos(clamped), sin(clamped)) * radius);
}

fn smoke_rot2(p: vec2f, angle: f32) -> vec2f {
    let c = cos(angle);
    let s = sin(angle);
    return vec2f(c * p.x - s * p.y, s * p.x + c * p.y);
}

@compute @workgroup_size(256)
fn fill_scene(@builtin(global_invocation_id) gid: vec3u) {
    let i = gid.x;
    if (i >= u32(SMOKE_N * SMOKE_N)) { return; }
    let x = i32(i) % SMOKE_N;
    let y = i32(i) / SMOKE_N;
    let uv = (vec2f(f32(x), f32(y)) + 0.5) / f32(SMOKE_N);
    let mode = i32(round({{MODE_FN}}()));

    var emit = vec3f(0.0);
    var opacity = 0.0;
    var albedo = vec3f(0.0);

    if (mode == 0) {
        // ---- Mode 0: Rich 2D volumetric architectural gallery ----
        // Subtle perimeter frame walls (2 px border).
        let border = x < 2 || x >= SMOKE_N - 2 || y < 2 || y >= SMOKE_N - 2;
        if (border) {
            opacity = 1.0;
            albedo = vec3f(0.18, 0.20, 0.24);
        }

        // Central vertical gallery wall with two narrow doorways/slits.
        let in_main_wall = uv.x >= 0.455 && uv.x <= 0.485 && uv.y >= 0.06 && uv.y <= 0.94;
        let in_door_top = uv.y >= 0.215 && uv.y <= 0.295;
        let in_door_bot = uv.y >= 0.615 && uv.y <= 0.700;
        if (in_main_wall && !in_door_top && !in_door_bot) {
            opacity = 1.0;
            albedo = vec3f(0.30, 0.32, 0.36);
        }

        // Upper-right horizontal baffle with a narrow light slit.
        let in_baffle = uv.x >= 0.485 && uv.x <= 0.88 && uv.y >= 0.415 && uv.y <= 0.445;
        let in_baffle_slit = uv.x >= 0.645 && uv.x <= 0.690;
        if (in_baffle && !in_baffle_slit) {
            opacity = 1.0;
            albedo = vec3f(0.28, 0.30, 0.35);
        }

        // Angled gallery monolith in the lower-left casting sharp directional penumbrae.
        let p_pillar = smoke_rot2(uv - vec2f(0.24, 0.68), 0.48);
        if (smoke_sd_box(p_pillar, vec2f(0.085, 0.016)) < 0.0) {
            opacity = 1.0;
            albedo = vec3f(0.32, 0.28, 0.26);
        }

        // Curved amber-gold neon arc emitter (upper-left chamber).
        let d_amber = smoke_sd_arc(uv, vec2f(0.22, 0.28), 0.095, -0.35, 1.35);
        if (d_amber < 0.011) {
            opacity = 1.0;
            emit = vec3f(7.5, 3.1, 0.45);
            albedo = vec3f(0.0);
        }

        // Curved electric-cyan neon ribbon (lower-right hall).
        let d_cyan = smoke_sd_arc(uv, vec2f(0.76, 0.72), 0.115, 2.35, 1.40);
        if (d_cyan < 0.010) {
            opacity = 1.0;
            emit = vec3f(0.30, 4.6, 7.6);
            albedo = vec3f(0.0);
        }

        // Hot magenta-coral accent bar (upper-right alcove).
        let d_mag = smoke_sd_segment(uv, vec2f(0.70, 0.14), vec2f(0.86, 0.22));
        if (d_mag < 0.0085) {
            opacity = 1.0;
            emit = vec3f(6.4, 0.70, 2.6);
            albedo = vec3f(0.0);
        }

        // Continuous semi-transparent Beer-Lambert smoke/fog clouds (opacity 0.04..0.18).
        if (opacity < 1.0) {
            let n1 = smoke_fbm(uv * 9.0 + vec2f(1.3, 2.7));
            let n2 = smoke_fbm(uv * 16.0 - vec2f(4.1, 0.8));
            let m_center = exp(-dot((uv - vec2f(0.51, 0.47)) / vec2f(0.24, 0.20), (uv - vec2f(0.51, 0.47)) / vec2f(0.24, 0.20)));
            let m_lower = exp(-dot((uv - vec2f(0.24, 0.82)) / vec2f(0.22, 0.12), (uv - vec2f(0.24, 0.82)) / vec2f(0.22, 0.12)));
            let cloud_a = m_center * smoothstep(0.28, 0.78, n1);
            let cloud_b = m_lower * smoothstep(0.32, 0.80, n2);
            let smoke_op = clamp(0.165 * cloud_a + 0.115 * cloud_b, 0.0, 0.18);
            if (smoke_op > 0.015) {
                opacity = max(0.04, smoke_op);
                // Faint warm/cool tinted ambient smoke glow & scattering albedo.
                emit = vec3f(0.055, 0.038, 0.022) * cloud_a + vec3f(0.018, 0.042, 0.058) * cloud_b;
                albedo = vec3f(0.75, 0.72, 0.68);
            }
        }
    } else if (mode == 1) {
        // ---- Mode 1: 2-Bounce Diffuse GI L-Corridor Showcase ----
        // Perimeter enclosure so bounce energy stays inside the chamber.
        let border = x < 4 || x >= SMOKE_N - 4 || y < 4 || y >= SMOKE_N - 4;
        if (border) {
            opacity = 1.0;
            albedo = vec3f(0.30, 0.30, 0.34);
        }

        // Upper ceiling reflector (warm amber-gold paint catching primary light and bouncing right).
        if (uv.y >= 0.04 && uv.y <= 0.10 && uv.x >= 0.30 && uv.x <= 0.96) {
            opacity = 1.0;
            albedo = vec3f(0.92, 0.64, 0.14);
        }

        // Upper-right painted bounce wall (vivid vermilion-crimson bouncing deep into lower-right corridor).
        if (uv.x >= 0.89 && uv.x <= 0.96 && uv.y >= 0.06 && uv.y <= 0.56) {
            opacity = 1.0;
            albedo = vec3f(0.95, 0.15, 0.08);
        }

        // Central spine wall blocking direct light from the lower-right dark corridor.
        if (uv.x >= 0.48 && uv.x <= 0.54 && uv.y >= 0.36 && uv.y <= 0.96) {
            opacity = 1.0;
            // Left face neutral plaster; right face (facing corridor) vivid teal paint.
            albedo = select(vec3f(0.55, 0.54, 0.52), vec3f(0.12, 0.76, 0.86), uv.x >= 0.51);
        }

        // Inner horizontal overhang baffle ensuring ZERO direct line of sight to lower-right corner.
        if (uv.x >= 0.24 && uv.x <= 0.50 && uv.y >= 0.36 && uv.y <= 0.41) {
            opacity = 1.0;
            albedo = vec3f(0.32, 0.34, 0.38);
        }

        // Right-corridor lower wall (neutral plaster to cleanly reveal red-gold bounce glow).
        if (uv.x >= 0.89 && uv.x <= 0.96 && uv.y > 0.56 && uv.y <= 0.96) {
            opacity = 1.0;
            albedo = vec3f(0.68, 0.68, 0.70);
        }

        // Primary light bar in the lower-left alcove aimed up-right at the painted reflector walls.
        let d_bar = smoke_sd_segment(uv, vec2f(0.11, 0.56), vec2f(0.11, 0.84));
        if (d_bar < 0.015) {
            opacity = 1.0;
            emit = vec3f(10.5, 8.6, 6.2);
            albedo = vec3f(0.0);
        }

        // Subtle atmospheric haze in the bend so rays & bounce glow are visible in-volume.
        if (opacity < 1.0) {
            let haze = 0.024 * exp(-dot((uv - vec2f(0.66, 0.32)) / vec2f(0.28, 0.26), (uv - vec2f(0.66, 0.32)) / vec2f(0.28, 0.26)));
            if (haze > 0.004) {
                opacity = haze;
                albedo = vec3f(0.75, 0.70, 0.65);
            }
        }
    } else if (mode == 2) {
        // ---- Mode 2: Spoke Stress Test (tent = 0 vs tent = 1) ----
        // Pinpoint 2x2 emitter at (56, 128) exposes plain HRC binary spokes (1/2, 1/4, 1/8) when tent = 0.
        if (x >= 55 && x <= 56 && y >= 127 && y <= 128) {
            opacity = 1.0;
            emit = vec3f(32.0, 26.0, 18.0);
        }
        // Secondary pinpoint cyan emitter at (198, 60) for overlapping radial fans.
        if (x >= 197 && x <= 198 && y >= 59 && y <= 60) {
            opacity = 1.0;
            emit = vec3f(5.0, 22.0, 32.0);
        }
        // Thin 2-px slit screen at x in [127, 128] with three narrow slits (3 px each).
        let in_screen = x >= 127 && x <= 128 && y >= 16 && y < SMOKE_N - 16;
        let slit_a = y >= 86 && y <= 88;
        let slit_b = y >= 126 && y <= 129;
        let slit_c = y >= 166 && y <= 168;
        if (in_screen && !slit_a && !slit_b && !slit_c) {
            opacity = 1.0;
            albedo = vec3f(0.22, 0.24, 0.28);
        }
    } else {
        // ---- Mode 3: Reciprocity Diagnostic (p <-> q) ----
        // Fixed probe coordinates: p = (64, 96) [idx 24640], q = (192, 160) [idx 41152].
        // Medium opacity is IDENTICAL for swap_pq = 0 and swap_pq = 1 -> exact Phi(p->q) == Phi(q->p).
        let swap = {{SWAP_FN}}() > 0.5;
        let is_p = (x == 64 && y == 96);
        let is_q = (x == 192 && y == 160);

        // Asymmetric opaque wall with off-center slit between p and q.
        let in_wall = x >= 124 && x <= 127 && y >= 24 && y <= 232;
        let in_slit = y >= 112 && y <= 148;
        if (in_wall && !in_slit) {
            opacity = 1.0;
            albedo = vec3f(0.25, 0.26, 0.30);
        }

        // Asymmetric semi-transparent fog patch traversed by p <-> q paths.
        let d_fog = length(vec2f(f32(x) - 152.0, f32(y) - 126.0));
        if (opacity < 1.0 && d_fog < 28.0) {
            opacity = 0.08 * smoothstep(28.0, 12.0, d_fog);
        }

        // Equal fixed opacity (0.25) at both p and q in both runs for exact discrete reciprocity.
        if (is_p || is_q) {
            opacity = 0.25;
            if ((!swap && is_p) || (swap && is_q)) {
                emit = vec3f(18.0, 12.0, 7.0);
            }
        }
    }

    let row = vec4f(emit, opacity);
    {{SCENE_WR}}[i] = row;
    {{EMIT_WR}}[i] = row;
    {{ALBEDO_WR}}[i] = vec4f(albedo, 1.0);
}

@vertex fn vs_screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0))[i], 0.0, 1.0);
}

fn smoke_load_fluence(p: vec2i) -> vec3f {
    let q = clamp(p, vec2i(0), vec2i(SMOKE_N - 1));
    let idx = u32(q.y * SMOKE_N + q.x);
    return {{FLUENCE_RD}}[idx].rgb;
}

fn smoke_sample_fluence_bilinear(coord: vec2f) -> vec3f {
    let c = coord - 0.5;
    let p = vec2i(floor(c));
    let f = fract(c);
    let a = smoke_load_fluence(p);
    let b = smoke_load_fluence(p + vec2i(1, 0));
    let g = smoke_load_fluence(p + vec2i(0, 1));
    let d = smoke_load_fluence(p + vec2i(1, 1));
    return mix(mix(a, b, f.x), mix(g, d, f.x), f.y);
}

// Interleaved gradient noise dither (1 LSB) to keep deep GI falloff band-free.
fn smoke_ign(p: vec2f) -> f32 {
    return fract(52.9829189 * fract(dot(p, vec2f(0.06711056, 0.00583715))));
}

@fragment fn fs_present(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let dims = max(vec2f(frame.size.xy), vec2f(1.0));
    let uv = px.xy / dims;
    let coord = uv * f32(SMOKE_N);
    let cell = clamp(vec2i(floor(coord)), vec2i(0), vec2i(SMOKE_N - 1));
    let idx = u32(cell.y * SMOKE_N + cell.x);

    let emit = {{EMIT_RD}}[idx];
    let albedo = {{ALBEDO_RD}}[idx].rgb;
    let surf = {{SURF_RD}}[idx].rgb;
    let mode = i32(round({{MODE_FN}}()));

    var linear = vec3f(0.0);
    if (emit.w >= 1.0) {
        let is_emitter = max(emit.x, max(emit.y, emit.z)) > 1e-4;
        if (is_emitter) {
            linear = emit.rgb * 0.45;
        } else {
            // Solid architectural wall: subtle base tint + incident boundary GI on lit face.
            let wall_inc = surf / SMOKE_PI;
            let wall_fill = select(0.025, 0.04, mode == 1);
            let wall_lit = select(0.32, 0.52, mode == 1);
            linear = albedo * (wall_fill + wall_lit * wall_inc);
        }
    } else {
        // Air & participating media: display 2D fluence normalized by 2*pi (average directional radiance).
        let flu = smoke_sample_fluence_bilinear(coord);
        let exposure = select(1.15, 2.2, mode == 2 || mode == 3);
        linear = (flu / SMOKE_TWO_PI) * exposure;
        // Subtle cool-blue tint cue where dense smoke cloud is present in mode 0.
        if (mode == 0 && emit.w > 0.02) {
            linear += vec3f(0.012, 0.018, 0.028) * emit.w * 2.5;
        }
        // Highlight probe markers p=(64,96) and q=(192,160) subtly in mode 3.
        if (mode == 3) {
            let dp = length(coord - vec2f(64.5, 96.5));
            let dq = length(coord - vec2f(192.5, 160.5));
            let ring_p = smoothstep(4.5, 3.6, dp) * smoothstep(2.4, 3.3, dp);
            let ring_q = smoothstep(4.5, 3.6, dq) * smoothstep(2.4, 3.3, dq);
            linear += vec3f(0.9, 0.6, 0.2) * ring_p + vec3f(0.2, 0.85, 0.95) * ring_q;
        }
    }

    var rgb = {{DISPLAY}}(max(linear, vec3f(0.0)));
    rgb = clamp(rgb + (smoke_ign(px.xy) - 0.5) / 255.0, vec3f(0.0), vec3f(1.0));
    return vec4f(rgb, 1.0);
}
