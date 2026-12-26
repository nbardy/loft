//@import "../../stdlib/core/frame_uniform.wgsl" as cam
//@import "../../stdlib/materials/dermis.wgsl" as skin
//@import "./gnm_shared_scene.wgsl" as scene

// Unified AAA post-pass:
//   - MRT depth-gated 24-tap per-pixel rotated Burley SSS strictly on subsurface IRRADIANCE Plate
//     (multiplied by razor-sharp unblurred AlbedoPlate so freckles/pores/scars/iris/lips stay crisp)
//   - Exact linear depth decode from shared scene module (Review Items #11, #27)
//   - Crisp SpecPlate + wet CorneaLayer + premultiplied HDR K=8+Tail compute hair composite
//   - 3-rig studio backdrop (Studio Softbox / Raking 75 deg / Overcast Daylight)
//   - Exposure + subtle studio vignette + hue-preserving Khronos PBR Neutral tonemap (Review Item #29)

@group(1) @binding(0) var<storage, read> Lens: array<vec4f>;
@group(1) @binding(1) var<storage, read> Style: array<vec4f>;

@group(3) @binding(0) var Plate: texture_2d<f32>;        // subsurface IRRADIANCE + .w = sss_weight
@group(3) @binding(1) var SpecPlate: texture_2d<f32>;    // crisp specular + .w = sss_rad_scale
@group(3) @binding(2) var AlbedoPlate: texture_2d<f32>;  // crisp unblurred albedo
@group(3) @binding(3) var Z: texture_depth_2d;
@group(3) @binding(4) var CorneaLayer: texture_2d<f32>;
@group(3) @binding(5) var HairResolved: texture_2d<f32>;

@vertex fn screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0))[i], 0.0, 1.0);
}

@fragment fn clear() -> @location(0) vec4f {
    return vec4f(0.0);
}

fn pbr_neutral_tonemap(color: vec3f) -> vec3f {
    let start_compression = 0.8 - 0.04;
    let desaturation = 0.15;
    let x = min(color.r, min(color.g, color.b));
    let offset = select(0.04, x - 6.25 * x * x, x < 0.08);
    var c = color - vec3f(offset);
    let peak = max(c.r, max(c.g, c.b));
    if peak < start_compression { return max(c, vec3f(0.0)); }
    let d = 1.0 - start_compression;
    let new_peak = 1.0 - d * d / (peak + d - start_compression);
    c *= new_peak / max(peak, 1e-6);
    let g = 1.0 - 1.0 / (desaturation * (peak - new_peak) + 1.0);
    return clamp(mix(c, vec3f(new_peak), g), vec3f(0.0), vec3f(1.0));
}

fn studio_backdrop(uv: vec2f, rig_id: u32) -> vec3f {
    let d = uv - vec2f(0.50, 0.44);
    let r2 = dot(d * vec2f(1.15, 0.92), d * vec2f(1.15, 0.92));
    let glow = exp(-3.4 * r2);
    if rig_id == 1u {
        // Raking dramatic dark studio
        let side = exp(-4.0 * dot(uv - vec2f(0.24, 0.42), uv - vec2f(0.24, 0.42)));
        return mix(vec3f(0.010, 0.012, 0.016), vec3f(0.048, 0.052, 0.062), glow)
             + vec3f(0.022, 0.018, 0.014) * side;
    } else if rig_id == 2u {
        // Soft neutral overcast daylight studio
        let sky = mix(vec3f(0.14, 0.16, 0.19), vec3f(0.26, 0.30, 0.36), 1.0 - uv.y);
        return sky * (0.82 + 0.28 * glow);
    }
    // Rig 0: Warm balanced portrait studio with soft backlight halo
    let rim_halo = exp(-4.8 * dot(uv - vec2f(0.56, 0.40), uv - vec2f(0.56, 0.40)));
    return mix(vec3f(0.018, 0.022, 0.030), vec3f(0.078, 0.088, 0.106), glow)
         + vec3f(0.036, 0.028, 0.022) * rim_halo;
}

// Radial probability including the polar Jacobian. Integrate each annulus once.
fn burley_cdf(d: vec3f, r: f32) -> vec3f {
    let x = vec3f(-r) / d;
    return vec3f(1.0) - 0.25 * exp(x) - 0.75 * exp(x / 3.0);
}

@fragment fn expose(@builtin(position) xy: vec4f) -> @location(0) vec4f {
    let size_f = vec2f(cam::frame.size.xy);
    let uv = xy.xy / size_f;
    let at = vec2i(xy.xy);
    let z_c = textureLoad(Z, at, 0);
    let mode = Lens[0].w;
    let rig_id = u32(round(Style[2].w));

    var col: vec3f;
    if z_c >= 0.9999 {
        col = studio_backdrop(uv, rig_id);
    } else {
        let diff_plate = textureLoad(Plate, at, 0);
        let spec_plate = textureLoad(SpecPlate, at, 0);
        let albedo_c = textureLoad(AlbedoPlate, at, 0);
        var diffused_irrad = diff_plate.xyz;

        // Per-pixel rotated depth-gated 24-tap Burley SSS strictly on IRRADIANCE (Review Item #30)
        if diff_plate.w > 0.04 && mode < 0.5 {
            let sss_albedo = clamp(Style[8].rgb, vec3f(0.05), vec3f(0.95));
            let rad_scale = clamp(spec_plate.w, 0.40, 1.38);
            let sss_radius_mm = Style[9].rgb * rad_scale;
            let d_len = skin::diffusion_length(sss_radius_mm, sss_albedo);
            let z_center_mm = scene::linear_depth_mm(z_c);
            let px_per_mm = size_f.y / max(20.0 * Lens[0].z, 1.0);
            let rot_angle = scene::TAU * fract(52.9829189 * fract(dot(vec2f(at), vec2f(0.06711056, 0.00583715))));
            let d_safe = max(d_len, vec3f(1e-5));
            let r_c = 0.0775;
            let dr = 0.155;
            let w_center = burley_cdf(d_safe, r_c);
            var sum = w_center * diff_plate.xyz;
            var wsum = w_center;
            var cdf_lo = w_center;
            for (var j = 0; j < 24; j++) {
                let theta = rot_angle + f32(j) * 2.39996323;
                let r_hi = r_c + (f32(j) + 1.0) * dr;
                let radius_mm = r_c + (f32(j) + 0.5) * dr;
                let cdf_hi = burley_cdf(d_safe, r_hi);
                let w_bin = max(cdf_hi - cdf_lo, vec3f(0.0));
                cdf_lo = cdf_hi;
                let delta = vec2i(round(vec2f(cos(theta), sin(theta)) * radius_mm * px_per_mm));
                let tap = clamp(at + delta, vec2i(0), vec2i(cam::frame.size.xy) - vec2i(1));
                let tap_c = textureLoad(Plate, tap, 0);
                let tap_z_mm = scene::linear_depth_mm(textureLoad(Z, tap, 0));
                let dz_mm = abs(tap_z_mm - z_center_mm);
                let depth_gate = 1.0 - smoothstep(1.2, 4.8, dz_mm);
                let w = w_bin * smoothstep(0.02, 0.25, tap_c.w) * depth_gate;
                sum += w * tap_c.xyz;
                wsum += w;
            }
            let diffused = select(diff_plate.xyz, sum / max(wsum, vec3f(1e-6)), wsum > vec3f(1e-6));
            diffused_irrad = mix(diff_plate.xyz, diffused, clamp(diff_plate.w * Style[8].w, 0.0, 0.88));
        }

        // Multiply diffused irradiance by unblurred albedo so freckles, pores, scars, iris, and lips stay sharp
        let diff_col = diffused_irrad * albedo_c.rgb;

        // Recombine subsurface diffuse + razor-sharp epidermal specular/coat/peach-fuzz
        col = diff_col + spec_plate.xyz;

        // Composite dedicated wet refractive cornea clearcoat & tear meniscus
        if mode < 0.5 {
            let cornea = textureLoad(CorneaLayer, at, 0);
            col = col * (1.0 - clamp(cornea.a, 0.0, 0.85)) + cornea.rgb;
        }
    }

    // Premultiplied HDR K=8+Tail compute hair composite (depth-gated against Z)
    if mode < 0.5 && Lens[2].x > 0.5 {
        let hr = textureLoad(HairResolved, at, 0);
        col = hr.rgb + (1.0 - clamp(hr.a, 0.0, 1.0)) * col;
    }

    let exposure = max(Lens[1].w, 0.1);
    col *= exposure;
    let vign = max(0.72, 1.0 - 0.46 * dot(uv - 0.5, uv - 0.5));
    col *= vign;
    // Hue-preserving Khronos PBR Neutral tonemap (Review Item #29)
    col = pbr_neutral_tonemap(max(col, vec3f(0.0)));
    return vec4f(col, 1.0);
}
