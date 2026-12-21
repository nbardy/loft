fn throat_end(t:f32,phi:f32,r:f32)->vec3f {
    let q=clamp(t*24.,0.,312.);
    let tick=min(311u,u32(q));
    let a=burrow_pose(burrow_drive(tick+1u).curve.x-3.,tick+1u);
    let b=burrow_pose(burrow_drive(tick+2u).curve.x-3.,tick+2u);
    let d=r*vec2f(cos(phi),sin(phi));
    return mix(a.p+a.front*d.x+a.across*d.y,b.p+b.front*d.x+b.across*d.y,q-f32(tick));
}
fn rill(source:vec4f,t:f32,r:vec4f,h:vec4f)->vec3f {
    let u=saturate((t-source.z)/source.w);
    let delta=source.xy-BITE;
    let distance_m=length(delta);
    let a=atan2(delta.y,delta.x+.00001);
    // Choose the channel at release. Reclassifying a moving particle by
    // its current angle made it teleport when the guiding flow turned.
    let base=-2.76+.124*sin(source.z*3.14)+.106*cos(source.z*1.86);
    let lane=base+2.0943951*round((a-base)/2.0943951);
    let guide=lane+.13*sin(4.7*source.z+lane)+.06*sin(16.1*source.z+.31*lane);
    let body=smoothstep(.015,.54,u);
    let tension=feeding_control().z;
    let spiral=current_control().y;
    let phi=mix(a,guide,body*tension)+body*(spiral*(u+.5)+.19*(h.z-.5));
    let d=vec2f(cos(phi),sin(phi));
    let reach=min(distance_m,3.81+.62*sin(lane)+1.08*(h.y-.5));
    let rad=mix(distance_m,reach,body);
    let walk=BITE+rad*d;
    let v=saturate((u-.12-.132*r.y)/(.88-.132*r.y));
    let end=throat_end(t,phi,1.15+1.1*h.x);
    let at=bed(walk,t)+.033+.12*r.z;
    let curl=.38*sin(3.1415927*v)*(h.w-.5);
    let xz=mix(walk,end.xz,v*v*(.71+.29*v))+curl*vec2f(-d.y,d.x);
    let y=mix(at,end.y,v*(.36+.64*v))+.54*sin(v*3.14159)*(r.x-.5);
    return vec3f(xz.x,y,xz.y);
}
