// All five lenses observe the same orbital frame. +Z is forward, +Y away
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
    // Broad arc. Foreground parallax carries the nacelle past the neck.
    let a=clamp((t-3.0)/3.0,0.,1.);
    var yaw=.64+1.369*a+.072*sin(3.141593*a);
    var elevation=.445+.091*sin(3.141593*a)-.207*a;
    var height=3.06-.32*smoothstep(-.6,6.4,t);
    var range=7.87-.61*a;
    var aimPoint=vec3f(.069,.033,.066+.169*a);
    var roll=-.065+.18*a;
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
    if t>=6. {
        // Track inward as the iris opens. Pull back to leave room for the tips.
        let u=clamp((t-6.)/4.625,0.,1.);
        yaw=-1.635-.694*u;
        elevation=.05+.217*u;
        height=1.36-.28*sin(3.141593*u)+.99*smoothstep(8.26,10.62,t);
        range=6.1;
        aimPoint=vec3f(-.011,-.017,-1.715-.713*u*u*u);
        roll=-.163+.238*u;
    }
    if t>=10.625 {
        // The camera stops chasing at the jump. All downstream effects
        // project the same world-space point, including the vacated wake.
        let u=smoothstep(10.,13.42,t);
        let k=max(0.,t-13.);
        let kick=exp(-5.92*k)*smoothstep(12.987,13.046,t);
        yaw=-2.014-.231*u-.595*smoothstep(12.49,13.95,t)+.052*smoothstep(13.,17.8,t)+.013*kick*sin(51.*k);
        elevation=.27-.138*u+.009*kick*sin(43.*k);
        height=3.365+.938*u+.42*kick;
        range=7.65+.44*u;
        aimPoint=vec3f(-.165,.062,-1.66+1.54*smoothstep(12.67,13.76,t));
        roll=.129-.265*u+.027*kick*cos(58.*k);
    }
    let back=vec3f(sin(yaw)*cos(elevation),sin(elevation),cos(yaw)*cos(elevation));
    cam.eye=aimPoint+range*back;
    cam.front=-back;
    cam.side=vec3f(cos(yaw),0,-sin(yaw));
    cam.up=cross(back,cam.side);
    cam.tangent=height/range;
    cam.roll=roll;
}
