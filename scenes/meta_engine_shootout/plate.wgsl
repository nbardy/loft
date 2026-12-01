{{SCREEN}}
{{FILAMENT}}
@group(1) @binding(0) var FilamentPanel:texture_2d<f32>;
@group(1) @binding(1) var OpenPbrPanel:texture_2d<f32>;
@group(1) @binding(2) var PbrtPanel:texture_2d<f32>;
@group(1) @binding(3) var ApexPanel:texture_2d<f32>;
@fragment fn compare(@builtin(position) px:vec4f)->@location(0) vec4f {
    let uv=px.xy/vec2f(frame.size.xy);let coord=vec2i(fract(uv*2)*vec2f(textureDimensions(FilamentPanel)));
    var linear:vec3f;
    if uv.y<.5 {
        if uv.x<.5 {linear=textureLoad(FilamentPanel,coord,0).rgb;}
        else {linear=textureLoad(OpenPbrPanel,coord,0).rgb;}
    } else {
        if uv.x<.5 {linear=textureLoad(PbrtPanel,coord,0).rgb;}
        else {linear=textureLoad(ApexPanel,coord,0).rgb;}
    }
    return vec4f(fil_agx(linear),1);
}
