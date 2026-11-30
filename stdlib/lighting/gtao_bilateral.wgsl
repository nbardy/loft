fn gtao_resolved(pixel:vec2i,half_tex:texture_2d<f32>,color_tex:texture_2d<f32>,visibility_tex:texture_2d<u32>)->vec4f {
    let p=pixel;let col=textureLoad(color_tex,p,0);let v=textureLoad(visibility_tex,p,0).xy;
    if v.x==LOFT_EMPTY || v.y==0u{return col;}
    let z=bitcast<f32>(v.y);let half_px=p/2;let limit=vec2i(textureDimensions(half_tex))-1;
    var rgb=vec3f(0.001);var norm=0.001;
    for(var y=-1;y<=1;y++){for(var x=-1;x<=1;x++){
        let q=clamp(half_px+vec2i(x,y),vec2i(0),limit);let h=textureLoad(half_tex,q,0);
        let sep=vec2f(q*2+1-p);let w=exp(-abs(h.w-z)/(0.012+0.018*z)-0.25*dot(sep,sep));
        rgb+=w*h.rgb;norm+=w;
    }} return vec4f(col.rgb*rgb/norm,col.a);
}
