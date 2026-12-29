{{COMMON}}
{{STEP}}
@group(1) @binding(0) var<storage,read_write> SheetRim:array<vec4f>;
fn source_at(i:u32,offset:u32)->vec3f {return SheetPoints[i].light.rgb;}
@compute @workgroup_size(64) fn around(@builtin(global_invocation_id) id:vec3u){
    let radius={{SPREAD}}();
    let size=arrayLength(&SheetPoints);
    if radius.w<=0. || id.x>=size {return;}
    for(var k=0u;k<profile_count();k++){
        let offset=k*size;
        SheetRim[id.x+offset]=transfer(id.x,u32({{WIDTH}}),radius.xyz*width_at(k),true,offset);
    }
}
