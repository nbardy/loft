struct Rider { p:vec3f, n:vec3f }
fn pose_at(tick:u32)->Pose {
    let t=f32(tick)/24.;
    return fitted_pose(tick+1u,t);
}
fn wet_chart(i:u32,depart:f32,tick:u32)->vec3f {
    let time=f32(tick)/24.;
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
    var uv=vec2f(240.*fract(angle/TAU),6.25*(55.+s-slide));
    let flow=coating().z;
    if flow>0. {
        let track=unpack2x16unorm(Runnels[(tick-24u)*49152u+(i-49152u)]);
        // A strand passing meridian zero must take the short path.
        let delta=fract(track.x-angle/TAU+.5)-.5;
        uv=vec2f(240.*fract(angle/TAU+flow*delta),mix(uv.y,85.+315.*track.y,flow));
    }
    return vec3f(uv,.058+.149*rnd(k+7u));
}
fn coat_vertex(uv:vec2f,pose:Pose)->Node {
    return mantle(uv.x/240.,uv.y,pose);
}
fn ride_pin(i:u32,depart:f32,tick:u32)->Rider {
    let pose=pose_at(tick);
    let uv=wet_chart(i,depart,tick);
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
    let trace=a.uv+(b.uv-a.uv)*d.x+(c.uv-a.uv)*d.y;
    let slide=tip_displacement(trace.x,s,s+trace.z,pose);
    let axis=approach_frame(s+pose.arc.x+slide,pose.index);
    let radial=normalize(p-axis.p);
    return Rider(p+uv.z*radial,radial);
}
