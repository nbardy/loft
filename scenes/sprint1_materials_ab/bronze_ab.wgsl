{{CORE}}
@group(1) @binding(0) var<storage,read> ContinuumBank: array<ContinuumRow>;
@group(1) @binding(1) var<storage,read> ContinuumStatus: array<ContinuumState>;
fn continuum_load(index: u32) -> ContinuumRow { return ContinuumBank[index]; }
{{BRONZE}}

@vertex fn vs_main(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    let p = vec2f(f32((i << 1u) & 2u), f32(i & 2u));
    return vec4f(p * 2.0 - 1.0, 0.0, 1.0);
}

fn shade_bronze_studio(p_m: vec3f, n_ws: vec3f, v_ws: vec3f, fp: MaterialFootprint,
                       edge_wear: f32, shelter: f32, aniso_dir: vec3f, plate_id: u32) -> vec3f {
    let ctl = {{CONTROLS}}();
    let s = continuum_bronze_surface(p_m, n_ws, fp, ctl, edge_wear, shelter, aniso_dir, plate_id);
    let key_l = normalize(vec3f(-0.48, 0.62, 0.62));
    let rim_l = normalize(vec3f(0.76, 0.24, -0.60));
    let fill_l = normalize(vec3f(0.42, 0.22, 0.88));
    let rake_l = normalize(vec3f(-0.88, 0.16, 0.44));

    var col = continuum_bronze_shade(s.normal, v_ws, key_l, vec3f(3.2, 2.95, 2.65), s);
    col += continuum_bronze_shade(s.normal, v_ws, rim_l, vec3f(2.4, 2.8, 3.4), s);
    col += continuum_bronze_shade(s.normal, v_ws, fill_l, vec3f(0.85, 0.92, 1.02), s);
    col += continuum_bronze_shade(s.normal, v_ws, rake_l, vec3f(1.45, 1.25, 1.00), s);
    // Subtle calibrated hemisphere ambient (proportional to surface reflectance)
    let up = 0.5 + 0.5 * s.normal.y;
    let amb = mix(vec3f(0.06, 0.055, 0.05), vec3f(0.16, 0.18, 0.21), up);
    col += (s.albedo + s.f0 * 0.22) * amb * s.ao_micro;
    return col;
}

@fragment fn fs_main(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let size = vec2f(frame.size.xy);
    let uv = px.xy / size;
    // Neutral studio backdrop
    var col = mix(vec3f(0.025, 0.028, 0.034), vec3f(0.055, 0.060, 0.068), 1.0 - uv.y);

    // Split frame: Left = 3D brushed patinated sphere; Right = 3-zone material plaque (rubbed / cuprite / verdigris)
    if uv.x < 0.52 {
        let local = (px.xy - vec2f(size.x * 0.26, size.y * 0.50)) / (size.y * 0.40);
        let r2 = dot(local, local);
        if r2 < 1.0 {
            let n = vec3f(local.x, -local.y, sqrt(1.0 - r2));
            let p_m = n * 0.14;
            let v = vec3f(0.0, 0.0, 1.0);
            let fp_w = 0.28 / (size.y * 0.40);
            let fp = continuum_fp_from_cone(fp_w, n, v);
            // Exposed rim on upper-left, cuprite belt across middle, sheltered verdigris bottom-right
            let edge_wear = saturate(smoothstep(0.15, 0.85, n.y * 0.65 - n.x * 0.45 + 0.35));
            let shelter = saturate(smoothstep(-0.1, 0.85, -n.y * 0.70 + n.x * 0.40 + 0.15));
            // Concentric lathe brushing tangent around Y axis
            let aniso = normalize(vec3f(-n.z, 0.0, n.x) + vec3f(1e-4, 0.0, 0.0));
            col = shade_bronze_studio(p_m, n, v, fp, edge_wear, shelter, aniso, 1u);
        }
    } else {
        // Right side: curved cylindrical plaque showing clear horizontal brushing + 3 oxidation regimes
        let q = vec2f((uv.x - 0.56) / 0.40, (uv.y - 0.10) / 0.80);
        if q.x >= 0.0 && q.x <= 1.0 && q.y >= 0.0 && q.y <= 1.0 {
            let theta = (q.x - 0.5) * 1.15;
            let n = vec3f(sin(theta), 0.0, cos(theta));
            let p_m = vec3f(q.x * 0.24, (1.0 - q.y) * 0.32, 0.02 * cos(theta));
            let v = vec3f(0.0, 0.0, 1.0);
            let fp = continuum_fp_from_cone(0.00055, n, v);
            // Top third: rubbed brushed bronze; Middle third: pure cuprite tarnish; Bottom third: verdigris + salt
            var edge_wear = 0.0;
            var shelter = 0.0;
            if q.y < 0.33 {
                edge_wear = 0.95;
                shelter = 0.02;
            } else if q.y < 0.66 {
                edge_wear = 0.08;
                shelter = 0.12;
            } else {
                edge_wear = 0.02;
                shelter = 0.95;
            }
            let aniso = normalize(vec3f(cos(theta), 0.0, -sin(theta)));
            col = shade_bronze_studio(p_m, n, v, fp, edge_wear, shelter, aniso, 2u);
            // Hairline band separators
            if abs(q.y - 0.33) < 0.004 || abs(q.y - 0.66) < 0.004 {
                col = vec3f(0.02);
            }
        }
    }
    return vec4f({{DISPLAY}}(col), 1.0);
}
