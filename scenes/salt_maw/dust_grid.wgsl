// The low layer belongs to the landscape. Unlike the local particle
// volume it does not move to the second vent during a crossing.
const LOW_MIN=vec3f(-102.,-9.,-74.);
const LOW_CELLS=vec3i(128,24,112);
const LOW_PITCH=1.5;
fn low_index(p:vec3i)->u32 {
    return u32(p.x+128*(p.y+24*p.z));
}
fn low_point(p:vec3i)->vec3f {
    return LOW_MIN+(vec3f(p)+.5)*LOW_PITCH;
}
