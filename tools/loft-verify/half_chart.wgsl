@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
@fragment fn chart(@builtin(position) p:vec4f)->@location(0) vec4f {
    let j=min(491520u,u32(p.y)*512u+u32(p.x));
    // The attachment can round to half on adapters without shader
    // half arithmetic. Carry all fifteen fraction bits in f32.
    let power=j>>15u;
    let bits=((power+112u)<<23u)|((j&32767u)<<8u);
    let v=select(f32(j)/536870912.,bitcast<f32>(bits),power>0u);
    return vec4f(v,v,v,1.);
}
