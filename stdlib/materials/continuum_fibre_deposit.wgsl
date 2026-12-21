{{CORE}}
@group(1) @binding(0) var<storage,read_write> FibreBank: array<ContinuumRow>;
@group(1) @binding(1) var<storage,read> FibreStatus: array<ContinuumState>;
fn continuum_load(i:u32)->ContinuumRow {return FibreBank[i];}

// All reductions average observations before normalization or lobe fitting.
// Centred pigment is a fractional change to the caller's root-to-tip colours.
fn fibre_observation(v:vec4f,mean:f32,height_m:f32,gain:f32)->ContinuumRow {
    let dye=vec3f((v.x-mean)*.87);
    let r2=v.w*v.w;
    let sample=ContinuumTexel(vec4f(dye,v.x),vec4f(v.yz,(v.x-mean)*height_m,r2*r2),
                              vec4f(v.yyz*v.yzz,1.-v.x));
    return continuum_pack_texel(sample,gain);
}

@compute @workgroup_size(64) fn deposit(@builtin(global_invocation_id) id:vec3u,
                                       @builtin(num_workgroups) groups:vec3u) {
    if FibreStatus[0].dirty==0u {return;}
    let inputs={{INPUTS}}();
    let gain=bitcast<f32>(inputs.gain_bits);
    let seed=f32(inputs.seed);
    for(var i=id.x;i<65536u;i+=groups.x*64u){
        let uv=(vec2f(vec2u(i&255u,i>>8u))+.5)/256.;
        FibreBank[i]=fibre_observation({{COAT}}(uv,seed),.5,.000074,gain);
        FibreBank[continuum_level_offset(1u,0u)+i]=fibre_observation({{VANE}}(uv,seed),.6025,.000042,gain);
    }
}
