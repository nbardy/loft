{{CORE}}
{{TERRACOTTA}}

@group(1) @binding(0) var<storage,read_write> ContinuumBank: array<ContinuumRow>;
@group(1) @binding(1) var<storage,read> ContinuumStatus: array<ContinuumState>;
fn continuum_load(i: u32) -> ContinuumRow { return ContinuumBank[i]; }

@compute @workgroup_size(64) fn deposit(@builtin(global_invocation_id) id: vec3u,
                                       @builtin(num_workgroups) groups: vec3u) {
    if ContinuumStatus[0].dirty == 0u { return; }
    let inputs = {{INPUTS}}();
    for (var i = id.x; i < 65536u; i += groups.x * 64u) {
        let uv = (vec2f(vec2u(i & 255u, i >> 8u)) + 0.5) * (1.0 / 256.0);
        // Bank 0: intact kiln-fired terracotta clay with wheel ribs, grog & fine pinholes
        let intact = continuum_terracotta_donor(uv, 0u, inputs.seed);
        // Bank 1: weathered terracotta with deeper firing pits & crusty mineral salt tufts
        let weathered = continuum_terracotta_donor(uv, 1u, inputs.seed);
        ContinuumBank[i] = continuum_pack_texel(intact, TC_GAIN);
        ContinuumBank[continuum_level_offset(1u, 0u) + i] = continuum_pack_texel(weathered, TC_GAIN);
    }
}
