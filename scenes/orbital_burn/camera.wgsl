// The continuous take follows one orbital frame. +Z is forward, +Y away
// from the planet. World orientation is the integral of orbital angular rate.
struct Lens {
    eye:vec3f, side:vec3f, up:vec3f, front:vec3f, tangent:f32, roll:f32,
    position:vec3f, azimuth:f32, altitude:f32, orbit:f32
}
var<private> cam:Lens;
var<private> options:vec4f;
fn sculpt()->vec3f {return vec3f(0);}
fn frameRig()->vec4f {return vec4f(0.,cam.azimuth,options.x,1.);}
fn lensSettings()->vec4f {return vec4f(options.y,cam.roll,options.z,cam.altitude);}
fn pixelAngle()->f32 {return cam.tangent/f32(frame.size.y);}
fn inertial(q:vec3f)->vec3f {return vec3f(q.x,rot(q.yz,cam.orbit));}
fn viewRay(uv:vec2f)->vec3f {
    let film=rot(uv,cam.roll);
    return normalize(cam.front+cam.tangent*(film.x*cam.side+film.y*cam.up));
}
fn project(q:vec3f)->vec2f {
    let d=q-cam.eye;
    let p=vec2f(dot(d,cam.side),dot(d,cam.up))/(cam.tangent*max(.001,dot(d,cam.front)));
    return rot(p,-cam.roll);
}
fn setup(t:f32) {
    burn.x=t;
    let launch=max(0.,t-12.96);
    let distanceZ=sq(launch)*(9.+52.*launch*launch*launch);
    cam.position=vec3f(0.,0.,distanceZ);
    cam.orbit=.089*min(t,13.)+.054*max(0.,t-13.);
    let sun=normalize(vec3f(-.73,rot(vec2f(.44,.567),-cam.orbit)));
    cam.azimuth=atan2(sun.x,sun.z);
    cam.altitude=asin(sun.y);
    // Match orbitCamera, including velocity at both ends of the
    // exponential departure. The lens is already tilted inside the lip.
    let advance=clamp(t-3.,0.,1.);
    let arc=clamp((t-6.)/4.4,0.,1.);
    let d6=.016*exp(4.38);
    var dolly=d6+(6.988-d6)*arc*arc*(3.-2.*arc)+4.4*2.19*d6*arc*sq(1.-arc);
    if t<6. {dolly=.016*exp(2.19*(t-4.));}
    if t<4. {dolly=-.062+.078*sq(advance)*(3.-2.*advance)+.03504*sq(advance)*(advance-1.);}
    let inside=min(t,3.)+advance*(1.-.5*advance);
    let arcAim=smoothstep(5.90,10.4,t);
    let coast=smoothstep(10.4,13.,t);
    let chase=smoothstep(10.,13.42,t);
    let k=max(0.,t-13.);
    let kick=exp(-5.92*k)*smoothstep(12.987,13.046,t);
    let yaw=-3.14159265+.72*smoothstep(2.04,7.22,t)+.443*smoothstep(5.68,11.12,t)+coast*(3.14159265-1.163-2.014-.231*chase)
        -.595*smoothstep(12.49,13.95,t)+.052*smoothstep(13.,17.8,t)+.013*kick*sin(51.*k);
    let elevation=mix(.18*smoothstep(2.62,6.84,t)+.416*smoothstep(5.65,10.4,t),.27-.138*chase,coast)+.009*kick*sin(43.*k);
    let roll=-.17+.32*inside/3.-.264*smoothstep(2.27,6.54,t)+.254*smoothstep(7.41,11.22,t)
        +coast*(.129-.265*chase-(.32*3.5/3.-.18))+.027*kick*cos(58.*k);
    let room=smoothstep(6.9,8.7,t)*(1.-smoothstep(9.12,11.28,t));
    let aimPoint=vec3f(-.165*coast,mix(-.04*arcAim,.062,coast)-.067*room,
        mix(-2.252+2.112*arcAim,-.76+.64*smoothstep(12.67,13.76,t),coast));
    let range=mix(dolly+2.112*arcAim,7.65+.44*chase,coast);
    let tangent=(1.+.143*room)*mix((1.30+.19*inside/3.)*exp(-1.6496*smoothstep(4.,10.4,t)),
        (3.365+.938*chase+.42*kick)/(7.65+.44*chase),coast);
    let back=vec3f(sin(yaw)*cos(elevation),sin(elevation),cos(yaw)*cos(elevation));
    cam.eye=aimPoint+range*back;
    cam.front=-back;
    cam.side=vec3f(cos(yaw),0,-sin(yaw));
    cam.up=cross(back,cam.side);
    cam.tangent=tangent;
    cam.roll=roll;
}

// The coasting jets share the tracking study's nozzle axes and falloff.
// Clip to the first hull surface before evaluating the luminous core.
fn orbitBypass(rd:vec3f,depth:f32,t:f32)->vec3f {
    var sum=vec3f(0.);
    let inv=1./max(.0001,dot(rd.xy,rd.xy));
    for(var i=0;i<2;i++) {
        let offset=vec2f(select(-1.214,1.214,i==1),-.033)-cam.eye.xy;
        let h=dot(offset,rd.xy)*inv;
        if h<0. || h>depth {continue;}
        let d=-.445-cam.eye.z-rd.z*h;
        if d<-.72 {continue;}
        let delta=rd.xy*h-offset;
        let rr=dot(delta,delta);
        if d<0. {
            sum+=vec3f(.017,.063,.26)*exp(-38.*d*d-12.34*rr);
        } else {
            let sigma=.068+.019*d+.012*cos(18.*log(1.+d));
            let k=rr/(sigma*sigma);
            let beam=exp(-.75*d)*(exp(-2.3*k)+.29*exp(-.41*k));
            sum+=vec3f(.35,.69,1.18)*beam+vec3f(.017,.063,.26)*exp(-.56*d-.079*k);
        }
    }
    let jet=smoothstep(8.2,9.55,t)*(1.-smoothstep(11.45,12.65,t));
    return sum*(.47+.2726*jet)*jet;
}
