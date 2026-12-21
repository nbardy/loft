// Distance and finish ID travel together through hard unions.
fn join(a:vec2f,d:f32,id:f32)->vec2f {return select(a,vec2f(d,id),d<a.x);}
fn fuse(a:f32,b:f32,k:f32)->f32 {
    let h=max(0.,1.-abs(a-b)/k);
    return min(a,b)-k*h*h*h/6.;
}
fn egg(q:vec3f,r:vec3f)->f32 {
    let u=q/r;
    return length(u)*(length(u)-1.)/max(.00001,length(u/r));
}
fn limb(p:vec3f,a:vec3f,b:vec3f,r:f32,s:f32)->f32 {
    let v=b-a;
    let h=saturate(dot(p-a,v)/dot(v,v));
    return length(p-a-v*h)-mix(r,s,h);
}
fn band(p:vec3f,r:f32,w:f32,h:f32)->f32 {
    return max(abs(length(p.xy)-r)-w,abs(p.z)-h)-.004;
}
fn mane(q:vec3f,spread:f32)->f32 {
    // Skip the curve evaluations outside a padded enclosure of all control points and tips.
    let box=abs(q-vec3f(0,-.05,0))-vec3f(.402,.37,.318);
    let bound=max(box.x,max(box.y,box.z));
    if bound>.025 {return bound;}
    var d=egg(q-vec3f(0,-.041,-.083),vec3f(.228,.274,.169));
    let front=vec3f(0,0,1);
    // A fan of swept-back forehead locks rooted above the brow.
    for(var i=0;i<5;i++){
        let u=f32(i)*.25;
        let root=vec3f(.132*u,.13-.028*u,.127-.049*u);
        d=min(d,fluted_lock(q,root,vec3f(.143*u,.259-.042*u,.119),
            vec3f(.246*u,.21-.05*u,-.04),vec3f(.197*u,.067,-.128),
            .023,.052,normalize(vec3f(.44*u,.65,1))));
    }
    // Carry the rear silhouette over the nape, between ear and halo.
    for(var i=0;i<3;i++){
        let f=f32(i);
        let end=vec3f(.225-.041*f,-.179-.04*f,-.145-.028*f);
        d=min(d,fluted_lock(q,vec3f(.128-.04*f,.149,-.083),
            vec3f(.327-.046*f,.064,-.155-.036*f),
            vec3f(.164-.035*f,-.104,-.173-.03*f),end,.05,.034,vec3f(.82,0,-.57)));
    }
    // Stagger both depth and length. The lowest curl tucks beneath the jaw.
    for(var i=0;i<5;i++){
        let f=f32(i);
        let y=array(-.292,-.239,-.152,-.206,-.094)[i];
        let x=array(.119,.215,.283,.262,.273)[i];
        let z=array(.212,.178,.11,.015,-.071)[i];
        let r=array(.043,.049,.036,.045,.036)[i]*spread;
        let tip=vec3f(x+(spread-1.)*.08,y,z);
        let end=tip-vec3f(r,0,0);
        let root=vec3f(.153+.015*f,.097,.094-.054*f);
        let elbow=vec3f(.174+.019*f,-.092+.012*f,.146-.052*f);
        let rib=normalize(vec3f(.18+.34*f,0,1));
        d=min(d,fluted_lock(q,root,root+vec3f(.023,-.074,0),elbow+vec3f(.037,.065,-.03),elbow,.043,.048,rib));
        d=min(d,fluted_lock(q,elbow,elbow+vec3f(-.037,-.065,.03),
            end+vec3f(-.009,.066,0),end,.048,.025,rib));
        if length(q-tip)<.135 {
            d=min(d,scroll_tip(q,tip,r,.025));
        } else {
            d=min(d,length(q-tip)-.093);
        }
    }
    return d;
}
fn lion(p:vec3f,detail:bool)->vec2f {
    // Cull the beard and face together during the 2048-square shadow march.
    let shell=abs(p-vec3f(0,-.05,0))-vec3f(.414,.372,.352);
    let gap=max(shell.x,max(shell.y,shell.z));
    if gap>.028 {return vec2f(gap,1.);}
    let q=vec3f(sqrt(p.x*p.x+.000003),p.yz);
    let ctrl=carving();
    let z=ctrl.x;
    var d=egg(p,vec3f(.171,.187,.161));
    let cheek=q-vec3f(.109,-.036,.121);
    let plane=dot(cheek,vec3f(.65,-.35,.674))-.057;
    d=fuse(d,bevel(egg(cheek,vec3f(.084,.09,.074)),plane,.018),.038);
    d=fuse(d,egg(q-vec3f(.053,-.111,.122),vec3f(.073,.079,.088)),.04);
    let brow=limb(q,vec3f(.027,.048,.153+ctrl.y),vec3f(.139,.076,.103+ctrl.y),.034,.016);
    d=fuse(d,bevel(brow,.022+.34*(q.x-.027)-q.y,.009),.036);
    let bridge=limb(p,vec3f(0,.055,.137),vec3f(0,-.048,z-.014),.043,.055);
    d=fuse(d,bridge,.042);
    let socket=q-vec3f(.081,.01,.165);
    let eye=vec3f(socket.x,socket.y-.313*socket.x,socket.z+.42*socket.x);
    if detail {d=-fuse(-d,egg(eye,vec3f(.044,.022,.029)),.01);}
    // Lower jaw follows the live muzzle so the lip stays attached in profile.
    d=fuse(d,egg(p-vec3f(0,-.148,z-.061),vec3f(.089,.047,.072)),.032);
    let pad=q-vec3f(.05,-.09,z-.035);
    let jowl=bevel(egg(pad,vec3f(.071,.053,.067)),dot(pad,vec3f(.72,0,.694))-.055,.011);
    let lip=-.125-.135*q.x+.005*cos(33.*q.x);
    d=fuse(d,bevel(jowl,lip-p.y,.009),.016);
    var a=vec2f(d,1.);
    a=join(a,egg(eye-vec3f(0,0,.004),vec3f(.038,.013,.024)),4.);
    a=join(a,egg(eye-vec3f(-.002,0,.025),vec3f(.009,.008,.004)),3.);
    let nose=q-vec3f(0,-.062,z+.026);
    let leather=bevel(egg(nose,vec3f(.063,.033,.023)),.52*nose.x-.85*nose.y-.022,.006);
    a=join(a,max(leather,.009-length(nose-vec3f(.036,.004,.018))),4.);
    a=join(a,limb(q,vec3f(0,-.077,z+.033),vec3f(0,-.119,z+.021),.004,.002),4.);
    a=join(a,egg(vec3f(q.x,p.y-lip,p.z-z+.008),vec3f(.088,.004,.022)),4.);
    let ear=q-vec3f(.18,.133,.101);
    a=join(a,max(egg(ear,vec3f(.058,.065,.037)),-length(ear-vec3f(0,0,.043))+.049),1.);
    // The reference head keeps the solid nape but omits the swept locks.
    if !detail {return join(a,egg(q-vec3f(0,-.041,-.083),vec3f(.228,.274,.169)),1.);}
    for(var i=0;i<3;i++){
        let f=f32(i);
        a=join(a,fluted_lock(q,vec3f(.028*f,-.161,z-.046),vec3f(.029*f,-.212,z-.022),
            vec3f(.047*f,-.228,z-.086),vec3f(.024*f,-.264+.014*f,.138),.027,.009,vec3f(0,0,1)),1.);
    }
    return join(a,mane(q,ctrl.z),1.);
}
