// Radiance times extinction from the sun, sky and diffuse return.
fn wake_voxel(i:u32)->vec4f{
    let pair=HazeField[i];
    let encoded=4.*vec4f(unpack2x16unorm(pair.x),unpack2x16unorm(pair.y));
    return encoded*encoded;
}
fn wake_row(i:u32,x:f32)->vec4f{
    return mix(wake_voxel(i),wake_voxel(i+1u),x);
}
fn read_wake_cell(grid:vec3f)->vec4f{
    if any(grid<vec3f(0.)) || any(grid>=vec3f(159,159,127)) {return vec4f(0);}
    let u=fract(grid);
    let i=983041u+dot(vec3u(grid),vec3u(1,160,25600));
    let a=mix(wake_row(i,u.x),wake_row(i+160u,u.x),u.y);
    let b=mix(wake_row(i+25600u,u.x),wake_row(i+25760u,u.x),u.y);
    return mix(a,b,u.z);
}
fn read_wake(p:vec3f)->vec4f{
    return read_wake_cell(16.*p+vec3f(79.5,79.5,7.5));
}
