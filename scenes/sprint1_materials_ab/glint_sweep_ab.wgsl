{{GLINT_SRC}}

@vertex fn vs_main(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    let p = vec2f(f32((i << 1u) & 2u), f32(i & 2u));
    return vec4f(p * 2.0 - 1.0, 0.0, 1.0);
}

@fragment fn fs_main(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let size = vec2f(frame.size.xy);
    let uv = px.xy / size;
    var col = vec3f(0.022, 0.025, 0.032);

    // Top half: two continuous logarithmic footprint sweeps across n*reflectivity in [0.5, 256]
    // Transition band n*reflectivity in [12, 64] sits cleanly in the center of the strip!
    // Top strip (y in 0.04..0.24): White conductor (r=0.70, f0=1.0)
    // Mid strip (y in 0.28..0.48): Rough gold (r=0.65, f0=(0.94,0.72,0.38))
    if uv.y >= 0.04 && uv.y <= 0.48 {
        let is_top = uv.y < 0.24;
        let is_mid = uv.y > 0.28;
        if is_top || is_mid {
            let t = saturate((uv.x - 0.04) / 0.92);
            if uv.x >= 0.04 && uv.x <= 0.96 {
                // Sweep log2(n * reflectivity) from -1 (0.5) to +8 (256)
                // With log_density = 20 and micro = 0.12 (reflectivity = 0.0144):
                // n * r = area * 2^20 * 0.0144 => area = target / (1048576 * 0.0144)
                let target_nr = exp2(mix(-1.0, 8.0, t));
                let micro = 0.12;
                let log_dens = 20.0;
                let area = target_nr / (exp2(log_dens) * micro * micro);
                let side = sqrt(area);
                let surf_uv = vec2f(t * 0.45, uv.y * 0.45);
                let wo = normalize(vec3f(0.28, 0.15, 0.948));
                let wi = normalize(vec3f(-0.24, 0.18, 0.954));
                let rough = select(0.65, 0.70, is_top);
                let f0 = select(vec3f(0.94, 0.72, 0.38), vec3f(1.0), is_top);
                // Average 4x4 subpixel jittered UVs to show true mean energy + sparkle texture
                var acc = vec3f(0.0);
                for (var sy = 0u; sy < 2u; sy++) {
                    for (var sx = 0u; sx < 2u; sx++) {
                        let off = vec2f(f32(sx) + 0.5, f32(sy) + 0.5) * 0.5 * side;
                        acc += {{GLINT}}(wo, wi, surf_uv + off, vec2f(side, 0.0), vec2f(0.0, side),
                                         rough, log_dens, micro, f0);
                    }
                }
                col = (acc * 0.25) * wi.z * 2.2;
                // Subtle tick marks at n*r = 12 (t=0.5094) and n*r = 64 (t=0.7778) on top/bottom edges
                let band_y = select((uv.y - 0.28) / 0.20, (uv.y - 0.04) / 0.20, is_top);
                let t12 = (log2(12.0) + 1.0) / 9.0;
                let t64 = (log2(64.0) + 1.0) / 9.0;
                if (band_y < 0.08 || band_y > 0.92) && (abs(t - t12) < 0.0025 || abs(t - t64) < 0.0025) {
                    col = vec3f(1.2, 0.25, 0.18);
                }
            }
        }
    } else if uv.y > 0.52 {
        // Bottom half: 3 glint spheres at Close (n*r~3), Transition (n*r~28), Far (n*r~180)
        let centers = array<vec2f, 3>(vec2f(0.20, 0.76), vec2f(0.50, 0.76), vec2f(0.80, 0.76));
        let scales = array<f32, 3>(0.00045, 0.0014, 0.0036);
        let rad = 0.20;
        let aspect = size.x / size.y;
        for (var k = 0u; k < 3u; k++) {
            let d = (uv - centers[k]) * vec2f(aspect, 1.0) / rad;
            let r2 = dot(d, d);
            if r2 < 1.0 {
                let n = vec3f(d.x, -d.y, sqrt(1.0 - r2));
                let t_dir = normalize(vec3f(1.0, 0.1, 0.0) - n * n.x);
                let basis = mat3x3f(t_dir, cross(n, t_dir), n);
                let wo = transpose(basis) * vec3f(0.0, 0.0, 1.0);
                let key = normalize(vec3f(-0.45, 0.45, 0.77));
                let rim = normalize(vec3f(0.68, 0.25, 0.69));
                let wi1 = transpose(basis) * key;
                let wi2 = transpose(basis) * rim;
                let fp = scales[k];
                let p_uv = n.xy * 0.22;
                let f0 = vec3f(0.92, 0.76, 0.44);
                var c = vec3f(0.0);
                if wi1.z > 0.0 {
                    c += {{GLINT}}(wo, wi1, p_uv, vec2f(fp, 0.0), vec2f(0.0, fp), 0.62, 20.0, 0.12, f0) * wi1.z * vec3f(2.6, 2.5, 2.3);
                }
                if wi2.z > 0.0 {
                    c += {{GLINT}}(wo, wi2, p_uv, vec2f(fp, 0.0), vec2f(0.0, fp), 0.62, 20.0, 0.12, f0) * wi2.z * vec3f(1.5, 1.8, 2.2);
                }
                c += vec3f(0.03, 0.025, 0.015) * (0.4 + 0.6 * max(n.y, 0.0));
                col = c;
            }
        }
    }
    return vec4f({{DISPLAY}}(col), 1.0);
}
