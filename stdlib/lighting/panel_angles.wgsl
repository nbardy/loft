{{COMMON}}
@group(1) @binding(0) var<storage,read_write> ViewSums:array<PanelLight>;
@compute @workgroup_size(64) fn measure(@builtin(local_invocation_index) lane:u32,@builtin(workgroup_id) id:vec3u){
    let i=id.x;
    var total=0.;
    for(var j=lane;j<arrayLength(&Panels);j+=64u){total+=factor(i,j);}
    let v=reduce(lane,vec4f(0,0,0,total));
    if lane==0u {ViewSums[i]=PanelLight(v,vec4f(0));}
}
