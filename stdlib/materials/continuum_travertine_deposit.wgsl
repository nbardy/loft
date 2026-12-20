{{CORE}}
{{TRAVERTINE}}

@group(1) @binding(0) var<storage,read_write> ContinuumBank: array<ContinuumRow>;
@group(1) @binding(1) var<storage,read> ContinuumStatus: array<ContinuumState>;
fn continuum_load(i: u32) -> ContinuumRow { return ContinuumBank[i]; }

// Populate level 0 of both 256x256 periodic travertine donors:
//   Bank 0: intact quarry-split banded porous Roman travertine (sharp vug rims, higher roughness)
//   Bank 1: weathered / water-worn travertine (rounded dissolved rims, smoother dense ridges, sinter patina)
@compute @workgroup_size(64) fn deposit(@builtin(global_invocation_id) id: vec3u,
                                       @builtin(num_workgroups) groups: vec3u) {
    if ContinuumStatus[0].dirty == 0u { return; }
    let inputs = {{INPUTS}}();
    let gain = bitcast<f32>(inputs.gain_bits);
    let pitch_m = bitcast<f32>(inputs.pitch0_bits);
    let pore_density = bitcast<f32>(inputs.p0);
    let band_contrast = bitcast<f32>(inputs.p1);
    let weathering = bitcast<f32>(inputs.p2);
    let span_m = 256.0 * pitch_m;
    let bank1_offset = continuum_level_offset(1u, 0u);
    for (var i = id.x; i < 65536u; i += groups.x * 64u) {
        let xy = vec2u(i & 255u, i >> 8u);
        let uv = (vec2f(xy) + 0.5) / 256.0;
        let intact = continuum_travertine_donor(uv, inputs.seed, pore_density, band_contrast, 0.0, span_m);
        let worn = continuum_travertine_donor(uv, inputs.seed, pore_density, band_contrast, clamp(0.42 + 0.58 * weathering, 0.35, 1.0), span_m);
        ContinuumBank[i] = continuum_pack_texel(intact, gain);
        ContinuumBank[bank1_offset + i] = continuum_pack_texel(worn, gain);
    }
}
