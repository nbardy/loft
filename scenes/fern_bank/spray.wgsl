// A finite volume contributes before the first opaque intersection.
// Clip in world coordinates for both the real and the reflected ray.
fn spillway()->Plunge {return Plunge(LIP,FALL_WIDTH,THROW_M,level());}
fn spray_sources(p:vec3f,d:vec3f)->vec3f {
    let facing=max(0.,dot(sunlight(),d));
    let sun=depth_test(on_shadow_map(p));
    // An aerated sheet is lit on both sides. Multiple scattering within
    // the foam sends a share of the overhead sky towards the observer.
    let diffuse=outside(p,UP)*vec3f(.823,.934,1.);
    let forward=.382+.89*pow(facing,6.);
    return diffuse+key_rgb()*sun*forward;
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
    let count=u32(clamp(ceil((leave-enter)/step_m),1.,112.));
    let dt=(leave-enter)/f32(count);
    var tr=1.;
    var light=vec3f(0.);
    for(var i=0u;i<count;i++){
        let p=e+d*(enter+(f32(i)+.5)*dt);
        let density=plunge_density(a,p,clock_s(),pixel);
        let total=dot(density,vec3f(1.));
        if total<.003 {continue;}
        let c=spray_sources(p,d);
        let white=(dot(density,vec3f(.916,1.217,.733))/total);
        let alpha=1.-exp(-dt*total);
        light+=tr*alpha*white*c;
        tr*=1.-alpha;
        if tr<.004 {break;}
    }
    return light+tr*background_rgb;
}
fn reflected_uv(p:vec3f)->vec2f {
    return screen_uv(vec3f(p.x,2.*level()-p.y,p.z));
}
fn river_mirror(p:vec3f,d:vec3f,t:f32)->vec3f {
    let dims=vec2f(frame.size.xy);
    let origin=vec3f(eye().x,2.*level()-eye().y,eye().z);
    let forward=eye_direction()*vec3f(-1,1,-1);
    let speed=dot(forward,d);
    let first=dot(p-origin,forward);
    let fallback=outside(p,d)*1.16;
    if speed<.024 {return fallback;}
    var length_m=clamp(.92+.718*t,.26,7.9);
    var uv=reflected_uv(p+d*length_m);
    // Reflection depth resolves parallax across a rippled interface.
    // Discontinuities use the last valid projected distance.
    for(var i=0u;i<3u;i++){
        if any(abs(uv-.5)>vec2f(.5)) {break;}
        let z=textureLoad(RearZ,uv_pixel(uv),0);
        if z>=1. {length_m=29.;break;}
        let dist=(.006/(1.0001-z)-first)/speed;
        if dist<.002 {break;}
        length_m=clamp(mix(length_m,dist,.86),.002,26.);
        uv=reflected_uv(p+d*length_m);
    }
    var image=vec3f(0.);
    for(var j=0u;j<7u;j++){
        let xy=uv+polar(2.39996323*f32(j))*sqrt(f32(j))*.951/dims;
        let pixel=uv_pixel(xy);
        let c=textureLoad(Reflection,pixel,0);
        let z=textureLoad(RearZ,pixel,0);
        image+=select(fallback,c.rgb,z<1.);
    }
    let edge=max(abs(uv.x-.5),abs(uv.y-.5));
    let surface=mix(image/7.,fallback,smoothstep(.465,.5,edge));
    let pixel=(t+length_m)*extent().x*2./dims.x;
    return stream_in_air(surface,p,d,length_m,.047,pixel);
}

fn moist_air(rgb:vec3f,e:vec3f,d:vec3f,t:f32)->vec3f {
    let dist=min(24.,t);
    let density=Controls[5].w;
    if density<=0. {return rgb;}
    let count=u32(clamp(ceil(dist/.232),12.,84.));
    let dt=dist/f32(count);
    var tr=1.;
    var add=vec3f(0.);
    let g=.53;
    let phase=(1.-g*g)*pow(1.+g*g-2.*g*dot(d,sunlight()),-1.5);
    // Shift the entire quadrature between lens samples. The central
    // sample is an unjittered midpoint rule. No per-pixel white noise.
    let start=.5+.926*Sample[0].x;
    for(var j=0u;j<count;j++){
        let p=e+d*(dt*(f32(j)+start));
        let spray=exp(-.13*dot(p.xz-LIP.xz,p.xz-LIP.xz));
        let humid=.0054+.0091*exp(-.81*max(p.y-level(),0.));
        let sigma=density*(humid+.046*spray);
        let q=on_shadow_map(p);
        let visibility=.5*(depth_test(q+vec3f(.00063,-.00034,.0))+depth_test(q-vec3f(.00063,-.00034,.0)));
        let source=outside(p,UP)*(.189+.089*spray)+.327*key_rgb()*phase*visibility;
        let a=1.-exp(-sigma*dt);
        add+=tr*a*source;
        tr*=1.-a;
    }
    return rgb*tr+add;
}
