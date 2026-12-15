@group(1) @binding(0) var Film0:texture_2d<f32>;
@group(1) @binding(1) var Film1:texture_2d<f32>;
@group(1) @binding(2) var Film2:texture_2d<f32>;
@group(1) @binding(3) var Film3:texture_2d<f32>;
@group(1) @binding(4) var Film4:texture_2d<f32>;
@group(1) @binding(5) var Film5:texture_2d<f32>;
@group(1) @binding(6) var Film6:texture_2d<f32>;
@group(1) @binding(7) var Film7:texture_2d<f32>;

@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(f32(i&1u)*4.-1.,f32(i&2u)*2.-1.,0.,1.);
}

@fragment fn reduce(@builtin(position) pos:vec4f)->@location(0) vec4f {
    // View scales round up, mip chains round down. Fill any padded edge
    // with the last valid value and exclude it from subsequent filtering.
    let src=max(vec2u(1),textureDimensions(Film0)>>vec2u({{LEVEL}}u-1u));
    let dst=max(vec2u(1),src/2u);
    let st=min(pos.xy,vec2f(dst)-.5)*(vec2f(src)/vec2f(dst))-.5;
    let lo=vec2u(st);
    let hi=min(lo+1u,src-1u);
    let f=fract(st);
    let a=mix(textureLoad({{SOURCE}},lo,0),textureLoad({{SOURCE}},vec2u(hi.x,lo.y),0),f.x);
    let b=mix(textureLoad({{SOURCE}},vec2u(lo.x,hi.y),0),textureLoad({{SOURCE}},hi,0),f.x);
    return mix(a,b,f.y);
}
