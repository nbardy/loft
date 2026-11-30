{{CANOPY}}
{{WATER}}
{{SITE}}
{{GEOMETRY}}
{{ECOLOGY}}
struct Light { pos:vec4f, end:vec4f, col:vec4f, cfg:vec4f }
struct Key { code:u32,id:u32 }
struct Node { lo:vec3f, id:u32, hi:vec3f, pad:u32 }
struct HydroScratch { site:vec4f, flux:vec4f, updated:vec4f }
@group(1) @binding(0) var<storage,read_write> Patches:array<Patch>;
@group(1) @binding(1) var<storage,read_write> Roots:array<vec4f>;
@group(1) @binding(2) var<storage,read_write> SceneLights:array<Light>;
@group(1) @binding(3) var<storage,read_write> Habitat:array<EcoCell>;
@group(1) @binding(4) var<storage,read_write> HydroWork:array<HydroScratch>;
@group(1) @binding(5) var<storage,read_write> Keys:array<Key>;
@group(1) @binding(6) var<storage,read_write> Nodes:array<Node>;
{{WEATHER}}
{{STAND}}
{{GROWTH}}
{{HIERARCHY}}
// The entire deterministic construction has one owner. Publication of the root
// follows its child bounds, so moving the camera costs one retained-word read.
@compute @workgroup_size(256) fn build_world(@builtin(local_invocation_index) lane:u32) {
    if Nodes[1].pad!=0u {return;}
    bake_habitat(lane);
    place_stems(lane);
    storageBarrier();
    for(var i=lane;i<ACTIVE_PATCHES;i+=256u){grow_patch(i);}
    storageBarrier();
    build_hierarchy(lane);
}
