{{MATERIALS}}
{{SOBOL}}
{{CAMERA_STATE}}
@group(2) @binding(0) var<storage,read_write> Exposure:array<vec4f>;
@group(2) @binding(1) var<storage,read_write> AlbedoMoment:array<vec4f>;
@group(2) @binding(2) var<storage,read_write> NormalDepth:array<vec4f>;
@group(2) @binding(3) var<storage,read> ExposureCamera:array<FilmCamera>;
fn lens_disk(a:vec2f)->vec2f {return sqrt(a.x)*vec2f(cos(TURN*a.y),sin(TURN*a.y));}
// Half the sky rays aim at the canopy opening and half cover the upper
// hemisphere. Above the canopy use only the broad proposal. The BSDF
// still covers the lower hemisphere and every reflected/refracted ray.
fn sky_draw(p:vec3f,u:vec2f)->vec3f {
    let h=CROWN_HEIGHT-p.y;
    let r2=select(u.x,fract(2.*u.x),h>.5);
    let disk=lens_disk(vec2f(r2,u.y));
    if h>.5 && u.x<.5 {
        let q=CLEARING_CENTER+CLEARING_RADIUS*disk-p.xz;
        return normalize(vec3f(q.x,h,q.y));
    }
    return vec3f(disk.x,sqrt(1.-r2),disk.y);
}
fn sky_pdf(p:vec3f,d:vec3f)->f32 {
    if d.y<=0. {return 0.;}
    let h=CROWN_HEIGHT-p.y;let broad=d.y/PI;
    if h<=.5 {return broad;}
    let t=h/d.y;let q=(p.xz+t*d.xz-CLEARING_CENTER)/CLEARING_RADIUS;
    if dot(q,q)>1. {return .5*broad;}
    // Convert uniform area density on the ellipse to solid angle.
    return .5*(broad+t*t/(PI*CLEARING_RADIUS.x*CLEARING_RADIUS.y*d.y));
}
const FILM_ALPHA=vec2f(.16*.16);
fn forest_pdf(s:SurfaceClosure,finish:ForestFinish,v:vec3f,l:vec3f,wet:f32)->f32 {
    var pdf=(1.-wet)*surface_pdf(s,v,l);
    if wet>0. && dot(finish.film_n,l)>0. {
        let local=transpose(leaf_basis(finish.film_n));
        pdf+=wet*op_vndf_pdf(local*v,local*l,FILM_ALPHA);
    }
    return pdf;
}
fn ray_origin(p:vec3f,face:vec3f,d:vec3f)->vec3f {
    return p+select(-face,face,dot(d,face)>0.)*.0006;
}
fn trace(px:vec2u,index:u32,key:u32,crop:bool,albedo:ptr<function,vec3f>,normal:ptr<function,vec3f>)->vec3f {
    let size=vec2f(frame.size.xy);let full=select(size,vec2f(2560,1440),crop);
    let film=vec2f(px)+select(vec2f(0),vec2f(1008,129),crop)+vec2f(sobol(index,0u,key),sobol(index,1u,key));
    let rd=loft_ray((film-.5*full)*size.y/full.y+.5*size);let forward=loft_ray(.5*size);
    let right=normalize(cross(forward,UP));let lens=.012*lens_disk(vec2f(sobol(index,2u,key),sobol(index,3u,key)));
    var o=frame.eye.xyz+right*lens.x+cross(right,forward)*lens.y;
    var d=normalize(frame.eye.xyz+rd*(5.42/dot(forward,rd))-o);
    var L=vec3f(0);var weight=vec3f(1);var in_water=false;var bed_guide=false;var delta_chain=true;
    var cone=0.;let ray_spread=pixel_angle(full.y);var sky_weight=1.;
    for(var bounce=0u;bounce<5u;bounce++){
        let hit=scene_hit(o,d,85.,false);
        // The final hit has no continuation. Its free dimensions 41..43
        // supply two sky coordinates and a separate fifth volume jitter.
        let vol=flame_volume(o,d,hit.t,sobol(index,select(44u+bounce,43u,bounce==4u),key));
        // Direct emitter sampling already accounts for a non-delta path that reaches the wick.
        if delta_chain {L+=weight*vol.rgb;}weight*=vol.w;
        // Direct and specular camera segments both see the haze above the
        // creek. Use water extinction only for a segment inside the pool.
        if in_water {
            let tr=creek_transmittance(hit.t);
            L+=weight*creek_scatter(tr);weight*=tr;
        }else if delta_chain {
            let air=creek_air(o,d,hit.t);L+=weight*air.rgb;weight*=air.w;
        }
        if hit.id==EMPTY {L+=weight*sky_weight*sky_at(o,d);break;}
        sky_weight=1.;
        let p=o+d*hit.t;let v=-d;let m=hit.material;
        cone+=hit.t*ray_spread;
        var finish:ForestFinish;var s=shade_material(hit.id,m,p,hit.n,hit.uv,v,cone/max(.12,abs(dot(hit.n,v))),&finish);
        if bed_guide && m!=WATER {
            *albedo=mix(*albedo,s.body,.86);*normal=normalize(.22*(*normal)+.78*s.n);bed_guide=false;
        }
        let dim=4u+8u*bounce;let xi=vec2f(sobol(index,dim,key),sobol(index,dim+1u,key));
        var u=sobol(index,dim+2u,key);
        var clear_water=m==WATER;var n=hit.n;var outward=hit.n;
        if m==WATER {
            let water=water_optics(p);
            outward=select(normalize(vec3f(-water.x,1,-water.y)),hit.n,abs(hit.n.y)<.5 || hit.n.y<0.);
            n=select(outward,-outward,in_water);
            // Sample the coverage mixture once. The foam branch scatters light
            // through the regular diffuse path, including the lamp and sky.
            let foam=select(0.,water.z,hit.n.y>.5);
            clear_water=u>=foam;
            if clear_water {u=(u-foam)/(1.-foam);}
            else {u/=foam;s=foam_surface(n);}
        }
        if bounce==0u {
            *albedo=clamp(s.body+.24*s.through,vec3f(.01),vec3f(1));*normal=s.n;
        }
        if clear_water {
            delta_chain=true;let f=water_fresnel(dot(outward,v));
            if u<f {d=reflect(d,n);}
            else {let t=refract(d,n,select(1./1.333,1.333,in_water));
                if dot(t,t)<.1 {d=reflect(d,n);}else{d=t;in_water=!in_water;if bounce==0u {bed_guide=true;}}}
        }else {
            delta_chain=false;let solar=sun_axis();
            let disk=lens_disk(xi);let tangent=normalize(cross(UP,solar));
            let sun=normalize(solar+.088*(disk.x*tangent+disk.y*cross(solar,tangent)));
            let direct=forest_eval(s,finish,v,sun);
            if any(direct>vec3f(0)) {
                var shade=scene_hit(p+sun*.0008,sun,50.,!in_water);var trans=vec3f(1);
                if in_water && shade.id!=EMPTY && shade.material==WATER {
                    trans=creek_transmittance(shade.t)*(1.-water_fresnel(sun.y));
                    shade=scene_hit(p+sun*(shade.t+.001),sun,50.,true);
                }
                if shade.id==EMPTY {L+=weight*direct*trans*sun_flux(clearing(p));}
            }
            // Scatter pair 7,11 covers all 64 cells of the 8x8 projection
            // at 128 spp. The original 9,10 pair occupied only 32 cells.
            let slots=select(vec4u(dim)+vec4u(3,4,5,6),vec4u(8,10,7,11),bounce==0u);
            L+=weight*lantern_nee(p,s,finish,v,vec2f(sobol(index,slots.x,key),sobol(index,slots.y,key)));
            if bounce==4u {break;}
            let wet=select(0.,.3*finish.film,dot(finish.film_n,v)>0.);
            if bounce<2u {
                // Use the two unused roulette dimensions (9,19) for the sky.
                // One sample per strategy, balance weights. Only an actual
                // sky miss competes with the shadow ray, never a later hit.
                let x=vec2f(sobol(index,9u+10u*bounce,key),sobol(index,41u+bounce,key));
                let l=sky_draw(p,x);let origin=ray_origin(p,hit.face,l);
                let f=forest_eval(s,finish,v,l);
                if any(f>vec3f(0)) && scene_hit(origin,l,85.,true).id==EMPTY {
                    let pdf=sky_pdf(p,l)+forest_pdf(s,finish,v,l,wet);
                    // Both strategies integrate the same next-segment extinction.
                    let tr=flame_volume(origin,l,85.,sobol(index,45u+bounce,key)).w;
                    if pdf>0. {L+=weight*f*sky_at(origin,l)*(tr/pdf);}
                }
            }
            let uv=vec2f(sobol(index,slots.z,key),sobol(index,slots.w,key));
            if u<wet {
                // The smooth film can reflect above its own horizon while
                // the rough substrate has zero density in that direction.
                let basis=leaf_basis(finish.film_n);
                d=reflect(-v,basis*op_vndf(transpose(basis)*v,FILM_ALPHA,uv));
                if dot(finish.film_n,d)<=0. {break;}
            }else {
                let bs=surface_sample(s,v,(u-wet)/(1.-wet),uv);
                if bs.pdf<=0. {break;}
                d=bs.wi;
            }
            let pdf=forest_pdf(s,finish,v,d,wet);
            if pdf<=0. {break;}
            if bounce<2u {sky_weight=pdf/(pdf+sky_pdf(p,d));}
            weight*=forest_eval(s,finish,v,d)/pdf;
            if bounce>=2u {
                let alive=clamp(max(weight.x,max(weight.y,weight.z)),.20,.93);
                if sobol(index,dim+7u,key)>alive {break;}weight/=alive;
            }
        }
        o=ray_origin(p,hit.face,d);
    }
    return L;
}
@compute @workgroup_size(8,8) fn expose(@builtin(global_invocation_id) gid:vec3u) {
    if any(gid.xy>=frame.size.xy) {return;}
    let batch=u32({{BATCH}}());
    let crop={{WINDOW}}()>.5;
    let i=gid.y*frame.size.x+gid.x;
    let same=same_camera(ExposureCamera[0],film_camera()) && AlbedoMoment[i].w==f32(crop);
    // remember_camera still runs during a readback. A moved camera must
    // clear old sums before that pass records the new projection.
    if batch==0u && same {return;}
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
