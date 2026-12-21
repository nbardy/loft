{{RULING}}
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
@fragment fn chart(@builtin(position) p:vec4f)->@location(0) vec4f {
    let tests=array(vec2f(.0002,.0001),vec2f(.0021,0.),vec2f(.101,.018),vec2f(.224,.224),
        vec2f(-.493,.417),vec2f(.5,0.),vec2f(.53,.00039),vec2f(.5,.0004),
        vec2f(.001,-.51),vec2f(.789,.314),vec2f(1.,-.25),vec2f(.844,1.015),
        vec2f(2.632,-.614),vec2f(4.218,9.375),vec2f(.771,31.97),vec2f(41.5,-24.671));
    let slope=tests[u32(p.y)/9u];
    let ink=f32(u32(p.y)%9u)*.125;
    let phase=(p.x-.5)/256.-.5;
    let code=u32(round(line_screen(phase,slope,ink)*65535.));
    let data=vec3f(f32(code&255u),f32(code>>8u),f32(u32(p.x)&255u))/255.;
    return vec4f(select(data/12.92,pow((data+.055)/1.055,vec3f(2.4)),data>vec3f(.04045)),1.);
}
