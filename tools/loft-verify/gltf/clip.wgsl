//@import "../../../stdlib/core/frame_uniform.wgsl" as sys
// Four equally spaced samples of Cesium RiggedFigure in a 4:1 view.
@group(1) @binding(0) var<storage,read> Positions:array<vec4f>;
@group(1) @binding(1) var<storage,read> Corners:array<f32>;
struct Vertex {
    @builtin(position) clip:vec4f,
    @location(0) normal:vec3f,
}
fn at_index(i:u32,t:u32)->vec3f {
    return Positions[370u*t+u32(Corners[i])].xyz;
}
@vertex fn pose(@builtin(vertex_index) id:u32)->Vertex {
    let slot=id/768u;
    let t=10u*slot;
    let i=id%768u;
    let start=i-i%3u;
    let a=at_index(start,t);
    let n=normalize(cross(at_index(start+1u,t)-a,at_index(start+2u,t)-a));
    let p=at_index(i,t);
    let aspect=f32(sys::frame.size.y)/f32(sys::frame.size.x);
    return Vertex(vec4f((f32(slot)-1.5)*.5+p.x*1.2*aspect,(p.y-.745)*1.2,.5-p.z,1.),n);
}
@fragment fn lit(v:Vertex)->@location(0) vec4f {
    let sun=max(dot(v.normal,normalize(vec3f(-.45,.8,.7))),0.);
    return vec4f(vec3f(.075,.123,.19)+vec3f(.76,.53,.31)*sun,1.);
}
