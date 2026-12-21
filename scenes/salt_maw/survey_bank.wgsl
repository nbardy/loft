// Preserve the provisional surface for comparing measured impacts with
// the final excavation. The second word holds exact withdrawals.
@group(1) @binding(0) var<storage,read_write> Scour:array<vec2u>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> SandPatch:array<vec2f>;
@compute @workgroup_size(128) fn survey(@builtin(global_invocation_id) id:vec3u) {
    if FlightStamp[9].x<.5 {return;}
    let h=select(0.,SandPatch[id.x].x,FlightStamp[23].x>0.);
    Scour[id.x]=vec2u(bitcast<u32>(h),0u);
}
