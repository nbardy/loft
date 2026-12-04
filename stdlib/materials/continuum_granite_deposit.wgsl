{{CORE}}
{{GRANITE}}
@group(1) @binding(0) var<storage,read_write> ContinuumBank: array<ContinuumRow>;
@group(1) @binding(1) var<storage,read> ContinuumStatus: array<ContinuumState>;
fn continuum_load(index: u32) -> ContinuumRow { return ContinuumBank[index]; }

@compute @workgroup_size(64) fn deposit(@builtin(global_invocation_id) id: vec3u,
                                        @builtin(num_workgroups) groups: vec3u) {
    if ContinuumStatus[0].dirty == 0u { return; }
    let inputs = {{INPUTS}}();
    let pitch = bitcast<f32>(inputs.pitch0_bits);
    let gain = bitcast<f32>(inputs.gain_bits);
    let mafic = bitcast<f32>(inputs.p0);
    for (var i = id.x; i < 131072u; i += groups.x * 64u) {
        let bank = i >> 16u;
        let cell = i & 65535u;
        let p = (vec2f(vec2u(cell & 255u, cell >> 8u)) + .5)*pitch;
        let t = granite_donor(p,256.*pitch,inputs.seed,mafic,bank == 1u,pitch);
        ContinuumBank[continuum_level_offset(bank,0u) + cell] = continuum_pack_texel(t,gain);
    }
}
