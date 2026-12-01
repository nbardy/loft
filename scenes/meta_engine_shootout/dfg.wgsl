{{FILAMENT}}
{{SCREEN}}
// Sample at texel centres in NoV and perceptual roughness, just like cmgen.
@fragment fn integrateDFG(@builtin(position) px:vec4f)->@location(0) vec4f {
    let uv=px.xy/64.0;return vec4f(fil_dfg(uv.x,uv.y),0,1);
}
