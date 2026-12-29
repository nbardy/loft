struct Hit { t:f32,id:u32,uv:vec2f,n:vec3f,face:vec3f,material:u32,local:vec2f }
fn box_entry(b:Node,o:vec3f,inv:vec3f)->f32 {
    let a=(b.lo-o)*inv;let c=(b.hi-o)*inv;let lo=min(a,c);let hi=max(a,c);
    let t=max(.00008,max(lo.x,max(lo.y,lo.z)));
    return select(1e20,t,t<=min(hi.x,min(hi.y,hi.z)) && b.lo.x<=b.hi.x);
}
fn ray_inv(d:vec3f)->vec3f {return 1./select(vec3f(1e-15),d,abs(d)>vec3f(1e-15));}
fn quad_hit(p:Patch,o:vec3f,d:vec3f,id:u32,shadow:bool,hit:ptr<function,Hit>)->bool {
    let q=o-p.p[0].xyz;let e2=p.p[2].xyz-p.p[0].xyz;
    var found=false;
    for(var j=1u;j<=2u;j++){
        let e=p.p[j].xyz-p.p[0].xyz;let f=select(p.p[3].xyz-p.p[0].xyz,e2,j==1u);
        let h=cross(d,f);let det=dot(e,h);if abs(det)<1.e-14 {continue;}
        let u=dot(q,h)/det;let k=cross(q,e);let v=dot(d,k)/det;
        if u<0. || v<0. || u+v>1. {continue;}
        let t=dot(f,k)/det;if t<=.00008 || t>=(*hit).t {continue;}
        (*hit).id=id;(*hit).t=t;found=true;if shadow {return true;}
        let w=1.-u-v;
        // Local coordinates on the (0,2) diagonal differ from the material UV.
        (*hit).local=select(vec2f(u+v,v),vec2f(u,u+v),j==2u);
        (*hit).uv=w*unpack_uv(p.p[0].w)+u*unpack_uv(p.p[j].w)+v*unpack_uv(p.p[j+1u].w);
        let n=safeunit(w*p.n[0].xyz+u*p.n[j].xyz+v*p.n[j+1u].xyz);let face=safeunit(cross(e,f));
        (*hit).face=select(-face,face,dot(face,n)>=0.);(*hit).n=n;(*hit).material=mat_id(p.n[0].w);
    }
    return found;
}
fn instance_hit(id:u32,o:vec3f,d:vec3f,shadow:bool,hit:ptr<function,Hit>)->bool {
    let plant=Patches[id];let inverse=dual(basis(plant));let world_to_local=transpose(inverse);
    let local=world_to_local*(o-plant.p[0].xyz);let dir=world_to_local*d;let inv=ray_inv(dir);
    var i=CAPACITY*2u+1024u*prototype_index(plant)+1u;
    var stack:array<u32,11>;var top=0u;var found=false;
    loop {
        let b=Nodes[i];
        if b.link!=0u {
            let a=box_entry(Nodes[b.link],local,inv);let c=box_entry(Nodes[b.link+1u],local,inv);
            if min(a,c)<(*hit).t {
                if max(a,c)<(*hit).t {stack[top]=b.link+u32(a<=c);top++;}
                i=b.link+u32(c<a);continue;
            }
        }else if quad_hit(Leaves[b.id],local,dir,id,shadow,hit) {
            found=true;if shadow {return true;}
            (*hit).local=vec2f(Leaves[b.id].n[1].w,0.);
        }
        if top==0u {break;}top--;i=stack[top];
    }
    if found {(*hit).n=normalize(inverse*(*hit).n);(*hit).face=normalize(inverse*(*hit).face);}
    return found;
}
fn trace_forest(o:vec3f,d:vec3f,limit:f32,shadow:bool,through_water:bool)->Hit {
    var hit=Hit(limit,EMPTY,vec2f(0),UP,UP,0u,vec2f(0));let inv=ray_inv(d);
    var stack:array<u32,20>;var saved_t:array<f32,20>;var top=0u;var i=1u;
    loop {
        let node=Nodes[i];
        if node.link!=0u {
            let a=box_entry(Nodes[node.link],o,inv);let b=box_entry(Nodes[node.link+1u],o,inv);
            if min(a,b)<hit.t {
                if max(a,b)<hit.t {stack[top]=node.link+u32(a<=b);saved_t[top]=max(a,b);top++;}
                i=node.link+u32(b<a);continue;
            }
        }else if node.id<MACRO {
            // Baked light crosses the transparent stream. Skip only the interface
            // and its skirt, continuing the search for a solid blocker on either side.
            let water=node.id>=CHARTS[12].x && node.id<CHARTS[14].x;
            if !(through_water && water) && quad_hit(Patches[node.id],o,d,node.id,shadow,&hit) && shadow {return hit;}
        }else if node.id!=EMPTY {
            if instance_hit(node.id,o,d,shadow,&hit) && shadow {return hit;}
        }
        while top>0u && saved_t[top-1u]>=hit.t {top--;}
        if top==0u {break;}top--;i=stack[top];
    }
    return hit;
}
fn scene_hit(o:vec3f,d:vec3f,limit:f32,shadow:bool)->Hit {
    return trace_forest(o,d,limit,shadow,false);
}
