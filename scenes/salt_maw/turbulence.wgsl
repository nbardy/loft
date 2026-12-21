//@import "../../stdlib/noise/value3.wgsl" as noise
//@import "fibre.wgsl" as thread
//@import "collar.wgsl" as ring
//@import "cells.wgsl" as shear
// Undo the motion at a particular thickness of the sheet. Azimuth
// remains periodic and s follows a released parcel. Only the inlet
// needs random numbers. Space between rings inherits its neighbours.
fn unravel(p:vec3f,t:f32,how:vec4f,roll:f32,slip:f32)->vec4f {
    let r=length(p.xy);
    let safe=select(p.xy,vec2f(1,0),r<.0001);
    let tau=6.283185307;
    let turn=atan2(safe.y,safe.x)/tau;
    let z=clamp(p.z,0.,7.);
    let spread=.24+.075*z;
    let h=(r-1.-.43*p.z)/spread;
    let s=(p.z-1.4*t)/how.x;
    let n=i32(round(how.w));
    let weight=smoothstep(.05,.66,r)*smoothstep(-.3,1.15,p.z);
    let fibre=thread::fibre_path(turn,.79*s+51.8,n);
    // Two shears on (azimuth, signed depth). Each is exactly
    // area preserving in this chart. Reversing one changes the handedness.
    let a=turn+.018*slip*weight*sin(1.94*h+1.3*s);
    let crease=thread::fibre_path(a,1.02*s+11.4,n);
    let d=h+slip*weight*(1.31*crease.y+.34*crease.z);
    let phi=a+.019*slip*weight*sin(1.87*d-.91*s);
    // An annular lip rolls in cross-section. Offset its axis along the
    // same wandering fibre so we never see a perfect smoke ring.
    let u=.93*s+.32*fibre.x+.11*crease.x;
    let band=fract(u)-.5;
    let centre=.46+.47*fibre.z;
    let local=vec2f(d-centre,4.26*band);
    let fade=1.-smoothstep(.24,.50,abs(band));
    let theta=roll*weight*fade*(2.3+fibre.y)*exp(-.68*dot(local,local));
    let k=cos(theta);
    let l=sin(theta);
    let rolled_uv=vec2f(k*local.x-l*local.y,l*local.x+k*local.y);
    let depth=centre+rolled_uv.x;
    let height=p.z+(rolled_uv.y-local.y)*how.x/(4.26*.93);
    let along=(height-1.4*t)/how.x;
    let angle=phi+.013*weight*fibre.x;
    let w=thread::fibre_sheet(angle,.69*along+.21*depth+84.1,n);
    let flock=thread::fibre_sheet(angle+.009*w.x,1.09*depth+.43*along+31.4,2*n+1);
    let fine=thread::fibre_sheet(angle+.003*flock.z,2.04*depth+.57*along+42.7,4*n-1);
    let dye=.82*w.y+.69*flock.x+.39*fine.z;
    let rho=.045+2.83*smoothstep(-.35,.80,dye);
    let wide=max(.001,1.+.43*height+spread*depth);
    let back=vec3f(wide*vec2f(cos(tau*angle),sin(tau*angle)),height);
    return mix(vec4f(p,1.),vec4f(back,rho),weight);
}
fn wake_value(p:vec3f,t:f32,model:u32,how:vec4f)->vec4f{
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
        case 5u:{return unravel(p,t,how,0.,how.z);}
        case 6u:{return unravel(p,t,how,how.y,0.);}
        case 7u:{return unravel(p,t,how,how.y,how.z);}
        default:{
            let u=(p-vec3f(0,0,1.4*t))*6.5;
            let n=noise::grain3(u*.24)+.44*noise::grain3(u*.59)+.21*noise::grain3(u*1.22);
            return vec4f(p,2.*smoothstep(.36,1.26,n));
        }
    }
}
fn fog(p:vec3f,t:f32,flow:vec4f,fray:f32,how:vec4f)->f32{
    let width=(.24+.075*max(0.,p.z))*flow.w;
    let r=length(p.xy);
    if abs(r-1.-.43*p.z)>3.65*width+.98 {return 0.;}
    let q=wake_value(p,t,u32(round(flow.x)),how);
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
    var wear=1.;
    if fray>0. {
        // Draw on the material sheet after undoing the large curl.
        // A patch glued to world azimuth would slide over a turning lip.
        let turn=atan2(normal.y,normal.x+1.e-7)*.1591549431;
        let h=depth/max(.17,width);
        let wind=thread::fibre_path(turn+.007*h,.89*uvw.z+.21*h,19);
        let a=turn+.023*wind.y+.011*n;
        let w=h+.82*wind.x+.42*sand;
        let streak=thread::fibre_sheet(a,1.38*w+.29*uvw.z+81.2,47);
        let fringe=thread::fibre_sheet(a+.008*streak.z,2.81*w+.57*uvw.z+44.8,93);
        let split=.88*streak.x+.47*fringe.y+.46*n+.31*grit;
        let teeth=smoothstep(-.19,.53,split);
        wear=mix(1.,.018+2.93*teeth*teeth,fray);
    }
    return min(15.,wear*flow.y*(.24/width)*puff*exp(-.77*stretch*stretch)*feather*fade);
}
