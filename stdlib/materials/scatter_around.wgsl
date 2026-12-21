{{COMMON}}
{{STEP}}
@group(1) @binding(0) var<storage,read_write> SheetRim:array<vec4f>;
fn source_at(i:u32)->vec3f {return SheetPoints[i].light.rgb;}
@compute @workgroup_size(64) fn around(@builtin(global_invocation_id) id:vec3u){
    let radius={{SPREAD}}();
    if radius.w<=0. || id.x>=arrayLength(&SheetRim) {return;}
    SheetRim[id.x]=transfer(id.x,u32({{WIDTH}}),radius.xyz,true);
}
