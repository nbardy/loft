struct Camera {
    aim:vec3f, right:vec3f, up:vec3f, back:vec3f,
    h:f32, focal:f32, near:f32, depth:f32, pupil:vec2f, focus:f32, jitter:vec2f
}
fn camera_origin(c:Camera)->vec3f {
    return c.aim+c.back*c.h*c.focal+c.pupil.x*c.right+c.pupil.y*c.up;
}
fn camera_ray(c:Camera,uv:vec2f)->vec3f {
    let v=uv+c.jitter-c.pupil*(c.focal/c.focus);
    return normalize(v.x*c.right+v.y*c.up-c.focal*c.back);
}
fn camera_range(c:Camera,z:f32,dir:vec3f)->f32 {
    return (c.near*c.depth/(c.depth-z))/dot(-c.back,dir);
}
fn project(p:vec3f)->vec4f {
    let c=camera();
    let d=p-c.aim;
    let z=c.h*c.focal-dot(c.back,d);
    // Off-axis projection through a common focal plane. Subtracting
    // the offset without the shear would move the mark between samples.
    let q=vec2f(dot(d,c.right),dot(d,c.up))+c.pupil*(z/c.focus-1.);
    let xy=2.*(c.focal*q-z*c.jitter)*vec2f(f32(frame.size.y)/f32(frame.size.x),1.);
    return vec4f(xy,(z-c.near)*c.depth,z);
}
