{{CORE}}
{{OBSERVATION_TYPE}}
@group(1) @binding(0) var<storage,read> ContinuumBank: array<ContinuumRow>;
@group(1) @binding(1) var<storage,read> ContinuumStatus: array<ContinuumState>;
fn continuum_load(index: u32) -> ContinuumRow { return ContinuumBank[index]; }
{{LATTICE_SRC}}
{{GRAD}}
{{SPECTRA}}
{{FILTER}}
{{ATOMS}}
{{DFG}}
{{PBR}}
{{SURFACE}}
{{STUDY}}
{{OBSERVATION}}
{{MATERIAL}}

@vertex fn vs_main(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    let p = vec2f(f32((i << 1u) & 2u), f32(i & 2u));
    return vec4f(p * 2.0 - 1.0, 0.0, 1.0);
}

@fragment fn fs_main(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let size = vec2f(frame.size.xy);
    let uv = px.xy / size;
    // 4-panel zoom strip: 0.024 m, 0.24 m, 2.4 m, 18.0 m slab width
    let panel = min(u32(floor(uv.x * 4.0)), 3u);
    let local_x = fract(uv.x * 4.0);
    if local_x < 0.008 || local_x > 0.992 || uv.y < 0.015 || uv.y > 0.985 {
        return vec4f(0.03, 0.03, 0.035, 1.0);
    }
    let widths = array<f32, 4>(0.024, 0.24, 2.4, 18.0);
    let w_m = widths[panel];
    let panel_px = size.x * 0.25;
    let dx_m = w_m / panel_px;
    let aspect = size.y / panel_px;
    // Anchored at same world center (0.28, 0.14, 0.0) across all 4 zoom scales
    let p_m = vec3f(0.28 + (local_x - 0.5) * w_m, 0.14 + (0.5 - uv.y) * w_m * aspect, 0.0);
    let ng = vec3f(0.0, 0.0, 1.0);
    let fp = MaterialFootprint(vec3f(dx_m, 0.0, 0.0), vec3f(0.0, dx_m, 0.0), dx_m, dx_m);
    let s = continuum_granite_surface(p_m, ng, vec3f(0.0, -1.0, 0.0), fp, ContinuumStatus[0], {{EXPOSURE}}());

    let v = normalize(vec3f(0.18, 0.12, 0.976));
    let key_l = normalize(vec3f(-0.46, 0.58, 0.67));
    let fill_l = normalize(vec3f(0.62, 0.22, 0.75));
    let graze_l = normalize(vec3f(0.86, 0.34, 0.38));

    var col = continuum_granite_direct(s, v, key_l) * vec3f(3.0, 2.85, 2.65);
    col += continuum_granite_direct(s, v, fill_l) * vec3f(0.95, 1.02, 1.12);
    col += continuum_granite_direct(s, v, graze_l) * vec3f(1.35, 1.20, 1.05);
    col += s.albedo * vec3f(0.075, 0.080, 0.088);
    return vec4f({{DISPLAY}}(col), 1.0);
}
