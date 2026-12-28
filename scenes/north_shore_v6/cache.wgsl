{{MATERIALS}}
struct BedSample { radiance_depth:vec4f, valid:vec4f }
@group(2) @binding(0) var<storage,{{ACCESS}}> CreekBed:array<BedSample>;
@group(2) @binding(1) var<storage,read> Visibility:array<array<vec4f,4>>;
{{INCIDENT}}
{{POOL_RESOLVE}}
const BATHYMETRY=vec2i(256,1024);
fn bed_lookup(ij:vec2i)->BedSample {
    let cell=clamp(ij,vec2i(0),BATHYMETRY-1);
    return CreekBed[cell.x+cell.y*BATHYMETRY.x];
}
fn refracted_bed(p:vec3f,d:vec3f)->vec3f {
    // Converge on the refracted hit in the measured bathymetry before filtering its colour.
    var t=.14;var xy=vec2f(0);
    for(var i=0u;i<3u;i++){
        xy=bed_chart(p.xz+d.xz*t)*vec2f(BATHYMETRY)-.5;
        let bed=bed_lookup(vec2i(round(xy)));
        if bed.valid.x==0. {break;}
        t=clamp((p.y-bed.radiance_depth.w)/max(.22,-d.y),.002,1.6);
    }
    xy=bed_chart(p.xz+d.xz*t)*vec2f(BATHYMETRY)-.5;
    let k=vec2i(floor(xy));let f=fract(xy);
    var sum=vec3f(0);var norm=0.;
    for(var j=0u;j<4u;j++){
        let offset=vec2i(i32(j&1u),i32(j>>1u));
        let sample=bed_lookup(k+offset);let w=select(1.-f,f,offset!=vec2i(0));
        let weight=w.x*w.y*sample.valid.x;
        sum+=sample.radiance_depth.rgb*weight;norm+=weight;
    }
    return sum/max(1.e-8,norm)*tannin_transmittance(t);
}
// The same four visibility tests can illuminate opposite sides of a thin surface
// differently. If the whole ring is behind the face, retain the broad ground fill.
fn sky_visibility(sky:vec4f,n:vec3f)->f32 {
    let weights=max(vec4f(0),vec4f(dot(n,sky_ray(0u)),dot(n,sky_ray(1u)),dot(n,sky_ray(2u)),dot(n,sky_ray(3u))));
    let total=dot(weights,vec4f(1));
    let average=dot(sky,vec4f(.25));
    return mix(average,dot(weights,sky)/max(.001,total),smoothstep(0.,.2,total));
}
fn lit_surface(p:vec3f,v:vec3f,s:SurfaceClosure,finish:ForestFinish,light:Incident)->vec3f {
    let gap=clearing(p);let hemi=.48+.52*s.n.y;
    let fill=vec3f(.49,.57,.61)+gap*vec3f(.38,.41,.31);
    let upper=(vec3f(.55,.64,.74)*hemi+vec3f(.16,.18,.12))*fill;
    let back=(vec3f(.16,.20,.13)+vec3f(.69,.81,.84)*(1.-hemi))*fill;
    let front_ao=multi_bounce_ao(.15+.85*sky_visibility(light.sky,s.n),s.body);
    let back_ao=multi_bounce_ao(.15+.85*sky_visibility(light.sky,-s.n),s.body);
    var col=surface_sky(s,v,upper*front_ao,back*back_ao,upper*front_ao);
    col+=forest_eval(s,finish,v,sun_axis())*sun_flux(gap)*light.sources.x;
    if light.sources.y>0. {
        let delta=firelight()-p;
        col+=light.sources.y*forest_eval(s,finish,v,safeunit(delta))*vec3f(.376,.143,.025)/max(.009,dot(delta,delta));
    }
    return col;
}
fn lit_hit(h:Hit,p:vec3f,v:vec3f)->vec3f {
    var finish:ForestFinish;
    let s=shade_material(h.id,h.material,p,h.n,h.uv,v,.025/max(.2,abs(dot(h.n,v))),&finish);
    return lit_surface(p,v,s,finish,surface_light(h.id,h.local));
}
fn reflected_hit(o:vec3f,d:vec3f)->vec4f {
    var h=scene_hit(o,d,65.,false);
    if h.id==EMPTY {return vec4f(sky_at(o,d),70);}
    var p=o+d*h.t;
    if h.material==WATER {
        let under=scene_hit(p+d*.018,d,5.,false);
        if under.id==EMPTY {return vec4f(.11,.083,.041,5);}
        h=under;p+=d*(h.t+.018);
    }
    return vec4f(lit_hit(h,p,-d),distance(o,p));
}
{{PROBE_BAKE}}
{{CACHE_BAKE}}
