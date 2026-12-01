// SPDX-License-Identifier: Apache-2.0
// Jimenez 13-position downfilter, Karis luminance weighting and dual-filter
// reconstruction. See advances.realtimerendering.com/s2014/ (Jimenez).
@group(1) @binding(0) var {{SOURCE}}:texture_2d<f32>;
@group(1) @binding(1) var {{DETAIL}}:texture_2d<f32>;
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
fn tap(p:vec2i)->vec3f {
    return textureLoad({{SOURCE}},clamp(p,vec2i(0),vec2i(textureDimensions({{SOURCE}}))-1),0).rgb;
}
fn bilinear_half(p:vec2i)->vec3f {
    return .25*(tap(p)+tap(p+vec2i(1,0))+tap(p+vec2i(0,1))+tap(p+vec2i(1)));
}
fn weighted(c:vec3f, mass:f32)->vec4f {
    let w=mass/select(1.0,1.0+dot(c,vec3f(.2126,.7152,.0722)),{{KARIS}}!=0);
    return vec4f(c*w,w);
}
@fragment fn downsample(@builtin(position) pos:vec4f)->@location(0) vec4f {
    let p=vec2i(pos.xy)*2;
    let a=bilinear_half(p+vec2i(-2,-2)); let b=bilinear_half(p+vec2i(0,-2)); let c=bilinear_half(p+vec2i(2,-2));
    let d=bilinear_half(p+vec2i(-2,0));  let e=bilinear_half(p);              let f=bilinear_half(p+vec2i(2,0));
    let g=bilinear_half(p+vec2i(-2,2));  let h=bilinear_half(p+vec2i(0,2));  let i=bilinear_half(p+vec2i(2,2));
    let mid=(bilinear_half(p+vec2i(-1,-1))+bilinear_half(p+vec2i(1,-1))
            +bilinear_half(p+vec2i(-1,1))+bilinear_half(p+vec2i(1,1)))*.25;
    let sum=weighted(mid,.5)+weighted((a+b+d+e)*.25,.125)+weighted((b+c+e+f)*.25,.125)
           +weighted((d+e+g+h)*.25,.125)+weighted((e+f+h+i)*.25,.125);
    return vec4f(sum.rgb/sum.w,1);
}
// A separable radius-1.5 tent evaluated at the fine pixel's actual footprint.
fn tent(px:vec2f)->vec3f {
    let xy=px*vec2f(textureDimensions({{SOURCE}}))/vec2f(textureDimensions({{DETAIL}}))-.5;
    let p=vec2i(round(xy)); var sum=vec3f(0); var norm=0.0;
    for(var y=-1;y<=1;y++){for(var x=-1;x<=1;x++){
        let q=p+vec2i(x,y); let w=max(vec2f(0),1.5-abs(xy-vec2f(q)));
        sum+=tap(q)*(w.x*w.y); norm+=w.x*w.y;
    }}
    return sum/norm;
}
@fragment fn upsample(@builtin(position) px:vec4f)->@location(0) vec4f {
    return vec4f(mix(textureLoad({{DETAIL}},vec2i(px.xy),0).rgb,tent(px.xy),.65),1);
}
@fragment fn present(@builtin(position) px:vec4f)->@location(0) vec4f {
    // The broad lobe has already traversed three radius-1.5 tent levels.
    // The final native-pixel reconstruction uses a normalized radius-1 tent.
    let q=px.xy*vec2f(textureDimensions({{SOURCE}}))/vec2f(textureDimensions({{DETAIL}}))-.5;
    let p=vec2i(floor(q));let f=fract(q);
    let bloom=mix(mix(tap(p),tap(p+vec2i(1,0)),f.x),mix(tap(p+vec2i(0,1)),tap(p+1),f.x),f.y);
    let hdr=mix(textureLoad({{DETAIL}},vec2i(px.xy),0).rgb,bloom,clamp(f32({{SCATTER}}),0.0,1.0));
    let x=max(hdr,vec3f(0));
    // Linear display values: the sRGB attachment supplies the transfer curve.
    return vec4f(clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),vec3f(0),vec3f(1)),1);
}
