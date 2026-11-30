{{CANOPY}}
{{SITE}}
{{GEOMETRY}}
{{LAYERS}}
{{FOLIAGE}}
{{OPTICS}}
struct Node { lo:vec3f, id:u32, hi:vec3f, pad:u32 }
@group(1) @binding(0) var<storage,read> Patches:array<Patch>;
@group(1) @binding(1) var<storage,read> Nodes:array<Node>;
@group(1) @binding(2) var<storage,read> Habitat:array<EcoCell>;
struct RayHit { t:f32, id:u32, uv:vec2f, n:vec3f }
fn box_near(n:Node,o:vec3f,inv:vec3f)->f32 {
    let t0=(n.lo-o)*inv; let t1=(n.hi-o)*inv; let a=min(t0,t1); let b=max(t0,t1);
    let near=max(0.00012,max(a.x,max(a.y,a.z)));
    return select(1.0e8,near,min(b.x,min(b.y,b.z))>=near && n.lo.x<=n.hi.x);
}
fn intersect(o:vec3f,d:vec3f,limit:f32,any_hit:bool)->RayHit {
    var hit=RayHit(limit,0xffffffffu,vec2f(0),vec3f(0));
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
                hit=RayHit(t,id,uv,safeunit(p.n[0].xyz*b.x+p.n[j].xyz*u+p.n[k].xyz*v));
                if any_hit {return hit;}
            }
        }
        if top==0u {break;} top--; i=todo[top];
    }
    return hit;
}
fn disk(uv:vec2f)->vec2f {return sqrt(uv.x)*vec2f(cos(TURN*uv.y),sin(TURN*uv.y));}
fn cosine_ray(n:vec3f,uv:vec2f)->vec3f {return leaf_basis(n)*vec3f(disk(uv),sqrt(1-uv.x));}
fn march_path(px:vec2u,idx:u32,guide:ptr<function,vec4f>)->vec3f {
    let seed=hash_u(px.x+px.y*frame.size.x)^hash_u(idx+131u);
    let scramble=hash_u(px.x+px.y*frame.size.x);
    let sub=fract(vec2f(rnd(scramble),rnd(scramble+1u))+f32(idx)*vec2f(0.754877666,0.569840296)); let dir=loft_ray(vec2f(px)+sub);
    let forward=loft_ray(vec2f(frame.size.xy)*0.5); let right=normalize(cross(forward,vec3f(0,1,0))); let up=cross(right,forward);
    let aperture=disk(vec2f(rnd(seed+37u),rnd(seed+38u)))*0.037;
    var o=frame.eye.xyz+right*aperture.x+up*aperture.y;
    var d=normalize(frame.eye.xyz+dir*(5.20/dot(dir,forward))-o);
    var radiance=vec3f(0); var weight=vec3f(1); var submerged=false;
    for(var b=0u;b<6u;b++){
        let h=intersect(o,d,100.0,false);
        if h.id==0xffffffffu { var env=env_radiance(o,d);
            if b>0u {
                // Only open directions above the outer canopy see the sky.
                let gap=canopy_gap(d.y,sky_lai(o,d),0.85);
                env=select(vec3f(0.010,0.014,0.007),env*gap,d.y>0);
            }
            radiance+=weight*env; break; }
        let p=o+d*h.t; let view=-d; let tag=Patches[h.id].n[0].w; let m=mat_id(tag); let id=floor(tag/16);
        let raw=surface_normal(m,p,h.n,h.uv,id); let front=dot(raw,view)>=0; let n=select(-raw,raw,front);
        if submerged {weight*=exp(-h.t*vec3f(0.68,0.43,0.32));}
        let eco=Habitat[eco_index(p.xz)]; var rho=base_color(m,p,n,h.uv,id,eco);
        if b==0u {*guide=vec4f(clamp(rho,vec3f(0.018),vec3f(1)),h.t);radiance+=mist_color(p,d,h.t,vec3f(0)); weight*=exp(-max(0.0,h.t-3.4)*0.035);}
        if m==FIRE {radiance+=weight*rho; break;}
        let s=seed+b*29u+104u; let rotation=scramble+b*171u; let xi=fract(vec2f(rnd(rotation+5u),rnd(rotation+6u))+f32(idx)*vec2f(0.8191725,0.6710436)); let lobe=fract(rnd(rotation+7u)+f32(idx)*0.618034);
        let light=normalize(OPENING+0.33*leaf_basis(OPENING)*vec3f(disk(vec2f(rnd(s+7u),rnd(s+8u))),0));
        let intensity=canopy_sky(light,ZENITH)*canopy_gap(light.y,sky_lai(p,light),0.76)*0.66;
        let offsets=0.00065; let nd=dot(n,light);
        let illuminated=(nd>0 || thin(m)) && intersect(p+select(-n,n,nd>=0)*offsets,light,45.0,true).id==0xffffffffu;
        if m==MOSS {rho=porous_velvet(rho,0.22*eco.hydro.y,0.095,0.65,n,view,light);}
        if thin(m) {
            var surf=slab_at(m,rho,n,view,h.uv,front);
            // Three stratified wavelength packets share each geometric ray. Integrate
            // the within-band extinction before RGB reconstruction at the film.
            let lambda=vec3f(590,500,420)+vec3f(82,85,74)*fract(rnd(seed+57u)+vec3f(0,0.333333,0.666667));
            let red=exp(-0.5*(((lambda-662.0)/24.0)*((lambda-662.0)/24.0)));
            let blue=exp(-0.5*(((lambda-443.0)/28.0)*((lambda-443.0)/28.0)));
            let k=vec3f(0.93)+4.5*red+6.2*blue;
            let mm=0.077+0.075*(1-h.uv.y)+0.26*exp(-abs(h.uv.x-0.5)*86);
            surf.tau_d=min(vec3f(1)-surf.rho_d,surf.tau_d*exp((vec3f(4.2,1.35,6.8)-k)*mm));

            if illuminated {radiance+=weight*slab_direct(surf,view,light,intensity);}
            let bs=sample_slab_bsdf(surf,view,lobe,xi);
            if bs.pdf<=0 {break;} weight*=bs.throughput_mul; d=bs.wi;
        } else {
            let film=select(0.0,select(0.58,1.0,m==WATER),m==STONE || m==WATER || m==CARVED);
            let fr=film*(0.02+0.98*pow(1-saturate(dot(n,view)),5.0));
            if illuminated {radiance+=weight*rho*(1-fr)*saturate(nd)*intensity/PI;}
            if lobe<fr {
                let rough=select(0.23,0.075,m==WATER); let basis=leaf_basis(n);
                d=basis*reflect(transpose(basis)*(-view),leaf_sample_vndf(transpose(basis)*view,rough,xi));
                if dot(d,n)<=0 {break;}
            } else if m==WATER {
                let foam=whitewater(p);
                if rnd(s+12u)<foam {d=cosine_ray(n,xi); weight*=vec3f(0.72,0.78,0.70);}
                else {
                    let transmitted=refract(-view,n,select(1.0/1.333,1.333,submerged));
                    if dot(transmitted,transmitted)<0.1 {d=reflect(-view,n);}
                    else {d=transmitted;submerged=!submerged;}
                }
            } else {d=cosine_ray(n,xi); weight*=rho;}
        }
        o=p+select(-n,n,dot(n,d)>0)*offsets;
        {
            let survival=clamp(max(weight.x,max(weight.y,weight.z)),select(0.14,0.32,b==0u),0.90);
            if rnd(s+9u)>=survival {break;} weight/=survival;
        }
    }
    return radiance;
}
