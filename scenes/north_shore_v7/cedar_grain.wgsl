// Unroll the live trunk into its rest coordinates. Apply the gradient
// through the local taper and the distortion around healed wounds once.
fn cedar_sample(hit:CnHit,period:f32,j:mat2x2f,xy:vec2f,fp:f32)->ContinuumTexel {
    let uv=xy/vec2f(period,24.);
    let detail=fibrous_bark(hit.p_m,vec3f(0,0,1),vec3f(0,1,0),uv,
        period/RS_TAU,24.,fp,hit.seed,false);
    let slope=transpose(j)*(-detail.normal.xy/max(.01,detail.normal.z));
    // Exposed sapwood dries towards silver. Keep the underlying macro
    // trough mask separate so its shadow cannot tint intact ridges.
    let silver=dot(detail.albedo,vec3f(.315,.591,.094));
    let pigment=mix(detail.albedo,vec3f(silver),.213)*vec3f(1.61,1.64,1.71);
    let rough2=detail.rough*detail.rough;
    return ContinuumTexel(vec4f(pigment,1.),vec4f(slope,0.,rough2*rough2),
        vec4f(slope.xxy*slope.xyy,0.));
}

fn standing_grain(t:ContinuumTexel,hit:CnHit,stem:CnStem)->ContinuumTexel {
    let pu=stem.d_lps[0];
    let pv=stem.d_lps[1];
    let n=cross(pu,pv);
    let area=dot(n,n);
    let trace=dot(pu,pu)+dot(pv,pv);
    if area<=1e-12*trace*trace {return t;}
    let dual=transpose(mat2x3f(cross(pv,n),cross(n,pu)))*(1./area);
    let ellipse=aniso_ellipse_2tap(dual*hit.fp.dx_m,dual*hit.fp.dy_m,1.,2.,0.);
    // Retain the original wound chart on branch collars. Elsewhere
    // replace the large baked colour plates down to a resolvable split.
    let healed=saturate(stem.collar.opening+stem.collar.shoulder);
    let w=(.981-.24*healed)*(1.-smoothstep(.009,.024,ellipse.eff_tx));
    if w<=0. {return t;}
    let frame=continuum_surface_frame(hit.ng);
    let j=dual*mat2x3f(frame[0],frame[1]);
    let delta=ellipse.delta_st;
    var grain=cedar_sample(hit,stem.reference_m,j,stem.lps.xy+delta,ellipse.eff_tx);
    if dot(delta,delta)>0. {
        let other=cedar_sample(hit,stem.reference_m,j,stem.lps.xy-delta,ellipse.eff_tx);
        grain=continuum_mix(grain,other,.5);
    }
    // The bank uses aperture as a growth mask. Soften the old page's
    // clefts away from collars. A second mask would regrow moss here.
    grain.pigment_phase.a=mix(t.pigment_phase.a,1.,.27*(1.-healed));
    grain.slope_height_r4.z=t.slope_height_r4.z;
    grain.second_mask.w=t.second_mask.w;
    return continuum_mix(t,grain,w);
}
