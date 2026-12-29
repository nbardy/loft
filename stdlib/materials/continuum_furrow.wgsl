// A band of cuts that follows a rest-space level set. Field.xy is the
// local gradient in chart metres, field.z the signed value, not a
// distance. Convert locally, so a compressed fibre retains its width.
// Gradients of the support window affect coverage only.
struct Furrow {
    slope:vec2f,
    bed:f32,
    shoulder:f32,
    lost:f32,
}
fn continuum_furrow(field:vec3f, span:mat2x2f, pull:mat2x2f,
                    width_m:f32, depth_m:f32, min_gradient:f32)->Furrow {
    let g2=dot(field.xy,field.xy);
    let r=inverseSqrt(max(min_gradient*min_gradient,g2));
    let dir=field.xy*r;
    let x=field.z*r;
    let footprint=transpose(span)*dir;
    // exp(-d² / w²) has variance w² / 2. A box of span p adds p² / 12.
    // Conserve the integrated bed across a grazing footprint.
    let w2=width_m*width_m+dot(footprint,footprint)/6.;
    let gain=width_m*inverseSqrt(w2);
    let profile=gain*exp(-x*x/w2);
    let world=pull*dir;
    let bed=profile*smoothstep(.04,1.,g2/(min_gradient*min_gradient));
    // The worn side of the cut receives a smaller upturned lip.
    let h=x-1.42*width_m;
    let rim=gain*exp(-h*h/w2);
    let derivative=2.*depth_m*(x*bed-.26*h*rim)/w2;
    // Integrated slope-squared power scales as w^-3 after convolution.
    let sigma=depth_m/width_m;
    let variance=.29*sigma*sigma*(1.-gain*gain*gain)*(bed+rim)*dot(world,world);
    return Furrow(derivative*world,bed,rim,variance);
}
