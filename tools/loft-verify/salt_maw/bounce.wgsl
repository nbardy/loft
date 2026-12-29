struct VertexLamp { position:vec4f, axis:vec4f, albedo:vec4f, source:vec4f }
struct IrradianceSlope { x:vec4f, y:vec4f, z:vec4f }
@group(1) @binding(0) var<storage,read_write> VertexLamps:array<VertexLamp>;
@group(1) @binding(1) var<storage,read_write> QuadBvh:array<vec4u>;
@compute @workgroup_size(64) fn receivers(@builtin(global_invocation_id) id:vec3u){
    let i=id.x;
    if i>=97u {return;}
    if i==0u {QuadBvh[0]=vec4u(0);}
    let z=f32(i)/48.-1.;
    let r=sqrt(max(0.,1.-z*z));
    let a=f32(i)*2.39996323;
    let axis=normalize(vec3f(r*cos(a),r*sin(a),z));
    VertexLamps[i]=VertexLamp(vec4f(0.),vec4f(axis,.01),vec4f(1.),vec4f(0.));
}

@group(1) @binding(0) var<storage,read> MeshGradient:array<IrradianceSlope>;
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
@fragment fn preview(@builtin(position) p:vec4f)->@location(0) vec4f {
    let g=MeshGradient[u32(p.x)%97u];
    return vec4f(.5+g.x.xyz+g.y.xyz+g.z.xyz,1.);
}
