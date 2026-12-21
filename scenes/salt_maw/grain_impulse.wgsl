struct Impulse { units:atomic<u32>,east:atomic<u32>,south:atomic<u32>,lift:atomic<u32> }
@group(1) @binding(0) var<storage,read_write> Shove:array<Impulse>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
fn paint(i:u32,amount:u32,v:vec3f){
    if amount==0u {return;}
    let impulse=bitcast<vec3u>(vec3i(round(v*f32(amount)*16.)));
    atomicAdd(&Shove[i].units,amount);
    atomicAdd(&Shove[i].east,impulse.x);
    atomicAdd(&Shove[i].south,impulse.z);
    atomicAdd(&Shove[i].lift,impulse.y);
}
