//@import "../../stdlib/core/frame_uniform.wgsl" as clock
//@import "turbulence.wgsl" as cloud
@group(1) @binding(0) var<storage,read_write> HazeField:array<vec2u>;
@group(1) @binding(1) var<storage,read> WindTunnel:array<vec4f>;
// The first 983041 cells are reserved for the two grain volumes and
// their sentinel. Appending the finer field keeps the camera at 8 bindings.
const offset=983041u;
// The portable ABI excludes native half conversion. Fixed point with a
// square-root encoding gives the thin edges more steps than the core.
fn encode(v:vec2f)->u32 {return pack2x16unorm(.25*sqrt(max(v,vec2f(0))));}
// March from the key, storing local in-scattering premultiplied by
// extinction. Light crossing the core is blocked on its far side.
@compute @workgroup_size(64) fn crosslight(@builtin(global_invocation_id) id:vec3u){
    let flow=WindTunnel[0];
    let bench=WindTunnel[1].w>.5;
    if !bench && (flow.x<.5 || flow.y<=0.) {return;}
    let j=id.x;
    let y=(f32(j%160u)-79.5)/16.;
    let z=(f32(j/160u)-7.5)/16.;
    let t=clock::frame.eye.w*flow.z;
    let core=select(.925,.95*(1.-smoothstep(.02,.41,z)),bench);
    var tau=0.;
    for(var x=0u;x<160u;x++){
        let i=offset+160u*j+x;
        let p=vec3f((f32(x)-79.5)/16.,y,z);
        let r=length(p.xy);
        let solid=r<core;
        let d=cloud::fog(p,t,flow,WindTunnel[2].x,WindTunnel[3])*smoothstep(core-.02,core+.153,r);
        let a=d*.158;
        let beam=exp(-tau-.5*a);
        // Part of the light is returned after more than one scattering.
        HazeField[i]=vec2u(encode(vec2f(d,d*beam)),0u);
        tau+=select(a,1.73,solid);
    }
}
@compute @workgroup_size(64) fn skylight(@builtin(global_invocation_id) id:vec3u){
    if WindTunnel[1].w<.5 && (WindTunnel[0].x<.5 || WindTunnel[0].y<=0.) {return;}
    let j=id.x;
    let column=offset+j%160u+(j/160u)*25600u;
    var tau=0.;
    for(var k=0u;k<160u;k++){
        let i=column+160u*(159u-k);
        let x=4.*unpack2x16unorm(HazeField[i].x).x;
        let d=x*x;
        let a=d*.06875;
        HazeField[i].y=encode(vec2f(d*exp(-tau-.5*a),d*exp(-.26*tau)));
        tau+=a;
    }
}
