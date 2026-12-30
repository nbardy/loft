// When the observer is below water the two secondary views face UP
// and DOWN respectively. The sky takes the bed's slot, and the underside
// of the pool replaces the reflected bank. The eye image is never sampled
// as a substitute for a refracted view.
struct ReturnPath {
    value:vec3f,
    length_m:f32,
    residual:f32,
    clear:bool,
}

fn circle_sample(above:bool,ij:vec2i)->vec4f {
    if above {return textureLoad(Underwater,ij,0);}
    return textureLoad(Reflection,ij,0);
}
fn hemisphere(p:vec3f,d:vec3f,above:bool)->ReturnPath {
    var origin=apparent_eye();
    let vertical=select(-1.,1.,above);
    if !above {origin=vec3f(eye().x,2.*level()-eye().y,eye().z);}
    let flip=vec3f(1.,vertical,1.);
    let delta=(p-origin)*flip;
    let dir=d*flip;
    let extent_px=vec2f(select(textureDimensions(Reflection),textureDimensions(Underwater),above));
    let far=select(8.,27.,above);
    let sky=ReturnPath(vec3f(0.),far,0.,true);
    let along=dot(dir,delta);
    let transverse=max(0.,dot(delta,delta)-along*along);
    var t=select(1.49,4.38,above);
    var best=ReturnPath(vec3f(0.),far,1000.,true);
    var texel=vec2f(.5);
    // Intersect the sphere of the sampled range with P + t D. Repeat
    // after projecting that hit. Reject a sphere behind the interface.
    var near_m=.0001;
    var far_m=far;
    for(var i=0u;i<12u;i++){
        let q=delta+t*dir;
        if q.y<-.018 {break;}
        let xy=circle_uv(q)*extent_px;
        let c=circle_sample(above,clamp(vec2i(xy),vec2i(0),vec2i(extent_px)-1));
        let next=sqrt(max(0.,c.w*c.w-transverse))-along;
        // Close the interval at occlusion boundaries. An empty sample
        // means a farther return is possible, not that the ray ended.
        if c.w<=.001 {
            if i==0u {t=far;continue;}
            if t==far && best.clear {break;}
            near_m=t;
            t=.5*(near_m+far_m);
            continue;
        }
        if next<.0005 {
            far_m=t;
            t=.5*(near_m+far_m);
            continue;
        }
        let err=abs(next-t)/max(.03,t);
        if err<best.residual {
            best=ReturnPath(c.rgb,next,err,false);
            texel=xy-.5;
        }
        if err<.0011 {break;}
        if next>t {near_m=t;} else {far_m=t;}
        let trial=mix(t,next,.974);
        t=select(.5*(near_m+far_m),trial,trial<far_m && trial>near_m);
    }
    if best.clear {return sky;}
    // Only filter along surfaces with compatible depth. In particular,
    // a leaf in front of open sky should retain the colour of its edge.
    let cell=vec2i(floor(texel));
    let f=fract(texel);
    let range_m=length(delta+best.length_m*dir);
    var weight=0.;
    var value=vec3f(0.);
    for(var j=0u;j<4u;j++) {
        let n=vec2i(i32(j%2u),i32(j/2u));
        let a=mix(1.-f,f,vec2f(n));
        let c=circle_sample(above,clamp(cell+n,vec2i(0),vec2i(extent_px)-1));
        let w=a.x*a.y*(1.-smoothstep(.016,.05,abs(c.w-range_m)/max(.036,range_m)));
        weight+=w;
        value+=w*c.rgb;
    }
    if weight>.0001 {best.value=value/weight;}
    return best;
}

// The same per-metre loss, water level and sun apply to all three paths.
// Unoccluded forward scatter is narrow in angle. Pieces of the shaft
// behind a leaf see its transmitted spectrum. There is no image noise.
fn column_image(rgb:vec3f,e:vec3f,d:vec3f,t:f32,h:f32)->vec3f {
    let depth=max(0.,h);
    let length_m=min(t,9.);
    let top=sunlight();
    let submerged_light=-refract(-top,UP,1./WATER_IOR);
    let c=dot(d,submerged_light);
    let g=.628;
    let phase=(1.-g*g)*pow(1.+g*g-2.*g*c,-1.5);
    // The deeper reach carries pale suspended fines from the plunge.
    // Diffuse illumination comes from the directional probe at the water
    // entry, with the same extinction and Fresnel paths on either side.
    let sky=mix(vec3f(.008,.026,.048),vec3f(.014,.083,.074),bend().z);
    let beam=key_rgb()*vec3f(.0036,.018,.039)*(.116+.544*phase);
    // Blue forward scatter dominates through the window. A broad
    // return lobe comes from mineral fines close to the sandbar.
    // Use the same two lobes whether the ray started in air or water.
    let back=max(0.,-c);
    let fines=key_rgb()*(.017+.366*back*back);
    let grains=Controls[8].w;
    let start=.5+.91*Controls[9].x;
    let steps=u32(clamp(ceil(length_m/.043),1.,114.));
    let step_m=length_m/f32(steps);
    var tr=vec3f(1.);
    var result=vec3f(0.);
    for(var j=0u;j<steps;j++){
        let a=f32(j)*step_m;
        let p=e+d*(a+start*step_m);
        let flux=filtered_light(p);
        let w=water_column(depth,d.y,a,a+step_m,EXTINCTION,DOWNWELLING);
        let near_bar=1.-smoothstep(.329,3.173,bar_line(p.z)-p.x);
        let fines_rgb=mix(vec3f(.039,.162,.027),vec3f(.047,.227,.109),bend().z);
        let sand_rgb=mix(vec3f(.251,.202,.008),vec3f(.216,.213,.023),bend().z);
        let tint=mix(fines_rgb,sand_rgb,near_bar);
        let sediment=tint*(fines*flux.rgb+(.051+.327*back)*flux.w);
        result+=w.scatter*(sky*flux.w+beam*flux.rgb+sediment)*grains;
        tr=w.transmission;
    }
    return result+tr*rgb;
}

// A grazing reflection off one slope can aim at the next crest.
// Resolve one more contact before looking into either hemisphere.
// The extra segment is all inside the thin wave layer, where the
// homogeneous column formula can use its endpoint as zero depth.
struct WetLeg { p:vec3f, d:vec3f, span:f32 }
fn return_through_wave(p:vec3f,r:vec3f,pixel:f32,side:f32)->WetLeg {
    if side*r.y>=0. {return WetLeg(p,r,0.);}
    let footprint=surface_pixel(r,pixel);
    var lo=0.;
    var hi=0.;
    for(var i=1u;i<=48u;i++) {
        let t=.006*f32(i);
        let q=p+r*t;
        let w=Controls[8].y*ripple_footprint(q.xz,footprint,clock_s());
        if (q.y-level()-w.x)*side<=0. {hi=t;break;}
        lo=t;
    }
    if hi>0. {
        for(var i=0u;i<7u;i++) {
            let t=.5*(lo+hi);
            let q=p+r*t;
            let w=Controls[8].y*ripple_footprint(q.xz,footprint,clock_s());
            if (q.y-level()-w.x)*side<=0. {hi=t;} else {lo=t;}
        }
        let q=p+r*hi;
        let w=Controls[8].y*ripple_footprint(q.xz,footprint,clock_s());
        let d=reflect(r,normalize(horizontal(w.yz,-1.)));
        if side*d.y>0. {return WetLeg(q,d,hi);}
    }
    // Beyond two crests, use the mean plane for the remaining path.
    return WetLeg(p,r*vec3f(1,-1,1),0.);
}
fn inside_surface(p:vec3f,d:vec3f,t:f32)->vec3f {
    let pixel=t*extent().x*2./f32(frame.size.x);
    let wave=resolved_wave(p,d,pixel);
    let cap=plunge_foam(spillway(),p.xz,spray_time(),pixel);
    let normal=normalize(horizontal(wave.yz+Controls[8].y*cap.yz,-1.));
    let cos_i=saturate(-dot(normal,d));
    let fresnel=dielectric_fresnel(cos_i,WATER_IOR);
    let tir=fresnel>=1.;
    if sample_mode()==19u {return vec3f(f32(tir),fresnel,1.);}
    if sample_mode()==14u {return vec3f(min(1.,t*.4),fresnel,depth_test(on_shadow_map(p)));}
    let bounced=reflect(d,normal);
    let leg=return_through_wave(p,bounced,pixel,-1.);
    let rear=hemisphere(leg.p,leg.d,false);
    if sample_mode()==17u {return vec3f(min(1.,rear.residual),f32(rear.clear),1.);}
    var reflected=column_image(rear.value,leg.p,leg.d,rear.length_m,0.);
    if leg.span>0. {
        reflected=column_image(reflected,p,bounced,leg.span,bounced.y*leg.span);
    }
    var result=reflected;
    if !tir {
        let path=refract(d,normal,WATER_IOR);
        let front=hemisphere(p,path,true);
        if sample_mode()==20u {return vec3f(f32(front.clear),min(1.,front.residual),1.);}
        var incoming=front.value;
        if front.clear {
            // Near critical incidence the departing ray can skim the
            // very next wave. Open sky begins above the enclosing walls.
            let up=smoothstep(.023,.312,path.y);
            incoming=mix(outside(p,path),background(p,path),up);
        }
        let width=(t+front.length_m)*extent().x*2./f32(frame.size.x);
        incoming=stream_in_air(incoming,p,path,front.length_m,.051,width);
        incoming=moist_air(incoming,p,path,front.length_m);
        // Radiance divided by n^2 is invariant along a transmitted ray.
        result=mix(incoming*(WATER_IOR*WATER_IOR),reflected,fresnel);
    } else if sample_mode()==20u {return vec3f(0.);}
    let diffuse=outside(p,UP)*.688+.156*key_rgb()*beam_transmission(on_shadow_map(p));
    return mix(result,diffuse,cap.x);
}

// Traverse a dilute suspension in its translating material coordinates.
// Each cell owns a grain. Its support, including lateral drift and its
// filtered footprint, is contained inside the cell. No frame index
// enters the hash. Defocus comes from the same pupil rays as the fish.
fn suspended(e:vec3f,d:vec3f,limit:f32)->vec3f {
    let amount=Controls[8].w;
    if amount<=0. {return vec3f(0.);}
    let clock=clock_s();
    let spacing=.226;
    let reach=min(limit,3.28);
    let eye_local=e-vec3f(-.039,-.007,.156)*clock;
    var cell=floor(eye_local/spacing);
    let dir=select(vec3f(-1.),vec3f(1.),d>=vec3f(0.));
    let inv=1./max(vec3f(.000001),abs(d));
    let gap=spacing*inv;
    var next=((cell+step(vec3f(0.),dir))*spacing-eye_local)*dir*inv;
    var light=vec3f(0.);
    var a=0.;
    for(var j=0u;j<30u;j++) {
        let spot=bitcast<vec3u>(vec3i(cell));
        let k=spot.x*0x98d4f27bu+spot.y*0xe367b905u+spot.z*0x7c3cab80u;
        let u=vec3f(rand(k),rand(k+1u),rand(k+2u));
        let centre=(cell+.169+.662*u)*spacing;
        let shift=.016*vec3f(sin(1.72*clock+centre.y*19.),cos(clock+centre.x*15.),sin(centre.x*9.+clock));
        let offset=centre+shift-eye_local;
        let t=dot(d,offset);
        if t>.048 && t<reach {
            let hit=offset-d*t;
            let sq=dot(hit,hit);
            let pixel=2.*extent().x*t/f32(frame.size.x);
            let size=rand(k+5u);
            let r=.00034+.00156*size*size;
            let var_m=.285*r*r+pixel*pixel/12.;
            if sq<11.3*var_m {
                let point=e+d*t;
                let density=.285*r*r/var_m*exp(-.5*sq/var_m);
                let flux=filtered_light(point);
                let incident=vec3f(flux.w)*.231+key_rgb()*flux.rgb*.38;
                let depth=max(0.,level()-point.y);
                let trans=exp(-EXTINCTION*t-DOWNWELLING*depth);
                let shade=mix(vec3f(.632,.427,.117),vec3f(.68,.931,1.),rand(k+7u));
                let fade=smoothstep(.048,.249,t)*(1.-smoothstep(2.38,3.28,t));
                light+=.463*density*trans*incident*shade*fade;
            }
        }
        a=min(next.x,min(next.y,next.z));
        if a>=reach {break;}
        let axes=step(next,vec3f(a));
        cell+=dir*axes;
        next+=gap*axes;
    }
    return light*amount;
}
