@vertex fn screen(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}

@fragment fn arrivals(@builtin(position) p:vec4f) -> @location(0) vec4f {
    let uv = p.xy / vec2f(frame.size.xy);
    let offset = vec3f(8.*(uv.x-.5), .25, 1.);
    let flight = {{PATH}}(offset, step(.5,uv.y), 2.);
    // Two magnified ear traces. Red arrives first at the left, cyan at the right.
    let y = fract(uv.y*2.);
    let trace = 1.-smoothstep(vec2f(.004),vec2f(.016),abs(y-70.*flight.xy));
    let transmission = flight.w/17000.;
    return vec4f(flight.z * (trace.x*vec3f(1.,.16,.05)+trace.y*vec3f(.04,.5,1.)) +
                 vec3f(.015,.025,.055)*transmission,1.);
}
