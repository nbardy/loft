{{CORE}}
{{DAMASCUS}}

@group(1) @binding(0) var<storage,read_write> ContinuumBank: array<ContinuumRow>;
@group(1) @binding(1) var<storage,read> ContinuumStatus: array<ContinuumState>;
fn continuum_load(i: u32) -> ContinuumRow { return ContinuumBank[i]; }

@compute @workgroup_size(64) fn deposit(@builtin(global_invocation_id) id: vec3u,
                                       @builtin(num_workgroups) groups: vec3u) {
    if ContinuumStatus[0].dirty == 0u { return; }
    let inputs = {{INPUTS}}();
    let etch_val = clamp(bitcast<f32>(inputs.p0), 0.0, 1.0);
    let pattern_id = u32(clamp(floor(bitcast<f32>(inputs.p1) + 0.5), 0.0, 2.0));
    let base_rough = clamp(bitcast<f32>(inputs.p2), 0.12, 0.42);
    let gain = bitcast<f32>(inputs.gain_bits);
    let pitch_m = bitcast<f32>(inputs.pitch0_bits);
    for (var i = id.x; i < 65536u; i += groups.x * 64u) {
        let xy = vec2u(i & 255u, i >> 8u);
        let uv = (vec2f(xy) + 0.5) / 256.0;
        let fresh = continuum_damascus_donor(uv, inputs.seed, etch_val, pattern_id, base_rough, pitch_m, false);
        let tarnished = continuum_damascus_donor(uv, inputs.seed, etch_val, pattern_id, base_rough, pitch_m, true);
        ContinuumBank[i] = continuum_pack_texel(fresh, gain);
        ContinuumBank[continuum_level_offset(1u, 0u) + i] = continuum_pack_texel(tarnished, gain);
    }
}
