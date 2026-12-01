// Fold a 16 mm overscan apron into each 256 mm specimen. Include the
// derivative of the blend in the tangent slope so the wrap is continuous.
@group(1) @binding(0) var RawColor:texture_2d<f32>;
@group(1) @binding(1) var RawSlope:texture_2d<f32>;
@group(1) @binding(2) var SurfaceColor:texture_storage_2d<rgba16float,write>;
@group(1) @binding(3) var SurfaceSlope:texture_storage_2d<rgba16float,write>;
@group(1) @binding(4) var<storage,read> CraftReady:array<u32>;
struct Fields { color:vec4f,slope:vec4f }
fn raw_at(p:vec2i)->Fields {
    return Fields(textureLoad(RawColor,p,0),textureLoad(RawSlope,p,0));
}
fn join(a:Fields,b:Fields,w:f32,dw:vec2f)->Fields {
    let slope=mix(a.slope,b.slope,w);
    return Fields(mix(a.color,b.color,w),vec4f(slope.xy-(b.color.a-a.color.a)*dw,slope.zw));
}
fn strip(p:vec2i,t:f32)->Fields {
    let a=raw_at(p);
    if p.x>=32 {return a;}
    return join(raw_at(p+vec2i(512,0)),a,t*t*(3.-2.*t),vec2f(6.*t*(1.-t)/16.,0));
}
@compute @workgroup_size(64) fn wrap(@builtin(global_invocation_id) g:vec3u) {
    if CraftReady[0]!=0u {return;}
    for(var i=g.x;i<1048576u;i+=16384u){
        let tile=i/262144u;let local=vec2i(vec2u(i%512u,(i/512u)%512u));
        let t=clamp((vec2f(local)+.5)/32.,vec2f(0),vec2f(1));
        let p=local+vec2i(0,544*i32(tile));var s=strip(p,t.x);
        if local.y<32 {
            s=join(strip(p+vec2i(0,512),t.x),s,t.y*t.y*(3.-2.*t.y),vec2f(0,6.*t.y*(1.-t.y)/16.));
        }
        let at=local+vec2i(0,i32(tile)*512);
        textureStore(SurfaceColor,at,s.color);
        textureStore(SurfaceSlope,at,vec4f(s.slope.xy,s.slope.z+.5*dot(s.slope.xy,s.slope.xy),s.color.a));
    }
}
