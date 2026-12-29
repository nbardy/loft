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
    // The summed gradient bound is .175 m/m, including the chipped edge.
    let chips = 108.*q.x+24.*q.y-.71*phase;
    let warp = .011*sin(angle) + .00196*sin(shorter) + .00041*sin(chips);
    let dw = .011*cos(angle)*(5.9*basis+1.9*transverse)
        + .00196*cos(shorter)*(29.*basis-7.2*transverse)
        + .00041*cos(chips)*(108.*basis+24.*transverse);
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
        let gap_coarse = 11.5*q.x+phase;
        let gap_fine = 32.8*q.x-.4*phase;
        let gap = .54+.26*sin(gap_coarse)+.13*sin(gap_fine)+.07*sin(chips);
        // Intact bridges interrupt the dark openings while the inherited
        // plane and its oxide apron continue through the healed sections.
        let break_t = saturate((gap-.22)/.52);
        let broken = break_t*break_t*(3.-2.*break_t);
        let db = (6.*break_t*(1.-break_t)/.52)*(
            (.26*11.5*cos(gap_coarse)+.13*32.8*cos(gap_fine))*basis+.07*cos(chips)*(108.*basis+24.*transverse));
        let mouth = mix(.07,1.,broken);
        let w = mix(.004,.019,r.y)*mix(.45,1.42,gap);
        let f = max(w,.55*fp);
        let x = d/f;
        let trench = exp(-.75*x*x);
        let cut = trench*w/f;
        let opening = ends*mouth*cut;
        let bw = max(2.36*f,.010);
        let b = (d-1.15*w)/bw;
        let bank = exp(-b*b);
        let friability = .73+.18*sin(q.x*15.4+phase)+.09*sin(q.x*51.-phase);
        let lip = mix(.006,.029,r.z)*friability;
        let pocket = mix(.005,.027,r.w)*(.62+.64*gap);
        let rise = lip*mix(.62,1.,broken);
        let depth = pocket*mouth;
        let profile = rise*bank-depth*cut;
        let h_m = ends*profile;
        let slope_d = ends*(-2.*b*rise*bank/bw + 1.5*x*depth*cut/f);
        let slope_t = -6.*saturate((t-.68)/.32)*(1.-saturate((t-.68)/.32))/.32;
        let grad_t = (u.x*basis/(radii.x*radii.x)+u.y*transverse/(radii.y*radii.y))/max(t,.001);
        result.height += h_m;
        result.slope += slope_d*grad + profile*slope_t*grad_t
            + ends*(.38*lip*bank-.93*pocket*cut)*db;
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
                let sigma_fp = 0.35 * min(fp, 0.72);
                var runoff_near = 0.0;
                var runoff_lane_sum = 0.0;
                for (var k = lane-1; k <= lane+1; k++) {
                    let stream = unpack4x8unorm(continuum_hash(h ^ bitcast<u32>(k) ^ 0x6a092843u));
                    let center = .72*f32(k);
                    let reach = mix(.27,1.98,stream.y*stream.y);
                    let wander = .074*sin(2.5*travel+6.2831853*stream.w)*min(1.,3.*travel);
                    let trail = along-center-.25*(stream.x-.5)-wander;
                    let radius = mix(.092,.40,stream.z)*(1.+.24*travel);
                    // Conserve Gaussian area as the footprint widens.
                    let eff_r = sqrt(radius * radius + sigma_fp * sigma_fp);
                    let x = trail / eff_r;
                    let wash_near = (radius / eff_r) * exp(-x * x)
                        * (1. - smoothstep(.58, .97, abs(along - center)));
                    let falloff = (1.-smoothstep(.04,reach,travel))*smoothstep(0.,.055,travel);
                    let force = mix(.24,.91,stream.w*stream.w);
                    runoff_near = max(runoff_near, source_fade * force * wash_near * falloff);
                    runoff_lane_sum += source_fade * force * min(1.0, 1.77245385 * radius / 0.72) * falloff;
                }
                // Beyond one lane, use mean coverage corrected for overlap.
                let far_t = smoothstep(0.35, 1.45, fp);
                let runoff_est = mix(runoff_near, (runoff_lane_sum / 3.0) * 0.905, far_t);
                result.runoff = max(result.runoff, runoff_est);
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

// Signed area from the vein centre through its flat core and cubic fringe.
fn granite_vein_antideriv(x: f32) -> f32 {
    let d = abs(x);
    let u = saturate((d - 0.002) / 0.011);
    let fringe = u - u * u * u * (1.0 - 0.5 * u);
    return sign(x) * (min(d, 0.002) + 0.011 * fringe);
}

fn granite_vein_filtered(veins: f32, fp: f32) -> f32 {
    let period = 2.9;
    let w_full = 0.015;
    let s = veins - 0.27;
    let center = s - period * round(s / period);
    if fp < 1e-6 { return 1.0 - smoothstep(0.002, 0.013, abs(center)); }
    // Wrap each endpoint independently. Their cell difference counts the
    // complete periods, including the half-period shift for odd crossings.
    let edges = center + vec2f(-0.5, 0.5) * fp;
    let cells = round(edges / period);
    let local = edges - cells * period;
    let area = (cells.y - cells.x) * w_full
        + (granite_vein_antideriv(local.y) - granite_vein_antideriv(local.x));
    return saturate(area / fp);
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
    let vein = granite_vein_filtered(veins, fp) * smoothstep(-.65,.64,sin(dot(p,vec3f(.91,1.12,.42))));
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

// The quarry supplies its geometric normal in the undisturbed surface
// frame and its signed displacement in metres. The dressed face keeps
// less of the original joint lip. Leave the mineral's intrinsic r^4 alone.
fn granite_compose_unfolded(obs: ContinuumTexel, ng: vec3f, dressed: bool, quarry_m: f32) -> ContinuumTexel {
    let weight = select(.62, .43, dressed);
    let up = vec3f(0,0,1);
    let base = normalize(mix(up, ng, weight));
    let mu = obs.slope_height_r4.xy;
    let axis = base.xy / (1. + base.z);
    // Unnormalized RNM rotation of (-mu,1). Reject an overturned chip
    // before dividing by its projected area.
    let z = base.z + dot(base.xy, mu);
    var t = obs;
    t.slope_height_r4.z += weight * quarry_m;
    if z <= .05 { return t; }
    let slope = (mu - base.xy * (1. + dot(axis, mu))) / z;
    // Linearize the perspective divide about the mean. The Jacobian must
    // act on covariance, not on the outer product of the rotated mean.
    let v = axis + slope;
    let j = mat2x2f(vec2f(1,0) - v * base.x, vec2f(0,1) - v * base.y) * (1. / z);
    let c = obs.second_mask.xyz - mu.xxy * mu.xyy;
    let cov = j * mat2x2f(c.xy, c.yz) * transpose(j);
    t.slope_height_r4 = vec4f(slope, t.slope_height_r4.zw);
    t.second_mask = vec4f(slope.xxy * slope.xyy + vec3f(cov[0].x, .5*(cov[0].y+cov[1].x), cov[1].y),
                          obs.second_mask.w);
    return t;
}

fn granite_mineral_chart(q: vec2f,width: f32,state: ContinuumState) -> ContinuumTexel {
    let gain = bitcast<f32>(state.gain_bits);
    let unresolved = smoothstep(.0035,.009,width);
    if unresolved==1. { return continuum_sample_mip(0u,vec2f(.5),8u,gain); }
    let pitch = bitcast<f32>(state.pitch0_bits);
    let span = 256.*pitch;
    let plane = q/(.28*span);
    let lattice = vec2f(plane.x-.57735026919*plane.y,1.15470053838*plane.y);
    let cell = vec2i(floor(lattice));
    let f = fract(lattice);
    let upper = f.x+f.y>1.;
    let sites = array(cell+select(vec2i(0),vec2i(1),upper),cell+vec2i(1,0),cell+vec2i(0,1));
    let weights = vec3f(abs(1.-f.x-f.y),select(f.x,1.-f.y,upper),select(f.y,1.-f.x,upper));
    let blend = weights*weights/dot(weights,weights);
    let lod = min(5.,log2(max(1.,width/pitch)));
    let finish = u32(bitcast<f32>(state.p1));
    let resolve = 1.-smoothstep(.000026,.000064,width);
    var intact: ContinuumTexel;
    for (var i=0u;i<3u;i++) {
        let site = sites[i];
        let key = bitcast<vec2u>(site);
        let hash = continuum_hash(continuum_hash(key.x ^ state.seed) ^ key.y);
        let random = unpack4x8unorm(hash);
        let angle = (random.z-.5)*select(6.2831853,.56,finish==1u);
        let rotation = mat2x2f(vec2f(cos(angle),sin(angle)),vec2f(-sin(angle),cos(angle)));
        let origin = vec2f(f32(site.x)+.5*f32(site.y),.86602540378*f32(site.y));
        // The largest offset is 0.28 + 0.125 of the span, inside even
        // the half-texel filter at mip 5. Shared sites agree across edges.
        let uv = .5+.28*(rotation*(plane-origin))+.25*(random.xy-.5);
        var observation = continuum_sample_trilinear(0u,uv,lod,gain);
        if resolve>0. {
            // Below the bake pitch, re-evaluate the precise source location
            // with the existing grain so the cleavage stays on its crystal.
            let donor = (uv-.5)*span+study_fine_origin();
            observation = continuum_mix(observation,study_linear(granite_intact_texel(donor,width,finish)),resolve);
        }
        let t = continuum_pullback(observation,rotation);
        intact.pigment_phase += blend[i]*t.pigment_phase;
        intact.slope_height_r4 += blend[i]*t.slope_height_r4;
        intact.second_mask += blend[i]*t.second_mask;
    }
    if unresolved>0. {
        intact = continuum_mix(intact,continuum_sample_mip(0u,vec2f(.5),8u,gain),unresolved);
    }
    return intact;
}

// The original ledge supplies relief on a finite fault apron. The pad
// outside the apron sees the intact mineral bank at every viewing distance.
fn granite_exposure_chart(local: vec3f,host_q: vec2f,width: f32,state: ContinuumState) -> ContinuumTexel {
    let gain = bitcast<f32>(state.gain_bits);
    let finish = u32(bitcast<f32>(state.p1));
    var intact = granite_mineral_chart(host_q,width,state);
    let pitch = bitcast<f32>(state.pitch1_bits);
    let level = log2(max(1.,width/pitch));
    if level>=2. || abs(local.x)>.35 || abs(local.z)>.28 || abs(local.y)>.34 {
        return intact;
    }
    let mm = local.xy*1000.;
    var d = .001*coastal_joint_mm(mm,stone_weather(mm/34.-2.1),stone_weather(mm/5.1+1.4));
    if finish==1u { d = .001*(-.378*mm.x+.926*mm.y+91.+3.2*stone_weather(mm/47.+6.5)); }
    let ends = 1.-smoothstep(.205,.35,abs(local.x)+.009*sin(31.*d));
    let bank = 1.-smoothstep(.040,.134,abs(d)*select(.88,1.21,d>0.));
    let depth = 1.-smoothstep(.11,.28,abs(local.z));
    let support = ends*bank*depth*(1.-smoothstep(.27,.34,abs(local.y)));
    if support==0. { return intact; }
    let uv = .5+local.xy/(256.*pitch);
    let fine = continuum_sample_trilinear(1u,uv,level,gain);
    let surround = continuum_sample_mip(1u,uv,5u,gain);
    let weight = support*(1.-smoothstep(.35,2.,level));
    let relief = weight*select(.49,.68,finish==2u);
    let delta_mu = relief*(fine.slope_height_r4.xy-surround.slope_height_r4.xy);
    let mu = intact.slope_height_r4.xy;
    // Translate the mineral slope distribution by the resolved ledge tilt.
    // Q shifts with its mean so the ledge does not double the slope variance.
    intact.second_mask += vec4f(mu.xxy*delta_mu.xyy+delta_mu.xxy*mu.xyy+
        delta_mu.xxy*delta_mu.xyy,0.);
    intact.slope_height_r4 += vec4f(delta_mu,relief*(fine.slope_height_r4.z-surround.slope_height_r4.z),0.);
    let color = clamp(fine.pigment_phase.rgb-surround.pigment_phase.rgb,vec3f(-.077),vec3f(.077));
    intact.pigment_phase += vec4f(.45*weight*color,0.);
    return intact;
}

fn granite_cut_surface(p: vec3f, ng: vec3f, gravity: vec3f, fp: MaterialFootprint,
                       state: ContinuumState, exposure: vec2f, joint_scale: f32) -> GraniteSurface {
    let seed = state.seed;
    let mafic = bitcast<f32>(state.p0);
    let aged = f32(bitcast<f32>(state.p1)>1.5);
    let mark = unpack4x8unorm(continuum_hash(seed ^ 0x465a07u));
    let offset = select(.32*(mark.xyz-.5),vec3f(0),seed==1u);
    let local_p = p-offset;
    let host_p = p+2.9*(mark.zxy-.5);
    // The shallow specimen intersects the weathered joint through its flank.
    // Its runoff starts on that joint and follows projected world gravity.
    // Quarry geometry scales with the extraction block; mineral pitch and
    // the direction of gravity stay in the fitted block's metric frame.
    let quarry_p = p/joint_scale-vec3f(0,.095*aged,0);
    let face = continuum_granite_macro(quarry_p,ng,gravity,fp.width_m/joint_scale,seed,mafic,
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
        let observation = granite_exposure_chart(b*local_p,(b*host_p).xy,width,state);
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
    let damp_iron = mix(vec3f(1),vec3f(.83,.66,.52),aged*drainage);
    let color = saturate((vec3f(.25)+t.pigment_phase.rgb)*tint*damp_iron);
    let base = normalize(mix(ng,face.macro_normal_ws,macro_weight));
    let normal = basis*continuum_rnm(transpose(basis)*base,moments.normal_ts);
    let rough = clamp(moments.r_eff+macro_weight*(face.r_base-.69),.14,1.);
    // The mip already averages mica coverage. Only the cleavage tilt fades.
    let flake_gain = continuum_band_gain(fp.width_m, 190.0, 850.0);
    let coverage = t.pigment_phase.a * 0.14;
    let flake_resolved = normalize(mix(base, normal, 0.72));
    let flake = normalize(mix(normal, flake_resolved, flake_gain));
    return GraniteSurface(color,normal,rough,flake,coverage,
        joint_scale*macro_weight*face.macro_height_m+t.slope_height_r4.z);
}

fn continuum_granite_surface(p: vec3f, ng: vec3f, gravity: vec3f, fp: MaterialFootprint,
                             state: ContinuumState, exposure: vec2f) -> GraniteSurface {
    return granite_cut_surface(p,ng,gravity,fp,state,exposure,1.);
}

// Restrict the flake to the visible projected area in both directions.
// Apply the host cosine only after mixing the two reciprocal BRDFs.
fn continuum_granite_direct(s: GraniteSurface, v: vec3f, l: vec3f) -> vec3f {
    let nv = dot(s.normal, v);
    let nl = dot(s.normal, l);
    if nv <= 0.0 || nl <= 0.0 { return vec3f(0.0); }
    let frame = transpose(continuum_surface_frame(s.normal));
    let f0 = vec3f(0.043);
    let f_host = continuum_fast_far_brdf(frame * v, frame * l, s.albedo, s.roughness, f0);
    if s.coverage <= 0.0 { return f_host * nl; }
    let flake = transpose(continuum_surface_frame(s.flake_normal));
    let vf = flake * v;
    let lf = flake * l;
    var f_flake = vec3f(0.0);
    if vf.z > 0.0 && lf.z > 0.0 {
        let w_proj = min(1.0, vf.z / nv) * min(1.0, lf.z / nl);
        f_flake = continuum_smooth_ggx_kc(vf, lf, 0.25, f0) * w_proj;
    }
    return mix(f_host, f_flake, s.coverage) * nl;
}
