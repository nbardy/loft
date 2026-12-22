//@import "../core/frame_uniform.wgsl" as clock
// All weights and clip data are immutable. Each output has a single writer.
@group(1) @binding(0) var<storage,read> Motion:array<vec4f>;
@group(1) @binding(1) var<storage,read> Offsets:array<f32>;
@group(1) @binding(2) var<storage,read> Encoder:array<vec2f>;
@group(2) @binding(0) var<storage,read_write> Hidden:array<f32>;
@group(1) @binding(3) var<storage,read> Rest:array<vec4f>;
@group(1) @binding(4) var<storage,read> Expressions:array<f32>;
@group(1) @binding(5) var<storage,read> Basis:array<vec4f>;
@group(1) @binding(6) var<storage,read> Activations:array<f32>;
@group(2) @binding(1) var<storage,read_write> Body:array<vec4f>;

fn sample_base()->u32 {
    return u32(clamp(round(clock::frame.eye.w*30.),0.,95.))*588u;
}
@compute @workgroup_size(64)
fn excite(@builtin(global_invocation_id) id:vec3u) {
    let i=id.x;
    if i>=3000u {return;}
    let base=sample_base();
    var a=0.;
    for(var j=u32(Offsets[i]);j<u32(Offsets[i+1u]);j++){
        let w=Encoder[j];
        let k=u32(w.y);
        a+=w.x*Motion[base+k/4u][k%4u];
    }
    Hidden[i]=max(a,0.);
}
@compute @workgroup_size(64)
fn articulate(@builtin(global_invocation_id) id:vec3u) {
    let i=id.x;
    if i>=18439u {return;}
    let base=sample_base();
    let v=Rest[i*6u];
    let end=u32(v.w)+u32(Rest[i*6u+5u].x);
    var d=vec3f(0);
    for(var j=u32(v.w);j<end;j++){
        let w=Basis[j];
        d+=w.xyz*Activations[u32(w.w)];
    }
    // Apply both types of offset in bind space, *before* blending joint transforms.
    var p=vec4f(v.xyz+d,1);
    for(var j=0u;j<72u;j++){
        let a=Motion[base+188u+j/4u][j%4u];
        if a!=0. {
            let k=3u*(72u*i+j);
            p+=vec4f(Expressions[k],Expressions[k+1u],Expressions[k+2u],0.)*a;
        }
    }
    var q=vec3f(0);
    for(var k=0u;k<8u;k++){
        let w=Rest[i*6u+3u+k/4u][k%4u];
        if w>0. {
            let joint=u32(Rest[i*6u+1u+k/4u][k%4u]);
            let j=base+206u+joint*3u;
            q+=w*vec3f(dot(Motion[j],p),dot(Motion[j+1u],p),dot(Motion[j+2u],p));
        }
    }
    Body[i]=vec4f(q,length(d));
}
