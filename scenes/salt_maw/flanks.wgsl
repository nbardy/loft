// Integrate over four pitches of the exact profile used in anatomy.wgsl.
// Both sides of the finite difference keep the slotting and second lip.
fn rest_valves()->vec4f{return {{VALVES}}();}
{{RUGAE}}
{{TRACTION}}
@group(1) @binding(0) var<storage,read_write> Flanks:array<vec4f>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
var<workgroup> row:array<vec4f,128>;
fn protrusion(a:f32,s:f32)->f32 {
    let land=screw_ridge(a,s);
    return land.x*land.w;
}
@compute @workgroup_size(128) fn measure(
    @builtin(workgroup_id) group:vec3u,@builtin(local_invocation_index) lane:u32) {
    let a=6.283185307*(f32(lane)+.5)/128.;
    let s= -12.-4.*{{HELIX}}().y*(f32(group.x)+.5)/96.;
    let h=protrusion(a,s);
    let ds=(protrusion(a,s+.045)-protrusion(a,s-.045))/.09;
    let da=(protrusion(a+.008,s)-protrusion(a-.008,s))/.016;
    row[lane]=flank(ds,da,8.6+h,8.6);
    for(var stride=64u;stride>0u;stride/=2u){
        workgroupBarrier();
        if lane<stride {row[lane]+=row[lane+stride];}
    }
    if lane==0u && FlightStamp[9].x>.5 {Flanks[group.x]=row[0]/12288.;}
}
