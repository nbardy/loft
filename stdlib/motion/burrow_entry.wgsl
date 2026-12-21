// Continue a transported path behind station zero. The positive tangent
// rotates back towards up as the station decreases. Stop turning once
// the path is vertical. Supply unit up and nonnegative inverse metres.
fn burrow_entry(q:f32,index:u32,up:vec3f,curvature:f32)->BurrowFrame {
    if q>=0. || curvature<=0. {return burrow_pose(q,index);}
    let b=burrow_pose(0.,index);
    let c=clamp(dot(b.axis,up),-1.,1.);
    let normal=up-b.axis*c;
    let y=length(normal);
    if y<.00001 && c>0. {return burrow_pose(q,index);}
    let n=select(normal/max(.00001,y),b.across,y<.00001);
    let distance_m=min(-q,atan2(y,c)/curvature);
    let a=distance_m*curvature*.5;
    let sinc=select(sin(a)/max(a,.0000001),1.-a*a/6.,a<.001);
    let offset=distance_m*sinc*(cos(a)*b.axis+sin(a)*n);
    let t=cos(a*2.)*b.axis+sin(a*2.)*n;
    let v=cos(a*2.)*n-sin(a*2.)*b.axis;
    let side=b.across+dot(b.across,n)*(v-n);
    let axis=normalize(t);
    let across=normalize(side-dot(side,axis)*axis);
    return BurrowFrame(b.p-offset+(q+distance_m)*axis,across,cross(across,axis),axis);
}
