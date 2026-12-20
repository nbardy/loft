// The energy of the scattered light is stored premultiplied by extinction.
// Mixing the unweighted shadow instead would grow a black fringe around
// isolated grains at the edge of the plume.
fn light_cell(p:vec3i)->vec3f {
    if !voxel_in(p) {return vec3f(0,0,1);}
    let v=HazeField[voxel_id(p)];
    let levels=vec2f(vec2u(v.x&65535u,v.x>>16u));
    return vec3f(.125*levels/(65535.-levels),bitcast<f32>(v.y));
}
fn light_at(p:vec3f)->vec3f {
    let box=cloud_box();
    let cell=(p-box.xyz)/box.w-.5;
    let i=vec3i(floor(cell));
    if any(i<vec3i(-1)) || any(i>=EXTENT) {return vec3f(0,0,1);}
    let f=fract(cell);
    let a=mix(light_cell(i),light_cell(i+vec3i(1,0,0)),f.x);
    let b=mix(light_cell(i+vec3i(0,1,0)),light_cell(i+vec3i(1,1,0)),f.x);
    let c=mix(light_cell(i+vec3i(0,0,1)),light_cell(i+vec3i(1,0,1)),f.x);
    let d=mix(light_cell(i+vec3i(0,1,1)),light_cell(i+1),f.x);
    return mix(mix(a,b,f.y),mix(c,d,f.y),f.z);
}
