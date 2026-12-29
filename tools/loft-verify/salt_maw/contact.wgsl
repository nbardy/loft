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
    // A point and a taper translate together. Both endpoint clearances
    // are 7 mm. Only the ballistic arc reaches the tip between knots.
    let root=vec4f(0.,1.043,0.,.134);
    let end=vec4f(0.,.043,0.,.036);
    let path=vec4f(1.,0.,0.,0.);
    let sag=vec3f(0.,9.81/(8.*144.),0.);
    let linear=tool::sweep_taper(vec3f(0.),path.xyz,root,end,root+path,end+path);
    let arc=tool::sweep_taper_arc(vec3f(0.),path.xyz,root,end,root+path,end+path,sag);
    Contacts[2]=vec4f(linear,arc);
    // Moving away from a horizontal surface by .1 m/s, initially
    // within the solve tolerance. Only one of these two grains returns.
    let above=vec3f(.5,.05002,0.);
    let depart=above+vec3f(0.,.1/12.,0.)-4.*sag;
    let returning=tool::sweep_taper_arc(above,depart,a,b,a,b,sag);
    let free=tool::sweep_taper_arc(above,depart+vec3f(0.,1./12.,0.),a,b,a,b,sag);
    Contacts[3]=vec4f(returning,free);
}

@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(f32(i&1u)*4.-1.,f32(i&2u)*2.-1.,0,1);
}
@fragment fn sample_hit()->@location(0) vec4f {
    return Results[0];
}
