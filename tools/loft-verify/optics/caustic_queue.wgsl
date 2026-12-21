// Half the green packets land exactly on a corner and half at a four-way
// junction. White requires conserved flux and signed red and blue lobes.
//@import "../../../stdlib/render/caustic_splat.wgsl" as cs
@group(2) @binding(0) var<storage,read_write> Hits:array<PhotonHit>;
@compute @workgroup_size(64)
fn launch(@builtin(global_invocation_id) id:vec3u){
 Hits[id.x]=PhotonHit(select(vec2f(0.),vec2f(.5),id.x>=32u),532.,1.);
}
@vertex fn vs(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
 return vec4f(f32(i&1u)*4.-1.,f32(i&2u)*2.-1.,0,1);
}
@fragment fn fs()->@location(0) vec4f {
 let a=cs::chart_load(vec2i(0));
 let b=cs::chart_load(vec2i(255));
 return vec4f(vec3f(select(0.,1.,a.a==32. && b.a==8. && b.r<0. && b.g>0. && b.b<0.)),1.);
}
