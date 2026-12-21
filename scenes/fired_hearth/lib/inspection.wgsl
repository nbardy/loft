// Match VolField mode numbers. All probes are world-space metres.
// Compare the unwarped dressed field with the loaded pose at the same hit.
fn inspectionColor(p:vec3f,n:vec3f,l:vec3f,ao:f32,visibility:f32,pitch:f32)->vec3f{
    let mode=inspectMode();
    let light=.34+.66*saturate(dot(l,n))*visibility;
    if mode==1 {
        let bounce=vec3f(.063,.075,.108)*(.5+.5*n.y);
        return (vec3f(.86,.79,.7)*light+bounce)*(.12+.88*ao);
    }
    let slate=vec3f(.19,.23,.3);
    let hot=vec3f(1.2,.39,.046);
    let cold=vec3f(.028,.54,.82);
    if mode==6 {
        let delta=restField(p).x-dist(p);
        return mix(slate,select(cold,hot,delta>0.),saturate(abs(delta)/.032))*light;
    }
    // Central derivatives of unit normals give the shape operator even
    // where a deformation changed the magnitude of the field gradient.
    let u=normalize(cross(n,select(vec3f(0,1,0),vec3f(1,0,0),abs(n.y)>.93)));
    let v=cross(n,u);
    let h=max(.0025,pitch);
    let du=(normalAt(p+h*u)-normalAt(p-h*u))/(2.*h);
    let dv=(normalAt(p+h*v)-normalAt(p-h*v))/(2.*h);
    let a=dot(du,u);
    let b=.5*(dot(du,v)+dot(dv,u));
    let c=dot(dv,v);
    if mode==4 {
        let angle=.5*atan2(2.*b,a-c+1.e-7);
        let axis=u*cos(angle)+v*sin(angle);
        return mix(slate,axis*axis,smoothstep(0.,12.,length(vec2f(a-c,2.*b))))*light;
    }
    let mean=.5*(a+c);
    return mix(slate,select(cold,hot,mean>0.),abs(mean)/(abs(mean)+14.))*light;
}
