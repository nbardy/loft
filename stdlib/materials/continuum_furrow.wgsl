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

// A field of finite, tapered incisions. Samples are displaced from the
// four corners of a cylinder cell. Jitter + lean + filtered half-width
// ≤ .18 + .19*.81 + .64 < 1 cell, so both value and slope are zero at
// a change of support. xy are surface slopes, z coverage, w lost power.
fn continuum_splits(q:vec2f,scale:vec2f,count:u32,span:mat2x2f,pull:mat2x2f,
                    depth:f32,seed:u32)->vec4f {
    let p=scale*q;
    let ij=vec2i(floor(p));
    let i=vec4i(0,1,0,1);
    let j=vec4i(0,0,1,1);
    let m=i32(count);
    let label=((ij.x+i)%m+m)%m+(ij.y+j)*m;
    let h=bitcast<vec4u>(label)^vec4u(seed);
    let h0=unpack4x8unorm(continuum_hash(h.x));
    let h1=unpack4x8unorm(continuum_hash(h.y));
    let h2=unpack4x8unorm(continuum_hash(h.z));
    let h3=unpack4x8unorm(continuum_hash(h.w));
    let rnd=transpose(mat4x4f(h0,h1,h2,h3));
    let x=fract(p.x)-vec4f(i)-.36*(rnd[0]-.5);
    let y=fract(p.y)-vec4f(j)-.36*(rnd[1]-.5);
    let slant=.38*(rnd[2]-.5);
    let half_len=.65+.16*rnd[3];
    let v=y/half_len;
    let a=max(vec4f(0.),1.-v*v);
    let base=.33+.21*rnd[2];
    let radius=base*(.32+.68*a);
    // The normalised compact cubic has variance r²/9. Convolve by
    // matching the box-filtered variance and retaining its integral.
    let f0=scale.x*span[0].x-slant*(scale.y*span[0].y);
    let f1=scale.x*span[1].x-slant*(scale.y*span[1].y);
    let raw=radius*radius+.75*(f0*f0+f1*f1);
    let inv=inverseSqrt(min(vec4f(.4096),raw));
    let gain=radius*inv;
    let u=(x-slant*y)*inv;
    let b=max(vec4f(0.),1.-u*u);
    let k=a*b;
    let amp=.53+.47*rnd[3];
    let shape=amp*k*k*k;
    let bed=shape*gain;
    // Differentiate the taper and its coverage. The pixel footprint
    // is held fixed, as for the height field of a local planar patch.
    let dx=-6.*k*k*a*u*gain*inv*amp;
    let da=-2.*v/half_len;
    let dr=.68*base*da;
    let dw=select(vec4f(0.),gain*dr,raw<vec4f(.4096));
    let dy=-dx*(slant+u*dw)+3.*k*k*b*gain*amp*da+shape*inv*(dr-gain*dw);
    let ones=vec4f(1.);
    let g=-depth*pull*(scale*vec2f(dot(dx,ones),dot(dy,ones)));
    let lost=1.-gain*gain*gain;
    let spread=depth*depth*scale.x*scale.x*dot(bed,lost/(radius*radius));
    return vec4f(g,dot(bed,ones),spread*dot(pull[0],pull[0]));
}
