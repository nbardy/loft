{{GRAIN_SPACE}}
fn lit_sand(index:u32)->vec4f {
    let light=IntakeLight[index];
    let sigma=bitcast<f32>(light.y);
    let code=vec3f(vec3u(light.x&2047u,(light.x>>11u)&2047u,light.x>>22u));
    let source=.35*code/(vec3f(2048.,2048.,1024.)-code);
    return vec4f(sigma*source,sigma);
}

// Interpolate radiance times extinction, never the colour of an
// empty neighbour. The alpha channel is optical thickness per metre.
fn intake_sample(q:vec3f)->vec4f {
    if any(q<vec3f(0.)) || any(q>=vec3f(127.)) {return vec4f(0.);}
    let i=sand_index(vec3u(q));
    let u=fract(q);
    let a=mix(lit_sand(i),lit_sand(i+1u),u.x);
    let b=mix(lit_sand(i+128u),lit_sand(i+129u),u.x);
    let c=mix(lit_sand(i+16384u),lit_sand(i+16385u),u.x);
    let d=mix(lit_sand(i+16512u),lit_sand(i+16513u),u.x);
    return mix(mix(a,b,u.y),mix(c,d,u.y),u.z);
}
