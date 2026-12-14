// Shared field vocabulary. Pigments follow siege_craft.
fn addPart(a:vec2f,d:f32,id:f32)->vec2f {return select(a,vec2f(d,id),d<a.x);}
fn meld(a:f32,b:f32,k:f32)->f32 {
    let h=max(k-abs(a-b),0.)/k;
    return min(a,b)-k*h*h*h/6.;
}
fn oval(p:vec3f,r:vec3f)->f32 {
    let q=p/r;
    return length(q)*(length(q)-1.)/max(.0001,length(q/r));
}
fn block(p:vec3f,r:vec3f)->f32 {
    let d=abs(p)-r;
    return length(max(d,vec3f(0)))+min(0.,max(d.x,max(d.y,d.z)));
}
fn lockShape(p:vec3f,a:vec3f,b:vec3f,r:f32,s:f32)->f32 {
    let v=b-a;
    let h=clamp(dot(p-a,v)/dot(v,v),0.,1.);
    return length(p-a-h*v)-mix(r,s,h);
}

// Exact eighths carry grain orientation without changing integer pigment or pick IDs.
const GRAIN_X=.125;
const GRAIN_Z=.25;
const GRAIN_POST=.375;
const GRAIN_DIAGONAL=.5;
const GRAIN_SPOKE=.625;
const GRAIN_RIM=.75;

// Decorative wheel shared by the two display pieces. Keep metal layers
// inside r so the flat spot at the floor remains independent of relief.
fn wheel(p:vec3f,r:f32)->vec2f {
    let k=controls().z;
    let rad=length(p.yz);
    let angle=atan2(p.y,p.z);
    let x=abs(p.x);
    let rim=block(vec3f(x,rad-r+.028,0),vec3f(.084,.021,.2))-.007;
    let wood=block(vec3f(x,rad-r+.09,0),vec3f(.067,.051,.2))-.009;
    var a=addPart(vec2f(rim,12),wood,3.+GRAIN_RIM);
    let fillet=length(vec2f(x-.076,rad-r+.13))-.012*k;
    a=addPart(a,fillet,5.);
    let stepAngle=angle-.62831853*round(angle*1.59154943);
    let across=rad*sin(stepAngle);
    let spoke=block(vec3f(x,across,rad-.5*r),vec3f(.034,.039-.038*rad,.5*r-.096))-.009;
    a=addPart(a,spoke,3.+GRAIN_SPOKE);
    let clasp=block(vec3f(x-.075,across,rad-r+.088),vec3f(.009,.038,.043))-.006;
    a=addPart(a,clasp,4.);
    let stud=length(vec3f(x-.09,across,rad-r+.092))-.018*k;
    a=addPart(a,stud,5.);
    a=addPart(a,max(rad-.134,x-.106),3.+GRAIN_X);
    a=addPart(a,max(rad-.116,x-.141),4.);
    a=addPart(a,length(vec2f(rad-.124,x-.109))-.014,5.);
    return addPart(a,lotusRelief(vec3f(p.yz,x-.14),.109,k),5.);
}

fn carvedWagon(p:vec3f,size:vec3f)->vec2f {
    let q=abs(p);
    let k=controls().z;
    let side=q.x-size.x>q.z-size.z;
    let along=select(q.x,q.z,side);
    let span=select(size.x,size.z,side);
    let face=select(q.z-size.z,q.x-size.x,side);
    let count=select(2.,4.,side);
    let pitch=(span-.109)/count;
    let tile=clamp(floor(along/pitch),0.,count-1.);
    let u=along-(tile+.5)*pitch;
    let cell=vec3f(u,p.y,face);
    let blank=block(p,size-.017)-.017;
    let cut=panelCut(cell,vec2f(pitch*.5-.042,size.y-.069),.033*k);
    let recess=-meld(-blank,cut,.009);
    let grain=select(GRAIN_X,GRAIN_Z,side || p.y>size.y-.02);
    var a=vec2f(recess,3.+grain);
    let lip=block(vec3f(along,q.y-size.y+.028,face),vec3f(span-.027,.012,.017))-.007;
    a=addPart(a,lip,5.);
    let inset=block(vec3f(u,p.y,face+.033*k),vec3f(.5*pitch-.053,size.y-.077,.004))-.004;
    a=addPart(a,inset,6.+grain);
    let corner=block(vec3f(q.x-size.x+.061,p.y,q.z-size.z+.061),vec3f(.072,size.y+.007,.072))-.008;
    a=addPart(a,corner,12.);
    let pin=length(vec3f(along-span+.061,q.y-.061,face-.016))-.022;
    a=addPart(a,pin,5.);
    let plaque=vec3f(along,p.y,face-.014);
    let diamond=abs(plaque.x)+abs(plaque.y);
    a=addPart(a,max((diamond-.168)*.707,abs(plaque.z)-.024),4.);
    a=addPart(a,length(vec2f((diamond-.145)*.707,plaque.z-.022))-.01,5.);
    return addPart(a,lotusRelief(plaque-vec3f(0,0,.024),.097,k),5.);
}
