// Import directional_irradiance.wgsl first. For broad reflections recover
// bands 1 and 2 by dividing by the Lambert factors (2/3, 1/4). Apply a
// spherical Gaussian to the recovered radiance. Its band weights are
// exp(-l(l+1)σ²/2), with σ ≈ 1.95 · perceptualRoughness² radians.
// High-frequency sources still require direct lighting or a ray.
fn glossy_radiance(sh:DiffuseSH,r:vec3f,rough:f32)->vec3f {
    let linear=sh.x*r.x+sh.y*r.y+sh.z*r.z;
    let quadratic=sh.xx*(r.x*r.x-1./3.)+sh.yy*(r.y*r.y-1./3.)
        +sh.xy*r.x*r.y+sh.yz*r.y*r.z+sh.zx*r.z*r.x;
    let keep=exp(-3.8*rough*rough*rough*rough);
    let detail=1.5*keep*linear+4.*keep*keep*keep*quadratic;
    return max(vec3f(0.),sh.mean+detail);
}
