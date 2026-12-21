{{NOISE}}
{{LIBRARY}}
struct PatchStamp { region:vec4f, controls:vec4f }
@group(1) @binding(0) var<storage,read_write> SandPatch:array<vec2f>;
@group(1) @binding(1) var<storage,read_write> SandKey:array<PatchStamp>;
{{SOURCE}}
{{RELAX}}
var<workgroup> sums:array<vec4f,128>;
var<workgroup> current:u32;

@compute @workgroup_size(128) fn settle(@builtin(local_invocation_index) lane:u32) {
    let region={{DOMAIN}}();
    let params={{CONTROLS}}();
    if lane==0u {
        let same=all(SandKey[0].region==region) && all(SandKey[0].controls==params);
        current=select(0u,1u,same && !deposits_changed());
    }
    // Publish the key only after the history is complete. Time, lighting
    // and camera changes do not invalidate this world-space calculation.
    if workgroupUniformLoad(&current)==1u {return;}
    let area=region.z*region.z;
    var weights:array<vec4f,24>;
    var baseline:array<f32,24>;
    var forced:array<f32,24>;
    var total=vec4f(0);
    for(var k=0u;k<24u;k++){
        let i=lane+k*128u;
        let p=region.xy+region.z*(vec2f(f32(i%64u),f32(i/64u))-vec2f(31.5,23.5));
        baseline[k]=sand_base(p);
        level[i]=baseline[k];
        weights[k]=sand_weights(p,params);
        total+=weights[k]*area;
    }
    sums[lane]=total;
    workgroupBarrier();
    for(var shift=64u;shift>0u;shift>>=1u){
        if lane<shift {sums[lane]+=sums[lane+shift];}
        workgroupBarrier();
    }
    for(var k=0u;k<24u;k++){weights[k]/=sums[0];}
    var previous=vec4f(0);
    for(var tick=0u;tick<=312u;tick++){
        let supply={{LOADS}}(f32(tick)/24.,params);
        let delta=(supply-previous)*vec4f(1.,forecast_share(),forecast_share(),1.);
        previous=supply;
        for(var k=0u;k<24u;k++){
            let i=lane+k*128u;
            forced[k]=level[i]+dot(delta,weights[k])+deposit_volume(tick*3072u+i)/area;
            level[i]=forced[k];
        }
        if tick!=0u {relax_grid(lane,tick&1u,region.z*region.w);}
        for(var k=0u;k<24u;k++){
            let i=lane+k*128u;
            let height=level[i];
            SandPatch[tick*3072u+i]=vec2f(height-baseline[k],(height-forced[k])*area);
        }
    }
    storageBarrier();
    if lane==0u {SandKey[0]=PatchStamp(region,params);}
}
