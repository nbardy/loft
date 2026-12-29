// SPDX-License-Identifier: Apache-2.0
//@import "ravine_gorge.wgsl"

// One parcel clock for the sheet, reflected veil, foam and expanding rings.
fn discharge(u: f32, birth: f32) -> f32 {
    let streak = cw_value_noise2(vec2f(34.*u, 5.*birth));
    let jet = cw_value_noise2(vec2f(11.*u, 2.5*birth));
    return .25+.75*smoothstep(.19,.79,.59*jet+.41*streak);
}
const HAZE_SCALE = .56;
fn scatter(f:vec2f) -> vec3f { return vec3f(.92,.95,.88)*f.x+vec3f(.32,.16,-.05)*f.y; }
fn shaft(p:vec3f) -> vec2f {
    let roof=p.xz+SUN.xz*((8.4-p.y)/SUN.y);
    let slit=bell((roof.x-.55)/1.55)*bell((roof.y+11.8)/3.10);
    let rim=bell((roof.x-1.35)/.90)*bell((roof.y+10.2)/2.10);
    let beam=SOLAR.y*(.36*slit+.16*rim)*smoothstep(.03,1.1,p.y);
    return beam*vec2f(1.,slit*smoothstep(2.4,7.2,p.y));
}

@compute @workgroup_size(8,8,1) fn wave_cs(@builtin(global_invocation_id) id: vec3u) {
    let xz = ORIGIN + STEP*vec2f(id.xy);
    let t = rav_time();
    let offset = xz-plunge().xz;
    let r = length(offset);
    let warp = 2.7*cw_value_noise2(xz*.72-vec2f(.08,.14)*t);
    var h = 0.;
    // Every mode lies below the 5 cm grid cutoff. Slopes come from the reconstructed height.
    for (var i=0; i<8; i++) {
        let j = f32(i);
        let k = 4.2*exp2(.46*j);
        let a = j*2.39996+.51;
        let phase = k*dot(xz-vec2f(.035,.19)*t,vec2f(cos(a),sin(a))) + warp*sin(3.7*j+1.);
        h += (.018-.0015*j)*sin(phase-sqrt(k*(CW_G+CW_TENSION_OVER_RHO*k*k))*t)/k;
    }
    var wake = 0.;
    for (var i=0u; i<4u; i++) {
        let stone = rock(array(9u,14u,15u,16u)[i]);
        let d = xz-stone.xz;
        let edge = length(d)-stone.w;
        wake += .011*exp(-7.*edge*edge)*sin(12.*edge-4.2*d.y-3.6*t);
    }
    h += wake;
    var foam = vec3f(.22,.07,.025)*smoothstep(.003,.012,abs(wake));
    if r < 5. {
        let tau = ri_fall_tau(LIP.y,.21);
        let width = vec2f(.56,.39);
        let q = offset/width;
        let d2 = dot(q,q);
        let boil = cw_value_noise2(8.*offset-vec2f(0,3.1*t));
        let phase = 10.*r-9.9*t+.43*warp;
        let collar = exp(-.57*d2)*(.44+1.12*boil);
        h += .014*exp(-.68*r)*sin(phase)+.105*collar-.084*exp(-3.*d2);
        // Pre-roll a two-second history, including launches before animation time zero.
        var mass = vec3f(0);
        for (var j=0; j<8; j++) {
            let a = .25*(f32(j)+.5);
            let birth = t-tau-a;
            let d = offset-a*vec2f(.16*sin(5.*birth),1.08);
            let scale = width+vec2f(.24,.16)*a;
            let f = discharge(clamp(.5+d.x/WIDTH,.12,.88),birth);
            let w = (.12+.88*f)*(1.-smoothstep(1.5,2.,a))*exp(-dot(d/scale,d/scale));
            mass += w*(.55/(scale.x*scale.y))*exp(-a*vec3f(.85,1.75,2.19));
        }
        let ripple = smoothstep(.58,1.,sin(phase))*exp(-.93*r)*smoothstep(.42,.86,r);
        foam = 1.-exp(-mass*(.56+.84*boil)-collar*vec3f(4.6,3.2,2.8)-ripple*(.67+boil)*vec3f(1.,.62,.26));
    }
    textureStore(WaveOut,vec2i(id.xy),vec4f(h,foam));
}

struct FlowV { @builtin(position) clip: vec4f, @location(0) p: vec3f, @location(1) tau: f32 }
@vertex fn water_vs(@builtin(vertex_index) i: u32) -> FlowV {
    let q = i/6u;
    let ij = 2*(vec2i(i32(q%127u),i32(q/127u))+vec2i(quad_uv(i)));
    let xz = ORIGIN+STEP*vec2f(ij);
    let p = vec3f(xz.x,textureLoad(Wave,ij,0).x,xz.y);
    return FlowV(rav_project(rav_camera(),p),p,0.);
}

fn veil(p:vec3f,tau:f32) -> vec4f {
    let birth=rav_time()-tau;
    let u=.5+(p.x-LIP.x)/WIDTH-.033*tau*sin(5.*birth);
    let q=discharge(u,birth);
    let filament=cw_value_noise2(vec2f(48.*u,7.*birth));
    let white=saturate(.16+.39*tau+.38*filament+.19*q);
    let optical=(.38+.62*q)*(2.1+6.8*filament)/sqrt(2.*length(fall_vel()-UP*CW_G*tau));
    let light=SKY*(.50+.34*white)+SOLAR*mix(.68,1.,rav_vis(p,UP))*(.05+.085*white);
    // Advect the fringe with the parcels. Even the widest filaments fade inside the mesh.
    let fray=.12*(cw_value_noise2(vec2f(8.*u,23.*birth))-.5)+.08*(filament-.5);
    let edge=1.-smoothstep(-.11,.11,abs(u-.5)-fall_radius(tau)-fray);
    let alpha=edge*smoothstep(.018,.16+.09*(1.-q),tau)*(1.-exp(-optical));
    return vec4f(mix(vec3f(.24,.51,.46),vec3f(1),white)*light,alpha);
}

fn reflected(c: SrCam, p: vec3f, dir: vec3f, g: CgLight) -> vec3f {
    let res = vec2f(frame.size.xy);
    let hit = sr_fall_reflect_hit(p,dir,LIP,SPRAY_WIDTH,fall_vel(),LIP.y);
    let opening = cg_sky(g,dir);
    let crown = mix(vec3f(.012,.036,.016),vec3f(.100,.144,.030),saturate(.29+.6*dir.x+opening));
    var rgb = crown+.26*g.bounce+SKY*(opening*smoothstep(.06,.87,dir.y));
    var reach = 24.;
    if hit.w>0. {
        let q=p+dir*hit.z; let uv=sr_project(c,q).xy;
        let sheet=veil(q,hit.y); var w=sheet.a*smoothstep(0.,.19,q.y);
        if all(uv>=vec2f(0)) && all(uv<vec2f(1)) {
            let z=textureLoad(Opaque,vec2i(uv*res),0).a;
            if z>0. { w*=smoothstep(-.22,.07,z-distance(c.eye,q)); }
        }
        rgb=mix(rgb,sheet.rgb,.78*w);
        reach=mix(reach,hit.z,smoothstep(.02,.42,w));
    }
    let ssr=sr_ssr_hit(Opaque,c,res,p,dir,reach,p.y);
    let trust=smoothstep(-.01,.09,dir.y);
    // Opaque predates the mist pass. Sample its sun aperture along the reflected path.
    rgb+=.061*HAZE_SCALE*scatter(shaft(p+dir*clamp((p.z+15.)/max(.01,-dir.z),0.,reach)));
    return mix(rgb,ssr.rgb,.83*ssr.a*trust);
}

// Solve |air*(-V) + s*Tflat| = stored physical range. Only the ripple residual
// changes the sample coordinate, since solid_vs already lifts the flat-interface bed.
fn transmitted(c: SrCam, p: vec3f, v: vec3f, n: vec3f, raw: vec4f, depth: f32) -> vec3f {
    let flat = refract(-v,UP,CW_ETA_AIR_TO_WATER);
    let bent = refract(-v,n,CW_ETA_AIR_TO_WATER);
    let radius = max(distance(c.eye,p),raw.a);
    let air = min(radius,c.eye.y/max(.0001,v.y));
    let b = -air*dot(v,flat);
    let s = sqrt(max(0.,b*b+(radius-air)*(radius+air)))-b;
    let path = select(depth,s*(-flat.y),raw.a>0. && s>0.)/max(.15,-bent.y);
    let xz = c.eye.xz-air*v.xz+path*bent.xz;
    let y = sr_apparent_lift_y(c.eye.y,path*bent.y,distance(c.eye.xz,xz));
    let uv = sr_project(c,vec3f(xz.x,y,xz.y)).xy;
    var bed = raw.rgb;
    if all(uv>=vec2f(0)) && all(uv<vec2f(1)) {
        let tap = textureLoad(Opaque,vec2i(uv*vec2f(frame.size.xy)),0);
        if tap.a>distance(c.eye,p) && abs(tap.a-radius)<.05+.3*path { bed = tap.rgb; }
    }
    let trans = exp(-path*cw_absorption(mix(.14,.90,smoothstep(.08,.93,depth))));
    return mix(vec3f(.013,.044,.021),bed,trans);
}

@fragment fn water_fs(i: FlowV) -> @location(0) vec4f {
    let p = i.p;
    let c = rav_camera();
    let dist = distance(c.eye,p);
    let raw = textureLoad(Opaque,vec2i(i.clip.xy),0);
    if raw.a>0. && raw.a<=dist { discard; }
    let bank = bed_at(p.xz);
    let depth = p.y-bank.x;
    if depth<=0. { discard; }
    let f = ri_eval_field(Wave,p.xz,ORIGIN,STEP,0.,0.);
    let v = unit(c.eye-p);
    let pixel = 2.*dist*c.tan_half_fov/(f32(frame.size.y)*max(.12,v.y));
    let slope = f.grad-bank.yz;
    let d = max(.05,length(slope));
    let rim = ri_meniscus_slope(depth/d,pixel)*smoothstep(0.,.015,depth)*slope/d;
    let grad = f.grad/(1.+34.*pixel*pixel)+rim;
    let normal = unit(vec3f(-grad.x,1,-grad.y));
    let n = unit(normal+v*max(0.,-dot(normal,v)));
    let g = cg_sample(Bounce,Opening,Linear,p,UP);
    let reflection = reflected(c,p,reflect(-v,n),g);
    let sun = SOLAR*rav_vis(p,UP);
    let ambient = gorge_light(g,UP);
    let water = transmitted(c,p,v,n,raw,depth);
    let bubbly = vec3f(.35,.49,.43)*(ambient+.21*sun);
    var rgb = mix(mix(water,bubbly,f.air),reflection,sr_fresnel_water(max(0.,dot(v,n))));
    let half_dir = unit(v+SUN);
    let nh = saturate(dot(n,half_dir));
    let a2 = .0016+.01*f.air;
    let den = 1.-nh*nh*(1.-a2);
    rgb += sun*sr_fresnel_water(saturate(dot(v,half_dir)))*a2/(4.*CW_PI*max(.08,dot(v,n))*den*den);
    if f.cover>.04 {
        let cell = cw_foam_cells(5.*(p.xz-vec2f(0,1.08)*rav_time()));
        let cover = mix(f.young,f.cover,saturate(1.5-2.8*(cell.y-cell.x)));
        let foam = cw_foam_shade(cover,f.young,.52*sun,ambient+.49*f.air*SKY,SUN,n);
        let boil = bell(length((p.xz-plunge().xz)/vec2f(.82,.62)))*(.67+.33*cover);
        rgb = mix(rgb,foam.rgb+.39*boil*SKY,max(foam.a,.95*boil));
    }
    return vec4f(rgb,1.);
}

@vertex fn fall_vs(@builtin(vertex_index) i: u32) -> FlowV {
    let q=i/6u;
    let uv=(vec2f(vec2u(q%32u,q/32u))+quad_uv(i))/vec2f(32,64);
    let tau=uv.y*ri_fall_tau(LIP.y+.18,.21);
    let x=LIP.x+SPRAY_WIDTH*(uv.x-.5); let y=brink(x);
    let fold=cw_value_noise2(vec2f(9.*uv.x,4.*(rav_time()-tau)))-.5;
    // Bury the launch row in the same sampled ledge that occludes the falling sheet.
    let rim=support(3u,vec2f((x+6.)/12.,(y+3.)/rear_height(x))).p.z;
    let lip=vec3f(x,y,min(rim-.039,LIP.z-.032));
    let p=ri_fall_pos(lip,fall_vel()+vec3f(0,0,.17*fold),tau);
    return FlowV(rav_project(rav_camera(),p),p,tau);
}
@fragment fn fall_fs(i:FlowV) -> @location(0) vec4f {
    let z=textureLoad(Opaque,vec2i(i.clip.xy),0).a;
    if z>0. && z<=distance(rav_camera().eye,i.p) { discard; }
    let h=i.p.y-ri_level(Wave,i.p.xz,ORIGIN,STEP,0.);
    if h < -.004 { discard; }
    var col=veil(i.p,i.tau);
    col.a*=smoothstep(-.004,.067,h);
    if col.a<.02 { discard; }
    return col;
}

@vertex fn screen_vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(2.*vec2f(f32((i<<1u)&2u),f32(i&2u))-1.,0,1);
}
fn sky_eval(dir:vec3f) -> vec3f {
    let sun_c = saturate(dot(dir,SUN));
    let base = mix(vec3f(.94,.96,.86),vec3f(.66,.82,.95),saturate(dir.y));
    return base+SOLAR*(.45*pow(sun_c,10.)+.95*pow(sun_c,48.));
}
@fragment fn sky_fs(@builtin(position) pos: vec4f) -> @location(0) vec4f {
    return vec4f(sky_eval(rav_ray(rav_camera(),pos.xy/vec2f(frame.size.xy))),0.);
}

struct ResolveTap { rgb: vec3f, dist: f32, medium: f32 }
fn resolve_tap(px: vec2i, c: SrCam, cosine: f32) -> ResolveTap {
    let uv = clamp(px,vec2i(0),vec2i(textureDimensions(Opaque))-1);
    let raw = textureLoad(Opaque,uv,0);
    let wet = textureLoad(WaterLayer,uv,0);
    let rgb = wet.rgb+(1.-wet.a)*raw.rgb;
    if wet.a==0. { return ResolveTap(rgb,raw.a,0.); }
    let z = textureLoad(FlowZ,uv,0);
    let dist = c.near_z*c.far_z/((c.far_z-z*(c.far_z-c.near_z))*cosine);
    return ResolveTap(rgb,dist,1.);
}

fn air_end(dist:f32) -> f32 { return select(28.,min(28.,dist),dist>0.); }
@fragment fn mist_fs(@builtin(position) pos:vec4f) -> @location(0) vec4f {
    let c=rav_camera();
    let scale=vec2f(textureDimensions(Opaque))/vec2f(640,360);
    let dir=rav_ray(c,pos.xy/vec2f(640,360));
    let end=air_end(resolve_tap(vec2i(pos.xy*scale),c,dot(dir,c.fwd)).dist);
    if end<=4.5 { return vec4f(0,0,1,end); }
    let dt=(end-4.5)/24.; let t=rav_time();
    var tr=1.; var fog=vec2f(0);
    for(var j=0;j<24;j++) {
        let p=c.eye+dir*(4.5+(f32(j)+.5)*dt); let d=p-plunge();
        let drift=vec2f(.14*sin(4.*d.y-1.7*t),.23+.13*cos(2.*t-3.*d.y));
        let cloud=.58*exp(-1.47*dot(d.xz-drift,d.xz-drift)-2.23*d.y*d.y);
        let haze=.0038+.043*exp(-.074*dot(d.xz,d.xz)-.27*max(0.,d.y));
        let sigma=HAZE_SCALE*haze+cloud;
        let weight=1.-exp(-dt*sigma);
        fog+=tr*weight*(shaft(p)+vec2f(.066+.50*cloud/sigma,0.));
        tr*=1.-weight;
    }
    // Store humid scatter and its sunlit core separately from transmittance and range.
    return vec4f(fog,tr,end);
}

@fragment fn finish_fs(@builtin(position) pos: vec4f) -> @location(0) vec4f {
    let c = rav_camera();
    let px = vec2i(pos.xy);
    let dir = rav_ray(c,pos.xy/vec2f(frame.size.xy));
    let cosine = dot(dir,c.fwd);
    let h = resolve_tap(px,c,cosine);
    let w = resolve_tap(px-vec2i(1,0),c,cosine);
    let e = resolve_tap(px+vec2i(1,0),c,cosine);
    let n = resolve_tap(px-vec2i(0,1),c,cosine);
    let s = resolve_tap(px+vec2i(0,1),c,cosine);
    let ranges=vec4f(w.dist,e.dist,n.dist,s.dist);
    let media=vec4f(w.medium,e.medium,n.medium,s.medium);
    var rgb=sr_aa(h.rgb,w.rgb,e.rgb,n.rgb,s.rgb,h.dist,ranges,h.medium,media);
    if h.medium>0. && c.eye.y+dir.y*h.dist<.20 {
        let k=media*(1.-smoothstep(vec4f(.008),vec4f(.035),abs(ranges/h.dist-1.)));
        let delta=k.x*(w.rgb-rgb)+k.y*(e.rgb-rgb)+k.z*(n.rgb-rgb)+k.w*(s.rgb-rgb);
        rgb+=.14*smoothstep(2.,7.,h.dist)*delta;
    }
    let end=air_end(h.dist);
    if end>4.5 {
        let size=vec2i(textureDimensions(Air));
        let q=pos.xy*vec2f(size)/vec2f(frame.size.xy);
        let wx=quadratic(fract(q.x)); let wy=quadratic(fract(q.y));
        // A subpixel silhouette with no matching guide retains clear air.
        var sum=vec4f(0,0,.0001,.0001);
        for(var j=0;j<9;j++) {
            let coord=clamp(vec2i(q)+vec2i(j%3,j/3)-1,vec2i(0),size-1);
            let a=textureLoad(Air,coord,0);
            let weight=wx[j%3]*wy[j/3]*(1.-smoothstep(.022,.11,abs(a.w-end)/end));
            sum+=weight*vec4f(a.xyz,1);
        }
        rgb=(rgb*sum.z+scatter(sum.xy))/sum.w;
    }
    let x = max(vec3f(0),1.08*rgb);
    let mapped = (x*(2.51*x+.03))/(x*(2.43*x+.59)+.14);
    return vec4f(saturate(mapped),1.);
}
