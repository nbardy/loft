// SPDX-License-Identifier: Apache-2.0
// STORMWALL's air and lens. `atmos` lays the fireball, the shock dust and the
// height fog with its light halos over the opaque frame. `lens` adds depth of
// field, rain and the exposure kicks, and hands scene-linear HDR to the bloom.
{{ROWS}}
{{FIELD}}

@group(1) @binding(0) var CrowdHdr: texture_2d<f32>;
@group(1) @binding(1) var CrowdDepth: texture_depth_2d;
@group(1) @binding(2) var StormLit: texture_2d<f32>;
@group(1) @binding(3) var<storage, read> CurrentAudio: array<vec4f>;

@vertex fn screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1, -1), vec2f(3, -1), vec2f(-1, 3))[i], 0, 1);
}

// Forward distance of the opaque surface, or a negative value for sky.
fn sw_scene_z(px: vec2i) -> f32 {
    let d = textureLoad(CrowdDepth, clamp(px, vec2i(0), vec2i(frame.size.xy) - 1), 0);
    if d > 0.99999 { return -1.0; }
    return CROWD_NEAR * CROWD_FAR / (CROWD_FAR - d * (CROWD_FAR - CROWD_NEAR));
}

// In-scatter from a point light along a ray through fog: the closed-form
// integral of 1/d^2, weighted by the fog density where the ray passes closest.
fn sw_halo(ro: vec3f, rd: vec3f, len: f32, at: vec3f, power: vec3f) -> vec3f {
    let q = at - ro;
    let b = dot(q, rd);
    let h = sqrt(max(dot(q, q) - b * b, 0.25));
    let nearest = ro.y + rd.y * clamp(b, 0.0, len);
    let density = SW_FOG_SIGMA * exp(-max(nearest, 0.0) / SW_FOG_H);
    return power * density * 0.08 * (atan((len - b) / h) + atan(b / h)) / h;
}

// Blackbody-like ramp: dull red, orange, white-hot.
fn sw_fire(heat: f32) -> vec3f {
    return vec3f(1.0, 0.22, 0.03) * 40.0 * smoothstep(0.10, 0.45, heat)
         + vec3f(1.0, 0.55, 0.15) * 120.0 * smoothstep(0.40, 0.80, heat)
         + vec3f(1.0, 0.95, 0.85) * 400.0 * smoothstep(0.75, 1.10, heat);
}

// The fireball: 33 m radius 0.4 s after the blast, cooling into a rising smoke
// column. Returns emitted radiance and the transmittance of what lies behind.
fn sw_fireball(ro: vec3f, rd: vec3f, len: f32, t: f32) -> vec4f {
    let a = sw_blast_age(t);
    if a < 0.0 { return vec4f(0, 0, 0, 1); }
    let c = vec3f(60.0, 14.0 + 9.0 * a, -4.0 + 1.5 * a);
    let radius = 35.0 * (1.0 - exp(-a / 0.14)) + 6.0 * a;
    let oc = ro - c;
    let b = dot(oc, rd);
    let disc = b * b - dot(oc, oc) + crowd_sq(radius * 1.35 + 4.0);
    if disc < 0.0 { return vec4f(0, 0, 0, 1); }
    let s0 = max(-b - sqrt(disc), 0.0);
    let s1 = min(-b + sqrt(disc), len);
    if s1 <= s0 { return vec4f(0, 0, 0, 1); }
    let ds = (s1 - s0) / 40.0;
    var light = vec3f(0);
    var trans = 1.0;
    for (var i = 0; i < 40 && trans > 0.01; i++) {
        let p = ro + rd * (s0 + (f32(i) + 0.5) * ds);
        let turbulence = crowd_fbm3(p * 0.07 + vec3f(0.0, -0.6 * a, 0.2 * a));
        let shell = length((p - c) * vec3f(1.0, 0.85, 1.0)) + (turbulence - 0.5) * 0.55 * radius;
        let density = 1.0 - smoothstep(0.6 * radius, radius, shell);
        if density <= 0.0 { continue; }
        let heat = saturate(1.0 - shell / radius) * 1.4 * exp(-a / 0.9) + 0.6 * exp(-a / 0.25) * density;
        // Smoke thickens as the fire cools.
        let sigma = 0.11 * density * (0.35 + smoothstep(0.3, 2.0, a));
        let step_trans = exp(-sigma * ds);
        light += trans * (sw_fire(heat) * density * 0.004 * ds + vec3f(0.020, 0.018, 0.017) * (1.0 - step_trans));
        trans *= step_trans;
    }
    return vec4f(light, trans);
}

// The ground dust ring leaves the breach at 150 m/s and crosses the duel,
// 152 m away, one second later. Dust hangs behind the front.
fn sw_dust(ro: vec3f, rd: vec3f, len: f32, t: f32) -> vec4f {
    let a = sw_blast_age(t);
    if a < 0.0 || a > 4.0 || abs(rd.y) < 1e-4 { return vec4f(0, 0, 0, 1); }
    let ya = -ro.y / rd.y;
    let yb = (7.0 - ro.y) / rd.y;
    let s0 = max(min(ya, yb), 0.0);
    let s1 = min(max(ya, yb), len);
    if s1 <= s0 { return vec4f(0, 0, 0, 1); }
    let ds = (s1 - s0) / 10.0;
    let ring = 150.0 * a;
    let glow = sw_blast_color(t) * sw_blast_power(t);
    var light = vec3f(0);
    var trans = 1.0;
    for (var i = 0; i < 10; i++) {
        let p = ro + rd * (s0 + (f32(i) + 0.5) * ds);
        let r = distance(p.xz, SW_BREACH.xz);
        let front = exp(-crowd_sq((r - ring) / (5.0 + 6.0 * a))) * exp(-a / 1.6) * 0.10;
        let hang = 0.015 * (1.0 - smoothstep(ring - 40.0, ring, r)) * exp(-a / 2.5);
        let sigma = (front + hang) * (1.0 - p.y / 7.0) * (0.5 + crowd_noise2(p.xz * 0.08));
        let step_trans = exp(-sigma * ds);
        let lit = vec3f(0.05, 0.055, 0.065) + glow / (crowd_sq(r) + 400.0) * 0.25;
        light += trans * (1.0 - step_trans) * vec3f(0.32, 0.27, 0.21) * lit * 3.0;
        trans *= step_trans;
    }
    return vec4f(light, trans);
}

@fragment fn atmos(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let V = crowd_view();
    let t = crowd_time();
    let ray = crowd_ray_ndc(V, crowd_ndc(px.xy));
    let rd = normalize(ray);
    let z = sw_scene_z(vec2i(px.xy));
    let len = select(z * length(ray), 3000.0, z < 0.0);
    var color = textureLoad(CrowdHdr, vec2i(px.xy), 0).rgb;

    let dust = sw_dust(V.eye, rd, len, t);
    color = color * dust.w + dust.rgb;
    let fire = sw_fireball(V.eye, rd, len, t);
    color = color * fire.w + fire.rgb;

    // Fog lit by the sky and, for three frames, by the bolt behind it.
    let trans = exp(-sw_fog_depth(V.eye, rd, len));
    let bolt = sw_lightning(t);
    let fog = vec3f(0.050, 0.060, 0.075) + vec3f(1.2, 1.4, 1.7) * bolt * (0.4 + 0.6 * crowd_sq(saturate(dot(rd, SW_BOLT_DIR))));
    color = color * trans + fog * (1.0 - trans);
    // Every fixed light throws a halo, the blast the widest.
    for (var i = 0; i < SW_LIGHTS; i++) {
        let light = sw_light(i, t);
        color += sw_halo(V.eye, rd, len, light.pos, light.power);
    }
    let power = sw_blast_power(t);
    if power > 0.0 { color += sw_halo(V.eye, rd, len, sw_blast_pos(t), sw_blast_color(t) * power); }
    return vec4f(color, 1.0);
}

// Diagonal streaks in three parallax layers, leaning east with the west wind.
fn sw_rain(px: vec2f, t: f32, lean: f32) -> f32 {
    let uv = (px - 0.5 * vec2f(frame.size.xy)) / f32(frame.size.y);
    let fall = normalize(vec2f(lean, 1.0));
    let across = dot(uv, vec2f(fall.y, -fall.x));
    let along = dot(uv, fall);
    var sum = 0.0;
    for (var i = 0u; i < 3u; i++) {
        let columns = array(26.0, 48.0, 85.0)[i];
        let speed = array(2.6, 1.9, 1.3)[i];
        let column = floor(across * columns);
        let h = crowd_hash(bitcast<u32>(i32(column)) + 977u * i);
        let h1 = crowd_unit(h);
        let h2 = crowd_unit(crowd_hash(h + 1u));
        let cycle = fract((along - speed * (0.8 + 0.4 * h1) * t) * (0.9 + 0.6 * h1) + 17.0 * h1);
        let line = 1.0 - smoothstep(0.0, 0.06, abs(fract(across * columns) - 0.5 - 0.6 * (h2 - 0.5)));
        sum += line * (1.0 - smoothstep(0.0, 0.30, cycle)) * array(0.55, 0.35, 0.22)[i] * f32(h2 > 0.35);
    }
    return sum;
}

// Circle of confusion radius in pixels for a thin lens focused at lens.x.
fn sw_coc(z: f32, lens: vec3f) -> f32 {
    let depth = select(z, 4000.0, z < 0.0);
    let on_gate = lens.y * lens.y / (lens.z * max(lens.x - lens.y, 0.01)) * abs(depth - lens.x) / depth;
    return min(0.5 * on_gate * f32(frame.size.y) / 0.02025, 14.0 * f32(frame.size.y) / 720.0);
}

@fragment fn lens(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let V = crowd_view();
    let t = crowd_time();
    let max_px = vec2i(frame.size.xy) - 1;
    // Live 60 Hz CurrentAudio[0] (rumble, peak, impact_shock, hf_crackle) drives subtle
    // shockwave camera micro-tremor & blast luminance pulse locked to the 3D spatial audio.
    let aud = CurrentAudio[0];
    let shake_amp = clamp(2.4 * aud.z + 1.1 * aud.x, 0.0, 3.5) * (f32(frame.size.y) / 720.0);
    let shake_px = vec2i(round(vec2f(sin(t * 97.0 + 0.6), cos(t * 83.0 - 0.4)) * shake_amp));
    let at = clamp(vec2i(px.xy) + shake_px, vec2i(0), max_px);
    let optics = sw_lens(t);
    var color = textureLoad(StormLit, at, 0).rgb;
    // f/2 at 85 mm blurs the background by 15 px at 720p. Past 5 s the disc is under a pixel.
    let far_coc = sw_coc(-1.0, optics);
    if far_coc > 0.75 {
        let own_z = sw_scene_z(at);
        let own = sw_coc(own_z, optics);
        let own_depth = select(own_z, 4000.0, own_z < 0.0);
        var sum = color;
        var weight = 1.0;
        for (var i = 0; i < 28; i++) {
            let r = sqrt((f32(i) + 0.5) / 28.0) * far_coc;
            let angle = 2.3999632 * f32(i);
            let q = at + vec2i(round(vec2f(cos(angle), sin(angle)) * r));
            let tap = clamp(q, vec2i(0), vec2i(frame.size.xy) - 1);
            // A tap in front spreads by its own disc. A tap behind cannot spread over
            // a sharper surface in front of it, so it is held to this pixel's disc.
            let tap_z = sw_scene_z(tap);
            let tap_coc = sw_coc(tap_z, optics);
            let behind = select(tap_z, 4000.0, tap_z < 0.0) > own_depth;
            let w = smoothstep(r - 1.0, r + 1.0, select(tap_coc, min(tap_coc, own), behind));
            sum += textureLoad(StormLit, tap, 0).rgb * w;
            weight += w;
        }
        color = sum / weight;
    }

    let power = sw_blast_power(t);
    let to_blast = sw_blast_pos(t) - V.eye;
    let rain_light = vec3f(0.10, 0.12, 0.15) + vec3f(2.0, 2.3, 2.8) * sw_lightning(t)
                   + sw_blast_color(t) * min(power / (dot(to_blast, to_blast) + 400.0), 3.0) * 0.4;
    color += rain_light * sw_rain(px.xy, t, 0.268 * V.right.x);

    // One frame of exposure kick at each blade contact, two frames of white at the blast.
    var exposure = 1.0;
    for (var k = 0; k < 3; k++) {
        if floor((t - (0.4 + 0.8 * f32(k)) + SW_EPS) * 60.0) == 0.0 { exposure = 1.7; }
    }
    let flash = floor(sw_blast_age(t) * 60.0);
    if flash == 0.0 || flash == 1.0 { exposure = 16.0; }
    exposure *= 1.0 + clamp(0.14 * aud.z + 0.06 * aud.x, 0.0, 0.35);
    let uv = px.xy / vec2f(frame.size.xy) - 0.5;
    return vec4f(color * exposure * (1.0 - 0.35 * dot(uv, uv)), 1.0);
}
