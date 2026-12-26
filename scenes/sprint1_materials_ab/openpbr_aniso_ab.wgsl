@group(2) @binding(0) var DfgLut: texture_2d<f32>;
{{DFG}}
{{BSDF}}

@vertex fn vs_main(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    let p = vec2f(f32((i << 1u) & 2u), f32(i & 2u));
    return vec4f(p * 2.0 - 1.0, 0.0, 1.0);
}

fn studio_env_aniso(w: vec3f) -> vec3f {
    let up = smoothstep(-0.35, 0.90, w.y);
    var e = mix(vec3f(0.14, 0.12, 0.10), vec3f(0.62, 0.70, 0.78), up);
    let k = normalize(vec3f(-0.48, 0.68, 0.55));
    let t = normalize(cross(k, vec3f(0.0, 1.0, 0.0)));
    let uv = abs(vec2f(dot(w, t), dot(w, cross(k, t))));
    if dot(w, k) > 0.0 {
        e += vec3f(4.8, 4.3, 3.7) * (1.0 - smoothstep(0.36, 0.46, uv.x)) * (1.0 - smoothstep(0.20, 0.28, uv.y));
    }
    let rim = dot(w, normalize(vec3f(0.70, 0.30, -0.64)));
    e += vec3f(2.6, 3.2, 3.8) * smoothstep(0.70, 0.94, rim);
    let strip = dot(w, normalize(vec3f(0.78, 0.18, 0.60)));
    return e + vec3f(1.8, 1.6, 1.4) * smoothstep(0.75, 0.92, strip);
}

fn aniso_ball_params(id: u32) -> OpenPbrParams {
    var p = openpbr_defaults();
    switch id {
        case 0u: {
            // Exact normal-incidence continuity stress test: alpha = (0.64, 0.16) => (rx=0.8, ry=0.4), white conductor
            p.base_color = vec3f(0.96, 0.96, 0.96);
            p.metallic = 1.0;
            p.roughness_x = 0.80;
            p.roughness_y = 0.40;
        }
        case 1u: {
            // Brushed gold 3.6:1 roughness
            p.base_color = vec3f(0.95, 0.70, 0.30);
            p.metallic = 1.0;
            p.roughness_x = 0.65;
            p.roughness_y = 0.18;
        }
        case 2u: {
            // Brushed steel / titanium 3.75:1
            p.base_color = vec3f(0.76, 0.78, 0.82);
            p.metallic = 1.0;
            p.roughness_x = 0.45;
            p.roughness_y = 0.12;
        }
        default: {
            // Anisotropic blue-lacquered dielectric 3.5:1
            p.base_color = vec3f(0.14, 0.36, 0.62);
            p.metallic = 0.0;
            p.roughness_x = 0.70;
            p.roughness_y = 0.20;
            p.ior = 1.55;
        }
    }
    return p;
}

@fragment fn fs_main(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let size = vec2f(frame.size.xy);
    let uv = px.xy / size;
    var col = mix(vec3f(0.032, 0.036, 0.044), vec3f(0.070, 0.075, 0.085), 1.0 - uv.y);

    let cell = vec2u(min(u32(uv.x * 2.0), 1u), min(u32(uv.y * 2.0), 1u));
    let id = cell.y * 2u + cell.x;
    let center = (vec2f(cell) + 0.5) * 0.5;
    let aspect = size.x / size.y;
    let local = (uv - center) * vec2f(aspect, 1.0) / 0.21;
    let r2 = dot(local, local);
    if r2 < 1.0 {
        let g = vec3f(local.x, -local.y, sqrt(1.0 - r2));
        let n = normalize(vec3f(g.xy, max(g.z, 0.004)));
        let p = aniso_ball_params(id);
        let hint = select(vec3f(1.0, 0.0, 0.0), cross(vec3f(0.12, 1.0, 0.32), g), id == 1u);
        let frame_tb = openpbr_frame(n, hint);
        let v_local = transpose(frame_tb) * vec3f(0.0, 0.0, 1.0);
        let s = {{PREPARE}}(p, v_local);
        var sum = vec3f(0.0);
        var start = 0.0;
        for (var k = 0u; k < 4u; k++) {
            let weight = s.probabilities[k];
            if weight > 0.0 {
                let count = 64u;
                for (var i = 0u; i < count; i++) {
                    let u = op_qmc(i, count);
                    let smp = {{SAMPLE_BSDF}}(s, vec3f(u, start + 0.5 * weight));
                    sum += (weight / f32(count)) * smp.weight * studio_env_aniso(frame_tb * smp.wi);
                }
            }
            start += weight;
        }
        col = sum;
    }
    return vec4f({{DISPLAY}}(col), 1.0);
}
