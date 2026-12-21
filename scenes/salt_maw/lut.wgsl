{{STOCK}}
@group(1) @binding(0) var<storage,read_write> Grade:array<u32>;
@compute @workgroup_size(64) fn bake_print(@builtin(global_invocation_id) id:vec3u){
    let i=id.x;
    if i>=35937u {return;}
    let p=vec3f(vec3u(i%33u,(i/33u)%33u,i/1089u))/32.;
    let q=vec3u(round(1023.*saturate(print_stock(p,u32(round({{FILM}}().x))))));
    Grade[i]=q.x|(q.y<<10u)|(q.z<<20u);
}
