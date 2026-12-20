// Compress and advect the side jets in hull coordinates. Use the same camera
// ray as the planet so the two tracks maintain registration in a bank.
fn plumeOriginal(ray: vec3f,x: f32) -> vec3f {
    let delta = vec2f(x,-.033)-eye.xy;
    let z = dot(delta,ray.xy)/max(.0001,dot(ray.xy,ray.xy));
    let d = -.445-eye.z-ray.z*z;
    if(d<0. || z<0.) { return vec3f(0.); }
    let radial = delta-ray.xy*z;
    let radius = .054+.039*d;
    if(dot(radial,radial)>radius*radius*16.) { return vec3f(0.); }
    let cell = cos(29.*log(1.+d)-.7*instant)*exp(-.91*d);
    let flow = lsNoise(vec3f(radial*24.,7.*(d-1.25*instant)+x));
    let spread = radius*(.91+.11*cell+.34*(flow-.5));
    let r2 = dot(radial,radial)/(spread*spread);
    let core = exp(-3.*r2)*(1.-.65*cell)*(.47+flow);
    let flame = exp(-.84*r2)*(.1+.37*flow);
    return exp(-1.47*d)*(vec3f(1.84,.87,.38)*core+vec3f(.95,.26,.041)*flame);
}

// The matching fix for the side jets. Gas leaves the emitter at 1.25 hull
// per second, so s = d - 1.25 t labels it. The film's single octave becomes
// three, each on its own offset lattice with lacunarity 2.03, and all scaled
// by the local radius, so eddies grow downstream instead of repeating at one
// size. A slow burst field alternates calm and ragged stretches, a meander
// grows with distance, and shock cells stay by the emitter.
fn plumeScaled(ray: vec3f,x: f32) -> vec3f {
    let delta = vec2f(x,-.033)-eye.xy;
    let z = dot(delta,ray.xy)/max(.0001,dot(ray.xy,ray.xy));
    let d = -.445-eye.z-ray.z*z;
    if(d<0. || z<0.) { return vec3f(0.); }
    let radius = .054+.039*d;
    let grow = smoothstep(0.,1.4,d);
    let s = d-1.25*instant;
    let sway = .3*radius*grow*vec2f(2.*lsNoise(vec3f(.9*s,x,5.))-1.,1.2*lsNoise(vec3f(.9*s,x,11.))-.6);
    let radial = delta-ray.xy*z-sway;
    if(dot(radial,radial)>radius*radius*16.) { return vec3f(0.); }
    let g = .054/radius;
    var sum = 0.;
    var norm = 0.;
    var amp = 1.;
    var f = 1.;
    for(var i=0; i<3; i++){
        let o = f32(i);
        sum += amp*(lsNoise(vec3f(radial*(24.*f*g)+vec2f(3.1*o,1.7*o),7.*f*g*s+x+4.3*o))-.5);
        norm += amp*amp;
        amp *= .55;
        f *= 2.03;
    }
    let burst = smoothstep(.25,.75,lsNoise(vec3f(x,7.,.8*s)));
    let flow = .5+(.75+.5*burst)*sum/sqrt(norm);
    let cell = cos(29.*log(1.+d)-.7*instant)*exp(-2.2*d);
    let spread = radius*(.91+.11*cell+.34*(flow-.5));
    let r2 = dot(radial,radial)/(spread*spread);
    let core = exp(-3.*r2)*(1.-.65*cell)*(.47+flow);
    let flame = exp(-.84*r2)*(.1+.37*flow);
    let ember = mix(vec3f(1.84,.87,.38),vec3f(1.6,.6,.2),.4*grow);
    return exp(-1.47*d)*(ember*core+vec3f(.95,.26,.041)*flame);
}

fn plumeNone(ray: vec3f,x: f32) -> vec3f {
    return vec3f(0.);
}

{{PLUME_CHOICE}}
