//@import "../../stdlib/motion/settling_span.wgsl" as settle
//@import "../../stdlib/motion/parabolic_path.wgsl" as path
//@import "../../stdlib/physics/screw_traction.wgsl" as contact
//@import "scarp.wgsl" as face
// The animal is already loaded behind the dune. Release speed is the
// launch condition. Passive travel and motor work have separate ledgers.
struct LeapState {
    curve:vec4f,    // incoming slope, curvature coefficient, span, arc
    socket:vec4f,   // head station, spin rad, aperture, passive travel m
    cut:vec4f,      // cut m, driven angle rad, feed m/s, angular rate rad/s
    load:vec4f,     // thrust MN, torque MN m, motor MJ, cutting MJ
    beat:vec4f,     // contact time, settlement fraction, x and y at release
    bearing:vec4f,  // support m, equivalent length m, free radius m, peak MW
    impact:vec4f,   // point.xz, approach m/s, effective incident mass kg
    sleeve:vec4f,   // A, B, C and signed lead per radian
}
@group(1) @binding(0) var<storage,read_write> Crossing:array<LeapState>;
@group(1) @binding(1) var<storage,read> Rigging:array<vec4f>;
@group(1) @binding(2) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(3) var<storage,read> Flanks:array<vec4f>;

@group(1) @binding(4) var<storage,read> RimTrace:array<vec4f>;
fn first_touch()->vec4f{
    var before=vec4f(1.e5,0.,0.,0.);
    for(var tick=0u;tick<128u;tick++) {
        var next=vec4f(1.e5,0.,0.,0.);
        for(var k=0u;k<49u;k++){
            let v=RimTrace[49u*tick+k];
            if v.x<next.x {next=v;}
        }
        if next.x<=0. {
            let w=saturate(-next.x/max(.00001,before.x-next.x));
            let hit_s=face::feel_time(tick)-w/24.;
            return vec4f(hit_s,mix(next.zw,before.zw,w),24.*(before.x-next.x));
        }
        before=next;
    }
    // A free crossing of the reference plane is guaranteed for the
    // authored launch range. A missed sample never couples the motor.
    return vec4f(26.,0.,0.,0.);
}

fn support_at(q:u32,angle:f32)->f32 {
    let a=128.*fract(angle*.1591549431);
    let k=u32(floor(a))%128u;
    let l=6272u+q;
    return mix(RimTrace[l+64u*k].x,RimTrace[l+64u*((k+1u)%128u)].x,fract(a));
}

fn bearing_height(angle:f32,pack:f32)->f32 {
    var sum=0.;
    for(var i=23u;i<46u;i++){
        let r=support_at(i,angle);
        sum+=r*r;
    }
    return max(3.,sqrt(sum/23.)-mix(1.57,.62,pack));
}

// Estimate contact length along the advancing tool in the same normal
// coordinates used to settle the centre line. The bank becomes level
// beyond its toe, a second constraint just outside the receiving hole.
fn engagement(angle:f32,shaft:f32,drop:f32,rest:f32,curve:vec4f,origin:vec2f,h:f32)->f32 {
    let n=normalize(vec2f(.615,1.));
    let foot=origin+vec2f(curve.z,curve.z*(curve.x-.5*curve.y*curve.z));
    let tangent=normalize(vec2f(1.,curve.x-curve.y*curve.z));
    let base=n.y*(h+.35-.615*(foot.x+32.)-foot.y);
    let slope_at_toe= -dot(n,tangent);
    var length_m=0.;
    for(var i=0u;i<61u;i+=2u) {
        let q=f32(i)+.5;
        let s=shaft-64.+q;
        let u=curve.w-s;
        let radius=support_at(i,angle);
        let thin=saturate(1.-q/29.);
        let reduction=(rest-1.12)*thin*thin;
        var datum=u*(-tangent.y);
        if u>0. {
            var p=path::sample_arc(max(0.,s),curve.x,curve.y);
            if s<0. {p=path::entry(s,curve.x,.037,1.155);}
            let free=dot(p.xy+origin-foot,n);
            let rest_h=settle::height(u,34.,slope_at_toe,base+rest,reduction,6.9);
            let height_above_toe=mix(p.y+origin.y-.35,
                (u*n.x*.96+rest_h*n.y),drop);
            datum=min(height_above_toe,mix(free,rest_h,drop)-base);
        }
        let coverage=contact::buried_arc(datum,radius);
        let roots=smoothstep(0.,12.,q)*(1.-smoothstep(53.4,62.4,q));
        length_m+=2.*roots*coverage;
    }
    return length_m;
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
    let impact=first_touch();
    let strike=impact.x;
    if Rigging[1].x>5.5 {
        // Prescribed motion: the sand reacts to the moving hull, never
        // changes its clock. Leave powered work and settlement at zero.
        let apex_m=path::arc(b/k,b,k);
        let cross_section=3.14159265*7.8*7.8;
        for(var tick=0u;tick<313u;tick++){
            let t=f32(tick)/12.;
            let distance_m=v*(t-exit_s);
            let phase=profile.w+select(face::thread_roll(shell,distance_m-apex_m),0.,Rigging[1].x>6.5);
            var release=Rigging[10].z;
            if release>0. {
                // Sample the *folded* tip. Following the lengthening
                // valves here would unload the jaw by its own motion.
                let probe=distance_m+.47*Rigging[1].y;
                if probe<0. {
                    let tip=vec2f(x0,y0)+path::entry(probe,b,.037,1.155).xy;
                    let cover=face::slip_face(vec2f(tip.x,0.),profile.x)-tip.y;
                    // rho and g cancel against the load at full depth.
                    release*=1.-smoothstep(0.,Rigging[10].y,cover);
                }
            }
            let pose=vec4f(distance_m,phase,face::gape(distance_m,extent,release),max(0.,v*(t-strike)));
            Crossing[tick]=LeapState(vec4f(b,k,span,extent),pose,vec4f(0.),vec4f(0.),
                vec4f(strike,0.,x0,y0),vec4f(0.),vec4f(impact.yz,min(v,impact.w),950.*cross_section*.615*7.8),sleeve);
        }
        return;
    }
    let initial_end=path::arc(vx*(strike-exit_s),b,k);
    let pin=max(0.,64.-initial_end);
    var release=27.;
    let gravity=9.81*inverseSqrt(1.+.615*.615);
    let crest=(b+.615)/k;
    let high=y0+crest*(b-.5*k*crest);
    let drop=max(1.4,(high-profile.x-.35+.615*(crest+8.))*gravity/9.81-9.61);
    var support=9.61;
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
        // A critically damped impact check dissipates launch momentum.
        // The short elastic dent is independent of paid excavation.
        let rate=mix(5.2,9.6,packing);
        let decay=exp(-age*rate);
        var seat=hit_speed*age*decay+mix(.49,.16,packing)*(1.-(1.+rate*age)*decay);
        // Integrate dv/dt = -v/tau exactly. The former spring reversed
        // the nose at 1/rate. The incoming velocity now survives contact
        // and decays independently of the traction-limited screw feed.
        let tau=Rigging[10].x;
        var coast=.125*(1.-exp(-age*8.));
        if tau>0. {
            seat=hit_speed*tau*(1.-exp(-age/tau));
            coast=.42*(1.-exp(-age/.42));
        }
        let spin_before=profile.w+initial*(min(t,strike)-apex+coast)+state.y;
        let bearing=bearing_height(spin_before,packing);
        // Do not let the whole mass orbit the crest at the spin rate.
        // Average load over adjacent plates while resolving each contact.
        support=mix(support,bearing,select(.226,1.,age<=0.));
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
        let curve=vec4f(b,k,span,extent);
        let length_m=engagement(spin_before,s,fall,support,curve,vec2f(x0,y0),profile.x);
        let wet=contact::loaded(gear,min(1.,length_m/18.));
        var energy_tick=vec2f(0.);
        var peak=0.;
        if age>0. && motor {
            for(var j=0u;j<10u;j++){
                let contact_s=age-f32(9u-j)*dt-limits.x;
                if contact_s<=0. {continue;}
                let dt_step=min(dt,contact_s);
                let ramp=smoothstep(0.,select(.86,.46,tau>0.),contact_s);
                let bed=area*(116000.+105000.*packing+19000.*1.27*min(13.,state.x));
                let resistance=vec2f(bed,.5*density*area);
                let cap=limits.y/max(1.e-5,abs(gear.lead));
                let limit=clamp(max_omega*ramp,-cap,cap);
                let result=contact::step(wet,resistance,limit,drive.x*1.e6*ramp,
                                             inertia,state.w,dt_step);
                let work=abs(result.x)*dt_step*(result.w+inertia*max(0.,abs(result.x)-abs(state.w))/dt_step);
                state=vec4f(state.xy+result.yx*dt_step,result.y,result.x);
                energy_tick+=vec2f(work,max(0.,result.z)*result.y*dt_step)*1.e-6;
                peak=max(peak,work*.000001/dt_step);
                logbook=vec4f(result.zw*1.e-6,logbook.zw);
            }
        }
        if age>0. {s=initial_end+seat+state.x;}
        // Bin the small increments before adding to a 40 GJ ledger.
        logbook=vec4f(logbook.xy,logbook.zw+energy_tick);
        let spin=profile.w+initial*(min(t,strike)-apex+coast)+state.y;
        let breath=face::gape(s,extent,0.);
        Crossing[tick]=LeapState(vec4f(b,k,span,extent),vec4f(s,spin,breath,seat),state,logbook,
                             vec4f(strike,fall,x0,y0),vec4f(support,length_m,bearing,peak),
                             vec4f(impact.yz,min(hit_speed,impact.w),950.*area*.615*bore_radius),sleeve);
    }
}
