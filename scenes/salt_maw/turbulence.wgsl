//@import "../../stdlib/noise/value3.wgsl" as noise
//@import "fibre.wgsl" as thread
//@import "collar.wgsl" as ring
//@import "cells.wgsl" as shear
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
