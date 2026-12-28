{{MATERIALS}}
{{SOBOL}}
{{CAMERA_STATE}}
@group(2) @binding(4) var<storage,read> SunVisibility:array<f32>;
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
    var L=vec3f(0);var weight=vec3f(1);var in_water=false;var bed_guide=false;var delta_chain=true;
    var cone=0.;let ray_spread=pixel_angle(full.y);
    for(var bounce=0u;bounce<5u;bounce++){
        let hit=scene_hit(o,d,85.,false);
        let vol=flame_volume(o,d,hit.t,sobol(index,44u+bounce%4u,key));
        // Direct emitter sampling already accounts for a non-delta path that reaches the wick.
        if delta_chain {L+=weight*vol.rgb;}weight*=vol.w;
        if bounce==0u {
            let air=creek_air(o,d,hit.t);L+=weight*air.rgb;weight*=air.w;
        }
        if hit.id==EMPTY {L+=weight*sky_at(o,d);break;}
        let p=o+d*hit.t;let v=-d;let m=hit.material;
        cone+=hit.t*ray_spread;
        var finish:ForestFinish;var s=shade_material(hit.id,m,p,hit.n,hit.uv,v,cone/max(.12,abs(dot(hit.n,v))),&finish);
        if in_water {weight*=tannin_transmittance(hit.t);}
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
            var visibility=vec3f(abs(SunVisibility[hit.id])-1.);
            let probe=sobol(index,45u+(bounce%3u),key);
            let gap=clearing(p);
            // Use the actual shadow under the opening. Rare corrections to a
            // coarse plant hint otherwise produce very bright or negative paths.
            let always=in_water || gap>.08;
            let exact=always || probe<.25;
            if exact && dot(direct,direct)>1.e-9 {
                var shade=scene_hit(p+sun*.0008,sun,50.,!in_water);var trans=vec3f(1);
                if in_water && shade.id!=EMPTY && shade.material==WATER {
                    trans=tannin_transmittance(shade.t)*(1.-water_fresnel(sun.y));
                    shade=scene_hit(p+sun*(shade.t+.001),sun,50.,true);
                }
                let visible=select(vec3f(0),trans,shade.id==EMPTY);
                visibility+=select(4.,1.,always)*(visible-visibility);
            }
            L+=weight*direct*visibility*sun_flux(gap);
            L+=weight*lantern_nee(p,s,finish,v,vec2f(sobol(index,dim+3u,key),sobol(index,dim+4u,key)));
            let bs=surface_sample(s,v,u,vec2f(sobol(index,dim+5u,key),sobol(index,dim+6u,key)));
            if bs.pdf<=0. {break;}
            d=bs.wi;weight*=forest_eval(s,finish,v,d)/bs.pdf;
            {
                let alive=clamp(max(weight.x,max(weight.y,weight.z)),.20,.93);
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
