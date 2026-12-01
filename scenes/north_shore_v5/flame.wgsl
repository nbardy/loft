// RGB samples of Planck spectral radiance at 610, 550 and 460 nm, relative to the red
// radiance at 1900 K. The soot emissivity and extinction are integrated along the ray.
fn blackbody(k:f32)->vec3f {
    let lambda=vec3f(610,550,460);let inv=1.438777e7/(lambda*k);
    return vec3f(1.,1.679,4.10)*(exp(1.438777e7/(610.*1900.))-1.)/(exp(inv)-1.);
}
fn hearth()->vec3f {return vec3f(SHRINE.x-.032,shrine_floor()+.681,SHRINE.z+.062);}
fn firelight()->vec3f {return hearth()+vec3f(-.005,.098,0);}
fn sphere_segment(o:vec3f,d:vec3f,center:vec3f,r:f32,limit:f32)->vec2f {
    let oc=center-o;let a=dot(oc,d);let off=oc-a*d;let h=sqrt(max(0.,r*r-dot(off,off)));
    return vec2f(max(0.,a-h),min(limit,a+h));
}
fn flame_volume(o:vec3f,d:vec3f,limit:f32,xi:f32)->vec4f {
    let base=hearth();let time=frame.eye.w;
    let seg=sphere_segment(o,d,base+.116*UP,.162,limit);
    var tr=1.;var L=vec3f(0);
    if seg.y>seg.x {
        let dt=(seg.y-seg.x)/24.;
        for(var i=0u;i<24u;i++){
            let p=o-base+d*(seg.x+(f32(i)+xi)*dt);
            let z=p.y/.244;if z<0. || z>=1. {continue;}
            let drift=vec2f(.041*z*z-.024*sin(7.*z+time*3.)*z,.014*sin(8.*z-time*4.)*z);
            let q=(p.xz-drift)*vec2f(1.,1.08);
            let radius=(.018+.053*sin(PI*pow(z,.71)))*(1.-.91*z);
            let rho=length(q)/radius;
            let side=clamp(q.x/max(.001,radius),-1.,1.);
            let mantle=(.77+.23*side)*exp(-22.*pow(rho-.70,2.))*(1.-smoothstep(.69,1.,z));
            let core=exp(-2.9*rho*rho)*smoothstep(.11,.42,z)*(1.-smoothstep(.54,.98,z));
            // A cooler, fuel-rich centre and an asymmetric second tongue remain visible through the mantle.
            let tongue=exp(-dot(q-vec2f(-.024*z,0),q-vec2f(-.024*z,0))/.000079)
                *smoothstep(.40,.64,z)*(1.-smoothstep(.69,.94,z));
            let density=(.69*mantle+.35*core+.31*tongue)*smoothstep(0.,.10,z);
            let hot=exp(-5.6*dot(q-vec2f(.008*z,0),q-vec2f(.008*z,0))/(radius*radius))
                *smoothstep(.05,.25,z)*(1.-smoothstep(.48,.92,z));
            let kelvin=1510.+505.*mantle+185.*core+610.*hot-180.*tongue+61.*sin(18.*z-5.*time);
            let absorb=1.-exp(-density*20.*dt);
            L+=tr*absorb*blackbody(kelvin)*(6.9+4.2*core);tr*=1.-absorb;
        }
    }
    let lamp=firelight();let mist=sphere_segment(o,d,lamp,.46,limit);
    if mist.y>mist.x {
        let start=o+d*mist.x;let delta=lamp-start;let axis=dot(d,delta);
        let perp=length(delta-axis*d);let draw={{ANGLE}}(axis,max(.032,perp),mist.y-mist.x,xi);
        let r=distance(start+d*draw.x,lamp);let density=.043*(1.-smoothstep(.12,.46,r));
        L+=vec3f(.22,.084,.017)*density/(12.56637*max(.0025,r*r)*draw.y);
    }
    return vec4f(L,tr);
}
