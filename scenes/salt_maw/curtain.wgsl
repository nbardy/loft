struct Mote { p:vec4f, d:vec4f }
@group(1) @binding(0) var<storage,read_write> ColumnArea:array<atomic<u32>>;
@group(1) @binding(1) var<storage,read> CrumbMotes:array<Mote>;
@group(1) @binding(2) var<storage,read> AirGrains:array<Mote>;
fn stop_settings()->vec4f {return {{STOPS}}();}
{{SUN}}
{{GRAIN_SPACE}}

// Fixed point in projected m². Four abscissas and a trilinear tent
// spread the very same area as the shutter integral in grains.wgsl.
@compute @workgroup_size(128) fn bin(@builtin(global_invocation_id) id:vec3u){
    if frame.eye.w>=6.625 || {{COUPLING}}()<=0. {return;}
    var grain:Mote;
    if id.x>=122880u {
        if {{RELEASE}}()<=0. || frame.eye.w>=6. {return;}
        grain=AirGrains[147456u+id.x-122880u];
    }else{grain=CrumbMotes[id.x];}
    if grain.p.w<=0. {return;}
    let st={{STAGE}}();
    let area=grain.p.w*14.6*{{CLOUDS}}().y*st.z*st.w*({{PLUME}}().y/1.34);
    // The mean second moment of a trilinear tent is dx²/6.
    // Supply only the missing width on the sun lattice. Divide the
    // integer area before splatting so no wide grain can create light.
    var extra=0.;
    if grain.d.w<0. && {{RELEASE}}()>0. {
        let r=pow(-.2387324146*grain.d.w,1./3.);
        // The volume has its own integration kernel. Only the
        // resolved remainder needs the single-grain opacity limit.
        let resolved_share=1.-{{VOLUME_SHARE}}();
        let s2=max(.2*r*r+.00019,.87890625*area*resolved_share/(7.*.20));
        extra=4.*sqrt(3.*max(0.,s2-.25*.25/6.));
    }
    let count=select(1u,6u,extra>0.);
    let quanta=u32(round(262144.*area));
    for(var i=0u;i<4u;i++){
        let centre=sand_cell(grain.p.xyz-(.125+.25*f32(i))*grain.d.xyz);
        if any(centre<vec3f(0.)) || any(centre>=vec3f(127.)) {continue;}
        for(var tap=0u;tap<count;tap++){
            var q=centre;
            let shift=select(-extra,extra,tap%2u==1u);
            q[tap/2u]=clamp(q[tap/2u]+shift,0.,126.99998);
            let share=quanta*(tap+1u)/count-quanta*tap/count;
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
                let weighted=select(262144.*area,f32(share),count>1u);
                let next=select(u32(round(weighted*min(1.,total))),share,j==7u);
                if next>previous {atomicAdd(&ColumnArea[sand_index(grid+off)],next-previous);}
                previous=next;
            }
        }
    }
}
