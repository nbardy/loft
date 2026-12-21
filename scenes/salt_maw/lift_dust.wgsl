//@import "../../stdlib/core/frame_uniform.wgsl" as clock
//@import "turbulence.wgsl" as cloud
@group(1) @binding(0) var<storage,read_write> FineDust:array<f32>;
@group(1) @binding(1) var<storage,read> AirFrame:array<vec4f>;
@group(1) @binding(2) var<storage,read> HazeField:array<vec2u>;
fn smooth_mass(p:vec3f,box:vec4f)->f32 {
    let grid=(p-box.xyz)/box.w-.5;
    let lo=vec3i(floor(grid));
    if any(lo<vec3i(-1)) || any(lo>=vec3i(96,64,80)) {return 0.;}
    let a=fract(grid);
    var result=0.;
    for(var j=0u;j<8u;j++){
        let off=vec3i(vec3u(j&1u,(j>>1u)&1u,j>>2u));
        let v=lo+off;
        if any(v<vec3i(0)) || any(v>=vec3i(96,64,80)) {continue;}
        let k=select(1.-a,a,off==vec3i(1));
        let cell=983041u+u32(v.x+96*v.y+6144*v.z);
        result+=k.x*k.y*k.z*bitcast<f32>(HazeField[cell].x);
    }
    return result/(box.w*box.w*box.w);
}
struct CloudStation { origin:vec4f,axis:vec4f,across:vec4f }
@group(1) @binding(3) var<storage,read> BurrowSpine:array<CloudStation>;
// Follow the moving surface rather than a vertical cylinder at a fixed
// point in the sand. A parcel inherits some angular and axial speed, then
// slips as it rises away from a thread. Use only periodic angular signals.
fn on_shaft(pos:vec3f,t:f32,flow:vec4f,fray:f32,style:vec4f)->f32 {
    var best=1.e9;
    var chosen=0u;
    for(var i=0u;i<=320u;i+=16u) {
        let delta=pos-BurrowSpine[i].origin.xyz;
        let d=dot(delta,delta);
        if d<best {chosen=i;best=d;}
    }
    let b=BurrowSpine[chosen];
    let spacing=BurrowSpine[1].origin.w;
    let u=clamp(b.origin.w+dot(pos-b.origin.xyz,b.axis.xyz),0.,320.*spacing-.005);
    let slot=u/spacing;
    let m=u32(slot);
    let a=BurrowSpine[m];
    let c=BurrowSpine[m+1u];
    let w=fract(slot);
    let offset=pos-mix(a.origin.xyz,c.origin.xyz,w);
    let tangent=normalize(mix(a.axis.xyz,c.axis.xyz,w));
    let across=normalize(mix(a.across.xyz,c.across.xyz,w));
    let radial=vec2f(dot(offset,across),dot(offset,cross(across,tangent)));
    let rise=max(0.,length(radial)-7.68);
    let dt=min(1.47,.069*rise);
    let history=AirFrame[6].xy;
    let spin=history.y*dt*(.49+.31*fray);
    let s=u-BurrowSpine[100794u].origin.x+history.x*dt*.68;
    let phi=atan2(radial.y,radial.x+1.e-7)+spin;
    let phase=6.2831853*(s/style.y+style.w)-style.z*phi;
    let twist=phi+.168*sin(phase)+.16*sin(.217*s)+.076*sin(3.*phi+.38*rise);
    let z=.16+.128*rise+.127*(1.+sin(phase));
    let spread=.22*sin(phase+.77*fray)+.12*cos(5.*phi+.12*s);
    let fibre=vec3f((1.+.43*z+spread)*vec2f(cos(twist),sin(twist)),z);
    let gate=(1.-smoothstep(17.,33.,rise))*smoothstep(1.,6.2,u);
    return gate*cloud::fog(fibre,t*.34-.06*s,vec4f(flow.x,1.,flow.z,1.),fray,AirFrame[4]);
}

fn lift(u:vec3f)->f32 {
    let box=AirFrame[2];
    let pos=box.xyz+box.w*u;
    let mass=smooth_mass(pos,AirFrame[1]);
    if mass<=.000002 {return 0.;}
    let flow=AirFrame[0];
    let force=AirFrame[3];
    let d=pos.xz-box.xz;
    let r=length(d);
    // Change charts as the sheet expands. The cone gives the direction
    // and curl of the flow. Only the measured spray supplies extinction.
    let travelled=force.x*mix(6.97,5.36,force.z)*force.y;
    let radial=r-6.68-travelled-.093*pos.y;
    let fray=force.w;
    let z=max(.016,(pos.y+1.83+(.31+.14*fray)*radial)/5.91);
    let lifted=1.+.43*z;
    let r0=lifted+.51*tanh(radial/5.4)+fray*(.035*radial);
    let point=vec3f(d*r0/max(.01,r),z);
    let t=clock::frame.eye.w*flow.z;
    var pulse=cloud::fog(point,t,vec4f(flow.x,1.,flow.z,1.),fray,AirFrame[4]);
    let style=AirFrame[5];
    if style.x>0. {
        pulse=mix(pulse,on_shaft(pos,t,flow,fray,style),style.x);
    }
    let edge=min(min(80.-abs(u.x),80.-abs(u.z)),min(u.y,128.-u.y));
    let wisp=smoothstep(0.,5.,edge)*smoothstep(-1.86,.17,pos.y);
    let falloff=1.-exp(-28.*mass);
    let veil=.011+.092*pulse/(.63+.38*pulse);
    let cord=.0009+.362*pulse*pulse/(3.36+pulse*pulse);
    let content=mix(veil,cord,fray);
    return flow.y*wisp*falloff*content;
}
@compute @workgroup_size(128) fn lift_off(@builtin(global_invocation_id) id:vec3u){
    if AirFrame[2].w<=0. {return;}
    let j=id.x;
    let u=vec3f(vec3u(j%160u,j/25600u,(j/160u)%160u))-vec3f(79.5,-.5,79.5);
    FineDust[j]=lift(u);
}
