// SPDX-License-Identifier: Apache-2.0
//@import "site_common.wgsl"
//@import "../../stdlib/lighting/water_column.wgsl"

const EXTINCTION = vec3f(1.65, .72, .88);
const DOWNWELLING = vec3f(.72, .34, .42);
const WATER_IOR = 1. / CW_ETA_AIR_TO_WATER;

// Lateral position is constant along (dx/dz, 1), even around a bend.
fn stream_coord(xz:vec2f)->vec2f {
    return vec2f(xz.x-ns_creek_x(xz.y),xz.y-.43*seconds());
}

// Follow both sides of the exposed rocks into the next bend. The submerged
// toe of rock 11 redirects the flow but does not entrain air.
const WAKE_ROCKS = array(0u,1u,2u,5u,6u,7u,8u,9u,10u,11u,12u,14u);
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
    let curl=cw_value_noise2(stream*vec2f(1.9,1.05))-.5;
    let eddy=cw_value_noise2(stream*vec2f(3.2,1.9)+vec2f(0.,-.28*t))-.5;
    var wake=0.;
    var froth=0.;
    for(var i=0u;i<12u;i++) {
        let b=ns_boulder(WAKE_ROCKS[i]);
        let dz=xz.y-b.center.z;
        if abs(dz)>3.8*b.radii.x { continue; }
        let level=(ns_water_mean_y(b.center.z)-b.center.y)/b.radii.y;
        let radius=sqrt(b.radii.x*b.radii.z*max(.38,1.-level*level));
        let q=vec2f(lateral-b.center.x+ns_creek_x(b.center.z),dz)/radius;
        let bow=q+vec2f(0,.88);
        let arm=abs(q.x+.19*curl+.07*eddy)-1.03+.16*q.y;
        let tail=exp(-.64*(q.y-.74)*(q.y-.74));
        let rise=.023*exp(-2.8*dot(bow,bow))+.012*tail*exp(-12.*arm*arm);
        wake+=select(1.,.32,level>=1.)*radius*rise;
        if level<1. {
            froth+=.71*tail*exp(-57.*arm*arm)*smoothstep(-.48,.45,q.y);
        }
    }
    // Turbulence rises in the steep reaches, then trails downstream in stretched filaments.
    let drop=smoothstep(.035,.14,-grade(xz.y));
    let chute=drop*(1.-smoothstep(.82,1.48,abs(lateral)));
    let ribbons=cw_value_noise2(stream*vec2f(7.3,1.35)+vec2f(.68*curl,0));
    let lace=smoothstep(.08,.93,ribbons+.24*curl);
    let cover=1.-exp(-1.5*(froth+.72*chute)*(.12+1.12*lace));
    let young=cover*(.54+.30*chute+.13*lace);
    // Gravity-capillary dispersion, 4.2 to 22.95 rad/m. Independent low
    // frequency phase drift avoids the shared swirl of a warped coordinate.
    var h=wake+.011*chute*eddy;
    for(var i=0;i<6;i++) {
        let j=f32(i);
        let a=2.39996*j+.57;
        let axis=vec2f(cos(a),sin(a));
        let k=4.2*exp2(.49*j);
        let drift=.42*sin(dot(stream,vec2f(-axis.y,axis.x))*(1.13+.23*j)+2.68*j-(.22+.14*j)*t);
        let phase=k*dot(stream,axis)+drift+1.73*j-t*sqrt(k*(CW_G+CW_TENSION_OVER_RHO*k*k));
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
@fragment fn mirror_sky_fs(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let uv=px.xy/ceil(.5*resolution());
    return vec4f(ns_sky(pm_ray_guarded(ns_mirror(camera()),uv)),0.);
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
    let color = select(vec3f(.003,.014,.019),center.rgb,immersion>0.);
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
    // The bed already receives the downwelling beam. Integrate only the
    // return journey here, starting exactly on the displaced interface.
    let column=water_column(0.,dir.y,0.,sample_path.a,EXTINCTION,DOWNWELLING);
    let source=vec3f(.003,.014,.019)*(.74+.52*gi_opening);
    return (column.transmission*sample_path.rgb+column.scatter*source)/(WATER_IOR*WATER_IOR);
}

// A ripple can straddle two unrelated ranges at a silhouette. Recover the
// missing support from the unperturbed mirror ray on this same water plane.
fn creek_mirror(m:PmView,p:vec3f,r:vec3f,dr:mat2x3f,dp:mat2x3f)->PmHit {
    var hit=pm_trace(m,Mirror,MirrorZ,p,r,dr,dp,5u);
    let offset=pm_signed_dist(m.plane,p);
    if hit.confidence<1. && abs(offset)<.12 {
        let plane_p=p-offset*m.plane.n;
        let flat=pm_trace_depth(m,Mirror,MirrorZ,plane_p,rs_unit(plane_p-m.cam.eye),3u);
        let support=(1.-hit.confidence)*flat.confidence*(1.-smoothstep(.025,.12,abs(offset)));
        let weight=support/max(1e-6,support+hit.confidence);
        hit.rgb=mix(hit.rgb,flat.rgb,weight);
        hit.path=mix(hit.path,flat.path,weight);
        hit.confidence+=support;
    }
    return hit;
}

@fragment fn water_fs(f: WetV) -> @location(0) vec4f {
    let cam = camera();
    let p = f.p;
    let v = ns_unit(cam.eye-p,-cam.fwd);
    let pitch = grade(p.z);
    let w = ri_eval_field(Wave,p.xz,WAVE_ORIGIN,.05,ns_water_mean_y(p.z),pitch);
    // Damp only the ripple, so a flat pool still maps exactly to its mirror.
    // Differentiate the reflected ray before any depth rejection.
    let datum=vec2f(0,pitch);
    let ripple=w.grad-datum;
    let tilt=mix(.35,1.,saturate(v.y*2.2));
    let w_grad=tilt*ripple/(1.+1.4*length(ripple));
    let mirror_slope=datum+.40*w_grad;
    let mirror_n=rs_unit(vec3f(-mirror_slope.x,1,-mirror_slope.y));
    let r=reflect(-v,mirror_n);
    let dr=mat2x3f(dpdx(r),dpdy(r));
    let dp=mat2x3f(dpdx(p),dpdy(p));
    let center = textureLoad(Opaque,vec2i(f.clip.xy),0);
    let dist = distance(cam.eye,p);
    if center.a>0. && center.a<=dist { discard; }
    let bank = bed(p.xz);
    let depth = p.y-bank.p.y;
    if depth<=0. || abs(p.x-ns_creek_x(p.z))>ns_creek_half_width(p.z)+.68 { discard; }
    let foot = 2.*cam.tan_half_fov*dist/(resolution().y*max(.12,v.y));
    let shore = w.grad + bank.n.xz/max(.04,bank.n.y);
    let slope = max(.01,length(shore));
    let up = vec3f(0,1,0);
    let g = datum+w_grad+shore*(ri_meniscus_slope(depth/slope,foot)/slope);
    let raw = ns_unit(vec3f(-g.x,1,-g.y),up);
    let n = ns_unit(raw+v*max(0.,.001-dot(raw,v)),up);
    let bent = refract(-v,n,CW_ETA_AIR_TO_WATER);
    let back = cam.eye-center.a*v;
    let immersion = select(0.,waterline(back.xz)-back.y,center.a>0.);
    let film = select(depth,min(depth,immersion),immersion>0.);
    let gi = cg_sample(Bounce,Opening,Linear,p,up);
    let under = transmit(cam,p,bent,film,center,immersion,gi.opening);
    let hit=creek_mirror(ns_mirror(cam),p,r,dr,dp);
    let reflected=mix(ns_sky(r)*ns_cg_sky(gi,r),hit.rgb,hit.confidence);
    let leg=moist_air(p,r,hit.path,6u);
    let sun = NS_SUN_COL*shadow(p,up);
    let glint = hp_ggx(n,v,NS_SUN_DIR,ns_unit(v+NS_SUN_DIR,n),.16+.13*w.air,.02037);
    // A nearer mirror depth blocks the wick. Limit the point-source peak
    // for the finite luminous opening, preserving the flame's amber colour.
    let lan_d=NS_FLAME_POS+sway(.58)-p;
    let lan_l=rs_unit(lan_d);
    let visible=hit.confidence*smoothstep(-.25,-.07,hit.path-length(lan_d));
    let lan_spec=hp_ggx(mirror_n,v,lan_l,ns_unit(v+lan_l,mirror_n),.11,.02037)
                   *2.8/(.25+dot(lan_d,lan_d));
    let gold=vec3f(1.05,.56,.13)*visible*flicker()*lan_spec/(1.+lan_spec/.46);
    let uv = stream_coord(p.xz);
    let current=cw_value_noise2(uv*vec2f(14.,2.2)+.73*cw_value_noise2(uv*vec2f(3.1,.92)));
    let resolved=1.-smoothstep(.024,.10,foot);
    let thread=resolved*smoothstep(.66,.94,current);
    let lace=mix(.43,.13+.86*smoothstep(.31,.82,current),resolved);
    let foam = cw_foam_shade(w.cover,w.young,sun,NS_SKY_COL*gi.opening,NS_SUN_DIR,n);
    // Entrained bubbles scatter along the refracted path beneath the fine surface lace.
    let path = min(film,.18)/max(.6,-bent.y);
    let bubbles = 1.-exp(-1.48*path*w.air*smoothstep(.035,.14,-pitch));
    let body = mix(under,foam.rgb*vec3f(.42,.60,.56),bubbles);
    // The eye leg is integrated in finish_fs after shore antialiasing.
    let lit=pm_two_leg_composite(body,reflected,air_scatter(r,leg.xyz),leg.z,
                                 sr_fresnel_water(dot(n,v)),vec3f(0),1.);
    let streak=vec3f(.011,.024,.025)*(.48+gi.opening)*thread;
    let surface=mix(lit+glint*sun+gold+streak,foam.rgb,.42*lace*foam.a);
    // Match the already wet stone as the interface vanishes at the bank.
    let edge = smoothstep(0.,max(.021,1.65*foot*max(.12,v.y)),film);
    let shore_rgb = select(under,center.rgb,immersion>0.);
    return vec4f(mix(shore_rgb,surface,edge),1.);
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
    let uv=stream_coord(f.p.xz);
    let q=uv*vec2f(43,19)+.74*cw_value_noise2(uv*vec2f(8,1.4));
    let width=fwidth(q);
    if f.uv.y<=.08 { discard; }
    let opaque=textureLoad(Opaque,vec2i(f.clip.xy),0);
    if opaque.a>0. && opaque.a<=distance(camera().eye,f.p) { discard; }
    let cells=cw_foam_cells(q);
    let rim=1.-smoothstep(.026,.15,cells.y-cells.x);
    let mesh=mix(rim,.19,smoothstep(.23,.95,max(width.x,width.y)));
    let a=.20*smoothstep(.08,.65,f.uv.y)*mesh;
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

// Store sky and beam integrals, transmittance and range. The bilateral
// resolve applies the phase on the actual eye ray, even at leaf edges.
fn moist_air(origin:vec3f,rd:vec3f,dist:f32,steps:u32)->vec4f {
    let limit=min(29.,dist);
    var air=vec3f(0,0,1);
    if limit<=3.5 { return vec4f(air,limit); }
    let step_m=(limit-3.5)/f32(steps);
    for(var i=0u;i<steps;i++) {
        let stratum=f32(i)+.5+.24*sin(2.399963*f32(i));
        let p=origin+rd*(3.5+stratum*step_m);
        let low=(1.-smoothstep(1.4,6.2,p.y))*smoothstep(1.,9.,-p.z);
        let plume=(1.-smoothstep(.4,2.2,gap(p)))*smoothstep(.8,5.,-p.z);
        let trans=exp(-step_m*(.004+.018*low+.022*plume));
        let light=vec2f(.054+.041*low,(.67+.42*plume)*shadow(p,vec3f(0)));
        air=vec3f(air.xy+air.z*(1.-trans)*light,air.z*trans);
    }
    return vec4f(air,limit);
}
fn air_scatter(rd:vec3f,air:vec3f)->vec3f {
    let phase=ravine_hg_phase(dot(rd,NS_SUN_DIR),.53);
    let beam=NS_SUN_COL*vec3f(1.,.91,.72)*phase;
    return vec3f(.69,.80,.76)*air.x+beam*air.y;
}
@compute @workgroup_size(8,8,1) fn mist_cs(@builtin(global_invocation_id) id:vec3u) {
    let uv=(vec2f(id.xy)+.5)/vec2f(textureDimensions(AirOut));
    let cam=camera();
    let dist=wet_tap(vec2i(uv*resolution()),cam).dist;
    textureStore(AirOut,vec2i(id.xy),moist_air(cam.eye,ray(cam,uv),select(dist,29.,dist==0.),16u));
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
    if sum.w<.016 { return moist_air(cam.eye,rd,z,16u).xyz; }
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

// The geometric normal travels with the exact indirect RGB in a second
// target. Half floats represent every integer in the 45 x 45 chart exactly.
fn ns_unpack_normal(code:f32)->vec3f {
    let ij=vec2u(u32(code)%45u,u32(code)/45u);
    let uv=vec2f(ij)/22.-1.;
    let z=1.-abs(uv.x)-abs(uv.y);
    let fold=(1.-abs(uv.yx))*select(vec2f(-1),vec2f(1),uv>=vec2f(0));
    return rs_unit(vec3f(select(uv,fold,z<0.),z));
}
fn horizon_tap(cam:SrCam,xy:vec2f,p:vec3f,t:f32,n:vec3f,bias:f32,window:vec2f)->f32 {
    if any(xy<vec2f(0)) || any(xy>=resolution()) { return 0.; }
    let distance_m=textureLoad(Opaque,vec2i(xy),0).a;
    if distance_m<=0. || abs(distance_m-t)>window.y { return 0.; }
    let delta=cam.eye+distance_m*ray(cam,(floor(xy)+.5)/resolution())-p;
    let d=length(delta);
    let elevation=(dot(n,delta)-bias)/max(.0001,d);
    return saturate(elevation-.075)*(1.-smoothstep(window.x,window.y,d));
}
fn contact(cam:SrCam,xy:vec2f,rd:vec3f,t:f32,n:vec3f)->f32 {
    let p=cam.eye+rd*t;
    let pitch=2.*t*dot(rd,cam.fwd)*cam.tan_half_fov/resolution().y;
    let radius=min(vec2f(56,91),vec2f(.087,.276)/max(.000001,pitch));
    let bias=max(vec2f(.00061*t,.0034),vec2f(.41,.56)*pitch);
    var occ=vec2f(0);
    for(var i=0;i<8;i++) {
        let h=(f32(i)+.5)/8.;
        let a=2.39996323*f32(i);
        let inner=xy+vec2f(cos(a),sin(a))*(1.15+h*h*radius.x);
        let outer=xy+vec2f(cos(a+.736),sin(a+.736))*max(1.5,sqrt(h)*radius.y);
        occ.x+=horizon_tap(cam,inner,p,t,n,bias.x,vec2f(.006,.094));
        occ.y+=horizon_tap(cam,outer,p,t,n,bias.y,vec2f(.154,.362));
    }
    // A single ledge can cover both horizons. Count that shadow once.
    return 1.-min(.88,max(2.58*occ.x,2.276*occ.y)/8.);
}

// The swapchain performs the display encoding. Return linear RGB.
fn agx_punchy_linear(hdr_in:vec3f,punch:f32,sat:f32)->vec3f {
    let inset=mat3x3f(
        vec3f(.842479062253094,.0423282422610123,.0423756549057051),
        vec3f(.0784335999999992,.878468636469772,.0784336),
        vec3f(.0792237451477643,.0791661274605434,.879142973793104));
    let outset=mat3x3f(
        vec3f(1.19687900512017,-.0528968517574562,-.0529716355144438),
        vec3f(-.0980208811401368,1.15190312990417,-.0980434501171241),
        vec3f(-.0990297440797205,-.0989611768448433,1.15107367264116));
    let x=saturate((log2(max(inset*max(hdr_in,vec3f(1e-6)),vec3f(1e-6)))+12.47393)/16.5);
    let x2=x*x;
    let x4=x2*x2;
    let y=15.5*x4*x2-40.14*x4*x+31.96*x4-6.868*x2*x+.4298*x2+.1191*x-.00232;
    let base=saturate(outset*y);
    let punched=pow(max(base,vec3f(1e-6)),vec3f(max(punch,.1)));
    let lum=vec3f(dot(punched,vec3f(.2126,.7152,.0722)));
    let vivid=saturate(lum+sat*(punched-lum));
    return pow(max(vivid,vec3f(1e-6)),vec3f(2.2));
}

@fragment fn finish_fs(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let cam = camera();
    let p = vec2i(px.xy);
    let c = wet_tap(p,cam);
    let w = wet_tap(p-vec2i(1,0),cam);
    let e = wet_tap(p+vec2i(1,0),cam);
    let n = wet_tap(p-vec2i(0,1),cam);
    let s = wet_tap(p+vec2i(0,1),cam);
    let uv=px.xy/resolution();
    let rd=ray(cam,uv);
    var lit=c.rgb;
    if c.medium==0. && c.dist>0. {
        let ambient=textureLoad(IndirectLight,p,0);
        let visibility=contact(cam,px.xy,rd,c.dist,ns_unpack_normal(ambient.a));
        lit-=min(lit,ambient.rgb)*(1.-visibility);
    }
    let hdr = sr_aa(lit,w.rgb,e.rgb,n.rgb,s.rgb,c.dist,vec4f(w.dist,e.dist,n.dist,s.dist),
                    c.medium,vec4f(w.medium,e.medium,n.medium,s.medium));
    let air=mist_at(cam,uv,rd,c.dist);
    let rgb=(hdr+wick_aura(cam,rd,c.dist))*air.z+air_scatter(rd,air);
    return vec4f(agx_punchy_linear(rgb*exp2(.45),1.22,1.15),1.);
}
