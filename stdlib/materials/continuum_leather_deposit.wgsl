{{CORE}}
{{LEATHER}}

@group(1) @binding(0) var<storage,read_write> ContinuumBank: array<ContinuumRow>;
@group(1) @binding(1) var<storage,read> ContinuumStatus: array<ContinuumState>;
fn continuum_load(i: u32) -> ContinuumRow { return ContinuumBank[i]; }

@compute @workgroup_size(64) fn deposit(@builtin(global_invocation_id) id: vec3u,
                                       @builtin(num_workgroups) groups: vec3u) {
    if ContinuumStatus[0].dirty == 0u { return; }
    let inputs = {{INPUTS}}();
    let kind = u32(bitcast<f32>(inputs.p0));
    let gain = bitcast<f32>(inputs.gain_bits);
    let pitch_m = bitcast<f32>(inputs.pitch0_bits);
    let recipe = leather_recipe(kind);
    let span_m = pitch_m * 256.0;
    for (var i = id.x; i < 65536u; i += groups.x * 64u) {
        let uv = (vec2f(vec2u(i & 255u, i >> 8u)) + 0.5) / 256.0;
        let intact = continuum_leather_donor(uv, span_m, kind, inputs.seed, recipe);
        ContinuumBank[i] = continuum_pack_texel(intact, gain);
        ContinuumBank[continuum_level_offset(1u, 0u) + i] = continuum_pack_texel(
            continuum_leather_compress(intact, recipe), gain);
    }
}
