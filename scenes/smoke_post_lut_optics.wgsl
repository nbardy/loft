{{GRADE_AOV}}
{{OPTICS}}
{{LUT_JAC}}

fn smoke_sphere_hit(ro: vec3f, rd: vec3f, c: vec3f, r: f32) -> f32 {
    let oc = ro - c;
    let b = dot(oc, rd);
    let disc = b * b - (dot(oc, oc) - r * r);
    if disc < 0.0 { return -1.0; }
    let t = -b - sqrt(max(disc, 0.0));
    return select(-1.0, t, t > 0.0);
}

@vertex fn screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0))[i], 0.0, 1.0);
}

@fragment fn post_fragment(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let dims = max(vec2f(frame.size.xy), vec2f(1.0));
    let aspect = dims.x / dims.y;
    let uv = vec2f(px.x / dims.x * 2.0 - 1.0, 1.0 - px.y / dims.y * 2.0);
    let fov_s = 0.52;
    let ro = vec3f(0.0, 0.0, 3.6);
    let rd = normalize(vec3f(uv.x * aspect * fov_s, uv.y * fov_s, -1.0));

    // Deep indigo orbital sky gradient + emerald 557.7 nm limb airglow band.
    let sky_t = clamp(0.5 * (uv.y + 1.0), 0.0, 1.0);
    let limb_band = exp(-pow((uv.y + 0.36) / 0.11, 2.0));
    let sky = mix(vec3f(0.012, 0.022, 0.058), vec3f(0.002, 0.004, 0.016), sky_t)
            + vec3f(0.06, 0.72, 0.34) * limb_band * 0.42;

    // Lookdev spheres: brushed blued metal (m=1), dark dielectric (m=0), plasma emitter (L_e=8.0).
    let c0 = vec3f(-1.55, -0.06, 0.0);
    let c1 = vec3f(0.0, -0.06, 0.15);
    let c2 = vec3f(1.55, -0.06, 0.0);
    let r2 = 0.68;
    let plasma_le = vec3f(8.0, 2.8, 0.55);
    var best_t = 50.0;
    var hit_id = -1i;
    var hit_c = vec3f(0.0);
    let t0 = smoke_sphere_hit(ro, rd, c0, 0.74);
    let t1 = smoke_sphere_hit(ro, rd, c1, 0.74);
    let t2 = smoke_sphere_hit(ro, rd, c2, r2);
    if t0 > 0.0 && t0 < best_t { best_t = t0; hit_id = 0i; hit_c = c0; }
    if t1 > 0.0 && t1 < best_t { best_t = t1; hit_id = 1i; hit_c = c1; }
    if t2 > 0.0 && t2 < best_t { best_t = t2; hit_id = 2i; hit_c = c2; }

    var direct = sky;
    var diffuse = vec3f(0.0);
    var glossy = vec3f(0.0);
    var albedo = vec3f(0.0);
    var f0 = vec3f(0.04);
    var geo = vec4f(0.0, 0.0, 0.0, 50.0);
    if hit_id >= 0i {
        let n = normalize(ro + rd * best_t - hit_c);
        let v = -rd;
        let ndotv = max(dot(n, v), 1e-4);
        let l_key = normalize(vec3f(-0.55, 0.68, 0.48));
        let l_rim = normalize(vec3f(0.75, -0.15, -0.64));
        let ndotl = max(dot(n, l_key), 0.0);
        let ndoth = max(dot(n, normalize(l_key + v)), 0.0);
        geo = vec4f(n, best_t);
        if hit_id == 0i {
            f0 = vec3f(0.32, 0.42, 0.56);
        } else if hit_id == 1i {
            albedo = vec3f(0.045, 0.055, 0.075);
        }
        let mb = grade_aov_demix_metal_base(albedo, f0);
        let edge_tint = grade_aov_fresnel_edge_tint(f0, mb.w, ndotv, vec3f(0.06, 0.14, 0.24));
        let rim = pow(max(1.0 - ndotv, 0.0), 3.0) * max(dot(n, l_rim) * 0.5 + 0.5, 0.0);
        if hit_id == 2i {
            direct = plasma_le * (0.65 + 0.35 * ndotv);
        } else {
            direct = vec3f(0.02, 0.04, 0.06) * rim;
            diffuse = mb.xyz * (1.0 - mb.w) * (0.18 + 2.1 * ndotl);
            glossy = edge_tint * (pow(ndoth, mix(36.0, 72.0, mb.w)) * mix(1.6, 4.2, mb.w) + rim * 0.35);
        }
    }

    // Stage A HDR AOV sculpt (sky untouched via geo.w = 50.0) + annular halation around plasma.
    var hdr = grade_aov_ship_stage_a(
        direct, diffuse, glossy, albedo, f0, geo,
        vec4f(1.25, 0.90, 1.20, 1.0), vec4f(0.55, 0.25, 0.34, 0.85),
    );
    let plasma_uv = vec2f((c2.x / ro.z) / (fov_s * aspect), (c2.y / ro.z) / fov_s);
    let edge_px = max(length((uv - plasma_uv) * 0.5 * dims) - (r2 / (ro.z * fov_s)) * 0.5 * dims.y, 0.0);
    let hal_w = optics_halation_annular_weight(18.0, 0i) * exp(-edge_px * 0.05)
              + optics_halation_annular_weight(18.0, 1i) * exp(-edge_px * 0.022)
              + optics_halation_annular_weight(18.0, 2i) * exp(-edge_px * 0.011);
    hdr += optics_halation_tint(optics_halation_energy(plasma_le, 1.2, 16.0) * hal_w, 0.28, 0.24, 0.03);

    // Left: AgX Punchy | Right: OpenDRT, silver grain, TPDF dither, sRGB, Jacobian swatch & split line.
    let disp = select(optics_opendrt(hdr, 100.0, 1.12), optics_agx_punchy(hdr, 1.30), uv.x < 0.0);
    let luma = clamp(dot(disp, vec3f(0.2126, 0.7152, 0.0722)), 0.0, 1.0);
    let grain = optics_silver_grain(px.xy, dims, 7u, luma, 0.022, 1.4, 0.18);
    let dither = optics_tpdf_dither(px.xy, 13u);
    var out_rgb = clamp(optics_srgb_encode(max(disp + grain, vec3f(0.0))) + vec3f(dither), vec3f(0.0), vec3f(1.0));
    let jac = lut_jac_display_norm(hdr, 1.0, vec4f(0.85, 0.12, 0.0, 0.0));
    out_rgb = mix(out_rgb, vec3f(clamp(jac, 0.0, 1.0)), step(px.x, 32.0) * step(px.y, 16.0) * 0.85);
    out_rgb = mix(out_rgb, vec3f(0.35), step(abs(px.x - 0.5 * dims.x), 0.75) * 0.5);
    return vec4f(out_rgb, 1.0);
}
