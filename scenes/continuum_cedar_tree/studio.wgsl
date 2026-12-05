{{CORE}}
{{BANK}}
{{LATTICE_SRC}}
{{GRAD}}
{{SPECTRA}}
{{FILTER}}
{{ATOMS}}
{{DFG}}
{{PBR}}
{{SURFACE}}
{{STUDY}}
{{OBSERVATION}}
{{BARK}}
{{SOFTBOXES}}
{{BSDF}}
{{CHART}}

@group(1) @binding(2) var<storage,read> CedarCuts: array<CedarCutRow>;

fn cut_sample(i: u32,j: u32) -> f32 {
    let row = CedarCuts[i];
    let word = select(row.lo,row.hi,j==2u);
    return f32((word>>(16u*(j&1u)))&65535u)*(DEPTH_M/65535.);
}

fn cedar_cut(uv: vec2f,period: f32,side: f32,id: u32) -> f32 {
    // Depth slip inclines the wall through the shell. The atlas is periodic
    // in azimuth and interpolated in metres, independent of pixel footprint.
    let u = uv.x+.30*clamp(-side,0.,DEPTH_M);
    let q = vec2f(fract(u/period)*f32(CUT_RES),saturate((uv.y-CUT_Y0)/CUT_SPAN_Y)*f32(CUT_RES-1u));
    let lo = vec2u(floor(q));
    let hi = vec2u((lo.x+1u)%CUT_RES,min(lo.y+1u,CUT_RES-1u));
    let j = id-1u;
    let a = cut_sample(lo.y*CUT_RES+(lo.x%CUT_RES),j);
    let b = cut_sample(lo.y*CUT_RES+hi.x,j);
    let c = cut_sample(hi.y*CUT_RES+(lo.x%CUT_RES),j);
    let d = cut_sample(hi.y*CUT_RES+hi.x,j);
    let f = fract(q);
    return mix(mix(a,b,f.x),mix(c,d,f.x),f.y);
}

{{SCULPT}}
{{FINISH}}
{{FOREST}}

struct CedarHit { p: vec3f, ng: vec3f, t: f32, id: u32 }

fn trace(o: vec3f,d: vec3f,limit: f32,carve: bool,want_normal: bool,forest: bool) -> CedarHit {
    var hit = CedarHit(vec3f(0),vec3f(0,1,0),limit,0u);
    if d.y<-.00001 {
        let floor_t = (select(-.222,-.018,forest)-o.y)/d.y;
        if floor_t>0. && floor_t<limit { hit=CedarHit(o+d*floor_t,hit.ng,floor_t,FLOOR); }
    }
    // Slab test keeps open studio rays out of the field. Clamp the
    // denominator without changing the sign of near-parallel directions.
    let dir = select(-max(abs(d),vec3f(1e-8)),max(abs(d),vec3f(1e-8)),d>=vec3f(0));
    let lo = (vec3f(-2.25,-.242,-1.62)-o)/dir;
    let hi = (vec3f(2.25,4.755,1.78)-o)/dir;
    let enter = min(lo,hi);
    let exit = max(lo,hi);
    var t = max(0.,max(enter.x,max(enter.y,enter.z)));
    let end = min(hit.t,min(exit.x,min(exit.y,exit.z)));
    for (var j=0u;j<1100u && t<end;j++) {
        let p = o+d*t;
        let s = scene_field(p,carve,forest);
        if s.value<HIT_M {
            hit = CedarHit(p,hit.ng,t,s.id);
            if want_normal { hit.ng=scene_normal(p,carve,s.id); }
            return hit;
        }
        t += s.step_m;
    }
    return hit;
}

fn hit_material(h: CedarHit,fp: MaterialFootprint,seed: u32,clay: bool,carve: bool,forest: bool) -> CedarSurface {
    if h.id==FLOOR && forest { return forest_floor(h.p,h.ng,fp); }
    return material(h.p,h.ng,h.id,fp,seed,clay,carve);
}

fn cedar_direct(h: CedarHit,s: CedarSurface,wo: vec3f,xi: vec4f,rig: u32,carve: bool) -> vec3f {
    let rake = rig==1u;
    let forest = rig==2u;
    let primary = select(.73,.86,rake);
    var index = 0u;
    var probability = primary;
    if xi.x>=primary {
        index=1u;
        probability=select(.13,.14,rake);
        if !rake && xi.x>=.86 { index=2u; probability=.14; }
    }
    var c = sheet_card(index,rake,false);
    if forest {
        c = SheetCard(FOREST_SUN,vec2f(.071,.038),vec3f(408.,288.,144.));
        probability = 1.;
    }
    let axis = normalize(c.axis);
    let right = normalize(cross(vec3f(0,1,0),axis));
    let extent = c.extent+vec2f(.013);
    let xy = extent*(2.*xi.yz-1.);
    let l = normalize(axis+right*xy.x+cross(axis,right)*xy.y);
    let nl = dot(s.normal,l);
    if nl<=0. || dot(h.ng,l)<=0. { return vec3f(0); }
    if trace(h.p+.00043*h.ng+.00012*l,l,14.,carve,false,forest).id!=0u { return vec3f(0); }
    let cosine = dot(axis,l);
    let light = c.radiance*card(l,c.axis,c.extent,0.)*(4.*extent.x*extent.y*cosine*cosine*cosine/probability);
    let f0 = vec3f(.042);
    let tangent = transpose(continuum_surface_frame(s.normal));
    let diffuse = s.color*(1.-op_schlick(f0,nl))*(nl/OP_PI);
    let spec = continuum_smooth_ggx_lobe(tangent*wo,tangent*l,s.roughness,f0)*nl;
    var transmission = 1.;
    if forest { transmission = canopy_gap(h.p); }
    return (diffuse+spec)*light*transmission;
}

fn wood_path(h0: CedarHit,s0: CedarSurface,v: vec3f,pitch: f32,rig: u32,seed: u32,
             carve: bool,clay: bool,i: u32,count: u32,key: u32) -> vec3f {
    let forest = rig==2u;
    var h = h0;
    var s = s0;
    var wo = v;
    var cone = pitch;
    var weight = vec3f(1);
    var light = vec3f(0);
    for (var bounce=0u;bounce<3u;bounce++) {
        let salt = key+0x6a09e667u*bounce;
        var xi = strata(i,count,hash_u(0x537e9a17u*(bounce+1u)));
        xi.y = fract(xi.y+.31*rnd(salt+51u));
        xi.z = fract(xi.z+.31*rnd(salt+73u));
        light += weight*cedar_direct(h,s,wo,xi,rig,carve);
        let b = studio_sample_bsdf(h.ng,s.normal,s.color,s.roughness,vec3f(.042),wo,
            strata(i,count,hash_u(salt+0x97532acbu)));
        weight *= b.weight;
        if max(weight.x,max(weight.y,weight.z))<.00008 { break; }
        let next = trace(h.p+.00043*h.ng+.00012*b.d,b.d,14.,carve,true,forest);
        // The cards are integrated by next-event estimation. A BSDF miss
        // supplies only the lower-frequency environment, exactly once.
        if next.id==0u {
            let fill = select(sheet_fill(b.d,rig==1u),forest_sky(b.d),forest);
            return light+weight*fill;
        }
        if bounce==2u { break; }
        cone=continuum_advance_cone(cone,next.t,0.,select(1.,b.roughness,b.specular));
        wo = -b.d;
        h = next;
        s = hit_material(h,continuum_fp_from_cone(cone,h.ng,wo),seed,clay,carve,forest);
    }
    return light;
}

fn encoded(c: vec3f) -> vec3f {
    return select(c/12.92,pow((c+.055)/1.055,vec3f(2.4)),c>vec3f(.04045));
}
fn invalid(c: vec3f) -> bool {
    return any((bitcast<vec3u>(c)&vec3u(0x7f800000u))==vec3u(0x7f800000u));
}

struct Camera { center: vec3f, v: vec3f, width: f32 }
fn camera(view: u32) -> Camera {
    switch view {
        case 1u: { return Camera(vec3f(-.245,1.22,.55),normalize(vec3f(-.33,.055,1.)),.78); }
        case 2u: { return Camera(vec3f(.982,2.15,.55),normalize(vec3f(.55,.43,1.)),.75); }
        case 3u: { return Camera(vec3f(.35,1.13,.10),normalize(vec3f(.27,.185,1.)),4.62); }
        default: { return Camera(vec3f(-.105,1.49,0.),normalize(vec3f(.219,.24,1.)),4.48); }
    }
}

fn seam_probe(uv: vec2f,seed: u32) -> vec3f {
    let y = .06+uv.y*3.4;
    let angle = (uv.x-.5)*TURN;
    let radial = vec2f(sin(angle),cos(angle));
    let xy = bole_center(y)+radial*.65;
    let site = bole_site(vec3f(xy.x,y,xy.y));
    let n = vec3f(radial.x,0,radial.y);
    let fp = continuum_fp_from_cone(.0011,n,n);
    let chart = vec2f(angle*site.chart_radius,y);
    let period = TURN*site.chart_radius;
    let other = chart+vec2f(period,0);
    let d = cedar_cut(chart,period,-.018,BOLE);
    let e = cedar_cut(other,period,-.018,BOLE);
    let a = intact_fibre(site,n,fp,chart,seed,d,y);
    let b = intact_fibre(site,n,fp,other,seed,e,y);
    // Report a strict threshold mask: metres for cuts, Euclidean error for
    // the finish, and 1-cosine for the resulting shading normals.
    let cut_failed = invalid(vec3f(d,e,0)) || abs(d-e)>=.001;
    let finish_failed = invalid(a.color) || invalid(b.color) || invalid(vec3f(a.roughness,b.roughness,0))
        || max(length(a.color-b.color),abs(a.roughness-b.roughness))>=.001;
    let normal_failed = invalid(a.normal) || invalid(b.normal) || dot(a.normal,b.normal)<=.99999;
    return vec3f(f32(cut_failed),f32(finish_failed),f32(normal_failed));
}

fn backdrop(uv: vec2f) -> vec3f {
    let falloff = 1.-.51*smoothstep(.2,.8,length((uv+vec2f(.12,-.06))*vec2f(1.13,1.)));
    return vec3f(.092,.113,.101)*falloff;
}

fn photograph_sample(px: vec2f,offset: vec2f,size: vec2f,mode: vec4u,ctl: vec4f,tap: u32,tap_count: u32) -> vec3f {
    let cam = camera(mode.x);
    let c = (px+offset-.5*size)*vec2f(1,-1)/size.x;
    let r = normalize(cross(vec3f(0,1,0),cam.v));
    let up = cross(cam.v,r);
    let forest = mode.y==2u;
    let perspective = mode.x==3u;
    let eye = cam.center+5.65*cam.v;
    let gate = cam.width*(r*c.x+up*c.y);
    let o = select(cam.center+6.*cam.v+gate,eye,perspective);
    let ray = select(-cam.v,normalize(gate-5.65*cam.v),perspective);
    let channel = mode.z;
    let carve = ctl.x>.5;
    let seed = u32(round(ctl.z));
    let h = trace(o,ray,select(14.,85.,forest),carve,true,forest);
    if forest && channel<=4u {
        let terrain = forest_stems(o,ray,h.t);
        let fern = forest_ferns(o,ray,terrain.t);
        let set_color = select(terrain.rgb,fern.rgb,fern.t<terrain.t);
        let t = min(terrain.t,fern.t);
        if t<h.t || h.id==0u {
            if channel==2u { return vec3f(.5,.5,1.); }
            if channel==3u { return vec3f(.93); }
            let color = select(vec3f(.20,.29,.32),set_color,t<h.t);
            return forest_air(color,o,ray,t);
        }
    }
    if h.id==0u { return select(vec3f(0),backdrop(c),channel==0u || channel==4u); }
    let on_wood = h.id<=STUMP;
    switch channel {
        case 5u: {
            if !on_wood { return vec3f(0); }
            return vec3f(wood_depth(site_for(h.p,h.id),carve)/DEPTH_M);
        }
        case 6u: { return vec3f(f32(on_wood)); }
        case 7u: {
            if !on_wood { return vec3f(0); }
            let l = normalize(vec3f(-.92,.29,.24));
            if dot(l,h.ng)<=0. { return vec3f(0); }
            let occluder = trace(h.p+.00043*h.ng+.00012*l,l,.115,carve,false,forest);
            return vec3f(f32(h.id==occluder.id));
        }
        case 8u: { return select(vec3f(0),.5+.5*h.ng,on_wood); }
        default: {}
    }
    let pitch = cam.width/size.x*select(1.,h.t/5.65,perspective);
    let s = hit_material(h,continuum_fp_from_cone(pitch,h.ng,-ray),seed,channel==4u,carve,forest);
    if channel==1u { return s.color; }
    if channel==2u { return .5+.5*s.normal; }
    if channel==3u { return vec3f(s.roughness); }
    let key = hash_u(u32(px.x)+u32(size.x)*u32(px.y));
    // Reuse the first hit and filtered material for samples on this tap.
    // The path index still identifies the same four-way interleaved strata.
    var c_hdr = vec3f(0);
    var count = 0u;
    for (var i=tap;i<mode.w;i+=tap_count) {
        let path = wood_path(h,s,-ray,pitch,mode.y,seed,carve,channel==4u,i,mode.w,key);
        if invalid(path) { return path; }
        c_hdr += path;
        count += 1u;
    }
    c_hdr /= f32(count);
    if forest { return forest_air(c_hdr,o,ray,h.t); }
    // Let the sweep disappear into the studio surround at the edge of frame.
    if h.id==FLOOR {
        return mix(c_hdr,backdrop(c),smoothstep(2.3,5.7,length(h.p.xz)));
    }
    return c_hdr;
}

@vertex fn screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}

@fragment fn photograph(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let film = {{FILM}}();
    let size = select(vec2f(frame.size.xy),film.zw,all(film.zw>vec2f(0)));
    // Use parent pixel coordinates for every tap and every scramble.
    let px_full = film.xy+px.xy;
    if any(px_full>=size) { return vec4f(0.,0.,0.,1.); }
    let mode = vec4u(round({{VIEW}}()));
    let ctl = {{CONTROLS}}();
    if mode.z==9u { return vec4f(seam_probe(px_full/size,u32(round(ctl.z))),1); }
    let taps = array(vec2f(-.375,-.125),vec2f(.125,-.375),vec2f(-.125,.375),vec2f(.375,.125));
    let beauty = mode.z==0u || mode.z==4u;
    let count = select(1u,4u,beauty && mode.w>=4u);
    let group = u32(round({{GROUP}}()));
    let partial = beauty && mode.w==16u && group>0u;
    let loops = select(count,1u,partial);
    var sum = vec3f(0);
    var bad = false;
    for (var i=0u;i<loops;i++) {
        let tap = select(i,max(1u,group)-1u,partial);
        let value = photograph_sample(px_full,select(vec2f(0),taps[tap],count==4u),size,mode,ctl,tap,count);
        bad = bad || invalid(value);
        let weight = select(1u,1u+(mode.w-1u-tap)/count,beauty);
        sum += value*f32(weight);
    }
    let paths = select(select(1u,mode.w,beauty),mode.w/count,partial);
    let rgb = sum/f32(paths);
    let nonfinite = bad || invalid(rgb);
    if ctl.y>.5 {
        return vec4f(select(vec3f(0),vec3f(1,0,1),nonfinite),1);
    }
    if beauty {
        if ctl.w>.5 {
            // Zero alpha belongs to a cleared target. Intermediate alpha
            // audits the actual transported paths before any HDR encoding.
            if nonfinite { return vec4f(1,0,1,.5); }
            return vec4f(rgb/(rgb+vec3f(.5)),1);
        }
        return vec4f(display(.47*rgb),1);
    }
    return vec4f(select(encoded(rgb),rgb,mode.z==1u),1);
}
