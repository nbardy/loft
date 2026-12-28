// Unpack each measurement BEFORE interpolation. The four bits label different
// sky directions, so interpolating the integer would move light between them.
struct Incident { sources:vec2f, sky:vec4f }
fn measured(record:vec4f)->Incident {
    let sky=(vec4u(u32(record.z))>>vec4u(0,1,2,3))&vec4u(1);
    return Incident(record.xy,vec4f(sky));
}
fn sprig_light(id:u32,t:f32)->Incident {
    // Stations are at the first, third, fifth and seventh rings of eight.
    let s=clamp(4.*t-.5,0.,3.);let j=min(2u,u32(s));let w=s-f32(j);
    let a=measured(Visibility[id][j]);let b=measured(Visibility[id][j+1u]);
    return Incident(mix(a.sources,b.sources,w),mix(a.sky,b.sky,w));
}
fn surface_light(id:u32,local:vec2f)->Incident {
    if id>=MACRO && id<MOSS_START {return sprig_light(id,local.x);}
    var patch_id=id;var uv=local;
    if id>=MOSS_START {
        patch_id=u32(Patches[id].p[0].w);
        uv=unpack_uv(Patches[id].n[2].w);
    }
    // Attached plants and traced triangles use the same diagonal as patch_surface.
    let lo=min(uv.x,uv.y);let hi=max(uv.x,uv.y);
    let a=measured(Visibility[patch_id][0]);
    let b=measured(Visibility[patch_id][select(1u,3u,uv.y>uv.x)]);
    let c=measured(Visibility[patch_id][2]);
    return Incident(a.sources*(1.-hi)+b.sources*(hi-lo)+c.sources*lo,
                    a.sky*(1.-hi)+b.sky*(hi-lo)+c.sky*lo);
}
// Two 5-bit fractions per exact half-float integer in ForestChart.zw.
fn pack_sky(v:vec4f)->vec2f {
    let q=round(31.*saturate(v));return q.xy+32.*q.zw;
}
fn unpack_sky(pair:vec2f)->vec4f {
    let hi=floor(pair/32.);return vec4f(pair-32.*hi,hi)/31.;
}
