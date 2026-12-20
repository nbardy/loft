// Along-track motion with constant projected acceleration, starting
// from rest on a moving support. Units are metres and seconds.
fn runoff_distance(age:f32,downslope:f32,tau:f32)->f32 {
    let x=max(0.,age)/tau;
    let height=select(x-1.+exp(-x),x*x*(.5-x*(1./6.-x/24.)),x<.01);
    return 9.81*downslope*tau*tau*height;
}

// Bilinear patch tangents du and dv express world metres per material
// metre. Solve for the closest downhill acceleration in this chart. A
// diagonal penalty keeps a nearly closed crease from amplifying motion.
fn sliding_gravity(du:vec3f,dv:vec3f,friction:f32)->vec2f {
    let aa=dot(du,du)+.024;
    let ab=dot(du,dv);
    let bb=dot(dv,dv)+.024;
    let normal=cross(du,dv);
    let sq=dot(normal,normal);
    if sq<1.e-10 {return vec2f(0);}
    let downward=-9.81*vec2f(du.y,dv.y);
    let driving=vec2f(bb*downward.x-ab*downward.y,aa*downward.y-ab*downward.x)/(aa*bb-ab*ab);
    let slope=length(normal.xz);
    let ratio=max(0.,1.-friction*abs(normal.y)/max(1.e-6,slope));
    return driving*ratio*min(1.,9.81/max(1.e-6,length(driving)));
}
// First pair is the new position. Second pair is the material speed.
fn slide_step(point:vec2f,speed:vec2f,accel:vec2f,tau:f32,dt:f32)->vec4f {
    let decay=1.-exp(-dt/tau);
    let length_s=tau*decay;
    return vec4f(point+length_s*speed+tau*(dt-length_s)*accel,speed+decay*(tau*accel-speed));
}
