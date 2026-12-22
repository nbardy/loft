const EXTENT=vec3i(96,64,80);
const CLOUD_CELLS=491520u;
fn cloud_box(layer:u32)->vec4f {
    if layer==0u {return outer_cloud();}
    if plume().w>2.5 {return vec4f(-56.,-8.,-40.,1.);}
    let dx=plume().x;
    let origin=vec3f(-31.5,6.11,1.1)-.5*dx*vec3f(EXTENT);
    return vec4f(origin,dx);
}
fn voxel_in(p:vec3i)->bool {return all(p>=vec3i(0)) && all(p<EXTENT);}
fn voxel_id(p:vec3i)->u32 {return u32(p.x+96*p.y+6144*p.z);}

// Fade the transfer before a packet reaches the finite reconstruction
// support. The remaining area stays in its original ballistic footprint.
fn veil_share(p:vec3f,box:vec4f)->f32 {
    let q=abs(p-box.xyz-vec3f(0.,64.*box.w,0.));
    let margin=box.w*vec3f(80,64,80)-q;
    return smoothstep(1.7,6.9,min(margin.x,min(margin.y,margin.z)));
}
