const EXTENT=vec3i(96,64,80);
fn cloud_box()->vec4f {
    // The two events are separated in time. Use the same cells for a
    // second, smaller volume once the first shower has come to rest.
    if frame.eye.w<7. || plume().w>2.5 {return vec4f(-56.,-8.,-40.,1.);}
    let dx=plume().x;
    let origin=vec3f(-31.5,6.11,1.1)-.5*dx*vec3f(EXTENT);
    return vec4f(origin,dx);
}
fn voxel_in(p:vec3i)->bool {return all(p>=vec3i(0)) && all(p<EXTENT);}
fn voxel_id(p:vec3i)->u32 {return u32(p.x+96*p.y+6144*p.z);}
