{{SCREEN}}
{{FILAMENT}}
@group(1) @binding(0) var hdr_tex:texture_2d<f32>;
@fragment fn display(@builtin(position) px:vec4f)->@location(0) vec4f {
    return vec4f({{GRADE}}(textureLoad(hdr_tex,vec2i(px.xy),0).rgb),1);
}
