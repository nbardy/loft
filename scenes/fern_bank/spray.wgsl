// A finite volume contributes before the first opaque intersection.
// Clip in world coordinates for both the real and the reflected ray.
// A 10 ms shutter spans about 72 mm at impact. The same instant
// drives the curtain, its optical depth, reflection and impact foam.
// Wind, bed lighting and the longer waves stay at the centre time.
fn spray_time()->f32 {return clock_s()+Controls[9].w;}
fn spillway()->Plunge {return Plunge(LIP,FALL_WIDTH,THROW_M,level());}

// Keep the fine threads of the spillway. At the far bank the eye also
// resolves larger parcels, 5–12 cm across, before it resolves droplets.
// Sample in launch space so the knots accelerate and stretch as they fall.
fn spill_density(a:Plunge,p:vec3f,pixel:f32)->vec3f {
    let t=spray_time();
    let base=plunge_density(a,p,t,pixel);
    let amount=bend().y;
    if amount<=0. {return base;}
    let f=pl_flight(a);
    let q=(p-vec3f(a.lip.x,a.level,a.lip.z))/f.scale;
    if q.y<-.075 || q.y>f.drop+.18 || abs(q.x)>f.half_width+.88 {return base;}
    let fp=pixel/f.scale;
    let time=t*inverseSqrt(f.scale);
    let y=max(0.,f.drop-q.y);
    let down=sqrt(.43*.43+19.62*y);
    let age=2.*y/(.43+down);
    let dz=q.z-f.speed*age;
    var result=base;
    let floor_fade=smoothstep(-.075,0.,q.y);
    if abs(dz)<.61 && abs(q.x)<.72 && q.y<f.drop+.075 {
        let birth=time-age;
        let u=age/f.duration;
        let stretch=smoothstep(.08,.96,u);
        let dt=fp/max(1.4,down);
        let swell=pl_eddy(vec2f(5.83*q.x+.16,13.7*birth-1.92*q.x+.33),max(6.1*fp,13.7*dt));
        let curl=pl_eddy(vec2f(11.6*q.x+.58*swell.z,38.2*birth+3.14*q.x+.45*swell.y),
                         max(12.*fp,38.2*dt));
        let crush=smoothstep(-.48,.47,swell.x+.87*curl.z+.31*curl.x);
        let neck=1.-.527*stretch;
        let x=q.x-u*(.092+.082*swell.y+.037*curl.x);
        let edge=abs(x)-f.half_width*neck-(.018+.041*u)*(swell.z+.82*curl.y);
        let core=1.-smoothstep(-.024-fp,.018+fp,edge);
        // The main tongue pinches inwards. A ragged outer rib trails
        // behind it, separated by an air gap near the bottom.
        let rib=x+f.half_width-.093+.161*u+.039*curl.y;
        let cord=exp(-rib*rib/(.0016+.18*fp*fp));
        let roll=dz-(.031+.091*u)*swell.y-.046*curl.x;
        let foam=core*(.36+1.89*crush)*pl_profile(roll,.052+.026*crush,fp);
        let satellite=cord*(.26+.94*crush)*pl_profile(roll+.149*u,.032,fp);
        let in_flight=smoothstep(.0,.085,u)*(1.-smoothstep(.46,.61,abs(dz)));
        let keep=(.18+1.31*crush)*(.041+.959*core);
        let mass=(1.12-.81*stretch)*foam+satellite;
        result.x=mix(base.x,base.x*keep+mass*floor_fade/f.scale,in_flight);
        // Parcels breaking off moving shoulders have a separate forward
        // speed. Their wider fan is only partly occupied, even edge-on.
        let fan=q.x/(1.+.54*u);
        let torn=1.-smoothstep(.31,.405,abs(fan));
        let beads=pl_drops(vec2f(13.3*fan-.39,41.*birth-3.4*fan+.81),
                          vec2f(13.8*fp,41.*dt),dz,.037+.281*u,.026,
                          vec3f(f.speed,.281/f.duration,0.)/41.,fp);
        result.y+=in_flight*torn*(.38+1.48*crush)*beads*floor_fade/f.scale;
    }
    if q.y<.94 {
        let c=pl_contact(f,q.xz);
        let r=length(c.xy);
        if r<.91 {
            // Secondary splashes carry a fraction of impact speed. Their
            // launch clocks include both the fall and radial travel.
            let speed=.214*f.impact;
            let travel=r/speed;
            let release=time-f.duration-travel;
            let arc=c.z+.31*atan2(c.x,abs(c.y)+.008);
            let surge=pl_eddy(vec2f(6.9*arc+.47,10.7*release+1.87*arc),7.4*fp);
            // Shoulder impacts are shallower than the central jet. Let
            // their launch angles vary instead of drawing a ring of spikes.
            let up=(.143+.026*surge.z+.029*exp(-7.*c.z*c.z))*f.impact;
            let h=q.y-travel*(up-4.905*travel);
            let drops=pl_drops(vec2f(15.7*arc+.37,15.3*release-2.1*arc),
                               vec2f(15.7*fp*max(1.,.31/max(.061,r)),15.3*fp/speed),
                               h,.89*travel,.031,vec3f(up-9.81*travel,.89,-4.905/15.3)/15.3,fp);
            let fan=smoothstep(.031,.16,r)*(.18+1.43*smoothstep(-.49,.58,surge.x))*drops;
            let boil=4.3*exp(-11.*r*r-11.6*max(0.,q.y))*(1.+.64*surge.y);
            let fade=(1.-smoothstep(.69,.91,r))*(1.-smoothstep(.67,.94,q.y));
            result.y+=(fan+boil)*fade*floor_fade/f.scale;
        }
    }
    return mix(base,result,amount);
}

// Bubbles reaching the surface drift downriver. Keep the wave slopes
// from the same impact line even where the foam raft has broken apart.
fn spill_foam(p:vec2f,pixel:f32,coverage:f32)->vec3f {
    let a=spillway();
    let t=spray_time();
    let base=plunge_foam(a,p,t,pixel/coverage);
    if bend().y<=0. {return base;}
    let f=pl_flight(a);
    let x=(p-a.lip.xz)/f.scale;
    let c=pl_contact(f,x);
    if length(c.xy)>2.34 {return base;}
    let time=t*inverseSqrt(f.scale)-f.duration;
    let skew=pl_eddy(vec2f(6.7*x.x+.52*c.y,3.2*c.y-2.4*time),max(6.8,3.2/coverage)*pixel/f.scale);
    let bank=max(0.,abs(x.x+.123*skew.x-.085*c.y)-f.half_width);
    let r=length(vec2f(bank,c.y*select(1.4,.44,c.y>0.)));
    let air=1.-smoothstep(.095,.68,r+.197*skew.z);
    let bubbles=air*(.54+.34*skew.y);
    return vec3f(base.x+(1.-base.x)*bubbles*bend().y,base.yz);
}

fn spray_sources(p:vec3f,d:vec3f)->vec3f {
    let facing=max(0.,dot(sunlight(),d));
    let sun=depth_test(on_shadow_map(p));
    // An aerated sheet is lit on both sides. Multiple scattering within
    // the foam sends a share of the overhead sky towards the observer.
    let diffuse=outside(p,UP)*vec3f(1.269,1.302,1.313);
    let forward=.382+.89*pow(facing,6.);
    let direct=key_rgb()*sun*forward;
    if bend().y<=0. {return diffuse+direct;}
    // A vertical aerated face also sees the opening downstream. Retain
    // the coloured key and the actual cliff shadow on the sunward side.
    let sky=outside(p,normalize(vec3f(.09,1.,.84)));
    // The overhang cuts off part of the upstream hemisphere at release.
    // The stream sees the full downstream opening as it falls free.
    let clear=smoothstep(-.04,.407,LIP.y-p.y+.09*sin(24.*(p.x-LIP.x)));
    let face=sky*vec3f(1.28,1.21,1.16)*(.197+.803*clear);
    return mix(diffuse,face,bend().y)+direct;
}
fn spray_light(a:Plunge,p:vec3f,d:vec3f,pixel:f32)->vec3f {
    let steep=normalize(UP+.43*sunlight()+vec3f(.0,.0,.286));
    // Thin tendrils see the whole opening. In a thick stream the optical
    // path to that opening passes through other folds of falling water.
    let front=spill_density(a,p+.021*steep,pixel);
    let mid=spill_density(a,p+.056*steep,pixel);
    let deep=spill_density(a,p+.133*steep,max(pixel,.027));
    let optical=dot(.035*front+.052*mid+.104*deep,vec3f(.847,.486,.174));
    let open=exp(-optical);
    let scattered=mix(vec3f(.137,.243,.336),vec3f(1.121,1.097,1.06),open);
    if bend().y<=0. {return spray_sources(p,d)*scattered;}
    // A thick knot still returns diffuse light through many air/water
    // interfaces. Let the open-sky term roll off more slowly in froth.
    let froth=mix(vec3f(.246,.352,.39),vec3f(1.16,1.13,1.09),1./(1.+.69*optical));
    return spray_sources(p,d)*mix(scattered,froth,bend().y);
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
        let density=spill_density(a,p,pixel);
        let total=dot(density,vec3f(1.));
        if total<.003 {continue;}
        let c=spray_light(a,p,d,pixel);
        // A thin web admits the colours behind it. Multiple scattering
        // in entrained air whitens the thicker parts of each rope.
        let web=.841+.486*smoothstep(3.7,21.64,density.x);
        let white=dot(density,vec3f(web,.826+.187*bend().y,.649))/total;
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
    let aperture=crown_gap();
    let axis=normalize(crown_target()-aperture);
    let skylight=outside(aperture,UP)*vec3f(.931,.989,.947)*Controls[6].w;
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
        // The same opening that lights the crown catches the rising
        // spray. Integrate along both ray segments, right up to rock.
        var lit=0.;
        if bend().y>0. && p.z< -5. && p.y>lvl {
            let v=p-aperture;
            let along=dot(v,axis);
            let radial=v-along*axis;
            let reach=smoothstep(-.84,.48,along)*(1.-smoothstep(2.29,5.21,along));
            lit=.021*bend().y*reach*exp(-1.08*dot(radial,radial));
        }
        let low=.037-.014*bend().y*(1.-smoothstep(lvl+.18,lvl+1.85,p.y));
        let fog=humid+low*spray+.004*gorge+.031*cloud;
        let sigma=density*(fog+lit);
        let a=1.-exp(-sigma*dt);
        if a<.0001 {continue;}
        let q=q0+dq*fj;
        let visibility=.5*(beam_transmission(q+vec3f(.00063,-.00034,.0))+beam_transmission(q-vec3f(.00063,-.00034,.0)));
        // The upper gorge sees reflected foliage as well as sky. The
        // low cloud above the impact pool still sees the pale spray.
        let sky=outside(p,UP)*(.097+.184*spray)+crown*cloud*sky_z*.236;
        let source=sky+(.346+.323*cloud)*k_phase*visibility+skylight*(lit/(fog+lit));
        add+=tr*a*source;
        tr*=1.-a;
        if tr<.004 {break;}
    }
    return rgb*tr+add;
}
