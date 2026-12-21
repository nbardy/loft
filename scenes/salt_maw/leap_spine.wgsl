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

// A drive sample is the unwrapped rotation of the shaft and the signed
// twist stored under load. The bearing contributes 46 MN m even when
// spinning free. Remove that before exciting any lateral recoil.
fn drive_at(tick:f32)->vec2f {
    let t=clamp(tick,0.,312.);
    let i=min(311u,u32(t));
    let u=t-f32(i);
    let a=Crossing[i];
    let b=Crossing[i+1u];
    let angle=mix(a.cut.y,b.cut.y,u);
    let moment=mix(a.load.y,b.load.y,u);
    return vec2f(angle,sign(angle)*saturate((moment-46.)/910.));
}

// One-way travelling response in the free span. Only drive angle lags,
// never flight roll. Shorten the free span as plates go below the bore.
// At 108 m/s a point 36 m back sees the command four ledger ticks late.
// A damped return of the load change lets the skin relax after a bite.
// Return lateral heading and unwrapped rotation, both in radians.
fn recoil(q:f32,free_m:f32,index:f32,spin:f32,motor:f32)->vec2f {
    let flex=Rigging[3].w+1.;
    let d=min(55.-q,free_m-q);
    if d<=0. || motor==0. || flex<=0. {return vec2f(0.,spin);}
    let length_m=d*smoothstep(0.,7.,d);
    let tick=index-length_m*sqrt(flex)*(12./108.);
    let incoming=drive_at(tick);
    let echo=drive_at(tick-3.);
    let stress=.72*incoming.y+.28*echo.y;
    let weight=smoothstep(0.,33.,d)*sqrt(flex);
    let lag=incoming.x-motor;
    let twist=spin+lag-weight*(.14*stress+.19*(incoming.y-echo.y));
    // Eccentric flank load rotates once per turn. Tilt the tangent,
    // not the centre point, so the arc length survives a change of load.
    let sway=.066*weight*stress*sin(twist+.64);
    return vec2f(sway,twist);
}
fn banked(axis:vec2f,angle:f32)->vec3f {
    return vec3f(axis*cos(angle),sin(angle));
}

var<workgroup> offsets:array<vec3f,128>;
var<workgroup> active_pose:u32;
// Lay out the chain from the receiving hole back to the crest. Sum the
// change of tangent, keeping exact analytic positions before touchdown.
// Each lane integrates three intervals and receives all previous lanes'
// offsets in seven scans. A rigid section in the bore never shifts.
@compute @workgroup_size(128) fn place(
    @builtin(workgroup_id) group:vec3u,@builtin(local_invocation_index) lane:u32) {
    let pose=group.x;
    if lane==0u {
        active_pose=u32(round(Rigging[1].x));
    }
    let action=workgroupUniformLoad(&active_pose);
    if action<5u {return;}
    let index=select(f32(pose)-1.,clamp(12.*clock::frame.eye.w,0.,312.),pose==0u);
    let j=min(311u,u32(index));
    let w=index-f32(j);
    let a=Crossing[j];
    let b=Crossing[j+1u];
    let curve=a.curve;
    let state=mix(a.socket,b.socket,w);
    if action>=6u {
        // Material metres stay fixed from tail through nose. The 16 m
        // beyond the collar remain available for the open valves.
        let body=192.;
        let shell=Rigging[4];
        let lead=round(shell.z)*shell.y;
        for(var m=lane;m<=320u;m+=128u){
            let q=f32(m)*((body+16.)/320.);
            let p=point(state.x-body+q,curve);
            let centre=vec3f(p.xy+a.beat.zw,0.);
            var roll=state.y;
            if action==7u && abs(lead)>.0001 && shell.x>0. {
                // The integral of each contact window is 28 m. Its maximum
                // slope is one, so v/lead bounds the turn even at the bank.
                // Centre the free span at zero torque and spare the jaw.
                let station=state.x-body+q;
                let push=smoothstep(-36.,6.,station)-1.+smoothstep(-6.,36.,station-curve.w);
                roll+=smoothstep(16.,62.,body-q)*push*(28.*6.28318530718/lead);
            }
            let side_sin=sin(roll);
            let side_cos=cos(roll);
            let side=vec3f(-p.w*side_sin,p.z*side_sin,side_cos);
            BurrowSpine[321u*pose+m]=Station(vec4f(centre,q),vec4f(p.zw,0.,0.),vec4f(side,roll));
            if m==0u {
                let reach=Rigging[1].y*(.47+.53*state.z);
                BurrowSpine[100794u+pose]=Station(vec4f(body,state.z,state.w,state.x),
                    vec4f(centre,curve.w-state.x),vec4f(0.,0.,0.,reach));
            }
        }
        return;
    }
    let fall=mix(a.beat.y,b.beat.y,w);
    let depth=mix(a.bearing.x,b.bearing.x,w);
    let s0=state.x-64.;
    let bed=Rigging[7].x;
    let q0=96.-.75*f32(lane);
    let free_m=curve.w-s0;
    let motor=mix(a.cut.y,b.cut.y,w);
    var pos:array<vec3f,3>;
    var angles:array<vec4f,3>;
    let root=point(q0+s0,curve);
    let start=heading(root.zw,q0+s0,q0,curve,fall,bed,depth);
    var prior=banked(start,recoil(q0,free_m,index,state.y,motor).x)-vec3f(root.zw,0.);
    var total=vec3f(0.);
    for(var k=0u;k<3u;k++){
        let q=q0-.25*f32(k+1u);
        let raw=point(q+s0,curve);
        let axis=heading(raw.zw,q+s0,q,curve,fall,bed,depth);
        let motion=recoil(q,free_m,index,state.y,motor);
        let delta=banked(axis,motion.x)-vec3f(raw.zw,0.);
        total-=.125*(prior+delta);
        pos[k]=vec3f(raw.xy,0.)+total;
        angles[k]=vec4f(axis,motion);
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
    var change=vec3f(0.);
    if lane>0u {change=offsets[lane-1u];}
    for(var k=0u;k<3u;k++){
        let m=383u-lane*3u-k;
        if m>320u {continue;}
        let turn=angles[k];
        let axis=banked(turn.xy,turn.z);
        let up=vec3f(-turn.y,turn.x,0.);
        let across=vec3f(-turn.xy*sin(turn.z),cos(turn.z));
        let side=up*sin(turn.w)+across*cos(turn.w);
        let centre=pos[k]+change+vec3f(a.beat.zw,0.);
        let q=.25*f32(m);
        BurrowSpine[pose*321u+m]=Station(vec4f(centre,q),vec4f(axis,0.),vec4f(side,turn.w));
        if m==0u {
            let reach=Rigging[1].y*(.47+.53*state.z);
            BurrowSpine[100794u+pose]=Station(vec4f(64.,state.z,state.w,state.x),
                                           vec4f(centre,curve.w-state.x),vec4f(0.,0.,0.,reach));
        }
    }
}
