// Signed velocity on the face from column A to B. Integrate Coulomb
// friction with a static dead zone. Gravity is projected onto a sloping
// bed. Switching from moving to static friction cannot reverse the sign.
// dx in metres, dt in seconds, friction is tan(angle of repose).
// pressure_drop is the horizontal pressure difference divided by bulk
// density (m²/s²). Only the gravity term is projected onto the slope.
fn face_speed(v:f32,drop:f32,pressure_drop:f32,dx:f32,dt:f32,friction:f32)->f32 {
    let slope=drop/dx;
    let gravity=9.81*dt/(1.+slope*slope);
    let drive=v+gravity*slope+dt*pressure_drop/dx;
    let resistance=friction*(1.-.27*smoothstep(.04,.93,abs(v)));
    let free=sign(drive)*max(0.,abs(drive)-gravity*resistance);
    // With four neighbours a donor keeps at least 25% of its layer
    // even if all four face velocities point out at the same time.
    let limit=.1875*dx/dt;
    return clamp(free/(1.+.44*dt),-limit,limit);
}

// A single signed transfer is subtracted from A and added to B. Only
// the depth of mobile sand at the donor determines the outgoing flux.
fn depth_flux(a:f32,b:f32,v:f32,dt_over_dx:f32)->f32 {
    return select(a,b,v<0.)*v*dt_over_dx;
}
