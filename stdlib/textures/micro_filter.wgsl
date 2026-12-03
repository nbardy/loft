// Fragment-stage filters. Chart and point must share physical units for metric normals.
fn mc_pitch(q: vec2f) -> f32 { return max(length(dpdx(q)),length(dpdy(q))); }
fn mc_noise(q: vec2f, scale: f32) -> f32 {
    return (2.*noised2(q).x-1.)*bandlimit_weight(1.,scale*mc_pitch(q));
}
fn mc_edge(x: f32, bevel: f32, scale: f32) -> f32 {
    let w = max(bevel,.5*scale*fwidth(x));
    return smoothstep(-w,w,x);
}
fn mc_grain(q: vec2f, scale: f32) -> f32 {
    return .54*mc_noise(q,scale)+.29*mc_noise(2.13*NOISE_ROT*q+15.3,scale)
          +.17*mc_noise(4.77*transpose(NOISE_ROT)*q-11.2,scale);
}
// Overlapping 1.97x bands. Return height in mm, its *analytic* screen
// differentials and rejected slope variance. Rotation is applied to both
// Jacobian columns. Holding LOD constant avoids differentiating a quad's LOD.
fn mc_microrelief(chart: vec2f, point_mm: vec3f, strength: f32, scale: f32) -> vec4f {
    return mc_microrelief_differentials(chart,strength,scale,dpdx(chart),dpdy(chart),
        dpdx(point_mm),dpdy(point_mm),vec2f(dpdx(strength),dpdy(strength)));
}

fn mc_microrelief_differentials(chart: vec2f, strength: f32, scale: f32,
    chart_dx: vec2f, chart_dy: vec2f, ex: vec3f, ey: vec3f, strength_delta: vec2f) -> vec4f {
    var q = chart;
    var dx = chart_dx;
    var dy = chart_dy;
    var amplitude = strength;
    var envelope_grad = strength_delta;
    let area = cross(ex,ey);
    // Trace of J J^T in the surface metric. A unit-amplitude signed
    // quintic value field has expected variance 3620/4851 on each slope axis.
    var metric = max(0.,(dot(ey,ey)*dot(dx,dx)+dot(ex,ex)*dot(dy,dy)
                         -2.*dot(ex,ey)*dot(dx,dy))/max(dot(area,area),1e-16));
    var sum = vec4f(0);
    for(var i=0;i<4;i++) {
        let keep = bandlimit_weight(1.,max(length(dx),length(dy))*scale);
        let jet = noised2(q);
        let height = 2.*jet.x-1.;
        let grad = 2.*jet.yz;
        let differential = amplitude*vec2f(dot(grad,dx),dot(grad,dy))+height*envelope_grad;
        let variance = (1810./4851.)*amplitude*amplitude*metric;
        sum += vec4f(keep*amplitude*height,keep*differential,variance*(1.-keep*keep));
        q = 1.97*NOISE_ROT*q+vec2f(13.73,2.91);
        dx = 1.97*NOISE_ROT*dx;
        dy = 1.97*NOISE_ROT*dy;
        metric *= 1.97*1.97;
        envelope_grad *= .48;
        amplitude *= .48;
    }
    return sum;
}
fn mc_fold_roughness(base_rough: f32, extra_var: f32) -> f32 {
    let alpha = base_rough*base_rough;
    return min(1.,sqrt(sqrt(alpha*alpha+max(0.,extra_var))));
}

// Both differentials are height changes per screen pixel, in the units of p.
// Obtain dh_coarse at symmetric half-pixel offsets, with the footprint fixed.
fn mc_reconstruct_normal(p: vec3f, n: vec3f, dh_coarse: vec2f, d_micro: vec2f) -> vec3f {
    return mc_normal_from_differentials(n,dpdx(p),dpdy(p),dh_coarse+d_micro);
}

fn mc_normal_from_differentials(n: vec3f, dx: vec3f, dy: vec3f, derivative: vec2f) -> vec3f {
    let rx = cross(dy,n);
    let ry = cross(n,dx);
    let det = dot(dx,rx);
    let slope = (rx*derivative.x+ry*derivative.y)*sign(det)/max(abs(det),1e-16);
    return normalize(n-slope);
}
