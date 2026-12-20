{{NOISE}}
{{LIBRARY}}
struct PatchStamp { region:vec4f, controls:vec4f }
@group(1) @binding(0) var<storage,read_write> SandPatch:array<vec2f>;
@group(1) @binding(1) var<storage,read_write> SandKey:array<PatchStamp>;
{{SOURCE}}
var<workgroup> level:array<f32,3072>;
var<workgroup> sums:array<vec4f,128>;
var<workgroup> current:u32;

fn exchange(a:u32,b:u32,limit_m:f32){
    let gap=level[a]-level[b];
    let step_m=.438*sign(gap)*max(0.,abs(gap)-limit_m);
    level[a]-=step_m;
    level[b]+=step_m;
}

// A matching has no shared endpoint. Flip the first parity every tick so
// a ridge cannot acquire a systematic bias toward one side of the grid.
fn relax_grid(lane:u32,parity:u32,limit_m:f32){
    for(var phase=0u;phase<2u;phase++){
        workgroupBarrier();
        for(var pair=lane;pair<1536u;pair+=128u){
            let j=2u*pair+(parity^phase);
            if j%64u<63u {exchange(j,j+1u,limit_m);}
        }
    }
    for(var dir=0u;dir<3u;dir++){
        let stride=array(64u,65u,63u)[dir];
        let limit=select(limit_m*1.41421356,limit_m,dir==0u);
        for(var phase=0u;phase<2u;phase++){
            workgroupBarrier();
            for(var pair=lane;pair<1536u;pair+=128u){
                let x=pair%64u;
                let y=2u*(pair/64u)+(parity^phase);
                if y>=47u || (x==63u && dir==1u) || (x==0u && dir==2u) {continue;}
                let j=64u*y+x;
                exchange(j,j+stride,limit);
            }
        }
    }
    workgroupBarrier();
}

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
