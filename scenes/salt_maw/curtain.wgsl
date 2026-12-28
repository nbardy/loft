struct Mote { p:vec4f, d:vec4f }
@group(1) @binding(0) var<storage,read_write> ColumnArea:array<atomic<u32>>;
@group(1) @binding(1) var<storage,read> CrumbMotes:array<Mote>;
fn stop_settings()->vec4f {return {{STOPS}}();}
{{SUN}}
{{GRAIN_SPACE}}

// Fixed point in projected m². Four abscissas and a trilinear tent
// spread the very same area as the shutter integral in grains.wgsl.
@compute @workgroup_size(128) fn bin(@builtin(global_invocation_id) id:vec3u){
    if frame.eye.w>=6.625 || {{COUPLING}}()<=0. {return;}
    let grain=CrumbMotes[id.x];
    if grain.p.w<=0. {return;}
    let st={{STAGE}}();
    let area=grain.p.w*14.6*{{CLOUDS}}().y*st.z*st.w*({{PLUME}}().y/1.34);
    for(var i=0u;i<4u;i++){
        let q=sand_cell(grain.p.xyz-(.125+.25*f32(i))*grain.d.xyz);
        if any(q<vec3f(0.)) || any(q>=vec3f(127.)) {continue;}
        let grid=vec3u(q);
        let f=fract(q);
        // Prefix rounding keeps all eight tent corners closed to one
        // quantum per sample, even at low optical load.
        var total=0.;
        var previous=0u;
        for(var j=0u;j<8u;j++){
            let off=vec3u(j&1u,(j>>1u)&1u,j>>2u);
            let h=select(1.-f,f,off==vec3u(1u));
            total+=h.x*h.y*h.z;
            let next=u32(round(262144.*area*min(1.,total)));
            if next>previous {atomicAdd(&ColumnArea[sand_index(grid+off)],next-previous);}
            previous=next;
        }
    }
}
