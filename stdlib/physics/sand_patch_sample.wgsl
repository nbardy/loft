// Bind SandPatch as an array of vec2f. The outer half cell feathers to a
// zero ghost row, so integrated bilinear height has the same volume as the
// finite volumes. There is no clamping of an edge cell out to infinity.
fn patch_cell(xy:vec2i,t:u32)->vec2f {
    if any(xy<vec2i(0)) || any(xy>=vec2i(64,48)) {return vec2f(0);}
    return SandPatch[3072u*t+u32(xy.y*64+xy.x)];
}
fn patch_tick(p:vec2i,d:vec2f,t:u32)->vec2f {
    let a=mix(patch_cell(p,t),patch_cell(p+vec2i(1,0),t),d.x);
    let b=mix(patch_cell(p+vec2i(0,1),t),patch_cell(p+1,t),d.x);
    return mix(a,b,d.y);
}
fn sand_patch_sample(xz:vec2f,sec:f32,region:vec4f)->vec2f {
    let u=(xz-region.xy)/region.z+vec2f(31.5,23.5);
    let p=vec2i(floor(u));
    let d=fract(u);
    let t=clamp(sec*24.,0.,312.);
    let n=min(311u,u32(t));
    return mix(patch_tick(p,d,n),patch_tick(p,d,n+1u),t-f32(n));
}
