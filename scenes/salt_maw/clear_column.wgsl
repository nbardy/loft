@group(1) @binding(0) var<storage,read_write> ColumnArea:array<u32>;
@compute @workgroup_size(128) fn clear_column(@builtin(global_invocation_id) id:vec3u){
    if frame.eye.w<6.625 && {{COUPLING}}()>0. {ColumnArea[id.x]=0u;}
}
