// SPDX-License-Identifier: Apache-2.0
//@import "ravine_rest.wgsl"
//@import "../../stdlib/lighting/water_column.wgsl"

fn scatter(f:vec2f) -> vec3f { return vec3f(.92,.95,.88)*f.x+vec3f(.32,.16,-.05)*f.y; }

fn shaft(p:vec3f) -> f32 {
    let roof = p.xz+SUN.xz*((8.4-p.y)/SUN.y);
    let slit = bell((roof.x-.35)/1.45)*bell((roof.y+13.4)/2.8);
    let rim = bell((roof.x-1.35)/.90)*bell((roof.y+10.2)/2.10);
    return (.39*slit+.12*rim)*smoothstep(.03,1.1,p.y);
}

// Both legs use the same transfer operator, stored as achromatic and
// warm in-scatter plus transmission. All distances are in world metres.
fn moist_air(eye:vec3f,d:vec3f,start:f32,end:f32,steps:u32) -> vec3f {
    if end<=start { return vec3f(0,0,1); }
    let dt = (end-start)/f32(steps);
    let t = rav_time();
    let g = .53;
    let phase = (1.-g*g)*pow(1.+g*g-2.*g*dot(d,SUN),-1.5);
    var tr = 1.;
    var fog = vec2f(0);
    for(var j=0u;j<steps;j++) {
        let p = eye+d*(start+(f32(j)+.5)*dt);
        let r = p-plunge();
        let drift = vec2f(.14*sin(4.*r.y-1.7*t),.23+.13*cos(2.*t-3.*r.y));
        let cloud = .41*exp(-1.47*dot(r.xz-drift,r.xz-drift)-2.23*r.y*r.y);
        let q = r.xz/vec2f(1.5,1.7);
        let plume = .34*exp(-dot(q,q)-max(0.,p.y-.3)*.30);
        let beam = shaft(p);
        let sigma = .0016+cloud+.21*plume+.079*beam;
        let weight = 1.-exp(-dt*sigma);
        var sun = 0.;
        if beam+plume+cloud>.003 {
            sun = SOLAR.y*rav_vis(p,UP)*(.66+.34*phase)*(beam+.53*plume+.16*cloud);
        }
        let source = .057+.39*cloud/sigma+.31*plume;
        fog += tr*weight*vec2f(source+sun,sun*(.62+.21*smoothstep(.3,4.7,p.y)));
        tr *= 1.-weight;
    }
    return vec3f(fog,tr);
}

@compute @workgroup_size(8,8,1) fn wave_cs(@builtin(global_invocation_id) id: vec3u) {
    if any(id.xy>=textureDimensions(WaveOut)) { return; }
    let xz = ORIGIN + STEP*vec2f(id.xy);
    let t = rav_time();
    let offset = xz-plunge().xz;
    let r = length(offset);
    let warp = 2.7*cw_value_noise2(xz*.72-vec2f(.08,.14)*t);
    var h = 0.;
    // Every mode lies below the 4 cm field cutoff. Slopes come from the reconstructed height.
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
        let q = offset/vec2f(.56,.39);
        let boil = cw_value_noise2(8.*offset-vec2f(0,3.1*t));
        let collar = exp(-.57*dot(q,q))*(.44+1.12*boil);
        h += .014*exp(-.68*r)*sin(10.*r-9.9*t+.43*warp)+.105*collar-.084*exp(-3.*dot(q,q));
        // Decaying air transported down the channel. The resolved contact
        // foam and short ring slopes are filtered per pixel in water_fs.
        let raft = plunge_foam(RAV_PLUNGE,xz,t,STEP).x;
        let tail = smoothstep(.08,.52,offset.y)*bell(offset.x/.71)*exp(-1.66*abs(offset.y));
        foam = saturate(vec3f(.49*raft+tail*boil,.72*raft,.71*collar+.31*tail));
    }
    textureStore(WaveOut,vec2i(id.xy),vec4f(h,foam));
}

struct FlowV { @builtin(position) clip:vec4f, @location(0) p:vec3f }
@vertex fn water_vs(@builtin(vertex_index) i:u32) -> FlowV {
    let q = i/6u;
    // ri_level uses exactly these even texels and this 00-11 diagonal.
    let ij = 2*(vec2i(vec2u(q%160u,q/160u))+vec2i(quad_uv(i)));
    let xz = ORIGIN+STEP*vec2f(ij);
    let p = vec3f(xz.x,textureLoad(Wave,ij,0).x,xz.y);
    return FlowV(rav_project(rav_camera(),p),p);
}

// Solve |air*(-V) + s*Tflat| = stored physical range. Only the ripple residual
// changes the sample coordinate, since solid_vs already lifts the flat-interface bed.
fn transmitted(c: SrCam, p: vec3f, v: vec3f, n: vec3f, raw: vec4f, depth: f32, sun:vec3f, g:CgLight) -> vec3f {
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
    var bed = select(vec3f(.063,.075,.047),raw.rgb,raw.a>0.);
    if all(uv>=vec2f(0)) && all(uv<vec2f(1)) {
        let tap = textureLoad(Opaque,vec2i(uv*vec2f(frame.size.xy)),0);
        if tap.a>distance(c.eye,p) && abs(tap.a-radius)<.05+.3*path { bed = tap.rgb; }
    }
    let column = water_column(0.,bent.y,0.,path,POOL_EXTINCTION,vec3f(.674,.352,.71));
    let fines = beach(p.xz)*(1.-smoothstep(.12,.83,depth));
    let sediment = mix(vec3f(.022,.121,.079),vec3f(.195,.137,.049),fines);
    let down = .28+.66*cg_sky(g,UP)+.14*sun;
    // Radiance / n² is continuous across the interface on the return path.
    return (bed*column.transmission+sediment*down*column.scatter)/1.777;
}

@fragment fn water_fs(i:FlowV) -> @location(0) vec4f {
    let p = i.p;
    let c = rav_camera();
    let dist = distance(c.eye,p);
    let v = unit(c.eye-p);
    let bank = bed_at(p.xz);
    let depth = p.y-bank.x;
    let f = ri_eval_field(Wave,p.xz,ORIGIN,STEP,0.,0.);
    let pixel = 2.*dist*c.tan_half_fov/(f32(frame.size.y)*max(.12,v.y));
    let slope = f.grad-bank.yz;
    let d = max(.05,length(slope));
    let rim = ri_meniscus_slope(depth/d,pixel)*smoothstep(0.,.015,depth)*slope/d;
    let pf = plunge_foam(RAV_PLUNGE,p.xz,rav_time(),pixel);
    let grad = f.grad/(1.+34.*pixel*pixel)+rim+pf.yz;
    let normal = unit(vec3f(-grad.x,1,-grad.y));
    let n = unit(normal+v*max(0.,-dot(normal,v)));
    let r = reflect(-v,n);
    // Derivatives must be taken by every lane, even on a partial shore quad.
    let dr = mat2x3f(dpdx(r),dpdy(r));
    let dp = mat2x3f(dpdx(p),dpdy(p));
    let raw = textureLoad(Opaque,vec2i(i.clip.xy),0);
    if (raw.a>0. && raw.a<=dist) || depth<=0. { discard; }

    let g = cg_sample(Bounce,Opening,Linear,p,UP);
    let sun = SOLAR*rav_vis(p,UP);
    let ambient = gorge_light(g,UP);
    let water = transmitted(c,p,v,n,raw,depth,sun,g);
    let bubbly = vec3f(.35,.49,.43)*(ambient+.21*sun);
    let body = mix(water,bubbly,f.air);

    let m = rav_mirror();
    let hit = pm_trace(m,Mirror,MirrorZ,p,r,dr,dp,5u);
    // A masked footprint sees the shaded crown. Never paste a separate
    // analytic waterfall over an occluding boulder or an off-screen ray.
    let beyond = vec3f(.028,.050,.021)+.24*g.bounce+SKY*cg_sky(g,r)*smoothstep(.06,.87,r.y);
    // A rejected ray can retain a positive path. Fade the entire air leg
    // with the hit, so neither mist nor attenuation leaks onto the canopy.
    var leg = vec3f(0.,0.,1.);
    if hit.confidence>0. { leg=moist_air(p,r,0.,min(hit.path,28.),10u); }
    let air = mix(beyond,scatter(leg.xy),hit.confidence);
    let fresnel = sr_fresnel_water(saturate(dot(v,n)));
    // Only the reflected leg sees mist here. finish_fs handles the shared eye ray.
    var rgb = pm_two_leg_composite(body,hit.rgb,air,leg.z*hit.confidence,fresnel,vec3f(0),1.);
    rgb += sun*hp_ggx(n,v,SUN,unit(v+SUN),.17+.14*f.air,.02037);
    let white = max(pf.x,f.cover);
    if white>.01 {
        let cell = cw_foam_cells(5.*(p.xz-vec2f(0,1.08)*rav_time()));
        let young = max(f.young,.81*pf.x);
        let cover = mix(young,white,saturate(1.5-2.8*(cell.y-cell.x)));
        let foam = cw_foam_shade(cover,young,.52*sun,ambient+.49*f.air*SKY,SUN,n);
        rgb = mix(rgb,foam.rgb+.24*pf.x*SKY,max(foam.a,.93*pf.x));
    }
    return vec4f(rgb,1.);
}

@vertex fn screen_vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(2.*vec2f(f32((i<<1u)&2u),f32(i&2u))-1.,0,1);
}

// Jagged crowns sit on two softer ridges behind the rear lip. Their angular
// positions remain fixed when the camera pans or the mirror reverses Y.
fn treeline(x:f32) -> f32 {
    let t = 87.*x;
    let h = rnd(bitcast<u32>(i32(floor(t)))+713u);
    return (.009+.026*h)*(1.-smoothstep(.06,.54,abs(fract(t)-.5)));
}

fn sky_eval(dir:vec3f) -> vec3f {
    let sun_c = saturate(dot(dir,SUN));
    let base = mix(vec3f(.34,.41,.39),vec3f(.26,.37,.48),smoothstep(.08,.68,dir.y));
    let sky = base+vec3f(.28,.26,.19)*pow(sun_c,6.)+vec3f(.22,.19,.14)*pow(sun_c,24.);
    let x = atan2(dir.x,-dir.z);
    let ridge = .18+.055*sin(3.4*x+.8)+.028*cos(7.8*x-1.2);
    let far = .38+.041*sin(10.3*x+.64)+.032*cos(17.*x)+.64*treeline(.73*x);
    let near = ridge+.037*sin(16.4*x-1.1)+treeline(x);
    let mist = vec3f(.263,.335,.321)+.024*sin(23.*x+1.5);
    let canopy = vec3f(.15,.20,.18)+vec3f(.10,.13,.11)*smoothstep(.0,.25,dir.y);
    let skyline = mix(mist,sky,smoothstep(far-.019,far+.025,dir.y));
    return min(vec3f(.65),mix(canopy,skyline,smoothstep(near-.005,near+.012,dir.y)));
}
@fragment fn sky_fs(@builtin(position) pos: vec4f) -> @location(0) vec4f {
    return vec4f(sky_eval(rav_ray(rav_camera(),pos.xy/vec2f(frame.size.xy))),0.);
}

@fragment fn mirror_sky_fs(@builtin(position) pos:vec4f) -> @location(0) vec4f {
    let uv = pos.xy/vec2f((frame.size.xy+1u)/2u);
    return vec4f(sky_eval(pm_ray_guarded(rav_mirror(),uv)),0.);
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
    let c = rav_camera();
    let uv = pos.xy/vec2f((frame.size.xy+1u)/2u);
    let dir = rav_ray(c,uv);
    let end = air_end(resolve_tap(vec2i(uv*vec2f(frame.size.xy)),c,dot(dir,c.fwd)).dist);
    return vec4f(moist_air(c.eye,dir,4.5,end,20u),end);
}

// AgX inset, log fit and outset from stdlib/post/optics.loft. The sRGB
// swapchain performs the transfer itself, so the returned values are linear.
fn agx_punchy_linear(hdr_in: vec3f, punch: f32, sat: f32) -> vec3f {
    let inset = mat3x3f(
        vec3f(0.842479062253094, 0.0423282422610123, 0.0423756549057051),
        vec3f(0.0784335999999992, 0.878468636469772, 0.0784336),
        vec3f(0.0792237451477643, 0.0791661274605434, 0.879142973793104));
    let outset = mat3x3f(
        vec3f(1.19687900512017, -0.0528968517574562, -0.0529716355144438),
        vec3f(-0.0980208811401368, 1.15190312990417, -0.0980434501171241),
        vec3f(-0.0990297440797205, -0.0989611768448433, 1.15107367264116));
    let x = clamp((log2(max(inset * max(hdr_in, vec3f(1e-6)), vec3f(1e-6))) + 12.47393) / 16.5, vec3f(0.0), vec3f(1.0));
    let x2 = x * x;
    let x4 = x2 * x2;
    let y = 15.5 * x4 * x2 - 40.14 * x4 * x + 31.96 * x4 - 6.868 * x2 * x + 0.4298 * x2 + 0.1191 * x - 0.00232;
    let base = clamp(outset * y, vec3f(0.0), vec3f(1.0));
    let punched = pow(max(base, vec3f(1e-6)), vec3f(max(punch, 0.1)));
    let lum = dot(punched, vec3f(0.2126, 0.7152, 0.0722));
    let vivid = clamp(vec3f(lum) + sat * (punched - vec3f(lum)), vec3f(0.0), vec3f(1.0));
    return pow(max(vivid, vec3f(1e-6)), vec3f(2.2));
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
        let air = scatter(sum.xy)/sum.w;
        rgb = rgb*(sum.z/sum.w)+select(1.,.45,h.dist==0.)*air;
    }
    if h.dist==0. { rgb=min(rgb,vec3f(.65)); }
    return vec4f(agx_punchy_linear(rgb*exp2(.40),1.20,1.16),1.);
}
