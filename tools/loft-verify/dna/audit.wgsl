// Values from the synthetic control sequence in verify.py.
@group(1) @binding(0) var<storage,read> Neutral:array<vec4f>;
@group(1) @binding(1) var<storage,read> Pose:array<vec4f>;

@vertex fn screen(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}

@fragment fn compare(@builtin(position) p:vec4f) -> @location(0) vec4f {
    let row = u32(p.x) % 34u;
    let joint = u32(p.y) % 10u;
    let ok = all(Neutral[joint*3u+2u] == vec4f(1,1,1,0))
        && all(Pose[row] == Pose[68u+row])
        && all(Pose[64u] == vec4f(.375,.125,0,0))
        && all(Pose[65u] == vec4f(.625,.5,0,0))
        && all(Pose[66u] == vec4f(.75,.5,.25,.5));
    return select(vec4f(1,0,0,1),vec4f(0,1,0,1),ok);
}
