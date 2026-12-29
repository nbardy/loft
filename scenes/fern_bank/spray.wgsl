// A finite volume contributes before the first opaque intersection.
// Clip in world coordinates for both the real and the reflected ray.
// A 10 ms shutter spans about 72 mm at impact. The same instant
// drives the curtain, its optical depth, reflection and impact foam.
// Wind, bed lighting and the longer waves stay at the centre time.
fn spray_time()->f32 {return clock_s()+Controls[9].w;}
fn spillway()->Plunge {return Plunge(LIP,FALL_WIDTH,THROW_M,level());}
fn spray_sources(p:vec3f,d:vec3f)->vec3f {
    let facing=max(0.,dot(sunlight(),d));
    let sun=depth_test(on_shadow_map(p));
    // An aerated sheet is lit on both sides. Multiple scattering within
    // the foam sends a share of the overhead sky towards the observer.
    let diffuse=outside(p,UP)*vec3f(1.269,1.302,1.313);
    let forward=.382+.89*pow(facing,6.);
    return diffuse+key_rgb()*sun*forward;
}
fn spray_light(a:Plunge,p:vec3f,d:vec3f,pixel:f32)->vec3f {
    let steep=normalize(UP+.43*sunlight()+vec3f(.0,.0,.286));
    // Thin tendrils see the whole opening. In a thick stream the optical
    // path to that opening passes through other folds of falling water.
    let front=plunge_density(a,p+.021*steep,spray_time(),pixel);
    let mid=plunge_density(a,p+.056*steep,spray_time(),pixel);
    let deep=plunge_density(a,p+.133*steep,spray_time(),max(pixel,.027));
    let optical=dot(.035*front+.052*mid+.104*deep,vec3f(.847,.486,.174));
    let open=exp(-optical);
    let scattered=mix(vec3f(.137,.243,.336),vec3f(1.121,1.097,1.06),open);
    return spray_sources(p,d)*scattered;
}
fn stream_in_air(background_rgb:vec3f,e:vec3f,d:vec3f,limit:f32,step_m:f32,pixel:f32)->vec3f {
    if !wilderness() {return background_rgb;}
    let a=spillway();
    let s=clamp(a.width/.72,.32,1.75);
    let half_x=a.width*.5+.88*s;
    let lo=vec3f(a.lip.x-half_x,a.level-.075*s,a.lip.z-.24*s);
    let hi=vec3f(a.lip.x+half_x,a.lip.y+.18*s,a.lip.z+a.reach+1.02*s);
    let inv=select(vec3f(-1.),vec3f(1.),d>=vec3f(0.))/max(abs(d),vec3f(.000001));
    let t0=(lo-e)*inv;
    let t1=(hi-e)*inv;
    let tmin=min(t0,t1);
    let tmax=max(t0,t1);
    let enter=max(0.,max(tmin.x,max(tmin.y,tmin.z)));
    let leave=min(limit,min(tmax.x,min(tmax.y,tmax.z)));
    if enter>=leave {return background_rgb;}
    let count=u32(clamp(ceil((leave-enter)/(s*step_m)),1.,128.));
    let dt=(leave-enter)/f32(count);
    var tr=1.;
    var light=vec3f(0.);
    for(var i=0u;i<count;i++){
        let p=e+d*(enter+(f32(i)+.5+.81*Controls[9].y)*dt);
        let density=plunge_density(a,p,spray_time(),pixel);
        let total=dot(density,vec3f(1.));
        if total<.003 {continue;}
        let c=spray_light(a,p,d,pixel);
        // A thin web admits the colours behind it. Multiple scattering
        // in entrained air whitens the thicker parts of each rope.
        let web=.841+.486*smoothstep(3.7,21.64,density.x);
        let white=dot(density,vec3f(web,.826,.649))/total;
        let alpha=1.-exp(-dt*total);
        light+=tr*alpha*white*c;
        tr*=1.-alpha;
        if tr<.004 {break;}
    }
    return light+tr*background_rgb;
}
fn reflected_uv(p:vec3f)->vec2f {
    let clip=mirror_clip(vec3f(p.x,2.*level()-p.y,p.z));
    return .5+vec2f(.5,-.5)*clip.xy/max(.001,clip.w);
}
fn river_mirror(p:vec3f,d:vec3f,t:f32,fresnel:f32)->vec3f {
    let dims=vec2f(frame.size.xy);
    let origin=vec3f(eye().x,2.*level()-eye().y,eye().z);
    let forward=eye_direction()*vec3f(-1,1,-1);
    let speed=dot(forward,d);
    let first=dot(p-origin,forward);
    let fallback=outside(p,d)*1.16;
    if speed<.024 {return select(fallback,vec3f(1.,1.,1.),sample_mode()==17u);}
    var length_m=clamp(.92+.718*t,.26,7.9);
    var uv=reflected_uv(p+d*length_m);
    let test=p+d*length_m;
    let old=screen_uv(vec3f(test.x,2.*level()-test.y,test.z));
    let missed=any(abs(old-.5)>=vec2f(.5));
    var best=uv;
    var error=10000.;
    var path=length_m;
    // Reflection depth resolves parallax across a rippled interface.
    // Discontinuities use the last valid projected distance.
    for(var i=0u;i<7u;i++){
        if any(abs(uv-.5)>vec2f(.5)) {break;}
        let z=textureLoad(RearZ,uv_pixel(uv),0);
        let dist=(.006/(1.0001-z)-first)/speed;
        if z>=1. || dist<.002 {
            if error<10000. {break;}
            path=29.;
            // A far trial can project underneath the bank at grazing
            // incidence. Halve the trial to recover the near shoreline.
            if d.y>.329 {break;}
            length_m*=.5;
            uv=reflected_uv(p+d*length_m+.008*UP);
            best=uv;
            continue;
        }
        let delta=abs(length_m-dist)/(dist+t);
        if delta<error {best=uv;path=dist;error=delta;}
        if delta<.002 {break;}
        length_m=clamp(mix(length_m,dist,.86),.002,26.);
        uv=reflected_uv(p+d*length_m);
    }
    uv=best;
    length_m=min(path,29.);
    var lost=0.;
    var image=vec3f(0.);
    for(var j=0u;j<7u;j++){
        let xy=uv+polar(2.39996323*f32(j))*sqrt(f32(j))*.637/dims;
        let pixel=uv_pixel(xy);
        let c=textureLoad(Reflection,pixel,0);
        let z=textureLoad(RearZ,pixel,0);
        image+=select(fallback,c.rgb,z<1.);
        lost+=f32(z>=1.);
    }
    let edge=max(abs(uv.x-.5),abs(uv.y-.5));
    let blend=smoothstep(.472,.5,edge);
    // At the horizon, an empty pixel is often just a filter tap
    // over the waterline. Renormalize the taps that still see the bank.
    let horizon=1.-smoothstep(.033,.264,d.y);
    if sample_mode()==17u {
        // The diagnostic reports the sky weight after valid taps are
        // renormalized. A complete miss has no surviving tap to promote.
        let sky=select(lost/7.*(1.-horizon),1.,lost>=7.);
        return vec3f(f32(missed),mix(sky,1.,blend),1.);
    }
    var reflected=image/7.;
    if lost<7. {
        let found=(image-lost*fallback)/(7.-lost);
        reflected=max(vec3f(0.),mix(reflected,found,horizon));
    }
    let surface=mix(reflected,fallback,blend);
    if fresnel<.03 {return surface;}
    let pixel=(t+length_m)*extent().x*2./dims.x;
    // The camera-to-pool segment is integrated after Fresnel. Include
    // the far leg here as well, so the bright air beside the cataract
    // has a reflection of its own, even on rays that miss the spray.
    let falls=stream_in_air(surface,p,d,length_m,.047,pixel);
    return moist_air(falls,p,d,length_m);
}

fn moist_air(rgb:vec3f,e:vec3f,d:vec3f,t:f32)->vec3f {
    let dist=min(24.,t);
    let density=Controls[5].w;
    if density<=0. || dist<=0. {return rgb;}
    let count=u32(clamp(ceil(dist/.232),12.,84.));
    let dt=dist/f32(count);
    var tr=1.;
    var add=vec3f(0.);
    let g=.53;
    let phase=(1.-g*g)*pow(1.+g*g-2.*g*dot(d,sunlight()),-1.5);
    let k_phase=key_rgb()*phase;
    let lvl=level();
    let sky_z=Controls[5].z;
    let crown=vec3f(.255,.376,.247);
    // Shift the entire quadrature between lens samples. The central
    // sample is an unjittered midpoint rule. No per-pixel white noise.
    let start=.5+.926*Controls[9].x;
    let q0=on_shadow_map(e+d*(dt*start));
    let dq=on_shadow_map(e+d*(dt*(start+1.)))-q0;
    for(var j=0u;j<count;j++){
        let fj=f32(j);
        let p=e+d*(dt*(fj+start));
        // The spray follows the channel. Wind bends its upper part
        // toward the crown, leaving the banks outside the densest air.
        let shear=p.x-LIP.x-.147*max(0.,p.y-lvl-.38);
        let spray=exp(-.589*shear*shear-.161*(p.z-LIP.z)*(p.z-LIP.z));
        let humid=.00061+.00074*exp(-.81*max(p.y-lvl,0.));
        var gorge=0.;
        if p.y>2.1 {gorge=smoothstep(2.1,7.34,p.y)*exp(-.221*p.x*p.x);}
        let upper=smoothstep(1.758,4.93,p.y)*smoothstep(2.93,8.13,-p.z);
        var cloud=0.;
        if upper>0. {cloud=upper*exp(-.378*shear*shear);}
        let sigma=density*(humid+.037*spray+.004*gorge+.031*cloud);
        let a=1.-exp(-sigma*dt);
        if a<.0001 {continue;}
        let q=q0+dq*fj;
        let visibility=.5*(beam_transmission(q+vec3f(.00063,-.00034,.0))+beam_transmission(q-vec3f(.00063,-.00034,.0)));
        // The upper gorge sees reflected foliage as well as sky. The
        // low cloud above the impact pool still sees the pale spray.
        let sky=outside(p,UP)*(.097+.184*spray)+crown*cloud*sky_z*.236;
        let source=sky+(.346+.323*cloud)*k_phase*visibility;
        add+=tr*a*source;
        tr*=1.-a;
        if tr<.004 {break;}
    }
    return rgb*tr+add;
}
