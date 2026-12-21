fn low_cell(i:vec3i)->vec3f {
    if any(i<vec3i(0)) || any(i>=LOW_CELLS) {return vec3f(0.);}
    return LayerLight[low_index(i)].xyz;
}
// Interpolate extinction, directly lit extinction and opacity. Z is
// zero outside the lattice, so transmittance approaches one at its rim.
fn low_field(position:vec3f)->vec3f {
    let p=(position-LOW_MIN)/LOW_PITCH-.5;
    let i=vec3i(floor(p));
    if any(i<vec3i(-1)) || any(i>=LOW_CELLS) {return vec3f(0.);}
    let u=fract(p);
    let a=mix(low_cell(i),low_cell(i+vec3i(1,0,0)),u.x);
    let b=mix(low_cell(i+vec3i(0,1,0)),low_cell(i+vec3i(1,1,0)),u.x);
    let c=mix(low_cell(i+vec3i(0,0,1)),low_cell(i+vec3i(1,0,1)),u.x);
    let d=mix(low_cell(i+vec3i(0,1,1)),low_cell(i+1),u.x);
    return mix(mix(a,b,u.y),mix(c,d,u.y),u.z);
}
fn floor_transmittance(p:vec3f)->f32 {
    if layer_settings().x<=0. {return 1.;}
    return 1.-low_field(p).z;
}
