// All four lenses observe the same orbital frame. +Z is forward, +Y away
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
    // Match the high and low tracking marks in orbitCamera.
    let uBank=(t-5.29)/.58;
    let bank=.32*uBank+.68*smoothstep(0.,1.,uBank);
    var yaw=-2.063+.273*bank;
    var elevation=.596+.028*bank;
    var height=2.66+.07*bank+.244*sq(min(0.,uBank));
    var range=9.1;
    var aimPoint=vec3f(0.,-.04,-.14);
    var roll=.075+.313*bank;
    if t<3.0 {
        let q=t/3.0;
        yaw=3.14159265; elevation=0.; range=1.;
        aimPoint=vec3f(0.,0.,-1.19); roll=-.17+.32*q;
        height=1.19+.52*q;
    }
    if t>=3. && t<104./24. {
        let u=(t-3.)*.75;
        yaw=-.19-.76*u; elevation=.82-.36*u;
        aimPoint=vec3f(-.05*u,.446-.086*u,1.925-.415*u); roll=-.085+.135*u;
        range=3.35+.95*u; height=.62+.61*u;
    }
    // Same integrated speed ramps as orbitCamera. Both poses keep
    // moving throughout the pull-back, with a single direction of yaw.
    let q=clamp((t-8.8)/3.6,0.,1.);
    let pull=q*q*(3.-2.*q);
    if t>=6. {
        let closeTime=min(t,8.8)+.45*(1.-sq(sq(sq(1.-q))));
        let u=(closeTime-6.)/4.625;
        yaw=-1.635-.694*u;
        elevation=.05+.217*u;
        height=1.36-.28*sin(3.141593*u)+.99*smoothstep(8.26,10.62,closeTime);
        range=6.1;
        aimPoint=vec3f(-.011,-.017,-1.715-.713*u*u*u);
        roll=-.163+.238*u;
    }
    if t>8.8 {
        let chase=max(t,12.4)-.45*(1.-sq(sq(sq(q))));
        let u=smoothstep(10.,13.42,chase);
        let k=max(0.,t-13.);
        let kick=exp(-5.92*k)*smoothstep(12.987,13.046,t);
        yaw=mix(yaw,-2.014-.231*u-.595*smoothstep(12.49,13.95,t)+.052*smoothstep(13.,17.8,t)+.013*kick*sin(51.*k),pull);
        elevation=mix(elevation,.27-.138*u+.009*kick*sin(43.*k),pull);
        height=mix(height,3.365+.938*u+.42*kick,pull);
        range=mix(range,7.65+.44*u,pull);
        aimPoint=mix(aimPoint,vec3f(-.165,.062,-1.66+1.54*smoothstep(12.67,13.76,t)),pull);
        roll=mix(roll,.129-.265*u+.027*kick*cos(58.*k),pull);
    }
    let back=vec3f(sin(yaw)*cos(elevation),sin(elevation),cos(yaw)*cos(elevation));
    cam.eye=aimPoint+range*back;
    cam.front=-back;
    cam.side=vec3f(cos(yaw),0,-sin(yaw));
    cam.up=cross(back,cam.side);
    cam.tangent=height/range;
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
    return sum*(.47+.47*smoothstep(5.29,5.87,t));
}
