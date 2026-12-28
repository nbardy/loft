// A single bridge from live Loft params to the reusable, hole-free solver.
@group(1) @binding(0) var<storage,read_write> Rigging:array<vec4f>;
@compute @workgroup_size(1) fn collect(){
    Rigging[0]={{MOTOR}}();
    Rigging[1]=vec4f({{STAGE}}().x,{{VALVES}}().y,{{FORM}}().z,{{ROLL}}().z);
    Rigging[2]={{DIVE}}();
    Rigging[3]={{CUTTER}}();
    Rigging[4]={{HELIX}}();
    Rigging[5]={{THREAD_SHAPE}}();
    Rigging[6]={{CLUTCH}}();
    Rigging[7]={{CLIFF}}();
    Rigging[8]={{SPRAY}}();
    Rigging[9]={{SLEEVE}}();
    Rigging[10]=vec4f({{ENTRY_DRAG}}(),{{ROOF}}(),{{UNLOAD}}(),{{COUPLING}}());
}
