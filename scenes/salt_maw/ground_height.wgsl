// Locate an actual triangle of the 256 by 192 terrain even beyond
// the fine ground cells. The projected x and z knots are separable.
fn terrain_point(x:u32,z:u32)->vec3f {
    return Shell[150721u+x+257u*z].pos.xyz;
}
fn triangle_height(q:vec2f)->f32 {
    var x=0u;
    var z=0u;
    for(var stride=128u;stride>0u;stride>>=1u){
        if x+stride<256u && terrain_point(x+stride,0u).x<q.x {x+=stride;}
        if z+stride<192u && terrain_point(0u,z+stride).z<q.y {z+=stride;}
    }
    let a=terrain_point(x,z);
    let b=terrain_point(x+1u,z);
    let c=terrain_point(x,z+1u);
    let d=terrain_point(x+1u,z+1u);
    let t=saturate((q-a.xz)/(d.xz-a.xz));
    if t.x+t.y<=1. {return a.y*(1.-t.x-t.y)+b.y*t.x+c.y*t.y;}
    return d.y*(t.x+t.y-1.)+b.y*(1.-t.y)+c.y*(1.-t.x);
}
