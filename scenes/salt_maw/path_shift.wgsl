{{KNOTS}}
fn wall_offset(i:u32,t:f32,age:f32)->vec3f {
    if age<=0. {return vec3f(0);}
    let phase=release_phase(t);
    let u=min(168.-phase.x,phase.y+24.*age);
    let j=u32(max(1.,ceil(u)))-1u;
    let k=49152u*j+i;
    let knot=Backwash[k];
    let last=unpack_shift(knot.xy);
    let turn=unpack_turn(knot.zw);
    if j==0u {return shifted_path(vec3f(0),last,turn,saturate((age*24.)/(1.-phase.y)));}
    return shifted_path(unpack_shift(Backwash[k-49152u].xy),last,turn,u-f32(j));
}
