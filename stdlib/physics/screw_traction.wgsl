// Contact of an axially translating, rotating ribbed shaft with a granular
// sleeve. SI throughout. For a height field h(s,a), the obstacle velocity
// along its outer normal is -(v*h_s + omega*h_a)/sqrt(1+|grad h|^2).
// Integrate the Gram matrix of the slopes over the actual flank area.
fn flank(ds:f32,da:f32,r:f32,nominal_radius:f32)->vec4f {
    let weight=r/(nominal_radius*sqrt(1.+ds*ds+da*da/(r*r)));
    return vec4f(weight*vec3f(ds*ds,ds*da,da*da),weight);
}

struct FrictionDrive {
    lead:f32,        // signed effective metres per radian
    drag:f32,        // axial resistance per unit slip, N s/m
    loss:f32,        // N m s per radian of residual churning
    bearing:f32,     // friction torque per newton, m
    seal:f32,        // moving torque at zero thrust, N m
}
// resistance is in Pa/(m/s). leak is the fraction of transverse
// resistance that survives the escape of grains around interrupted ribs.
fn couple(slopes:vec4f,lead_m:f32,radius:f32,length_m:f32,resistance:f32,
          grip:f32,leak:f32,friction:f32,seal_nm:f32)->FrictionDrive {
    let pitch=lead_m/6.283185307;
    let advance=-slopes.y/max(1.e-8,slopes.x);
    // Warped notches can bias the least-squares slope away from the hand
    // of the whole thread. They do not create an extra start.
    let arm=clamp(advance,min(0.,pitch),max(0.,pitch));
    let residual=max(0.,slopes.z+arm*(2.*slopes.y+arm*slopes.x));
    let k=6.283185307*radius*length_m*resistance*saturate(grip);
    return FrictionDrive(arm,k*slopes.x,k*residual*saturate(leak),
                         radius*max(0.,friction),max(0.,seal_nm));
}

// The axial face resists with F0 + D*v². At equilibrium the flank
// supplies k*(lead*omega - v). Stay on the positive, cancellation-free
// root. A blocked or reversed auger can churn without advancing.
// Returns (signed rad/s, advance m/s, thrust N, torque magnitude N m).
fn balance(d: FrictionDrive,omega:f32,load:vec2f)->vec4f {
    let ideal=d.lead*omega;
    let excess=max(0.,d.drag*ideal-load.x);
    let speed=2.*excess/max(1.e-6,d.drag+sqrt(d.drag*d.drag+4.*load.y*excess));
    let reaction=d.drag*(ideal-speed);
    let torque=abs(reaction)*(abs(d.lead)+d.bearing)+d.loss*abs(omega)+d.seal;
    return vec4f(omega,speed,reaction,torque);
}

// Limit motor acceleration, then spend only power actually available.
// A sudden reduction in the speed ceiling is a dissipative brake.
// The implicit end-of-step inertia term bounds the change in kinetic
// energy from above, even when the initial angular speed is zero.
fn step(d:FrictionDrive,load:vec2f,command:f32,power_w:f32,inertia:f32,
        previous:f32,dt:f32)->vec4f {
    if power_w<=0. || command==0. || dt<=0. {return vec4f(0);}
    let s=sign(command);
    let before=max(0.,s*previous);
    var lo=0.;
    var hi=abs(command);
    var rpm=hi;
    var best=vec4f(0);
    for(var j=0u;j<14u;j++){
        let test=balance(d,s*rpm,load);
        let accelerating=inertia*max(0.,rpm-before)/dt;
        if rpm*(test.w+accelerating)<=power_w {
            best=test;
            lo=rpm;
            if j==0u {break;}
        }else{
            hi=rpm;
        }
        rpm=.5*(lo+hi);
    }
    return best;
}

// Equivalent fully engaged length of a circular arc of a sleeve.
// A dry or grazing crest cannot do axial work. A station halfway
// into a bank contributes half its width. A fully buried one pays once.
fn buried_arc(height_m:f32,radius_m:f32)->f32 {
    return acos(clamp(height_m/max(.0001,radius_m),-1.,1.))*.31830988618;
}
fn loaded(d:FrictionDrive,f:f32)->FrictionDrive {
    return FrictionDrive(d.lead,d.drag*f,d.loss*f,d.bearing,d.seal);
}
