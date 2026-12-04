fn specimen_material(p: vec3f,ng: vec3f,fp: MaterialFootprint,shape: u32,period: f32) -> StudioSurface {
    let ctl = {{CONTROLS}}();
    if {{PROVENANCE}}().x>.5 {
        // Evaluate the uncached study on the same three projections as the
        // wrapper. An abrupt winner-take-all chart boundary would otherwise
        // appear as a triangular material change in the old sphere.
        let basis = continuum_surface_frame(ng);
        let weights = granite_chart_weights(ng);
        var sum: ContinuumTexel;
        for (var axis=0u;axis<3u;axis++) {
            if weights[axis]==0. { continue; }
            let chart = transpose(continuum_box_basis(axis,ng));
            let dx = (chart*fp.dx_m).xy;
            let dy = (chart*fp.dy_m).xy;
            let width = continuum_major_axis(dot(dx,dx),dot(dx,dy),dot(dy,dy));
            let o = study_granite_texel((chart*p).xy,width,u32(round(ctl.w)));
            let j = mat2x2f((chart*basis[0]).xy,(chart*basis[1]).xy);
            let t = continuum_pullback(study_linear(o),j);
            sum.pigment_phase += weights[axis]*t.pigment_phase;
            sum.slope_height_r4 += weights[axis]*t.slope_height_r4;
            sum.second_mask += weights[axis]*t.second_mask;
        }
        let m = continuum_reconstruct_moments(sum);
        let n = basis*m.normal_ts;
        return StudioSurface(sum.pigment_phase.rgb+.25,n,clamp(m.r_eff,.04,1.),n,0.,.043);
    }
    let s = continuum_granite_surface(p,ng,vec3f(0,-1,0),fp,ContinuumStatus[0],ctl.xy);
    return StudioSurface(s.albedo,s.normal,s.roughness,s.flake_normal,s.coverage,.043);
}
fn specimen_phase(uv: vec2f) -> vec3f {
    let q = vec2u(clamp(floor(uv*256.),vec2f(0),vec2f(255)));
    let t = continuum_unpack_texel(continuum_load(q.x+256u*q.y),bitcast<f32>(ContinuumStatus[0].gain_bits));
    if t.pigment_phase.a>.5 { return vec3f(0,0,1); }
    if t.second_mask.w>.5 { return vec3f(0,1,0); }
    return vec3f(1,0,0);
}
