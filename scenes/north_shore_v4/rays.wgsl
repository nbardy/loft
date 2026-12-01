struct Hit { t:f32, id:u32, uv:vec2f, n:vec3f, face:vec3f }
fn box_entry(b:Node,o:vec3f,inv:vec3f)->f32 {
    let t0=(b.lo-o)*inv;let t1=(b.hi-o)*inv;let lo=min(t0,t1);let hi=max(t0,t1);
    let t=max(.0001,max(lo.x,max(lo.y,lo.z)));
    return select(1e10,t,t<=min(hi.x,min(hi.y,hi.z)) && b.lo.x<=b.hi.x);
}
fn triangle(o:vec3f,d:vec3f,p:vec3f,e:vec3f,f:vec3f,limit:f32)->vec3f {
    let h=cross(d,f);let det=dot(e,h);
    if abs(det)<1e-11 {return vec3f(-1);}
    let s=o-p;let u=dot(s,h)/det;let q=cross(s,e);let v=dot(d,q)/det;let t=dot(f,q)/det;
    if u<0. || v<0. || u+v>1. || t<.00012 || t>=limit {return vec3f(-1);}
    return vec3f(t,u,v);
}
fn scene_hit(o:vec3f,d:vec3f,limit:f32,shadow:bool)->Hit {
    var hit=Hit(limit,EMPTY,vec2f(0),UP,UP);
    let inv=1./select(vec3f(1e-10),d,abs(d)>vec3f(1e-10));
    var stack:array<u32,24>;var top=0u;var i=1u;
    loop {
        let node=Nodes[i];
        if node.link!=0u {
            let child=node.link;let a=box_entry(Nodes[child],o,inv);let b=box_entry(Nodes[child+1u],o,inv);
            if min(a,b)<hit.t {
                if max(a,b)<hit.t {stack[top]=child+u32(a<=b);top++;}
                i=child+u32(b<a);continue;
            }
        }else{
            let id=node.id;let p=Patches[id];let tag=p.n[0].w;
            if id<MACRO {
                for(var j=1u;j<=2u;j++){
                    let e=p.p[j].xyz-p.p[0].xyz;let f=p.p[j+1u].xyz-p.p[0].xyz;
                    let b=triangle(o,d,p.p[0].xyz,e,f,hit.t);if b.x<0. {continue;}
                    let w=1.-b.y-b.z;
                    let uv=w*unpack_uv(p.p[0].w)+b.y*unpack_uv(p.p[j].w)+b.z*unpack_uv(p.p[j+1u].w);
                    if !covered(tag,uv) {continue;}
                    let n=safeunit(w*p.n[0].xyz+b.y*p.n[j].xyz+b.z*p.n[j+1u].xyz);
                    let face=safeunit(cross(e,f));hit=Hit(b.x,id,uv,n,select(-face,face,dot(n,face)>0.));
                    if shadow {return hit;}
                }
            }else{
                let basis=sprout_basis(p);let size=p.p[0].w;let offset=transpose(basis)*(o-p.p[0].xyz)/size;
                let dir=transpose(basis)*d/size;let base=(u32(tag)/16u%128u)*48u;
                for(var j=0u;j<48u;j+=3u){
                    let v=Prototypes[base+j];let s=Prototypes[base+j+1u];let t=Prototypes[base+j+2u];
                    let e=s.p.xyz-v.p.xyz;let f=t.p.xyz-v.p.xyz;
                    let b=triangle(offset,dir,v.p.xyz,e,f,hit.t);if b.x<0. {continue;}
                    let n=basis*v.n.xyz;let face=basis*safeunit(cross(e,f));
                    hit=Hit(b.x,id,vec2f(v.n.w,v.p.w*(1.-b.y-b.z)+s.p.w*b.y+t.p.w*b.z),n,select(-face,face,dot(n,face)>0.));
                    if shadow {return hit;}
                }
            }
        }
        if top==0u {break;} top--;i=stack[top];
    }
    return hit;
}
