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


struct GraniteSurface { albedo: vec3f, normal: vec3f, roughness: f32, flake_normal: vec3f, coverage: f32, height_m: f32 }

fn granite_chart_weights(ng: vec3f) -> vec3f {
    var w = continuum_tri_weights(ng,6.);
    w *= smoothstep(vec3f(.025),vec3f(.095),w);
    return w/dot(w,vec3f(1));
}

// A weathered ledge is a local deviation from the dressed bed. Align the
// study's low-frequency pigment, tilt and height to the intact host BEFORE
// applying its apron. Blending two absolute baselines paints an outcrop-
// shaped spot even when their crystal populations are individually correct.
fn granite_exposure_chart(local: vec3f,host_q: vec2f,width: f32,state: ContinuumState,boulder: bool) -> ContinuumTexel {
    let gain = bitcast<f32>(state.gain_bits);
    let finish = u32(bitcast<f32>(state.p1));
    let micro = bitcast<f32>(state.pitch0_bits);
    let lod = log2(max(1.,width/micro));
    var intact = continuum_sample_meso_tri(0u,host_q/(256.*micro),lod,gain,state.seed,0u,finish!=1u);
    // Aji's 12.8 mm point courses resolve after mineral contacts disappear.
    let end = select(.00122,.0038,finish==1u);
    let recover_host = 1.-smoothstep(.65*end,end,width);
    if recover_host>0. {
        intact = continuum_mix(intact,study_linear(granite_intact_texel(host_q,width,finish)),recover_host);
    }

    let pitch = bitcast<f32>(state.pitch1_bits);
    let level = log2(max(1.,width/pitch));
    if boulder {
        // Each dressed block can expose one complete original section.
        // The wall's low-band subtraction would remove its weathered skin:
        // retain the measured finish on this finite cut, fade into intact
        // crystals before a second copy could appear at the donor boundary.
        let xy = max(abs(local.x),abs(local.y));
        let skin = 1.-smoothstep(.275,.375,xy);
        if skin==0. { return intact; }
        let uv = .5+local.xy/(256.*pitch);
        var dressed = continuum_sample_trilinear(1u,uv,level,gain);
        let resolved = 1.-smoothstep(.00082,.00122,width);
        if resolved>0. {
            dressed = continuum_mix(dressed,study_linear(study_granite_texel(local.xy,width,finish)),resolved);
        }
        return continuum_mix(intact,dressed,skin*.87);
    }
    // Keep the broad coastal cloud out of the quarry. In its near field the
    // measured source contributes features relative to a 96 mm surround;
    // after the fine contacts disappear only the residual of the 6 mm lip
    // survives. At >=6 mm/pixel both sides use exactly the same host moments.
    let surround = mix(5.,1.,smoothstep(.00082,.0015,width));
    if level>=surround || abs(local.x)>.36 || abs(local.z)>.34 { return intact; }
    let mm=local.xy*1000.;
    var d = .001*coastal_joint_mm(mm,stone_weather(mm/34.-2.1),stone_weather(mm/5.1+1.4));
    if finish==1u { d = .001*(-.378*mm.x+.926*mm.y+91.+3.2*stone_weather(mm/47.+6.5)); }
    // A single fault tapers along strike. Its lower lip shelters a wider
    // apron than the worn upper bank. No circular source mask is involved.
    let ends = 1.-smoothstep(.205,.35,abs(local.x)+.009*sin(31.*d));
    let apron = 1.-smoothstep(.070,.168,abs(d)*select(.91,1.13,d>0.));
    let depth = 1.-smoothstep(.19,.34,abs(local.z));
    let support = ends*apron*depth*(1.-smoothstep(.338,.377,abs(local.y)));
    if support==0. { return intact; }
    let uv = .5+local.xy/(256.*pitch);
    let low = continuum_sample_trilinear(1u,uv,surround,gain);
    var source = continuum_sample_trilinear(1u,uv,level,gain);
    let recover = 1.-smoothstep(.00082,.00122,width);
    if recover>0. {
        source = continuum_mix(source,study_linear(study_granite_texel(local.xy,width,finish)),recover);
    }
    // The surrounding intact distribution supplies the DC level, including
    // its roughness. Recenter E[ss^T] along with E[s] so the source band's
    // unresolved relief cannot leave a specular halo at its boundary.
    let host_mean = continuum_sample_mip(0u,vec2f(.5),8u,gain);
    let bed = continuum_mix(intact,host_mean,recover);
    let old_mu = source.slope_height_r4.xy;
    let source_cov = source.second_mask.xyz-old_mu.xxy*old_mu.xyy;
    let host_mu = intact.slope_height_r4.xy;
    let host_cov = intact.second_mask.xyz-host_mu.xxy*host_mu.xyy;
    source.slope_height_r4 += bed.slope_height_r4-low.slope_height_r4;
    source.slope_height_r4.w = max(.0001,source.slope_height_r4.w);
    let mu = source.slope_height_r4.xy;
    // At distance the intact mineral mip supplies the high-frequency moments
    // under the residual as well as beside it. Do not erase its grain inside
    // the apron or inject the coarse ledge's integrated slope variance.
    source.second_mask = vec4f(mix(host_cov,source_cov,recover)+mu.xxy*mu.xyy,
        mix(intact.second_mask.w,source.second_mask.w,recover));
    source.pigment_phase = vec4f(source.pigment_phase.rgb+bed.pigment_phase.rgb-low.pigment_phase.rgb,
        mix(intact.pigment_phase.a,source.pigment_phase.a,recover));
    return continuum_mix(intact,source,support*smoothstep(0.,1.,surround-level));
}

fn granite_cut_surface(p: vec3f, ng: vec3f, gravity: vec3f, fp: MaterialFootprint,
                       state: ContinuumState, exposure: vec2f, boulder: bool) -> GraniteSurface {
    let seed = state.seed;
    let mafic = bitcast<f32>(state.p0);
    let aged = f32(bitcast<f32>(state.p1)>1.5);
    let mark = unpack4x8unorm(continuum_hash(seed ^ 0x465a07u));
    let offset = select(.32*(mark.xyz-.5),vec3f(0),seed==1u);
    let local_p = p-offset;
    let host_p = p+2.9*(mark.zxy-.5);
    // The shallow specimen intersects the weathered joint through its flank.
    // Its runoff starts on that joint and follows projected world gravity.
    let quarry_p = p-vec3f(0,.095*aged,0);
    let face = continuum_granite_macro(quarry_p,ng,gravity,fp.width_m,seed,mafic,
        mix(exposure.x,.96,aged),mix(exposure.y,1.,aged));
    let basis = continuum_surface_frame(ng);
    let weights = granite_chart_weights(ng);
    var t: ContinuumTexel;
    for (var axis=0u; axis<3u; axis++) {
        if weights[axis]==0. { continue; }
        let b = transpose(continuum_box_basis(axis,ng));
        let dx = (b*fp.dx_m).xy;
        let dy = (b*fp.dy_m).xy;
        let width = continuum_major_axis(dot(dx,dx),dot(dx,dy),dot(dy,dy));
        let observation = granite_exposure_chart(b*local_p,(b*host_p).xy,width,state,boulder);
        let j = mat2x2f((b*basis[0]).xy,(b*basis[1]).xy);
        let chart = continuum_pullback(observation,j);
        t.pigment_phase += weights[axis]*chart.pigment_phase;
        t.slope_height_r4 += weights[axis]*chart.slope_height_r4;
        t.second_mask += weights[axis]*chart.second_mask;
    }
    let moments = continuum_reconstruct_moments(t);
    // Coastal and Aji chips retain their own lip along the younger quarry
    // joints. The weathered finish exposes more of the deep older joint.
    let macro_weight = mix(.62,1.,aged);
    // Macro graphite/iron differences modulate the original rock reflectance.
    // A bare close-up keeps the signed crystal tilt and the source r^4.
    let reference = vec3f(.55)*vec3f(.53,.465,.389)+(.45-.13)*vec3f(.250,.268,.276)+.13*vec3f(.073,.064,.055);
    let tint = mix(vec3f(1),face.albedo_mean/reference,macro_weight);
    // Older quartz/feldspar faces carry a bulk iron patina. Oxides deepen
    // on the chipped bank, with a broad shadow of mineral runoff downslope.
    let drainage = saturate(.20+.84*face.wear_mask+3.8*max(0.,.69-face.r_base));
    let damp_iron = mix(vec3f(1),vec3f(.83,.59,.41),aged*drainage);
    let color = saturate((vec3f(.25)+t.pigment_phase.rgb)*tint*damp_iron);
    let base = normalize(mix(ng,face.macro_normal_ws,macro_weight));
    let normal = basis*continuum_rnm(transpose(basis)*base,moments.normal_ts);
    let rough = clamp(moments.r_eff+macro_weight*(face.r_base-.69),.14,1.);
    let coverage = t.pigment_phase.a*.22*continuum_band_gain(fp.width_m,310.,1300.);
    return GraniteSurface(color,normal,rough,normal,coverage,
        macro_weight*face.macro_height_m+t.slope_height_r4.z);
}

fn continuum_granite_surface(p: vec3f, ng: vec3f, gravity: vec3f, fp: MaterialFootprint,
                             state: ContinuumState, exposure: vec2f) -> GraniteSurface {
    return granite_cut_surface(p,ng,gravity,fp,state,exposure,false);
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
