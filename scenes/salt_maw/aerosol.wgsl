//@import "../../stdlib/core/frame_uniform.wgsl" as clock
//@import "../../stdlib/noise/value3.wgsl" as noise
//@import "fibre.wgsl" as thread
//@import "collar.wgsl" as ring
//@import "cells.wgsl" as shear
@group(1) @binding(0) var<storage,read_write> HazeField:array<vec2u>;
@group(1) @binding(1) var<storage,read> WindTunnel:array<vec4f>;
// The first 983041 cells are reserved for the two grain volumes and
// their sentinel. Appending the finer field keeps the camera at 8 bindings.
const offset=983041u;
// The portable ABI excludes native half conversion. Fixed point with a
// square-root encoding gives the thin edges more steps than the core.
fn encode(v:vec2f)->u32 {return pack2x16unorm(.25*sqrt(max(v,vec2f(0))));}
fn wake_value(p:vec3f,t:f32,model:u32)->vec4f{
    switch model {
        case 1u:{return thread::fibre_wake(p,t);}
        case 2u:{return ring::collar_wake(p,t);}
        case 3u:{return shear::cells_wake(p,t);}
        case 4u:{
            // Tear the already rolling sheet, then advect the strands
            // on that material surface. Three independent alpha layers
            // would fill one another's gaps and flatten the flow.
            let rolled=ring::collar_wake(p,t);
            let clump=shear::cells_wake(rolled.xyz,t);
            let a=mix(rolled.xyz,clump.xyz,.42);
            let strand=thread::fibre_wake(a,t);
            let mass=.17+.50*rolled.w+.33*clump.w;
            return vec4f(mix(a,strand.xyz,.52),mass*(.11+.89*strand.w));
        }
        default:{
            let u=(p-vec3f(0,0,1.4*t))*6.5;
            let n=noise::grain3(u*.24)+.44*noise::grain3(u*.59)+.21*noise::grain3(u*1.22);
            return vec4f(p,2.*smoothstep(.36,1.26,n));
        }
    }
}
fn fog(p:vec3f,t:f32,flow:vec4f)->f32{
    let width=(.24+.075*max(0.,p.z))*flow.w;
    let r=length(p.xy);
    if abs(r-1.-.43*p.z)>3.65*width+.98 {return 0.;}
    let q=wake_value(p,t,u32(round(flow.x)));
    let z=max(0.,q.z);
    let r0=length(q.xy);
    let normal=q.xy/max(.24,r0);
    let depth=r0-1.-.43*q.z;
    // The large motion is 3D. A finer inlet texture rides in the local
    // curved sheet, tied to the same parcel and launch time.
    let uvw=vec3f(normal*(2.+depth),q.z-t*1.4+.12*depth);
    let n=noise::grain3(uvw*2.74+vec3f(.4,5.3,2.1))-.5;
    let sand=noise::grain3(uvw*6.51+vec3f(n,-n,n))-.5;
    let grit=(n+.57*sand)*smoothstep(.02,1.3,z);
    let stretch=(depth+grit*(.47+.047*z))/width;
    let feather=(1.-smoothstep(4.35,4.95,r))*smoothstep(-.26,.14,p.z);
    let fade=1.-smoothstep(5.53,7.42,.62*q.z+.38*p.z);
    let grain=max(0.,q.w-.33+1.27*grit);
    let puff=grain*(.79+.44*grain);
    return min(15.,flow.y*(.24/width)*puff*exp(-.77*stretch*stretch)*feather*fade);
}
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
        let d=fog(p,t,flow)*smoothstep(core-.02,core+.153,r);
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
