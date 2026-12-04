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

// Piecewise-linear offsets leave angular tears along the contacts of
// minerals that grew together. Hashing the vertices also closes the donor.
fn granite_chip(p: vec2f, period: f32, count: i32, seed: u32) -> vec3f {
    let rate = f32(count)/period;
    let q = p*rate;
    let cell = vec2i(floor(q));
    let f = fract(q);
    let upper = f.x+f.y > 1.;
    let o = select(vec2i(0),vec2i(1),upper);
    let v = f32(granite_mark(cell+o,count,seed) & 65535u)/65535.;
    let x = f32(granite_mark(cell+vec2i(1,0),count,seed) & 65535u)/65535.;
    let y = f32(granite_mark(cell+vec2i(0,1),count,seed) & 65535u)/65535.;
    let grad = select(vec2f(x-v,y-v),vec2f(v-y,v-x),upper);
    return vec3f(v-.5+dot(grad,f-vec2f(o)),grad*rate);
}

fn granite_donor(p: vec2f, period: f32, seed: u32, mafic_ratio: f32, flank: bool, fp: f32) -> ContinuumTexel {
    let chip = granite_chip(p,period,64,seed ^ 0x53d9270bu);
    let grit = granite_chip(p,period,128,seed ^ 0xb1833ae1u);
    let teeth = granite_chip(p,period,256,seed ^ 0xf7602cadu);
    // Apply the same submillimetre offsets to early and late growth so
    // feldspar teeth fit the quartz matrix with no gap or painted outline.
    let q = p + .00105*vec2f(chip.x,grit.x) + .00042*vec2f(teeth.x,chip.x);
    let warp = mat2x2f(vec2f(1,0),vec2f(0,1))
        + transpose(mat2x2f(.00105*chip.yz+.00042*teeth.yz,.00105*grit.yz+.00042*chip.yz));
    let feld = granite_arrival(q,period,16,seed,true);
    var grain = feld;
    var phase = 0u;
    if feld.time > .811 {
        grain = granite_arrival(q,period,32,seed ^ 0x08e12bd1u,false);
        let group = granite_arrival(q,period,8,seed ^ 0xbb95aa91u,false);
        // Inclusions nucleate in groups while the fine split follows the
        // individual grain, leaving dark books with ragged quartz contacts.
        phase = select(1u,2u,.66*group.mark + .34*grain.mark < .125 + 2.15*mafic_ratio);
    }

    let feldspar = vec3f(.53,.465,.389);
    let quartz = vec3f(.250,.268,.276);
    let biotite = vec3f(.073,.064,.055);
    let nominal = .55*feldspar + (.45-mafic_ratio)*quartz + mafic_ratio*biotite;
    let axes = mat2x2f(grain.axis,vec2f(-grain.axis.y,grain.axis.x));
    // Torn contacts move more than the crystal interior. Most lamellae
    // follow the unwarped crystal axis and shear only slightly with the edge.
    let bend = .23;
    let u = grain.local - (1.-bend)*transpose(axes)*(q-p);
    let mark = 2.*grain.mark-1.;
    var pigment = feldspar;
    var roughness = .72;
    var slope = vec2f(.093,-.12)*mark;
    var height = -.00004;
    var abrasions = .53;
    var grit_slope = vec2f(0);
    switch phase {
        case 0u: {
            // Offset the twin lamellae along the growth axis. Their short
            // steps break across chipped sectors within a broader pale zone.
            let zone = smoothstep(.30,.56,grain.time) - smoothstep(.62,.84,grain.time);
            let twin = dot(u,vec2f(370.,10900.)) + .41*sin(2210.*u.x) + 33.*grain.mark;
            let w = sin(twin);
            let ledge = smoothstep(.24,.81,w);
            let sector = smoothstep(-.33,.26,chip.x+.37*grit.x);
            let relief = .000011*(.16+.84*sector);
            pigment *= .88+.28*mark+.105*zone+(.14*ledge-.045)*sector;
            height += .00014 + dot(slope,u) + relief*ledge;
            let edge = saturate((w-.24)/.57);
            slope += relief*(6./.57)*edge*(1.-edge)*cos(twin)*vec2f(370.+906.1*cos(2210.*u.x),10900.);
        }
        case 1u: {
            // Broken arcs of a displaced fracture fan put hairline seams
            // through a smoky interior and leave the recess optically quieter.
            let d = u + vec2f(.0013,-.00072)*mark + vec2f(.0015,-.0011);
            let r = max(length(d),.00001);
            let arc = (8100.*r + 1.27*chip.x + 6.*grain.mark)/6.2831853;
            let crack_id = i32(floor(arc+.5));
            let trace = arc-f32(crack_id);
            let breakage = f32(continuum_hash(bitcast<u32>(crack_id) ^ bitcast<u32>(grain.mark)) & 255u)/255.;
            let v = saturate((abs(trace)-.015)/.105);
            let shell = 1.-v*v*(3.-2.*v);
            // Individual cracks come and go with the fractured sector.
            // Most of a smoky pocket stays clear between the narrow arcs.
            let strength = smoothstep(-.04,.29,.82*grit.x+.68*chip.x+.50*(breakage-.5));
            let amplitude = .000012*strength;
            pigment = quartz*(.79+.35*grain.mark+.25*chip.x+.15*grit.x-.34*strength*shell);
            slope = vec2f(.14,-.12)*mark;
            height += -.00010 + dot(slope,u) - amplitude*shell;
            let edge = (-6./(.105*6.2831853))*v*(1.-v)*sign(trace);
            slope -= amplitude*edge*8100.*d/r;
            grit_slope -= amplitude*edge*1.27*chip.yz;
            roughness = .50+.14*strength*shell;
            abrasions = .84;
        }
        default: {
            // Stacked stepped leaves share a cleavage direction within
            // each book, with torn ends breaking up the parallel facet glints.
            let page = 14100.*u.y + 1.14*sin(3610.*u.x) + 20.*grain.mark;
            let w = sin(page);
            let v = saturate((w-.02)/.67);
            let leaf = v*v*(3.-2.*v);
            let lap = .45+.55*smoothstep(-.29,.12,grit.x);
            pigment = biotite*(.77+.50*grain.mark+.22*leaf+.20*chip.x);
            slope = vec2f(.24,.19)*mark;
            let lift = .000020*lap;
            height += dot(slope,u) + lift*leaf;
            slope += lift*(6./.67)*v*(1.-v)*cos(page)*vec2f(4115.4*cos(3610.*u.x),14100.);
            roughness = .37+.19*(1.-leaf);
            abrasions = .70;
        }
    }
    // Fine matrix clings where feldspar growth arrested. Facet interiors
    // keep quieter planes, with the same grit contributing height and slope.
    let contact = 1.-smoothstep(.015,.19,abs(feld.time-.811));
    let tooth_height = .000027*abrasions + .000037*contact;
    pigment *= 1. + (.17+.29*contact)*grit.x + (.08+.20*contact)*teeth.x;
    height += tooth_height*grit.x + .000012*teeth.x;
    grit_slope += tooth_height*grit.yz + .000012*teeth.yz;
    if flank {
        // Chips follow selected exposed facets. Their pale texture stops at
        // the mineral contact and leaves the remaining contacts unoutlined.
        let chipped = smoothstep(.49,.96,grain.time) * smoothstep(.57,.75,grain.mark);
        pigment = mix(pigment,vec3f(.49,.391,.286),.19+.29*chipped);
        slope *= 1.3;
        height -= chipped*.00022;
        roughness += .10;
    }
    // Sub-texel mineral grit is visible at 12 mm. Transfer its rejected
    // variance to the raw moment so the mip path keeps the same rough finish.
    let dust_keep = 1.-smoothstep(.000052,.000156,fp);
    let dust_height = .000014*abrasions;
    if dust_keep > 0. {
        let dust = granite_chip(p,period,512,seed ^ 0x17ef3815u);
        pigment *= 1.+dust_keep*(.23+.13*contact)*dust.x;
        height += dust_keep*dust_height*dust.x;
        grit_slope += dust_keep*dust_height*dust.yz;
    }
    let dust_var = (1.-dust_keep*dust_keep)*pow(dust_height*512./period,2.)/6.;
    let crystal_slope = axes*slope;
    let s = mix(crystal_slope,transpose(warp)*crystal_slope,bend) + grit_slope;
    return ContinuumTexel(vec4f((pigment-nominal)/nominal,f32(phase==2u)),
        vec4f(s,height,pow(roughness,4.0)),vec4f(s.x*s.x+dust_var,s.x*s.y+.5*dust_var,s.y*s.y+dust_var,f32(phase==1u)));
}

// Rest and world axes agree for these rocks. Supply gravity in rest space
// when the object's world transform is not the identity.
struct GraniteJoint {
    distance: f32, gradient: vec3f, tangent: vec3f, opening: f32,
    bank: f32, slope: vec3f, height: f32, runoff: f32, plate: u32, tone: f32,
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
    // Adjacent joint planes delimit a dressed bench. Keep its tone coherent
    // across the face and grade through the chipped bank at either edge.
    let slab = guess - i32(normal_p < granite_offset(guess,phase,step,amp))
        + i32(normal_p >= granite_offset(guess+1,phase,step,amp));
    let low = .5*(1.-smoothstep(0.,.086,normal_p-granite_offset(slab,phase,step,amp)));
    let high = .5*(1.-smoothstep(0.,.086,granite_offset(slab+1,phase,step,amp)-normal_p));
    let face_salt = seed ^ 0x349567d1u;
    let shades = vec3f(
        f32(continuum_hash(bitcast<u32>(slab-1) ^ face_salt) & 255u),
        f32(continuum_hash(bitcast<u32>(slab) ^ face_salt) & 255u),
        f32(continuum_hash(bitcast<u32>(slab+1) ^ face_salt) & 255u))/255. - .5;
    let tone = .048*dot(shades,vec3f(low,1.-low-high,high));
    var result = GraniteJoint(100., grad, basis,0.,0.,vec3f(0),0.,0.,0u,tone);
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
                // Neighbouring catchments overlap across the bank. Gaussian
                // half-height spans ~0.15–0.8 m including downslope splay.
                let lane = i32(round(along/.72));
                for (var k = lane-1; k <= lane+1; k++) {
                    let stream = unpack4x8unorm(continuum_hash(h ^ bitcast<u32>(k) ^ 0x6a092843u));
                    let center = .72*f32(k);
                    let reach = mix(.27,1.98,stream.y*stream.y);
                    let wander = .074*sin(2.5*travel+6.2831853*stream.w)*min(1.,3.*travel);
                    let trail = along-center-.25*(stream.x-.5)-wander;
                    let radius = mix(.092,.40,stream.z)*(1.+.24*travel);
                    let x = trail/max(radius,fp);
                    let wash = exp(-x*x)*(1.-smoothstep(.58,.97,abs(along-center)));
                    let falloff = (1.-smoothstep(.04,reach,travel))*smoothstep(0.,.055,travel);
                    let force = mix(.24,.91,stream.w*stream.w);
                    result.runoff = max(result.runoff,source_fade*force*wash*falloff);
                }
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
    // Deposited minerals darken the apron gently; the deeper opening still
    // owns the strongest contrast and the signed bench tone stays below 5%.
    color *= (1.+a.tone+b.tone)*(1.-.56*stain-.72*open);
    let normal = normalize(ng - (a.slope+b.slope-ng*dot(ng,a.slope+b.slope)));
    let flow_dir = flow/max(length(flow),1e-9);
    return ContinuumMacroState(seam.distance,seam.tangent,seam.plate,flow_dir,bank,
        color,.69+.12*oxide-.09*stain,lens,normal,a.height+b.height);
}


fn granite_resolved(chart: mat3x3f, p: vec3f, basis: mat3x3f, pitch: f32,
                    seed: u32, plate: u32, mafic: f32, flank: bool, fp: f32) -> ContinuumTexel {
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
    // A crystal-contact close-up needs a single dominant grain chart.
    // Keep only a narrow overlap where two adjacent chart weights meet.
    let softened = pow(bary/max(bary.x,max(bary.y,bary.z)),vec3f(14));
    let supported = max(vec3f(0),softened-.00022);
    let weights = supported/dot(supported,vec3f(1));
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
            granite_donor(fract(rot*uv+shift)*period,period,seed,mafic,flank,fp),rot*pullback);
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
    // Keep contacts resolved across a 96 mm proof, then hand the same
    // sampled mineral moments to the pyramid before reaching the 480 mm face.
    let near_gain = 1.-smoothstep(.00016,.00039,fp.width_m);
    if near_gain > 0. {
        let axis = select(select(0u,1u,abs(ng.y)>abs(ng.x)),2u,abs(ng.z)>=max(abs(ng.x),abs(ng.y)));
        let chart = transpose(continuum_box_basis(axis,ng));
        var texel = granite_resolved(chart,p,basis,pitch,seed,0u,mafic,false,fp.width_m);
        if face.wear_mask > .004 {
            let chipped = granite_resolved(chart,p,basis,pitch,seed,face.plate_id,mafic,true,fp.width_m);
            let wear = smoothstep(.004,.95,face.wear_mask);
            texel = continuum_mix(texel,chipped,wear);
        }
        m = continuum_mix(m,texel,near_gain);
    }
    let moments = continuum_reconstruct_moments(m);
    var coverage = 0.;
    var flake_normal = face.macro_normal_ws;
    let mica = m.pigment_phase.a;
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
        // Taper the reflective leaf inside its cell and tear its edges.
        // Mica is the host: flakes recede into quartz as the bands disappear.
        let fray = .10*sin(28.*u.x+6.*flake.y)+.06*sin(69.*u.x);
        let rim = max(max(abs(u.x)/(.25+.05*flake.w),abs(u.y)/(.10+.045*flake.z)),
            abs(.94*u.x+u.y)/.30);
        let support = 1.-smoothstep(.80,1.,max(abs(local.x),abs(local.y))/.39);
        let clipped = support*(1.-smoothstep(.73,1.,rim+fray));
        let tilt = vec2f(.68*(flake.x-.5)+.39,.59*(flake.y-.5)+.24);
        flake_normal = normalize(basis*vec3f(tilt,1.));
        coverage = .61*smoothstep(.035,.75,mica)*flake_keep*clipped;
    }
    let meso_keep = 1.-smoothstep(.0012,.0058,fp.width_m);
    let color = continuum_compose_albedo(face.albedo_mean,m.pigment_phase.rgb,meso_keep,vec3f(0),0.);
    let detail = normalize(vec3f(-moments.mu,1.));
    let normal = basis * continuum_rnm(transpose(basis)*face.macro_normal_ws,detail);
    let rough = clamp(moments.r_eff+face.r_base-.69,.32,.97);
    return GraniteSurface(color,normal,rough,flake_normal,coverage,face.macro_height_m+m.slope_height_r4.z);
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
