{{CORE}}
{{FABRICS}}

@group(1) @binding(0) var<storage,read_write> ContinuumBank: array<ContinuumRow>;
@group(1) @binding(1) var<storage,read> ContinuumStatus: array<ContinuumState>;
fn continuum_load(i: u32) -> ContinuumRow { return ContinuumBank[i]; }

@compute @workgroup_size(64) fn deposit(@builtin(global_invocation_id) id: vec3u,
                                       @builtin(num_workgroups) groups: vec3u) {
    if ContinuumStatus[0].dirty==0u { return; }
    let inputs = {{INPUTS}}();
    let kind = u32(bitcast<f32>(inputs.p0));
    let r = fabric_recipe(kind);
    for (var i=id.x;i<65536u;i+=groups.x*64u) {
        let q = (vec2f(vec2u(i&255u,i>>8u))+.5)*r.threads/256.;
        let relaxed = fabric_donor(q,kind,inputs.seed,r);
        ContinuumBank[i] = continuum_pack_texel(relaxed,1.);
        ContinuumBank[continuum_level_offset(1u,0u)+i] = continuum_pack_texel(fabric_compress(relaxed),1.);
    }
}
