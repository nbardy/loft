// Split the vertical kinetic energy of a pair of equal masses. The
// pressure scale cancels. Supply a positive isotropic speed in m/s.
fn shared_rise(velocity:vec2f,closing:vec2f,isotropic:f32,amount:f32)->f32 {
    let approach=max(vec2f(0.),closing);
    let weights=approach*approach+isotropic*isotropic;
    let total=dot(velocity,velocity);
    let target_energy=total*weights.x/(weights.x+weights.y);
    return sqrt(mix(velocity.x*velocity.x,target_energy,amount));
}
// Rotate without changing horizontal travel in still air. The limit
// is relative to the outward normal, including the original seam.
fn deflected_throw(v:vec2f,axis:vec2f,angle:f32,limit:f32)->vec2f {
    let t=vec2f(-axis.y,axis.x);
    let before=atan2(dot(t,v),dot(axis,v));
    let arc=clamp(before+angle,-limit,limit)-before;
    return cos(arc)*v+sin(arc)*vec2f(-v.y,v.x);
}
