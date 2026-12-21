// Publish the two lighting charts in a single scene binding.
struct Panel { position:vec4f, axis:vec4f, albedo:vec4f, source:vec4f }
struct LightPair { once:vec4f, twice:vec4f }
struct Lamp { source:vec4f, once:vec4f, twice:vec4f }
struct SheetPoint { point:vec4f, light:vec4f }
@group(1) @binding(0) var<storage,read_write> LampRead:array<Lamp>;
@group(1) @binding(1) var<storage,read> Panels:array<Panel>;
@group(1) @binding(2) var<storage,read> Irradiance:array<LightPair>;
@group(1) @binding(3) var<storage,read> SheetPoints:array<SheetPoint>;
@group(1) @binding(4) var<storage,read> SheetBlur:array<vec4f>;
@compute @workgroup_size(64) fn publish(@builtin(global_invocation_id) id:vec3u){
    let i=id.x;
    if i<1920u {
        LampRead[i]=Lamp(Panels[i].source,Irradiance[i].once,Irradiance[i].twice);
    }else if {{STAIN}}().w>0. {
        let j=i-1920u;
        LampRead[i]=Lamp(SheetPoints[j].light,SheetBlur[j],vec4f(0.));
    }
}
