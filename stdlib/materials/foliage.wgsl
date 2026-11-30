// Fragment adapter for two-sided sheet or lock UVs. u crosses the blade,
// v runs root to tip. Bind COLOR to foliage_chlorophyll_color and SHADE to
// foliage_shade in draw(). Volume callbacks can call both Loft functions directly.
struct FrondSurface { albedo: vec3f, thickness: f32, wetness: f32 }

fn frond_surface(uv: vec2f, variation: f32, moisture: f32) -> FrondSurface {
    let across = abs(2.0 * uv.x - 1.0);
    let vein = 1.0 - smoothstep(0.02, 0.16, across);
    let tip = smoothstep(0.68, 0.98, uv.y);
    let phase = dot(uv, vec2f(4.0, 13.0)) + variation;
    // Fade unresolved beads to their mean coverage as the blade recedes.
    let beads = mix(0.24, smoothstep(0.53, 0.91, cos(6.2831853 * phase)),
                    1.0 - smoothstep(0.18, 0.50, fwidth(phase)));
    let wetness = clamp(moisture, 0.0, 1.0) * max(vein, tip) * beads;
    let weathering = mix(0.45 * variation, variation, across);
    let albedo = {{COLOR}}(uv.y, weathering, moisture);
    let thickness = mix(0.0016, 0.00016, uv.y) + 0.00055 * vein;
    return FrondSurface(albedo, thickness, wetness);
}

fn frond_light(s: FrondSurface, n: vec3f, v: vec3f, l: vec3f, light: vec3f, sky: vec3f) -> vec3f {
    return {{SHADE}}(n, v, l, s.albedo, s.thickness, s.wetness, light, sky);
}
