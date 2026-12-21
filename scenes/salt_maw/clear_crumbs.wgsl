@group(1) @binding(0) var<storage,read_write> CrumbGrid:array<i32>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@compute @workgroup_size(128) fn clear(@builtin(global_invocation_id) id:vec3u) {
    if FlightStamp[9].x>.5 {CrumbGrid[id.x]=0;}
}
