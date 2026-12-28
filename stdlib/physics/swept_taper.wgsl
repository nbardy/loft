// Sweep a point from p to q against the convex hull of two spheres.
// Each end (xyz centre, w radius including the particle footprint)
// moves linearly, a to c and b to d. Return time and shaft fractions.
// A time above one means no contact resolved within this interval.
fn sweep_taper(p:vec3f,q:vec3f,a:vec4f,b:vec4f,c:vec4f,d:vec4f)->vec2f {
    var t=0.;
    let miss=vec2f(2.,0.);
    let eps=.00005;
    let u=vec4f(p-a.xyz,a.w);
    let v=vec4f(q-c.xyz,c.w);
    for(var k=0u;k<20u;k++){
        let x=mix(u,v,t);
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
        if gap<=eps {return vec2f(t,h);}
        // Along the separating normal, both sphere clearances are
        // affine in time. Advance only as far as the first zero. A
        // closest-point iteration in time and shaft can miss a shallow
        // crossing when the point travels almost parallel to the edge.
        let n=offset/radius;
        let end=vec2f(dot(n,v.xyz)-v.w,dot(n,q-d.xyz)-d.w);
        if min(end.x,end.y)>eps {return miss;}
        let now=max(vec2f(gap),vec2f(dot(n,x.xyz)-x.w,dot(n,x.xyz-e.xyz)-x.w-e.w));
        let step=now/max(now,now-end);
        t=mix(t,1.,min(step.x,step.y));
    }
    return miss;
}
