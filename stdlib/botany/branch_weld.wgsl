struct BranchEnd { center:vec3f, radius:f32, axis:vec3f, arc:f32, seam:vec3f, slope:f32 }
struct WeldPoint { p:vec3f, bark_uv:vec2f, parent_uv:vec2f, parent_weight:f32 }
alias loft_type_BranchEnd=BranchEnd;
alias loft_type_WeldPoint=WeldPoint;
fn bw_unit(v:vec3f,fallback:vec3f)->vec3f {
    return select(fallback,v*inverseSqrt(max(dot(v,v),1e-14)),dot(v,v)>1e-14);
}
fn bw_curve(a:vec3f,b:vec3f,da:vec3f,db:vec3f,t:f32)->vec3f {
    let s=1.-t;
    return (s*s*(1.+2.*t))*a+(t*t*(3.-2.*t))*b+t*s*(s*da-t*db);
}
fn branch_surface(base:BranchEnd,tip:BranchEnd,lateral:bool,uv:vec2f,profile:f32)->WeldPoint {
    let t=uv.y; let phi=6.2831853*uv.x; let delta=tip.center-base.center;
    let span=max(length(delta),1e-6);
    let axis0=select(base.axis,bw_unit(delta,base.axis),lateral);
    let deriv=mix(axis0,tip.axis,t)+6.*t*(1.-t)*(delta/span-(axis0+tip.axis)*.5);
    let axis=bw_unit(deriv,axis0);
    let seam0=bw_unit(base.seam-dot(base.seam,axis0)*axis0,
                      bw_unit(cross(axis0,base.axis),tip.seam));
    let s=mix(seam0,tip.seam,t);
    let seam=bw_unit(s-axis*dot(s,axis),tip.seam);
    let radial=seam*cos(phi)+cross(axis,seam)*sin(phi);
    let line=bw_curve(base.center,tip.center,axis0*span,tip.axis*span,t);
    let start=select(base.radius,tip.radius*1.08,lateral);
    let s0=select(base.slope,0.,lateral)*span;
    let s1=tip.slope*span;
    let radius=(mix(start,tip.radius,smoothstep(0.,1.,t))+t*(1.-t)*((1.-t)*s0-t*s1))*profile;
    let tube=line+radial*radius;
    let uv1=vec2f(uv.x,mix(base.arc,tip.arc,t));
    if !lateral {return WeldPoint(tube,uv1,uv1,0);}
    // Spread the child ring into an ellipse on the parent's cylindrical chart.
    // The collar starts slightly buried; its initial derivative lies in the
    // parent tangent plane. The cubic meets the ordinary child's sweep at t=1.
    let out=bw_unit(axis0-base.axis*dot(axis0,base.axis),base.seam);
    let around=cross(base.axis,out);
    let root_radial=seam0*cos(phi)+cross(axis0,seam0)*sin(phi);
    let width=min(tip.radius*1.85,base.radius*1.34);
    let side=width*dot(root_radial,around);
    let along=width*dot(root_radial,base.axis)*1.32;
    let ang=side/max(base.radius,1e-6);
    let skin=out*cos(ang)+around*sin(ang);
    let foot=base.center+base.axis*along+skin*(base.radius*.975);
    let across=-out*sin(ang)+around*cos(ang);
    let slide=-1.9*(along*base.axis+side*across);
    // At the destination match the sweep derivative, including its moving seam.
    let end_radial=tip.seam*cos(phi)+cross(tip.axis,tip.seam)*sin(phi);
    let end=tip.center+end_radial*tip.radius*profile;
    let collar=bw_curve(foot,end,slide,tip.axis*span,t);
    let h=smoothstep(.45,.97,t);
    // Unwrap about the attachment, even when it straddles the parent's UV cut.
    let angle=atan2(dot(out,cross(base.axis,base.seam)),dot(out,base.seam))+ang;
    return WeldPoint(mix(collar,tube,h),uv1,vec2f(angle/6.2831853,base.arc+along),1.-smoothstep(.03,.82,t));
}
