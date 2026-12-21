@group(1) @binding(0) var<storage,read_write> WindTunnel:array<vec4f>;
@compute @workgroup_size(1) fn set_inlet(){
    WindTunnel[0]={{FLOW}}();
    WindTunnel[1]={{VIEW}}();
    WindTunnel[2]=vec4f({{FRAY}}(),0,0,0);
    WindTunnel[3]={{CURRENT}}();
}
