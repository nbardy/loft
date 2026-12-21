// Cubic centreline with independent root, belly and tip radii in metres.
// A Bernstein radius profile can swell before tapering. Each chord is a
// round cone, including the contained-sphere case for very short chords.
fn cubic_lock(p:vec3f, a:vec3f, b:vec3f, c:vec3f, d:vec3f, radii:vec3f, segments:i32)->f32 {
    var prev=a;
    var r=radii.x;
    var best=length(p-a)-r;
    for(var i=1;i<=segments;i++){
        let t=f32(i)/f32(segments);
        let u=1.-t;
        let end=u*u*u*a+3.*u*t*(u*b+t*c)+t*t*t*d;
        let s=dot(vec3f(u*u,2.*u*t,t*t),radii);
        let v=end-prev;
        let l=length(v);
        let dr=s-r;
        if l>abs(dr) {
            let axis=v/l;
            let q=p-prev;
            let z=dot(q,axis);
            let along=clamp(z+dr*length(q-z*axis)/sqrt(max(l*l-dr*dr,1e-12)),0.,l);
            best=min(best,length(q-along*axis)-mix(r,s,along/l));
        } else {
            best=min(best,length(p-end)-s);
        }
        prev=end;
        r=s;
    }
    return best;
}
