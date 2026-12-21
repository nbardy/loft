fn shelf_lag(q:f32,n:vec3f,t:f32)->f32{
    let setup=flex_settings();
    if setup.x<=0. || t<0. {return 0.;}
    // The span carries the wave all the way to its two supports. The
    // soft lining is tied to those supports before the lip turns back.
    // Letting it move freely in the short cleft turns small faces over.
    let joint=q-.097;
    let distance_from_mid=abs(joint-TAU*round(joint/TAU));
    if distance_from_mid>=.61 {return 0.;}
    let u=.5+.5*sin(joint)/sin(.925);
    let lag=spring_span(0u,t,select(24.,12.,stage_settings().x>4.5),313u,u,.25/setup.y);
    let distance=setup.x*dot(n,lag);
    let load=1.-smoothstep(.25,.61,distance_from_mid);
    return load*distance*inverseSqrt(1.+distance*distance/(.58*.58));
}
fn follow_tip(q:f32,s:f32,edge:f32,open:f32,axis:vec3f,t:f32)->vec3f{
    let amount=flex_settings().x;
    if amount<=0. || t<0. || s<= -2. || open<=0. {return vec3f(0);}
    let weights=tongues(q);
    let lag=weights.x*spring_offset(0u,t,select(24.,12.,stage_settings().x>4.5),313u)
        +weights.y*spring_offset(1u,t,select(24.,12.,stage_settings().x>4.5),313u)
        +weights.z*spring_offset(2u,t,select(24.,12.,stage_settings().x>4.5),313u);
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
