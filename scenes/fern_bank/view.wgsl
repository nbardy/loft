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
    let i=Controls[9].z-1.;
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
    let q=(pixel+Controls[9].xy)/vec2f(frame.size.xy);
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
    let clip=camera_clip(p,Controls[9].xy);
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
    let d=sunlight();
    let nd=dot(n,d);
    let cosine=abs(nd);
    let dims=vec2f(textureDimensions(SunDepth));
    let step_m=solar_span()/dims.x;
    let offset=clamp(pixel,step_m,step_m*2.);
    let front=n*select(-1.,1.,nd>=0.);
    let q=on_shadow_map(p+front*(.47+1.08*(1.-cosine))*offset+d*(.72*step_m));
    if any(abs(q.xy-.5)>=vec2f(.499)){return vec4f(0.,0.,0.,1.);}
    if quality==1u {return vec4f(0.,0.,0.,depth_test(q));}
    let dims_i=vec2i(dims)-1;
    let qxy_dims=q.xy*dims;
    let x=normalize(cross(UP,d));
    let tangent=vec2f(dot(front,x),-dot(front,cross(d,x)))/max(.26,cosine);
    let z_step=step_m/solar_range();
    // A centre-only estimate makes the penumbra suddenly disappear
    // just outside a blocker. Estimate blocker height on both sides.
    var radius=1.12;
    let inv_q=1./f32(quality);
    if quality>4u {
        var depth_sum=0.;
        var count=.48;
        var unblocked_cnt=0u;
        var blocked_cnt=0u;
        var bdir=vec2f(1.,0.);
        for(var k=0u;k<8u;k++) {
            let b=bdir*(sqrt(f32(k))*2.62);
            bdir=ga_next(bdir);
            let z=q.z+dot(b,tangent)*z_step;
            let xy=clamp(vec2i(qxy_dims+b),vec2i(0),dims_i);
            let distance_m=solar_range()*(z-textureLoad(SunDepth,xy,0));
            unblocked_cnt+=u32(distance_m<=0.);
            blocked_cnt+=u32(distance_m>0.);
            let blocked=smoothstep(.01,.07,distance_m);
            depth_sum+=blocked*max(0.,distance_m);
            count+=blocked;
        }
        let disk=.00465*depth_sum/count;
        radius=clamp(sqrt(1.08+disk*disk/(step_m*step_m)),1.06,9.2);
        // Evaluate the 4 outer-rim spiral taps first; early-out when all 4
        // agree with the 8 blocker taps, otherwise reuse them in the PCF sum.
        let edge_start=quality-4u;
        var value=vec4f(0.);
        for(var j=edge_start;j<quality;j++) {
            let b=polar(f32(j)*2.39996323)*(sqrt((f32(j)+.5)*inv_q)*radius);
            let z=q.z+dot(b,tangent)*z_step;
            let ij=clamp(vec2i(qxy_dims+b),vec2i(0),dims_i);
            let first=textureLoad(SunDepth,ij,0);
            value+=vec4f(leaf_flux(ij,z,first),step(z,first));
        }
        if value.w==4. && unblocked_cnt==8u {return vec4f(0.,0.,0.,1.);}
        if value.w==0. && blocked_cnt==8u && all(value.rgb==vec3f(0.)) {
            let has_leaf=wilderness() && Controls[8].x>0.;
            if !has_leaf || q.z>textureLoad(SecondZ,clamp(vec2i(qxy_dims),vec2i(0),dims_i),0) {
                return vec4f(0.);
            }
        }
        var dir=vec2f(1.,0.);
        for(var j=0u;j<edge_start;j++) {
            let b=dir*(sqrt((f32(j)+.5)*inv_q)*radius);
            dir=ga_next(dir);
            let z=q.z+dot(b,tangent)*z_step;
            let ij=clamp(vec2i(qxy_dims+b),vec2i(0),dims_i);
            let first=textureLoad(SunDepth,ij,0);
            value+=vec4f(leaf_flux(ij,z,first),step(z,first));
        }
        return value*inv_q;
    }
    var value=vec4f(0.);
    var dir=vec2f(1.,0.);
    for(var j=0u;j<quality;j++) {
        let b=dir*(sqrt((f32(j)+.5)*inv_q)*radius);
        dir=ga_next(dir);
        let z=q.z+dot(b,tangent)*z_step;
        let ij=clamp(vec2i(qxy_dims+b),vec2i(0),dims_i);
        let first=textureLoad(SunDepth,ij,0);
        value+=vec4f(leaf_flux(ij,z,first),step(z,first));
    }
    return value*inv_q;
}
fn sun_visibility(p:vec3f,n:vec3f,pixel:f32,quality:u32)->f32 {
    let d=sunlight();
    let nd=dot(n,d);
    let cosine=abs(nd);
    let dims=vec2f(textureDimensions(SunDepth));
    let step_m=solar_span()/dims.x;
    let offset=clamp(pixel,step_m,step_m*2.);
    let front=n*select(-1.,1.,nd>=0.);
    let q=on_shadow_map(p+front*(.47+1.08*(1.-cosine))*offset+d*(.72*step_m));
    if any(abs(q.xy-.5)>=vec2f(.499)){return 1.;}
    if quality==1u {return depth_test(q);}
    let dims_i=vec2i(dims)-1;
    let qxy_dims=q.xy*dims;
    let x=normalize(cross(UP,d));
    let tangent=vec2f(dot(front,x),-dot(front,cross(d,x)))/max(.26,cosine);
    let z_step=step_m/solar_range();
    var radius=1.12;
    let inv_q=1./f32(quality);
    if quality>4u {
        var depth_sum=0.;
        var count=.48;
        var unblocked_cnt=0u;
        var blocked_cnt=0u;
        var bdir=vec2f(1.,0.);
        for(var k=0u;k<8u;k++) {
            let b=bdir*(sqrt(f32(k))*2.62);
            bdir=ga_next(bdir);
            let z=q.z+dot(b,tangent)*z_step;
            let xy=clamp(vec2i(qxy_dims+b),vec2i(0),dims_i);
            let distance_m=solar_range()*(z-textureLoad(SunDepth,xy,0));
            unblocked_cnt+=u32(distance_m<=0.);
            blocked_cnt+=u32(distance_m>0.);
            let blocked=smoothstep(.01,.07,distance_m);
            depth_sum+=blocked*max(0.,distance_m);
            count+=blocked;
        }
        let disk=.00465*depth_sum/count;
        radius=clamp(sqrt(1.08+disk*disk/(step_m*step_m)),1.06,9.2);
        let edge_start=quality-4u;
        var vis=0.;
        for(var j=edge_start;j<quality;j++) {
            let b=polar(f32(j)*2.39996323)*(sqrt((f32(j)+.5)*inv_q)*radius);
            let z=q.z+dot(b,tangent)*z_step;
            let ij=clamp(vec2i(qxy_dims+b),vec2i(0),dims_i);
            vis+=step(z,textureLoad(SunDepth,ij,0));
        }
        if vis==4. && unblocked_cnt==8u {return 1.;}
        if vis==0. && blocked_cnt==8u {return 0.;}
        var dir=vec2f(1.,0.);
        for(var j=0u;j<edge_start;j++) {
            let b=dir*(sqrt((f32(j)+.5)*inv_q)*radius);
            dir=ga_next(dir);
            let z=q.z+dot(b,tangent)*z_step;
            let ij=clamp(vec2i(qxy_dims+b),vec2i(0),dims_i);
            vis+=step(z,textureLoad(SunDepth,ij,0));
        }
        return vis*inv_q;
    }
    var vis=0.;
    var dir=vec2f(1.,0.);
    for(var j=0u;j<quality;j++) {
        let b=dir*(sqrt((f32(j)+.5)*inv_q)*radius);
        dir=ga_next(dir);
        let z=q.z+dot(b,tangent)*z_step;
        let ij=clamp(vec2i(qxy_dims+b),vec2i(0),dims_i);
        vis+=step(z,textureLoad(SunDepth,ij,0));
    }
    return vis*inv_q;
}
fn key_rgb()->vec3f {
    if wilderness() {
        // Longer paths redden direct sunlight while the open sky stays cool.
        let slant=clamp(1./max(.2,sunlight().y)-1.,0.,1.7);
        let beam=vec3f(3.268,2.909,2.374);
        let tint=exp(vec3f(-.046,-.238,-.584)*slant);
        return Controls[4].z*beam*mix(vec3f(1.),tint,bend().z);
    }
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
