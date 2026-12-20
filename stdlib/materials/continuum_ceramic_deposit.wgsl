{{CORE}}
{{CERAMIC}}

@group(1) @binding(0) var<storage,read_write> ContinuumBank: array<ContinuumRow>;
@group(1) @binding(1) var<storage,read> ContinuumStatus: array<ContinuumState>;
fn continuum_load(i: u32) -> ContinuumRow { return ContinuumBank[i]; }

@compute @workgroup_size(64) fn deposit(@builtin(global_invocation_id) id: vec3u,
                                       @builtin(num_workgroups) groups: vec3u) {
    if ContinuumStatus[0].dirty == 0u { return; }
    let inputs = {{INPUTS}}();
    let glaze_depth = bitcast<f32>(inputs.p0);
    let crackle = bitcast<f32>(inputs.p1);
    let seed = inputs.seed;
    for (var i = id.x; i < 65536u; i += groups.x * 64u) {
        let uv = (vec2f(vec2u(i & 255u, i >> 8u)) + 0.5) / 256.0;
        let intact = ceramic_deposit_glaze(uv, seed, glaze_depth, crackle);
        let clay   = ceramic_deposit_clay(uv, seed ^ 0x4b71a2u);
        ContinuumBank[i] = continuum_pack_texel(intact, CERAMIC_GAIN);
        ContinuumBank[continuum_level_offset(1u, 0u) + i] = continuum_pack_texel(clay, CERAMIC_GAIN);
    }
}
