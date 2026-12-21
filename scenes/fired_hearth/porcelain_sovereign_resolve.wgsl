@group(2) @binding(0) var IncenseHdr: texture_2d<f32>;

@vertex
fn screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4<f32> {
  let p = array(vec2<f32>(-1,-1), vec2<f32>(3,-1), vec2<f32>(-1,3));
  return vec4<f32>(p[i], 0, 1);
}

fn sampleHdr(p:vec2i)->vec3f {
    return textureLoad(IncenseHdr,clamp(p,vec2i(0),vec2i(textureDimensions(IncenseHdr))-1),0).rgb;
}
fn brightness(c:vec3f)->f32 {return sqrt(max(0.,dot(c,vec3f(.2126,.7152,.0722))));}

@fragment
fn resolve_smoke(@builtin(position) pos:vec4f)->@location(0) vec4f {
    let p=vec2i(pos.xy);
    let src=textureLoad(IncenseHdr,p,0);
    if {{SMOOTH_EDGES}}u==0u {return src;}
    // Resolve along the quieter direction. Keep smooth glazes and the
    // normal/depth diagnostic untouched, and limit isolated HDR glints.
    let a=sampleHdr(p-vec2i(1,0));
    let b=sampleHdr(p+vec2i(1,0));
    let c=sampleHdr(p-vec2i(0,1));
    let d=sampleHdr(p+vec2i(0,1));
    let x=abs(brightness(a)-brightness(b));
    let y=abs(brightness(c)-brightness(d));
    let near=mix(.5*(a+b),.5*(c+d),(.03+x)/(.06+x+y));
    let l=brightness(src.rgb);
    let detail=abs(l-brightness(near));
    let amount=.39*smoothstep(.055,.32,detail);
    return vec4f(mix(src.rgb,near,amount),src.a);
}
