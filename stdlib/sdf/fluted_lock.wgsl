// Cubic centreline with a tapered raised rib. front points out of the combing plane.
// A displaced rib needs its own closest point. Reusing the core projection beads the ridge at every knot.
fn fluted_lock(p:vec3f,a:vec3f,b:vec3f,c:vec3f,d:vec3f,r0:f32,r1:f32,front:vec3f)->f32 {
    var prev=a;
    var lastR=r0;
    var result=1e4;
    for(var j=1;j<=10;j++){
        let t=f32(j)*.1;
        let s=1.-t;
        let next=s*s*s*a+3.*s*t*(s*b+t*c)+t*t*t*d;
        let v=next-prev;
        let u=clamp(dot(p-prev,v)/max(dot(v,v),1e-9),0.,1.);
        let nextR=mix(r0,r1,t);
        let r=mix(lastR,nextR,u);
        let offset=p-prev-u*v;
        let w=v+front*(.84*(nextR-lastR));
        let delta=p-prev-front*(.84*lastR);
        let h=clamp(dot(delta,w)/max(dot(w,w),1e-9),0.,1.);
        result=min(result,min(length(offset)-r,length(delta-h*w)-.255*mix(lastR,nextR,h)));
        lastR=nextR;
        prev=next;
    }
    return result;
}

// Inward volute in the XY plane, entering at the left tangent, trailing forward.
fn scroll_tip(p:vec3f,centre:vec3f,r:f32,width:f32)->f32 {
    var prev=centre-vec3f(r,0,0);
    var result=1e4;
    for(var j=1;j<=16;j++){
        let t=f32(j)/16.;
        let angle=6.65*t;
        let next=centre+vec3f(-cos(angle),-sin(angle),0.)*r*(1.-.8*t)+vec3f(0,0,.44*width*t);
        let v=next-prev;
        let u=clamp(dot(p-prev,v)/max(dot(v,v),1e-9),0.,1.);
        result=min(result,length(p-prev-u*v)-width*(1.-.74*(t+(u-1.)/16.)));
        prev=next;
    }
    return result;
}
