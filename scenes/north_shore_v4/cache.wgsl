{{MATERIALS}}
struct BedSample { radiance_depth:vec4f, valid:vec4f }
@group(2) @binding(0) var<storage,{{ACCESS}}> CreekBed:array<BedSample>;
@group(2) @binding(1) var<storage,{{ACCESS}}> Visibility:array<array<vec4f,4>>;
{{POOL_RESOLVE}}
fn reflected_hit(o:vec3f,d:vec3f)->vec4f {
    var h=scene_hit(o,d,65.,false);
    if h.id==EMPTY {return vec4f(sky(d),70);}
    var p=o+d*h.t;var m=mat_id(Patches[h.id].n[0].w);
    if m==WATER {
        let under=scene_hit(p+d*.018,d,5.,false);
        if under.id==EMPTY {return vec4f(.11,.083,.041,5);}
        h=under;p+=d*(h.t+.018);m=mat_id(Patches[h.id].n[0].w);
    }
    if m==FIRE {return vec4f(wick(h.uv),h.t);}
    let s=shade_material(h.id,p,h.n,h.uv,-d);
    return vec4f(direct_approx(h.id,p,s,-d),distance(o,p));
}
{{PROBE_BAKE}}
{{CACHE_BAKE}}
