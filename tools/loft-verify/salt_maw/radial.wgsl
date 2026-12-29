{{CYCLES}}
struct SheetPoint { point:vec4f, light:vec4f }
@group(1) @binding(0) var<storage,read_write> SheetPoints:array<SheetPoint>;
@group(1) @binding(1) var<storage,read_write> Radial:array<vec4f>;
@compute @workgroup_size(64) fn deposit(@builtin(global_invocation_id) id:vec3u) {
    let i=id.x;
    let a=6.283185307*f32(i%192u)/192.;
    let radius=.1/sin(3.141592654/192.);
    let p=vec3f(radius*cos(a),.2*f32(i/192u),radius*sin(a));
    let flux=select(0.,25.,i==80u*192u);
    SheetPoints[i]=SheetPoint(vec4f(p,.04),vec4f(vec3f(flux),1.));
    if i<4096u {
        let r=(f32(i)+.5)/256.;
        Radial[i]=vec4f(burley(vec3f(1.,.51,.27),r),r);
    }
}
@group(1) @binding(0) var<storage,read> SheetBlur:array<vec4f>;
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
@fragment fn display(@builtin(position) p:vec4f)->@location(0) vec4f {
    let i=(u32(p.x)+96u)%192u+(u32(p.y)%160u)*192u;
    let x=SheetBlur[i].rgb;
    return vec4f(x/(.015+x),1.);
}
