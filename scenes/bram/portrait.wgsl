//@import "../../stdlib/core/frame_uniform.wgsl" as sys
@group(1) @binding(0) var<storage,read> Body:array<vec4f>;
@group(1) @binding(1) var<storage,read> Rest:array<vec4f>;
@group(1) @binding(2) var<storage,read> Faces:array<f32>;
@group(1) @binding(3) var<storage,read> Stars:array<f32>;
@group(1) @binding(4) var<storage,read> Ring:array<vec2f>;
@group(1) @binding(5) var<storage,read> Normals:array<vec4f>;
@group(1) @binding(6) var<storage,read> Motion:array<vec4f>;
@group(1) @binding(7) var<storage,read> Groom:array<vec4f>;
@group(1) @binding(8) var<storage,read> Lens:array<vec4f>;
@group(2) @binding(0) var<storage,read_write> OutNormals:array<vec4f>;
@group(3) @binding(0) var Light:texture_depth_2d;
const PI=3.14159265;
const KEY=vec3f(-.766,.513,.387);
const UP=vec3f(0,1,0);
fn unit(p:vec3f)->vec3f {return p*inverseSqrt(max(dot(p,p),1e-14));}
fn hash(x:f32)->f32{
    var i=bitcast<u32>(x)*747796405u+2891336453u;
    i=((i>>((i>>28u)+4u))^i)*277803737u;
    return f32((i>>22u)^i)/4294967296.;
}
@compute @workgroup_size(64) fn normals(@builtin(global_invocation_id) id:vec3u) {
    let i=id.x;
    if i>=18439u{return;}
    let p=Body[i].xyz;
    var sum=vec3f(0);
    var lap=vec3f(0);
    for(var j=u32(Stars[i]);j<u32(Stars[i+1u]);j++){
        let ij=vec2u(Ring[j]);
        let a=Body[ij.x].xyz-p;
        let b=Body[ij.y].xyz-p;
        sum+=unit(cross(a,b));
        lap+=unit(a);
    }
    let n=unit(sum);
    OutNormals[i]=vec4f(n,clamp(1.-dot(lap,n)*.28,.28,1.));
}
struct Point{p:vec3f,n:vec3f,local:vec3f,mat:f32,ao:f32,correction:f32}
fn joint(p:vec4f,id:u32)->vec3f{
    let k=u32(clamp(round(sys::frame.eye.w*30.),0.,95.))*588u+206u+id*3u;
    return vec3f(dot(Motion[k],p),dot(Motion[k+1u],p),dot(Motion[k+2u],p));
}
fn grid(i:u32,w:u32,h:u32)->vec2f{
    let k=i/6u;
    let off=array(vec2u(0,0),vec2u(1,0),vec2u(1,1),vec2u(0,0),vec2u(1,1),vec2u(0,1))[i%6u];
    return vec2f(vec2u(k%w,k/w)+off)/vec2f(f32(w),f32(h));
}
fn point(i:u32)->Point{
    if i<110622u {
        let j=u32(Faces[i]);
        let q=Rest[j*6u].xyz;
        let n=Normals[j];
        // LOD1 fills each palpebral opening with triangles between the two lids.
        // Remove the bridge only, leaving both moving eyelid rims to occlude the globe.
        if q.y>161. && q.y<164. && q.z>10. {
            let k=i-i%3u;
            let a=Rest[u32(Faces[k])*6u].xyz;
            let b=Rest[u32(Faces[k+1u])*6u].xyz;
            let c=Rest[u32(Faces[k+2u])*6u].xyz;
            let m=(a+b+c)/3.;
            if abs(abs(m.x)-3.17)<1.45 && abs(m.y-162.29)<.44 && m.z>11. &&
               max(max(a.y,b.y),c.y)-min(min(a.y,b.y),c.y)>.18 {
                return Point(vec3f(0),UP,q,0.,1.,0.);
            }
        }
        let coat=1.-smoothstep(143.,148.,q.y);
        let sleeve=1.-smoothstep(42.,48.,abs(q.x));
        let fold=.23*sin(q.y*2.2+q.x*.48+sin(q.z));
        return Point(Body[j].xyz+n.xyz*coat*sleeve*(1.35+fold),n.xyz,q,0.,n.w,Body[j].w);
    }
    if i<116766u {
        let j=i-110622u;
        let uv=grid(j%3072u,32u,16u);
        let a=2.*PI*uv.x;
        let b=PI*(uv.y-.5);
        let n=vec3f(sin(a)*cos(b),sin(b),cos(a)*cos(b));
        let center=vec3f(select(-3.21,3.21,j>=3072u),162.26,10.56);
        return Point(joint(vec4f(center+1.47*n,1.),113u),joint(vec4f(n,0.),113u),n,1.,1.,0.);
    }
    if i<548766u {
        let k=i-116766u;
        let h=k/12u;
        let info=Groom[h];
        let f=u32(info.x)*3u;
        let tri=vec3u(u32(Faces[f]),u32(Faces[f+1u]),u32(Faces[f+2u]));
        var p=vec3f(0); var n=p; var rest=p;
        let w=vec3f(1.-info.y-info.z,info.yz);
        for(var a=0u;a<3u;a++){
            p+=Body[tri[a]].xyz*w[a];
            n+=Normals[tri[a]].xyz*w[a];
            rest+=Rest[6u*tri[a]].xyz*w[a];
        }
        n=unit(n);
        let uv=grid(k%12u,1u,2u);
        let t=uv.y;
        let u=hash(f32(h)+.5);
        let v=hash(f32(h)+97.2);
        let side=sign(rest.x);
        let tuft=sin(rest.x*2.5+rest.y*.58+sin(rest.z*3.1));
        var dir=vec3f(-.22*side+.15*tuft,-1.,.15+.15*tuft);
        var len=(2.4+v*2.5)*(1.1-.052*abs(rest.x));
        var width=.036;
        if info.w==1. {dir=vec3f(.42+.25*tuft,.11+.27*tuft,-1.);len=2.8+u*1.6;width=.077;}
        if info.w==3. {dir=vec3f(side*.78,-.84,.26);len=.72+u*.75;}
        if info.w==4. {dir=vec3f(side,-.05,.1);len=.38+u*.26;width=.027;}
        dir=unit(dir+(v-.5)*vec3f(.75,.19,.58));
        let wand=unit(cross(dir,vec3f(.12,.05,1.)));
        let curl=(v-.5)*.36*t*t+.29*sin(7.*u+6.*t)*t;
        let strand=p+n*(.022+(1.48-t)*t*1.24)+len*dir*t+wand*(curl+(2.*uv.x-1.)*width*(1.-.92*t));
        return Point(strand,n,vec3f(u,v,t),2.,.55+t*.45,0.);
    }
    if i<560286u {
        let uv=grid(i-548766u,96u,20u);
        let a=uv.x*PI*2.;
        let b=uv.y*PI*2.;
        let side=vec3f(sin(a),0,cos(a));
        let n=side*cos(b)+UP*sin(b);
        let center=vec3f(0,145.-2.*cos(a)+sin(a*3.),1.5)+side*9.3;
        return Point(center+n*vec3f(2.15,3.7,2.15),n,vec3f(uv,0),3.,1.,0.);
    }
    let uv=grid(i-560286u,32u,1u);
    let n=vec3f(cos(uv.x*PI*2.),sin(uv.x*PI*2.),0.);
    return Point(vec3f(-32,110.99,uv.y*84.-60.)+n*3.,n,vec3f(uv,0),4.,1.,0.);
}
fn light_clip(p:vec3f)->vec4f{
    let r=unit(cross(UP,KEY));
    let d=p-vec3f(0,146,8);
    return vec4f(dot(d,r)/49.,dot(d,cross(KEY,r))/49.,.5-dot(d,KEY)/180.,1.);
}
@vertex fn sun(@builtin(vertex_index) i:u32)->@builtin(position) vec4f{return light_clip(point(i).p);}
@fragment fn depth(){}
struct Frag {
    @builtin(position) clip:vec4f,
    @location(0) p:vec3f,
    @location(1) n:vec3f,
    @location(2) q:vec3f,
    @location(3) props:vec3f,
    @location(4) view:vec3f,
}
@vertex fn camera(@builtin(vertex_index) i:u32)->Frag{
    let a=point(i);
    let lens=Lens[0];
    let heave=.009*sin(sys::frame.eye.w*2.3);
    let back=vec3f(sin(lens.x+heave),.04+heave*.36,cos(lens.x+heave));
    let right=unit(cross(UP,back));
    let d=a.p-vec3f(0,lens.y,6);
    let aspect=f32(sys::frame.size.x)/f32(sys::frame.size.y);
    let z=dot(back,d);
    let clip=vec4f(dot(right,d)/(aspect*lens.z),dot(cross(back,right),d)/lens.z,.5-z/200.,1.);
    return Frag(clip,a.p,a.n,a.local,vec3f(a.mat,a.ao,a.correction),back);
}
fn visibility(p:vec3f)->f32{
    let s=light_clip(p);
    let uv=(.5+s.xy*vec2f(.5,-.5))*1536.;
    var lit=0.;
    for(var i=-2;i<=2;i++){
        for(var j=-2;j<=2;j++){
            let pixel=clamp(vec2i(uv)+vec2i(i,j),vec2i(0),vec2i(1535));
            lit+=smoothstep(-.0015,.0003,textureLoad(Light,pixel,0)-s.z);
        }
    }
    return lit/25.;
}
@fragment fn surface(a:Frag)->@location(0) vec4f{
    let n=unit(a.n);let v=unit(a.view);let q=a.q;
    let fog=visibility(a.p+n*.095);
    let halfv=unit(KEY+v);
    let key=max(0.,(dot(n,KEY)+.29)/1.29);
    let fres=pow(1.-clamp(dot(n,v),0.,1.),3.);
    let sparkle=hash(floor(q.x*35.)+1931.*floor(q.y*35.));
    let x=abs(q.x);
    var albedo=vec3f(.43,.175,.097);
    let flush=exp(-.24*(q.y-159.)*(q.y-159.))*step(10.,q.z);
    albedo*=mix(vec3f(1),vec3f(1.12,.72,.65),flush);
    let spot=hash(floor(q.x*12.)+1271.*floor(q.y*13.));
    albedo*=.86+.18*spot;
    let hairline=166.8+.4*x-1.35*max(10.-q.z,0.);
    let scalp=smoothstep(hairline-.6,hairline+.6,q.y)*smoothstep(154.,155.,q.y);
    let jaw=(1.-smoothstep(153.7+.58*x,155.+.56*x,q.y))*smoothstep(5.,7.,q.z)*smoothstep(149.,151.,q.y)
        *max(1.-smoothstep(152.,154.,q.y),smoothstep(2.5,3.9,x));
    albedo=mix(albedo,vec3f(.048,.018,.01),max(scalp,jaw*.95));
    var rough=30.;
    var wet=.13;
    let lid=length((vec2f(x,q.y)-vec2f(3.2,162.5))*vec2f(.7,1.));
    let lips=length((vec2f(x,q.y)-vec2f(0,155.55))*vec2f(.27,1.));
    albedo*=1.-.44*(1.-smoothstep(.5,2.3,lid))*step(9.,q.z);
    albedo=mix(albedo,vec3f(.42,.109,.082),step(12.,q.z)*(1.-smoothstep(.54,1.12,lips)));
    albedo*=.94+.12*sparkle;
    if a.props.x<.5 && q.y<149. && abs(q.x)<48. {
        let weave=sin(q.y*45.+q.x*12.)*sin(q.x*39.);
        albedo=vec3f(.024,.057,.075)*(.91+.09*weave+.11*sin(q.x*2.+q.y));
        if abs(q.x)<.42 || abs(q.y-144.)<.16 {albedo=vec3f(.63,.26,.049);}
        wet=.04;
    }
    if abs(a.props.x-1.)<.1{
        let iris=length(q.xy-vec2f(.04-.095*smoothstep(.35,.55,sys::frame.eye.w),.045));
        albedo=mix(vec3f(.012,.056,.043),vec3f(.34,.27,.2),smoothstep(.36,.41,iris));
        albedo*=smoothstep(.14,.18,iris);
        wet=1.4;rough=180.;
    }
    if abs(a.props.x-2.)<.1{
        albedo=mix(vec3f(.023,.012,.008),vec3f(.129,.052,.024),q.x);
        if q.y>.93 {albedo=vec3f(.49,.38,.28);}
        wet=.06;
    }
    if abs(a.props.x-3.)<.1{
        albedo=vec3f(.28,.038,.012)*(.8+.23*sin(q.y*84.+sin(q.x*45.)));
        wet=.055;
    }
    if abs(a.props.x-4.)<.1{albedo=vec3f(.23,.087,.029)*(.8+.18*sin(q.x*200.+sin(q.y*40.)));}
    let cool=vec3f(.25,.39,.65)*(.54+.4*n.y);
    let bounce=vec3f(.11,.23,.19)*max(0.,-n.y)*(.8+.19*sin(a.p.x*.58+sys::frame.eye.w*2.));
    let rim=vec3f(1.,.53,.19)*max(0.,dot(n,unit(vec3f(.8,.5,-.45))))*fres;
    var c=albedo*(cool+bounce+fog*key*vec3f(2.2,1.48,.94))*a.props.y;
    c+=vec3f(1.,.83,.6)*pow(max(0.,dot(n,halfv)),rough)*wet*fog+rim*.45;
    if abs(a.props.x-1.)<.1 {
        c+=vec3f(.9,.8,.65)*(1.-smoothstep(.023,.06,length(q.xy-vec2f(-.112,.116))));
    }
    if Lens[0].w>0.5 {c=mix(vec3f(.035,.064,.11),vec3f(1.,.24,.025),min(1.,a.props.z*1.5))*(.43+key);}
    return vec4f(c,1.);
}
