@group(1) @binding(0) var<storage,read_write> MicroAtlasReady:array<u32>;
@compute @workgroup_size(1) fn publish(){MicroAtlasReady[0]=1u;}
