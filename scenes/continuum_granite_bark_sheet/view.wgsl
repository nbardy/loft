{{CORE}}
@group(1) @binding(0) var<storage,read> ContinuumBank: array<ContinuumRow>;
@group(1) @binding(1) var<storage,read> ContinuumStatus: array<ContinuumState>;
fn continuum_load(index: u32) -> ContinuumRow { return ContinuumBank[index]; }

{{MATERIAL}}

struct StudioSurface { color: vec3f, normal: vec3f, roughness: f32, flake_normal: vec3f, flake_coverage: f32 }
{{ADAPTER}}

@vertex fn screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
fn studio_box(p: vec3f, half_extents: vec3f, bevel: f32) -> f32 {
    let d = abs(p)-half_extents+bevel;
    return length(max(d,vec3f(0)))+min(max(d.x,max(d.y,d.z)),0.)-bevel;
}
fn studio_block_chart(p: vec3f) -> vec3f {
    // Fixed rotation keeps the joint and grain registered across all bevels.
    return vec3f(.939693*p.x+.34202*p.z,p.y,-.34202*p.x+.939693*p.z);
}
fn studio_distance(p: vec3f, shape: u32) -> f32 {
    switch shape {
        case 1u: { return length(p)-.284; }
        case 2u: {
            let q = studio_block_chart(p);
            let core = studio_box(q,vec3f(.319,.226,.187),.049);
            let cut = dot(q,vec3f(.345,.931,.120))-.209;
            let side = dot(q,vec3f(-.781,.415,.467))-.270;
            return max(core,max(cut,side));
        }
        default: {
            let q = vec2f(length(p.xz)-.229,abs(p.y)-.318)+.016;
            return length(max(q,vec2f(0)))+min(max(q.x,q.y),0.)-.016;
        }
    }
}
fn studio_normal(p: vec3f, shape: u32) -> vec3f {
    if shape == 1u { return normalize(p); }
    let h = .00017;
    let e = vec2f(h,0);
    return normalize(vec3f(studio_distance(p+e.xyy,shape)-studio_distance(p-e.xyy,shape),
        studio_distance(p+e.yxy,shape)-studio_distance(p-e.yxy,shape),
        studio_distance(p+e.yyx,shape)-studio_distance(p-e.yyx,shape)));
}
fn studio_hit(ro: vec3f, rd: vec3f, shape: u32) -> f32 {
    if shape == 1u {
        let b = dot(ro,rd);
        let det = b*b-dot(ro,ro)+.284*.284;
        if det < 0. { return 8.; }
        return -b-sqrt(det);
    }
    var t = 0.;
    for (var i = 0u; i < 58u; i++) {
        let d = studio_distance(ro+t*rd,shape);
        if d < .00014 { return t; }
        t += d;
        if t > 4. { break; }
    }
    return 8.;
}
fn studio_shadow(p: vec3f, l: vec3f, shape: u32, spread: f32) -> f32 {
    var t = .0017;
    var shadow = 1.;
    for (var i = 0u; i < 24u; i++) {
        let d = studio_distance(p+t*l,shape);
        shadow = min(shadow,spread*d/t);
        if d < .00011 || t > 1.9 { break; }
        t += clamp(d,.0019,.135);
    }
    return saturate(shadow);
}

struct StudioLight { direction: vec3f, tint: vec3f, flux: f32, spread: f32 }
fn studio_light(a: f32, e: f32, tint: vec3f, flux: f32, spread: f32) -> StudioLight {
    let r = radians(vec2f(a,e));
    return StudioLight(vec3f(sin(r.x)*cos(r.y),sin(r.y),cos(r.x)*cos(r.y)),tint,flux,spread);
}
fn studio_key(s: StudioSurface, v: vec3f, lamp: StudioLight) -> vec3f {
    // Five fixed directions capture the studio key's width without stochastic re-seeding.
    if lamp.spread == 0. { return lamp.flux*lamp.tint*specimen_direct(s,v,lamp.direction); }
    let basis = continuum_surface_frame(lamp.direction);
    let offsets = array(vec2f(0),vec2f(.80,.23),vec2f(-.22,.75),vec2f(-.79,-.24),vec2f(.22,-.75));
    var value = vec3f(0);
    for (var i = 0u; i < 5u; i++) {
        let l = normalize(lamp.direction + (basis*vec3f(offsets[i],0))*lamp.spread);
        value += specimen_direct(s,v,l);
    }
    return .2*lamp.flux*lamp.tint*value;
}
fn studio_display_data(c: vec3f) -> vec3f {
    // Swapchain is sRGB. Invert its transfer for uncolored data channels.
    return select(c/12.92,pow((c+.055)/1.055,vec3f(2.4)),c>vec3f(.04045));
}
fn studio_non_finite(c: vec3f) -> bool {
    return any((bitcast<vec3u>(c) & vec3u(0x7f800000u)) == vec3u(0x7f800000u));
}
fn studio_beauty(c: vec3f) -> vec3f {
    // White rolloff preserves the dark fractures, with middle grey at 0.18.
    if studio_non_finite(c) { return vec3f(1,0,1); }
    return clamp(c*(1.+c/6.25)/(1.+c),vec3f(0),vec3f(1));
}

@fragment fn photograph(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let size = vec2f(frame.size.xy);
    let window = {{FRAME_WINDOW}}();
    let modes = vec3u(round({{MODE}}()));
    let shape = modes.x;
    let channel = modes.z;
    let square = (px.xy/size)*vec2f(1,-1)+vec2f(-.5,.5);
    if channel == 5u { return vec4f(specimen_phase(px.xy/size),1); }
    let film = modes.y == 0u;
    let key = studio_light(select(-78.,40.,film),select(14.,35.,film),
        select(vec3f(1.,.88,.74),vec3f(1.,.95,.88),film),
        select(2.15,2.56,film),select(0.,.44,film));
    let fill = select(vec3f(.13,.150,.178),vec3f(.34,.402,.48),film);
    let rim = studio_light(-152.,56.,vec3f(.72,.88,1.),select(.30,1.20,film),0.);

    var p = vec3f(square*window.x+window.yz,0.);
    var ng = vec3f(0,0,1);
    var v = ng;
    var sampler_dx = vec3f(window.x/size.x,0,0);
    var sampler_dy = vec3f(0,window.x/size.y,0);
    var background = vec3f(0);
    var surface = true;
    if shape > 0u {
        let wide = square*vec2f(size.x/size.y,1.);
        let camera = select(vec3f(.87,.53,1.77),vec3f(.18,.37,1.96),shape == 3u);
        let forward = normalize(-camera);
        let right = normalize(cross(forward,vec3f(0,1,0)));
        let up = cross(right,forward);
        let lens = .95;
        let ro = camera + lens*(wide.x*right+wide.y*up);
        let rd = forward;
        let hit = studio_hit(ro,rd,shape);
        let floor_y = select(select(-.226,-.318,shape==3u),-.284,shape==1u);
        let floor_t = (floor_y-ro.y)/rd.y;
        surface = hit < floor_t && hit < 4.;
        let floor_p = ro+rd*floor_t;
        let q = length(floor_p.xz);
        let wash = exp(-.42*q*q);
        let shadow = studio_shadow(floor_p,key.direction,shape,select(13.,3.7,film));
        let contact = smoothstep(.02,.40,q);
        background = mix(vec3f(.148,.157,.171),vec3f(.254,.268,.286),wash);
        background *= (.61+.39*contact)*(.63+.37*shadow);
        if surface {
            p = ro+hit*rd;
            ng = studio_normal(p,shape);
            v = -rd;
            let inv = 1./max(.065,dot(ng,v));
            sampler_dx = (right+rd*dot(ng,right)*inv)*(lens/size.y);
            sampler_dy = (up+rd*dot(ng,up)*inv)*(lens/size.y);
        }
    }
    if !surface {
        return vec4f(studio_beauty(background),1);
    }
    if shape == 3u && abs(ng.y) > .0001 {
        // Cutaway is shown as neutral specimen support. Bark charts require
        // circumferential and axial tangents on the cylindrical side.
        let radius = length(p.xz);
        let ring = sin(840.*radius+1.2*sin(19.*p.x+22.*p.z))+.20*sin(1695.*radius);
        let wood = mix(vec3f(.139,.075,.036),vec3f(.324,.211,.112),smoothstep(-.78,.65,ring));
        let end = wood*(.46+.58*max(0.,dot(ng,key.direction)));
        return vec4f(studio_beauty(end),1);
    }
    let fp = continuum_fp_from_grad(sampler_dx,sampler_dy,ng);
    var s = StudioSurface(vec3f(.38),ng,.72,ng,0.);
    if channel != 4u {
        s = specimen_material(p,ng,fp,shape,window.w);
    }
    if channel == 6u {
        let shifted = specimen_material(p+vec3f(window.w,0,0),ng,fp,shape,window.w);
        let difference = max(max(length(s.color-shifted.color),length(s.normal-shifted.normal)),
            abs(s.roughness-shifted.roughness));
        return vec4f(studio_display_data(vec3f(saturate(16.*difference))),1);
    }
    let bounce = .73+.27*(.5+.5*s.normal.y);
    let hdr = s.color*fill*bounce + studio_key(s,v,key) + studio_key(s,v,rim);
    // Audit the linear HDR value before any display conversion or clamping.
    // The image writer counts this exact reserved colour for every capture.
    if studio_non_finite(hdr) {
        return vec4f(1,0,1,1);
    }
    switch channel {
        case 1u: { return vec4f(s.color,1); }
        case 2u: { return vec4f(studio_display_data(.5+.5*s.normal),1); }
        case 3u: { return vec4f(studio_display_data(vec3f(s.roughness)),1); }
        default: { return vec4f(studio_beauty(hdr),1); }
    }
}
