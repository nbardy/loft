// Earliest zero of mix(start,end,u) + bow*u*(1-u). With a negative
// bow the particle can cross and return even if BOTH ends are clear.
// Use the conjugate where subtracting close roots would lose precision.
fn plane_crossing(start:f32,end:f32,bow:f32)->f32 {
    let slope=end-start+bow;
    let d=slope*slope+4.*bow*start;
    if end>0. && (bow>=0. || slope>=0. || slope<=2.*bow || d<0.) {return 2.;}
    let r=sqrt(max(0.,d));
    if slope<0. {return 2.*start/(r-slope);}
    if bow<=0. {return 2.;}
    return .5*(r+slope)/bow;
}

// Sweep a point from p to q against the convex hull of two spheres.
// Each end (xyz centre, w radius including the particle footprint)
// moves linearly, a to c and b to d. Return time and shaft fractions.
// A time above one means no contact resolved within this interval.
// sag is the point's displacement from the chord at half-time.
fn sweep_taper_arc(p:vec3f,q:vec3f,a:vec4f,b:vec4f,c:vec4f,d:vec4f,sag:vec3f)->vec2f {
    var t=0.;
    let miss=vec2f(2.,0.);
    let eps=.00005;
    let u=vec4f(p-a.xyz,a.w);
    let v=vec4f(q-c.xyz,c.w);
    for(var k=0u;k<20u;k++){
        let x=mix(u,v,t)+vec4f((4.*t*(1.-t))*sag,0.);
        let e=mix(b-a,d-c,t);
        // Minimise distance to the axis minus the interpolated radius.
        // If one sphere contains the other, only the larger one matters.
        let l2=dot(e.xyz,e.xyz);
        let side=l2-e.w*e.w;
        var h=select(0.,1.,e.w>0.);
        if side>1.e-12 {
            let f=dot(x.xyz,e.xyz)/l2;
            h=saturate(f+e.w*length(x.xyz-f*e.xyz)*inverseSqrt(side*l2));
        }
        let offset=x.xyz-h*e.xyz;
        let r=x.w+h*e.w;
        let radius=length(offset);
        let gap=radius-r;
        if gap<=eps {
            // A grain just above a tooth can still be leaving it. A
            // zero-time hit is then rejected as separating, hiding the
            // return under gravity. Step to the later plane crossing.
            let motion=mix(c-a,d-b,h);
            let leaving=dot(offset,q-p+4.*sag-motion.xyz)>motion.w*radius;
            if t>0. || gap<0. || dot(offset,sag)<=0. || !leaving {return vec2f(t,h);}
        }
        // The separating plane supports both end spheres. Its
        // earliest crossing is a lower bound on the moving contact.
        let n=offset/radius;
        let end=vec2f(dot(n,v.xyz)-v.w,dot(n,q-d.xyz)-d.w);
        let now=max(vec2f(gap),vec2f(dot(n,x.xyz)-x.w,dot(n,x.xyz-e.xyz)-x.w-e.w));
        let bow=4.*dot(sag,n)*(1.-t)*(1.-t);
        if bow==0. {
            if min(end.x,end.y)>eps {return miss;}
            let step=now/max(now,now-end);
            t=mix(t,1.,min(step.x,step.y));
        }else{
            let step=min(plane_crossing(now.x,end.x,bow),plane_crossing(now.y,end.y,bow));
            if step>1. {return miss;}
            t=mix(t,1.,step);
        }
    }
    return miss;
}

fn sweep_taper(p:vec3f,q:vec3f,a:vec4f,b:vec4f,c:vec4f,d:vec4f)->vec2f {
    return sweep_taper_arc(p,q,a,b,c,d,vec3f(0.));
}
