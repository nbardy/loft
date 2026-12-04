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
{{MATERIAL}}
{{SPECIMENS}}
{{SOFTBOXES}}
{{BSDF}}

struct StudioSurface {
    color: vec3f, normal: vec3f, roughness: f32, flake_normal: vec3f, flake_coverage: f32, f0: f32,
}
{{ADAPTER}}

@vertex fn screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}

const SHEET_MISS = 0u;
const SHEET_BODY = 1u;
const SHEET_FLOOR = 2u;
struct SheetHit { p: vec3f, ng: vec3f, t: f32, id: u32 }

fn sheet_distance(p: vec3f,shape: u32) -> f32 {
    if shape==3u {
        let q = vec2f(length(p.xz)-.101,abs(p.y-.118)-.114);
        return length(max(q,vec2f(0)))+min(max(q.x,q.y),0.)-.004;
    }
    if shape==4u { return length(p-vec3f(0,.105,0))-.105; }
    return bodies(p,f32(shape));
}
fn sheet_normal(p: vec3f,shape: u32) -> vec3f {
    if shape==1u || shape==2u { return body_normal(p,f32(shape)); }
    let e = vec2f(.00008,0);
    return normalize(vec3f(sheet_distance(p+e.xyy,shape)-sheet_distance(p-e.xyy,shape),
        sheet_distance(p+e.yxy,shape)-sheet_distance(p-e.yxy,shape),
        sheet_distance(p+e.yyx,shape)-sheet_distance(p-e.yyx,shape)));
}
fn sheet_trace(o: vec3f,d: vec3f,shape: u32,normal_needed: bool) -> SheetHit {
    var h = SheetHit(vec3f(0),vec3f(0,1,0),100.,SHEET_MISS);
    let floor_y = select(0.,-6.,shape==0u);
    if d.y < -.00001 {
        let t = (floor_y-o.y)/d.y;
        if t>0. && t<h.t { h = SheetHit(o+t*d,vec3f(0,1,0),t,SHEET_FLOOR); }
    }
    if shape==0u {
        if d.z<-.00001 {
            let t = -o.z/d.z;
            if t>0. && t<h.t { h = SheetHit(o+t*d,vec3f(0,0,1),t,SHEET_BODY); }
        }
        return h;
    }
    // Only march inside the common specimen bounds. Most secondary and shadow
    // rays leave the set without entering it again.
    let q = o-vec3f(0,.105,0);
    let b = dot(q,d);
    let det = b*b-dot(q,q)+.292*.292;
    if det<=0. { return h; }
    let root = sqrt(det);
    let end = min(h.t,-b+root);
    var t = max(0.,-b-root);
    for (var j=0u;j<64u && t<end;j++) {
        let p = o+t*d;
        let dist = sheet_distance(p,shape);
        if dist<.000035 {
            h = SheetHit(p,vec3f(0,1,0),t,SHEET_BODY);
            if normal_needed { h.ng=sheet_normal(p,shape); }
            return h;
        }
        t += max(.00003,dist*.91);
    }
    return h;
}
fn sheet_surface(hit: SheetHit,fp: MaterialFootprint,shape: u32,period: f32,clay: bool) -> StudioSurface {
    if hit.id==SHEET_FLOOR { return StudioSurface(vec3f(.18),hit.ng,.82,hit.ng,0.,.04); }
    if clay { return StudioSurface(vec3f(.38),hit.ng,.72,hit.ng,0.,.04); }
    return specimen_material(hit.p,hit.ng,fp,shape,period);
}
fn total_invalid(c: vec3f) -> bool {
    return any((bitcast<vec3u>(c)&vec3u(0x7f800000u))==vec3u(0x7f800000u));
}
fn data_channel(c: vec3f) -> vec3f {
    return select(c/12.92,pow((c+.055)/1.055,vec3f(2.4)),c>vec3f(.04045));
}

// A sampled card is a solid angle, so its chart PDF carries cos^3 theta.
// Use exact per-card probabilities for both rigs and the flagged specimen fill.
fn sheet_direct(h: SheetHit,s: StudioSurface,wo: vec3f,xi: vec4f,shape: u32,rake: bool) -> vec3f {
    let hand = shape==2u;
    let primary_weight = select(.73,.86,rake);
    var index = 0u;
    var prob = primary_weight;
    if xi.x>=primary_weight {
        index=1u;
        prob=select(.13,1.-primary_weight,rake);
        if !rake && xi.x>=.86 { index=2u; prob=.14; }
    }
    let c = sheet_card(index,rake,hand);
    let axis = normalize(c.axis);
    let tx = normalize(cross(vec3f(0,1,0),axis));
    let extent = c.extent+vec2f(.013);
    let xy = extent*(2.*xi.yz-1.);
    let l = normalize(axis+tx*xy.x+cross(axis,tx)*xy.y);
    let nl = dot(s.normal,l);
    if nl<=0. || dot(h.ng,l)<=0. { return vec3f(0); }
    if sheet_trace(h.p+h.ng*.00017+l*.000055,l,shape,false).id!=SHEET_MISS { return vec3f(0); }
    let cos_t = dot(axis,l);
    let light = c.radiance*card(l,c.axis,c.extent,0.)*(4.*extent.x*extent.y*cos_t*cos_t*cos_t/prob);
    let f0 = vec3f(s.f0);
    let ts = transpose(continuum_surface_frame(s.normal));
    let diffuse = s.color*(1.-op_schlick(f0,nl))*(nl/OP_PI);
    // Smooth lobes resolve the small angular card more efficiently by BSDF
    // sampling. Rough lobes resolve it by light sampling. The complementary
    // miss term below uses the same smooth partition so it counts each once.
    let spec = continuum_smooth_ggx_lobe(ts*wo,ts*l,s.roughness,f0)*nl;
    var response = diffuse+smoothstep(.10,.35,s.roughness)*spec;
    if s.flake_coverage>0. {
        let fs = transpose(continuum_surface_frame(s.flake_normal));
        let fl = fs*l;
        let flake = continuum_smooth_ggx_lobe(fs*wo,fl,.25,f0)*max(0.,fl.z);
        response=mix(response,flake,s.flake_coverage);
    }
    return response*light;
}

struct SheetPath { radiance: vec3f, secondary: bool }
fn sheet_path(first: SheetHit,first_surface: StudioSurface,view: vec3f,pitch: f32,
              shape: u32,rake: bool,period: f32,clay: bool,i: u32,count: u32,key: u32) -> SheetPath {
    var h = first;
    var s = first_surface;
    var wo = view;
    var cone = pitch;
    var throughput = vec3f(1);
    var radiance = vec3f(0);
    var secondary = false;
    for (var vertex=0u;vertex<3u;vertex++) {
        var light_xi = strata(i,count,hash_u(0x537e9a17u*(vertex+1u)));
        // Keep card counts fixed across the image. Scramble aperture points
        // within the card so its penumbra integrates instead of stamping
        // one translated silhouette for every direction in the sequence.
        let shift = key+0x6a09e667u*vertex;
        light_xi.y = fract(light_xi.y+.31*rnd(shift+51u));
        light_xi.z = fract(light_xi.z+.31*rnd(shift+73u));
        radiance += throughput*sheet_direct(h,s,wo,light_xi,shape,rake);
        let xi = strata(i,count,hash_u(key+0x97532acbu*vertex));
        let b = studio_sample_bsdf(h.ng,s.normal,s.color,s.roughness,vec3f(s.f0),wo,xi);
        throughput *= b.weight*(1.-s.flake_coverage);
        if max(throughput.x,max(throughput.y,throughput.z))<.000075 { break; }
        let next = sheet_trace(h.p+h.ng*.00017+b.d*.000055,b.d,shape,true);
        if next.id==SHEET_MISS {
            var sky = sheet_fill(b.d,rake);
            if b.specular && s.roughness<.35 {
                sky=mix(studio_light(b.d,0.,rake,shape==2u),sky,smoothstep(.10,.35,s.roughness));
            }
            radiance += throughput*sky;
            break;
        }
        secondary = true;
        if vertex==2u { break; }
        cone=continuum_advance_cone(cone,next.t,0.,select(1.,s.roughness,b.specular));
        wo = -b.d;
        h = next;
        s = sheet_surface(h,continuum_fp_from_cone(cone,h.ng,wo),shape,period,clay);
    }
    return SheetPath(radiance,secondary);
}

@fragment fn photograph(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let size = vec2f(frame.size.xy);
    let uv = (px.xy-.5*size)*vec2f(1,-1)/size.x;
    let window = {{FRAME_WINDOW}}();
    let mode = vec4u(round({{MODE}}()));
    let shape = mode.x;
    let channel = mode.z;
    let audit = {{PROVENANCE}}().y>.5;
    if channel==5u { return vec4f(specimen_phase(px.xy/size),1); }
    var v = normalize(vec3f(.24,-.24,1));
    var pitch = window.x/size.x;
    var h = SheetHit(vec3f(window.yz+uv*window.x,0),vec3f(0,0,1),0.,SHEET_BODY);
    if shape!=0u {
        v=normalize(select(vec3f(.16,.44,1),vec3f(.24,.61,1),shape==2u));
        let right = normalize(cross(vec3f(0,1,0),v));
        let up = cross(v,right);
        let span = select(select(.56,.48,shape==2u),.44,shape>=3u);
        pitch=span/size.x;
        let o = vec3f(0,.104,0)+v*.85+span*(right*uv.x+up*uv.y);
        h=sheet_trace(o,-v,shape,true);
    }
    if h.id==SHEET_MISS { return vec4f(select(background(uv),vec3f(0),audit || channel==7u),1); }
    let fp = continuum_fp_from_cone(pitch,h.ng,v);
    let s = sheet_surface(h,fp,shape,window.w,channel==4u);
    if channel==6u {
        var other = h;
        other.p.x+=window.w;
        let t = sheet_surface(other,fp,shape,window.w,false);
        let err = max(length(s.color-t.color),max(length(s.normal-t.normal),abs(s.roughness-t.roughness)));
        return vec4f(data_channel(vec3f(saturate({{PROVENANCE}}().z*err))),1);
    }
    var color = vec3f(0);
    var secondary = 0u;
    if channel==1u { color=s.color; }
    else if channel==2u { color=data_channel((s.normal+1.)*.5); }
    else if channel==3u { color=data_channel(vec3f(s.roughness)); }
    else {
        let count=max(1u,mode.w);
        // Both halves of an old/wrapped pair reuse this pixel's exact paths.
        // Independent shifts remove coherent copies of the reflected block.
        let key=hash_u(u32(px.x)+u32(size.x)*u32(px.y));
        for (var i=0u;i<count;i++) {
            let path=sheet_path(h,s,v,pitch,shape,mode.y>0u,window.w,channel==4u,i,count,key);
            color+=path.radiance;
            secondary+=u32(path.secondary);
        }
        color/=f32(count);
    }
    if audit { return vec4f(select(vec3f(0),vec3f(1,0,1),total_invalid(color)),1); }
    if channel==7u { return vec4f(data_channel(vec3f(f32(secondary)/f32(max(1u,mode.w)))),1); }
    // Meter the transported 18% floor against the same patch on the Obsidian
    // master. At unity its display code is 196; 0.405 returns it to 136.
    // One film exposure applies to every recipe, original control and light rig.
    if channel==0u || channel==4u { color=display(.405*color); }
    return vec4f(color,1);
}
