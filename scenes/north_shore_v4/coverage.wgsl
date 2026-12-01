const PI=3.14159265;
{{GEOMETRY}}
{{TYPES}}
{{BOTANY}}
{{CUTOUT}}
@group(1) @binding(0) var<storage,read> Patches:array<Patch>;
@group(1) @binding(1) var<storage,read> Prototypes:array<ProtoVertex>;
struct V {@builtin(position) clip:vec4f,@location(0) n:vec3f,@location(1) uv:vec2f,@location(2) @interpolate(flat) id:u32,@location(3) @interpolate(flat) tag:f32,@location(4) p:vec3f,@location(5) chart:vec2f}
@vertex fn photograph(@builtin(vertex_index) vi:u32)->V {
    var id=vi/6u;var p:vec3f;var n:vec3f;var uv:vec2f;var tag:f32;var chart:vec2f;
    if vi<MACRO*6u {
        let v=array<u32,6>(0,1,2,0,2,3)[vi%6u];let mesh=Patches[id];
        chart=array<vec2f,4>(vec2f(0),vec2f(1,0),vec2f(1),vec2f(0,1))[v];
        p=mesh.p[v].xyz;n=mesh.n[v].xyz;uv=unpack_uv(mesh.p[v].w);tag=mesh.n[0].w;
    }else{
        // At 720p most individual shoots are subpixel. Keep a stratified
        // quarter of the same physical population; its felt underlayer remains.
        let i=vi-MACRO*6u;id=MACRO+(i/24u)*4u;let mesh=Patches[id];tag=mesh.n[0].w;
        let v=Prototypes[(u32(tag)/16u%128u)*48u+i%24u+24u*((i/24u)&1u)];
        chart=unpack_uv(mesh.p[2].w);
        p=proto_point(mesh,v);n=sprout_basis(mesh)*v.n.xyz;uv=vec2f(v.n.w,v.p.w);
    }
    return V(frame.view_proj*vec4f(p,1),n,uv,id,tag,p,chart);
}
struct Coverage { @location(0) normal:vec4f,@location(1) chart:vec4f,@location(2) vis:vec2u }
@fragment fn cover(v:V)->Coverage {
    let m=mat_id(v.tag);let organ=u32(v.tag)/16u;
    if (m!=SPRAY || organ<4096u) && (m!=FERN || organ<1000u) {
        if leaf_mask(m,v.uv,f32(organ))<0. {discard;}
    }
    return Coverage(vec4f(normalize(v.n),1),vec4f(v.uv,v.chart),vec2u(v.id+1u,bitcast<u32>(distance(frame.eye.xyz,v.p))));
}
