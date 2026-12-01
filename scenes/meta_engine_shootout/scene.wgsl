// Shared metre-scale fixture. Primary, shadow, and bounce rays intersect the same
// boundaries. +Y is up; camera pixels have their origin in the upper left.
const LIGHT_POS = vec3f(.98, 1.13, -.38);
const LIGHT_RADIUS = .105; // enclosing sphere for the finite flame proposal
const BRASS = vec3f(-1.17, .662, .44);
const ROCK = vec3f(-.77, .16, -.17);
const ROCK_SIZE = vec3f(1.46,.43,.94);
const LOG_A = vec3f(.03,.205,.18);
const LOG_B = vec3f(2.48,.28,-1.27);
const FAR_T = 1e5;
const EPS_T = .0001;

struct Hit { t:f32, id:u32, part:u32 }
struct Surface { p:vec3f, n:vec3f, base:vec3f, rough:f32, metal:f32, id:u32, gn:vec3f }

fn eye()->vec3f { return vec3f(0,1.73,5.20); }
fn cameraForward()->vec3f { return normalize(vec3f(0,.86,0)-eye()); }
fn viewVector(d:vec3f)->vec3f {
    let f=cameraForward();
    return vec3f(d.x,dot(d,vec3f(0,-f.z,f.y)),dot(d,f));
}
fn worldVector(d:vec3f)->vec3f {
    let f=cameraForward();
    return vec3f(d.x,-f.z*d.y+f.y*d.z,f.y*d.y+f.z*d.z);
}
fn cameraRay(px:vec2f,size:vec2f)->vec3f {
    let ndc=(2.0*px-size)/size.y;
    return normalize(worldVector(vec3f(ndc.x*.249328,-ndc.y*.249328,1)));
}

fn siteHash(i:vec3i)->u32 {
    var h=bitcast<u32>(i.x)*1597334677u ^ bitcast<u32>(i.y)*3812015801u ^ bitcast<u32>(i.z)*2798796415u;
    h=(h^(h>>16u))*2246822519u;
    return h^(h>>13u);
}
fn siteNoise(p:vec3f)->f32 {
    let c=vec3i(floor(p)); let u=fract(p); let b=u*u*(3.0-2.0*u);
    var value=0.0;
    for(var i=0u;i<8u;i++){
        let k=vec3i(vec3u(i&1u,(i>>1u)&1u,i>>2u));
        let w=mix(1.0-b,b,vec3f(k));
        value+=w.x*w.y*w.z*f32(siteHash(c+k)>>8u)/16777216.0;
    }
    return value;
}
fn sky(d:vec3f)->vec3f {
    // A broad northern opening illuminates wet stone and the sphere. The grove
    // sweeps past the low horizon in soft focus at the scale of this close-up.
    let az=atan2(d.x,-d.z);
    let layer=sin(az*18.0+d.y*1.5)+.55*sin(az*39.0-d.y*2.4)+.26*sin(az*75.0+.9);
    let grove=mix(vec3f(.024,.047,.051),vec3f(.147,.201,.176),smoothstep(-1.35,1.3,layer));
    let dome=mix(grove,vec3f(.29,.39,.50),smoothstep(.015,.68,d.y));
    let opening=smoothstep(.74,.993,dot(d,normalize(vec3f(-.68,.86,.49))));
    let elevation=(d.y-.33)*8.0;let ribbon=exp(-elevation*elevation)*smoothstep(.38,.94,d.x);
    return mix(vec3f(.020,.025,.023),dome,smoothstep(-.34,-.015,d.y))
         + vec3f(2.6,2.9,3.1)*opening*opening+vec3f(1.45,1.15,.79)*ribbon;
}

fn hitUpdate(old:Hit,t:f32,id:u32,part:u32)->Hit {
    if t>EPS_T && t<old.t { return Hit(t,id,part); }
    return old;
}
fn sphereRange(ro:vec3f,rd:vec3f,c:vec3f,r:vec3f)->vec2f {
    let o=(ro-c)/r; let d=rd/r;
    let a=dot(d,d); let b=dot(o,d); let disc=b*b-a*(dot(o,o)-1);
    if disc<0.0 { return vec2f(FAR_T,-1); }
    return (vec2f(-1,1)*sqrt(disc)-b)/a;
}
fn firstRoot(roots:vec2f)->f32 { return select(roots.y,roots.x,roots.x>EPS_T); }
fn rockPlane(i:u32)->vec4f {
    return array<vec4f,5>(vec4f(.30,.95,.04,.82),vec4f(-.72,.69,.09,.88),
        vec4f(-.08,.37,.925,.86),vec4f(.87,.12,.46,.91),vec4f(.42,.83,-.36,.89))[i];
}
fn rockDepth(p:vec3f)->f32 {
    // A few eroded mineral pockets break through the skin. Vary both the
    // inclusion radius and presence so the cell lattice leaves no drill pattern.
    let q=p*16.0 + .51*sin(6.3*p.yzx+4.7*p.zxy) + .21*sin(11.8*p.zxy);
    let cell=vec3i(floor(q)); let u=fract(q); var pocket=0.0;
    for(var i=0u;i<8u;i++){
        let k=vec3i(vec3u(i&1u,(i>>1u)&1u,i>>2u)); let h=siteHash(cell+k);
        if (h>>28u)>4u {continue;}
        let j=vec3f(vec3u(h,h>>8u,h>>16u)&vec3u(255u))/255.0-.5;
        let v=u-vec3f(k)-.66*j;
        let radius=.15+.17*abs(j.x+j.y);
        pocket=max(pocket,1.0-smoothstep(.0,radius*radius,dot(v,v)));
    }
    // Differential weathering hollows a few feldspar-rich patches. Veins
    // erode where these patches meet, in short runs broken by intact stone.
    let weather=siteNoise(3.4*p+.45*sin(4.7*p.zxy+1.5*p.yzx));
    let worn=smoothstep(.37,.89,weather);
    let bed=dot(p,vec3f(.7,2.1,-.83))+.37*sin(3.1*p.x+1.7*p.z)+.18*sin(4.8*p.z);
    let seam=(1.0-smoothstep(.015,.12,abs(fract(bed+.5)-.5)))*smoothstep(.45,.78,weather);
    return .0017*pocket + .0021*seam + .029*worn*worn;
}
fn rockLevel(p:vec3f)->f32 {
    let q=(p-ROCK)/ROCK_SIZE;
    var d=length(q)-1.0;
    for(var i=0u;i<5u;i++){let pl=rockPlane(i);d=max(d,dot(pl.xyz,q)-pl.w);}
    return d+rockDepth(p);
}
fn rockHit(ro:vec3f,rd:vec3f,old:Hit)->Hit {
    var seg=sphereRange(ro,rd,ROCK,ROCK_SIZE); if seg.y<max(EPS_T,seg.x)||seg.x>=old.t{return old;}
    let o=(ro-ROCK)/ROCK_SIZE; let d=rd/ROCK_SIZE;
    for(var i=0u;i<5u;i++){
        let pl=rockPlane(i); let den=dot(pl.xyz,d); let gap=pl.w-dot(pl.xyz,o);
        if abs(den)<1e-7 { if gap<0 {return old;} continue; }
        let t=gap/den;
        if den<0 {seg.x=max(seg.x,t);} else {seg.y=min(seg.y,t);}
    }
    if seg.y<max(EPS_T,seg.x)||seg.x>=old.t{return old;}
    // A secondary ray may start inside the convex envelope while still in
    // an air-filled pocket. Search forward from its origin in that case.
    var t=firstRoot(seg); var dir=select(-1.0,1.0,seg.x>EPS_T);
    if seg.x<=EPS_T && rockLevel(ro+EPS_T*rd)>0.0 {t=EPS_T;dir=1.0;}
    else if rockDepth(ro+t*rd)<1e-6 {return hitUpdate(old,t,1u,0u);}
    var a=t; var b=t; var inside=false;
    for(var i=0u;i<48u;i++){
        b+=dir*.0022;
        if b<max(seg.x,EPS_T)||b>seg.y {break;}
        if rockLevel(ro+b*rd)<=0.0 {inside=true;break;} a=b;
    }
    if inside {
        for(var i=0u;i<5u;i++){let m=.5*(a+b);if rockLevel(ro+m*rd)>0 {a=m;}else{b=m;}}
        return hitUpdate(old,b,1u,0u);
    }
    return old;
}

struct Frond { root:vec3f, up:vec3f, across:vec3f, len:f32, width:f32, bend:f32 }
fn frond(i:u32)->Frond {
    let root=vec3f(-.35,.42,-.16);
    let axis=array<vec3f,4>(vec3f(.43,1.41,-.04),vec3f(-.87,.92,-.19),vec3f(.89,.65,.19),vec3f(-.52,1.28,-.22))[i];
    let up=normalize(axis);
    let face=normalize(array<vec3f,4>(vec3f(-.16,.17,1),vec3f(.21,.32,1),vec3f(-.32,.53,1),vec3f(-.63,.22,1))[i]);
    return Frond(root+vec3f(f32(i)*.019,0,-f32(i)*.034),up,normalize(cross(up,face)),
        length(axis),array<f32,4>(.285,.255,.225,.224)[i],array<f32,4>(.15,-.22,.10,-.14)[i]);
}
// x = signed distance from rachis, y = fraction up it. Each tapered pinna
// has a central vein and opposed pinnules; the scallops affect ray coverage.
fn leafChart(f:Frond,p:vec3f)->vec4f {
    let q=p-f.root; let y=dot(q,f.up)/f.len;
    let x=dot(q,f.across)-f.bend*y*y; let ax=abs(x); let cy=clamp(y,0.0,1.0);
    let breadth=f.width*pow(max(0.0,sin(3.14159*pow(cy,.88))),.76);
    let span=ax/max(breadth,.001); let side=select(.14,0.0,x>0);
    let along=(y-.105)*14.0-5.45*ax/f.len-1.05*ax*ax/f.len+side;
    let vein=fract(along+.5)-.5; let teeth=.5+.5*cos(62.0*span+6.0*abs(vein));
    let width=(.29+.18*teeth)*pow(max(1.0-span,0),.60)*smoothstep(.095,.19,y);
    let tissue=min(width-abs(vein),1.0-span);
    let stem=(.0085*(1.0-.86*cy)-ax)*100.0;
    return vec4f(min(min(y,1.0-y)*14.0,max(stem,tissue)),vein,span,y);
}
fn intersectFern(ro:vec3f,rd:vec3f,old:Hit)->Hit {
    var best=old;
    for(var i=0u;i<4u;i++){
        let f=frond(i); let n=cross(f.across,f.up); let dn=dot(rd,n);
        if abs(dn)<1e-7{continue;} let t=dot(f.root-ro,n)/dn;
        if t<=EPS_T||t>=best.t{continue;} let p=ro+t*rd;
        if dot(p-f.root,p-f.root)>f.len*f.len*1.22{continue;}
        if leafChart(f,p).x>0 {best=Hit(t,2u,i);}
    }
    return best;
}

struct Tube { a:vec3f, b:vec3f, radius:f32 }
fn tubeT(ro:vec3f,rd:vec3f,tube:Tube)->f32 {
    let axis=tube.b-tube.a; let len=length(axis); let w=axis/len;
    let o=ro-tube.a; let y=dot(o,w); let dy=dot(rd,w); let op=o-y*w; let dp=rd-dy*w;
    var roots=vec2f(-FAR_T,FAR_T); let a=dot(dp,dp); let b=dot(op,dp);
    let c=dot(op,op)-tube.radius*tube.radius;
    if a>1e-8 {let det=b*b-a*c;if det<0{return -1;} roots=(vec2f(-1,1)*sqrt(det)-b)/a;}
    else if c>0{return -1;}
    if abs(dy)>1e-8 {let t=vec2f(-y,len-y)/dy;roots=vec2f(max(roots.x,min(t.x,t.y)),min(roots.y,max(t.x,t.y)));}
    else if y<0 || y>len{return -1;}
    if roots.y<roots.x{return -1;} return firstRoot(roots);
}
fn tubeN(p:vec3f,tube:Tube)->vec3f {
    let a=tube.b-tube.a;let len=length(a);let w=a/len;let o=p-tube.a;
    let h=dot(w,o); if h<.0002{return -w;}if h>len-.0002{return w;}
    return normalize(o-h*w);
}
// A removable glass chimney is absent from this open wire-cage oil lantern.
fn lanternTube(i:u32)->Tube {
    let x=LIGHT_POS.x;let z=LIGHT_POS.z;
    if i<7u {
        let lo=array<f32,7>(.46,.51,.64,.68,.75,1.40,1.48)[i];
        let hi=array<f32,7>(.51,.64,.68,.75,1.050,1.48,1.575)[i];
        let r=array<f32,7>(.252,.228,.243,.122,.036,.244,.135)[i];
        return Tube(vec3f(x,lo,z),vec3f(x,hi,z),r);
    }
    if i<11u {
        let phi=f32(i-7u)*1.5707963+.76;let side=vec3f(cos(phi),0,sin(phi));
        return Tube(vec3f(x,.625,z)+side*.202,vec3f(x,1.409,z)+side*.221,.012);
    }
    let a=f32(i-11u)*3.14159265/10.0; let b=f32(i-10u)*3.14159265/10.0;
    return Tube(vec3f(x+.236*cos(a),1.43+.386*sin(a),z+.045*cos(a)),
                vec3f(x+.236*cos(b),1.43+.386*sin(b),z+.045*cos(b)),.012);
}
// Four conic sections form one closed luminous wick flame. Each segment has
// an affine centreline and radius, so every ray shares an analytic intersection.
fn flamePoint(i:u32)->vec3f {
    return array<vec3f,5>(vec3f(0,-.098,0),vec3f(-.005,-.072,.034),
        vec3f(.001,-.030,.038),vec3f(.012,.024,.021),vec3f(.025,.096,0))[i];
}
fn flameHit(ro:vec3f,rd:vec3f)->f32 {
    let o=ro-LIGHT_POS;var best=FAR_T;
    for(var i=0u;i<4u;i++){
        let a=flamePoint(i);let b=flamePoint(i+1u);let slope=(b.xz-a.xz)/(b.y-a.y);
        let centre=a.x+slope.x*(o.y-a.y);let off=vec2f(o.x-centre,o.z);
        let dp=vec2f(rd.x-slope.x*rd.y,rd.z);
        let radius=a.z+slope.y*(o.y-a.y);let dr=slope.y*rd.y;
        let A=dot(dp,dp)-dr*dr;let B=dot(off,dp)-radius*dr;
        let C=dot(off,off)-radius*radius;let disc=B*B-A*C;
        if disc<0.0{continue;}
        var roots=vec2f(FAR_T);
        if abs(A)>1e-8 {roots=(vec2f(-1,1)*sqrt(disc)-B)/A;}
        else if abs(B)>1e-8 {roots=vec2f(-.5*C/B);}
        for(var j=0u;j<2u;j++){
            let t=roots[j];let y=o.y+rd.y*t;
            if t>EPS_T && t<best && y>=a.y && y<=b.y {best=t;}
        }
    }
    return best;
}
fn flameLe(p:vec3f)->vec3f {
    let u=saturate((p.y-LIGHT_POS.y+.098)/.194);
    let mantle=mix(vec3f(.012,.028,.18),vec3f(1,.24,.008),smoothstep(.03,.21,u));
    let luminous=mix(mantle,vec3f(1,.64,.095),smoothstep(.25,.64,u));
    return 280.0*luminous*(.14+.86*sin(3.14159*pow(u,.85)));
}

// The ground sweeps into an actual seamless studio cyclorama. Secondary
// rays, direct shadows and diffuse interreflection see the same curved wall.
fn cyclorama(ro:vec3f,rd:vec3f)->Hit {
    var hit=Hit(FAR_T,0u,0u);
    if rd.y< -1e-7 {
        let t= -ro.y/rd.y;
        if ro.z+t*rd.z>=-2.2 {hit=hitUpdate(hit,t,7u,0u);}
    }
    let o=ro.yz-vec2f(2.8,-2.2);
    let a=dot(rd.yz,rd.yz);let b=dot(o,rd.yz);
    let det=b*b-a*(dot(o,o)-2.8*2.8);
    if a>1e-8 && det>=0 {
        let roots=(vec2f(-1,1)*sqrt(det)-b)/a;
        for(var j=0u;j<2u;j++){
            let q=o+roots[j]*rd.yz;
            if q.x<=0 && q.y<=0 {hit=hitUpdate(hit,roots[j],7u,1u);}
        }
    }
    if rd.z< -1e-7 {
        let t=(-5.0-ro.z)/rd.z;
        if ro.y+t*rd.y>=2.8 {hit=hitUpdate(hit,t,7u,2u);}
    }
    return hit;
}
fn trace(ro:vec3f,rd:vec3f)->Hit {
    var best=cyclorama(ro,rd);
    best=hitUpdate(best,firstRoot(sphereRange(ro,rd,BRASS,vec3f(.365))),6u,0u);
    best=cedarHit(ro,rd,best);
    best=rockHit(ro,rd,best);
    best=intersectFern(ro,rd,best);
    let gate=sphereRange(ro,rd,vec3f(LIGHT_POS.x,1.14,LIGHT_POS.z),vec3f(.46,1.02,.46));
    if gate.y>EPS_T && gate.x<best.t {
        best=hitUpdate(best,flameHit(ro,rd),5u,0u);
        best=hitUpdate(best,firstRoot(sphereRange(ro,rd,vec3f(LIGHT_POS.x,.57,LIGHT_POS.z),vec3f(.245,.113,.245))),4u,21u);
        best=hitUpdate(best,firstRoot(sphereRange(ro,rd,vec3f(LIGHT_POS.x,1.47,LIGHT_POS.z),vec3f(.236,.114,.236))),4u,22u);
        for(var i=0u;i<21u;i++){best=hitUpdate(best,tubeT(ro,rd,lanternTube(i)),4u,i);}
    }
    return best;
}

// The log tapers through four connected frusta. The profile is linear within
// each interval, so primary, shadow and bounce rays solve the same quadratics.
fn cedarFrame()->mat3x3f {
    let w=normalize(LOG_B-LOG_A); let u=normalize(cross(w,vec3f(0,1,0)));
    return mat3x3f(u,cross(w,u),w);
}
fn cedarProfile(i:u32)->f32 {
    return array<f32,5>(.245,.275,.247,.262,.212)[i];
}
fn cedarRadius(y:f32)->vec2f {
    let q=clamp(y*4.0/length(LOG_B-LOG_A),0.,3.9999); let i=u32(q);
    let slope=(cedarProfile(i+1u)-cedarProfile(i))*4.0/length(LOG_B-LOG_A);
    return vec2f(mix(cedarProfile(i),cedarProfile(i+1u),fract(q)),slope);
}
struct BarkFlake { center:vec3f, radial:vec2f, radii:vec3f }
fn barkFlake(i:u32)->BarkFlake {
    // Twelve lifted strips, in pairs where the fibrous cambium has been torn.
    let pair=f32(i/2u);let side=f32(i%2u);
    let a=2.4*pair+1.45+side*.27;
    let dir=vec2f(cos(a),sin(a));
    let y=(.095+.161*pair)*length(LOG_B-LOG_A)+.055*side;
    let rad=cedarRadius(y).x;
    return BarkFlake(vec3f(dir*(rad-.004),y),dir,vec3f(.021+.009*side,.017,.091+.023*cos(3.0*a)));
}
fn flakeLocal(v:vec3f,f:BarkFlake)->vec3f {
    return vec3f(dot(v.xy,vec2f(-f.radial.y,f.radial.x)),dot(v.xy,f.radial)-.095*v.z,v.z);
}
fn cedarHit(ro:vec3f,rd:vec3f,old:Hit)->Hit {
    let basis=transpose(cedarFrame()); let o=basis*(ro-LOG_A); let d=basis*rd;
    let len=length(LOG_B-LOG_A);
    let gate=sphereRange(o,d,vec3f(0,0,.5*len),vec3f(.43,.43,.72*len));
    if gate.y<=EPS_T || gate.x>=old.t { return old; }
    var best=old;
    for(var i=0u;i<4u;i++) {
        let y=f32(i)*.25*len;let r=cedarProfile(i);
        let k=(cedarProfile(i+1u)-r)*4.0/len;let r0=r+k*(o.z-y);
        let a=dot(d.xy,d.xy)-(k*d.z)*(k*d.z);
        let b=dot(o.xy,d.xy)-r0*k*d.z;let c=dot(o.xy,o.xy)-r0*r0;
        let disc=b*b-a*c;if disc<0.0 {continue;}
        var roots=vec2f(-1.);
        if abs(a)>1e-8 {roots=(vec2f(-1,1)*sqrt(disc)-b)/a;}
        else if abs(b)>1e-8 {roots.x=-c/(2.0*b);}
        for(var j=0u;j<2u;j++) {
            let h=o.z+d.z*roots[j]; if h>=y && h<=y+.25*len {best=hitUpdate(best,roots[j],3u,0u);}
        }
    }
    if abs(d.z)>1e-7 {
        for(var i=0u;i<2u;i++) {
            let t=(f32(i)*len-o.z)/d.z;let face=o.xy+t*d.xy;
            let r=cedarProfile(4u*i);if dot(face,face)<=r*r {best=hitUpdate(best,t,3u,i+1u);}
        }
    }
    for(var i=0u;i<12u;i++){
        let f=barkFlake(i);
        let t=firstRoot(sphereRange(flakeLocal(o-f.center,f),flakeLocal(d,f),vec3f(0),f.radii));
        best=hitUpdate(best,t,3u,3u+i);
    }
    return best;
}

fn barkGrain(p:vec3f)->vec3f {
    let angle=atan2(p.y,p.x);
    // Offset the axial seams independently in each ribbon. Across the angular
    // wrap the integer ribbon seed and both warp harmonics are periodic.
    let x=angle*2.546479 + .31*sin(3.0*angle+3.6*p.z) + .13*sin(7.0*angle-7.2*p.z);
    let band=i32(floor(x))&15; let u=fract(x);
    let seed=siteHash(vec3i(band,0,47));
    let y=p.z*(2.4+f32(seed&255u)*.008)+f32((seed>>8u)&255u)*.0057+.31*u;
    let piece=siteHash(vec3i(band,i32(floor(y)),11));
    let t=fract(y);let skew=f32(piece&255u)/255.0;
    let edge=min(u,1.0-u);
    let split=(1.-smoothstep(.02,.15,edge))*smoothstep(.04,.27,t)*smoothstep(.01,.32,1.-t);
    // Long parallel woody fibers persist underneath peeling strips. Narrower
    // fibers wander around the trunk and lose coherence along its length.
    let twist=angle+.049*sin(3.*angle+2.3*p.z)+.019*sin(7.*angle-5.*p.z);
    let ring=vec2f(cos(twist),sin(twist));
    let coarse=siteNoise(vec3f(12.5*ring,2.9*p.z)+vec3f(11,3,0));
    let fine=siteNoise(vec3f(34.*ring+vec2f(.7*coarse,-.4*coarse),7.4*p.z)+vec3f(0,8,2));
    let fiber=.68*coarse+.32*fine;
    let loose=split*(.28+.72*skew);
    return vec3f(.73*fiber-.19*loose,fiber,loose);
}
fn surface(p:vec3f,rd:vec3f,h:Hit)->Surface {
    var g=vec3f(0,1,0);var n=g;var c=vec3f(.06,.052,.043);var r=.83;var m=0.0;
    switch h.id {
    case 1u: {
        let e=vec2f(.00055,0);
        g=normalize(vec3f(rockLevel(p+e.xyy)-rockLevel(p-e.xyy),rockLevel(p+e.yxy)-rockLevel(p-e.yxy),rockLevel(p+e.yyx)-rockLevel(p-e.yyx)));
        let broadNormal=normalize((p-ROCK)/(ROCK_SIZE*ROCK_SIZE));
        let fold=.36*sin(2.4*p.zxy+vec3f(4,0,2));let a=siteNoise(2.05*p+fold);
        let b=siteNoise(6.3*p+1.7*fold);let islands=.58*a+.24*b+.18*siteNoise(p*15.+fold);
        let tuft=siteNoise(vec3f(56.*(p.x+.28*p.z),14.*p.y,42.*p.z)+1.5*sin(8.*p.yzx));
        // Smooth slope sets the growing area; individual pits cannot switch a
        // wet mineral surface into a moss leaf and back over a single pixel.
        let cover=.92*islands+.19*broadNormal.y+.05*tuft;
        let moss=smoothstep(.605,.677,cover);
        let wet=mix(vec3f(.031,.041,.044),vec3f(.151,.151,.133),.65*b+.24*a);
        let shoot=smoothstep(.24,.82,.55*tuft+.45*b);
        let green=mix(vec3f(.025,.054,.018),vec3f(.22,.30,.066),shoot);
        c=mix(wet,green,moss);r=mix(.22+.21*smoothstep(.34,.71,b),.82,moss);
        let tangent=normalize(cross(g,select(vec3f(0,1,0),vec3f(1,0,0),abs(g.y)>.9)));
        n=normalize(g+(.19*(b-.5)+.14*moss*(tuft-.5))*tangent+.19*(a-.5)*cross(g,tangent));
    }
    case 2u: {
        let f=frond(h.part);let chart=leafChart(f,p);g=normalize(cross(f.across,f.up));
        let rib=exp(-abs(chart.y)*27);let blade=clamp(chart.z,0.0,1.0);
        c=mix(vec3f(.029,.135,.043),vec3f(.18,.38,.072),.44*blade+.48*chart.w);
        c=mix(c,vec3f(.265,.385,.100),.56*max(rib,1-smoothstep(.006,.03,blade)));
        n=normalize(g+.23*f.up*clamp(chart.y*5.0,-1.0,1.0)+f.across*(.16*sin(13.0*chart.w)));
        r=.47;
    }
    case 3u: {
        let basis=cedarFrame();let lp=transpose(basis)*(p-LOG_A);let w=basis[2];
        let wall=normalize(lp.xy);g=normalize(basis*vec3f(wall,-cedarRadius(lp.z).y));
        if h.part>=3u {
            let f=barkFlake(h.part-3u);let gn=flakeLocal(lp-f.center,f)/(f.radii*f.radii);
            let radial=f.radial*gn.y+vec2f(-f.radial.y,f.radial.x)*gn.x;
            g=normalize(basis*vec3f(radial,gn.z-.095*gn.y));
        }
        let grain=barkGrain(lp);let tangent=vec3f(-wall.y,wall.x,0);
        let erosion=siteNoise(p*9.1+.24*sin(p.yzx*13.));
        let warmer=smoothstep(.29,.74,erosion+.30*(grain.y-.5));
        let weathered=mix(vec3f(.074,.048,.032),vec3f(.204,.148,.100),grain.y);
        let red=mix(vec3f(.070,.031,.015),vec3f(.295,.143,.060),smoothstep(.20,.79,grain.y));
        c=mix(weathered,red,warmer)*(1.0-.46*grain.z);
        if h.part>=3u {c=mix(c,red,.42);}
        // The facet normal follows the measured transverse and longitudinal
        // derivative of the same shedding height that exposes the red fibers.
        let ht=barkGrain(lp+.002*tangent).x-barkGrain(lp-.002*tangent).x;
        let hz=barkGrain(lp+vec3f(0,0,.003)).x-barkGrain(lp-vec3f(0,0,.003)).x;
        n=normalize(g-basis*tangent*(2.25*ht)-w*(1.5*hz));r=.85;
        if h.part==1u || h.part==2u {
            g=select(-w,w,h.part==2u);n=g;
            let radial=length(lp.xy+vec2f(.021,-.026));
            let ring=.5+.5*sin(211.*radial+2.2*siteNoise(17.*p)+.9*sin(34.*lp.x));
            let ray=abs(sin(3.*atan2(lp.y,lp.x)+.43*sin(7.*lp.x)));
            let split=(1.-smoothstep(.008,.035,ray))*smoothstep(.065,.225,radial);
            c=mix(vec3f(.098,.049,.024),vec3f(.295,.154,.071),.40*ring+.38*erosion)*(1.-.72*split);
        }
    }
    case 4u: {
        if h.part>=21u {
            let cap=h.part==22u;
            let radii=select(vec3f(.245,.113,.245),vec3f(.236,.114,.236),cap);
            g=normalize((p-vec3f(LIGHT_POS.x,select(.57,1.47,cap),LIGHT_POS.z))/(radii*radii));
        } else {g=tubeN(p,lanternTube(h.part));}
        n=g;m=.85;r=.31;
        c=select(vec3f(.185,.103,.044),vec3f(.25,.194,.104),h.part>=7u);
    }
    case 5u: {g=normalize(p-LIGHT_POS);n=g;c=vec3f(1);r=.4;}
    case 6u: {
        g=normalize(p-BRASS);let latitude=asin(clamp(g.y,-1.0,1.0));
        let lines=.5+.5*sin(latitude*528.0+.85*sin(p.x*36.0)+1.1*siteNoise(p*26));
        c=vec3f(.82,.55,.227)*(.90+.10*lines);m=1;r=.275+.055*lines;
        n=normalize(g+.003*(2.0*lines-1.0)*(vec3f(0,1,0)-g*g.y));
    }
    default: {
        let f=siteNoise(p*2.7);let grit=siteNoise(p*23.0);
        if h.part==1u {g=normalize(vec3f(0,2.8-p.y,-2.2-p.z));}
        if h.part==2u {g=vec3f(0,0,1);}
        let floorColor=mix(vec3f(.025,.035,.033),vec3f(.077,.078,.065),.45*f+.22*grit);
        let back=smoothstep(.6,4.6,-p.z);
        c=mix(floorColor,vec3f(.015,.036,.031)*(.83+.17*f),back);n=g;r=.86;
    }}
    return Surface(p,select(-n,n,dot(g,rd)<=0),c,r,m,h.id,select(-g,g,dot(g,rd)<=0));
}

fn siteSheen(s:Surface)->f32 {
    if s.id==3u {return .17;}
    if s.id==1u {return .12*smoothstep(.5,.78,s.rough);}
    return 0.0;
}
fn siteLeaf(s:Surface)->f32 {return select(0.0,1.0,s.id==2u);}
fn siteFilm(s:Surface)->f32 {return select(0.0,220.0,s.id==1u && s.rough<.30);}
