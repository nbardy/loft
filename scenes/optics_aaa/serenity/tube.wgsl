//@import "../../../stdlib/materials/glass.wgsl" as glass
// 20 mm per unit. A turned, hollow assembly with bevel normals at the shoulders.
// The bore is closed by the mating copper seats, not a luminous end cap.
override SAMPLES:u32=4u;
@group(2) @binding(0) var<storage,read_write> Accum:array<vec4f>;
override STEPS:u32=48u;
override PASS_ID:u32=0u;
@group(3) @binding(0) var Hdr:texture_storage_2d<rgba16float,write>;
@group(3) @binding(1) var DepthNormal:texture_storage_2d<rgba16float,write>;
@group(3) @binding(2) var Src:texture_2d<f32>;
@group(3) @binding(3) var Surface:texture_2d<f32>;

fn hash(x0:u32)->f32 {
    var x=x0;
    x^=x>>16u; x*=0x7feb352du; x^=x>>15u; x*=0x846ca68bu; x^=x>>16u;
    return f32(x>>8u)*(1./16777216.);
}
fn rnd(s:ptr<function,u32>)->f32 {
    *s+=0x9E3779B9u;
    return hash(*s);
}
fn field(q:vec3f)->f32 {
    let i=bitcast<vec3u>(vec3i(floor(q)));
    let k=i.x+i.y*937u+i.z*12713u;
    let f=fract(q);
    let u=f*f*(3.-2.*f);
    let a=mix(mix(hash(k),hash(k+1u),u.x),mix(hash(k+937u),hash(k+938u),u.x),u.y);
    let b=mix(mix(hash(k+12713u),hash(k+12714u),u.x),mix(hash(k+13650u),hash(k+13651u),u.x),u.y);
    return mix(a,b,u.z);
}

// Swirl and wall shear after inserts/pipe-embers. The reaction layer is a
// narrow iso-fuel surface, advected across a curl of three transverse waves.
fn burn(p:vec3f)->vec4f {
    let shear=smoothstep(.34,.8,dot(p.yz,p.yz));
    let a=1.23*p.x+.84*shear+.64*sin(2.1*p.x);
    var q=vec3f(p.x*.88+.17*shear,mat2x2f(cos(a),sin(a),-sin(a),cos(a))*p.yz);
    q+=.109*(sin(4.2*q.yzx+1.3)+cos(5.6*q.zxy+.24));
    q*=vec3f(1.53,2.91,2.63);
    q+=.48*(field(1.53*q.yzx)-.5);
    var fine=.5;
    if STEPS>16u {fine=field(q*8.64);}
    let fuel=.52*field(q+18.7)+.27*field(q.yzx*2.12)+.14*field(q.zxy*4.28)+.07*fine;
    let width=select(.06,.08,STEPS<=16u);
    let reaction=(1.-smoothstep(.002,width,abs(fuel-.595+.041*shear)))*sqrt(.06/width);
    let hot=smoothstep(.34,.81,fuel);
    let soot=1.-smoothstep(.27,.53,fuel);
    let source=vec3f(.014,.0015,.0001)+vec3f(1.36,.104,.003)*hot*hot*hot
        +vec3f(7.3,1.63,.164)*reaction*reaction*(.48+.86*shear);
    return vec4f(source,.71+4.1*soot+.47*hot);
}

fn integrate(o:vec3f,d:vec3f,lengthRay:f32,phase:f32)->vec4f {
    let dt=lengthRay/f32(STEPS);
    var c=vec3f(0.);
    var tr=1.;
    for(var j=0u;j<STEPS;j++){
        let p=o+d*((f32(j)+phase)*dt);
        let gas=burn(p);
        let ex=exp(-gas.a*dt);
        c+=tr*gas.rgb*(1.-ex)/gas.a;
        tr*=ex;
    }
    // Sub-step embers are line segments. Intersect continuously so a short
    // march cannot lose a filament when the eye crosses a sample plane.
    for(var j=0u;j<60u;j++){
        let k=j*117u;
        let a=hash(k+2u)*6.283185;
        let r=.79*sqrt(hash(k+3u));
        let p=vec3f(hash(k+4u)*4.1-2.05,r*cos(a),r*sin(a));
        let v=normalize(vec3f(1.,-.67*p.z,.67*p.y));
        let rel=p-o;
        let w=dot(v,d);
        let trail=.014+.136*hash(k+5u);
        let t=clamp((w*dot(rel,d)-dot(rel,v))/max(.001,1.-w*w),0.,trail);
        let l=clamp(dot(rel+v*t,d),0.,lengthRay);
        let e=rel+v*t-l*d;
        let age=t/trail;
        let heat=(.19+.81*hash(k+6u))*(.12+.88*age*age);
        let width=.0022+.004*heat;
        c+=vec3f(27.,5.+6.*age,1.2)*heat*exp(-dot(e,e)/(width*width)-1.54*l);
    }
    return vec4f(c,tr);
}

const WALL=1u;
const COPPER=2u;
const STEEL=3u;
const SEAL=4u;
const PANEL=5u;
const BRASS=6u;
struct Hit {t:f32,n:vec3f,id:u32}

fn cylinder(o:vec3f,d:vec3f,r:f32,x0:f32,x1:f32,id:u32,h:ptr<function,Hit>) {
    let a=dot(d.yz,d.yz);
    let b=dot(o.yz,d.yz);
    let disc=b*b-a*(dot(o.yz,o.yz)-r*r);
    if disc<0. || a<1.e-9 {return;}
    let t=vec2f(-b-sqrt(disc),-b+sqrt(disc))/a;
    for(var i=0u;i<2u;i++){
        if t[i]<=.0001 || t[i]>=(*h).t {continue;}
        let p=o+d*t[i];
        if abs(p.x)>=x0 && abs(p.x)<=x1 { *h=Hit(t[i],vec3f(0.,p.yz/r),id); }
    }
}

fn shoulder(o:vec3f,d:vec3f,x:f32,r0:f32,r1:f32,id:u32,h:ptr<function,Hit>) {
    if abs(d.x)<1.e-7 {return;}
    for(var j=0u;j<2u;j++){
        let s=select(-1.,1.,j>0u);
        let t=(s*x-o.x)/d.x;
        if t>.0001 && t<(*h).t {
            let q=o.yz+t*d.yz;
            let r=length(q);
            if r>=r0 && r<=r1 {
                let bevel=1.-smoothstep(0.,.027,min(r-r0,r1-r));
                *h=Hit(t,normalize(vec3f(-sign(d.x),bevel*q/r)),id);
            }
        }
    }
}

fn ring(o:vec3f,d:vec3f,x:f32,w:f32,r:f32,id:u32,h:ptr<function,Hit>) {
    cylinder(o,d,r,x,x+w,id,h);
    // Tie rods have a much smaller shaft than the main bore.
    let shaft=select(.78,.126,r<.5);
    shoulder(o,d,x,shaft,r,id,h);
    shoulder(o,d,x+w,shaft,r,id,h);
}

fn lug(o:vec3f,d:vec3f,h:ptr<function,Hit>) {
    // An ear of the copper flange extends under each brass bushing.
    let extent=vec3f(.121,.232,.365);
    let inv=1./select(d,vec3f(1.e-9),abs(d)<vec3f(1.e-9));
    let a=(-extent-o)*inv;
    let b=(extent-o)*inv;
    let near=min(a,b);
    let far=max(a,b);
    let t=max(near.x,max(near.y,near.z));
    if t>.0001 && t<(*h).t && t<min(far.x,min(far.y,far.z)) {
        let q=o+t*d;
        let bevel=sign(q)*smoothstep(extent-.021,extent,abs(q));
        *h=Hit(t,normalize(bevel),COPPER);
    }
}

fn scene(o:vec3f,d:vec3f,internal:bool)->Hit {
    var h=Hit(100.,vec3f(0.,0.,1.),0u);
    if d.z < -.0001 && o.z> -2.2 {h=Hit((-2.2-o.z)/d.z,vec3f(0.,0.,1.),PANEL);}
    cylinder(o,d,1.,0.,2.18,WALL,&h);
    cylinder(o,d,.871,0.,2.18,WALL,&h);
    cylinder(o,d,.78,2.16,10.,SEAL,&h);
    if internal {
        // Before exiting the far wall the tie rods and fin stacks
        // cannot occlude this ray. Keep the sealing faces at both ends.
        shoulder(o,d,2.14,.78,1.079,SEAL,&h);
        return h;
    }
    ring(o,d,2.14,.146,1.079,SEAL,&h);
    ring(o,d,2.25,.39,1.248,COPPER,&h);
    ring(o,d,2.283,.038,1.276,BRASS,&h);
    ring(o,d,2.51,.054,1.271,STEEL,&h);
    ring(o,d,2.64,5.,1.039,COPPER,&h);
    for(var i=0u;i<7u;i++){
        ring(o,d,2.73+.154*f32(i),.079,1.22,select(COPPER,STEEL,i==4u),&h);
    }
    for(var i=0u;i<2u;i++){
        let q=o-vec3f(0.,select(-1.38,1.38,i==0u),-.84);
        cylinder(q,d,.126,0.,8.,STEEL,&h);
        ring(q,d,2.044,.54,.198,BRASS,&h);
        ring(q,d,2.081,.154,.224,SEAL,&h);
        ring(q,d,2.25,.29,.256,STEEL,&h);
        let side=select(-1.,1.,i==0u);
        // Rotate each ear into the radial plane of its tie rod.
        let frame=mat3x3f(vec3f(1.,0.,0.),vec3f(0.,.52,.854*side),vec3f(0.,.854*side,-.52));
        for(var end=0u;end<2u;end++){
            let center=vec3f(select(-2.387,2.387,end==0u),0.,1.278);
            var local=Hit(h.t,h.n,h.id);
            lug(frame*o-center,frame*d,&local);
            if local.t<h.t {h=Hit(local.t,frame*local.n,local.id);}
        }
    }
    return h;
}

fn studio(p:vec3f,d:vec3f)->vec3f {
    let key=normalize(vec3f(-.33,.71,.61));
    let l=dot(d,key);
    let strip=1.-smoothstep(.019,.047,abs(dot(d,vec3f(0.,.642,-.767))));
    let u=p.x+3.*d.x;
    let gate=smoothstep(.04,.18,abs(u-.6))*smoothstep(.07,.15,abs(u+1.87))*(1.-smoothstep(2.,3.9,abs(u)));
    let kick=1.-smoothstep(.028,.047,abs(d.y+.76));
    return vec3f(.006,.009,.017)+vec3f(.81,1.17,1.59)*(.34*pow(saturate(l),9.)+5.2*strip*gate*step(.1,d.y))
        +vec3f(1.65,.88,.42)*kick*smoothstep(.0,.63,d.z);
}

fn scatter(n:vec3f,s:ptr<function,u32>)->vec3f {
    let z=2.*rnd(s)-1.;
    let t=6.283185*rnd(s);
    let r=sqrt(max(0.,1.-z*z));
    return normalize(n+vec3f(r*cos(t),r*sin(t),z));
}

fn ray(start:vec3f,w:vec3f,nq:f32,phase:f32,s:ptr<function,u32>,guide:ptr<function,vec4f>)->vec3f {
    var o=start;
    var d=w;
    var inWall=false;
    var inBore=false;
    var path=vec3f(1.);
    var sum=vec3f(0.);
    let fast=STEPS<=16u;
    for(var i=0u;i<10u;i++){
        let h=scene(o,d,fast && (inWall || inBore));
        if i==0u {*guide=vec4f(h.n,h.t);}
        if h.id==0u {
            if PASS_ID!=2u {sum+=path*studio(o,d);}
            break;
        }
        let p=o+d*h.t;
        let n=select(h.n,-h.n,dot(d,h.n)>0.);
        if inBore {
            let gas=integrate(o,d,h.t,phase);
            if PASS_ID!=1u {sum+=path*gas.rgb;}
            path*=gas.a;
        }
        if inWall {path*=glass::glass_beer_lambert(vec3f(.44,.16,.081),h.t*.02);}
        if h.id==WALL {
            let eta=select(vec2f(1.,nq),vec2f(nq,1.),inWall);
            let sn=glass::glass_refract_dir(-d,n,eta.x,eta.y);
            if sn.valid_refract==0u {
                d=reflect(d,n);
            }else{
                if PASS_ID!=2u {sum+=path*sn.fresnel*studio(p,reflect(d,n));}
                path*=1.-sn.fresnel;
                d=sn.wt;
                inWall=!inWall;
                inBore=!inWall && length(p.yz)<.95;
            }
            o=p-n*select(.00016,-.00016,sn.valid_refract==0u);
            continue;
        }
        if h.id==PANEL {
            if PASS_ID==1u {break;}
            let rib=fract(p.x*1.33+.07*p.y);
            let relief=smoothstep(.05,.14,rib)*(1.-smoothstep(.84,1.,rib));
            let bolt=length(vec2f(rib-.49,fract(p.y*2.)-.5));
            let patina=.63+.34*field(p*2.1)+.29*field(p*48.);
            let steel=vec3f(.007,.017,.036)*(.19+.81*relief+.3*step(bolt,.085))*patina;
            let line=exp(-130.*abs(rib-.11));
            sum+=path*(vec3f(.027,.091,.134)*line+vec3f(.18,.035,.003)*exp(-p.y*p.y*.82)*patina);
            sum+=path*steel*(.28+1.3*exp(-abs(p.y)));
            break;
        }

        let theta=atan2(p.y,p.z+.000001);
        let axial=abs(n.x)<.4;
        let coord=select(length(p.yz),p.x,axial);
        let grain=field(vec3f(235.*coord,8.*theta,1.));
        let oxide=field(6.1*p);
        let base=select(select(vec3f(.56,.61,.67),vec3f(.86,.36,.155),h.id==COPPER),vec3f(.92,.63,.213),h.id==BRASS);
        var metal=select(base*(.35+.31*oxide+.35*grain),vec3f(.012,.013,.015),h.id==SEAL);
        // Diamond tool marks and recessed witness band on the union nut.
        let x=abs(p.x);
        if h.id==COPPER && axial && x>2.321 && x<2.51 {
            let ridge=abs(fract(theta*47.11+21.*x)-.5);
            let cut=abs(fract(theta*47.11-21.*x)-.5);
            metal*=.45+.65*smoothstep(.025,.17,min(cut,ridge));
        }
        if h.id==STEEL && abs(p.y)>1.22 {
            let score=abs(fract(p.x*8.3)-.5);
            metal*=.52+.36*smoothstep(.018,.048,score);
        }
        let rough=select(.041+.082*oxide,.34,h.id==SEAL);
        let normal=normalize(n+vec3f(.06*(grain-.5),.008*sin(32.*theta),0.));
        let r=reflect(d,normal);
        let key=normalize(vec3f(-.4,.87,.64));
        // Approximate the extended bore emitter with a line quadrature
        // on the hot side of the swirl. Keep its radiance tied to burn().
        let axialPos=clamp(p.x,-1.82,1.82);
        let sourcePoint=vec3f(axialPos,.21*cos(theta),.21*sin(theta));
        let glow=vec3f(.81,.149,.028)+.36*(
            burn(sourcePoint).rgb+burn(sourcePoint+vec3f(.31,.11,-.08)).rgb
            +burn(sourcePoint-vec3f(.31,.07,.09)).rgb);
        let toFire=vec3f(clamp(p.x,-1.85,1.85),0.,0.)-p;
        let l=normalize(toFire);
        let falloff=1./(.45+dot(toFire,toFire));
        let cosine=saturate(dot(normal,l));
        let g=pow(saturate(dot(r,l)),4.);
        let access=.32+.68*smoothstep(1.02,1.24,length(p.yz));
        let tungsten=(.46*cosine+.48*g)*glow*falloff;
        let cavity=select(.43+.57*smoothstep(1.11,1.26,length(p.yz)),1.,abs(p.x)<2.34 || abs(p.y)>1.3);
        let direct=vec3f(.076,.138,.213)*(.093+.907*saturate(dot(normal,key)))*access*cavity;
        if PASS_ID!=1u {sum+=path*metal*(tungsten+direct);}
        if i==0u && PASS_ID!=2u {
            let rim=pow(1.-saturate(dot(-d,normal)),5.);
            sum+=path*mix(metal,vec3f(1.),rim)*studio(p,r)*access*.42*cavity;
        }
        if fast {
            if PASS_ID!=2u {sum+=path*metal*studio(p,r)*access*.39*cavity;}
            break;
        }
        if i>=4u {
            if rnd(s)>.68 {break;}
            path/=.68;
        }
        let diffuse=rnd(s)<.09;
        let v=scatter(normal,s);
        d=select(normalize(r+rough*v),v,diffuse);
        o=p+normal*.00024;
        path*=metal*.49;
    }
    return sum;
}

@compute @workgroup_size(8,8)
fn trace(@builtin(global_invocation_id) gid:vec3u) {
    let size=textureDimensions(Hdr);
    if any(gid.xy>=size) {return;}
    let eye=vec3f(3.82,2.57,9.87);
    let fwd=normalize(-eye);
    let right=normalize(cross(fwd,vec3f(-.151,1.,0.)));
    let up=cross(right,fwd);
    let k=gid.y*size.x+gid.x;
    // Progressive passes accumulate at a locked pose only. A live
    // frame never reuses the previous camera's samples.
    var acc=vec4f(0.);
    if STEPS>16u {acc=Accum[k];}
    var c=acc.rgb;
    var guide=vec4f(0.);
    for(var j=0u;j<SAMPLES;j++){
        let sampleID=u32(acc.w)+j;
        var s=gid.x*17881u+gid.y*32987u+sampleID*1324657u;
        let shift=vec2f(rnd(&s),rnd(&s));
        let diagonal=select(-1.,1.,(gid.x+gid.y)%2u==0u);
        let offset=select(shift,.5+vec2f(.27,.23*diagonal)*(2.*f32(j)-1.),STEPS<=16u);
        let ndc=(vec2f(gid.xy)+offset-.5*vec2f(size))*2./f32(size.y);
        let d=normalize(6.*fwd+right*ndc.x-up*ndc.y);
        let lambda=380.+400.*fract((f32(j)+.5)/f32(SAMPLES)+.6180339*acc.w);
        let eta=glass::glass_cauchy_ior(1.45846,67.82,lambda);
        // One stratum per camera tap also in Fast. The two 12-step
        // marches interleave at 1/24 chord intervals.
        // Every 3 by 3 footprint sees every longitudinal stratum exactly once.
        let phaseShift=(.5+f32(gid.x%3u+3u*((gid.y+gid.x)%3u)))/9.;
        let phase=(f32(j)+select(rnd(&s),phaseShift,STEPS<=16u))/f32(SAMPLES);
        let value=ray(eye,d,eta,phase,&s,&guide);
        c+=value;
    }
    let count=acc.w+f32(SAMPLES);
    if STEPS>16u {Accum[k]=vec4f(c,count);}
    textureStore(Hdr,vec2i(gid.xy),vec4f(c/count,1.));
    textureStore(DepthNormal,vec2i(gid.xy),guide);
}

@vertex fn screen(@builtin(vertex_index) k:u32)->@builtin(position) vec4f {
    let uv=vec2f(f32((k<<1u)&2u),f32(k&2u));
    return vec4f(uv*2.-1.,0.,1.);
}
@fragment fn develop(@builtin(position) xy:vec4f)->@location(0) vec4f {
    let size=vec2f(textureDimensions(Src));
    let k=vec2i(xy.xy);
    let center=textureLoad(Src,k,0).rgb;
    let geom=textureLoad(Surface,k,0);
    var total=center;
    var mass=1.;
    // Reject neighbors across the quartz rim or a turned shoulder.
    // Keep isolated subpixel sparks: their optical depth is continuous.
    for(var y=-1;y<=1;y++){
        for(var x=-1;x<=1;x++){
            if x==0 && y==0 {continue;}
            let q=clamp(k+vec2i(x,y),vec2i(0),vec2i(size)-1);
            let neighbor=textureLoad(Src,q,0).rgb;
            let surf=textureLoad(Surface,q,0);
            let delta=abs(neighbor-center)/(vec3f(.18)+min(center,neighbor));
            // The low-step fire produces larger differences than polished metal.
            // Treat those as sampling error except on the white sparks.
            let resolveFire=STEPS<=16u && center.r>center.b*1.6 && center.g<1.4;
            let photometric=select(1.4,.008,resolveFire);
            let wt=exp(-photometric*dot(delta,delta)-18.*abs(geom.a-surf.a))*smoothstep(.96,1.,dot(geom.xyz,surf.xyz));
            total+=wt*neighbor;
            mass+=wt;
        }
    }
    let c=max(total/mass,vec3f(0.));
    let unit=xy.xy/size-.5;
    let v=c*(1.-.75*dot(unit,unit));
    let mapped=v*(2.51*v+.03)/(v*(2.43*v+.59)+.14);
    return vec4f(saturate(mapped),1.);
}
