//@import "../../../stdlib/physics/swept_taper.wgsl" as tool
@group(1) @binding(0) var<storage,read_write> Contacts:array<vec4f>;
@group(1) @binding(0) var<storage,read> Results:array<vec4f>;

@compute @workgroup_size(1) fn crossings(){
    let a=vec4f(0.,0.,0.,.05);
    let b=vec4f(1.,0.,0.,.05);
    // The entry is at 1/30. Alternating time and shaft projections
    // from t=.5 misses this shallow crossing after four iterations.
    let p=vec3f(0.,-.06,0.);
    let q=vec3f(1., .24,0.);
    let shallow=tool::sweep_taper(p,q,a,b,a,b);
    let travel=vec4f(-1.,-.3,0.,0.);
    let moving=tool::sweep_taper(p,p,a,b,a+travel,b+travel);
    Contacts[0]=vec4f(shallow,moving);
    let edge=tool::sweep_taper(vec3f(.5,-.2,0.),vec3f(.5,0.,0.),a,b,a,vec4f(1.,0.,0.,.15));
    let miss=tool::sweep_taper(p,p+vec3f(1.,0.,0.),a,b,a,b);
    Contacts[1]=vec4f(edge,miss);
}

@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(f32(i&1u)*4.-1.,f32(i&2u)*2.-1.,0,1);
}
@fragment fn sample_hit()->@location(0) vec4f {
    return Results[0];
}
