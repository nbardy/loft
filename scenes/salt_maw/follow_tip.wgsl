fn follow_tip(q:f32,s:f32,edge:f32,open:f32,axis:vec3f,t:f32)->vec3f{
    let amount=flex_settings().x;
    if amount<=0. || t<0. || s<= -2. || open<=0. {return vec3f(0);}
    let weights=tongues(q);
    let lag=weights.x*spring_offset(0u,t,24.,313u)
        +weights.y*spring_offset(1u,t,24.,313u)
        +weights.z*spring_offset(2u,t,24.,313u);
    let reach=max(6.,edge+2.);
    let u=clamp((s+2.)/reach,0.,1.);
    let raw=lag*amount;
    let limit=min(3.1,.33*reach);
    let shift=open*raw*inverseSqrt(1.+dot(raw,raw)/(limit*limit));
    let along=dot(shift,axis);
    let bend=shift-along*axis;
    let shape=.5*u*u*(3.-u);
    // Restore the length spent on bending through second order by
    // integrating half the squared slope back to the fixed root.
    let integral=u*u*u*(3.-2.25*u+.45*u*u);
    let shortening=.5*integral*dot(bend,bend)/reach;
    return shape*(bend+.29*along*axis)-shortening*axis;
}
