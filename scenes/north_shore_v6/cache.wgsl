{{MATERIALS}}
struct BedSample { radiance_depth:vec4f, valid:vec4f }
@group(2) @binding(0) var<storage,{{ACCESS}}> CreekBed:array<BedSample>;
@group(2) @binding(1) var<storage,{{ACCESS}}> Visibility:array<array<vec4f,4>>;
{{POOL_RESOLVE}}
const BATHYMETRY=vec2i(256,1024);
fn bed_lookup(ij:vec2i)->vec4f {
    let cell=clamp(ij,vec2i(0),BATHYMETRY-1);
    return CreekBed[cell.x+cell.y*BATHYMETRY.x].radiance_depth;
}
fn refracted_bed(p:vec3f,d:vec3f)->vec3f {
    // Converge on the refracted hit in the measured bathymetry before filtering its colour.
    var t=.14;var xy=vec2f(0);
    for(var i=0u;i<3u;i++){
        xy=bed_chart(p.xz+d.xz*t)*vec2f(BATHYMETRY)-.5;
        let height=bed_lookup(vec2i(round(xy))).w;
        t=clamp((p.y-height)/max(.22,-d.y),.002,1.6);
    }
    xy=bed_chart(p.xz+d.xz*t)*vec2f(BATHYMETRY)-.5;
    let k=vec2i(floor(xy));let f=fract(xy);
    let color=mix(mix(bed_lookup(k),bed_lookup(k+vec2i(1,0)),f.x),
                  mix(bed_lookup(k+vec2i(0,1)),bed_lookup(k+vec2i(1)),f.x),f.y);
    return color.rgb*tannin_transmittance(t);
}
fn reflected_hit(o:vec3f,d:vec3f)->vec4f {
    var h=scene_hit(o,d,65.,false);
    if h.id==EMPTY {return vec4f(sky_at(o,d),70);}
    var p=o+d*h.t;var m=mat_id(Patches[h.id].n[0].w);
    if m==WATER {
        let under=scene_hit(p+d*.018,d,5.,false);
        if under.id==EMPTY {return vec4f(.11,.083,.041,5);}
        h=under;p+=d*(h.t+.018);m=mat_id(Patches[h.id].n[0].w);
    }
    var finish:ForestFinish;let s=shade_material(h.id,h.material,p,h.n,h.uv,-d,.025/max(.2,abs(dot(h.n,d))),&finish);
    return vec4f(direct_approx(h.id,p,s,finish,-d),distance(o,p));
}
{{PROBE_BAKE}}
{{CACHE_BAKE}}
