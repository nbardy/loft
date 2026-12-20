struct Camera { aim:vec3f,right:vec3f,up:vec3f,back:vec3f,h:f32 }
fn camera()->Camera {
    let a=arc_settings();
    var c=lens_settings();
    var offset=stop_settings().xy;
    let mode=stage_settings().x;
    if mode>1.5 && mode<=2.5 {
        // Follow the exposed arc. Leave room for the delayed upper valve,
        // then lift the eye to see over the near bank during the bite.
        let t=event_time();
        let turn=smoothstep(4.2,7.35,t);
        let upstroke=smoothstep(.8,3.25,t);
        let sink=smoothstep(6.,8.1,t)-smoothstep(9.2,12.4,t);
        c=vec4f(-.21+.4*turn,-.019-.04*upstroke+.34*turn,53.+9.*upstroke-20.*sink,0.);
        offset=vec2f(-.08-.43*turn,-.095+.16*upstroke-.21*sink);
    }
    if mode>3.5 {
        let t=event_time();
        let top=smoothstep(.63,3.43,t);
        let dip=smoothstep(4.49,7.69,t);
        let settle=smoothstep(8.,12.55,t);
        c=vec4f(-.19+.43*dip,-.028-.038*top+.267*dip+.114*settle,55.+13.*top-16.*dip-10.*settle,0.);
        offset=vec2f(-.08-.322*dip-.057*settle,-.086+.184*top-.208*dip-.287*settle);
    }
    let head=burrow_frame(a.x);
    let right=vec3f(cos(c.x),0,-sin(c.x));
    let back=vec3f(sin(c.x)*cos(c.y),sin(c.y),cos(c.x)*cos(c.y));
    let up=cross(back,right);
    let tracked=mix(vec3f(6,18,6),head.p+head.axis*4.,min(c.w,1.));
    let aim=mix(tracked,vec3f(-31.5,2.,1.1),max(0.,c.w-1.))+c.z*(offset.x*right+offset.y*up);
    return Camera(aim,right,up,back,c.z);
}
fn project(p:vec3f)->vec4f {
    let c=camera();
    let d=p-c.aim;
    let z=c.h*1.95-dot(c.back,d);
    let xy=3.9*vec2f(dot(d,c.right)*f32(frame.size.y)/f32(frame.size.x),dot(d,c.up));
    return vec4f(xy,(z-.25)*1.0004,z);
}
fn key()->vec3f {
    let st=stop_settings();
    return vec3f(cos(st.z)*cos(st.w),sin(st.w),-sin(st.z)*cos(st.w));
}
fn key_clip(p:vec3f)->vec4f {
    let l=key();
    let x=normalize(cross(vec3f(0,1,0),l));
    let d=p-vec3f(6,16,6);
    return vec4f(dot(d,x)/48.,dot(d,cross(l,x))/48.,.5-dot(d,l)/180.,1);
}
