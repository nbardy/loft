{{COMMON}}
{{STEP}}
@group(1) @binding(0) var<storage,read_write> SheetBlur:array<vec4f>;
@group(1) @binding(3) var<storage,read> SheetRim:array<vec4f>;
fn source_at(i:u32)->vec3f {return SheetRim[i].rgb;}
@compute @workgroup_size(64) fn along(@builtin(global_invocation_id) id:vec3u){
    let radius={{SPREAD}}();
    if radius.w<=0. || id.x>=arrayLength(&SheetBlur) {return;}
    SheetBlur[id.x]=transfer(id.x,u32({{WIDTH}}),radius.xyz,false);
}
