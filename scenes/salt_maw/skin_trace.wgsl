@group(1) @binding(0) var<storage,read_write> SkinTrace:array<vec4f>;
{{CHART}}
// Sample 80 of the same angular intervals as the final 240-sided
// mantle and every fourth axial ring. This is a material chart, so a
// row follows the same patch of worn flank between exposures.
@compute @workgroup_size(128) fn mark_skin(@builtin(global_invocation_id) id:vec3u){
    let i=id.x;
    if i>=2729360u || FlightStamp[9].x<.5 || FlightStamp[3].w<4.5 {return;}
    let tick=i/8720u;
    let j=i%8720u;
    let pose=fitted_pose(1u+tick,f32(tick)/12.);
    // Include the bevel that lands before the outside of the sleeve.
    let y=f32(j/80u);
    let p=mantle(f32(j%80u)/80.,min(4.*y,200.+2.*y),pose);
    let relief=screw_ridge(p.uv.x,p.uv.y);
    SkinTrace[i]=vec4f(p.pos.xyz,relief.y*relief.w);
}
