// Prints probe.wgsl's Probe words as pixels for probe.loft.
@group(1) @binding(0) var<storage,read> Probe: array<u32>;

@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(f32(i&1u)*4.-1.,f32(i&2u)*2.-1.,0.,1.);
}
// Two pixels per word: the low 24 bits, then the high 8 in red. The target
// is sRGB, so write the linear value that encodes to each exact byte.
fn decode(b:u32)->f32 {
    let c=f32(b)/255.;
    return select(c/12.92,pow((c+.055)/1.055,2.4),c>.04045);
}
@fragment fn show(@builtin(position) p:vec4f)->@location(0) vec4f {
    let k=u32(p.y)*2048u+u32(p.x);
    let w=k/2u;
    if w>=arrayLength(&Probe) {return vec4f(0.,0.,0.,1.);}
    let word=Probe[w];
    let bytes=select(vec3u(word&255u,(word>>8u)&255u,(word>>16u)&255u),vec3u(word>>24u,0u,0u),(k&1u)==1u);
    return vec4f(decode(bytes.x),decode(bytes.y),decode(bytes.z),1.);
}
