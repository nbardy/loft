// Cell centres in metres. The 96 by 72 m terrain patch fits inside with
// four spare metres on either side in Z for the wind-driven spray.
const ORIGIN=vec3f(-56.,-8.,-40.);
const EXTENT=vec3i(96,64,80);
fn voxel_in(p:vec3i)->bool {return all(p>=vec3i(0)) && all(p<EXTENT);}
fn voxel_id(p:vec3i)->u32 {return u32(p.x+96*p.y+6144*p.z);}
