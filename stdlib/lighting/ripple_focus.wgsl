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

fn rf_mode(i: u32, pixel: f32, curved:bool) -> rf_Mode {
    // Alternate the wave fronts as well as their wavelengths.
    let az=array<f32,9>(.194,2.417,4.623,3.688,1.013,5.861,2.863,.421,4.383);
    let wave=array<f32,9>(13.,24.,39.,57.,78.,104.,136.,180.,238.);
    let power=array<f32,9>(.028,.025,.025,.024,.023,.022,.022,.020,.019);
    let phase=select(6.28318530718*rf_random(i+912u),az[i],curved);
    let d = vec2f(cos(phase),sin(phase));
    let k = select(13.*pow(1.594,f32(i)),wave[i],curved);
    let omega = sqrt(9.81*k+.000074*k*k*k);
    let damp = 1.-smoothstep(1.27,3.86,pixel*k);
    let amplitude = select(.042*exp(-.129*f32(i)),power[i],curved);
    return rf_Mode(d,k,omega,damp*amplitude,amplitude);
}

// A slowly curved wavefront over a shear current. The Jacobian carries
// the local wave covector into world space. The nominal frequencies still
// govern dispersion. At most .196 + .136 + .092 < 1 in operator norm,
// so this coordinate map cannot reverse a patch of the surface.
struct rf_Current { p:vec2f, jacobian:mat2x2f }
fn rf_current(xz:vec2f,t:f32,curved:bool)->rf_Current {
    var p=xz-vec2f(-.039,.156)*t;
    var jacobian=mat2x2f(1.,0.,0.,1.);
    if curved {
        let u=vec2f(.8,.6);
        let v=vec2f(-.6,.8);
        let a=3.57*dot(p,u)+.32*t+2.03;
        let b=8.36*dot(p,v)-.64*t;
        let c=12.41*dot(p,vec2f(.96,-.28))+.86*t;
        p+=.0548*sin(a)*v+.0162*sin(b)*u+vec2f(0.,.0074*sin(c));
        jacobian+=mat2x2f(.195636*cos(a)*u.x*v+.135432*cos(b)*v.x*u,
                         .195636*cos(a)*u.y*v+.135432*cos(b)*v.y*u);
        jacobian+=mat2x2f(vec2f(0.,.091834*.96*cos(c)),vec2f(0.,-.091834*.28*cos(c)));
    }
    return rf_Current(p,jacobian);
}
// Returns (height, dh/dx, dh/dz). Preserve the original summation order.
fn ripple_surface(xz: vec2f, pixel: f32, t: f32, curved:bool) -> vec3f {
    var value = vec3f(0.);
    let flow = rf_current(xz,t,curved);
    for (var i=0u; i<9u; i++) {
        let m = rf_mode(i,pixel,curved);
        let h = m.k*dot(flow.p,m.d)-m.omega*t+f32(i)*1.76;
        value += m.a*vec3f(sin(h)/m.k,(m.d*flow.jacobian)*cos(h));
    }
    return value;
}

// The columns of footprint are the displacement (metres in XZ) of
// neighbouring pixel centres at the water surface. Only their projection
// on the wave covector matters. A long footprint parallel to a crest
// should leave its crosswise slope intact.
fn ripple_footprint(xz:vec2f,footprint:mat2x2f,t:f32)->vec3f {
    let flow=rf_current(xz,t,true);
    var sum=vec3f(0.);
    for(var i=0u;i<9u;i++){
        let m=rf_mode(i,0.,true);
        let k=m.d*flow.jacobian;
        let span=m.k*length(k*footprint);
        let amplitude=m.full*(1.-smoothstep(1.27,3.86,span));
        let h=m.k*dot(flow.p,m.d)-m.omega*t+f32(i)*1.76;
        sum+=amplitude*vec3f(sin(h)/m.k,k*cos(h));
    }
    return sum;
}

// The origin is relative to the mean plane and d points towards it.
// The footprint is per metre of range. The curved spectrum sums to
// Σ amplitude/k = 5.11671 mm. Outside that slab the sign is known.
// At grazing angles several crests can cut the same ray. Search from
// the eye, then bracket the first sign change resolved at 7 mm spacing.
fn ripple_crossing(e:vec3f,d:vec3f,footprint:mat2x2f,time:f32,waves:f32)->f32 {
    let flat=-e.y/d.y;
    if waves==0. {return flat;}
    let span=.00512*waves/abs(d.y);
    var lo=max(0.,flat-span);
    var hi=flat+span;
    let face=select(1.,-1.,d.y>0.);
    if abs(d.y)>.217 {
        var t=flat;
        for(var i=0u;i<4u;i++) {
            let p=e+d*t;
            let w=waves*ripple_footprint(p.xz,footprint*t,time);
            let error=face*(p.y-w.x);
            if abs(error)<.0000006 {return t;}
            if error>0. {lo=t;} else {hi=t;}
            let derivative=max(.054,-face*(d.y-dot(d.xz,w.yz)));
            let candidate=t+error/derivative;
            t=select(.5*(lo+hi),candidate,candidate>lo && candidate<hi);
        }
        return t;
    }
    let n=u32(ceil((hi-lo)/.007));
    let step_m=(hi-lo)/f32(max(1u,n));
    let end=hi;
    let a=e+d*lo;
    var previous=face*(a.y-waves*ripple_footprint(a.xz,footprint*lo,time).x);
    var older=previous;
    for(var i=1u;i<=n;i++){
        let t=end-step_m*f32(n-i);
        let q=e+d*t;
        let h=waves*ripple_footprint(q.xz,footprint*t,time).x;
        let gap=face*(q.y-h);
        if gap<=0. {hi=t;break;}
        if older>previous && gap>=previous {
            // Both ends of a step can be in air even though a crest
            // cuts through it. Look on both sides of the local minimum.
            // The samples include the changing pixel filter, whose
            // derivative is absent from the fixed-footprint slope.
            var x=lo;
            var y=previous;
            var width=step_m;
            var left=older;
            var right=gap;
            let lower=lo-step_m;
            for(var j=0u;j<3u;j++){
                let u=clamp(.5*(left-right)/max(.000000001,left+right-2.*y),-.75,.75);
                x=clamp(x+u*width,lower,t);
                let p=e+d*x;
                y=face*(p.y-waves*ripple_footprint(p.xz,footprint*x,time).x);
                if y<=0. || y>.00018 {break;}
                width*=.375;
                let b=e+d*(x-width);
                let c=e+d*(x+width);
                left=face*(b.y-waves*ripple_footprint(b.xz,footprint*(x-width),time).x);
                right=face*(c.y-waves*ripple_footprint(c.xz,footprint*(x+width),time).x);
            }
            if y<=0. {lo=lower;hi=x;break;}
        }
        older=previous;
        previous=gap;
        lo=t;
    }
    for(var i=0u;i<13u;i++){
        let t=.5*(lo+hi);
        let q=e+d*t;
        let h=waves*ripple_footprint(q.xz,footprint*t,time).x;
        if face*(q.y-h)>0. {lo=t;} else {hi=t;}
    }
    return .5*(lo+hi);
}

fn dielectric_fresnel(cosine:f32,eta:f32)->f32 {
    let c=saturate(cosine);
    let square=1.-eta*eta*(1.-c*c);
    if square<=0. {return 1.;}
    let t=sqrt(square);
    let s=(eta*c-t)/(eta*c+t);
    let p=(c-eta*t)/(c+eta*t);
    return .5*(s*s+p*p);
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
    let flow = rf_current(p.xz+h*r,t,true);
    var slope = vec2f(0.);
    var offset = vec2f(0.);
    var compression = 0.;
    var variance = 0.;
    var stretch = 0.;
    // Isotropic per-axis slope variance of the shorter waves. Initially
    // sum(power[i]²)/4, with i = 0..8. The two factors of 1/2
    // come from the cosine and from the unknown transverse orientation.
    var tail = .001217;
    for (var i=0u; i<9u; i++) {
        let m = rf_mode(i,pixel,true);
        if m.a==0. {break;}
        tail = max(0.,tail-.25*m.full*m.full);
        let direction = m.d*flow.jacobian;
        let axis = direction+r*dot(direction,r);
        let md = bend*axis;
        let hk = h*m.k;
        let xi = hk*m.a*dot(direction,md);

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
        let phase = m.k*(dot(flow.p,m.d)-dot(offset,direction))-m.omega*t+f32(i)*1.76;
        let span = pixel*m.k*sqrt(dot(direction,direction)*(1.+stretch));
        let weight = xi*response*(1.-smoothstep(.87,2.74,span));
        compression += weight*sin(phase);
        variance += .5*weight*weight;
        let a = m.a*response;
        let tilt = a*cos(phase);
        slope += tilt*direction;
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
