// Bind SandHistory as vec2f rows. The second component records the net
// volume from neighbour exchanges on that tick.
fn sand_profile(site:u32,r:f32,seconds:f32)->vec2f {
    let tick=clamp(seconds*24.,0.,312.);
    let bin=clamp(2.*r-.5,0.,127.);
    let idx=128u*(313u*site+min(u32(tick),311u))+min(u32(bin),126u);
    let a=bin-f32(min(u32(bin),126u));
    let b=tick-f32(min(u32(tick),311u));
    let lo=mix(SandHistory[idx],SandHistory[idx+1u],a);
    let hi=mix(SandHistory[idx+128u],SandHistory[idx+129u],a);
    return mix(lo,hi,b);
}
fn ballistic_grain(origin:vec3f,velocity:vec3f,age:f32)->vec3f {
    return origin+velocity*age-vec3f(0,4.905*age*age,0);
}
