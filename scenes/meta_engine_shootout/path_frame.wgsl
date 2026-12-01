{{SCENE}}
{{SCREEN}}
{{PBRT}}
{{PATH}}
@fragment fn integrate(@builtin(position) px:vec4f)->@location(0) vec4f {
    let pixel=vec2u(px.xy);let dims=vec2f(frame.size.xy);
    // Integral f32 seeds up to 2^24-1 replay exactly through Loft parameters.
    let key=pathPixelKey(pixel,u32({{SEED}}()));
    let rotation=pathRotation(key ^ 0x5324dd19u);
    var total=vec3f(0);let spp=max(1u,u32({{SAMPLES}}()));
    for(var i=0u;i<spp;i++){
        let jitter=fract({{JITTER}}(pixel.x,pixel.y,i)+rotation);
        let rd=cameraRay(vec2f(pixel)+jitter,dims);
        total+=pathRadiance(eye(),rd,key,i);
    }
    return vec4f(total/f32(spp),1);
}
