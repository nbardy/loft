@group(1) @binding(0) var<storage,read_write> Tension:array<f32>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> Bearings:array<vec4f>;
@compute @workgroup_size(240) fn filter_ring(@builtin(local_invocation_index) i:u32,@builtin(workgroup_id) group:vec3u){
    if FlightStamp[9].x<.5 {return;}
    let tick=group.x;
    let index=tick*240u+i;
    let t=f32(156u+tick)/24.;
    let load=smoothstep(6.82,7.36,t)-smoothstep(9.94,10.58,t);
    if load<=0. {Tension[index]=0.;return;}
    let side=Bearings[index-240u].y+Bearings[index+240u].y;
    let edge=Bearings[index-480u].y+Bearings[index+480u].y;
    Tension[index]=load*(6.*Bearings[index].y+4.*side+edge)/16.;
}
