// Descending guide with a single lateral bow and a swept tip.
// The closest point on the chord seeds two tangent projections on the curve.
// Keep the bow below 1/3 chord length. This is a marching estimate, not an exact SDF.
fn taperedLock(p:vec3f,root:vec3f,tip:vec3f,bow:vec3f,r:f32)->f32{
    let axis=tip-root;
    let v=p-root;
    var t=saturate(dot(axis,v)/dot(axis,axis));
    for(var j=0;j<2;j++){
        let d=axis+(4.-8.*t)*bow;
        t=saturate(t+dot(d,v-t*axis-4.*t*(1.-t)*bow)/dot(d,d));
    }
    let delta=v-t*axis-4.*t*(1.-t)*bow;
    return length(delta)-r*(1.-.96*t*t);
}

// Y-monotone hair guide. The two bend vectors bias the upper and lower halves of
// the fall. Evaluate in a horizontal section so crossing guides stay distinct.
// Keep lateral slopes near unity. This is a distance estimate for short steps.
fn flowingLock(p:vec3f,root:vec3f,tip:vec3f,upper:vec2f,lower:vec2f,r:vec2f)->f32{
    let t=saturate((root.y-p.y)/(root.y-tip.y));
    let bend=4.*t*(1.-t)*mix(upper,lower,t);
    let d=p-mix(root,tip,t)-vec3f(bend.x,0,bend.y);
    let scale=.87+.13*sin(5.*t)-.72*t*t;
    let radii=max(.035,scale)*r;
    // The centreline clamps at both ends. Include the remaining axial
    // distance in the ellipsoid so an exposed root never ends in a flat disk.
    let axes=vec3f(radii.x,min(radii.x,radii.y),radii.y);
    let uv=d/axes;
    let radius=length(uv);
    return (radius-1.)*radius/max(.01,length(uv/axes));
}
