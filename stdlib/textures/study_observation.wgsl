// A single physical surface observation. slope is dh/du,d h/dv in metres
// per metre. r4 includes only the analytic residual lost before this sample.
struct StudyObservation {
    color: vec3f, slope: vec2f, height_m: f32, r4: f32, phase: vec2f,
}

fn study_linear(s: StudyObservation) -> ContinuumTexel {
    return ContinuumTexel(vec4f(s.color-.25,s.phase.x),vec4f(s.slope,s.height_m,s.r4),
        vec4f(s.slope.xxy*s.slope.xyy,s.phase.y));
}

// The period closes vertex identities and the physical positions at a trunk
// seam. Each overlapping patch reads an inset of the source, never a hard
// wrap across opposite sides of the photographed study chart.
fn study_patch(bank: u32, q: vec2f, period: f32, footprint: f32, state: ContinuumState,
               rotate: bool, broad_contrast: f32, native_detail: f32) -> ContinuumTexel {
    let gain = bitcast<f32>(state.gain_bits);
    let pitch = bitcast<f32>(select(state.pitch0_bits,state.pitch1_bits,bank==1u));
    let span = 256.*pitch;
    // The broad timber donor overscans each 440 mm patch so neighboring
    // patches can choose different 0.5 m sections at the original scale.
    let interval = select(.76*span,.44,bank==1u);
    let count = max(1,i32(ceil(period/interval)));
    let stride = vec2f(select(interval,period/f32(count),period>0.),interval);
    let nearest = vec2i(floor(q/stride+.5));
    let frac = q/stride-vec2f(nearest);
    let neighbor = vec2i(sign(frac));
    let w = .5*smoothstep(vec2f(.39),vec2f(.5),abs(frac));
    let lod = log2(max(1.,footprint/pitch));
    let turns = array(vec2f(1,0),vec2f(0,1),vec2f(-1,0),vec2f(0,-1));
    var sum: ContinuumTexel;
    for (var i=0u; i<4u; i++) {
        let side = vec2u(i&1u,i>>1u);
        let weight = select(1.-w,w,side==vec2u(1));
        let alpha = weight.x*weight.y;
        if alpha == 0. { continue; }
        let site = nearest+vec2i(side)*neighbor;
        let key = vec2i(select(site.x,((site.x%count)+count)%count,period>0.),site.y);
        let h = continuum_hash(continuum_hash(bitcast<u32>(key.x)^state.seed)^bitcast<u32>(key.y));
        let centered = all(key==vec2i(0)) && state.seed==1u;
        let x = turns[select(0u,h&3u,rotate && !centered)];
        let mirror = select(1.,-1.,!centered && (h&16u)!=0u);
        let rot = mat2x2f(mirror*x,vec2f(-x.y,x.x));
        let slack = max(vec2f(0),1.-1.24*stride/span);
        let shift = select(slack*(unpack4x8unorm(h).zw-.5),vec2f(0),centered);
        let uv = .5+rot*(q-vec2f(site)*stride)/span+shift;
        let baked = continuum_sample_trilinear(bank,uv,lod,gain);
        var tile = baked;
        if broad_contrast<1. {
            let mean = continuum_sample_mip(bank,vec2f(.5),8u,gain);
            tile = continuum_mix(mean,baked,broad_contrast);
        }
        if native_detail>0. {
            // At a hand-lens footprint the fine inset cannot supply the exact
            // local fibre or crystal phase everywhere on this broad face.
            // Recover its registered residual from the ORIGINAL evaluator at
            // this patch's physical position. Use exactly the same phase and
            // rotation for primary, reflected and compute-space observations.
            let direct = study_linear(study_native_texel((uv-.5)*span,footprint,u32(bitcast<f32>(state.p1))));
            // The change of host applies to the broad band only. Preserve
            // the measured high-frequency colour and derivative on that host.
            let shift_mu = tile.slope_height_r4.xy-baked.slope_height_r4.xy;
            let d = direct.slope_height_r4.xy;
            var resolved = direct;
            resolved.pigment_phase += vec4f(tile.pigment_phase.rgb-baked.pigment_phase.rgb,0);
            resolved.slope_height_r4 += tile.slope_height_r4-baked.slope_height_r4;
            resolved.second_mask += vec4f(d.xxy*shift_mu.xyy+shift_mu.xxy*d.xyy+
                shift_mu.xxy*shift_mu.xyy,0);
            tile = continuum_mix(tile,resolved,native_detail);
        }
        let t = continuum_pullback(tile,rot);
        sum.pigment_phase += alpha*t.pigment_phase;
        sum.slope_height_r4 += alpha*t.slope_height_r4;
        sum.second_mask += alpha*t.second_mask;
    }
    return sum;
}

fn study_chart(q: vec2f, period: f32, footprint: f32, state: ContinuumState, rotate: bool,
               broad_contrast: f32, use_native_detail: bool) -> ContinuumTexel {
    let original = select(0.,1.-smoothstep(.00082,.00122,footprint),use_native_detail);
    var broad = study_patch(1u,q,period,footprint,state,rotate,broad_contrast,original);
    let fine_weight = 1.-original;
    if fine_weight>0. {
        let fine = study_patch(0u,q,period,footprint,state,rotate,1.,0.);
        let a = broad.slope_height_r4.xy;
        let b = fine.slope_height_r4.xy*fine_weight;
        broad.pigment_phase = vec4f(broad.pigment_phase.rgb+fine_weight*fine.pigment_phase.rgb,
            mix(broad.pigment_phase.a,fine.pigment_phase.a,fine_weight));
        // E[(a+b)(a+b)^T]. The registered bands carry the low and high
        // slope observations. Keep their cross term before folding a mip.
        broad.second_mask += vec4f(fine_weight*fine_weight*fine.second_mask.xyz+
            a.xxy*b.xyy+b.xxy*a.xyy,0);
        broad.second_mask.w = mix(broad.second_mask.w,fine.second_mask.w,fine_weight);
        broad.slope_height_r4 += fine_weight*fine.slope_height_r4;
    }
    return broad;
}
