struct BankVertex { pos:vec4f, data:vec4f }
// Six words per submitted vertex. Keep the positions at full precision
// so a root computed from the triangle cannot drift on a moving camera.
struct Vertex { x:f32, y:f32, z:f32, tag:u32, normal:u32, chart:u32 }
// The wide scene fits in a 32.768 m cube. A 20-bit fixed-point coordinate
// steps by 31.25 micrometres. Capabilities left in the other four fields
// are twelve bits per octahedral coordinate, eleven per UV axis and
// twenty-two for the tag. Losing the high bits would turn flowers and
// aquatic leaves into opaque rocks or empty triangles.
// Keep the near study in the full-precision table for millimetre closeups.
fn pack_bank(v:BankVertex)->vec4u {
    let xyz=vec3u(round((v.pos.xyz+16.384)*32000.));
    let code=vec4u(xyz,u32(v.pos.w));
    let uv=vec4f(.5+.5*v.data.xy,v.data.zw);
    let upper=vec4u(round(saturate(uv)*vec4f(4095.,4095.,2047.,2047.)));
    let high=code.w>>20u;
    // Each UV word has exactly one free bit. Repeating tag bit 20 in
    // both words used to force bit 10 of the second UV coordinate high.
    let tag=vec4u(0u,0u,(high&1u)<<31u,(high&2u)<<30u);
    return (code&vec4u(1048575u))|(upper<<vec4u(20u))|tag;
}
fn unpack_bank(bits:vec4u)->Vertex {
    let code=bits&vec4u(1048575u);
    let p=vec3f(code.xyz)*(1./32000.)-16.384;
    let top=bits>>vec4u(20u);
    let uv=vec4f(top&vec4u(4095u,4095u,2047u,2047u))/vec4f(4095.,4095.,2047.,2047.);
    let high=(bits.z>>31u)|((bits.w>>30u)&2u);
    return Vertex(p.x,p.y,p.z,code.w|(high<<20u),pack2x16snorm(uv.xy*2.-1.),pack2x16unorm(uv.zw));
}
