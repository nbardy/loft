{{CANOPY}}
{{SITE}}
{{GEOMETRY}}
{{LAYERS}}
{{FOLIAGE}}
{{OPTICS}}
{{LOCAL_LIGHTS}}
{{BILATERAL}}
@group(2) @binding(3) var GtaoHalf:texture_2d<f32>;
@fragment fn display(in:LocalVertex)->@location(0) vec4f {
    let p=vec2i(in.pos.xy);let hit=textureLoad(vis_tex,p,0).xy;
    let missing=hit.y==0u || hit.x==LOFT_EMPTY;
    if {{NORMAL}}u==1u {return vec4f(select(textureLoad(hdr_tex,p,0).rgb,vec3f(0),missing),1);}
    if missing {return vec4f({{GRADE}}(env_radiance(frame.eye.xyz,loft_ray(in.pos.xy))),1);}
    let ao=gtao_resolved(p,GtaoHalf,hdr_tex,vis_tex);
    return vec4f({{GRADE}}(local_lit(in,ao).rgb),1);
}
