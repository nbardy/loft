{{SKY_SRC}}
{{PLANET_SRC}}
{{CHIAROSCURO_SRC}}

@vertex fn screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0))[i], 0.0, 1.0);
}

@fragment fn orbital_fragment(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let dims = max(vec2f(frame.size.xy), vec2f(1.0));
    let uv = (px.xy / dims) * 2.0 - 1.0;
    let rd = normalize(vec3f(uv.x * (dims.x / dims.y) * 0.55, -uv.y * 0.55, 1.0));
    let pixel = 0.7 / dims.x;
    let sun_dir = normalize(vec3f(0.68, 0.34, 0.65));

    // 1. Night sky + hero point star + dust extinction query.
    var g = {{MILKY_WAY_FN}}();
    let g_alt = {{GALAXY_PRESET_FN}}(vec3f(0.087, -0.075, 0.993), vec3f(0.2765, 0.961, 0.0), 0.85, 3u);
    g.glare = 0.25;
    let dust_info = {{DUST_FN}}(rd, pixel, g_alt);
    let star_tint = {{BLACKBODY_FN}}(9500.0);
    let hero_star = {{POINT_STAR_FN}}(rd, pixel, normalize(vec3f(0.31, 0.12, 0.94)), -1.2, 9500.0);
    let space = ({{NIGHT_SKY_FN}}(rd, pixel, g) + hero_star) * {{EXPOSURE_FN}}()
              + {{CLOSING_BACKDROP_FN}}(rd, pixel) * 0.05
              + star_tint * 1e-6 * dust_info.x;

    // 2. Orbital planet: grid-free clouds, alpine snow, city lights, moonlit limb + green airglow.
    let planet_axis = normalize(vec3f(0.0, -0.78, 0.62));
    let planet_cos = 0.86;
    let radius = sqrt(max(1e-5, 1.0 - planet_cos * planet_cos));
    let mu = dot(rd, planet_axis);
    let limb = (mu - planet_cos) / radius;
    let t = mu - sqrt(max(0.0, (mu - planet_cos) * (mu + planet_cos)));
    let n = normalize(t * rd - planet_axis);
    let day = 0.18 + 0.82 * smoothstep(-0.36, 0.64, dot(n, sun_dir));

    var w = {{EARTH_WEATHER_FN}}();
    w.storm = normalize(vec3f(-0.25, 0.92, 0.29));
    w.time_s = frame.eye.w;
    let foot_m = max(1200.0, pixel * w.radius_m / max(dot(n, -rd), 0.06));
    let cl = {{CLOUD_COVER_FN}}(n, foot_m, w);
    let relief = {{ALPINE_FN}}(n, foot_m, w.radius_m, w.seed);
    let cloud_op = 1.0 - exp(-0.18 * cl.tau);
    let ground_albedo = mix(
        mix(vec3f(0.004, 0.011, 0.019), vec3f(0.015, 0.024, 0.022), relief.land),
        vec3f(0.11, 0.125, 0.145),
        relief.snow,
    );
    let cities = {{CITY_LIGHTS_FN}}(n, relief, cloud_op, foot_m, w.radius_m, 1.4);
    let terrain = {{CLOUDS_OVER_FN}}(ground_albedo, cities, n, -rd, foot_m, sun_dir, vec3f(1.2, 1.18, 1.15), w);
    var air = {{MOON_AIR_FN}}();
    if uv.x > 0.65 {
        air = {{DAY_AIR_FN}}();
    }
    var color = {{LIMB_AIRGLOW_FN}}(space, terrain, rd, sun_dir, limb, pixel, day, air);

    // 3. Orbital chiaroscuro lighting rig checks on a synthetic foreground test sphere.
    let rig = {{AAA_RIG_FN}}();
    let rig_p = {{POCKET_RIG_FN}}();
    let rig_b = {{BASE_RIG_FN}}();
    let p_hit = vec3f(uv.x * 0.4, uv.y * 0.4, 1.05);
    let pocket = {{POCKET_FN}}(p_hit, vec3f(0.35, 0.18, 1.05), vec3f(0.06, 0.08, 0.15), vec3f(0.12, 0.14, 0.26), rig.pocket_atten);
    let secondary_env = {{ENV_EARTHSHINE_FN}}(rd, planet_axis, color, rig);
    let tinted_env = {{ENV_TINTED_FN}}(rd, planet_axis, color, vec3f(0.012, 0.02, 0.03), vec3f(0.14, 0.11, 0.08), rig_p);
    let key_rad = {{SUN_RADIUS_FN}}(0.045, rig);
    let key_e = {{SUN_ENERGY_FN}}(vec3f(4.36, 4.67, 4.9), rig);
    let bar_sz = {{BAR_SIZE_FN}}(vec2f(0.027, 0.0056), rig);
    let pract_rad = {{PRACTICAL_RAD_FN}}(vec3f(34.0, 21.0, 10.0), rig);
    let rim_w = {{RIM_WIDTH_FN}}(rig);
    let bg = {{BOUNCE_GAIN_FN}}(false, 0.7, rig);
    let rg = {{RIM_GAIN_FN}}(true, 0.8, pocket, rig);
    let fg = {{FILL_GAIN_FN}}(false, 0.8, pocket, rig_b);
    let dg = {{DRIVE_GAIN_FN}}(false, rig);
    let balanced = {{BALANCE_FN}}(
        key_e * 0.02 * (key_rad / 0.045),
        vec3f(0.25, 0.35, 0.45) * rim_w,
        vec3f(0.15, 0.20, 0.25),
        secondary_env * 0.1 + tinted_env * 0.02,
        pract_rad * (bar_sz.x * bar_sz.y),
        true,
        0.75,
        pocket,
        rig,
    );
    // Keep all scalar diagnostics live in a tiny test inset at lower-left.
    let inset = step(uv.x, -0.75) * step(uv.y, -0.75);
    color = mix(color, balanced * (0.5 + 0.1 * (bg + rg + fg + dg)), inset);

    return vec4f({{DISPLAY}}(color), 1.0);
}
