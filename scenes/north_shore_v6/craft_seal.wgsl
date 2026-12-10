@group(1) @binding(0) var<storage,read_write> CraftReady:array<u32>;
@compute @workgroup_size(1) fn publish(){CraftReady[0]=1u;}
