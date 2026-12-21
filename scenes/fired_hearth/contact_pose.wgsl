fn ragdoll_time() -> f32 { return {{CLOCK}}(); }
fn ragdoll_spawn(r:u32, t:f32) -> RagdollSpawn {
    return RagdollSpawn(vec3f(0),3.14159265,1e9,vec3f(0),1u,vec3f(1));
}
fn ragdoll_pose(r:u32, node:u32, t:f32) -> vec3f {
    return ragdoll_stand(ragdoll_spawn(r,t),node);
}
