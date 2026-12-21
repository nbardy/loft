{{PHASE}}
// Time knots align across the whole field. The interval between birth
// and the very next tick can be much shorter than a full tick.
fn deflection(i:u32,t:f32,age:f32)->vec3f {
    if age<=0. {return vec3f(0);}
    let phase=release_phase(t);
    let u=clamp(phase.y+age*24.,0.,128.);
    let j=u32(max(1.,ceil(u)))-1u;
    let last=Detour[49152u*j+i].xyz;
    if j==0u {return saturate((age*24.)/(1.-phase.y))*last;}
    return mix(Detour[49152u*(j-1u)+i].xyz,last,u-f32(j));
}
