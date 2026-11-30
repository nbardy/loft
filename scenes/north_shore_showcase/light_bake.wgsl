@compute @workgroup_size(64) fn cache_light(@builtin(global_invocation_id) gid:vec3u){
    let i=gid.x;
    if i>=65440u || PatchLighting[i].corner[0].back.w>0 {return;}
    var out:LightPatch;
    for(var j=0u;j<4u;j++){out.corner[j]=incident(Patches[i].p[j].xyz,Patches[i].n[j].xyz);}
    PatchLighting[i]=out;
}
