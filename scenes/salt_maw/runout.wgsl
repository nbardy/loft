//@import "../../stdlib/motion/settling_span.wgsl" as settle
//@import "../../stdlib/motion/parabolic_path.wgsl" as path
//@import "../../stdlib/physics/screw_traction.wgsl" as contact
//@import "scarp.wgsl" as face
// The animal is already loaded behind the dune. Release speed is the
// launch condition. Only the second opening is cut by the motor.
struct LeapState {
    curve:vec4f,    // incoming slope, curvature coefficient, span, arc
    socket:vec4f,   // head station, spin rad, aperture, resilient seat m
    cut:vec4f,      // cut m, driven angle rad, feed m/s, angular rate rad/s
    load:vec4f,     // thrust MN, torque MN m, motor MJ, cutting MJ
    beat:vec4f,     // contact time, settlement fraction, x and y at release
    sleeve:vec4f,   // A, B, C and signed lead per radian
}
@group(1) @binding(0) var<storage,read_write> Crossing:array<LeapState>;
@group(1) @binding(1) var<storage,read> Rigging:array<vec4f>;
@group(1) @binding(2) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(3) var<storage,read> Flanks:array<vec4f>;

@group(1) @binding(4) var<storage,read> RimTrace:array<vec4f>;
fn first_touch()->f32{
    var before=1.e5;
    for(var tick=0u;tick<128u;tick++) {
        var gap=1.e5;
        for(var k=0u;k<49u;k++) {gap=min(gap,RimTrace[49u*tick+k].x);}
        if gap<=0. {
            let t=face::feel_time(tick);
            return t-saturate(-gap/max(.00001,before-gap))/24.;
        }
        before=gap;
    }
    // A free crossing of the reference plane is guaranteed for the
    // authored launch range. A bad sample leaves the clutch disengaged.
    return 26.;
}
@compute @workgroup_size(1) fn traverse(){
    if Rigging[1].x<=4.5 || FlightStamp[9].x<.5 {return;}
    let profile=Rigging[7];
    let energy=Rigging[8];
    let shell=Rigging[4];
    let clutch=Rigging[6];
    let drive=Rigging[0];
    let trim=Rigging[3];
    let packing=drive.y;
    let moment=Rigging[9];
    var slopes=vec4f(0.);
    for(var j=0u;j<96u;j++){slopes+=Flanks[j];}
    let lead=round(shell.z)*shell.y;
    let sense=select(1.,-1.,lead<0.)*select(1.,-1.,clutch.w>.5);
    let motor=clutch.x>.5 && drive.x>0. && clutch.y>0.;
    let max_omega=select(0.,sense*.104719755*clutch.y,motor);
    let initial=face::coast(shell.z,clutch,moment.x);
    let radius=8.6;
    let gear=contact::couple(slopes,lead,radius,18.,480000.,clutch.z,
        moment.w,.14+.10145*packing,46.e6);
    let sleeve=vec4f(slopes.xyz,gear.lead);
    let v=profile.y;
    let vx=v*cos(profile.z);
    let vy=v*sin(profile.z);
    let b=vy/vx;
    let k=9.81/(vx*vx);
    let x0= -24.;
    let y0=face::slip_face(vec2f(x0,0.),profile.x);
    let span=face::receiver(x0,y0,profile.x,b,k);
    let extent=path::arc(span,b,k);
    let exit_s=2.4;
    let strike=first_touch();
    let initial_end=path::arc(vx*(strike-exit_s),b,k);
    let pin=max(0.,64.-initial_end);
    var release=27.;
    let gravity=9.81*inverseSqrt(1.+.615*.615);
    let crest=(b+.615)/k;
    let high=y0+crest*(b-.5*k*crest);
    let drop=max(1.4,(high-profile.x-.35+.615*(crest+8.))*gravity/9.81-7.12);
    let apex=exit_s+vy/9.81;
    let hit_speed=length(vec2f(vx,vy-9.81*(strike-exit_s)));
    let limits=vec2f(max(.0,.22+trim.y),max(0.,10.4+trim.z));
    let bore_radius=clamp(7.8+.41*8.*(moment.y-.93),5.,10.);
    let area=3.141592654*bore_radius*bore_radius;
    let density=mix(1500.,1950.,packing);
    let dt=1./120.;
    let inertia=141.e6;
    var state=vec4f(0.);
    var logbook=vec4f(0.);
    for(var tick=0u;tick<313u;tick++){
        let t=f32(tick)/12.;
        let age=max(0.,t-strike);
        let elapsed=t-exit_s;
        if age>0. && motor {
            for(var j=0u;j<10u;j++){
                let contact_s=age-f32(9u-j)*dt-limits.x;
                if contact_s<=0. {continue;}
                let dt_step=min(dt,contact_s);
                let ramp=smoothstep(0.,.86,contact_s);
                let bed=area*(116000.+105000.*packing+19000.*1.27*min(13.,state.x));
                let resistance=vec2f(bed,.5*density*area);
                let cap=limits.y/max(1.e-5,abs(gear.lead));
                let limit=clamp(max_omega*ramp,-cap,cap);
                let result=contact::step(gear,resistance,limit,drive.x*1.e6*ramp,
                                             inertia,state.w,dt_step);
                let work=abs(result.x)*dt_step*(result.w+inertia*max(0.,abs(result.x)-abs(state.w))/dt_step);
                state=vec4f(state.xy+result.yx*dt_step,result.y,result.x);
                logbook=vec4f(result.zw*1.e-6,logbook.zw+vec2f(work,
                               max(0.,result.z)*result.y*dt_step)*1.e-6);
            }
        }
        // A critically damped impact check dissipates launch momentum.
        // The short elastic dent is independent of paid excavation.
        let rate=mix(5.2,9.6,packing);
        let decay=exp(-age*rate);
        let seat=hit_speed*age*decay+mix(.49,.16,packing)*(1.-(1.+rate*age)*decay);
        // Gravity normal to the lee face takes over once the rear is
        // clear. In a short crossing the buried end initially shares
        // the load. Only actual feed can pull that final length free.
        var s=v*elapsed;
        if elapsed>0. {s=path::arc(vx*elapsed,b,k);}
        if age>0. {s=initial_end+seat+state.x;}
        if state.x>=pin && t>=strike && release>26. {
            release=max(strike,t-(state.x-pin)/max(.01,state.z));
        }
        let held=min(energy.w,.64*drop)/drop;
        var fall=settle::fraction(age,drop,gravity,rate);
        if pin>0. {
            let pre=min(held,fall);
            fall=pre+(1.-pre)*settle::fraction(t-release,drop*(1.-pre),gravity,rate);
        }
        let spin=profile.w+initial*(min(t,strike)-apex+.125*(1.-exp(-age*8.)))+state.y;
        let breath=face::gape(s,extent);
        Crossing[tick]=LeapState(vec4f(b,k,span,extent),vec4f(s,spin,breath,seat),state,logbook,
                             vec4f(strike,fall,x0,y0),sleeve);
    }
}
