// Orthogonal cleavage and oblique truncations bound each growing crystal.
// The first arrival supplies the contact plane; late arrivals own only gaps
// left by the impinged and arrested feldspar laths.
struct GraniteArrival { time: f32, local: vec2f, axis: vec2f, mark: f32 }
fn granite_mark(cell: vec2i, count: i32, seed: u32) -> u32 {
    let c = vec2u(cell) & vec2u(u32(count - 1));
    return continuum_hash(seed ^ (c.x + c.y * u32(count)));
}
fn granite_arrival(p: vec2f, period: f32, count: i32, seed: u32, lath: bool) -> GraniteArrival {
    let pitch = period / f32(count);
    let q = p / pitch;
    let cell = vec2i(floor(q));
    var best = GraniteArrival(1e6,vec2f(0),vec2f(1,0),0.0);
    for (var y = -1; y <= 1; y++) {
        for (var x = -1; x <= 1; x++) {
            let key = cell + vec2i(x,y);
            let h = granite_mark(key,count,seed);
            let r = unpack4x8unorm(h);
            let a = 6.2831853 * r.z;
            let axis = vec2f(cos(a),sin(a));
            let side = vec2f(-axis.y,axis.x);
            let delta = q - vec2f(key) - (0.5 + 0.78 * (r.xy - 0.5));
            let local = vec2f(dot(delta,axis),dot(delta,side));
            let rates = select(vec2f(.69,.57),vec2f(.86,.352),lath) * mix(.84,1.16,r.w);
            let f = local / rates;
            let time = max(max(abs(f.x),abs(f.y)),abs(.66*f.x + .62*f.y)) + .14*r.w;
            if time < best.time { best = GraniteArrival(time, local*pitch, axis, r.w); }
        }
    }
    return best;
}

fn granite_donor(p: vec2f, period: f32, seed: u32, mafic_ratio: f32, flank: bool) -> ContinuumTexel {
    let feld = granite_arrival(p,period,16,seed,true);
    var grain = feld;
    var phase = 0u;
    if feld.time > .811 {
        grain = granite_arrival(p,period,32,seed ^ 0x08e12bd1u,false);
        let group = granite_arrival(p,period,8,seed ^ 0xbb95aa91u,false);
        phase = select(1u,2u,.66*group.mark + .34*grain.mark < .125 + 2.15*mafic_ratio);
    }

    let feldspar = vec3f(.53,.465,.389);
    let quartz = vec3f(.250,.268,.276);
    let biotite = vec3f(.073,.064,.055);
    let nominal = .55*feldspar + (.45-mafic_ratio)*quartz + mafic_ratio*biotite;
    let axes = mat2x2f(grain.axis,vec2f(-grain.axis.y,grain.axis.x));
    var pigment = feldspar;
    var roughness = .67;
    var slope = vec2f(.035,-.09) * (2.*grain.mark-1.);
    var height = -0.00004;
    switch phase {
        case 0u: {
            let x = grain.local.x / .0027;
            let face = smoothstep(-.13,-.01,grain.local.y / .001) - smoothstep(.18,.31,grain.local.y / .001);
            let steps = sin(7900.*grain.local.y + .33*sin(1700.*grain.local.x));
            let ledge = smoothstep(.58,.87,steps);
            pigment *= (.79 + .31*grain.mark + .22*face -.08*abs(x) + .065*ledge);
            height += .000085 * face + .000019*ledge;
            slope += vec2f(.013,.106)*cos(7900.*grain.local.y)*ledge;
        }
        case 1u: {
            let fracture = sin(5490.*grain.local.x + 2470.*grain.local.y
                + .76*sin(2600.*grain.local.y+5.*grain.mark));
            let parting = pow(abs(fracture),12.);
            pigment = quartz * (.61 + .67*grain.mark - .15*parting);
            slope = vec2f(.14,-.07) * (2.*grain.mark-1.) + .11*parting*vec2f(fracture,-.62*fracture);
            roughness = .49;
            height -= .00006;
        }
        default: {
            let sheet = sin(12400.*grain.local.y + 1.85*sin(2350.*grain.local.x));
            pigment = biotite * (.74 + .55*grain.mark + .13*sheet);
            slope = vec2f(.22,.15) * (2.*grain.mark-1.) + vec2f(0,.09*sheet);
            roughness = .41;
            height -= .00002;
        }
    }
    if flank {
        // Chips follow selected exposed facets. Their pale texture stops at
        // the mineral contact and leaves the remaining contacts unoutlined.
        let chipped = smoothstep(.49,.96,grain.time) * smoothstep(.57,.75,grain.mark);
        pigment = mix(pigment,vec3f(.49,.391,.286),.19+.29*chipped);
        slope *= 1.3;
        height -= chipped*.00022;
        roughness += .10;
    }
    let s = axes * slope;
    return ContinuumTexel(vec4f((pigment-nominal)/nominal,f32(phase==2u)),
        vec4f(s,height,pow(roughness,4.0)),vec4f(s.x*s.x,s.x*s.y,s.y*s.y,f32(phase==1u)));
}

// Rest and world axes agree for these rocks. Supply gravity in rest space
// when the object's world transform is not the identity.
struct GraniteJoint {
    distance: f32, gradient: vec3f, tangent: vec3f, opening: f32,
    bank: f32, slope: vec3f, height: f32, runoff: f32, plate: u32,
}
fn granite_offset(k: i32, phase: f32, spacing: f32, amp: f32) -> f32 {
    let i = f32(k);
    return i*spacing + amp*(.68*sin(2.39*i+phase) + .32*sin(1.37*i-1.6*phase));
}
fn granite_joint_set(p: vec3f, ng: vec3f, flow: vec3f, fp: f32, seed: u32,
                     density: f32, family: u32) -> GraniteJoint {
    let n = select(vec3f(-.343,.922,.179),vec3f(.613,.752,-.244),family == 1u);
    let basis = normalize(vec3f(n.y,-n.x,0));
    let transverse = normalize(cross(n,basis));
    let q = vec2f(dot(p,basis),dot(p,transverse));
    let reference_seed = select(1u,1u ^ 0xdcb6ac51u,family==1u);
    let stagger = continuum_hash(seed ^ reference_seed);
    let phase = 6.2831853 * f32((stagger+reference_seed) & 255u)/256.;
    let lo = select(.60,1.50,family == 1u);
    let hi = select(3.,6.,family == 1u);
    let step = mix(hi,lo,mix(.22,.78,density));
    let amp = .51 * min(step-lo,hi-step);
    let angle = 5.9*q.x+1.9*q.y+phase;
    let shorter = 29.0*q.x-7.2*q.y+phase;
    // The summed gradient bound is .122 m/m, including the short joint edge.
    let chips = 108.*q.x+24.*q.y-.71*phase;
    let warp = .011*sin(angle) + .00093*sin(shorter) + .00023*sin(chips);
    let dw = .011*cos(angle)*(5.9*basis+1.9*transverse)
        + .00093*cos(shorter)*(29.*basis-7.2*transverse)
        + .00023*cos(chips)*(108.*basis+24.*transverse);
    let grad = n + dw;
    let flow_speed = length(flow);
    let downstream = flow/max(flow_speed,1e-9);
    let origin = f32(stagger >> 24u)/255. * select(.44,.72,family==1u);
    let normal_p = dot(n,p) + warp - origin;
    let guess = i32(floor(normal_p/step));
    var result = GraniteJoint(100., grad, basis,0.,0.,vec3f(0),0.,0.,0u);
    for (var j = -1; j <= 2; j++) {
        let i = guess+j;
        let h = continuum_hash(bitcast<u32>(i) ^ seed ^ (family * 0xe9b44697u));
        let r = unpack4x8unorm(h);
        let d = normal_p-granite_offset(i,phase,step,amp);
        if abs(d) > 1.95 { continue; }
        // Each plane carries a row of separated finite patches. The support
        // closes before the event cell changes, including along depth.
        let stride = select(12.5,9.0,family==1u);
        let bin = floor(q.x / stride + .5 + .28*(r.x-.5));
        let v = unpack4x8unorm(continuum_hash(h ^ bitcast<u32>(i32(bin))));
        let center = vec2f((bin-.28*(r.x-.5))*stride + .45*(v.x-.5),2.4*(v.y-.5));
        let radii = vec2f(mix(2.9,5.65,v.z)*select(1.,.71,family==1u),mix(3.,6.,v.w));
        let u = q-center;
        let t = length(u/radii);
        let ends = 1.-smoothstep(.68,1.,t);
        let gap = .54+.26*sin(11.5*q.x+phase)+.13*sin(32.8*q.x-.4*phase)+.07*sin(chips);
        let w = mix(.004,.019,r.y)*mix(.45,1.42,gap);
        let f = max(w,.55*fp);
        let x = d/f;
        let trench = exp(-.75*x*x);
        let opening = ends*trench*w/f;
        let bw = max(2.36*f,.010);
        let b = (d-1.15*w)/bw;
        let bank = exp(-b*b);
        let friability = .73+.18*sin(q.x*15.4+phase)+.09*sin(q.x*51.-phase);
        let rise = mix(.006,.029,r.z)*friability;
        let depth = mix(.005,.027,r.w)*(.62+.64*gap);
        let h_m = ends*(rise*bank-depth*trench*w/f);
        let slope_d = ends*(-2.*b*rise*bank/bw + 1.5*x*depth*trench*w/(f*f));
        let slope_t = -6.*saturate((t-.68)/.32)*(1.-saturate((t-.68)/.32))/.32;
        let grad_t = (u.x*basis/(radii.x*radii.x)+u.y*transverse/(radii.y*radii.y))/max(t,.001);
        result.height += h_m;
        result.slope += slope_d*grad + (rise*bank-depth*trench*w/f)*slope_t*grad_t;
        result.opening = max(result.opening,opening);
        result.bank = max(result.bank,ends*exp(-abs(d)/(mix(.071,.114,r.x)*select(.61,1.,d>=0.))));
        if ends > .001 && abs(d) < abs(result.distance) {
            result.distance = d;
            result.plate = continuum_hash(h ^ select(0x1c35a41du,0x70244dd9u,d>=0.));
        }

        // Invert linearized joint distance along the surface's gravity
        // projection. The upstream point supplies both source and taper.
        let rate = dot(grad,downstream);
        if flow_speed > .060 && abs(rate) > .055 {
            let travel = d/rate;
            if travel > 0. && travel < 2.05 {
                let source = u - travel*vec2f(dot(downstream,basis),dot(downstream,transverse));
                let source_fade = 1.-smoothstep(.63,1.,length(source/radii));
                let along = source.x+.31*source.y;
                let lane = round(along/.273);
                let stream = unpack4x8unorm(continuum_hash(h ^ bitcast<u32>(i32(lane)) ^ 0x6a092843u));
                let reach = mix(.22,1.98,stream.y*stream.y);
                let trail = along-lane*.273-.147*(stream.x-.5);
                let wander = (.014*sin(12.*travel+phase)+.005*sin(51.*travel-phase))*min(1.,4.*travel);
                let core = mix(.006,.030,stream.z)*(1.+1.1*travel);
                let x = (trail-wander)/max(core,fp);
                let y = (trail-.6*wander)/max(2.*core,fp);
                let fan = exp(-x*x)*min(1.,core/max(fp,1e-6));
                let wash = exp(-y*y);
                let falloff = (1.-smoothstep(.08,reach,travel))*smoothstep(0.,.012,travel);
                let catchment = smoothstep(.10,.50,stream.w)*(.76*fan+.24*wash);
                result.runoff = max(result.runoff,source_fade*catchment*falloff);
            }
        } else {
            let pool = (1.-smoothstep(.04,.24,flow_speed)) * ends * bank;
            result.runoff = max(result.runoff,.37*pool);
        }
    }
    result.tangent = normalize(cross(ng,grad)+.00001*basis);
    return result;
}

fn granite_facies(p: vec3f, seed: u32) -> f32 {
    let axis = normalize(vec3f(.910,.361,.20));
    let side = normalize(cross(vec3f(0,0,1),axis));
    // The facies field has its own origin and salt, independent of the
    // younger joint sets. Both evaluate in the same fixed rest metres.
    let q = transpose(mat3x3f(axis,side,cross(axis,side)))*(p+vec3f(.56,-.34,0));
    let cell = vec3i(floor(q/vec3f(2.4,.91,.51)+.5));
    let c = bitcast<vec3u>(cell);
    let r = unpack4x8unorm(continuum_hash(continuum_hash(c.x ^ seed ^ 0x243f6a88u) ^ continuum_hash(c.y) ^ c.z));
    let local = q-(vec3f(cell)+.12*(r.xyz-.5))*vec3f(2.4,.91,.51);
    let a = mix(.23,.98,r.w);
    let radius = length(local/(a*vec3f(1,.4,.2)));
    return select(0.,mix(.03,.10,r.z)*(1.-smoothstep(.15,1.,radius)),r.x>.54);
}

fn continuum_granite_macro(p: vec3f, ng: vec3f, gravity: vec3f, fp: f32,
                           seed: u32, mafic: f32, density: f32, weather: f32) -> ContinuumMacroState {
    let flow = gravity-ng*dot(gravity,ng);
    let a = granite_joint_set(p,ng,flow,fp,seed,density,0u);
    let b = granite_joint_set(p,ng,flow,fp,seed ^ 0xdcb6ac51u,density,1u);
    var seam = a;
    if abs(b.distance) < abs(a.distance) { seam = b; }
    let lens = granite_facies(p,seed);
    // Aplite intrudes the igneous body before the joints. The exposed
    // margins are thin and discontinuous where later dressing removes them.
    let veins = dot(p,vec3f(.69,-.57,.45)) + .027*sin(dot(p,vec3f(3.1,4.7,-1.5))+f32(seed & 255u));
    let v = abs(veins - 2.9*round(veins/2.9) - .27);
    let vein = (1.-smoothstep(.002,.013+fp,v)) * smoothstep(-.65,.64,sin(dot(p,vec3f(.91,1.12,.42))));
    let stain = max(a.runoff,b.runoff)*weather;
    let bank = max(a.bank,b.bank);
    let open = max(a.opening,b.opening);
    let oxide = weather*bank*select(.40,.72,seam.distance>0.);
    let feld = vec3f(.53,.465,.389);
    let quartz = vec3f(.250,.268,.276);
    let mica = vec3f(.073,.064,.055);
    let mean = .55*feld + (.45-mafic-lens)*quartz + (mafic+lens)*mica;
    var color = mix(mean*vec3f(1.-1.26*lens,1.-1.04*lens,1.-.63*lens),vec3f(.56,.49,.40),.53*vein);
    color = mix(color,vec3f(.32,.222,.142),.52*oxide);
    color *= 1.-.67*stain-.72*open;
    let normal = normalize(ng - (a.slope+b.slope-ng*dot(ng,a.slope+b.slope)));
    let flow_dir = flow/max(length(flow),1e-9);
    return ContinuumMacroState(seam.distance,seam.tangent,seam.plate,flow_dir,bank,
        color,.69+.12*oxide-.09*stain,lens,normal,a.height+b.height);
}


fn granite_resolved(chart: mat3x3f, p: vec3f, basis: mat3x3f, pitch: f32,
                    seed: u32, plate: u32, mafic: f32, flank: bool) -> ContinuumTexel {
    // The same donor transforms as the mip sampler, evaluated below its
    // texel pitch. Positive weights preserve continuity across the lattice.
    let period = 256.*pitch;
    let uv = (chart*p).xy/period;
    let lattice = vec2f(uv.x-uv.y*.57735026919,uv.y*1.15470053838);
    let f = fract(lattice);
    let upper = f.x+f.y>1.;
    let cell = vec2i(floor(lattice));
    let vertices = array(cell+select(vec2i(0),vec2i(1),upper),cell+vec2i(1,0),cell+vec2i(0,1));
    let bary = vec3f(abs(1.-f.x-f.y),select(f.x,1.-f.y,upper),select(f.y,1.-f.x,upper));
    let softened = max(vec3f(0),pow(bary,vec3f(6))-.00022);
    let weights = softened/dot(softened,vec3f(1));
    let salt = continuum_hash(seed ^ continuum_hash(plate));
    let turns = array(vec2f(1,0),vec2f(0,1),vec2f(-1,0),vec2f(0,-1));
    let pullback = mat2x2f((chart*basis[0]).xy,(chart*basis[1]).xy);
    var sum: ContinuumTexel;
    for (var i=0u; i<3u; i++) {
        if weights[i] == 0. { continue; }
        let v = bitcast<vec2u>(vertices[i]);
        let h = continuum_hash(continuum_hash(v.x ^ salt) ^ v.y);
        let shift = vec2f(vec2u(h & 65535u,h >> 16u))/65536.;
        let x = turns[continuum_hash(h) & 3u];
        let rot = mat2x2f(x,vec2f(-x.y,x.x));
        let t = continuum_pullback(
            granite_donor(fract(rot*uv+shift)*period,period,seed,mafic,flank),rot*pullback);
        sum.pigment_phase += weights[i]*t.pigment_phase;
        sum.slope_height_r4 += weights[i]*t.slope_height_r4;
        sum.second_mask += weights[i]*t.second_mask;
    }
    return sum;
}

struct GraniteSurface { albedo: vec3f, normal: vec3f, roughness: f32, flake_normal: vec3f, coverage: f32, height_m: f32 }

fn continuum_granite_surface(p: vec3f, ng: vec3f, gravity: vec3f, fp: MaterialFootprint,
                               state: ContinuumState, exposure: vec2f) -> GraniteSurface {
    let seed = state.seed;
    let mafic = bitcast<f32>(state.p0);
    let face = continuum_granite_macro(p,ng,gravity,fp.width_m,seed,mafic,exposure.x,exposure.y);
    let pitch = bitcast<f32>(state.pitch0_bits);
    let gain = bitcast<f32>(state.gain_bits);
    var m = continuum_tri_sample_meso(0u,p,ng,fp,pitch,gain,seed,0u,true,true);
    if face.wear_mask > .004 {
        let flank = continuum_tri_sample_meso(1u,p,ng,fp,pitch,gain,seed,face.plate_id,true,true);
        m = continuum_mix(m,flank,smoothstep(.004,.95,face.wear_mask));
    }
    let basis = continuum_surface_frame(ng);
    let near_gain = 1.-smoothstep(.00006,.00023,fp.width_m);
    if near_gain > 0. {
        let axis = select(select(0u,1u,abs(ng.y)>abs(ng.x)),2u,abs(ng.z)>=max(abs(ng.x),abs(ng.y)));
        let chart = transpose(continuum_box_basis(axis,ng));
        var texel = granite_resolved(chart,p,basis,pitch,seed,0u,mafic,false);
        if face.wear_mask > .004 {
            let chipped = granite_resolved(chart,p,basis,pitch,seed,face.plate_id,mafic,true);
            let wear = smoothstep(.004,.95,face.wear_mask);
            texel = continuum_mix(texel,chipped,wear);
        }
        m = continuum_mix(m,texel,near_gain);
    }
    let moments = continuum_reconstruct_moments(m);
    var micro_slope = vec2f(0);
    var pigment = vec3f(0);
    var coverage = 0.;
    var micro_height = 0.;
    var flake_normal = face.macro_normal_ws;
    let mica = m.pigment_phase.a;
    let quartz = m.second_mask.w;
    // Equal-frequency directional jets share the same coordinates across
    // view distance. Narrow flake facets return to the broad lobe as they fade.
    if continuum_band_active(fp.min_axis_m,125.) {
        let axis = vec3f(.77,.45,.45);
        let b = vec3f(-.38,.91,.159);
        let phase = 6.2831853*f32(seed & 255u)/256.;
        let cut = dot(p,axis)*1428.+.84*sin(dot(p,b)*412.+phase);
        let keep = continuum_band_gain(fp.min_axis_m,125.,550.);
        let q_keep = continuum_band_gain(fp.min_axis_m,170.,850.);
        let feld = saturate(1.-mica-quartz);
        let wave = sin(cut);
        let edge = smoothstep(.61,.95,wave);
        let grad_f = 6.*saturate((wave-.61)/.34)*(1.-saturate((wave-.61)/.34))/.34;
        let derivative = 1428.*axis+.84*412.*cos(dot(p,b)*412.+phase)*b;
        let h = .000049*feld*keep;
        micro_height += h*(edge-.20);
        let world_slope = h*grad_f*cos(cut)*derivative;
        let facet = dot(p,b)*3210. + 1.1*sin(dot(p,axis)*701.+phase);
        let qh = .000027*quartz*q_keep;
        micro_height += qh*sin(facet);
        micro_slope = (transpose(basis)*(world_slope + qh*cos(facet)*
            (3210.*b + 771.1*cos(dot(p,axis)*701.+phase)*axis))).xy;
        pigment = vec3f(.092,.083,.070)*(edge-.20)*feld*keep - vec3f(.11)*quartz*q_keep*pow(abs(sin(facet)),10.);
        let flake_keep = continuum_band_gain(fp.min_axis_m,333.,2800.);
        if flake_keep > 0. && mica > .035 {
            let axis = select(select(0u,1u,abs(ng.y)>abs(ng.x)),2u,abs(ng.z)>=max(abs(ng.x),abs(ng.y)));
            let chart = transpose(continuum_box_basis(axis,ng));
            let q = (chart*p)/vec3f(.0019,.00149,.0016);
            let id = bitcast<vec3u>(vec3i(floor(q)));
            let mark = continuum_hash(continuum_hash(id.x ^ seed) ^ continuum_hash(id.y) ^ id.z);
            let flake = unpack4x8unorm(mark);
            let az = (flake.z-.5)*2.65;
            let edge = vec2f(cos(az),sin(az));
            let local = fract(q.xy)-.5-.17*(flake.xw-.5);
            let u = vec2f(dot(local,edge),dot(local,vec2f(-edge.y,edge.x)));
            let rim = max(max(abs(u.x)/(.30+.08*flake.w),abs(u.y)/(.14+.06*flake.z)),
                abs(u.x*.94+u.y)/.34);
            // Taper the physical flake inside its cell before switching
            // identity. A whole rectangular sampling cell is never reflective.
            let clipped = 1.-smoothstep(.78,1.,rim);
            let tilt = vec2f(.74*(flake.x-.5)+.45,.68*(flake.y-.5)+.29);
            flake_normal = normalize(basis*vec3f(tilt,1.));
            coverage = .85*mica*flake_keep*clipped;
        }
    }
    let loss = .019*(1.-continuum_band_gain(fp.min_axis_m,125.,850.));
    let meso_keep = 1.-smoothstep(.0012,.0058,fp.width_m);
    let color = continuum_compose_albedo(face.albedo_mean,m.pigment_phase.rgb,meso_keep,pigment,1.);
    let detail = normalize(vec3f(-moments.mu-micro_slope,1.));
    let normal = basis * continuum_rnm(transpose(basis)*face.macro_normal_ws,detail);
    let rough = clamp(continuum_fold_residual_variance(moments.r_eff+face.r_base-.69,loss),.32,.97);
    return GraniteSurface(color,normal,rough,flake_normal,coverage,face.macro_height_m+m.slope_height_r4.z+micro_height);
}

// Cosine-weighted response. Mixing projected responses accounts for the
// different flake normal without adding energy on top of the host lobe.
fn continuum_granite_direct(s: GraniteSurface, v: vec3f, l: vec3f) -> vec3f {
    let frame = transpose(continuum_surface_frame(s.normal));
    let f0 = vec3f(.043);
    let host = continuum_fast_far_brdf(frame*v,frame*l,s.albedo,s.roughness,f0)*max(0.,dot(s.normal,l));
    if s.coverage == 0. { return host; }
    let flake = transpose(continuum_surface_frame(s.flake_normal));
    let light = flake*l;
    let r = continuum_smooth_ggx_lobe(flake*v,light,.25,f0)*max(0.,light.z);
    return mix(host,r,s.coverage);
}
