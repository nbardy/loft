{{CORE}}
{{ICE}}

@group(1) @binding(0) var<storage,read_write> ContinuumBank: array<ContinuumRow>;
@group(1) @binding(1) var<storage,read> ContinuumStatus: array<ContinuumState>;
fn continuum_load(i: u32) -> ContinuumRow { return ContinuumBank[i]; }

@compute @workgroup_size(64) fn deposit(@builtin(global_invocation_id) id: vec3u,
                                       @builtin(num_workgroups) groups: vec3u) {
    if ContinuumStatus[0].dirty == 0u { return; }
    let inputs = {{INPUTS}}();
    let strata_strength = bitcast<f32>(inputs.p0);
    let seed = inputs.seed;
    // Populate bank 0 (intact glacial ice) and bank 1 (fractured/frosted ice) at 256x256.
    for (var i = id.x; i < 131072u; i += groups.x * 64u) {
        let bank = i >> 16u;
        let idx = i & 65535u;
        let xy = vec2f(f32(idx & 255u), f32(idx >> 8u)) + 0.5;
        let p_m = xy * ICE_DONOR_PITCH_M;
        let texel = continuum_ice_donor(p_m, bank, seed, strata_strength);
        ContinuumBank[continuum_level_offset(bank, 0u) + idx] = continuum_pack_texel(texel, ICE_ALBEDO_GAIN);
    }
}
