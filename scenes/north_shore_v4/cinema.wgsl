{{MATERIALS}}
{{SOBOL}}
{{CAMERA_STATE}}
@group(2) @binding(0) var<storage,read_write> Exposure:array<vec4f>;
@group(2) @binding(1) var<storage,read_write> AlbedoMoment:array<vec4f>;
@group(2) @binding(2) var<storage,read_write> NormalDepth:array<vec4f>;
@group(2) @binding(3) var<storage,read> ExposureCamera:array<FilmCamera>;
fn lens_disk(a:vec2f)->vec2f {return sqrt(a.x)*vec2f(cos(TURN*a.y),sin(TURN*a.y));}
fn trace(px:vec2u,index:u32,key:u32,crop:bool,albedo:ptr<function,vec3f>,normal:ptr<function,vec3f>)->vec3f {
    let size=vec2f(frame.size.xy);let full=select(size,vec2f(2560,1440),crop);
    let film=vec2f(px)+select(vec2f(0),vec2f(1008,129),crop)+vec2f(sobol(index,0u,key),sobol(index,1u,key));
    let rd=loft_ray((film-.5*full)*size.y/full.y+.5*size);let forward=loft_ray(.5*size);
    let right=normalize(cross(forward,UP));let lens=.012*lens_disk(vec2f(sobol(index,2u,key),sobol(index,3u,key)));
    var o=frame.eye.xyz+right*lens.x+cross(right,forward)*lens.y;
    var d=normalize(frame.eye.xyz+rd*(5.42/dot(forward,rd))-o);
    var L=vec3f(0);var weight=vec3f(1);var in_water=false;var bed_guide=false;
    for(var bounce=0u;bounce<5u;bounce++){
        let hit=scene_hit(o,d,85.,false);
        if hit.id==EMPTY {L+=weight*sky(d);break;}
        let p=o+d*hit.t;let v=-d;let m=mat_id(Patches[hit.id].n[0].w);
        let s=shade_material(hit.id,p,hit.n,hit.uv,v);
        if in_water {weight*=tannin_transmittance(hit.t);}
        if bounce==0u {
            *albedo=clamp(s.body+.24*s.through,vec3f(.01),vec3f(1));*normal=s.n;
            L=fog(p,vec3f(0),hit.t);weight*=exp(-.019*max(0.,hit.t-5.5));
        }
        if bed_guide && m!=WATER {
            *albedo=mix(*albedo,s.body,.86);*normal=normalize(.22*(*normal)+.78*s.n);bed_guide=false;
        }
        if m==FIRE {
            // The wick is explicitly sampled at opaque vertices. Camera rays
            // and delta reflection/transmission paths can also see emission.
            if bounce==0u || in_water {L+=weight*wick(hit.uv);}
            break;
        }
        let dim=4u+8u*bounce;let xi=vec2f(sobol(index,dim,key),sobol(index,dim+1u,key));
        let u=sobol(index,dim+2u,key);
        if m==WATER {
            let wave=creek_wave(p.xz);let outward=normalize(vec3f(-wave.y,1,-wave.z));
            let n=select(outward,-outward,in_water);let f=water_fresnel(dot(outward,v));
            let foam=.75*creek_foam(p);
            L+=weight*foam*vec3f(.77,.82,.80);
            weight*=1.-foam;
            if u<f {d=reflect(d,n);}
            else {let t=refract(d,n,select(1./1.333,1.333,in_water));
                if dot(t,t)<.1 {d=reflect(d,n);}else{d=t;in_water=!in_water;if bounce==0u {bed_guide=true;}}}
        }else {
            let solar=normalize(vec3f(-.69,.73,.19));
            let disk=lens_disk(xi);let tangent=normalize(cross(UP,solar));
            let sun=normalize(solar+.088*(disk.x*tangent+disk.y*cross(solar,tangent)));
            let direct=surface_eval(s,v,sun);
            if max(direct.r,max(direct.g,direct.b))>.0001 {
                var shade=scene_hit(p+sun*.0008,sun,50.,in_water==false);
                var trans=vec3f(1);
                if in_water && shade.id!=EMPTY {
                    if mat_id(Patches[shade.id].n[0].w)==WATER {
                        trans=tannin_transmittance(shade.t)*(1.-water_fresnel(sun.y));
                        shade=scene_hit(p+sun*(shade.t+.001),sun,50.,true);
                    }
                }
                if shade.id==EMPTY {L+=weight*direct*trans*vec3f(2.65,2.32,1.73);}
            }
            L+=weight*lantern_nee(p,s,v,vec2f(sobol(index,dim+3u,key),sobol(index,dim+4u,key)));
            let bs=surface_sample(s,v,u,vec2f(sobol(index,dim+5u,key),sobol(index,dim+6u,key)));
            if bs.pdf<=0. {break;}
            d=bs.wi;weight*=bs.throughput_mul;
            if bounce>=1u {
                let alive=clamp(max(weight.x,max(weight.y,weight.z)),.10,.93);
                if sobol(index,dim+7u,key)>alive {break;}weight/=alive;
            }
        }
        o=p+select(-hit.face,hit.face,dot(d,hit.face)>0.)*.0006;
    }
    return L;
}
@compute @workgroup_size(8,8) fn expose(@builtin(global_invocation_id) gid:vec3u) {
    if any(gid.xy>=frame.size.xy) {return;}
    let batch=u32({{BATCH}}());if batch==0u {return;}
    let crop={{WINDOW}}()>.5;
    let i=gid.y*frame.size.x+gid.x;
    let same=same_camera(ExposureCamera[0],film_camera()) && AlbedoMoment[i].w==f32(crop);
    var rgb=select(vec4f(0),Exposure[i],same);var rho=select(vec3f(0),AlbedoMoment[i].xyz,same);
    var n=select(vec3f(0),NormalDepth[i].xyz,same);
    let pixel=gid.xy+select(vec2u(0),vec2u(1008,129),crop);
    let key=hash_u(pixel.x+pixel.y*select(frame.size.x,2560u,crop));let offset=u32(rgb.w);
    for(var j=0u;j<batch;j++){
        var a=vec3f(1);var nn=vec3f(0);
        rgb+=vec4f(trace(gid.xy,offset+j,key,crop,&a,&nn),1);rho+=a;n+=nn;
    }
    Exposure[i]=rgb;AlbedoMoment[i]=vec4f(rho,f32(crop));NormalDepth[i]=vec4f(n,0);
}
