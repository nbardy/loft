// Track Lens[13..19] in Exposure[61..67]. Changing the sky must invalidate
// accumulated radiance and adaptive convergence just like a camera cut.
{{VIEW}}
@group(1) @binding(3) var<storage,read> Dials:array<vec4u>;
@group(1) @binding(4) var<storage,read_write> Exposure:array<vec4u>;
@group(1) @binding(5) var<storage,read> Lamps:array<vec4u>;
@group(1) @binding(6) var<storage,read> Gas:array<vec4u>;
@compute @workgroup_size(1)
fn beginExposure() {
    var same=Exposure[0].x>0u && Lens[11].z==0.;
    for(var i=0u;i<13u;i++){
        if i==11u {continue;}
        var row=bitcast<vec4u>(Lens[i]);
        if i==10u {row.w=0u;}
        if i==12u {row.y=0u;}
        same=same && all(Exposure[1u+i]==row);
        Exposure[1u+i]=row;
    }
    for(var i=0u;i<7u;i++){
        let ctrl=bitcast<vec4u>(Lens[13u+i]);
        same=same && all(Exposure[61u+i]==ctrl);
        Exposure[61u+i]=ctrl;
    }
    for(var i=0u;i<5u;i++){
        same=same && all(Exposure[14u+i]==Dials[i]);
        Exposure[14u+i]=Dials[i];
    }
    let pose=bitcast<vec4u>(Vessel[0].drive);
    let clock=bitcast<vec4u>(Vessel[0].clock);
    same=same && all(pose==Exposure[19]) && all(clock==Exposure[20]);
    Exposure[19]=pose;Exposure[20]=clock;
    for(var i=0u;i<24u;i++){Exposure[21u+i]=Lamps[i];}
    for(var i=0u;i<16u;i++){Exposure[45u+i]=Gas[i];}
    let stepPx=max(1u,u32(Lens[11].w));
    same=same && Exposure[0].y==stepPx;
    // The trace pass repeats within this exposure. Invalidate each pixel once
    // on a cut even when it converged before the last sample of the old view.
    let epoch=Exposure[0].x+select(1u,0u,same);
    Exposure[0]=vec4u(epoch,stepPx,0u,0u);
}
