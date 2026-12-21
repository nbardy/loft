@group(1) @binding(0) var<storage,read_write> DustDensity:array<u32>;
@group(1) @binding(1) var<storage,read_write> Pebbles:array<u32>;
@group(1) @binding(2) var<storage,read_write> Brush:array<vec2u>;
@compute @workgroup_size(128) fn clear_air(@builtin(global_invocation_id) id:vec3u){
    if id.x<8720u {Brush[id.x]=vec2u(0);}
    DustDensity[id.x]=0u;
    DustDensity[491520u+id.x]=0u;
    if id.x<2u {DustDensity[983040u+id.x]=0u;}
    Pebbles[id.x]=0u;
    Pebbles[491520u+id.x]=0u;
}
