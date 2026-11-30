fn power_two(a:f32,b:f32)->f32 {return a*a/max(1e-25,a*a+b*b);}
fn lamp_choice(p:vec3f)->f32 {
    let q=p-vec3f(SHRINE.x-.032,shrine_floor()+.80,SHRINE.z+.062);
    return clamp(.55/(.60+dot(q,q)),.015,.75);
}
fn sky_density(w:vec3f)->f32 {return select(0.0,(1+2*w.y)/(4*PI),w.y>=0);}
fn lamp_density(facet:Patch,tri:u32,delta:vec3f)->f32 {
    let a=facet.p[tri+1u].xyz-facet.p[0].xyz;let b=facet.p[tri+2u].xyz-facet.p[0].xyz;
    let A=.5*abs(dot(cross(a,b),normalize(delta)));
    return dot(delta,delta)/max(256*A,1e-16);
}
struct Illumination { direction:vec3f, limit:f32, value:vec3f, pdf:f32 }
fn sample_light(p:vec3f,choice:f32,xi:vec2f)->Illumination {
    let prob=lamp_choice(p);
    if choice<prob {
        let it=min(255u,u32(choice/prob*256));let mesh=Patches[FIRE_START+it/2u];let tri=it&1u;
        let w=sqrt(xi.x);let b=vec3f(1-w,w*(1-xi.y),w*xi.y);
        let l=mesh.p[0].xyz*b.x+mesh.p[tri+1u].xyz*b.y+mesh.p[tri+2u].xyz*b.z-p;
        let uv=unpack_uv(mesh.p[0].w)*b.x+unpack_uv(mesh.p[tri+1u].w)*b.y+unpack_uv(mesh.p[tri+2u].w)*b.z;
        return Illumination(normalize(l),length(l)-.0015,flame(uv),prob*lamp_density(mesh,tri,l));
    }
    let mu=(sqrt(1+8*xi.x)-1)*.5;let radial=sqrt(1-mu*mu);let az=TURN*xi.y;
    let wi=vec3f(cos(az)*radial,mu,sin(az)*radial);
    return Illumination(wi,80,incoming_sky(p,wi),(1-prob)*sky_density(wi));
}
fn trace_radiance(start:vec3f,wi:vec3f,idx:u32,key:u32,camera:bool,underwater:bool,
        pixel_angle:f32,albedo:ptr<function,vec3f>,guide:ptr<function,vec4f>)->vec3f {
    var o=start;var d=wi;
    var L=vec3f(0);var weight=vec3f(1);var water=underwater;var prev_pdf=0.0;var prev=o;
    var footprint=0.0;
    for(var b=0u;b<6u;b++){
        let h=intersect(o,d,80,false);
        if h.id==0xffffffffu {
            if b==0u && camera {L=env_radiance(o,d);}else{
                var mis=1.0;if prev_pdf>0 {mis=power_two(prev_pdf,(1-lamp_choice(prev))*sky_density(d));}
                L+=weight*incoming_sky(prev,d)*mis;
            }
            break;
        }
        let p=o+d*h.t;let view=-d;let facet=Patches[h.id];let tag=facet.n[0].w;let m=mat_id(tag);
        let front=dot(h.n,view)>=0;let eco=Habitat[eco_index(p.xz)];
        footprint+=h.t*pixel_angle;
        var a=material_at(m,p,h.n,h.uv,u32(tag)/16u,eco,front,footprint,view);
        var n=mapped_normal(a,h.n,facet.p[1].xyz-facet.p[0].xyz,view);
        if m==WATER {let w=creek_wave(p.xz);n=normalize(vec3f(-w.y,1,-w.z))*select(1.0,-1.0,water);}
        if water {weight*=tannin_transmittance(h.t);}
        if b==0u && camera {
            *albedo=clamp(a.albedo,vec3f(.025),vec3f(1));*guide=vec4f(n,h.t);
            L=mist_color(p,d,h.t,vec3f(0));weight*=exp(-max(0.0,h.t-3.4)*.024);
        }
        if m==FIRE {
            if b==0u && !camera {break;}
            var mis=1.0;if prev_pdf>0 {mis=power_two(prev_pdf,lamp_choice(prev)*lamp_density(facet,h.tri,p-prev));}
            L+=weight*flame(h.uv)*mis;break;
        }
        let dim=4u+b*7u;let u=sobol(idx,dim+3u,key);
        let xi=vec2f(sobol(idx,dim+4u,key),sobol(idx,dim+5u,key));
        let sheet=thin(m);let rho=tissue(a);
        let surf=botanical_slab(a,n,front,view);
        var spec=0.0;
        if m==STONE || m==CARVED || m==BRONZE {spec=1-dielectric_film(n,view,reflect(-view,n),a.roughness,.021,1-a.roughness).x;}
        var foam=0.0;if m==WATER {foam=creek_foam(p);spec=water_fresnel(dot(n,view)*select(1.0,-1.0,water));}
        let local=sample_light(p,sobol(idx,dim,key),vec2f(sobol(idx,dim+1u,key),sobol(idx,dim+2u,key)));
        let mu=dot(n,local.direction);let cosine=max(mu,0)/PI;
        var f=rho*((1-spec)*cosine);var pdf=(1-spec)*cosine;
        if sheet {f=lateral_slab(surf,view,local.direction,a.thickness);pdf=slab_pdf(surf,view,local.direction);}
        if m==WATER {f=vec3f(.73,.76,.69)*foam*cosine;pdf=foam*cosine;}
        let offset=.00075;
        if max(f.x,max(f.y,f.z))>.000001 && intersect(p+select(-h.n,h.n,dot(h.n,local.direction)>0)*offset,local.direction,local.limit,true).id==0xffffffffu {
            L+=weight*f*local.value*(power_two(local.pdf,pdf)/max(local.pdf,1e-12));
        }
        prev=p;prev_pdf=0;
        if sheet {
            let bs=sample_lateral_slab(surf,view,a.thickness,u,xi);
            if bs.pdf<=0 {break;}d=bs.wi;weight*=bs.throughput_mul;prev_pdf=bs.pdf;
        } else if m==WATER {
            if u<foam {d=cosine_ray(n,xi);weight*=vec3f(.73,.76,.69);prev_pdf=foam*max(0.0,dot(n,d))/PI;}
            else if u<foam+(1-foam)*spec {d=reflect(-view,n);}
            else {let trans=refract(-view,n,select(1.0/1.333,1.333,water));
                if dot(trans,trans)<.1 {d=reflect(-view,n);}else{d=trans;water=!water;}}
        } else if u<spec {d=reflect(-view,n);}
        else {d=cosine_ray(n,xi);weight*=rho;prev_pdf=(1-spec)*max(0.0,dot(n,d))/PI;}
        o=p+select(-h.n,h.n,dot(h.n,d)>0)*offset;
        let survive=clamp(max(weight.x,max(weight.y,weight.z)),select(.13,.40,b==0u),.96);
        if sobol(idx,dim+6u,key)>=survive {break;}weight/=survive;
    }
    return L;
}
