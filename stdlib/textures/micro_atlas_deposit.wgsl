// +X/+Y follow increasing texel indices. Relief uses texel units throughout
// the atlas, so seam derivatives, horizons and parallax share one metric.
const ATLAS_PITCH_M = f32({{PITCH_M}});
const_assert ATLAS_PITCH_M > 0.;
@group(1) @binding(0) var<storage,read> MicroAtlasReady:array<u32>;
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    if MicroAtlasReady[0]!=0u {return vec4f(3,3,0,1);}
    return vec4f(array<vec2f,3>(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
struct Specimen {
    @location(0) color_height:vec4f,
    @location(1) slope_width:vec4f
}
fn atlas_pack(color:vec3f,h_m:f32,n:vec3f,r:f32,ao:f32)->Specimen {
    return Specimen(vec4f(color,h_m/ATLAS_PITCH_M),vec4f(n.xy/max(n.z,.001),r*r*r*r,ao));
}
{{RECIPE}}
@fragment fn deposit(@builtin(position) px:vec4f)->Specimen {
    let row=u32(px.y)/544u;
    let uv=vec2u(px.xy)-vec2u(0,544u*row);
    return atlas_patch(row,(vec2f(uv)+.5)*ATLAS_PITCH_M,uv);
}
