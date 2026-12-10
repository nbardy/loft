{{SHADOW_PCF}}
{{STOCK_SHADOW}}

@group(2) @binding(0) var hdr_tex: texture_2d<f32>;
@group(2) @binding(1) var vis_tex: texture_2d<u32>;
@group(2) @binding(2) var StageHdr: texture_2d<f32>;

@vertex
fn fullscreen(@builtin(vertex_index) vertex: u32) -> @builtin(position) vec4f {
    let triangle = array(vec2f(-1, -1), vec2f(3, -1), vec2f(-1, 3));
    return vec4f(triangle[vertex], 0, 1);
}

fn cove_height(radius: f32) -> f32 {
    return 13.5 * smoothstep(13.0, 43.0, radius);
}

fn cove_range(eye: vec3f, ray: vec3f) -> f32 {
    var lo = 0.0;
    var hi = 56.0;
    for (var step = 0u; step < 15u; step++) {
        let distance = 0.5 * (lo + hi);
        let p = eye + distance * ray;
        if p.y > cove_height(length(p.xz)) {
            lo = distance;
        } else {
            hi = distance;
        }
    }
    return 0.5 * (lo + hi);
}

fn cove_radiance(p: vec3f, ray: vec3f, sun: vec3f, pixel: vec2f) -> vec3f {
    let r = length(p.xz);
    let u = clamp((r - 13.0) / 30.0, 0.0, 1.0);
    let slope = (13.5 / 30.0) * 6.0 * u * (1.0 - u);
    let n = normalize(vec3f(-slope * p.x / max(r, 0.01), 1, -slope * p.z / max(r, 0.01)));
    let shadow = vol_shadow_map_pcf(p, n, sun, 0.008, pixel, f32({{SHADOW_RADIUS}}));
    let proximity = 1.0 - smoothstep(4.5, 9.5, r);
    let weight = mix(1.0, mix(0.52, 1.0, shadow), proximity);
    let ground = vec3f(0.050, 0.054, 0.061);
    let key = vec3f(2.57, 2.14, 1.70) * (max(dot(n, sun), 0.0) * weight * {{KEY_GAIN}}());
    let ambient = vec3f(0.68, 0.80, 0.93);
    let lambert = ground * (key + ambient) * 0.318309886;
    let air = {{SKY}}(ray, sun) * vec3f(0.73, 0.68, 0.64);
    return mix(lambert, air, smoothstep(8.0, 34.0, r));
}

fn surface_offset(pixel: vec2i, id: u32, depth: f32, p: vec3f) -> vec4f {
    let size = vec2i(textureDimensions(vis_tex));
    if any(pixel < vec2i(0)) || any(pixel >= size) {
        return vec4f(0);
    }
    let other = textureLoad(vis_tex, pixel, 0).xy;
    let range = bitcast<f32>(other.y);
    if other.x != id || abs(range - depth) > 0.18 {
        return vec4f(0);
    }
    return vec4f(frame.eye.xyz + loft_ray(vec2f(pixel) + 0.5) * range - p, 1.0);
}

fn tangent_direction(px: vec2i, axis: vec2i, id: u32, depth: f32, p: vec3f) -> vec4f {
    let ahead = surface_offset(px + axis, id, depth, p);
    let behind = surface_offset(px - axis, id, depth, p);
    return select(-behind, ahead,
        ahead.w > 0.0 && (behind.w == 0.0 || dot(ahead.xyz, ahead.xyz) < dot(behind.xyz, behind.xyz)));
}

fn traced_shadow(hdr: vec3f, hit: vec2u, ray: vec3f, range: f32, sun: vec3f, pixel: vec2f) -> vec3f {
    let p = frame.eye.xyz + range * ray;
    let px = vec2i(pixel);
    let dx = tangent_direction(px, vec2i(1, 0), hit.x, range, p);
    let dy = tangent_direction(px, vec2i(0, 1), hit.x, range, p);
    let cross_normal = cross(dx.xyz, dy.xyz);
    if dx.w == 0.0 || dy.w == 0.0 || dot(cross_normal, cross_normal) < 1e-14 {
        return hdr;
    }
    let n = normalize(cross_normal) * select(-1.0, 1.0, dot(cross_normal, -ray) >= 0.0);
    let cosine = dot(n, sun);
    if cosine <= 0.06 {
        return hdr;
    }
    // Retain the contact/AO result. The ratio only adjusts the estimated
    // direct-light share between the stock receiver and the shared 16 taps.
    let initial = loft_shadow(p, n, vec2u(px));
    let filtered = vol_shadow_map_pcf(p, n, sun, 0.008, pixel, f32({{SHADOW_RADIUS}}));
    let fraction = 0.72 * smoothstep(0.06, 0.81, cosine);
    let ratio = mix(1.0, filtered, fraction) / mix(1.0, initial, fraction);
    return hdr * clamp(ratio, 0.79, 1.19);
}

fn bank_radiance(under: vec3f, ray: vec3f, end: f32, sun: vec3f) -> vec3f {
    let eye = frame.eye.xyz;
    // A clear foreground leaves coat and metal highlights at their true values.
    let start = length(eye - vec3f(0.71, 1.37, 0.02)) + 0.9;
    let ds = max(end - start, 0.0) / 8.0;
    var optical_depth = 0.0010 * end;
    for (var i = 0u; i < 8u; i++) {
        let p = eye + ray * (start + (f32(i) + 0.5) * ds);
        let height = exp(-0.75 * max(p.y, 0.0));
        let wind = 0.73 + 0.27 * sin(0.38 * p.x + 0.43 * p.z + 0.64 * sin(0.27 * p.x));
        let far_mask = smoothstep(2.0, 9.0, length(vec2f(0.55 * p.x, p.z)));
        optical_depth += ds * 0.058 * height * wind * far_mask;
    }
    let transmission = exp(-optical_depth * {{AIR}}());
    let forward = smoothstep(0.1, 0.9, dot(ray, sun));
    let scatter = vec3f(0.040, 0.058, 0.077) + vec3f(0.016, 0.012, 0.008) * forward;
    return mix(scatter, under, transmission);
}

@fragment
fn shade_cove(@builtin(position) pixel: vec4f) -> @location(0) vec4f {
    let xy = vec2i(pixel.xy);
    let rgba = textureLoad(hdr_tex, xy, 0);
    if {{AOV_MODE}}u != 0u {
        return rgba;
    }
    let hit = textureLoad(vis_tex, xy, 0).xy;
    let ray = loft_ray(pixel.xy);
    let sun = normalize(frame.sun.xyz);
    var range = bitcast<f32>(hit.y);
    var color = rgba.rgb;
    // The cove's Surface stores UVs. Its receiver occupies the final kind slot.
    if hit.x == LOFT_EMPTY {
        range = 51.0;
        color = {{SKY}}(ray, sun);
    } else if hit.x >> 24u == {{RECEIVER_SLOT}}u {
        range = cove_range(frame.eye.xyz, ray);
        color = cove_radiance(frame.eye.xyz + range * ray, ray, sun, pixel.xy);
    } else if range > 0.0 && range < 70.0 {
        if hit.x >> 24u < {{RECEIVER_SLOT}}u {
            color = traced_shadow(color, hit, ray, range, sun, pixel.xy);
        }
    } else {
        range = 16.0;
    }
    return vec4f(bank_radiance(color, ray, range, sun), 1.0);
}

@fragment
fn resolve_cove(@builtin(position) pixel: vec4f) -> @location(0) vec4f {
    return textureLoad(StageHdr, vec2i(pixel.xy), 0);
}
