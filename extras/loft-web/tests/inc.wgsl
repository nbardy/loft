@group(1) @binding(0) var<storage,read_write> Tracked: array<u32>;
@compute @workgroup_size(1) fn inc() { Tracked[0] += 1u; }
