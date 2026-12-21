@group(1) @binding(0) var<storage,read_write> LateGrid:array<u32>;
@group(1) @binding(1) var<storage,read_write> LateBed:array<vec2f>;
@group(1) @binding(2) var<storage,read> FlightStamp:array<vec4f>;
@compute @workgroup_size(128) fn clear(@builtin(global_invocation_id) id:vec3u) {
    if FlightStamp[9].x<.5 {return;}
    if id.x<983040u {LateGrid[id.x]=0u;}
    // The inactive paths skip relaxation entirely. A mode change must
    // leave no trace of the previous forecast in their readbacks.
    if FlightStamp[22].y<=0. || FlightStamp[9].y<.5 || FlightStamp[3].w>=2.5 {
        LateBed[id.x]=vec2f(0);
    }
}
