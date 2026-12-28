// Straight ray in homogeneous water. Distances are metres from the eye.
// depth = surface Y - eye Y, dy = unit ray Y, nonnegative coefficients per metre.
// For piecewise lighting sum scatter * source over consecutive intervals,
// then add endpoint radiance * the last transmission. Source includes
// scattering albedo, phase and surface illumination before depth decay.
struct WaterColumn {
    transmission: vec3f, // eye to end, independent of start
    scatter: vec3f,      // eye-weighted contribution from [start,end]
}

fn water_column(depth: f32, dy: f32, start: f32, end: f32,
                extinction: vec3f, downwelling: vec3f) -> WaterColumn {
    var entry = 0.;
    var leave = max(0.,end);
    let final_depth = depth-dy*leave;
    // Divide only for an actual crossing. A horizontal ray on the plane
    // takes the submerged limit. Air contributes neither loss nor light.
    if depth<0. {
        if final_depth<=0. { return WaterColumn(vec3f(1.),vec3f(0.)); }
        entry = min(leave,depth/dy);
    } else if final_depth<0. {
        leave = min(leave,depth/dy);
    }
    let near = clamp(start,entry,leave);
    let prior = near-entry;
    let span = leave-near;
    let path = extinction*(leave-entry);
    // Grow depth from the shallower endpoint to avoid cancellation.
    let d1 = max(0.,final_depth);
    let d0 = select(max(0.,depth)-dy*prior,d1+dy*span,dy>=0.);
    let tau = min(extinction*prior+downwelling*d0,path+downwelling*d1);

    // Integrate from the brighter end. Both exponential arguments stay
    // nonpositive even looking up through strong downwelling attenuation.
    // (1-exp(-x))/x tends to one. Below 1/4 the first omitted term of
    // the series is at most (1/4)^6 / 7! < 4.85e-8.
    let x = span*abs(extinction-dy*downwelling);
    let u = min(x,vec3f(.25));
    let series = 1.-u*(.5-u*(1./6.-u*(1./24.-u*(1./120.-u/720.))));
    let weight = select(series,(1.-exp(-x))/max(x,vec3f(.25)),x>=vec3f(.25));
    return WaterColumn(exp(-path),extinction*span*exp(-tau)*weight);
}
