{{PATH}}
@group(1) @binding(1) var<storage,read> BurrowSpine:array<BurrowStation>;
fn arc_settings()->vec4f{return {{ARC}}();}
fn lens_settings()->vec4f{return {{LENS}}();}
fn stop_settings()->vec4f{return {{STOPS}}();}
fn channel_id()->f32{return {{MODE}}();}
fn stage_settings()->vec4f{return vec4f(0);}
fn event_time()->f32{return 0.;}
{{ORBIT}}
{{PROJECTION}}
{{SUN}}
fn camera()->Camera {
    let c=orbit();
    return Camera(c.aim,c.right,c.up,c.back,c.h,1.95,.25,1.0004,vec2f(0),1.95*c.h,vec2f(0));
}
struct Node { pos:vec4f, uv:vec4f }
@group(1) @binding(0) var<storage,read> Shell:array<Node>;
struct Fragment {
    @builtin(position) clip:vec4f,
    @location(0) pos:vec4f,
    @location(1) uv:vec4f,
    @location(2) normal:vec3f,
    @location(3) tangent:vec3f,
}
struct Address { start:u32, nx:u32, ny:u32, x:u32, y:u32 }
fn addr(i:u32)->Address {
    let k=i/6u;
    let d=array(vec2u(0,0),vec2u(1,0),vec2u(0,1),vec2u(1,0),vec2u(1,1),vec2u(0,1))[i%6u];
    if k<138240u {return Address(0u,240u,576u,k%240u+d.x,k/240u+d.y);}
    let t=k-138240u;
    return Address(139057u+81u*(t/64u),8u,8u,t%8u+d.x,(t/8u)%8u+d.y);
}
fn locate(a:Address)->u32 {return a.start+a.y*(a.nx+1u)+a.x;}
@vertex fn sun_vertex(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return key_clip(Shell[locate(addr(i))].pos.xyz);
}
@fragment fn shadow(){}
@vertex fn camera_vertex(@builtin(vertex_index) i:u32)->Fragment {
    let a=addr(i);
    let j=locate(a);
    let pt=Shell[j];
    let stride=a.nx+1u;
    let dxp=select(j+1u,select(j,j-a.nx+1u,a.start==0u),a.x==a.nx);
    let dxm=select(j-1u,select(j,j+a.nx-1u,a.start==0u),a.x==0u);
    let dx=Shell[dxp].pos.xyz-Shell[dxm].pos.xyz;
    let dy=Shell[select(j+stride,j,a.y==a.ny)].pos.xyz-Shell[select(j-stride,j,a.y==0u)].pos.xyz;
    return Fragment(project(pt.pos.xyz),pt.pos,pt.uv,normalize(cross(dy,dx)),normalize(dx));
}
{{SURFACE}}
