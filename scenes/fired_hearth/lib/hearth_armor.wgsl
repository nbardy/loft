// Both passes and the patina shader use the same unwrapped cell in metres.
fn chestCourse(p:vec3f)->vec4f{
    let y=p.y-.55+.03*p.x-.019*smoothstep(.07,.24,abs(p.x));
    return vec4f(atan2(p.x,p.z)*.19,y,.02487,.059);
}
fn skirtCourse(p:vec3f,hem:f32)->vec4f{
    return vec4f(atan2(p.x,p.z)*.19,p.y-hem-.015,.02487,.068);
}
fn shoulderCourse(q:vec3f,shoulder:vec3f,elbow:vec3f)->vec4f{
    let axis=mix(shoulder,elbow,saturate((1.497-q.y)/.286));
    return vec4f(atan2(q.z-axis.z,q.x-axis.x)*.116,q.y+.32*(q.x-.344)-1.334,.02513,.057);
}
fn pinOffset(chart:vec4f)->vec2f{
    return (fract(chart.xy/chart.zw)-vec2f(.5,.77))*chart.zw;
}
fn baldric(p:vec3f)->f32{return abs(p.x+.76*(p.y-1.245)-.053)-.023;}
fn waistBelt(p:vec3f)->f32{return abs(p.y-1.147+.095*p.x)-.076;}
// Coordinates measured along a course and up from its lower edge.
// Evaluate the exposed lip, recessed backing and headed pin in one chart.
fn lame(d:f32,chart:vec4f)->vec2f{
    let uv=chart.xy;
    let pitch=chart.zw;
    let cell=fract(uv/pitch);
    let seams=(.5-abs(cell-.5))*pitch;
    let lift=lameLift();
    let edge=.0011-min(seams.x,seams.y);
    let slope=lift*(1.-cell.y);
    let shell=plateEdge(d-slope,edge,.0038);
    let head=length(vec3f(pinOffset(chart),d-.0038-lift*.23))-.0043;
    return pickNear(vec2f(min(d+.001,shell),7),head,8);
}

// 6 indigo, 7 patina, 8 rubbed bronze, 9 hide, 10 glaze, 11 bone.
fn hearthArmor(base:vec2f,p:vec3f,q:vec3f,k:vec4f)->vec2f{
    let y=p.y;
    let x=q.x;
    let rig=pose();
    let knee=vec3f(rig.x,.528,.012);
    let leg=tube(q,knee,vec3f(.126,.981,0),.12,.139);
    let fabric=leg+.033*smoothstep(.65,.93,y);
    var a=pickNear(base,fabric-.009*sin(y*77.+p.z*23.+x*18.+.76*sin(y*26.+p.z*21.))*(1.-smoothstep(.45,.7,y)),6);
    let greave=wrappedGreave(pawFrame(q,rig.x),feet().y);
    a=pickNear(a,greave.x,greave.y);
    let shoulder=vec3f(k.y,1.497,0);
    let elbow=vec3f(.376,1.211,-.012);
    let wrist=vec3f(rig.y,.966,.045);
    let crease=select(.22,.56,p.x<0.)*loadShift();
    let bunch=y-1.211+(.27+crease)*p.z+(.11-crease)*(x-.37);
    let sleeve=drapeFold(tube(q,shoulder,elbow,.104,.082)-.008*sin(91.*bunch+.92*sin(35.*p.z+13.*y)),
        bunch-.048,.006,.021);
    a=pickNear(a,sleeve,6);
    let guard=tube(q,elbow,wrist,.082,.054);
    let edge=abs(y-1.081)-.105;
    a=pickNear(a,guard,9);
    a=pickNear(a,max(guard-.009,edge),7);
    a=pickNear(a,max(guard-.013,abs(edge)-.006),8);
    let badge=vec3f(.74,.45,.5);
    let inset=dot(q-mix(wrist,elbow,saturate((y-.966)/.245)),vec3f(.78,0,.63));
    if p.x>0. {a=pickNear(a,max(max(guard-.014,edge+.018),.045-inset),10);}
    let cap=tube(q,shoulder,elbow,.12,.102);
    let cut=1.326-y-.32*(x-.344);
    let scales=lame(cap,shoulderCourse(q,shoulder,elbow));
    a=pickNear(a,max(cap+.002,cut),9);
    a=pickNear(a,max(scales.x,max(cut+.009,y-1.539)),scales.y);
    a=pickNear(a,max(cap-.009,abs(cut)-.008),9);
    let u=q-shoulder-.114*badge;
    let medallion=vec3f(dot(u,normalize(cross(badge,vec3f(0,1,0)))),dot(u,normalize(cross(badge,cross(vec3f(0,1,0),badge)))),dot(u,badge));
    a=pickNear(a,oval(medallion,vec3f(.108,.104,.039)),8);
    if p.x>0. {a=pickNear(a,oval(medallion-vec3f(0,0,.01),vec3f(.098,.094,.034)),10);}
    // Elliptic lamellar courses flare away from the waist.
    let rise=saturate((y-1.18)/.31);
    let flare=saturate((1.09-y)/.55);
    let width=.19+.055*rise+.103*flare;
    let radius=length(vec2f(x*.76,p.z))-.76*width;
    let panel=lame(radius-.011,chestCourse(p));
    let hem=k.z+.21*(x-.124);
    let quilt=abs(fract(vec2f(x+y,x-y)*19.)-.5);
    let puff=.007*smoothstep(.0,.32,min(quilt.x,quilt.y));
    a=pickNear(a,max(radius-puff,max(.696+.61*x-y,y-1.542)),6);
    let bib=max(y-1.511-.035*smoothstep(.09,.2,x),1.166-y);
    a=pickNear(a,max(radius-.01,bib-.013),9);
    a=pickNear(a,max(panel.x,bib),panel.y);
    let split=max(.05+.108*flare-x,-p.z);
    let skirt=max(max(hem-y,y-1.102),min(split,.082-x));
    a=pickNear(a,max(radius-.014,skirt),9);
    let tasset=lame(radius-.018,skirtCourse(p,hem));
    a=pickNear(a,max(tasset.x,skirt+.012),tasset.y);
    let belt=waistBelt(p);
    a=pickNear(a,max(radius-.026,belt),9);
    a=pickNear(a,max(radius-.036,abs(belt+.033)-.019),9);
    a=pickNear(a,max(slab(p-vec3f(0,1.142,.189),vec3f(.047,.031,.009),.007),-slab(p-vec3f(0,1.142,.189),vec3f(.039,.023,.02),.004)),8);
    let strap=baldric(p);
    a=pickNear(a,max(max(radius-.026,strap),max(-p.z,max(1.219-y,y-1.55))),9);
    a=pickNear(a,slab(p-vec3f(-.203,1.019,.108),vec3f(.057,.077,.062),.021),9);
    let flap=q-vec3f(.203,1.055,.17);
    if p.x<0. {
        a=pickNear(a,slab(flap,vec3f(.059,.038,.011),.01),9);
        a=pickNear(a,length(flap-vec3f(0,-.018,.011))-.009,8);
    }
    let horn=signalHorn(p);
    a=pickNear(a,horn.x,horn.y);
    // Flexible leather tongue below the metal cuff covers the back of the paw.
    let hand=q-wrist;
    let tabFrame=vec3f(hand.x-.043+.85*hand.z*hand.z+.045*hand.y,
                       hand.y+.019-.105*hand.z-.83*hand.z*hand.z,hand.z);
    let tab=slab(tabFrame,vec3f(.009,.046,.048),.009);
    a=pickNear(a,tab,9);
    a=pickNear(a,length(vec3f(tabFrame.x-.009,tabFrame.y+.032,abs(tabFrame.z)-.035))-.004,8);
    a=pickNear(a,cowl(p,k.w),6);
    let clasp=q-vec3f(.199,1.593,.151);
    a=pickNear(a,oval(clasp,vec3f(.02,.02,.018)),8);
    return pickNear(a,stormCloak(p,k),6);
}
