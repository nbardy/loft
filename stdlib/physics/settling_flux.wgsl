// A donor carries volume, horizontal momentum and the amount that settled
// this tick. Only the first three travel. c is dt / cell width in s/m.
// Slip uses one speed for the donor's full stencil, so the sum of its
// outgoing fractions cannot exceed one, even on a diagonal.
fn transport(q:vec4f,c:f32,axis:vec2f)->vec3f {
    let f=saturate(dot(q.yz,axis)*c/max(q.x,1.e-12));
    return q.xyz*f;
}
fn settle(q:vec3f,slope:vec2f,wind:vec2f,dt:f32,dx:f32,drag_s:f32,life_s:f32)->vec4f {
    if q.x<=1.e-12 {return vec4f(0.,0.,0.,max(0.,q.x));}
    // Project gravity onto y = h(x,z). Integrate linear slip towards
    // the terminal velocity exactly with the local tangent held fixed.
    let terminal=wind-9.81*drag_s*slope/(1.+dot(slope,slope));
    let v=mix(terminal,q.yz/q.x,exp(-dt/drag_s));
    let velocity=v*min(1.,(.82*dx/dt)/max(1.e-6,abs(v.x)+abs(v.y)));
    let carried=q.x*exp(-dt/life_s);
    return vec4f(carried,carried*velocity,q.x-carried);
}
