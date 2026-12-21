@group(1) @binding(0) var<storage,read> Clearance:array<vec4f>;
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(f32(i&1u)*4.-1.,f32(i&2u)*2.-1.,0.,1.);
}
// Read from the bottom left. A fine grid marks 1/4 stride and 0.5 m.
// Amber is a radius candidate. Red requires a node centre inside the hide.
@fragment fn show(@builtin(position) p:vec4f)->@location(0) vec4f {
    let uv=p.xy/vec2f(frame.size.xy);
    let q=vec2f(uv.x,1.-uv.y);
    let key=vec2u(round(q*vec2f(256,120)));
    let sampleRow=Clearance[key.x+257u*key.y];
    let cold=mix(vec3f(.018,.026,.039),vec3f(.068,.17,.19),exp(-4.*max(0.,sampleRow.x)));
    let color=select(select(cold,vec3f(.95,.55,.119),sampleRow.x<=0.),vec3f(.68,.114,.05),sampleRow.y<=0.);
    let tick=abs(fract(q*vec2f(4,6)+.5)-.5)*vec2f(frame.size.xy)/vec2f(4,6);
    return vec4f(color+.085*(1.-smoothstep(.24,1.,min(tick.x,tick.y))),1.);
}
