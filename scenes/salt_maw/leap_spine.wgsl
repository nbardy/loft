//@import "../../stdlib/core/frame_uniform.wgsl" as clock
//@import "../../stdlib/motion/parabolic_path.wgsl" as path
//@import "../../stdlib/motion/settling_span.wgsl" as settle
struct LeapState { curve:vec4f,socket:vec4f,cut:vec4f,load:vec4f,beat:vec4f,bearing:vec4f,impact:vec4f,sleeve:vec4f }
struct Station { origin:vec4f, axis:vec4f, across:vec4f }
@group(1) @binding(0) var<storage,read_write> BurrowSpine:array<Station>;
@group(1) @binding(1) var<storage,read> Rigging:array<vec4f>;
@group(1) @binding(2) var<storage,read> Crossing:array<LeapState>;
fn point(s:f32,curve:vec4f)->vec4f {
    if s<0. {return path::entry(s,curve.x,.037,1.155);}
    if s>curve.w {
        let slope=curve.x-curve.y*curve.z;
        let axis=normalize(vec2f(1.,slope));
        let end=vec2f(curve.z,.5*curve.z*(slope+curve.x));
        return vec4f(end+axis*(s-curve.w),axis);
    }
    return path::sample_arc(s,curve.x,curve.y);
}

fn heading(axis:vec2f,s:f32,q:f32,curve:vec4f,fall:f32,bed:f32,depth:f32)->vec2f {
    let u=curve.w-s;
    if u<=0. || fall<=0. {return axis;}
    let back=normalize(vec2f(-1.,.615));
    let n=vec2f(back.y,-back.x);
    let end_slope=curve.x-curve.y*curve.z;
    let entry= -dot(n,normalize(vec2f(1.,end_slope)));
    let x=curve.z-24.;
    let y=Crossing[0].beat.w+curve.z*(curve.x-.5*curve.y*curve.z);
    let plane=n.y*(bed+.35-.615*(x+32.)-y);
    let shrink=depth-1.12;
    let thin=saturate(1.-q/29.);
    let dh=settle::slope(u,34.,entry,plane+depth,shrink*thin*thin,
                         2.*shrink*thin/29.,6.9);
    return settle::tangent(axis,back,dh,fall*smoothstep(-4.,6.,s));
}

var<workgroup> offsets:array<vec2f,128>;
var<workgroup> active_pose:u32;
// Lay out the chain from the receiving hole back to the crest. Sum the
// change of tangent, keeping exact analytic positions before touchdown.
// Each lane integrates three intervals and receives all previous lanes'
// offsets in seven scans. A rigid section in the bore never shifts.
@compute @workgroup_size(128) fn place(
    @builtin(workgroup_id) group:vec3u,@builtin(local_invocation_index) lane:u32) {
    let pose=group.x;
    if lane==0u {
        active_pose=select(0u,1u,Rigging[1].x>4.5);
    }
    if workgroupUniformLoad(&active_pose)==0u {return;}
    let index=select(f32(pose)-1.,clamp(12.*clock::frame.eye.w,0.,312.),pose==0u);
    let j=min(311u,u32(index));
    let w=index-f32(j);
    let a=Crossing[j];
    let b=Crossing[j+1u];
    let curve=a.curve;
    let state=mix(a.socket,b.socket,w);
    let fall=mix(a.beat.y,b.beat.y,w);
    let depth=mix(a.bearing.x,b.bearing.x,w);
    let s0=state.x-64.;
    let bed=Rigging[7].x;
    let q0=96.-.75*f32(lane);
    var pos:array<vec2f,3>;
    var angles:array<vec2f,3>;
    let root=point(q0+s0,curve);
    var prior=heading(root.zw,q0+s0,q0,curve,fall,bed,depth)-root.zw;
    var total=vec2f(0.);
    for(var k=0u;k<3u;k++){
        let q=q0-.25*f32(k+1u);
        let raw=point(q+s0,curve);
        let axis=heading(raw.zw,q+s0,q,curve,fall,bed,depth);
        let delta=axis-raw.zw;
        total-=.125*(prior+delta);
        pos[k]=raw.xy+total;
        angles[k]=axis;
        prior=delta;
    }
    offsets[lane]=total;
    for(var jump=1u;jump<128u;jump*=2u){
        workgroupBarrier();
        var sum=offsets[lane];
        if lane>=jump {sum+=offsets[lane-jump];}
        workgroupBarrier();
        offsets[lane]=sum;
    }
    workgroupBarrier();
    var change=vec2f(0.);
    if lane>0u {change=offsets[lane-1u];}
    for(var k=0u;k<3u;k++){
        let m=383u-lane*3u-k;
        if m>320u {continue;}
        let axis=vec3f(angles[k],0.);
        let up=vec3f(-axis.y,axis.x,0.);
        let side=up*sin(state.y)+vec3f(0.,0.,cos(state.y));
        let centre=vec3f(pos[k]+change+a.beat.zw,0.);
        let q=.25*f32(m);
        BurrowSpine[pose*321u+m]=Station(vec4f(centre,q),vec4f(axis,0.),vec4f(side,state.y));
        if m==0u {
            let reach=Rigging[1].y*(.47+.53*state.z);
            BurrowSpine[100794u+pose]=Station(vec4f(64.,state.z,state.w,state.x),
                                           vec4f(centre,curve.w-state.x),vec4f(0.,0.,0.,reach));
        }
    }
}
