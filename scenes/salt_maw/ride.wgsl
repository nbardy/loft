struct Rider { p:vec3f, n:vec3f }
fn pose_at(tick:u32)->Pose {
    let t=f32(tick)/24.;
    return Pose(arc_at(t),valve_at(t),t,tick+1u);
}
fn thread_id(i:u32)->u32 {return ((i*5999u)%49152u)%96u;}
fn attachment(i:u32,depart:f32)->f32 {
    let phase=saturate((depart-1.)/1.28);
    return 8.63-26.78*pow(phase,1.68)+.49*(rnd(i+27791u)-.5);
}
fn wet_chart(i:u32,depart:f32,time:f32)->vec3f {
    let j=thread_id(i);
    let k=hash_u(i+91411u);
    let s=attachment(i,depart);
    let age=time-max(depart,1.48-.027*s);
    let gravity=coating().y*(.682+.292*rnd(j+5968u));
    let slide=runoff_distance(age,gravity,.53);
    let a=TAU*(f32(j)+.5+.824*(rnd(j+348u)-.5))/96.;
    let lock=smoothstep(0.,3.65,slide);
    let lane=.074*sin(12.*a+.57*sin(5.*a)+.48)+.041*sin(6.*a-.81);
    let angle=a+(.38+.62*lock)*lane+.036*sin(4.*a+.173*s-.078*slide)+.029*(rnd(k)-.5);
    let uv=vec2f(240.*fract(angle/TAU),6.25*(55.+s-slide));
    return vec3f(uv,.058+.149*rnd(k+7u));
}
fn coat_vertex(uv:vec2f,pose:Pose)->Node {
    return mantle(uv.x/240.,uv.y,pose);
}
fn ride_pin(i:u32,depart:f32,tick:u32)->Rider {
    let pose=pose_at(tick);
    let uv=wet_chart(i,depart,pose.time);
    let lo=floor(uv.xy);
    let w=fract(uv.xy);
    // Keep the diagonal shared with the rasterizer. Interpolating
    // across the whole quad lets grit tunnel through an overhang.
    let upper=w.x+w.y>1.;
    let sign_uv=select(1.,-1.,upper);
    let origin=select(lo,lo+1.,upper);
    let d=select(w,1.-w,upper);
    let a=coat_vertex(origin,pose);
    let b=coat_vertex(origin+vec2f(sign_uv,0),pose);
    let c=coat_vertex(origin+vec2f(0,sign_uv),pose);
    let p=a.pos.xyz+(b.pos.xyz-a.pos.xyz)*d.x+(c.pos.xyz-a.pos.xyz)*d.y;
    let s=a.uv.y+(b.uv.y-a.uv.y)*d.x+(c.uv.y-a.uv.y)*d.y;
    let axis=burrow_pose(s+pose.arc.x,pose.index);
    let radial=normalize(p-axis.p);
    return Rider(p+uv.z*radial,radial);
}
