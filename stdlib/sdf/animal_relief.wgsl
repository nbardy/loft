// Tangent space at the centre of the orbit. +X runs towards the ear.
// Return distances to the folded skin and the exposed cornea, in metres.
fn animalOrbit(skin:f32,delta:vec3f,outward:vec2f,r:f32,depth:f32)->vec2f {
    let u=dot(delta.xz,vec2f(outward.y,-outward.x));
    let p=vec3f(u,delta.y-.21*u,dot(delta.xz,outward))/r;
    let arch=vec3f(p.x,p.y-1.04+.135*p.x*p.x,p.z+.33-.31*depth);
    let brow=length(arch*vec3f(.46,1,1))-.78;
    let socket=length((p-vec3f(0,.04,.49))*vec3f(.73,1.15,.86))-(.93+.19*depth);
    let bag=length((p-vec3f(0,-.65,-.19))*vec3f(.47,1,1))-.408;
    let surround=min(skin/r,min(brow,bag));
    let globe=length(p-vec3f(0,0,-.58))-.779;
    return r*vec2f(max(surround,-socket),max(globe,abs(p.y+.07)-.35+.31*p.x*p.x));
}

// Piecewise linear distance to a quadratic centreline, with a tapered radius.
// Evaluate radial distance in each segment's own frame, including both end caps.
fn curvedTaper(p:vec3f,a:vec3f,b:vec3f,c:vec3f,root:f32,tip:f32)->f32 {
    var d=1e4;
    var start=a;
    for(var j=1;j<=6;j++){
        let t=f32(j)/6.;
        let end=mix(mix(a,b,t),mix(b,c,t),t);
        let v=end-start;
        let h=clamp(dot(p-start,v)/max(dot(v,v),1e-8),0.,1.);
        d=min(d,length(p-start-v*h)-mix(root,tip,(f32(j-1)+h)/6.));
        start=end;
    }
    return d;
}

// A flattened lock in a chord frame. Bow is the mid-chord displacement
// in metres. The two smaller lobes stay attached as the section twists.
fn furLock(p:vec3f,root:vec3f,end:vec3f,outward:vec3f,width:f32,bow:f32,twist:f32)->f32 {
    let v=end-root;
    let axis=normalize(v);
    let side=normalize(cross(axis,outward));
    let up=cross(side,axis);
    let q=p-root;
    let h=clamp(dot(q,v)/dot(v,v),0.,1.);
    let arch=4.*h*(1.-h);
    let s=dot(q,side)-twist*width*arch*(h-.32);
    let y=dot(q,up)-arch*bow;
    let axial=dot(q-v*h,axis);
    let r=width*(.055+.945*(1.-h)*(.82+1.28*h));
    let roll=twist*(h-.4)*.49;
    let uv=vec2f(s+roll*y,y-roll*s)*inverseSqrt(1.+roll*roll);
    let mid=length(vec3f(uv.x*.56,uv.y,axial))-.54*r;
    let edge=length(vec3f((abs(uv.x+.09*r)-.528*r)*.78,uv.y-.246*r,axial))-.287*r;
    // Limit the step near the bent tips where the axial projection shears.
    return min(mid,edge)/(1.+(2.*abs(bow)+width)/length(v));
}

// Signed displacement across a skin fold. A narrow trough and the displaced
// roll above it share a finite support, so the fold can die out on one side.
fn skinPleat(across:f32,along:f32,width:f32,span:f32,depth:f32)->f32 {
    let u=across/width;
    let tail=1.-smoothstep(.21,1.,abs(along)/span);
    let crease=1.-smoothstep(0.,1.,abs(u));
    let roll=1.-smoothstep(0.,1.83,abs(u-1.27));
    return depth*tail*(.69*crease-roll);
}
