// Tangent-plane Hessian at the ray hit. Normalize by the measured field
// slope because the smooth unions and warped shapes are not unit gradients.
fn inspectSurface(p:vec3f,n:vec3f,mode:i32)->vec3f {
    let level=dist(p);
    let light=.47+.53*saturate(dot(n,normalize(vec3f(-.42,.73,.64))));
    let grey=vec3f(.27,.31,.36);
    if mode==3 {
        let delta=assembly(p,false).x-level;
        let tint=select(vec3f(.02,.62,1.1),vec3f(1.5,.47,.04),delta>0.);
        return light*mix(grey,tint,1.-exp(-abs(delta)/.025));
    }
    let u=normalize(cross(n,select(vec3f(0,1,0),vec3f(1,0,0),abs(n.y)>.86)));
    let v=cross(n,u);
    let h=.008;
    let a=dist(p+h*u)+dist(p-h*u)-2.*level;
    let c=dist(p+h*v)+dist(p-h*v)-2.*level;
    if mode==1 {
        let slope=max(.01,(dist(p+.002*n)-dist(p-.002*n))/.004);
        let mean=(a+c)/(2.*h*h*slope);
        let tint=select(vec3f(.026,.37,1.1),vec3f(1.3,.43,.083),mean>0.);
        return light*mix(grey,tint,1.-exp(-.09*abs(mean)));
    }
    let e=h*.70710678*(u+v);
    let twiceB=2.*(dist(p+e)+dist(p-e)-2.*level)-a-c;
    let gap=length(vec2f(a-c,twiceB));
    if gap<1e-8 {return light*grey;}
    let angle=.5*atan2(twiceB,a-c);
    let d1=u*cos(angle)+v*sin(angle);
    return light*mix(grey,.04+1.3*d1*d1,smoothstep(.000025,.00024,gap));
}
