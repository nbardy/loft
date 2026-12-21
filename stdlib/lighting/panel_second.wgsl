{{COMMON}}
@group(1) @binding(0) var<storage,read_write> Irradiance:array<PanelLight>;
@group(1) @binding(2) var<storage,read> ViewSums:array<PanelLight>;
@group(1) @binding(3) var<storage,read> FirstLight:array<PanelLight>;
{{WEIGHT}}
@compute @workgroup_size(64) fn second(@builtin(local_invocation_index) lane:u32,@builtin(workgroup_id) id:vec3u){
    let i=id.x;
    var energy=vec4f(0);
    for(var j=lane;j<arrayLength(&Panels);j+=64u){
        energy+=weight(i,j)*vec4f(FirstLight[j].once.xyz*Panels[j].albedo.xyz,1.);
    }
    let v=reduce(lane,energy);
    if lane==0u {Irradiance[i]=PanelLight(FirstLight[i].once,v);}
}
