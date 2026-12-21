// A single bridge from live Loft params to the reusable, hole-free solver.
@group(1) @binding(0) var<storage,read_write> Rigging:array<vec4f>;
@compute @workgroup_size(1) fn collect(){
    Rigging[0]={{MOTOR}}();
    Rigging[1]=vec4f({{STAGE}}().x,{{VALVES}}().y,{{FORM}}().z,{{ROLL}}().z);
    Rigging[2]={{DIVE}}();
}
