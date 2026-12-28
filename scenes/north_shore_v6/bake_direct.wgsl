{{MATERIALS}}
{{HARMONICS}}
{{INCIDENT}}
{{STATIONS}}
@group(2) @binding(0) var<storage,read_write> DirectLight:array<SeedLight>;
@compute @workgroup_size(64) fn direct_light(@builtin(global_invocation_id) g:vec3u){
    let i=g.x;
    if i>=arrayLength(&DirectLight) || DirectLight[i].z.w!=0. {return;}
    let site=station(i);let p=site.p;
    var seed:SeedLight;
    if site.active_site {
        for(var k=0u;k<4u;k++){
            let sun=sun_ray(k);
            seed.mean.w+=.25*f32(trace_forest(p+sun*.002,sun,42.,true,true).id==EMPTY);
        }
        let delta=firelight()-p;
        if dot(delta,delta)<4. {
            let l=safeunit(delta);
            seed.x.w=f32(trace_forest(p+l*.004,l,max(.001,length(delta)-.082),true,true).id==EMPTY);
        }
        // L1 sky for the *donor* at a secondary hit. Only the upper 12
        // sectors emit sky. The receiver below integrates all 48 directions.
        for(var k=0u;k<12u;k++){
            let d=normalize(sector_direction(k,.5));
            if dot(site.n,d)<0. {continue;}
            if trace_forest(p+site.n*.0006+d*.0002,d,65.,true,true).id!=EMPTY {continue;}
            let L=vec4f(sky_at(p,d)/24.,0);
            seed.mean+=L;seed.x+=2.*d.x*L;seed.y+=2.*d.y*L;seed.z+=2.*d.z*L;
        }
    }
    seed.z.w=1.;DirectLight[i]=seed;
}
