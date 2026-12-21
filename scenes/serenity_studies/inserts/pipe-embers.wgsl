// Sight glass. Trace each exposure through quartz, accumulate projected
// fragments at their depth, then integrate the gas and soot front to back.
// Pipe radii and span agree with parts.js. The pane pass follows this one.
{{VIEW}}
@group(3) @binding(0) var {{Z}}:texture_depth_multisampled_2d;
fn hash1(n:f32)->f32 {return fract(sin(n*127.1+311.7)*43758.5453);}

// The engine and macro lens use the same gas, in bore radii. Interpolate
// eight lattice nodes with two four-wide hashes. No screen-space noise.
fn boreNoise(p:vec3f)->f32 {
    let i=floor(p);
    let f=fract(p);
    let u=f*f*(3.-2.*f);
    let a=dot(i,vec3f(1.,157.,113.))+vec4f(0.,1.,157.,158.);
    let n=mix(fract(sin(a)*43758.5453),fract(sin(a+113.)*43758.5453),u.z);
    let b=mix(n.xz,n.yw,u.x);
    return mix(b.x,b.y,u.y);
}

// Emission coefficient and extinction per radius. Roll about the bore,
// slow the flow at the wall, then fold hot sheets through the cooler gas.
// Each component of the smaller eddy depends only on the other two axes,
// giving a divergence-free perturbation before the wall projection.
fn combustion(p:vec3f,t:f32)->vec4f {
    let r2=dot(p.xy,p.xy);
    let shear=smoothstep(.45,.95,r2);
    let z=p.z+.23*shear;
    let angle=.93*z-.94*t+.87*sin(1.72*z+.49*t)+.85*shear;
    let cs=cos(angle);
    let sn=sin(angle);
    var q=vec3f(mat2x2f(cs,sn,-sn,cs)*p.xy,z);
    let eddy=sin(3.6*q.yzx+1.1*t)+cos(4.3*q.zxy-.74*t);
    let wall=vec3f(q.xy,0.);
    q+=.158*(eddy-shear*wall*dot(eddy,wall)/max(.01,r2));
    q*=vec3f(2.34,2.34,1.14);
    q+=.66*(boreNoise(q.zxy*1.57+vec3f(.4,.3,t*.43))-.5);
    let fuel=.55*boreNoise(q)+.26*boreNoise(q.yzx*2.14+31.)
        +.13*boreNoise(q.zxy*4.36)+.06*boreNoise(q*8.45);
    let sheet=1.-smoothstep(.005,.059,abs(fuel-.658+.045*shear));
    let burn=smoothstep(.447,.736,fuel);
    let heat=burn*burn;
    let fire=vec3f(.33,.049,.005)*heat+vec3f(1.87,.62,.074)*sheet*sheet*(.51+.94*shear);
    let soot=1.-smoothstep(.28,.48,fuel);
    return vec4f(vec3f(.007,.001,.0003)+fire,.31+.71*heat+2.13*soot);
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

// Local +z points aft. Equal-angle chords preserve both tangential
// velocity components and reverse the normal component on every impact.
struct Flight {
    axial:f32, start:f32, rate:f32, angle:f32, turn:f32,
    radial:f32, size:f32, wake:f32, seed:f32
}
fn flight(k:u32,count:u32,bore:f32,speed:f32)->Flight {
    let seed=f32(k);
    let stream=k%5u;
    let tier=select(select(0u,1u,stream>=2u),2u,stream==4u);
    let size=vec3f(.00031,.00105,.00186)[tier]*(.82+.34*hash1(seed+2.));
    let duration=vec3f(.113,.328,.486)[tier]*(.8+.29*hash1(seed+23.));
    let start=(f32(k/5u)+.43*hash1(seed+32.)+.62*f32(stream))/f32((count+4u-stream)/5u);
    let turn=select(-1.,1.,hash1(seed+7.)>.5)*mix(1.3,2.66,hash1(seed+5.));
    let r=bore-.78*size;
    let v=speed*array<f32,5>(1.39,1.57,1.07,.97,.76)[stream];
    let rate=v*(.67+.65*hash1(seed+18.))/(2.*r*abs(sin(.5*turn)));
    return Flight(v,start,rate,6.283185*hash1(seed+9.),turn,r,size,duration,seed);
}
fn phase(f:Flight,t:f32)->f32 {return t*f.rate+hash1(f.seed+21.)*17.;}
fn along(f:Flight,t:f32,span:f32)->f32 {
    return fract(f.start+(t*f.axial+.0026*sin(t*2.7+f.seed*1.9))/span);
}
fn direction(angle:f32)->vec2f {return vec2f(cos(angle),sin(angle));}
fn ember(f:Flight,t:f32,span:f32)->vec3f {
    let s=along(f,t,span);
    let p=phase(f,t);
    let a=f.angle+floor(p)*f.turn;
    let chord=mix(direction(a),direction(a+f.turn),fract(p));
    // The iron ferrules close down to .42 R. Guide coals through each
    // orifice over .017 units, much longer than the optical edge fade.
    let open=mix(.30,1.,spanWindow(s,.063));
    return vec3f(chord*(f.radial*open),s*span);
}

// In the fragment's moving tangent frame the ablation front is pale and
// razor-thin. Broken, tumbling slag can occult the hot gas behind it.
fn slag(f:Flight,t:f32,q:vec2f,foot:f32)->vec4f {
    let spin=t*(4.+hash1(f.seed+41.)*5.)+f.seed*2.7;
    let p=vec3f(q.x*.64,q.y*cos(spin),q.y*sin(spin))+f.seed*2.71;
    let grain=.68*boreNoise(p*1.71)+.32*boreNoise(p*4.17);
    let cut=abs(q.y+.17*q.x+.14*sin(spin));
    let edge=max(cut*(1.48+.39*sin(spin))+.30*q.x,abs(q.x+.41*q.y)*.68)
        +1.26*(grain-.5);
    let cover=saturate(.5+(1.-edge)*f.size/foot);
    let molten=smoothstep(.38,.74,grain+.18*q.x);
    let lip=smoothstep(.72,.97,edge);
    let fire=vec3f(2.,.46,.028)*molten+vec3f(1.55,1.13,.47)*lip;
    return cover*vec4f(fire+.023,2.3);
}

// Sample a cross-section perpendicular to the historical trajectory.
// Positive/negative offsets are physically different. Roll the expanding
// shear layer first, then let it tear into multiple hot strands and soot.
fn wake(f:Flight,t:f32,u:f32,d:f32,foot:f32)->vec4f {
    let a=u*12.+f.seed*5.;
    let bend=sin(a*1.81-t*3.)+.62*sin(a*3.47+t*2.5);
    let q=d-.41*u*bend;
    let uv=vec3f(a*.87-t*2.1,q*1.6,t*1.48+f.seed);
    let flake=.82*boreNoise(uv)+.48*boreNoise(uv.zxy*2.41)+.19*boreNoise(uv.yzx*4.91);
    let w=max(.66*foot/f.size,(.85-.52*u)*(.18+.66*flake));
    let v=q+.62*(flake-.72)+.19*bend;
    let tear=v-(.45+.49*bend)*(.62+u);
    let fire=exp(-2.1*v*v/(w*w))+.86*exp(-5.*tear*tear/(w*w));
    let hot=fire*smoothstep(.17,1.03,flake)*(1.-smoothstep(.065,.69,u));
    let gold=mix(vec3f(3.82,2.51,.96),vec3f(1.91,.25,.019),smoothstep(.055,.37,u));
    let width=.45+2.85*u;
    let billow=boreNoise(vec3f(a*.48+q*.25,d*.81,t*1.3));
    let dist=abs(v+.44*width*sin(a+t*1.58+q*.67))/width+.77*(billow-.53);
    let life=smoothstep(.03,.32,u)*(1.-smoothstep(.58,1.,u));
    let soot=life*(1.-smoothstep(.36,1.,dist))*smoothstep(.24,1.,flake);
    let rim=exp(-32.*(dist-.78)*(dist-.78))*life;
    let smoke=vec3f(.51,.109,.012)*rim*(.18+.82*billow)+vec3f(.018,.004,.001)*soot;
    return vec4f(gold*hot+smoke,soot*3.2+.12*hot);
}

// A segment test catches filaments much thinner than a gas step. Bin
// their projected radiance and optical depth before marching so smoke
// absorbs the *far* side of a crossing, never the nearer streak.
const BINS=12u;
var<private> events:array<vec4f,BINS>;
fn deposit(d:f32,limit:f32,event:vec4f) {
    let z=clamp(d/limit*f32(BINS)-.5,0.,f32(BINS-1u));
    let i=u32(z);
    events[i]+=event*(1.-fract(z));
    events[min(i+1u,BINS-1u)]+=event*fract(z);
}

fn impact(f:Flight,t:f32,ro:vec3f,rd:vec3f,bore:f32,span:f32,foot:f32,limit:f32) {
    let p=phase(f,t);
    let age=fract(p)/f.rate;
    if age>.174 {return;}
    let s=along(f,t-age,span);
    let flash=inSpan(s-.063)*inSpan(s+.063)*(1.-age/.174);
    if flash<=0. {return;}
    let n=vec3f(direction(f.angle+floor(p)*f.turn),0.);
    let tangent=vec3f(-n.y,n.x,0.)*sign(f.turn);
    let origin=n*bore+vec3f(0.,0.,s*span);
    let base=tangent*(.5*f.axial)+vec3f(0.,0.,f.axial);
    let glint=raySeg(ro,rd,origin-.053*base,origin+.079*base);
    let q=glint.x/f.size;
    let glow=vec3f(3.8,2.6,1.16)*exp(-q*q*2.6)+vec3f(.66,.19,.025)*exp(-q*q*.16);
    if glint.z>0. && glint.z<limit {
        deposit(glint.z,limit,vec4f(glow*(flash*flash*flash),0.));
    }
    for(var i=0;i<7;i++){
        let id=f.seed*14.1+floor(p)*8.2+f32(i)*2.6;
        let h=hash1(id);
        let v=base*(.42+1.7*h)-n*(.018+.059*hash1(id+4.))+tangent*(.12*hash1(id+2.)-.071);
        let p0=origin+v*((1.-exp(-age*6.))/6.);
        let p1=origin+v*((1.-exp(-max(0.,age-.026)*6.))/6.);
        let seg=raySeg(ro,rd,p0,p1);
        if seg.z>0. && seg.z<limit {
            let width=max(foot*.77,.000078+.00011*h);
            let bright=flash*flash*exp(-seg.x*seg.x/(width*width));
            deposit(seg.z,limit,vec4f(vec3f(3.,1.88,.61)*bright,0.));
        }
    }
}

fn fragment(f:Flight,t:f32,ro:vec3f,rd:vec3f,bore:f32,span:f32,foot:f32,limit:f32) {
    let head=ember(f,t,span);
    let vis=inSpan(head.z/span);
    let mass=saturate(f.size/.00172);
    let cinder=f.size<.0006;
    if !cinder {impact(f,t,ro,rd,bore,span,foot,limit);}
    let offset=head-ro;
    let depth=dot(offset,rd);
    let miss=rd*depth-offset;
    let r=length(miss);
    let stoke=exp(-fract(phase(f,t))/(.052*f.rate));
    let hot=.97+.19*sin(t*(11.+hash1(f.seed+1.)*6.)+f.seed)+.83*stoke;
    if r<3.*f.size && depth>0. && depth<limit && vis>0. {
        let prior=ember(f,t-.005,span);
        let side=cross(rd,head-prior);
        let up=side/max(1.e-8,length(side));
        let q=vec2f(dot(miss,cross(up,rd)),dot(miss,up))/f.size;
        var c=slag(f,t,q,foot);
        if cinder {
            c=vec4f(vec3f(1.65,.89,.26)*exp(-dot(q*vec2f(.13,3.),q)),0.);
        }
        deposit(depth,limit,vis*c*vec4f(vec3f(hot),1.));
    }

    if r>f.wake*f.axial*2.4+6.*f.size {return;}
    var prev=head;
    let steps=select(18,5,cinder);
    for(var j=1;j<=steps;j++){
        let u=f32(j)/f32(steps);
        var next=ember(f,t-f.wake*u,span);
        if next.z>prev.z {break;}
        // Crosswind grows only after shedding. The hottest end remains
        // attached to the exact velocity even on the frame of a bounce.
        let angle=13.*u+f.seed*7.-t*3.;
        next+=vec3f(direction(angle),0.)*(f.size*u*u*1.92);
        // A nearest-segment lookup cuts a triangular seam through smoke
        // where the wake doubles back. Integrate each projected segment
        // with a feathered longitudinal window. Collinear windows sum to
        // one, while the two sides of a ricochet can overlap at depth.
        let leg=next-prev;
        let projected=leg-rd*dot(rd,leg);
        let len=max(1.e-8,length(projected));
        let dir=projected/len;
        let alongLeg=dot(ro-prev,dir);
        let blur=max(foot,f.size*(.62+u*1.36));
        let weight=smoothstep(-blur,blur,alongLeg)-smoothstep(-blur,blur,alongLeg-len);
        let d=dot(cross(dir,rd),ro-prev)/f.size;
        if weight>0. && abs(d)<5. {
            let part=saturate(alongLeg/len);
            let center=prev+leg*part;
            let z=dot(center-ro,rd);
            let inside=smoothstep(-blur,blur,min(z,limit-z));
            let age=(f32(j-1)+part)/f32(steps);
            let mask=weight*inside*inSpan(center.z/span)*smoothstep(.0,.039,age);
            let e=wake(f,t,age,d,foot);
            deposit(z,limit,mask*e*vec4f(vec3f(hot*(.42+.81*mass)),mass));
        }
        prev=next;
    }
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
    let local=transpose(mat3x3f(x,cross(axis,x),axis));
    let t=Lens[26].w;
    let speed=Lens[28].w;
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
    let ro=local*(pane+glass*wall-a);
    let nearN=normalize(vec3f(ro.xy,0.));
    let transmitted=refract(local*glass,nearN,1.46);
    if dot(transmitted,transmitted)<.5 {discard;}
    let flow=.81*t*speed;
    let wave=boreNoise(vec3f(ro.xy,ro.z-flow)*416.)-.5;
    let rd=normalize(transmitted+.012*wave*nearN);
    let exitDist=-2.*bore*dot(nearN,rd)/max(.0001,1.-rd.z*rd.z);
    let limit=min(exitDist,tScene-hit.x-wall);
    if limit<=0. {discard;}
    let foot=max(.000065,2.*extent.y*(hit.x+wall+.5*limit)/dims.y);
    for(var k=0u;k<count;k++){
        let f=flight(k,count,bore,speed);
        let s=along(f,t,span);
        if inSpan(s)<=0. && inSpan(s-f.axial*f.wake/span)<=0. {continue;}
        fragment(f,t,ro,rd,bore,span,foot,limit);
    }

    let ds=limit/f32(BINS*4u);
    var light=vec3f(0.);
    var trans=1.;
    for(var i=0u;i<BINS;i++){
        for(var j=0u;j<4u;j++){
            let p=ro+rd*((f32(i*4u+j)+.5)*ds);
            let open=spanWindow(p.z/span,.052);
            let gas=combustion((p-vec3f(0.,0.,flow))/bore,t);
            let opacity=1.-exp(-gas.w*ds/bore);
            light+=trans*open*gas.xyz*(opacity/gas.w);
            trans*=1.-opacity;
            if j==1u {
                let e=events[i];
                light+=trans*e.xyz;
                trans*=exp(-e.w);
            }
        }
    }
    // Fresnel horizon and the narrow secondary caustic of the curved bore.
    let mu=saturate(-dot(ray,normal));
    let f=.035+.965*pow(1.-mu,5.);
    let rim=pow(saturate(dot(reflect(ray,normal),-upAxis)),35.);
    let line=exp(-1550.*pow(abs(dot(rd,nearN)+.34+.016*wave),2.));
    let sheen=f*vec3f(.57,.81,1.2)*rim+vec3f(.085,.032,.005)*line*(.93+wave);
    return vec4f(window*(light*(1.-f)+sheen),1.);
}
