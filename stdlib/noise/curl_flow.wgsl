// Include grad_deriv.wgsl. Position and signed distance share units.
// Perpendicular of grad(psi) in 2D; curl of three decorrelated potentials in 3D.
fn noise_perp(g: vec2f) -> vec2f { return vec2f(g.y,-g.x); }
fn curl2(p: vec2f) -> vec2f { return noise_perp(noised2(p).yz); }
fn noise_curl3(p: vec3f, ramp: f32, grad_ramp: vec3f) -> vec3f {
    let x = noised3(p);
    let y = noised3(p+vec3f(9.7,41.1,3.4));
    let z = noised3(p+vec3f(81.1,6.4,32.7));
    let curl = vec3f(z.z-y.w,x.w-z.y,y.y-x.z);
    return ramp*curl + cross(grad_ramp,vec3f(x.x,y.x,z.x)-0.5);
}
fn curl3(p: vec3f) -> vec3f { return noise_curl3(p,1.0,vec3f(0)); }
// Odd C2 ramp and its derivative on the fluid side of a solid boundary.
fn noise_ramp(distance: f32, width: f32) -> vec2f {
    let t = min(1.0,distance/width);
    let t2 = t*t;
    return vec2f(t*(15.0+t2*(3.0*t2-10.0))*0.125,1.875*(1.0-t2)*(1.0-t2)/width);
}
// Apply to any scalar potential (value,dx,dy), including a mean current.
// Positive distance is fluid, normal = grad(distance), width > 0. The
// nonzero derivative at the wall retains tangential slip.
fn curl_boundary2(psi: vec3f, distance: f32, normal: vec2f, width: f32) -> vec2f {
    if distance<0.0 { return vec2f(0); }
    let r = noise_ramp(distance,width);
    return noise_perp(r.x*psi.yz+psi.x*r.y*normal);
}
// Ramp the full vector potential. This version needs only a normal, also on
// curved obstacles. At the wall grad(r) x A lies in the tangent plane.
fn curl_boundary3(p: vec3f, distance: f32, normal: vec3f, width: f32) -> vec3f {
    if distance<0.0 { return vec3f(0); }
    let r = noise_ramp(distance,width);
    return noise_curl3(p,r.x,r.y*normal);
}
struct FlowPhases { uv0: vec2f, uv1: vec2f, blend: f32 }
alias loft_type_FlowPhases = FlowPhases;
// velocity in UV/second, period in seconds. Blend the two sampled values.
fn dual_phase_flow(uv: vec2f, velocity: vec2f, time: f32, period: f32) -> FlowPhases {
    let a = fract(time/period);
    let b = fract(a+0.5);
    return FlowPhases(uv-(a-0.5)*period*velocity,uv-(b-0.5)*period*velocity,abs(2.0*a-1.0));
}
