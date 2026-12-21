// Sight glass. The two exposures each trace air -> quartz -> gas with the
// same bore and radii as parts.js. Only the volume radiance is added here.
// The opaque iron has already written depth. The pane pass follows this one.
{{VIEW}}
@group(3) @binding(0) var {{Z}}:texture_depth_multisampled_2d;

fn hash1(n:f32)->f32 {return fract(sin(n*127.1+311.7)*43758.5453);}
fn hash3(p:vec3f)->f32 {return fract(sin(dot(p,vec3f(127.1,311.7,74.7)))*43758.5453);}
fn n2(p:vec2f)->f32 {
    let i=floor(p); let f=fract(p);
    let u=f*f*(3.-2.*f);
    let a=hash1(i.x+i.y*57.);
    let b=hash1(i.x+1.+i.y*57.);
    let c=hash1(i.x+(i.y+1.)*57.);
    let d=hash1(i.x+1.+(i.y+1.)*57.);
    return mix(mix(a,b,u.x),mix(c,d,u.x),u.y);
}
fn n3(p:vec3f)->f32 {
    let i=floor(p); let f=fract(p);
    let u=f*f*(3.-2.*f);
    let n000=hash3(i+vec3f(0.,0.,0.)); let n100=hash3(i+vec3f(1.,0.,0.));
    let n010=hash3(i+vec3f(0.,1.,0.)); let n110=hash3(i+vec3f(1.,1.,0.));
    let n001=hash3(i+vec3f(0.,0.,1.)); let n101=hash3(i+vec3f(1.,0.,1.));
    let n011=hash3(i+vec3f(0.,1.,1.)); let n111=hash3(i+vec3f(1.,1.,1.));
    let nx00=mix(n000,n100,u.x); let nx10=mix(n010,n110,u.x);
    let nx01=mix(n001,n101,u.x); let nx11=mix(n011,n111,u.x);
    return mix(mix(nx00,nx10,u.y),mix(nx01,nx11,u.y),u.z);
}
// Incandescence ramp matching the engine's smolder-comet blackbody palette
// (deep cherry -> molten amber -> white-gold).
fn fireCol(x:f32)->vec3f {
    let k=max(0.,x);
    return vec3f(1.20*k,.50*k*k,.13*k*k*k);
}
fn spanWindow(s:f32,e:f32)->f32 {
    let a=smoothstep(Lens[27].x,Lens[27].x+e,s)*(1.-smoothstep(Lens[27].y-e,Lens[27].y,s));
    let b=smoothstep(Lens[27].z,Lens[27].z+e,s)*(1.-smoothstep(Lens[27].w-e,Lens[27].w,s));
    let c=smoothstep(Lens[28].x,Lens[28].x+e,s)*(1.-smoothstep(Lens[28].y-e,Lens[28].y,s));
    return max(a,max(b,c));
}
fn inSpan(s:f32)->f32 {return spanWindow(s,.012);}
// Exact closest distance, segment parameter u in [0,1], and ray depth tRay
// between ray (ro + t*rd, t>=0) and 3D segment (p0 -> p1).
fn raySeg(ro:vec3f,rd:vec3f,p0:vec3f,p1:vec3f)->vec3f {
    let ab=p1-p0;
    let ao=ro-p0;
    let ab2=max(dot(ab,ab),1.e-10);
    let d_ab=dot(rd,ab);
    let ao_ab=dot(ao,ab);
    let ao_d=dot(ao,rd);
    let denom=max(ab2-d_ab*d_ab,1.e-10);
    let u=clamp((ao_ab-d_ab*ao_d)/denom,0.,1.);
    let t=max(0.,u*d_ab-ao_d);
    let diff=(ro+rd*t)-(p0+ab*u);
    return vec3f(length(diff),u,t);
}
// Intersect ray (ro + t*rd) with cylinder of axis (a, dir) and radius R.
// Returns vec2f(tNear, tFar); negative values or tNear > tFar mean miss.
fn rayCyl(ro:vec3f,rd:vec3f,a:vec3f,dir:vec3f,R:f32)->vec2f {
    let oc=ro-a;
    let rdP=rd-dir*dot(rd,dir);
    let ocP=oc-dir*dot(oc,dir);
    let A=dot(rdP,rdP);
    if A<1.e-8 {return vec2f(-1.,-1.);}
    let B=dot(ocP,rdP);
    let C=dot(ocP,ocP)-R*R;
    let disc=B*B-A*C;
    if disc<0. {return vec2f(-1.,-1.);}
    let sq=sqrt(disc);
    return vec2f((-B-sq)/A,(-B+sq)/A);
}

struct Flight {
    axial:f32, start:f32, rate:f32, angle:f32, turn:f32, corner:f32,
    radial:f32, size:f32, wake:f32, seed:f32
}
fn flight(k:u32, count:u32, bore:f32, speed:f32)->Flight {
    // Stagger launches in five streams. Two are fast fragments, two are
    // smaller coals and one carries enough mass to keep a long red wake.
    let seed=f32(k);
    let stream=k%5u;
    let tier=select(select(0u,1u,stream>=2u),2u,stream==4u);
    let speedScale=array<f32,5>(1.39,1.57,1.07,.97,.76)[stream];
    let size=vec3f(.00052,.00143,.00265)[tier]*(.86+.28*hash1(seed+2.));
    let duration=vec3f(.083,.197,.290)[tier]*(.84+.28*hash1(seed+23.));
    let start=(f32(k/5u)+.43*hash1(seed+32.)+.62*f32(stream))/f32((count+4u-stream)/5u);
    let turn=select(-1.,1.,hash1(seed+7.)>.5)*mix(1.3,2.66,hash1(seed+5.));
    let c=mix(.135,.23,hash1(seed+17.));
    let reach=bore-1.17*size;
    // The rounded apex falls short of its control vertex. Solve back for
    // the vertex radius so the hot crust actually brushes the inner wall.
    let r=reach/(1.-.5*c*(1.-cos(turn)));
    let v=speed*speedScale;
    let rate=v*(.67+.65*hash1(seed+18.))/max(.002,2.*r*abs(sin(.5*turn)));
    return Flight(v,start,rate,6.283185*hash1(seed+9.),turn,c,r,size,duration,seed);
}
fn phase(f:Flight,t:f32)->f32 {return t*f.rate+hash1(f.seed+21.)*17.;}
fn along(f:Flight,t:f32,span:f32)->f32 {
    return fract(f.start+(t*f.axial+.0026*sin(t*2.7+f.seed*1.9))/span);
}
fn ember(f:Flight,t:f32,a:vec3f,axis:vec3f,x:vec3f,y:vec3f,span:f32)->vec4f {
    let s=along(f,t,span);
    let p=phase(f,t);
    let i=floor(p+.5);
    let u=p-i;
    let angle=f.angle+i*f.turn;
    let outward=x*cos(angle)+y*sin(angle);
    // Symmetric quadratic Bezier through the two chord tangents, expressed
    // in the local normal frame. Only the normal velocity changes at impact.
    let q=max(f.corner-abs(u),0.);
    let eased=abs(u)+.5*q*q/f.corner;
    let pos=outward*(1.-eased*(1.-cos(f.turn)))+cross(axis,outward)*(u*sin(f.turn));
    // The iron ferrules close down to .42 R. Keep hot particles in the
    // orifice as the stream narrows at the inlet and outlet.
    // Ease over .017 hull units, not the much shorter optical edge fade.
    // Using the latter makes a fragment dart across the bore in one frame.
    let open=mix(.30,1.,spanWindow(s,.063));
    return vec4f(a+axis*(s*span)+pos*(f.radial*open),s);
}

fn coal(f:Flight,t:f32,q:vec2f,foot:f32,temp:f32)->vec3f {
    // Tumbling faceted crust. Work in the coal's own frame, independent of
    // the flight tangent, so the mineral pattern survives a ricochet.
    let spin=t*(2.5+hash1(f.seed+41.)*2.6)+f.seed*2.7;
    let uv=mat2x2f(cos(spin),sin(spin),-sin(spin),cos(spin))*q;
    let az=atan2(uv.y,uv.x+.000001);
    let shape=1.+.13*cos(3.*az+f.seed)+.10*sin(5.*az)+.055*cos(7.*az+f.seed*2.);
    let u=length(uv)/shape;
    let cover=saturate(.5+(1.-u)*f.size/foot);
    if cover<=0. {return vec3f(0.);}
    let z=sqrt(max(0.,1.-u*u));
    let cs=cos(spin*.53);
    let sn=sin(spin*.53);
    let p=vec3f(uv.x*cs-z*sn,uv.y,uv.x*sn+z*cs)*1.63+f.seed*4.5;
    let fuel=.74*n3(p)+.26*n3(p*2.48);
    let crack=1.-smoothstep(.009,.079,abs(fuel-.49));
    let core=smoothstep(.49,.68,fuel);
    let rim=pow(saturate(u),5.)*saturate(.54+.48*q.x);
    let fire=.085+.14*z+.94*crack+.69*core+.61*rim;
    let white=vec3f(1.,.84,.42)*crack*crack*.88;
    return (fireCol(fire*1.46)+white)*temp*cover;
}

@fragment fn embers(@builtin(position) pos:vec4f)->@location(0) vec4f {
    let count=u32(Lens[28].z);
    if count==0u {discard;}
    camera();
    if channel!=0 {discard;}
    let a=Lens[25].xyz;
    let radius=Lens[25].w;
    let span=length(Lens[26].xyz-a);
    let axis=(Lens[26].xyz-a)/span;
    let x=normalize(cross(axis,vec3f(0.,1.,0.)));
    let y=cross(axis,x);
    let t=Lens[26].w;
    let ray=normalize(boreRay(pos.xy,{{SIGN}}));
    let z=textureLoad({{Z}},vec2i(pos.xy),0);
    let tScene=depthAB.y/max(1.e-7,depthAB.x-z)/max(.001,dot(ray,forwardAxis));
    let hit=rayCyl(eye,ray,a,axis,radius*.98);
    if hit.x<=0. || hit.x>=tScene {discard;}
    let pane=eye+ray*hit.x;
    let axial=dot(pane-a,axis);
    let window=inSpan(axial/span);
    if window<=0. {discard;}
    let normal=normalize(pane-a-axis*axial);
    let glass=refract(ray,normal,1./1.46);
    let bore=radius*.82;
    let wall=rayCyl(pane,glass,a,axis,bore).x;
    if wall<=0. {discard;}
    let ro=pane+glass*wall;
    let nearN=normalize(ro-a-axis*dot(ro-a,axis));
    let rd=refract(glass,nearN,1.46);
    // At the shoulder the quartz can return the ray to the pane. No
    // volume is then visible along this path.
    if dot(rd,rd)<.5 {discard;}
    let exitDist=-2.*bore*dot(nearN,rd)/max(.0001,1.-dot(rd,axis)*dot(rd,axis));
    let farP=ro+rd*exitDist;
    let farS=dot(farP-a,axis)/span;
    let farN=normalize(farP-a-axis*(farS*span));
    let reflected=reflect(rd,farN);
    let farVis=inSpan(farS);
    let limit=min(exitDist,max(0.,tScene-hit.x-wall));
    let foot=max(.000065,2.*extent.y*(hit.x+wall+.5*limit)/dims.y);
    var light=vec3f(0.);
    var reflections=vec3f(0.);
    for(var k=0u;k<count;k++){
        let f=flight(k,count,bore,Lens[28].w);
        let head=ember(f,t,a,axis,x,y,span);
        // The tail stays alive as its source passes behind a ferrule.
        // Abort on a wrap instead of connecting the two ends of the pipe.
        let vis=inSpan(head.w);
        if vis<=0. && inSpan(head.w-f.axial*f.wake/span)<=0. {continue;}
        let offset=head.xyz-ro;
        let d=dot(offset,rd);
        let miss=rd*d-offset;
        let r=length(miss);
        let size=f.size;
        let p=phase(f,t);
        let age=fract(p)/f.rate;
        let spark=size<.0009;
        let life=1.-smoothstep(.0,.096,age);
        let hot=.79+.20*sin(t*(11.+hash1(f.seed+1.)*6.)+f.seed)+.47*life;
        let mass=saturate(size/.0025);
        let tint=vec3f(1.,.35,.045);

        // A displaced, attenuated copy on the *far* curved wall. A diffuse
        // contact patch lights the near face only at a real grazing pass.
        let toHead=head.xyz-farP;
        let miss2=toHead-reflected*max(0.,dot(toHead,reflected));
        let spot=dot(miss2,miss2)/(size*size+.00000065);
        let near2=dot(offset,offset);
        reflections+=vis*hot*mass*tint*(farVis*.158*exp(-spot*.76)
            +.025*size*size/(near2*.12+size*size));
        if d>0. && d<limit && vis>0. && r<4.*size {
            let halo=tint*(.17+.12*life)*exp(-r/(1.48*size))*(1.-smoothstep(2.,4.,r/size));
            var c=vec3f(0.);
            if spark {
                let prior=ember(f,t-.002,a,axis,x,y,span);
                let side=cross(rd,head.xyz-prior.xyz);
                let up=normalize(select(upAxis,side,dot(side,side)>1.e-12));
                let q=vec2f(dot(miss,cross(up,rd)),dot(miss,up))/size;
                c=vec3f(1.,.77,.31)*1.48*exp(-dot(q*vec2f(.23,1.4),q));
            } else {
                let up=normalize(cross(rightAxis,rd));
                c=coal(f,t,vec2f(dot(miss,cross(rd,up)),dot(miss,up))/size,foot,hot);
            }
            light+=vis*(c+halo*hot);
        }

        // A brief, directional shower from the fixed impact point. The
        // grains inherit axial velocity and decelerate with gas drag.
        if !spark && age<.16 {
            let s=along(f,t-age,span);
            let contact=inSpan(s-.063)*inSpan(s+.063);
            let theta=f.angle+floor(p)*f.turn;
            let n=x*cos(theta)+y*sin(theta);
            let impact=a+axis*(s*span)+n*bore;
            for(var i=0;i<3;i++){
                let j=f32(i);
                let h=hash1(f.seed*14.1+floor(p)*8.2+j*2.6);
                let v=axis*f.axial*(.57+h)-n*(.018+.030*h)+cross(axis,n)*(.031*(j-1.));
                let p0=impact+v*((1.-exp(-age*7.))/7.);
                let p1=impact+v*((1.-exp(-max(0.,age-.014)*7.))/7.);
                let seg=raySeg(ro,rd,p0,p1);
                if seg.z>0. && seg.z<limit {
                    let width=max(foot*.70,.00020+.00011*h);
                    let bright=contact*mass*pow(1.-age/.16,2.)*exp(-seg.x*seg.x/(width*width));
                    light+=mix(vec3f(1.6,1.15,.54),tint,age/.16)*bright;
                }
            }
        }
        let lengthMax=f.wake*f.axial*2.+size*4.;
        if r>lengthMax {continue;}
        var prev=head;
        var best=vec4f(1.e6,0.,0.,0.);
        for(var j=1;j<=12;j++){
            let next=ember(f,t-f.wake*f32(j)/12.,a,axis,x,y,span);
            if next.w>prev.w {break;}
            let seg=raySeg(ro,rd,prev.xyz,next.xyz);
            if seg.x<best.x && seg.z>0. && seg.z<limit {
                best=vec4f(seg.x,(f32(j-1)+seg.y)/12.,seg.z,mix(prev.w,next.w,seg.y));
            }
            prev=next;
        }
        if best.x>3.*size {continue;}
        let u=best.y;
        let w=max(foot*.67,size*(.61-.48*u));
        let q=best.x/w;
        let grain=n2(vec2f(f.seed*8.2+u*8.-t*4.,q*.39));
        let core=exp(-q*q*1.48)*pow(1.-u,1.8);
        let mist=exp(-q*q*.186)*pow(1.-u,1.36)*(.16+.74*grain);
        let cool=mix(vec3f(1.,.74,.30),vec3f(.78,.103,.009),smoothstep(.06,.74,u));
        let mask=smoothstep(.0,.062,u)*smoothstep(.46,1.2,r/size);
        light+=inSpan(best.w)*mask*hot*(cool*core*1.8+tint*mist*.73);
    }
    return vec4f(window*(light+reflections),1.);
}
