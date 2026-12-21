// No scripted shove. The same rig stays standing if the volume misses.
fn ragdoll_time()->f32 {
    let t={{CLOCK}}();
    return select(frame.eye.w,t,t>=0.);
}
fn ragdoll_spawn(r:u32,t:f32)->RagdollSpawn {
    let x=array(1.25,2.00,2.90)[r];
    let tint=array(vec3f(.97,.255,.044),vec3f(.995,.674,.187),vec3f(.17,.757,.68))[r];
    return RagdollSpawn(vec3f(x,0,2.85),3.14159265,1e9,vec3f(0),1u,tint);
}
fn ragdoll_pose(r:u32,node:u32,t:f32)->vec3f {
    let spawn=ragdoll_spawn(r,t);
    let p=ragdoll_stand(spawn,node);
    // Carry the blade low behind the wrist so the foreleg meets the
    // defender first. Keep the actual wrist-to-tip length at handoff.
    if node==11u {
        let wrist=ragdoll_stand(spawn,6u);
        return wrist+distance(wrist,p)*normalize(vec3f(0,-.55,.84));
    }
    return p;
}
