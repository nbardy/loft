struct Node { lo:vec3f, id:u32, hi:vec3f, pad:u32 }
struct RayHit { t:f32, id:u32, uv:vec2f, n:vec3f, tri:u32 }
fn box_near(n:Node,o:vec3f,inv:vec3f)->f32 {
    let t0=(n.lo-o)*inv; let t1=(n.hi-o)*inv; let a=min(t0,t1); let b=max(t0,t1);
    let near=max(0.00012,max(a.x,max(a.y,a.z)));
    return select(1.0e8,near,min(b.x,min(b.y,b.z))>=near && n.lo.x<=n.hi.x);
}
fn intersect(o:vec3f,d:vec3f,limit:f32,any_hit:bool)->RayHit {
    var hit=RayHit(limit,0xffffffffu,vec2f(0),vec3f(0),0u);
    let inv=1.0/select(vec3f(1e-10),d,abs(d)>vec3f(1e-10)); var todo:array<u32,18>;
    var top=0u; var i=1u;
    loop {
        if i<NPATCH {
            let a=2u*i; let b=a+1u;
            let x=box_near(Nodes[a],o,inv); let y=box_near(Nodes[b],o,inv);
            if min(x,y)<hit.t {
                if max(x,y)<hit.t {todo[top]=select(a,b,x<y); top++;}
                i=select(b,a,x<y); continue;
            }
        } else {
            let id=Nodes[i].id; let p=Patches[id];
            for(var tri=0u;tri<2u;tri++){
                let j=tri+1u; let k=j+1u;
                let e=p.p[j].xyz-p.p[0].xyz; let f=p.p[k].xyz-p.p[0].xyz;
                let h=cross(d,f); let det=dot(e,h);
                if abs(det)<1e-10 {continue;}
                let s=o-p.p[0].xyz; let u=dot(s,h)/det;
                if u<0 || u>1 {continue;}
                let q=cross(s,e); let v=dot(d,q)/det; let t=dot(f,q)/det;
                if v<0 || u+v>1 || t<0.00015 || t>=hit.t {continue;}
                let b=vec3f(1-u-v,u,v);
                let uv=unpack_uv(p.p[0].w)*b.x+unpack_uv(p.p[j].w)*u+unpack_uv(p.p[k].w)*v;
                let tag=p.n[0].w;
                if leaf_mask(mat_id(tag),uv,floor(tag/16))<0 {continue;}
                hit=RayHit(t,id,uv,safeunit(p.n[0].xyz*b.x+p.n[j].xyz*u+p.n[k].xyz*v),tri);
                if any_hit {return hit;}
            }
        }
        if top==0u {break;} top--; i=todo[top];
    }
    return hit;
}
fn disk(uv:vec2f)->vec2f {return sqrt(uv.x)*vec2f(cos(TURN*uv.y),sin(TURN*uv.y));}
fn cosine_ray(n:vec3f,uv:vec2f)->vec3f {return leaf_basis(n)*vec3f(disk(uv),sqrt(1-uv.x));}
