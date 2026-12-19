{{VIEW}}
{{GEOMETRY}}
@group(2) @binding(0) var<storage,read_write> Tree:array<vec4u>;
fn bvhRow(i:u32)->vec4u {return Tree[i];}
fn bvhStore(i:u32,w:vec4u){Tree[i]=w;}
fn bvhPoint(i:u32)->vec3f {
    // Retracted gear collapses to zero-area triangles in the hull.
    if i>=HULL_VERTICES && Lens[10].y==0. {return vec3f(0.);}
    return position(corner(i));
}
{{REFIT}}
@compute @workgroup_size(64)
fn refit(@builtin(global_invocation_id) id:vec3u,@builtin(num_workgroups) groups:vec3u) {
    meshRefit({{LAYER}}u,id.x,64u*groups.x);
}
