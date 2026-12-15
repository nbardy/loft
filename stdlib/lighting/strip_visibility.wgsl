// Pair with strip_visibility.js. strip_load(i) returns two little-endian
// 16-bit depth values in one u32. The input offset points towards the light.
fn stripTap(start:u32,px:vec2u,p:vec3f,plane:vec3f,range:f32)->f32 {
    let index=px.x+128u*px.y;
    let word=strip_load(start+(index>>1u));
    let blocker=f32((word>>((index&1u)*16u))&65535u)*(.5/65535.);
    let uv=(vec2f(px)+.5)/128.-.5;
    let xy=vec2f(uv.x+uv.y,uv.x-uv.y);
    let ray=vec3f(xy,1.-dot(abs(xy),vec2f(1.)));
    // Compare each tap with the receiver plane at that ray. Testing all
    // four depths against the centre distance makes a flat sheet shadow
    // itself at grazing incidence. Bound the correction on curved receivers.
    let facing=dot(plane,ray);
    let at=dot(plane,p);
    let corrected=select(.84*range,abs(at)/max(1.e-7,abs(facing)),at*facing>0.);
    let d=clamp(corrected,.84*range,1.14*range);
    let bias=.00024+.003*range;
    return smoothstep(d-2.*bias,d-bias,blocker);
}

fn stripPoint(start:u32,p:vec3f,plane:vec3f)->f32 {
    let range=dot(abs(p),vec3f(1.));
    let uv=vec2f(p.x+p.y,p.x-p.y)/range;
    let cell=clamp(64.*(uv+1.)-.5,vec2f(0.),vec2f(126.9999));
    let i=vec2u(cell);
    let f=fract(cell);
    let a=stripTap(start,i,p,plane,range);
    let b=stripTap(start,i+vec2u(1u,0u),p,plane,range);
    let c=stripTap(start,i+vec2u(0u,1u),p,plane,range);
    let d=stripTap(start,i+vec2u(1u),p,plane,range);
    return mix(mix(a,b,f.x),mix(c,d,f.x),f.y);
}

// Integrate a clipped interval in a stratum of half-width 1/8. At an
// isolated edge the moment correction is +/- w*(1-w)/8, even if only a
// sliver survives. Fade it continuously between equally bright neighbours.
fn stripMoment(w:f32,delta:f32)->f32 {
    let bound=min(w,1.-w);
    return .125*max(w,1.-w)*clamp(delta,-bound,bound);
}

// Return the centroid along u and the visible fraction. A single interval
// with these moments is exact for an edge shadow in the narrow-strip
// limit. Separated gaps are merged. Keep the ends inside the original lamp.
fn visibleStrip(index:u32,offset:vec3f,u:vec3f,v:vec3f,normal:vec3f)->vec2f {
    let a=normalize(u);
    let b=normalize(v);
    let basis=mat3x3f(a,b,cross(a,b));
    let p=-offset*basis;
    if p.z<=.000002 {return vec2f(0.);}
    let n=normal*basis;
    var visible=0.;
    var moment=0.;
    var prior=0.;
    var previous=0.;
    let width=length(u);
    // Paired midpoints put the most common silhouette (a bisecting
    // edge) between strata. No sample has to choose a side on the line.
    for(var j=0u;j<8u;j++){
        let x=(2.*f32(j)+1.)/8.-1.;
        let weight=stripPoint((8u*index+j)*8192u,p-vec3f(x*width,0.,0.),n);
        visible+=weight;
        moment+=weight*x;
        // A partly exposed stratum sits against its brighter neighbour.
        // Shift its centroid by half the hidden width. Without this term
        // the final glint sticks to the midpoint as it leaves the lamp.
        let rise=select(weight-prior,weight-previous,j==1u);
        moment+=stripMoment(previous,rise);
        prior=previous;
        previous=weight;
    }
    moment+=stripMoment(previous,previous-prior);
    let fill=visible/8.;
    return vec2f(clamp(moment/max(visible,1.e-16),fill-1.,1.-fill),fill);
}
