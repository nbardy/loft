{{GRAIN_SPACE}}
fn curtain_depth(p:vec3f)->f32 {
    if frame.eye.w>=6.625 || {{COUPLING}}()<=0. {return 0.;}
    let q=sand_cell(p);
    if any(q<vec3f(0.)) || any(q.xy>=vec2f(127.)) {return 0.;}
    let v=min(q,vec3f(126.999));
    let i=sand_index(vec3u(v));
    let u=fract(v);
    let a=mix(SandDepth[i],SandDepth[i+1u],u.x);
    let b=mix(SandDepth[i+128u],SandDepth[i+129u],u.x);
    let c=mix(SandDepth[i+16384u],SandDepth[i+16385u],u.x);
    let d=mix(SandDepth[i+16512u],SandDepth[i+16513u],u.x);
    return mix(mix(a,b,u.y),mix(c,d,u.y),u.z);
}
