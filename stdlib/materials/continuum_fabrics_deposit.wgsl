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
    let e = r.threads/1024.;
    let metres = e*r.span/r.threads;
    for (var i=id.x;i<131072u;i+=groups.x*64u) {
        let bank = i>>16u;
        let cell = i&65535u;
        let q = (vec2f(vec2u(cell&255u,cell>>8u))+.5)*r.threads/256.;
        let crushed = bank==1u;
        let y = fabric_yarn(q,kind,inputs.seed,r,crushed);
        let u0 = fabric_yarn(q-vec2f(e,0),kind,inputs.seed,r,crushed).height;
        let u1 = fabric_yarn(q+vec2f(e,0),kind,inputs.seed,r,crushed).height;
        let v0 = fabric_yarn(q-vec2f(0,e),kind,inputs.seed,r,crushed).height;
        let v1 = fabric_yarn(q+vec2f(0,e),kind,inputs.seed,r,crushed).height;
        let slope = vec2f(u1-u0,v1-v0)/(2.*metres);
        let rough = r.roughness*select(1.,.84,crushed);
        let t = ContinuumTexel(vec4f(y.tint*vec3f(1.,.94,.86),y.warp),
            vec4f(slope,y.height,pow(rough,4.)),
            vec4f(slope.x*slope.x,slope.x*slope.y,slope.y*slope.y,saturate(y.crown)));
        ContinuumBank[continuum_level_offset(bank,0u)+cell] = continuum_pack_texel(t,1.);
    }
}
