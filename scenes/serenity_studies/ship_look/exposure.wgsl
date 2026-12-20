// Ship look study fork of ../../orbital_burn/fitted-exposure.wgsl.
// Tracks Lens[13..15] (chiaroscuro lighting & finish controls) in Exposure[61..63]
// so progressive path accumulation resets cleanly whenever any control changes.
{{VIEW}}
@group(1) @binding(3) var<storage,read> Dials:array<vec4u>;
@group(1) @binding(4) var<storage,read_write> Exposure:array<vec4u>;
@group(1) @binding(5) var<storage,read> Lamps:array<vec4u>;
@group(1) @binding(6) var<storage,read> Gas:array<vec4u>;
@compute @workgroup_size(1)
fn beginExposure() {
    var same=Exposure[0].x>0u && Lens[11].z==0.;
    // Exclude the work strip and reset request, which are not scene data.
    for(var i=0u;i<13u;i++){
        if i==11u {continue;}
        var row=bitcast<vec4u>(Lens[i]);
        // Both are print controls. Their comparison must use identical
        // path samples, including when refinement resumes after a change.
        if i==10u {row.w=0u;}
        if i==12u {row.y=0u;}
        same=same && all(Exposure[1u+i]==row);
        Exposure[1u+i]=row;
    }
    for(var i=0u;i<3u;i++){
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
    // The runner binds two shared storage buffers. Gather the 24 area
    // light rows and 16 gas clusters so tracing needs only eight more.
    for(var i=0u;i<24u;i++){Exposure[21u+i]=Lamps[i];}
    for(var i=0u;i<16u;i++){Exposure[45u+i]=Gas[i];}
    // The provisional footprint is part of the exposure. Never average
    // a navigation sample into a stationary full resolution image.
    let stepPx=max(1u,u32(Lens[11].w));
    same=same && Exposure[0].y==stepPx;
    Exposure[0]=vec4u(select(1u,Exposure[0].x+1u,same),stepPx,0u,0u);
}
