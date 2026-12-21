fn greaveBands(s:vec3f)->vec3f{
    let y=s.y;
    let low=abs(y+.21*s.z+.043*s.x-.156)-.012;
    let high=abs(y-.323-.29*s.z)-.014;
    let diagonal=abs(y-.262+.53*s.z-.19*s.x)-.015;
    return vec3f(low,high,diagonal);
}

fn wrappedGreave(s:vec3f,reach:f32)->vec2f{
    let y=s.y;
    let calf=smoothstep(.151,.37,y);
    let shin=vec2f(s.x,s.z+.016-.019*calf);
    let r=length(shin*vec2f(1.,.91));
    let shaft=r-.062-.025*calf-.007*exp(-pow(abs(y-.119)*31.,2.));
    let ankle=y+.31*s.z+.053*s.x;
    let vamp=instep(s)-.009;
    let archEdge=s.z-reach+2.85*s.x*s.x;
    let heelEdge=.056+.026*(1.-smoothstep(-.06,.067,s.z))-y;
    let cut=max(archEdge,heelEdge);
    var hide=blendD(shaft,vamp,.027);
    hide=drapeFold(hide,ankle-.159,.004,.014);
    hide=drapeFold(hide,ankle-.196-.14*s.x,.003,.013);
    let top=y-.392-.09*s.x+.005*sin(29.*s.z);
    var a=vec2f(max(hide,max(top,cut)),9);
    let trim=max(vamp-.004,max(abs(archEdge)-.005,heelEdge));
    a=pickNear(a,trim,9);
    // Straps tighten behind the ankle and cross on the outside of the calf.
    // The binding must terminate behind the toe opening, even on a short vamp.
    let straps=greaveBands(s);
    let low=straps.x;
    let high=straps.y;
    let diagonal=straps.z;
    let band=min(low,min(high,diagonal));
    a=pickNear(a,max(hide-.007,max(band,cut+.008)),9);
    a=pickNear(a,max(hide-.009,max(abs(band)-.0015,cut+.008)),9);
    a=pickNear(a,max(shaft-.009,abs(top)-.024),1);
    a=pickNear(a,max(shaft-.013,abs(top+.017)-.009),9);
    let tongue=max(shaft-.004,max(.166-y+.09*s.x,max(y-.363,.013-s.z)));
    a=pickNear(a,tongue,9);
    let buckle=vec3f(shaft-.009,min(low+.013,high+.014),s.z-.009);
    let frame=slab(buckle,vec3f(.005,.019,.022),.003);
    let hole=slab(buckle,vec3f(.012,.014,.017),.002);
    a=pickNear(a,max(max(frame,-hole),-s.x),8);
    return a;
}
