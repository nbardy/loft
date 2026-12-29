// SPDX-License-Identifier: Apache-2.0
//@import "site_common.wgsl"

// Lateral position is constant along (dx/dz, 1), even around a bend.
fn stream_coord(xz:vec2f)->vec2f {
    return vec2f(xz.x-ns_creek_x(xz.y),xz.y-.43*seconds());
}
fn creek_extinction(depth:f32,tint:f32)->vec3f {
    return cw_absorption(tint)*mix(.78,1.,smoothstep(.36,.56,depth));
}

// No bow above the deeply submerged foreground cobble. The shallower toe
// downstream (slot 8) deflects the current without entraining air.
fn wake_site(i:u32)->vec4f {
    switch i {
        case 0u: { return vec4f(.84,.14,.92,0); }
        case 1u: { return vec4f(.53,-1.24,.67,0); }
        case 2u: { return vec4f(-2.19,-.53,.48,0); }
        case 3u: { return vec4f(-3.16,-3.82,.46,0); }
        case 4u: { return vec4f(.49,-3.75,.65,0); }
        case 5u: { return vec4f(-.86,-5.85,.51,0); }
        case 6u: { return vec4f(-2.56,-6.63,.58,0); }
        case 7u: { return vec4f(.95,-7.2,.52,0); }
        case 8u: { return vec4f(.60,2.94,.31,0); }
        case 9u: { return vec4f(-1.81,-9.63,.68,0); }
        default: { return vec4f(-.62,-10.55,.50,0); }
    }
}
@compute @workgroup_size(8,8,1) fn wave_cs(@builtin(global_invocation_id) id:vec3u) {
    let px=vec2i(id.xy);
    let xz=WAVE_ORIGIN+.05*vec2f(id.xy);
    let stream=stream_coord(xz);
    let lateral=stream.x;
    if abs(lateral)>ns_creek_half_width(xz.y)+.55 {
        textureStore(WaveOut,px,vec4f(0));
        return;
    }
    let t=seconds();
    let flow=normalize(vec2f(ns_creek_dx_dz(xz.y),1));
    let curl=cw_value_noise2(stream*vec2f(1.9,1.05))-.5;
    let eddy=cw_value_noise2(stream*vec2f(3.2,1.9)+vec2f(0.,-.28*t))-.5;
    var wake=0.;
    var froth=0.;
    for(var i=0u;i<11u;i++) {
        let b=wake_site(i);
        let delta=xz-b.xy;
        if abs(delta.y)>3.6*b.z || abs(delta.x)>2.65*b.z { continue; }
        let q=vec2f(dot(delta,vec2f(flow.y,-flow.x)),dot(delta,flow))/b.z;
        let bow=q+vec2f(0,.88);
        let arm=vec2f(abs(q.x+.16*curl)-.95-.20*q.y,q.y-.42);
        let roll=exp(-dot(arm,arm*vec2f(11,.74)));
        wake+=select(1.,.32,i==8u)*b.z*(.026*exp(-2.8*dot(bow,bow))+.014*roll);
        if i!=8u { froth+=roll*(.38+.26*smoothstep(.34,.73,b.z)); }
    }
    // Turbulence rises in the steep reaches, then trails downstream in stretched filaments.
    let drop=smoothstep(.035,.14,-grade(xz.y));
    let chute=drop*(1.-smoothstep(.82,1.48,abs(lateral)));
    let ribbons=cw_value_noise2(stream*vec2f(7.3,1.35)+vec2f(.68*curl,0));
    let lace=smoothstep(.08,.93,ribbons+.24*curl);
    let cover=1.-exp(-1.26*(froth+.76*chute)*(.38+.71*lace));
    let young=cover*(.32+.52*chute+.11*lace);
    // Stagger the phase so all six bands do not bend around the same eddy.
    let base_warp=.30*curl+.16*eddy;
    var h=wake+.011*chute*eddy;
    for(var i=0;i<6;i++) {
        let a=2.39996*f32(i)+.57;
        let k=4.2*exp2(.49*f32(i));
        let oct_warp=base_warp*cos(1.7*f32(i)+.8)+.12*sin(2.3*stream.x+1.9*f32(i));
        let phase=k*dot(stream,vec2f(cos(a),sin(a)))+oct_warp-t*sqrt(k*(CW_G+CW_TENSION_OVER_RHO*k*k));
        let amp=(.011+.012*cover)*select(1.,.55,i==5);
        h+=amp*sin(phase)/k;
    }
    textureStore(WaveOut,px,vec4f(h,cover,young,.54*young));
}

@vertex fn screen_vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(vec2f(f32((i<<1u)&2u),f32(i&2u))*2.-1.,0,1);
}
fn ns_sky(r: vec3f) -> vec3f {
    return mix(vec3f(.043,.082,.084),NS_SKY_COL,smoothstep(-.025,.57,r.y));
}
@fragment fn sky_fs(@builtin(position) px: vec4f) -> @location(0) vec4f {
    return vec4f(ns_sky(ray(camera(),px.xy/resolution())),0.);
}

struct WetV { @builtin(position) clip: vec4f, @location(0) p: vec3f, @location(1) uv: vec2f }
@vertex fn water_vs(@builtin(vertex_index) i: u32) -> WetV {
    let q = i/6u;
    let node = 2u*(vec2u(20u+q%72u,q/72u)+corner(i));
    let xz = WAVE_ORIGIN+.05*vec2f(node);
    let p = vec3f(xz.x,ns_water_mean_y(xz.y)+textureLoad(Wave,vec2i(node),0).r,xz.y);
    return WetV(project(camera(),p),p,xz);
}

// Bracket the bent ray on the bed triangles. The centre ray also catches
// submerged rock walls, which the bed chart alone cannot represent.
fn transmit(cam: SrCam, p: vec3f, dir: vec3f, depth: f32, center: vec4f, immersion: f32, gi_opening: f32) -> vec3f {
    let res = resolution();
    let slope = max(.1,-dir.y);
    let color = select(vec3f(.008,.017,.015),center.rgb,immersion>0.);
    let path = clamp(depth/slope,.001,1.8);
    var high = 1.8;
    var low = 0.;
    var s = .88*path;
    var sum = vec4f(0);
    var weight = 0.;
    var miss = 1.;
    for (var i=0; i<5; i++) {
        let q = p+s*dir;
        let clearance = q.y-bed(q.xz).p.y;
        let uv = sr_project(cam,q).xy;
        // An off-screen probe still brackets shallower, visible hits.
        if any(uv<vec2f(0)) || any(uv>=vec2f(1)) {
            high=s;
            s=.5*(low+high);
            continue;
        }
        let px = vec2i(uv*res);
        let tap = textureLoad(Opaque,px,0);
        let hit = cam.eye+tap.a*ray(cam,(vec2f(px)+.5)/res);
        // Use the displaced triangles used by solid_fs. A tolerance above
        // mean level admits the dry side of a stone at a passing trough.
        let wet = waterline(hit.xz)-hit.y;
        let below = tap.a>0. && wet>0. && dot(hit-p,dir)>0.;
        if below {
            let tol = .017+2.*cam.tan_half_fov*tap.a/res.y;
            let edge = min(uv,1.-uv)*res;
            let fit = 1.-smoothstep(.38*tol,3.2*tol,distance(hit,q));
            let trust = fit*smoothstep(0.,9.,min(edge.x,edge.y))*smoothstep(0.,.012,wet);
            sum+=trust*vec4f(tap.rgb,distance(hit,p));
            weight+=trust;
            miss*=1.-trust;
        }
        if clearance<0. || (below && tap.a<distance(q,cam.eye)) { high=s; } else { low=s; }
        let next = s+select(clearance,q.y-hit.y,below)/slope;
        s = select(.5*(low+high),next,next>low && next<high);
    }
    // The same normalized weights transport radiance and path length.
    // With no valid reprojection the centre retains exactly unit weight.
    let sample_path=(sum+miss*vec4f(color,path))/(weight+miss);
    let tint=.42+.19*smoothstep(.1,.6,sample_path.a);
    let tr=exp(-.83*sample_path.a*creek_extinction(sample_path.a*slope,tint));
    let scatter_floor = vec3f(.004,.017,.013)*(.60+.40*gi_opening);
    return mix(scatter_floor,sample_path.rgb,tr);
}

// A narrow wick can fit between coarse SSR probes. Only return actual visible
// firebox radiance with a matching position, including any post occlusion.
fn wick_hit(cam: SrCam, p: vec3f, r: vec3f) -> vec4f {
    let q = p+r*max(0.,dot(NS_FLAME_POS-p,r));
    if distance(q,NS_FLAME_POS)>.11 { return vec4f(0); }
    let uv = sr_project(cam,q).xy;
    if any(uv<vec2f(0)) || any(uv>=vec2f(1)) { return vec4f(0); }
    let px = vec2i(uv*resolution());
    let raw = textureLoad(Opaque,px,0);
    let pos = cam.eye+raw.a*ray(cam,(vec2f(px)+.5)/resolution());
    if distance(pos,q)>.048 || distance(pos.xz,NS_FLAME_POS.xz)>.045 { return vec4f(0); }
    // The eye and the mirror have different sight lines through the firebox.
    for (var i=1; i<13; i++) {
        let at = sr_project(cam,mix(p,q,f32(i)/13.));
        let solid = sr_solid(Opaque,cam,resolution(),vec2i(at.xy*resolution()),p.y);
        if solid.a>0. && solid.a<at.z-.012 { return vec4f(0); }
    }
    return vec4f(abs(raw.rgb),1.);
}

@fragment fn water_fs(f: WetV) -> @location(0) vec4f {
    let cam = camera();
    let p = f.p;
    let center = textureLoad(Opaque,vec2i(f.clip.xy),0);
    let dist = distance(cam.eye,p);
    if center.a>0. && center.a<=dist { discard; }
    let bank = bed(p.xz);
    let depth = p.y-bank.p.y;
    if depth<=0. || abs(p.x-ns_creek_x(p.z))>ns_creek_half_width(p.z)+.68 { discard; }
    let v = ns_unit(cam.eye-p,-cam.fwd);
    let pitch = grade(p.z);
    let w = ri_eval_field(Wave,p.xz,WAVE_ORIGIN,.05,ns_water_mean_y(p.z),pitch);
    let foot = 2.*cam.tan_half_fov*dist/(resolution().y*max(.12,v.y));
    let shore = w.grad + bank.n.xz/max(.04,bank.n.y);
    let slope = max(.01,length(shore));
    let up = vec3f(0,1,0);
    // Foreshortening hides ripple tilt before it hides the channel grade or bank meniscus.
    let tilt = mix(.35,1.,saturate(dot(up,v)*2.2));
    let w_grad = w.grad / (1. + 1.4*length(w.grad));
    let g = mix(vec2f(0,pitch),w_grad,tilt) + shore*(ri_meniscus_slope(depth/slope,foot)/slope);
    let raw = ns_unit(vec3f(-g.x,1,-g.y),up);
    let n = ns_unit(raw+v*max(0.,.001-dot(raw,v)),up);
    let bent = refract(-v,n,CW_ETA_AIR_TO_WATER);
    let back = cam.eye-center.a*v;
    let immersion = select(0.,waterline(back.xz)-back.y,center.a>0.);
    let film = select(depth,min(depth,immersion),immersion>0.);
    let gi = cg_sample(Bounce,Opening,Linear,p,up);
    let under = transmit(cam,p,bent,film,center,immersion,gi.opening);
    let r = reflect(-v,n);
    var hit = sr_ssr_hit(Opaque,cam,resolution(),p,r,18.,p.y);
    if hit.a==0. { hit = wick_hit(cam,p,r); }
    let sky = ns_sky(r)*ns_cg_sky(gi,r)+gi.bounce;
    // Bound both misses and silhouette hits by local canopy light. Round the clamp over ±.012.
    let calm = 1. - smoothstep(.07,.22,length(w_grad));
    let refl_rgb = mix(sky,hit.rgb,hit.a*calm*(.90-.27*w.air));
    let canopy_floor = vec3f(.024,.046,.041)+.42*sky;
    let knee = max(vec3f(0),.012-abs(refl_rgb-canopy_floor));
    let reflected = max(refl_rgb,canopy_floor)+knee*knee/.048;
    let sun = NS_SUN_COL*shadow(p,up);
    let glint = hp_ggx(n,v,NS_SUN_DIR,ns_unit(v+NS_SUN_DIR,n),.16+.13*w.air,.02037);
    let uv = stream_coord(p.xz);
    let lace = .15+.85*smoothstep(.12,.91,cw_value_noise2(uv*vec2f(21,3.5)));
    let foam = cw_foam_shade(w.cover,w.young,sun,NS_SKY_COL*gi.opening,NS_SUN_DIR,n);
    // Entrained bubbles scatter along the refracted path beneath the fine surface lace.
    let path = min(film,.18)/max(.6,-bent.y);
    let bubbles = 1.-exp(-2.4*path*w.air*smoothstep(.035,.14,-pitch));
    let body = mix(under,foam.rgb*vec3f(.42,.60,.56),bubbles);
    let lit = mix(body,reflected,sr_fresnel_water(dot(n,v))) + glint*sun;
    let surface = mix(lit,foam.rgb,.32*lace*foam.a);
    // SSR drops nearby hits within its origin bias. Fade the entire interface
    // to the already wet stone there, including sky, glints and whitewater.
    let edge = smoothstep(0.,max(.021,1.65*foot*max(.12,v.y)),film);
    let contact = select(under,center.rgb,immersion>0.);
    return vec4f(mix(contact,surface,edge),1.);
}

// Two 3.8 x 2.8 m subsets of the actual Wave triangulation. Only the aerated
// crests carry a second, millimetre-thin layer of drifting bubbles.
@vertex fn fall_vs(@builtin(vertex_index) i:u32)->WetV {
    let q=(i/6u)%1064u;
    let cell=select(vec2u(33,111),vec2u(44,63),i>=6384u)+vec2u(q%38u,q/38u)+corner(i);
    let xz=WAVE_ORIGIN+.1*vec2f(cell);
    let wave=textureLoad(Wave,vec2i(2u*cell),0);
    let p=vec3f(xz.x,ns_water_mean_y(xz.y)+wave.r+.003*wave.b,xz.y);
    return WetV(project(camera(),p),p,wave.gb);
}
@fragment fn fall_fs(f:WetV)->@location(0) vec4f {
    if f.uv.y<=.08 { discard; }
    let opaque=textureLoad(Opaque,vec2i(f.clip.xy),0);
    if opaque.a>0. && opaque.a<=distance(camera().eye,f.p) { discard; }
    let uv=stream_coord(f.p.xz);
    let cells=cw_value_noise2(uv*vec2f(43,7)+.74*cw_value_noise2(uv*vec2f(8,1.4)));
    let a=.068*smoothstep(.08,.73,f.uv.y)*smoothstep(.19,.84,cells);
    if a<=0. { discard; }
    return vec4f(.34*NS_SKY_COL+.12*shadow(f.p,RS_Y)*NS_SUN_COL,a);
}

struct WetTap { rgb: vec3f, dist: f32, medium: f32 }
fn wet_tap(px: vec2i, cam: SrCam) -> WetTap {
    let q = clamp(px,vec2i(0),vec2i(resolution())-1);
    let solid = textureLoad(Opaque,q,0);
    let wet = textureLoad(WaterLayer,q,0);
    var dist = solid.a;
    if wet.a>0. {
        let z = textureLoad(FlowZ,q,0);
        let view_z = cam.near_z*cam.far_z/(cam.far_z-z*(cam.far_z-cam.near_z));
        dist = view_z/max(.001,dot(ray(cam,(vec2f(q)+.5)/resolution()),cam.fwd));
    }
    return WetTap(mix(solid.rgb,wet.rgb,wet.a),dist,f32(wet.a>0.));
}

// Store two scattering integrals rather than three colours, leaving a channel
// for metric range. Resolve the view-dependent phase on the actual eye ray.
fn creek_air(cam:SrCam,rd:vec3f,dist:f32)->vec4f {
    let limit=min(29.,select(dist,29.,dist==0.));
    var air=vec3f(0,0,1);
    if limit<=3.5 { return vec4f(air,limit); }
    let step_m=(limit-3.5)/24.;
    for(var i=0;i<24;i++) {
        let stratum=f32(i)+.5+.24*sin(2.399963*f32(i));
        let p=cam.eye+rd*(3.5+stratum*step_m);
        let low=(1.-smoothstep(1.4,6.2,p.y))*smoothstep(1.,10.,-p.z);
        let trans=exp(-step_m*(.011+.041*low));
        let light=vec2f(.081+.052*low,.83*shadow(p,vec3f(0)));
        air=vec3f(air.xy+air.z*(1.-trans)*light,air.z*trans);
    }
    return vec4f(air,limit);
}
@compute @workgroup_size(8,8,1) fn mist_cs(@builtin(global_invocation_id) id:vec3u) {
    let uv=(vec2f(id.xy)+.5)/vec2f(textureDimensions(AirOut));
    let cam=camera();
    let dist=wet_tap(vec2i(uv*resolution()),cam).dist;
    textureStore(AirOut,vec2i(id.xy),creek_air(cam,ray(cam,uv),dist));
}
fn mist_at(cam:SrCam,uv:vec2f,rd:vec3f,dist:f32)->vec3f {
    if dist>0. && dist<=3.5 { return vec3f(0,0,1); }
    let size=vec2i(textureDimensions(Air));
    let xy=uv*vec2f(size);
    let z=min(29.,select(dist,29.,dist==0.));
    var sum=vec4f(0);
    for(var i=0;i<9;i++) {
        let q=vec2i(xy)+vec2i(i%3,i/3)-1;
        let a=textureLoad(Air,clamp(q,vec2i(0),size-1),0);
        let d=vec2f(q)+.5-xy;
        let w=exp2(-1.64*dot(d,d))*(1.-smoothstep(.02*z,.085*z,abs(a.w-z)));
        sum+=w*vec4f(a.xyz,1);
    }
    // One-pixel twigs have no compatible neighbour in the reduced image.
    if sum.w<.016 { return creek_air(cam,rd,dist).xyz; }
    return sum.xyz/sum.w;
}
fn wick_aura(cam:SrCam,rd:vec3f,dist:f32)->vec3f {
    let center=NS_FLAME_POS+sway(.58);
    let travel=dot(center-cam.eye,rd);
    if travel<=0. || (dist>0. && dist<travel-.14) { return vec3f(0); }
    let d=cam.eye+travel*rd-center;
    let rr=dot(d,d*vec3f(1,.43,1));
    if rr>.16 { return vec3f(0); }
    let halo=.32*exp(-112.*rr)+.059*exp(-26.*rr);
    return NS_FLAME_COL*halo*flicker()*(1.-smoothstep(.09,.16,rr));
}

@fragment fn finish_fs(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let cam = camera();
    let p = vec2i(px.xy);
    let c = wet_tap(p,cam);
    let w = wet_tap(p-vec2i(1,0),cam);
    let e = wet_tap(p+vec2i(1,0),cam);
    let n = wet_tap(p-vec2i(0,1),cam);
    let s = wet_tap(p+vec2i(0,1),cam);
    let hdr = sr_aa(c.rgb,w.rgb,e.rgb,n.rgb,s.rgb,c.dist,vec4f(w.dist,e.dist,n.dist,s.dist),
                    c.medium,vec4f(w.medium,e.medium,n.medium,s.medium));
    let uv=px.xy/resolution();
    let rd=ray(cam,uv);
    let air=mist_at(cam,uv,rd,c.dist);
    let beam=NS_SUN_COL*ravine_mist_phase(dot(rd,NS_SUN_DIR));
    let scatter=vec3f(.59,.78,1.04)*air.x+beam*air.y;
    let rgb=(hdr+wick_aura(cam,rd,c.dist))*air.z+scatter;
    let x=max(vec3f(0),1.42*rgb);
    let mapped=x*(2.51*x+.03)/(x*(2.43*x+.59)+.14);
    return vec4f(saturate(mapped),1.);
}
