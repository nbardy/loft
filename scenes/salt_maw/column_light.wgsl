@group(1) @binding(0) var<storage,read_write> SandDepth:array<f32>;
@group(1) @binding(1) var<storage,read> ColumnArea:array<u32>;
@compute @workgroup_size(128) fn penetrate(@builtin(global_invocation_id) id:vec3u) {
    if frame.eye.w>=6.625 || {{COUPLING}}()<=0. {return;}
    var through=0.;
    for(var j=id.x;j<2097152u;j+=16384u){
        // 2^20 units / m² divided by 1/16 m² cross section. Stop
        // halfway through the local slab to avoid a full self-shadow.
        let tau=f32(ColumnArea[j])/65536.;
        SandDepth[j]=through+.5*tau;
        through+=tau;
    }
}
