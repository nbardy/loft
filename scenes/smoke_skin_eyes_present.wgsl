@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array<vec2f,3>(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
@group(1) @binding(0) var StudyPlate:texture_2d<f32>;
@fragment fn present(@builtin(position) px:vec4f)->@location(0) vec4f {
    let size=vec2f(textureDimensions(StudyPlate));
    let viewport=vec2f(frame.size.xy);
    let scale=min(viewport.x/size.x,viewport.y/size.y);
    let p=(px.xy-.5*viewport)/scale+.5*size;
    if any(p<vec2f(0)) || any(p>=size) {return vec4f(.025,.029,.029,1);}
    if all(size==viewport) {return textureLoad(StudyPlate,vec2i(px.xy),0);}
    let q=p-.5; let i=vec2i(floor(q)); let w=fract(q);
    let hi=vec2i(size)-1;
    return mix(mix(textureLoad(StudyPlate,clamp(i,vec2i(0),hi),0),
                   textureLoad(StudyPlate,clamp(i+vec2i(1,0),vec2i(0),hi),0),w.x),
               mix(textureLoad(StudyPlate,clamp(i+vec2i(0,1),vec2i(0),hi),0),
                   textureLoad(StudyPlate,clamp(i+1,vec2i(0),hi),0),w.x),w.y);
}
