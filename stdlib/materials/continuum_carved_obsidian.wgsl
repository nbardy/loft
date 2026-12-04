struct BasaltVesicle { slope: vec3f, height: f32, variance: f32 }
fn basalt_vesicle(p: vec3f, n: vec3f, fp: f32, seed: u32, pitch: f32,
                  radii: vec2f, axis: vec3f, depth_ratio: f32) -> BasaltVesicle {
    let gain = continuum_band_gain(fp,.32/radii.y,.70/radii.y);
    // Push the spherical slope covariance through the ellipsoid transform.
    // The inverse determinant accounts for the compressed occupied volume.
    let squeeze = 1.43;
    let axis_n = dot(n,axis);
    let projected = (2.+(squeeze*squeeze-1.)*(1.-axis_n*axis_n))/(2.*squeeze);
    let mean_r3 = .25*(radii.y+radii.x)*(dot(radii,radii));
    let trace = (1024.*3.14159265/945.)*depth_ratio*depth_ratio*mean_r3*projected/(pitch*pitch*pitch);
    let variance = trace*(1.-gain*gain);
    if gain==0. { return BasaltVesicle(vec3f(0),0.,variance); }
    let grid = p/pitch;
    let cell = bitcast<vec3u>(vec3i(floor(grid)));
    let key = continuum_hash(seed^(cell.x*73856093u)^(cell.y*19349663u)^(cell.z*83492791u));
    let r = mix(radii.x,radii.y,glass_random(key+7u));
    let jitter = vec3f(vec3u(key&1023u,(key>>10u)&1023u,(key>>20u)&1023u))/1023.-.5;
    let q = ((fract(grid)-.5)*pitch-(pitch-2.*r)*jitter)/r;
    let elliptical = q+(squeeze-1.)*dot(q,axis)*axis;
    let derivative = elliptical+(squeeze-1.)*dot(elliptical,axis)*axis;
    let bowl = max(0.,1.-dot(elliptical,elliptical));
    return BasaltVesicle(4.*gain*depth_ratio*bowl*derivative,-gain*depth_ratio*r*bowl*bowl,variance);
}

fn basalt_clast(p: vec3f, seed: u32) -> f32 {
    // An angular chip occupies a bounded oblique cell. Its silhouette
    // comes from cleavage planes and falls away before a cell boundary.
    let grid = vec3f(.8*p.x+.6*p.z,p.y,.8*p.z-.6*p.x)/.019;
    let i = bitcast<vec3u>(vec3i(floor(grid)));
    let key = continuum_hash(seed^(i.x*73856093u)^(i.y*19349663u)^(i.z*83492791u));
    let jitter = vec3f(vec3u(key&1023u,(key>>10u)&1023u,(key>>20u)&1023u))/1023.-.5;
    let q = abs(fract(grid)-.5-.23*jitter);
    let wedge = q.x+q.y*.91+q.z*1.28;
    return 1.-smoothstep(.22,.33,wedge);
}

// The actual host-field depth and geometric wall normal arrive from the hit.
// Only the vesicles and fine donor relief perturb this normal a second time.
fn carved_obsidian(p: vec3f,n: vec3f,fp: MaterialFootprint,ctl: vec4f,seed: u32,
                   scale: f32,depth: f32) -> ObsidianSurface {
    let cut = fracture_cut(p,scale,seed);
    let aa = min(.006,.45*fp.width_m);
    let rim = select(select(.013,.030,cut.cause==1u),.048,cut.cause==2u)*scale;
    // Host fragments bridge the brecciated margin. Their solid-looking
    // facets peter out before the deepest part of the glass pool.
    let grains = glass_grit(p*125.,seed+803u);
    let clast = basalt_clast(p,seed+372u)*continuum_band_gain(fp.width_m,28.,85.);
    let thickness = rim+select(0.,scale*(.014*grains+.065*clast),cut.cause==2u);
    let glass = smoothstep(max(.00025,thickness-aa),thickness+.018*scale+aa,depth);
    let collar = smoothstep(.0002,.011*scale,depth)*(1.-glass);
    let chip = select(0.,clast,cut.cause==2u)*collar;
    let pore = basalt_pore(p,fp.width_m,seed);
    let pit = basalt_vesicle(p,n,fp.width_m,seed+411u,.052,vec2f(.0145,.0225),
                             normalize(vec3f(.65,-.18,.65)),.195);
    let gas = .27+.73*smoothstep(.27,.68,glass_grit(p*9.3,seed+716u));
    let fabric = glass_grit(p*32.,seed+801u);
    let matrix = vec3f(.021,.024,.027)*(.73+.51*fabric+.20*(grains-.5)*continuum_band_gain(fp.width_m,70.,175.)-.18*pore.w);
    let color = mix(matrix,vec3f(.0043,.0062,.0081),glass)+chip*vec3f(.030,.022,.014);
    let rough = mix(.58+.10*fabric,.046+.025*(1.-ctl.z),glass)+.12*chip;
    let slope = (1.-glass)*(gas*pit.slope+pore.xyz);
    let wall = normalize(n-(slope-n*dot(n,slope)));
    let state = ContinuumMacroState(cut.across,cut.tangent,seed,cut.tangent,.04*collar,color,
        continuum_fold_residual_variance(rough,pow((1.-glass)*gas,2.)*pit.variance),glass,wall,-depth);
    return continuum_obsidian_from_macro(p,n,fp,ctl,seed,state);
}
