//@import "../../stdlib/core/frame_uniform.wgsl" as sys
//@import "../../stdlib/groom/curve.wgsl" as fiber
//@import "../../stdlib/materials/hair_marschner.wgsl" as hair
@group(1) @binding(0) var<storage,read> Body:array<vec4f>;
@group(1) @binding(1) var<storage,read> Rest:array<vec4f>;
@group(1) @binding(2) var<storage,read> Faces:array<f32>;
@group(1) @binding(3) var<storage,read> Groom:array<vec4f>;
@group(1) @binding(4) var<storage,read> Lens:array<vec4f>;
@group(1) @binding(5) var<storage,read> Fibers:array<vec4f>;
@group(2) @binding(0) var<storage,read_write> Combed:array<vec4f>;
@group(3) @binding(0) var Z:texture_depth_2d;
@group(3) @binding(1) var Light:texture_depth_2d;
const KEY=vec3f(-.766,.513,.387);
const UP=vec3f(0,1,0);
fn back()->vec3f{
    let h=.009*sin(sys::frame.eye.w*2.3);
    return vec3f(sin(Lens[0].x+h),.04+h*.36,cos(Lens[0].x+h));
}
fn noise(i:u32)->f32 {
    let k=i*747796405u+2891336453u;
    let j=((k>>((k>>28u)+4u))^k)*277803737u;
    return f32((j>>22u)^j)/4294967296.;
}
@compute @workgroup_size(64)
fn comb(@builtin(global_invocation_id) id:vec3u) {
    let h=id.x;
    if h>=48000u {return;}
    let root=Groom[h*8u];
    let face=u32(root.x)*3u;
    let i=u32(Faces[face]);let j=u32(Faces[face+1u]);let k=u32(Faces[face+2u]);
    let a=Body[i].xyz;let b=Body[j].xyz;let c=Body[k].xyz;
    let start=a+(b-a)*root.y+(c-a)*root.z;
    let surfaceFrame=fiber::basis(a,b,c);
    let rotate=surfaceFrame*transpose(fiber::basis(Rest[6u*i].xyz,Rest[6u*j].xyz,Rest[6u*k].xyz));
    let base=h*16u;
    let view=normalize(back());
    let tone=noise(h);
    let grey=smoothstep(.89,.985,noise(h+12003u))*select(1.,.28,root.w==4.);
    let pigment=mix(mix(vec3f(.024,.011,.007),vec3f(.106,.047,.023),tone),
                     vec3f(.36,.29,.208),grey);
    var params=hair::hair_defaults();
    params.beta_m=.39;
    params.beta_n=.46;
    params.sigma_a=hair::hair_sigma_from_reflectance(pigment,params.beta_n);
    let time=sys::frame.eye.w;
    let wave=.55*sin(start.y*.65+time*5.)+.45*sin(time*7.+start.z*.3);
    let wind=vec3f(.021+.016*wave,.009*wave,-.019)*select(.09,1.,root.w<=2.);
    var p=start;
    var offset=vec3f(0);
    for(var u=0u;u<8u;u++){
        let g=Groom[8u*h+max(1u,u)];
        let t=f32(u)/7.;
        let segment=rotate*(g.xyz-offset);
        let tangent=fiber::safely(segment,UP);
        if u>0u {
            p=fiber::follow(p,segment,wind*t*t*min(1.,length(g.xyz)*.32));
            offset=g.xyz;
        }
        let right=fiber::safely(cross(view,tangent),surfaceFrame[0]);
        let local=transpose(mat3x3f(tangent,right,cross(tangent,right)));
        let scatter=hair::hair_scattering(params,local*view,local*normalize(KEY));
        let ndl=clamp(.42+.58*dot(surfaceFrame[2],KEY),0.,1.);
        let ambient=pigment*(.49+.51*t)*vec3f(.65,.77,.97);
        let direct=vec3f(2.,1.55,1.13)*(min(scatter,vec3f(.38))*.52+pigment*ndl*.74);
        Combed[base+u*2u]=vec4f(p,g.w);
        Combed[base+u*2u+1u]=vec4f(ambient+direct*(.44+.56*t),root.w);
    }
}
struct StrandOut {
    @builtin(position) pos:vec4f,
    @location(0) color:vec3f,
    @location(1) extent:vec2f,
    @location(2) shadow:vec3f,
}
fn light_clip(p:vec3f)->vec4f{
    let r=normalize(cross(UP,KEY));
    let d=p-vec3f(0,146,8);
    return vec4f(dot(d,r)/49.,dot(d,cross(KEY,r))/49.,.5-dot(d,KEY)/180.,1.);
}
fn ribbon(i:u32,view:vec3f,pixel:f32)->StrandOut {
    let h=i/42u;
    let k=i%6u;
    let u=(i%42u)/6u+select(0u,1u,k==2u || k>=4u);
    let side=select(-1.,1.,k==1u || k==2u || k==4u);
    let base=16u*h;
    let g=Fibers[base+2u*u];
    let shade=Fibers[base+2u*u+1u];
    let tangent=Fibers[base+2u*min(u+1u,7u)].xyz-Fibers[base+2u*(max(u,1u)-1u)].xyz;
    let axis=fiber::safely(cross(tangent,view),vec3f(1,0,0));
    let radius=.5*g.w/pixel;
    let x=side*(radius+.5);
    let q=g.xyz+x*pixel*axis;
    return StrandOut(vec4f(q,1.),shade.xyz,vec2f(x,radius),light_clip(g.xyz).xyz);
}
@vertex fn silhouette(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    let a=ribbon(i,KEY,98./1536.);
    // Depth-only shadow map samples a narrow representative fiber.
    let center=Fibers[16u*(i/42u)+2u*((i%42u)/6u+select(0u,1u,i%6u==2u || i%6u>=4u))].xyz;
    return light_clip(mix(center,a.pos.xyz,.23));
}
@fragment fn empty(){}
@vertex fn camera(@builtin(vertex_index) i:u32)->StrandOut{
    let v=back();
    let r=normalize(cross(UP,v));
    let lens=Lens[0];
    let size=vec2f(sys::frame.size.xy);
    var result=ribbon(i,v,2.*lens.z/size.y);
    let d=result.pos.xyz-vec3f(0,lens.y,6);
    result.pos=vec4f(dot(r,d)*size.y/(size.x*lens.z),dot(cross(v,r),d)/lens.z,.5-dot(d,v)/200.,1.);
    return result;
}
@fragment fn strand(a:StrandOut)->@location(0) vec4f{
    if a.pos.z>=textureLoad(Z,vec2i(a.pos.xy),0) {discard;}
    let cover=fiber::coverage(a.extent.x,a.extent.y);
    let uv=(.5+a.shadow.xy*vec2f(.5,-.5))*1536.;
    let depth=textureLoad(Light,clamp(vec2i(uv),vec2i(0),vec2i(1535)),0);
    let lit=.49+.51*smoothstep(-.003,.0002,depth-a.shadow.z);
    return fiber::layer(a.color*lit,cover*.98);
}
