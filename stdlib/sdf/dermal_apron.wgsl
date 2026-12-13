// Round the intersection of a convex shield and its hanging hem.
// For fixed radius, the gradient is a convex combination of the two input gradients.
fn hangingHem(shell:f32,below:f32,r:f32)->f32 {
    let h=max(r-abs(shell-below),0.)/r;
    return max(shell,below)+.25*r*h*h;
}
// Localized convex pad. For constant radii the shortest-axis scaling bounds slope by one.
fn flexPad(q:vec3f,r:vec3f)->f32 {
    return (length(q/r)-1.)*min(r.x,min(r.y,r.z));
}
fn coronaryFold(q:vec3f,r:vec3f)->vec2f {
    let nail=flexPad(q,r);
    let rim=flexPad(q-r*vec3f(.21,.77,0),r*vec3f(.91,.57,1.11));
    return vec2f(rim,nail);
}
fn footprintBerm(radius:f32,edge:f32,width:f32)->f32 {
    return (1.-smoothstep(0.,width,abs(radius-edge)))-.37*(1.-smoothstep(0.,edge,radius));
}

// Roll a finite sheet back underneath a shield. 'outer' is its convex envelope,
// 'below' is positive below the hem, 'inside' positive inward of the lining.
// Only clip the added sheet. Union the supporting anatomy afterwards so the
// pocket never excavates muscle. L <= max of the three input slopes for fixed r.
fn rolledApron(outer:f32,below:f32,inside:f32,r:f32)->f32 {
    return hangingHem(hangingHem(outer,below,r),inside,.72*r);
}

// Weight-bearing digit, local -X forward and y=0 on the sole. The lower
// wall flares toward the ground and the crown turns under the cuticle.
// Return skin and keratin separately to preserve the material interface.
fn loadedDigit(p:vec3f,r:vec3f,overlap:f32)->vec2f {
    let z=clamp(p.z/r.z,-1.,1.);
    let arch=r.y*(.27*z*z-.105);
    let flare=clamp(.43*r.y-p.y,-.48*r.y,.48*r.y);
    let wall=flexPad(vec3f(p.x+.19*flare,max(0.,p.y+arch-.31*r.y),p.z),r*vec3f(1.,.8,1.));
    let hood=flexPad(p-vec3f(.008,1.23*r.y-overlap-arch,0.),r*vec3f(1.09,.65,1.13));
    let bulb=flexPad(p-vec3f(.054,1.12*r.y,0.),r*vec3f(1.14,1.27,1.23));
    let h=max(.042-abs(hood-bulb),0.)/.042;
    return vec2f(min(hood,bulb)-.0105*h*h,wall);
}
