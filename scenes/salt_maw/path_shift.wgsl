{{KNOTS}}
fn wall_knot(i:u32)->vec3f {return unpack_shift(Backwash[i]);}
fn wall_offset(i:u32,t:f32,age:f32)->vec3f {
    if age<=0. {return vec3f(0);}
    let phase=release_phase(t);
    let u=min(168.-phase.x,phase.y+24.*age);
    let j=u32(max(1.,ceil(u)))-1u;
    let last=wall_knot(49152u*j+i);
    if j==0u {return saturate((age*24.)/(1.-phase.y))*last;}
    return mix(wall_knot(49152u*(j-1u)+i),last,u-f32(j));
}
