fn torso(p:vec3f)->vec2f {
    let q=vec3f(abs(p.x),p.yz);
    var d=egg(p-vec3f(0,1.66,0),vec3f(.388,.373,.232));
    d=fuse(d,egg(p-vec3f(0,1.35,0),vec3f(.265,.38,.188)),.11);
    d=fuse(d,egg(q-vec3f(.164,1.733,.166),vec3f(.194,.113,.115)),.054);
    d=fuse(d,egg(q-vec3f(.366,1.769,0),vec3f(.141,.15,.143)),.097);
    d=fuse(d,egg(p-vec3f(0,1.925,0),vec3f(.19,.23,.159)),.09);
    d=fuse(d,limb(q,vec3f(.155,1.12,0),vec3f(.216,.598,.048),.179,.096),.098);
    d=fuse(d,limb(q,vec3f(.216,.59,.036),vec3f(.253,.153,-.014),.099,.067),.07);
    d=fuse(d,egg(q-vec3f(.237,.417,-.032),vec3f(.108,.174,.117)),.064);
    d=fuse(d,egg(q-vec3f(.255,.091,.067),vec3f(.134,.092,.179)),.06);
    for(var i=0;i<4;i++){
        let x=f32(i)-1.5;
        d=fuse(d,egg(q-vec3f(.255+.073*x,.055,.19-.019*x*x),vec3f(.045,.062,.084)),.013);
    }
    var a=vec2f(max(d,.001-p.y),0.);
    let fold=drapery();
    let radius=length(p.xz*vec2f(.74,1.));
    let waist=p.y-1.151-.36*q.x;
    let belt=radius-.248-.013*cos(63.*waist);
    a=join(a,max(abs(waist)-.069,belt)-.008,select(2.,3.,abs(waist)>.054));

    // The front fabric gathers below the clasp. Nested arcs flatten into
    // longitudinal pleats as the pull from the two upper corners weakens.
    let t=saturate((1.17-p.y)/.79);
    let w=.122+.058*t;
    let x=p.x-.027*t*sin(5.*t);
    let u=clamp(x/w,-1.,1.);
    let arc=p.y-.086*u*u;
    let ridge=cos(10.4*u+.68*sin(5.*t))+.3*sin(16.*u-3.*t);
    let relief=mix(.31*cos(58.*arc),.43*ridge,smoothstep(.06,.56,t));
    let z=.261-.078*t+.051*sin(3.14*t)+fold.x*relief-.035*u*u;
    let edge=min(w-abs(x),p.y-.354-.105*abs(u)-.024*sin(6.*u+.41));
    let apron=max(max(-edge,p.y-1.179-.27*q.x),.53*abs(p.z-z)-.008)-.005;
    a=join(a,apron,select(2.,3.,edge<.013));
    return join(a,egg(p-vec3f(0,1.172,.273),vec3f(.081,.08,.032)),3.);
}
fn king(p:vec3f,detail:bool)->vec2f {
    let bound=max(abs(p.y-1.25)-1.31,length(p.xz)-1.57);
    if bound>.12 {return vec2f(bound,0);}
    var a=torso(p);
    let h=p-vec3f(0,2.265,.064);
    if p.y>1.8 {
        let face=lion(h,detail);
        a=join(a,face.x,face.y);
        a=join(a,band(h+vec3f(0,.074,.344),.323,.037,.014),3.);
    }
    let fold=drapery();
    let cape=gathered_train(p,1.865,.146,vec2f(.298,.645),fold.y*1.24,.083,fold.x*1.21,fold.z);
    a=join(a,cape.x,cape.y);
    // Sweep the pinned shawl over the right deltoid and back into the cape.
    let u=saturate((p.x+.274)/.664);
    let sag=.112*sin(3.14159*u);
    let y=p.y-1.756-.119*u+sag;
    let span=.042+.071*u;
    let z=.266+.044*sin(3.14*u)-.162*u*u*u+.014*cos(79.*y);
    let shawl=max(max(-.28-p.x,p.x-.396),max(abs(y)-span,.64*abs(p.z-z)-.016))-.008;
    a=join(a,shawl,select(2.,3.,y<.013-span));
    a=join(a,fluted_lock(p,vec3f(.38,1.864,.164),vec3f(.469,1.933,.059),
        vec3f(.445,1.91,-.151),vec3f(.321,1.744,-.204),.101,.079,vec3f(0,1,0)),2.);
    a=join(a,length(p-vec3f(-.274,1.757,.245))-.061,3.);
    a=join(a,limb(p,vec3f(-.36,1.757,0),vec3f(-.462,1.376,.055),.118,.08),0.);
    a=join(a,limb(p,vec3f(-.462,1.376,.055),vec3f(-.551,1.461,.365),.091,.068),0.);
    a=join(a,limb(p,vec3f(.369,1.766,0),vec3f(.434,1.376,.02),.121,.076),0.);
    a=join(a,limb(p,vec3f(.434,1.376,.02),vec3f(.405,1.018,.231),.094,.07),0.);
    let staff=p-vec3f(-.551,0,.365);
    a=join(a,max(length(staff.xz)-.024,abs(p.y-1.035)-1.03),3.);
    a=join(a,egg(staff-vec3f(0,2.083,0),vec3f(.066,.113,.066)),3.);
    a=join(a,egg(staff-vec3f(0,1.463,.01),vec3f(.064,.082,.062)),1.);
    let blade=p-vec3f(.405,1.018,.231);
    let t=clamp(-blade.y,0.,.921);
    a=join(a,length((blade-vec3f(-.63*t-.38*t*t,-t,.52*t))*vec3f(1,1,1.6))-(.059-.049*t*t),5.);
    return join(a,length(blade)-.095,3.);
}
