// A convected gravity-capillary surface and the corresponding sunlight on
// a submerged receiver. Metres, seconds, Y up. The two queries share the
// phases, dispersion, slope amplitudes and spatial cutoffs.
struct RippleFocus {
    light: vec3f, // unit direction to the sun in water
    entry: vec3f, // intercept of that ray with the mean water plane
    path: f32,    // distance from receiver to entry
    gain: f32,    // redistribution only, before Fresnel and absorption
}

struct rf_Mode {
    d: vec2f,
    k: f32,
    omega: f32,
    a: f32,
    full: f32,
}

fn rf_random(k: u32) -> f32 {
    var a = k*747796405u+2891336453u;
    a = ((a>>((a>>28u)+4u))^a)*277803737u;
    return f32((a>>22u)^a)/4294967296.;
}

fn rf_mode(i: u32, pixel: f32) -> rf_Mode {
    let phase = 6.28318530718*rf_random(i+912u);
    let d = vec2f(cos(phase),sin(phase));
    let k = 13.*pow(1.594,f32(i));
    let omega = sqrt(9.81*k+.000074*k*k*k);
    let damp = 1.-smoothstep(1.27,3.86,pixel*k);
    let amplitude = exp(-.129*f32(i));
    return rf_Mode(d,k,omega,.042*damp*amplitude,.042*amplitude);
}

// Returns (height, dh/dx, dh/dz). Preserve the original summation order.
fn ripple_surface(xz: vec2f, pixel: f32, t: f32) -> vec3f {
    var value = vec3f(0.);
    let stream = xz-vec2f(-.039,.156)*t;
    for (var i=0u; i<9u; i++) {
        let m = rf_mode(i,pixel);
        let h = m.k*dot(stream,m.d)-m.omega*t+f32(i)*1.76;
        value += m.a*vec3f(sin(h)/m.k,m.d*cos(h));
    }
    return value;
}

// Supply a direction towards an above-horizon sun and positive vertical
// depth to the mean plane. For horizontal entry u and depth h, a flat ray
// lands at u - h*r. Linearizing Snell in surface slope g gives
//     landing = u - h*r + h*M*g,   M = (1 - eta*sun.y/q)(I + r r^T).
// Thus the first-order compression at a crest is +h*k*a*d^T M d.
fn ripple_focus(p: vec3f, sun: vec3f, depth: f32, pixel: f32, t: f32) -> RippleFocus {
    let eta = 1./1.333;
    let l = normalize(sun);
    let h = max(0.,depth);
    let q = sqrt(1.-eta*eta*(1.-l.y*l.y));
    let r = (eta/q)*l.xz;
    let bend = 1.-eta*l.y/q;
    let stream = p.xz+h*r-vec2f(-.039,.156)*t;
    var slope = vec2f(0.);
    var offset = vec2f(0.);
    var compression = 0.;
    var variance = 0.;
    var stretch = 0.;
    // Isotropic per-axis slope variance of the shorter waves. Initially
    // sum(.042² exp(-.258 i))/4, with i = 0..8. The two factors of 1/2
    // come from the cosine and from the unknown transverse orientation.
    var tail = .00174907476;
    for (var i=0u; i<9u; i++) {
        let m = rf_mode(i,pixel);
        if m.a==0. {break;}
        tail = max(0.,tail-.25*m.full*m.full);
        let axis = m.d+r*dot(m.d,r);
        let md = bend*axis;
        let hk = h*m.k;
        let xi = hk*m.a*dot(m.d,md);

        // Project an angular disk of radius .00465 rad through flat Snell.
        // The shorter waves add angular blur before their phases resolve.
        let along = dot(axis,l.xz);
        let disk = .002325*eta/q;
        let blur = disk*disk*max(0.,dot(axis,axis)-along*along)+tail*dot(md,md);
        // A sinusoidal ray displacement has first harmonic 2 J1(xi).
        // Match xi - xi³/8 near zero and roll off above the first fold.
        let x2 = xi*xi;
        let response = exp(-.5*hk*hk*blur)/(1.+x2*(.125+.0625*x2));
        // Longer waves move the entry for the next, finer band. Each term
        // reads its own phase once, so no derivative stencil is needed.
        let phase = m.k*dot(stream-offset,m.d)-m.omega*t+f32(i)*1.76;
        let span = pixel*m.k*sqrt(1.+stretch);
        let weight = xi*response*(1.-smoothstep(.87,2.74,span));
        compression += weight*sin(phase);
        variance += .5*weight*weight;
        let a = m.a*response;
        let tilt = a*cos(phase);
        slope += tilt*m.d;
        offset += h*tilt*md;
        stretch += .5*hk*hk*a*a*dot(md,md);
    }

    // Under uniform independent phases, shifting each by earlier phases
    // preserves its distribution. E[(1+z/3)³] = 1 + Var(z)/3. The variance
    // cap and Cauchy give |z| <= sqrt(18*.32) = 2.4 even at a fold.
    let scale = inverseSqrt(.95*.95+variance/.32);
    let crest = 1.+compression*scale/3.;
    let gain = .05+.95*crest*crest*crest/(1.+variance*scale*scale/3.);
    let normal = normalize(vec3f(-slope.x,1.,-slope.y));
    let light = -refract(-l,normal,eta);
    let path = h/light.y;
    return RippleFocus(light,p+path*light,path,gain);
}
