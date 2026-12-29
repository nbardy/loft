{{COMMON}}
{{STEP}}
@group(1) @binding(0) var<storage,read_write> SheetBlur:array<vec4f>;
@group(1) @binding(3) var<storage,read> SheetRim:array<vec4f>;
fn source_at(i:u32,offset:u32)->vec3f {return SheetRim[i+offset].rgb;}
@compute @workgroup_size(64) fn along(@builtin(global_invocation_id) id:vec3u){
    let radius={{SPREAD}}();
    if radius.w<=0. || id.x>=arrayLength(&SheetBlur) {return;}
    if profile_count()==1u {
        SheetBlur[id.x]=transfer(id.x,u32({{WIDTH}}),radius.xyz,false,0u);
        return;
    }
    var rgb=vec3f(0.);
    for(var k=0u;k<4u;k++){
        let r=transfer(id.x,u32({{WIDTH}}),radius.xyz*LOBE_WIDTH[k],false,k*arrayLength(&SheetPoints));
        rgb+=LOBE_MASS[k]*r.xyz;
    }
    SheetBlur[id.x]=vec4f(rgb,1.);
}
