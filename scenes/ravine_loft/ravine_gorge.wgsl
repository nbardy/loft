// SPDX-License-Identifier: Apache-2.0
//@import "ravine_rest.wgsl"
//@import "../../stdlib/materials/continuum_nature_pages.wgsl"
//@import "../../stdlib/materials/karst_solid_bake.wgsl"
//@import "../../stdlib/materials/stream_sand.wgsl"
//@import "../../stdlib/lighting/sphere_occlusion.wgsl"

@group(3) @binding(3) var ContactZ: texture_depth_2d;

struct SolidV {
    @builtin(position) clip:vec4f, @location(0) p:vec4f, @location(1) n:vec4f,
    @location(2) @interpolate(flat) id:u32,
}
@vertex fn solid_shadow_vs(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
    return sun_clip(pos(vertex_record(chart_id(i/6u,false),i)).xyz);
}

fn solid_vertex(i:u32) -> SolidV {
    let id = chart_id(i/6u,false);
    let k = vertex_record(id,i);
    let p = pos(k);
    let c = rav_camera();
    var shown = p.xyz;
    shown.y = sr_apparent_lift_y(c.eye.y,p.y,distance(c.eye.xz,p.xz));
    return SolidV(rav_project(c,shown),p,normal_ao(k),id);
}

@vertex fn solid_vs(@builtin(vertex_index) i:u32) -> SolidV { return solid_vertex(i); }
@vertex fn contact_vs(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
    return solid_vertex(i).clip;
}
@vertex fn mirror_solid_vs(@builtin(vertex_index) i:u32) -> SolidV {
    let id = chart_id(i/6u,false);
    let k = vertex_record(id,i);
    let p = pos(k);
    return SolidV(pm_clip(rav_mirror(),p.xyz),p,normal_ao(k),id);
}

// Resolve both hemispherical tests against the opaque terrain before
// lighting. This keeps the key, transmission and reflected glints intact.
fn contact(c:SrCam,pixel:vec2f,p:vec3f,n:vec3f) -> f32 {
    if p.y<=0. { return 1.; }
    let size = vec2f(frame.size.xy);
    let z = dot(p-c.eye,c.fwd);
    let pitch = 2.*c.tan_half_fov*z/size.y;
    let radii = min(vec2f(56.,91.),vec2f(.087,.276)/max(.00001,pitch));
    var occ = vec2f(0);
    for(var j=0u;j<16u;j++) {
        let k = j/8u;
        let h = (f32(j%8u)+.5)/8.;
        let theta = 2.39996323*f32(j%8u)+.736*f32(k);
        let offset = select(1.15+h*h*radii.x,max(1.5,sqrt(h)*radii.y),k==1u);
        let q = floor(pixel+vec2f(cos(theta),sin(theta))*offset)+.5;
        if any(q<vec2f(0)) || any(q>=size) { continue; }
        let depth = pm_view_z(c,textureLoad(ContactZ,vec2i(q),0));
        if abs(depth-z)>select(.113,.364,k==1u) { continue; }
        let uv = (2.*q/size-1.)*c.tan_half_fov;
        let delta = c.eye-p+depth*(c.fwd+uv.x*c.aspect*c.right-uv.y*c.up);
        let len = length(delta);
        let bias = select(max(.00061*z,.41*pitch),max(.0034,.56*pitch),k==1u);
        let cosine = saturate((dot(delta,n)-bias)/max(.0001,len)-.074);
        let fade = select(smoothstep(.006,.094,len),smoothstep(.154,.362,len),k==1u);
        occ[k] += cosine*(1.-fade);
    }
    // A ledge can occlude the same sky at both scales.
    return mix(1.,1.-min(.88,max(2.58*occ.x,2.276*occ.y)/8.),smoothstep(0.,.032,p.y));
}

fn sand_visibility(p:vec3f,n:vec3f) -> f32 {
    let tile = min(vec2u(saturate(bed_uv(p.xz))*vec2f(BANK_TILES)),BANK_TILES-1u);
    let mask = vec4u(pos(BANK_MASK_BASE+tile.x+BANK_TILES.x*tile.y));
    var visibility = 1.;
    for(var k=0u;k<4u;k++) {
        var bits = mask[k];
        while bits!=0u {
            let j = 24u*k+firstTrailingBit(bits);
            bits &= bits-1u;
            var delta:vec3f;
            var axis = UP;
            var radii:vec2f;
            if j<72u {
                let base = chart(23u+j).base;
                let top = pos(base).xyz;
                let bottom = pos(base+1u).xyz;
                delta = .5*(top+bottom)-p;
                axis = unit(top-bottom);
                let s = stone(j);
                radii = vec2f(sqrt(s.z*s.w),.5*distance(top,bottom));
            } else {
                let b = rock(j-72u);
                delta = b.xyz-p;
                radii = b.w*vec2f(1.10,rock_axes(j-72u).y);
            }
            let d2 = dot(delta,delta);
            if d2<1e-8 || d2>=16.*radii.x*radii.x { continue; }
            let d = delta*inverseSqrt(d2);
            // Radial support at contact, projected area further away.
            let r = inverseSqrt(mix(1./wh_sq(radii.x),1./wh_sq(radii.y),wh_sq(dot(axis,d))));
            let ratio = sqrt(d2)/radii.x;
            let radius = mix(r,radii.x*sqrt(radii.y/r),smoothstep(1.,3.,ratio));
            let block = sphere_occlusion(clamp(dot(n,d),-1.,1.),min(1.,radius*inverseSqrt(d2)));
            visibility *= 1.-block*(1.-smoothstep(2.6,4.,ratio));
        }
    }
    return visibility;
}

// Five bounded steps from the eye side, then interpolate the first crossing.
// Fade the tangent travel before the projection can diverge at a silhouette.
fn trace_relief(p:vec3f,n:vec3f,v:vec3f,key:u32,fp:f32,amount:f32) -> vec3f {
    let nv = dot(n,v);
    let travel = amount*smoothstep(.06,.32,nv)*(1.-smoothstep(.003,.012,fp));
    let span = (v-n*nv)*travel/max(.23,nv);
    var prev = .015;
    for(var j=1u;j<=5u;j++) {
        let h = .015-.006*f32(j);
        let diff = h-karst_crust(p+span*h,key,fp).w;
        if diff<=0. { return p+span*(h+.006*saturate(-diff/max(.000001,prev-diff))); }
        prev = diff;
    }
    return p-.015*span;
}

struct GorgeSurface {
    rho:vec3f, normal:vec3f, rough:f32, ao:f32, horizon:f32,
    film:vec3f, film_rough:f32, wet:f32, coat:f32,
}

fn sand_surface(hit:CnHit) -> GorgeSurface {
    let s = stream_sand(hit.p_m,hit.ng,hit.clearance_m,hit.fp.width_m,17u);
    // stream_sand already accounts for saturation of the pores in its RGB.
    return GorgeSurface(s.albedo,s.normal,s.rough,s.cavity*sand_visibility(hit.p_m,hit.ng),
                        1.,s.film_normal,s.film_rough,s.wet,s.coat);
}

fn limestone(hit:CnHit,id:u32,v:vec3f,l:vec3f) -> GorgeSurface {
    let p = hit.p_m;
    let n = hit.ng;
    let key = hit.seed;
    let fp = max(.00005,.5*hit.fp.width_m+.5*hit.fp.min_axis_m);
    let colony = .5+.5*bcc_noise(p*4.5,7u).x;
    let tuft = .5*bcc_noise(p*36.,19u).x*(1.-smoothstep(.009,.033,fp));
    // Never use a triangle cross product as a chart weight or colony normal.
    let cover = smoothstep(.32,.76,hit.retention+.55*(colony-.5)+.24*tuft+.11*(n.y-.2))
                *smoothstep(.022,.153,p.y);
    let bare = 1.-cover;
    var surf_hit = hit;
    var joint = vec4f(0);
    var dj = vec2f(0);
    var q = p;
    var crust = vec4f(0);
    let relief = .67*bare*select(1.,.25,id>=23u)*(1.-smoothstep(.005,.012,fp));
    if relief>.001 {
        q = trace_relief(p,n,v,key,fp,relief);
        crust = relief*karst_crust(q,key,fp);
    }
    surf_hit.p_m = q;
    if id>=5u && id<23u {
        let b = rock(id-5u);
        let axes = b.w*rock_axes(id-5u);
        joint = bedrock_joint(q-b.xyz,axes,key);
        let slope = br_bed(q.xz-b.xz,axes,br_key(key)).xyz;
        dj = (transpose(continuum_surface_frame(n))*unit(UP-slope)).xy;
    } else if id<5u {
        // The same inclined fault continues from the wall into the arch.
        let dip = vec3f(.22,3.35,-.18);
        let fold = bcc_noise(.95*q,41u);
        let phase = dot(q,dip)+.72*fold.x;
        let grad = dip+.684*fold.yzw;
        let rate = max(.1,length(grad));
        joint = vec4f((2.*fract(.5*phase)-1.)/rate,.83,smoothstep(.46,.83,colony),.57);
        dj = (transpose(continuum_surface_frame(n))*(grad/rate)).xy;
    }
    var base:ContinuumTexel;
    if bare>0. { base=cn_karst(surf_hit,joint,dj); }
    var pad = cn_moss(hit,cover);
    pad.pigment_phase = vec4f(pad.pigment_phase.rgb*mix(vec3f(.63,.64,1.02),
                                     vec3f(.93,.79,.93),colony),pad.pigment_phase.a);
    let surf = cn_finish(hit,base,pad,cover,0.,n);
    // Rotate the solid independently of the donor charts, with one phase per block.
    let origin = .512*unpack4x8unorm(key).xyz;
    let s = ks_sample_grad(q,origin,km_cut,KS_DEFAULT_TILE_M,fp,key);
    let amp = bare*select(.009,.004,id>=23u);
    let shell = ks_apply_surface(s,n,amp,KS_DEFAULT_TILE_M,surf.rough,l);
    let horizon = ks_micro_horizon(s,amp,l);
    let slope = km_tangent(crust.xyz,n)-km_tangent(shell.xyz,n)/max(.15,dot(shell.xyz,n));
    let detail = surf.normal-slope*max(0.,dot(n,surf.normal));
    let normal = unit(detail+v*max(0.,.015-dot(detail,v)));
    let fabric = (.76+.46*s.b)*(1.-.23*s.dissolution);
    var body = mix(surf.albedo,surf.albedo*fabric,bare);
    body = mix(body,vec3f(.208,.098,.036),.52*bare*s.ochre);
    body = mix(body,vec3f(.485,.433,.337),.81*bare*s.inclusion);
    if id>=23u { body *= mix(vec3f(.34,.44,.51),vec3f(1.38,1.24,1.05),rnd(id)); }
    let pore = saturate(surf.pore+.48*bare*(s.r-.5)+crust.w*16.);
    let wet = ri_wet_shelf(hit.clearance_m,pore,hit.moisture,1.);
    let band = 1.-smoothstep(.22,.30,hit.clearance_m+.042*(pore-.5));
    let saturation = max(band,wet.x);
    let coat = max(wet.y,band*smoothstep(0.,.025,hit.clearance_m))*(1.-.63*cover);
    return GorgeSurface(body*(1.-.62*saturation),normal,shell.w,surf.ao*mix(1.,s.g,bare),
                        mix(1.,horizon,bare),unit(mix(n,normal,.25)),.08+.06*pore,saturation,coat);
}

fn solid_light(i:SolidV,c:SrCam,view_size:vec2f,ao:f32) -> vec4f {
    let p = i.p.xyz;
    let n = unit(i.n.xyz);
    let v = unit(c.eye-p);
    let footprint = aniso_world_fp(c.eye,c.fwd,c.right,c.up,c.tan_half_fov,c.near_z,view_size,p,n);
    let fp = footprint.width_m;
    let g = cg_sample(Bounce,Opening,Linear,p,n);
    var h = p.y;
    if h<.49 { h-=ri_level(Wave,p.xz,ORIGIN,STEP,0.)*(1.-smoothstep(.35,.49,h)); }
    let spray = .48*bell(distance(p,plunge())/2.12)+.63*bell(distance(p,LIP)/1.08);
    var l = SUN;
    var entry = p;
    var flux = SOLAR;
    var bias_n = n;
    if h<0. {
        let flat = refract(-SUN,UP,CW_ETA_AIR_TO_WATER);
        // h is negative below water. Backtrack opposite to the descending sun ray.
        let q = p.xz-h*flat.xz/flat.y;
        let f = ri_eval_field(Wave,q,ORIGIN,STEP,0.,0.);
        let wn = unit(vec3f(-f.grad.x,1,-f.grad.y));
        l = -refract(-SUN,wn,CW_ETA_AIR_TO_WATER);
        let sun_leg = max(0.,f.h-p.y)/max(.1,l.y);
        entry = p+sun_leg*l;
        bias_n = UP;
        let transmitted_sun = (1.-f.cover)*(1.-sr_fresnel_water(dot(SUN,wn)));
        flux *= transmitted_sun*exp(-sun_leg*POOL_EXTINCTION)*max(0.,SUN.y-dot(SUN.xz,f.grad))/max(.1,l.y);
    }
    let vis = rav_vis(entry,bias_n);
    if h<0. && vis>0. { flux *= ri_caustic(Wave,p,n,SUN,ORIGIN,STEP,0.,0.,fp); }
    let hit = CnHit(p,n,cn_world_fp_to_mf(footprint),stone_seed(i.id),h,spray,i.p.w);
    var m:GorgeSurface;
    if i.id==0u { m=sand_surface(hit); }
    else { m=limestone(hit,i.id,v,l); }

    let half_v = unit(v+l);
    let f0 = mix(.04,.0035,m.wet);
    let direct = flux*(vis*m.horizon*smoothstep(-.04,.06,dot(n,l)));
    let diffuse = m.rho*((1.-f0)/RS_PI);
    let key = direct*(diffuse*saturate(dot(m.normal,l))+hp_ggx(m.normal,v,l,half_v,m.rough,f0));
    let ni = unit(mix(n,m.normal,.52));
    let visibility = m.ao*i.n.w*ao;
    let indirect = m.rho*(1.-f0)*visibility*(gorge_light(g,ni)+sandbar_bounce(p,ni));
    var rgb = key+indirect;
    if m.coat>0. {
        let r = reflect(-v,m.film);
        let sky = SKY*(cg_sky(g,r)*smoothstep(.03,.40,r.y));
        let env = (vec3f(.024,.036,.019)+.27*g.bounce+sky)*visibility;
        let fv = hp_fresnel(.02037,dot(m.film,v));
        let fl = hp_fresnel(.02037,dot(m.film,l));
        let glint = hp_ggx(m.film,v,l,half_v,m.film_rough,.02037);
        let film = (1.-fv)*((1.-fl)*key+indirect)+direct*glint+fv*env;
        rgb = mix(rgb,film,m.coat);
    }
    return vec4f(rgb,distance(c.eye,p));
}

@fragment fn solid_fs(i:SolidV) -> @location(0) vec4f {
    let c = rav_camera();
    return solid_light(i,c,vec2f(frame.size.xy),contact(c,i.clip.xy,i.p.xyz,unit(i.n.xyz)));
}
@fragment fn mirror_solid_fs(i:SolidV) -> @location(0) vec4f {
    if i.p.y<0. { discard; }
    let m = rav_mirror();
    return solid_light(i,m.cam,vec2f((frame.size.xy+1u)/2u)/m.guard,1.);
}
