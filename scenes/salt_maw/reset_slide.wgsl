struct Impulse { units:u32,east:u32,south:u32,lift:u32 }
@group(1) @binding(0) var<storage,read_write> Shove:array<Impulse>;
@group(1) @binding(1) var<storage,read_write> Slide:array<u32>;
@group(1) @binding(2) var<storage,read_write> Landed:array<u32>;
@group(1) @binding(3) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(4) var<storage,read_write> Driver:array<u32>;
@group(1) @binding(5) var<storage,read_write> ClodMass:array<u32>;
struct Carriage { taken:u32, shed:u32, east:i32, south:i32, lift:i32 }
@group(1) @binding(6) var<storage,read_write> OnSkin:array<Carriage>;
@compute @workgroup_size(128) fn clear(@builtin(global_invocation_id) id:vec3u){
    if FlightStamp[9].x<.5 || FlightStamp[3].w<4.5 {return;}
    Shove[id.x]=Impulse();
    Slide[id.x]=0u;
    Driver[id.x]=0u;
    ClodMass[id.x]=0u;
    OnSkin[id.x]=Carriage();
    if id.x<315u {Landed[id.x]=0u;}
}
