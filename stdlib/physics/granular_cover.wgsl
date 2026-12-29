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

// Staggered face, with tangent reconstructed at the same physical site.
// Project on the Coulomb disk once in the horizontal plane. A slope of
// 45 degrees to the mesh has the same static threshold as an axial one.
fn sheet_speed(v:vec2f,drop:vec2f,pressure:vec2f,dx:f32,dt:f32,mu:f32,contact:f32)->f32 {
    // Separated columns carry their horizontal momentum through a gap.
    // Scale contact forces by the supported fraction of the dual face,
    // but keep the Courant limit tied to the *whole* time interval.
    if contact<=0. {return clamp(v.x,-.1875*dx/dt,.1875*dx/dt);}
    let held=contact*dt;
    let resistance=mu*(1.-.27*smoothstep(.04,.93,length(v)));
    // An oversteep face can fail on an internal plane. Of the
    // available slopes q <= |drop|/dx the fastest lateral slide
    // maximises (q-mu)/(1+q²). This stops a vertical cut locking
    // up at zero lateral acceleration as its height increases.
    let limit=resistance+sqrt(1.+resistance*resistance);
    let slope=drop/max(dx,length(drop)/limit);
    let gravity=9.81*held/(1.+dot(slope,slope));
    let drive=v+gravity*slope+(held/dx)*pressure;
    let speed=length(drive);
    let slip=max(0.,speed-gravity*resistance)/(1.+.44*held);
    return drive.x/max(1e-7,speed)*min(.1875*dx/dt,slip);
}
