struct SandRing { depth:f32, transport:f32 }
@group(1) @binding(0) var<storage,read_write> SandHistory:array<SandRing>;
var<workgroup> layer:array<f32,128>;
var<workgroup> totals:array<vec2f,128>;
fn area(i:u32)->f32 {return 3.14159265*.25*f32(2u*i+1u);}
fn bell(x:f32)->f32 {return exp(-.5*x*x);}

// No read/write races. Work even and odd interfaces in turn. The two
// heights move by different amounts, because the outer ring has more area.
fn transfer(i:u32){
    if i>=127u {return;}
    let d=layer[i]-layer[i+1u];
    let excess=sign(d)*max(0.,abs(d)-.5*.60);
    let m=.88*excess/(1./area(i)+1./area(i+1u));
    layer[i]-=m/area(i);
    layer[i+1u]+=m/area(i+1u);
}
@compute @workgroup_size(128) fn relax(@builtin(local_invocation_index) i:u32,
                                         @builtin(workgroup_id) group:vec3u){
    let r=(f32(i)+.5)*.5;
    let site=group.x;
    let shape=vec2f(bell(r/select(6.,4.2,site==1u)),bell((r-23.)/5.6));
    totals[i]=shape*area(i);
    layer[i]=0.;
    workgroupBarrier();
    for(var stride=64u;stride>0u;stride>>=1u){
        if i<stride {totals[i]+=totals[i+stride];}
        workgroupBarrier();
    }
    let per_m3=shape/totals[0];
    var previous=vec2f(0);
    for(var tick=0u;tick<=312u;tick++){
        let delivered={{FORCING}}(site,f32(tick)/24.);
        let forced=layer[i]+dot(delivered-previous,per_m3);
        layer[i]=forced;
        previous=delivered;
        for(var sweep=0u;sweep<3u;sweep++){
            workgroupBarrier();
            transfer(2u*i);
            workgroupBarrier();
            transfer(2u*i+1u);
        }
        workgroupBarrier();
        let h=layer[i];
        SandHistory[(site*313u+tick)*128u+i]=SandRing(h,(h-forced)*area(i));
    }
}
