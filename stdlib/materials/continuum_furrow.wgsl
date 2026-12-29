// A band of cuts that follows a rest-space level set. Field.xy is the
// local gradient in chart metres, field.z the signed value, not a
// distance. Convert locally, so a compressed fibre retains its width.
// Gradients of the support window affect coverage only.
struct Furrow {
    slope:vec2f,
    bed:f32,
    shoulder:f32,
    lost:f32,
}
fn continuum_furrow(field:vec3f, span:mat2x2f, pull:mat2x2f,
                    width_m:f32, depth_m:f32, min_gradient:f32)->Furrow {
    let g2=dot(field.xy,field.xy);
    let r=inverseSqrt(max(min_gradient*min_gradient,g2));
    let dir=field.xy*r;
    let x=field.z*r;
    let footprint=transpose(span)*dir;
    // exp(-d² / w²) has variance w² / 2. A box of span p adds p² / 12.
    // Conserve the integrated bed across a grazing footprint.
    let w2=width_m*width_m+dot(footprint,footprint)/6.;
    let gain=width_m*inverseSqrt(w2);
    let profile=gain*exp(-x*x/w2);
    let world=pull*dir;
    let bed=profile*smoothstep(.04,1.,g2/(min_gradient*min_gradient));
    // The worn side of the cut receives a smaller upturned lip.
    let h=x-1.42*width_m;
    let rim=gain*exp(-h*h/w2);
    let derivative=2.*depth_m*(x*bed-.26*h*rim)/w2;
    // Integrated slope-squared power scales as w^-3 after convolution.
    let sigma=depth_m/width_m;
    let variance=.29*sigma*sigma*(1.-gain*gain*gain)*(bed+rim)*dot(world,world);
    return Furrow(derivative*world,bed,rim,variance);
}

// An equilateral lattice on a cylinder with no axial repeat. q is
// (arc length, distance along the shaft). Pass coprime wrap counts
// (k,l) and an axial cell frequency. The circumferential frequency is
// sqrt(k²+kl+l²) / perimeter. xy return derivatives in chart metres.
fn continuum_cylinder(q:vec2f,perimeter:f32,wrap:vec2i,rate:f32,seed:u32)->vec3f {
    let axis=vec2f(f32(wrap.x)+.5*f32(wrap.y),.866025404*f32(wrap.y));
    let up=normalize(vec2f(-axis.y,axis.x))*rate;
    let p=axis*fract(q.x/perimeter)+up*q.y;
    let st=vec2f(p.x-.577350269*p.y,1.154700538*p.y);
    let cell=vec2i(floor(st));
    let high=i32(fract(st.x)+fract(st.y)>1.);
    let ix=cell.x+vec3i(0,1,high);
    let iy=cell.y+vec3i(1,0,high);
    // This integer label identifies precisely one orbit of the wrap
    // translation. A toroidal modulo would repeat in the axial direction.
    let orbit=wrap.x*iy-wrap.y*ix;
    let a=unpack4x8unorm(continuum_hash(seed^continuum_hash(bitcast<u32>(orbit.x))));
    let b=unpack4x8unorm(continuum_hash(seed^continuum_hash(bitcast<u32>(orbit.y))));
    let c=unpack4x8unorm(continuum_hash(seed^continuum_hash(bitcast<u32>(orbit.z))));
    let x=p.x-(vec3f(ix)+.5*vec3f(iy));
    let y=p.y-.866025404*vec3f(iy);
    let dx=.47*(vec3f(a.x,b.x,c.x)-.5);
    let dy=.47*(vec3f(a.y,b.y,c.y)-.5);
    let h=.93*(vec3f(a.z,b.z,c.z)-.5)+x*dx+y*dy;
    // A compact cubic dies with two derivatives at the opposite edge
    // (the triangle altitude squared is .75). Differentiate the quotient.
    let r=max(vec3f(0.),.75-x*x-y*y);
    let w=r*r*r;
    let inv=1./(w.x+w.y+w.z);
    let value=dot(w,h)*inv;
    let correction=6.*r*r*(h-value);
    let slope=vec2f(dot(w,dx)-dot(x,correction),dot(w,dy)-dot(y,correction))*inv;
    return vec3f(dot(slope,axis)/perimeter,dot(slope,up),value);
}
