@group(1) @binding(5) var<storage,read> Sample:array<vec4f>;
@group(3) @binding(0) var SunDepth:texture_depth_2d;

fn eye_direction()->vec3f {return compass(Controls[2].yz);}
fn eye()->vec3f {
    let c=Controls[2];
    return Controls[3].xyz+eye_direction()*c.x*c.w/36.;
}
fn extent()->vec2f {
    return (18./Controls[2].w)*vec2f(1.,f32(frame.size.y)/f32(frame.size.x));
}
fn basis()->mat3x3f {
    let back=eye_direction();let right=normalize(cross(UP,back));
    return mat3x3f(right,cross(back,right),-back);
}
// The aperture is in millimetres and focus is the plane through the aim
// point. Each quartet closes under a quarter turn, so the pupil's
// second moment is circular even when the number of samples is small.
// Area and azimuth increments minimise straight-edge coverage error
// for 5 through 513 samples. See docs/ravine/loft-light.md.
fn pupil()->vec2f {
    let i=Sample[0].z-1.;
    if i<.5 || Controls[7].y<=0. {return vec2f(0);}
    let k=u32(i-1.);
    let j=f32(k/4u);
    let r=.0005*Controls[7].y*sqrt(fract(.73708244+.68648390*j));
    // Permute opposite points to decorrelate pixel and pupil rotations.
    var q=polar(.25*TURN*(.074+fract(.57565501*j)));
    if (k&1u)!=0u {q=vec2f(-q.y,q.x);}
    if ((k&2u)!=0u)!=(fract(.39299611*j)>.5) {q=-q;}
    return r*q;
}
fn focused_origin()->vec3f {return eye()+basis()*vec3f(pupil(),0);}
fn focus_m()->f32 {return Controls[2].x*Controls[2].w/36.;}
fn local_ray(pixel:vec2f)->vec3f {
    let q=(pixel+Sample[0].xy)/vec2f(frame.size.xy);
    let slope=(q*vec2f(2,-2)+vec2f(-1,1))*extent()-pupil()/focus_m();
    return vec3f(slope,1);
}
fn sight(pixel:vec2f)->vec3f {return normalize(basis()*local_ray(pixel));}
fn camera_clip(p:vec3f,shift:vec2f)->vec4f {
    let v=transpose(basis())*(p-eye());
    let q=v.xy/extent()+v.z*shift*vec2f(-2.,2.)/vec2f(frame.size.xy);
    return vec4f(q,v.z*1.0001-.006,v.z);
}
fn sample_clip(p:vec3f)->vec4f {
    let clip=camera_clip(p,Sample[0].xy);
    let delta=pupil()*(1.-clip.w/focus_m());
    return vec4f(clip.xy-delta/extent(),clip.zw);
}
fn screen_uv(p:vec3f)->vec2f {
    let v=camera_clip(p,vec2f(0));
    return .5+vec2f(.5,-.5)*v.xy/max(.001,v.w);
}
fn diving()->bool {return wilderness() && eye().y<level();}
fn apparent_eye()->vec3f {
    // The paraxial apparent depth gives a close initial direction.
    // The individual ray at a steep incidence is corrected against range.
    let e=eye();
    return vec3f(e.x,mix(level(),e.y,1./WATER_IOR),e.z);
}
// Stereographic projection from the lower pole. A direction at the
// horizon maps just inside the unit circle. Its inverse uses the same
// ray on either side of a vertical view. A positive W on the underside
// keeps a discarded triangle from wrapping around the entire disk.
fn half_sky(q:vec3f)->vec4f {
    let r=max(length(q),.00001);
    let w=r+max(0.,q.y);
    return vec4f(.983*q.xz,(1.-.002/r)*w,w);
}
fn circle_uv(q:vec3f)->vec2f {
    let clip=half_sky(q);
    return .5+vec2f(.5,-.5)*clip.xy/clip.w;
}
// The reflected banks lie wholly on one side of the mean plane.
// Place the upper boundary just past its horizon and spend the rest
// of the virtual sensor on grazing rays which would leave the frame.
fn mirror_clip(p:vec3f)->vec4f {
    if diving() {return half_sky(p-eye());}
    let clip=camera_clip(p,vec2f(0));
    if !wilderness() {return clip;}
    let back=eye_direction();
    let horizon=back.y/(max(.015,length(back.xz))*extent().y);
    let sign=select(-1.,1.,eye().y>=level());
    let top=clamp(sign*horizon+.116,-.761,1.291);
    let bottom=min(-1.549,top-1.944);
    let y=(2.*clip.y-sign*clip.w*(top+bottom))/(top-bottom);
    return vec4f(clip.x/1.163,y,clip.zw);
}
fn sunlight()->vec3f {return compass(Controls[4].xy);}
fn solar_span()->f32 {return select(6.94,22.8,wilderness());}
fn solar_range()->f32 {return select(18.,36.,wilderness());}
fn key_projection(p:vec3f)->vec4f {
    let d=sunlight();
    let x=normalize(cross(UP,d));
    let v=p-select(vec3f(0.,.38,0.),vec3f(0,2.,-4.8),wilderness());
    let half_span=.5*solar_span();
    return vec4f(dot(x,v)/half_span,dot(cross(d,x),v)/half_span,.5-dot(d,v)/solar_range(),1.);
}
fn on_shadow_map(p:vec3f)->vec3f {
    let q=key_projection(p);
    return q.xyz*vec3f(.5,-.5,1)+vec3f(.5,.5,0.);
}
fn depth_test(q:vec3f)->f32 {
    if any(q.xy<=vec2f(0.)) || any(q.xy>=vec2f(1.)) {return 1.;}
    let ij=vec2i(q.xy*vec2f(textureDimensions(SunDepth)));
    return step(q.z,textureLoad(SunDepth,ij,0));
}
@group(3) @binding(10) var LeafTint:texture_2d<f32>;
@group(3) @binding(11) var SecondZ:texture_depth_2d;
// Only a single leaf can pass light through this estimate. The second
// layer is a hard upper bound on the receiver, including wood and rock.
fn leaf_flux(ij:vec2i,z:f32,nearest:f32)->vec3f {
    if !wilderness() || Controls[8].x<=0. || z<=nearest {return vec3f(0.);}
    let limit=textureLoad(SecondZ,ij,0);
    if z>limit {return vec3f(0.);}
    return Controls[8].x*textureLoad(LeafTint,ij,0).rgb;
}
fn beam_transmission(q:vec3f)->vec3f {
    if any(q.xy<=vec2f(0.)) || any(q.xy>=vec2f(1.)) {return vec3f(1.);}
    let ij=vec2i(q.xy*vec2f(textureDimensions(SunDepth)));
    let z=textureLoad(SunDepth,ij,0);
    if q.z<=z {return vec3f(1.);}
    return leaf_flux(ij,q.z,z);
}
fn sun_path(p:vec3f,n:vec3f,pixel:f32,quality:u32)->vec4f {
    let cosine=abs(dot(n,sunlight()));
    let step_m=solar_span()/f32(textureDimensions(SunDepth).x);
    let offset=clamp(pixel,step_m,step_m*2.);
    let front=n*select(-1.,1.,dot(n,sunlight())>=0.);
    let q=on_shadow_map(p+front*(.47+1.08*(1.-cosine))*offset+sunlight()*(.72*step_m));
    if any(abs(q.xy-.5)>=vec2f(.499)){return vec4f(0.,0.,0.,1.);}
    if quality==1u {return vec4f(0.,0.,0.,depth_test(q));}
    let dims=vec2f(textureDimensions(SunDepth));
    let d=sunlight();
    let x=normalize(cross(UP,d));
    let tangent=vec2f(dot(front,x),-dot(front,cross(d,x)))/max(.26,cosine);
    // A centre-only estimate makes the penumbra suddenly disappear
    // just outside a blocker. Estimate blocker height on both sides.
    var radius=1.12;
    if quality>4u {
        var depth_sum=0.;
        var count=.48;
        for(var k=0u;k<8u;k++) {
            let b=polar(f32(k)*2.39996323)*sqrt(f32(k))*2.62;
            let z=q.z+dot(b,tangent)*step_m/solar_range();
            let xy=clamp(vec2i(q.xy*dims+b),vec2i(0),vec2i(dims)-1);
            let distance_m=solar_range()*(z-textureLoad(SunDepth,xy,0));
            let blocked=smoothstep(.01,.07,distance_m);
            depth_sum+=blocked*max(0.,distance_m);
            count+=blocked;
        }
        let disk=.00465*depth_sum/count;
        radius=clamp(sqrt(1.08+disk*disk/(step_m*step_m)),1.06,9.2);
    }
    var value=vec4f(0.);
    for(var j=0u;j<quality;j++) {
        let b=polar(f32(j)*2.39996323)*sqrt((f32(j)+.5)/f32(quality))*radius;
        let uv=q.xy+b/dims;
        let z=q.z+dot(b,tangent)*step_m/solar_range();
        let ij=clamp(vec2i(uv*dims),vec2i(0),vec2i(dims)-1);
        let first=textureLoad(SunDepth,ij,0);
        value+=vec4f(leaf_flux(ij,z,first),step(z,first));
    }
    return value/f32(quality);
}
fn sun_visibility(p:vec3f,n:vec3f,pixel:f32,quality:u32)->f32 {
    return sun_path(p,n,pixel,quality).w;
}
fn key_rgb()->vec3f {
    if wilderness() {return Controls[4].z*vec3f(3.268,2.909,2.374);}
    return Controls[4].z*select(vec3f(2.04,1.80,1.45),vec3f(1.66,1.55,1.36),studio()!=0u);
}
fn outside(p:vec3f,d:vec3f)->vec3f {
    let lift=smoothstep(-.075,.57,d.y);
    if wilderness() {
        let path_to_sky=max(0.,7.56-p.y)/max(.12,d.y);
        let hit=p.xz+path_to_sky*d.xz;
        let opening=(hit-vec2f(-1.03,-4.63))*vec2f(.281,.142);
        let gap=exp(-dot(opening,opening));
        let rim=mix(vec3f(.034,.052,.021),vec3f(.234,.287,.193),lift);
        return Controls[5].z*mix(rim,vec3f(.721,.921,1.13),lift*gap);
    }
    if studio()!=0u {
        let box=pow(max(0.,dot(d,normalize(vec3f(.76,.62,.19)))),12.);
        return Controls[5].z*(mix(vec3f(.096,.09,.076),vec3f(.34,.364,.402),lift)+vec3f(.72,.802,.894)*box);
    }
    let path=(3.4-p.y)/max(.12,d.y);
    let canopy=(p.xz+path*d.xz-vec2f(-.84,-.18))*vec2f(.56,.277);
    let gap=exp(-dot(canopy,canopy));
    let green=mix(vec3f(.036,.045,.026),vec3f(.132,.165,.107),lift);
    let light=mix(green,vec3f(.52,.666,.751),gap*lift);
    return Controls[5].z*light;
}
