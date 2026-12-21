// Premultiply light by extinction before interpolation. Interpolating
// unweighted shadow makes a dark fringe at the edge of an isolated puff.
fn light_cell(p:vec3i,layer:u32)->vec3f {
    if !voxel_in(p) {return vec3f(0,0,1);}
    let v=HazeField[layer*CLOUD_CELLS+voxel_id(p)];
    let levels=vec2f(vec2u(v.x&65535u,v.x>>16u));
    return vec3f(.125*levels/(65535.-levels),bitcast<f32>(v.y));
}
fn sample_cloud(p:vec3f,layer:u32)->vec3f {
    let box=cloud_box(layer);
    let cell=(p-box.xyz)/box.w-.5;
    let i=vec3i(floor(cell));
    if any(i<vec3i(-1)) || any(i>=EXTENT) {return vec3f(0,0,1);}
    let f=fract(cell);
    let a=mix(light_cell(i,layer),light_cell(i+vec3i(1,0,0),layer),f.x);
    let b=mix(light_cell(i+vec3i(0,1,0),layer),light_cell(i+vec3i(1,1,0),layer),f.x);
    let c=mix(light_cell(i+vec3i(0,0,1),layer),light_cell(i+vec3i(1,0,1),layer),f.x);
    let d=mix(light_cell(i+vec3i(0,1,1),layer),light_cell(i+1,layer),f.x);
    return mix(mix(a,b,f.y),mix(c,d,f.y),f.z);
}
fn light_at(p:vec3f)->vec3f {
    let live=HazeField[2u*CLOUD_CELLS];
    if live.x==0u {
        if live.y==0u {return vec3f(0,0,1);}
        return sample_cloud(p,1u);
    }
    let a=sample_cloud(p,0u);
    if live.y==0u {return a;}
    // Each field has already seen its own shadow at its own pitch.
    // Illuminate it through the other field once, even on the boundary.
    let b=sample_cloud(p,1u);
    return vec3f(a.x+b.x,a.y*b.z+b.y*a.z,a.z*b.z);
}
