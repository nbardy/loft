// The normalized vertical Boussinesq kernel at depth h is
// 3 h^3 / (2 pi (r^2+h^2)^(5/2)). In the plane, its radial primitive
// is r_vec times the expression below. This form is finite at r=0.
fn stress_potential(r:vec2f,h:f32)->f32 {
    let inv=inverseSqrt(h*h+dot(r,r));
    let z=h*inv;
    return .15915494309*inv*inv*(1./(1.+z)+z);
}

// Signed fraction of load from a polygon edge relative to a receiver.
// Green's theorem turns a 2D convolution into a contour integral.
// Integrate with a two-point Gauss rule, preserving clockwise holes.
fn stress_edge(a:vec2f,b:vec2f,h:f32)->f32 {
    let da=mix(a,b,.2113248654);
    let db=mix(b,a,.2113248654);
    return .5*(a.x*b.y-a.y*b.x)*(stress_potential(da,h)+stress_potential(db,h));
}

// Free vertical response of the loaded sheet. A contact at the floor
// eats all downward momentum, including when hit within this substep.
fn loaded_sheet(previous:vec2f,head:f32,depth:f32,dt:f32)->vec2f {
    let acceleration=head/depth-9.81;
    let velocity=previous.y+dt*acceleration;
    let height=previous.x+.5*dt*(previous.y+velocity);
    if height<=0. {return vec2f(0.);}
    return vec2f(height,velocity);
}
