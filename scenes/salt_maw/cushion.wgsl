struct BurrowDrive { curve:vec4f, base:vec4f, twist:vec4f }
@group(1) @binding(0) var<storage,read_write> BurrowPlan:array<BurrowDrive>;
@group(1) @binding(1) var<storage,read> Footing:array<vec4f>;
struct Reaction { nose:vec4f, back:vec4f, bore:vec4f, geometry:vec4f }
@group(1) @binding(2) var<storage,read> BoreLog:array<Reaction>;
fn rest_valves()->vec4f {return {{VALVES}}();}
fn stage_settings()->vec4f {return {{STAGE}}();}
{{SCORE}}
{{NOISE}}
{{DEPOSIT}}
{{CHORD}}
{{FIT}}
// Filter the target in seconds, independently of the shutter interval.
// Averaging the arcs themselves cuts inside the aim on the tightening bend.
fn anticipate(t:f32,sigma:f32,local:vec3f)->vec3f {
    if sigma<=0. {return local;}
    let centre=t*24.;
    let radius=sqrt(11.)*sigma*24.;
    let end=u32(min(312.,ceil(centre+radius)));
    var acc=vec4f(0);
    for(var tick=u32(max(0.,floor(centre-radius)));tick<=end;tick++){
        let p=Footing[tick+1u];
        let s=(f32(tick)-centre)/radius;
        let w=max(0.,1.-s*s);
        if p.w>0. {acc+=(w*w)*(w*w)*vec4f(p.xyz,1.);}
    }
    // Below the sampling interval a shutter can fall between two taps.
    if acc.w<1.e-8 {return local;}
    return acc.xyz/acc.w;
}
@compute @workgroup_size(64) fn guide(@builtin(global_invocation_id) gid:vec3u){
    let id=gid.x;
    if id>=314u {return;}
    let t=select((f32(id)-1.)/24.,frame.eye.w,id==0u);
    let arc={{ARC}}(t);
    let base={{BASE}}(t);
    let origin=vec4f(0,base.y,base.x,0);
    let jaw=valve_at(t);
    let load={{ROLL}}();
    if diving() && t>=6.56 && {{MOTOR}}().w<.5 {
        let tick=clamp(24.*t,0.,312.);
        let k=min(311u,u32(tick));
        let g=mix(BoreLog[k].geometry,BoreLog[k+1u].geometry,tick-f32(k));
        let turn=-3.14159265-2.*g.y;
        let old={{DIVE}}();
        let max_bow=min(.391,.25*(.089*old.y-3.14159265-2.*old.x));
        // Unwind only as length leaves the arch. Otherwise a stalled
        // cutter could still lower a shoulder by changing the bend.
        let takeup=1.-smoothstep(0.,11.,old.z-g.z*cos(.051));
        let bow=max_bow*takeup*clamp(load.x-load.y,-1.,1.);
        let fit=fit_chord(-BITE.x,turn,bow,.25);
        let departure=fit.y-1.570796327;
        let driven=vec4f(fit.x-g.x,departure,departure+turn,.051+load.z);
        let length_m=mix(BoreLog[k].bore.x,BoreLog[k+1u].bore.x,tick-f32(k));
        // One cutting stroke winds the neck, the return unwinds most
        // of it. A stalled head cannot turn just because time advances.
        // The coupled drive turns the whole shaft after transporting
        // the curve. Do not wind the head a second time in that pass.
        let turn_m=select((1.+{{CUTTER}}().w)*(.043*length_m+.241*sin(.79*length_m)),0.,{{CLUTCH}}().x>.5);
        BurrowPlan[id]=BurrowDrive(driven,origin,vec4f(turn_m,bow,fit.x,jaw.y));
        return;
    }
    if diving() && t>4.56 && any(load.xyz!=vec3f(0)) {
        let old={{DIVE}}();
        let delta=-3.14159265-2.*old.x;
        let max_bow=min(.391,.25*(.089*old.y+delta));
        let u=smoothstep(4.56,6.56,t);
        let pass_weight=2.*smoothstep(6.82,10.36,t)-1.;
        let bow=max_bow*clamp(load.x+load.y*pass_weight,-1.,1.);
        let fit=fit_chord(-BITE.x,delta,bow,.25);
        let angle=fit.y-1.570796327-old.x;
        let arc2=arc+u*vec4f(fit.x-old.y,angle,angle,load.z);
        BurrowPlan[id]=BurrowDrive(arc2,origin,vec4f(0,u*bow,fit.x,jaw.y));
        return;
    }
    let raw=Footing[id];
    let engagement=raw.w;
    if engagement<=0. {
        BurrowPlan[id]=BurrowDrive(arc,origin,vec4f(0,0,0,jaw.y));
        return;
    }
    let control={{STANCE}}();
    let stroke_m=min(jaw.y,7.4);
    let length_m=1.7+stroke_m;
    let distance_m=mix(jaw.y,stroke_m,engagement);
    let target_pose=anticipate(t,control.w,raw.xyz);
    let s=chord(target_pose.x,target_pose.y,target_pose.z,length_m,control.z);
    let curve=mix(arc,s.curve,engagement);
    let entry=vec4f(origin.xyz,engagement*s.yaw);
    BurrowPlan[id]=BurrowDrive(curve,entry,vec4f(control.z*engagement,engagement,length_m,distance_m));
}
