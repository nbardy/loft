// SkinTrace holds the exact material chart used for the sweep. A clod
// in one groove keeps its two chart coordinates up to separation.
fn carried_at(latch:vec4f,tick:u32)->vec3f {
    let j=u32(latch.x);
    let i=tick*8720u+j;
    let k=i+1u-select(0u,80u,j%80u==79u);
    let a=SkinTrace[i].xyz;
    let b=SkinTrace[k].xyz;
    let c=SkinTrace[i+80u].xyz;
    let d=SkinTrace[k+80u].xyz;
    let n=cross((c-a)+(d-b),(b-a)+(d-c));
    let outward=n*inverseSqrt(max(1.e-10,dot(n,n)));
    return mix(mix(a,b,latch.y),mix(c,d,latch.y),latch.z)+.118*outward;
}
fn along_ridge(latch:vec4f,t:f32)->vec3f {
    let x=clamp(12.*t,0.,312.);
    let k=min(311u,u32(x));
    return mix(carried_at(latch,k),carried_at(latch,k+1u),x-f32(k));
}
