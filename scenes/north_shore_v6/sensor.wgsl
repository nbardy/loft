@group(1) @binding(0) var SensorInput:texture_2d<f32>;
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array<vec2f,3>(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
@fragment fn expose(@builtin(position) xy:vec4f)->@location(0) vec4f {
    let p=vec2i(xy.xy);let hi=vec2i(frame.size.xy)-1;let c=textureLoad(SensorInput,p,0);
    let coc={{PUPIL}}*.5*f32(frame.size.y)/tan(.5*{{FOV}})*abs(1./{{FOCUS}}-1./max(.1,c.w));
    let step_px=clamp(i32(round(coc)),1,3);let x=vec2i(step_px,0);let y=x.yx;
    let ring=textureLoad(SensorInput,clamp(p+x,vec2i(0),hi),0).rgb+textureLoad(SensorInput,clamp(p-x,vec2i(0),hi),0).rgb
        +textureLoad(SensorInput,clamp(p+y,vec2i(0),hi),0).rgb+textureLoad(SensorInput,clamp(p-y,vec2i(0),hi),0).rgb;
    return vec4f({{GRADE}}(mix(c.rgb,.25*ring,.08+.53*smoothstep(.12,1.5,coc))),1);
}
