// SPDX-License-Identifier: Apache-2.0
//@import "micro_breakup.wgsl"
// Leathery skin in rest mm. dp contains the two pixel vectors pulled back
// to rest space. The columns of frame are the surface gradients of rest XYZ.
// For rigid skin use the tangent projector. detail.gradient stays in rest
// space until the material layers are composed. variance_trace is already
// measured in the posed tangent plane, ready for sm_prepare_film.
struct Hide4K {
    detail: SM_Breakup,
    alpha: vec2f,       // wet ridge, dusty trough (GGX slope widths)
    wet: f32,
    ridge: f32,
    bruise: f32,
    blood: f32,
    healed: f32,
    abrasion: f32,
    ash: f32,
}

// A compact depression with a raised fibrotic rim. For t = r²/R²,
// P = (11t/3 - 1)(1-t)^3 has zero volume integral. The per-axis integral
// of its squared derivative is 4π/3 ∫ (2rP'(r²))² r² dr = 1.25470.
// Multiply by R, depth² and site density for the missing slope moment.
fn hide_pits(p: vec3f, fp_major: f32, metric: f32, pitch: f32, radius: f32,
             depth: f32, density: f32, seed: u32) -> SM_Breakup {
    let k = sm_band_keep(fp_major,.22*radius,.76*radius);
    var d: SM_Breakup;
    let power = 1.25470*metric*density*(.8*radius)*depth*depth/(pitch*pitch*pitch);
    d.variance_trace = power*(1.-k*k);
    if k<=0. { return d; }

    // Maximum radius + jitter is less than a cell. The eight corners
    // cover the whole support even when the sample crosses a cell face.
    let q = p/pitch;
    let cell = bitcast<vec3u>(vec3i(floor(q)));
    let f = fract(q);
    for (var i=0u; i<8u; i++) {
        let offset = (vec3u(i)>>vec3u(0,1,2))&vec3u(1u);
        let key = (cell+offset)*vec3u(0x8da6b343u,0xd8163841u,0xcb1ab31fu);
        let h = hash_u(key.x^key.y^key.z^seed);
        if f32(h>>24u)>=256.*density { continue; }
        let jitter = vec3f((vec3u(h)>>vec3u(0,8,16))&vec3u(255u))/255.-.5;
        let r = radius*(.6+.4*rnd(h+19u));
        let u = (f-vec3f(offset)-.78*jitter)*(pitch/r);
        let t = dot(u,u);
        let w = max(0.,1.-t);
        let a = k*depth*w*w/3.;
        d.height_mm += a*(11.*t-3.)*w;
        d.gradient += a*(40.-88.*t)*u/r;
    }
    return d;
}

// Signed distance and its gradient define the bed of an expression crease.
// The Gaussian broadens only across the fold, preserving its cross-section.
fn hide_crease(distance_mm: vec4f, dp: mat2x3f, width: f32, depth: f32) -> vec4f {
    let pixel = transpose(dp)*distance_mm.yzw;
    let s2 = width*width+dot(pixel,pixel)/12.;
    let h = -depth*width*inverseSqrt(s2)*exp(-.5*distance_mm.x*distance_mm.x/s2);
    return vec4f(h,-h*distance_mm.x*distance_mm.yzw/s2);
}

// scar and fold are signed heights and gradients in rest mm. Use the
// sculpt's actual cut field so old tissue, blood and relief share a bank.
// oil_zone locates sweat, tension elongates pores along the pull of skin.
fn hide_4k_micro(p: vec3f, dp: mat2x3f, frame: mat3x3f, oil_zone: f32, tension: f32,
                 scar: vec4f, fold: vec4f, seed: u32) -> Hide4K {
    let fp_major = sm_fp_major(dp);
    let metric = vec3f(dot(frame[0],frame[0]),dot(frame[1],frame[1]),dot(frame[2],frame[2]));
    let stretch = mix(vec3f(1),vec3f(1.24,.72,1.),tension);
    let stretched_fp = sm_fp_major(mat2x3f(dp[0]*stretch,dp[1]*stretch));
    let stretched_metric = dot(metric,stretch*stretch);
    let broad = bcc_noise(p/16.,seed).x;
    let island = bcc_noise(p/23.,seed+101u).x;
    let grain = bcc_noise(p/5.4,seed+3u);
    let k = sm_band_keep(fp_major,1.8,7.2);
    let mass = k*grain.x;
    let cluster = smoothstep(-.41,.47,mass+.36*broad);
    let loose = .49+.51*tension;

    // Sparse 3–8 mm healed craters group in abraded zones. The smaller
    // pits are up to 0.15 mm deep. They disappear at portrait pitch.
    var d = hide_pits(p,fp_major,dot(metric,vec3f(1)),13.,7.6,.68*loose,.43,seed+5u);
    let pock = saturate(-2.55*d.height_mm);
    // Modulate depth, never site membership, with the continuous field.
    // A density threshold evaluated per pixel can slice a pit in half.
    let pits = hide_pits(p*stretch,stretched_fp,stretched_metric,.96,.35,
                         .15*loose*(.68+.32*cluster),.51,seed+7u);
    d.height_mm += pits.height_mm+.43*loose*mass;
    d.gradient += pits.gradient*stretch+(.43/5.4)*loose*k*grain.yzw;
    d.variance_trace += pits.variance_trace
        + .584715*dot(metric,vec3f(1))*(.43/5.4)*(.43/5.4)*loose*loose*(1.-k*k);

    // At 0.33 mm/px these bands retain 94% and 69% of their frontal
    // slopes. Keep the oil islands registered to the grouped nodules.
    // bcc_noise has derivative variance 0.584715 per axis.
    let scale = vec2f(1.32,.60);
    let amplitude = vec2f(.125,.039)*loose*(.43+.91*cluster);
    var raised = 0.;
    for (var i=0u; i<2u; i++) {
        let pitch = scale[i];
        let keep = sm_band_keep(stretched_fp,.34*pitch,1.33*pitch);
        let slope = amplitude[i]/pitch;
        d.variance_trace += .584715*stretched_metric*slope*slope*(1.-keep*keep);
        if keep>0. {
            let nodule = bcc_noise(p*stretch/pitch,seed+13u+i);
            d.height_mm += keep*amplitude[i]*nodule.x;
            d.gradient += keep*slope*nodule.yzw*stretch;
            raised += keep*select(1.,.46,i==1u)*nodule.x;
        }
    }

    // Short transverse splits between groups, interrupted by intact
    // banks. A Gaussian trench has integrated slope power √π d²/(2σ).
    let split = bcc_noise(p*stretch/1.83,seed+21u);
    let axis = split.yzw*stretch;
    let inv = inverseSqrt(max(.16,dot(axis,axis)));
    let field = vec4f(split.x*1.83,axis)*inv;
    let width = .064;
    let cut = .055*loose*smoothstep(-.24,.40,-mass+.26*broad);
    let crack = hide_crease(field,dp,width,cut);
    let along = transpose(dp)*field.yzw;
    let ratio = width*inverseSqrt(width*width+dot(along,along)/12.);
    let keep = sm_band_keep(stretched_fp,.56,2.4);
    d.height_mm += keep*crack.x;
    d.gradient += keep*crack.yzw;
    d.variance_trace += .88623*cut*cut/(width*1.83)*(1.-keep*keep*ratio*ratio*ratio);

    let scar_keep = sm_band_keep(fp_major,.73,3.3);
    let healed = saturate(pock+.32*abs(scar.x)*scar_keep);
    // Only the narrow shoulder remains to shade on a pre-sculpted cut.
    let injury = .082*scar_keep*scar+fold;
    d.height_mm += injury.x;
    d.gradient += injury.yzw;
    let trough = saturate(pock-4.6*pits.height_mm-9.*keep*crack.x-.73*injury.x);
    let ridge = smoothstep(-.32,.43,.65*mass+.91*raised-.82*trough);
    let vein = (1.-smoothstep(.018,.113+.05*fp_major,abs(grain.x+.22*broad)))
             *k*smoothstep(-.12,.56,-broad);
    // Large regions own the finish. Only broken skin and the banks of
    // deep scars collect dark clot, even on the wet side of the face.
    let abrasion = smoothstep(-.05,.48,island+.42*mass+.35*healed);
    let dirt = smoothstep(.04,.58,-island+.51*trough-.48*oil_zone);
    let bruise = saturate(.31-.51*broad-.22*mass+.32*vein+.46*healed+.25*abrasion);
    let blood = smoothstep(.16,.76,.43*oil_zone+.33*mass-.43*broad+.65*healed-.31)
              *(.25+.75*max(abrasion,healed));
    let sweat = smoothstep(.29,.82,.68*oil_zone+.37*ridge+.47*blood-.74*dirt);
    let wet = sweat*(1.-.83*dirt);
    let alpha = vec2f(mix(.35,.105,wet),mix(.48,.69,dirt));
    d.log_mel_blood = vec2f(.21*broad-.14*raised+.19*trough,
                            .38*mass+.67*vein+.74*blood+.36*healed);
    d.spec_mul = mix(.12,1.85,wet)*(1.-.73*dirt);
    return Hide4K(d,alpha,wet,ridge,bruise,blood,healed,abrasion,dirt);
}

// Preserve the spectral base under a cool iron-ash patina. Absorbed
// blood in the dermis already entered KM via log_mel_blood above.
fn hide_4k_albedo(h: Hide4K, spectral: vec3f) -> vec3f {
    let umber = spectral*vec3f(.46,.68,.78)+vec3f(.024,.018,.016);
    let iron = mix(vec3f(.052,.045,.043),vec3f(.043,.027,.043),h.bruise);
    let base = mix(umber,iron,.23+.64*h.bruise)*(.88+.21*h.ridge);
    let ash = mix(base,vec3f(.078,.077,.079),.52*h.ash);
    let tissue = mix(ash,vec3f(.135,.052,.063),.47*h.abrasion);
    let scar = mix(tissue,vec3f(.103,.052,.064),.52*h.healed);
    let clot = mix(vec3f(.014,.003,.006),vec3f(.067,.006,.009),h.wet);
    return mix(scar,clot,.92*h.blood);
}
