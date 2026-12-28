@group(1) @binding(0) var<storage,read_write> ToothPath:array<vec4f>;
// Same chart, springs, seat triangles and replacement cohorts as the
// enamel pass. Use the area-equivalent circle of each elliptical section.
{{CHART}}
{{FANGS}}
@compute @workgroup_size(64) fn trace_fangs(@builtin(global_invocation_id) id:vec3u) {
    let i=id.x;
    if i>=58320u || FlightStamp[9].x<.5 || FlightStamp[43].w<=0. {return;}
    let extent={{FANG}}();
    if extent<=0. || dentition().y<=0. {ToothPath[i]=vec4f(0.);return;}
    let tick=i/720u;
    let tooth=(i%720u)/5u;
    let h=f32(i%5u)*.25;
    let pose=fitted_pose(tick+1u,f32(tick)/12.);
    let a=fang(tooth,.25,h,pose,extent);
    let b=fang(tooth,.75,h,pose,extent);
    let major=.5*distance(a.pos.xyz,b.pos.xyz);
    let minor=-.5*(a.pos.w+3.);
    ToothPath[i]=vec4f(.5*(a.pos.xyz+b.pos.xyz),sqrt(max(0.,major*minor)));
}
