//@import "../../stdlib/core/frame_uniform.wgsl" as clock
//@import "collar.wgsl" as ring
//@import "shear_pair.wgsl" as warp
@group(1) @binding(4) var<storage,read> BankRoll:array<vec4f>;
@group(1) @binding(5) var<storage,read> AirFeed:array<vec4f>;
@group(1) @binding(6) var<storage,read> Spindrift:array<u32>;
//@import "turbulence.wgsl" as cloud
@group(1) @binding(0) var<storage,read_write> FineDust:array<f32>;
@group(1) @binding(1) var<storage,read> AirFrame:array<vec4f>;
@group(1) @binding(2) var<storage,read> HazeField:array<vec2u>;
@group(1) @binding(7) var<storage,read> Aperture:array<vec4f>;
// Signed radial and axial clearance of the measured inner roll.
// The 80 equiangular rays are the same ones used for ingestion.
fn edge_clearance(p:vec3f)->vec2f {
    let d=p-AirFrame[15].xyz;
    let axis=AirFrame[16].xyz;
    let section=vec2f(dot(d.xy,vec2f(-axis.y,axis.x)),d.z);
    let radius=length(section);
    let angle=80.+atan2(section.y,section.x+1.e-6)*(80./6.28318530718);
    let tick=12.*clock::frame.eye.w;
    let start=626u+80u*u32(tick);
    let a=start+u32(angle)%80u;
    let b=start+(u32(angle)+1u)%80u;
    let edge=mix(mix(Aperture[a].xy,Aperture[b].xy,fract(angle)),
                 mix(Aperture[a+80u].xy,Aperture[b+80u].xy,fract(angle)),fract(tick));
    return vec2f(radius-edge.x,dot(d,axis)-edge.y*smoothstep(0.,max(.1,edge.x),radius));
}

fn smooth_mass(p:vec3f,box:vec4f)->vec2f {
    let grid=(p-box.xyz)/box.w-.5;
    let lo=vec3i(floor(grid));
    if any(lo<vec3i(-1)) || any(lo>=vec3i(96,64,80)) {return vec2f(0.);}
    let a=fract(grid);
    var result=vec2f(0.);
    for(var j=0u;j<8u;j++){
        let off=vec3i(vec3u(j&1u,(j>>1u)&1u,j>>2u));
        let v=lo+off;
        if any(v<vec3i(0)) || any(v>=vec3i(96,64,80)) {continue;}
        let k=select(1.-a,a,off==vec3i(1));
        let cell=983041u+u32(v.x+96*v.y+6144*v.z);
        result+=k.x*k.y*k.z*bitcast<vec2f>(HazeField[cell]);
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

fn lift(u:vec3f,mass:f32)->f32 {
    let box=AirFrame[2];
    let pos=box.xyz+box.w*u;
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
// A packet footprint can vanish within one tick. Reconstruct the history
// of the released sheet from distance along its generator instead. This
// makes the leading curl and the last puff independent of render order.
fn bank_sheet(p:vec3f,vent:vec4f,receiver:bool,flow:vec4f)->f32 {
    let age=vent.z;
    let after=vent.w;
    if age<=0. || after>=5.5 {return 0.;}
    let h=p.y-vent.y;
    if h< -12. || h>48. || abs(p.x-vent.x)>56. || abs(p.z)>47. {return 0.;}
    let wind=AirFrame[7].zw;
    let distance_up=max(0.,h+5.);
    let advect=distance_up/13.;
    let lean=select(.32,-.16,receiver);
    let xz=p.xz-vec2f(vent.x+lean*distance_up,0.)-wind*advect;
    let radius=length(xz);
    let travel=distance_up+.39*max(0.,radius-7.);
    let lag=travel/(14.1*flow.z);
    let when=age-lag;
    if when< -.49 || after-lag>2.8 {return 0.;}
    let phase=select(0.,13.7,receiver);
    let n=ring::collar_noise(vec3f(.071*xz,travel*.061-.74*age*flow.z+phase));
    let rise=distance_up+3.4*n.z;
    let alive=smoothstep(-.43,.38,when+.34*n.y)*(1.-smoothstep(-.4,2.6,after-lag));
    let fade=1.-smoothstep(19.,43.,rise);
    let foot=smoothstep(-11.,-2.,h);
    let opening=exp(-.34*max(0.,when)*max(0.,when));
    let weight=alive*fade*foot*smoothstep(0.,.34,age)*(1.-smoothstep(3.,5.5,after));
    if weight<.001 {return 0.;}
    // The fast lip entrains a wider, slower rim. Turn the cross section
    // backwards around that rim to keep folds moving after the burst.
    let z=rise/7.8;
    let r=radius/(7.9+.92*n.x);
    let radial=xz/max(.001,radius);
    let offset=vec2f(r-1.-.43*z-.18*n.y,z-1.25*age*flow.z+.31*n.x);
    let roll=2.8*exp(-1.14*dot(offset,offset));
    let bend=sin(roll)*offset.y+(cos(roll)-1.)*offset.x;
    let local=vec3f(radial*(r+.64*bend-.16*n.x),z-.47*sin(roll)*offset.x);
    let d=cloud::fog(local,.84*age*flow.z+phase,vec4f(flow.x,1.,flow.z,flow.w),AirFrame[3].w,AirFrame[4]);
    let mist=select(1.,.34,AirFrame[10].x>0.)*exp(-1.35*offset.x*offset.x)*(.78+.42*n.z);
    // The returning shaft splits the receiving fan. Keep the low
    // skirt on both sides, but stop the upper sheet crossing the body.
    var side=1.;
    if receiver && AirFrame[13].z>0. {
        let away=smoothstep(-.58,.34,radial.x-.38*radial.y);
        side-=AirFrame[13].z*smoothstep(8.,18.,h)*(1.-away);
    }
    return side*weight*(.46+1.24*opening)*(.14*mist+1.4*d/(.88+.46*d));
}

// The head travels forward through its own expanding wake. Evaluate the
// test cone in the local tangent frame and release it down the flanks.
fn shoulder_sheet(p:vec3f,flow:vec4f)->f32 {
    let amount=AirFrame[13].z;
    if amount<=0. {return tangent_shoulder(p,flow);}
    let shreds=falling_shoulder(p,flow);
    if amount>=1. {return shreds;}
    return mix(tangent_shoulder(p,flow),shreds,amount);
}

fn falling_shoulder(p:vec3f,flow:vec4f)->f32 {
    let age=AirFrame[8].z;
    let speed=AirFrame[6].x;
    if age<=.27 || age>=4.48 || speed<=.01 || abs(p.z)>33. {return 0.;}
    let neck=BurrowSpine[295];
    let off=p-neck.origin.xyz;
    let behind= -dot(off,neck.axis.xyz);
    if behind<=0. || length(off)>2.*speed+35. {return 0.;}

    // A released parcel keeps its old tangent even as the head dives.
    // Under linear drag, initial velocity acts for B = tau*(1-exp(-a/tau))
    // and the wind plus terminal fall speed act for the remaining a-B.
    let tau=1.1;
    let wind=AirFrame[7].zw;
    let terminal=vec3f(wind.x,-9.81*tau,wind.y);
    let carry=.31*speed;
    let limit=min(age,1.94);
    var a=min(behind/speed,limit);
    var xy=vec2f(0.);
    var along=0.;
    var b=0.;
    for(var step=0u;step<4u;step++){
        // Slot zero is live. Interpolate the two recorded collar poses
        // bracketing release, then solve for zero axial gap in that frame.
        let tick=clamp(12.*(clock::frame.eye.w-a),0.,312.);
        let i=min(311u,u32(tick));
        let j=321u*(i+1u)+295u;
        let left=BurrowSpine[j];
        let right=BurrowSpine[j+321u];
        let w=tick-f32(i);
        let origin=mix(left.origin.xyz,right.origin.xyz,w);
        let axis=normalize(mix(left.axis.xyz,right.axis.xyz,w));
        let decay=exp(-a/tau);
        b=tau*(1.-decay);
        let delta=p-origin-terminal*(a-b);
        along=dot(delta,axis)-carry*b;
        xy=vec2f(delta.z,dot(delta.xy,vec2f(-axis.y,axis.x)));
        if step==3u {break;}
        let bend=12.*(left.axis.xyz-right.axis.xyz);
        let rate=speed-carry*decay-(1.-decay)*dot(terminal,axis)+dot(delta,bend);
        a=clamp(a-along/max(.4*speed,rate),0.,limit);
    }

    // Exhaust the sand riding the crest before the nose turns down.
    // The older shreds continue to fall on their own clock.
    let birth=age-a;
    let supply=smoothstep(.27,.74,birth)*(1.-smoothstep(1.28,2.54,birth));
    let live=supply*smoothstep(.04,.29,a)*(1.-smoothstep(.94,1.94,a));
    let r=length(xy);
    let gap=r-8.45-.29*speed*b;
    if live<.001 || abs(gap)>9. || r<3. || abs(along)>3. {return 0.;}
    let u=xy/r;
    // Follow the same azimuth and release time through the fold. A
    // difference in launch speed fans adjacent streaks apart in flight.
    let gust=ring::collar_noise(vec3f(2.16*u,1.47*birth+11.3));
    let curl=ring::collar_noise(vec3f(4.36*u,2.68*birth+27.1)+.58*gust);
    let width=.7+flow.w*(.68+1.26*b);
    let depth=(gap-(.64+2.45*b)*gust.y-.87*curl.x)/width;
    let tips=ring::collar_noise(vec3f(8.73*u,4.17*birth+.36*depth)+.61*curl);
    let edge=depth-.38*tips.z;
    let flank=smoothstep(-.35,.45,u.y+.22*gust.x)*(1.-.71*smoothstep(.62,1.,u.y));
    let split=smoothstep(-.37,.54,gust.z+.81*curl.y+.53*tips.x);
    let streak=mix(1.,.045+1.86*split*split,AirFrame[3].w);
    return live*flank*streak*(1.35/width)*exp(-.91*edge*edge-.72*along*along);
}

fn tangent_shoulder(p:vec3f,flow:vec4f)->f32 {
    let collar=BurrowSpine[295];
    let behind=dot(collar.origin.xyz-p,collar.axis.xyz);
    if behind< -7. || behind>52. {return 0.;}
    let flat=vec3f(-collar.axis.y,collar.axis.x,0.);
    let off=p-collar.origin.xyz;
    let xy=vec2f(off.z,dot(flat,off));
    let z=behind/8.4;
    let age=AirFrame[8].z;
    var gate=smoothstep(.02,.67,age)*(1.-smoothstep(2.6,5.1,age))*smoothstep(-6.,6.,behind)
        *(1.-smoothstep(29.,51.,behind))*smoothstep(-.35,.1,age-behind/24.);
    if gate<.001 || length(xy)>45. {return 0.;}
    var point=vec3f(xy/8.6,z);
    if AirFrame[10].z>.5 {
        // Shreds sweep over the crest, shear off and fall down the lee
        // flank. Their undulation travels downstream with released sand.
        let age_m=behind-.69*clock::frame.eye.w*AirFrame[6].x;
        let n=ring::collar_noise(vec3f(.12*xy,.095*age_m));
        let crest=vec2f(xy.x,xy.y-.071*max(0.,behind));
        let radius=length(crest);
        let theta=atan2(crest.y,crest.x+.0001)+.17*n.x+.072*sin(.24*age_m);
        let outer=vec2f(cos(theta),sin(theta));
        point=vec3f(outer*(radius/8.6+.16*n.z),z+.23*n.y);
        gate*=smoothstep(6.6,9.6,radius+.56*n.z)*smoothstep(-2.,6.,behind);
        gate*=.13+.87*smoothstep(-.33,.71,outer.y+.19*n.y);
    }
    let d=cloud::fog(point,age*flow.z*1.47,vec4f(flow.x,1.,flow.z,flow.w),AirFrame[3].w,AirFrame[4]);
    if AirFrame[10].x>0. {
        // Keep empty space between folded strands as the rim opens.
        return gate*d/(.94+.13*d);
    }
    return gate*d/(.65+.49*d);
}
// Sand rebounds outwards along the receiving bank. Slower fines keep
// arriving from the buried flanks until the tail is through the opening.
fn ground_roll(p:vec3f,vent:vec4f,flow:vec4f)->f32 {
    let age=vent.z;
    let h=p.y-vent.y;
    if age<=0. || h>22. || h< -3. || vent.w>4. {return 0.;}
    let xy=p.xz-vec2f(vent.x,0.)-AirFrame[7].zw*(.14*h);
    let r=length(xy);
    if r>48. || r<.002 {return 0.;}
    let u=xy/r;
    let z=(r-5.)/7.;
    let lag=max(0.,r-6.)/12.;
    let released=age-lag;
    if released< -.29 {return 0.;}
    let n=ring::collar_noise(vec3f(2.8*u,.49*z-.68*age)+vec3f(27.,18.,9.));
    let top=7.+3.7*n.x+1.8*n.z;
    let layer=(h-top)/6.4;
    let live=smoothstep(-.26,.49,released+.23*n.z)*smoothstep(0.,.45,age)
        *(1.-smoothstep(0.,2.45,vent.w-lag))*(1.-smoothstep(18.,43.,r));
    let floor_haze=exp(-1.35*layer*layer)*(.8+.42*n.y);
    let profile=vec3f(u*(1.+.43*z+layer*.63),z+.26*n.y);
    let d=cloud::fog(profile,age*1.12,vec4f(flow.x,1.,flow.z,flow.w),AirFrame[3].w,AirFrame[4]);
    return live*(.42+.56*exp(-.69*released*released)+.42*smoothstep(-2.,0.,vent.w))
        *(.28*floor_haze+1.45*d/(.83+.52*d));
}
fn bank_at(i:u32,u:vec2f)->vec4f {
    return mix(mix(BankRoll[i],BankRoll[i+1u],u.x),
               mix(BankRoll[i+160u],BankRoll[i+161u],u.x),u.y);
}
fn release_at(u:vec2f,t:f32,receiver:bool)->vec4f {
    let a=64.+10.18591636*atan2(u.y,u.x+1.e-6)-.5;
    let i=u32(a)&63u;
    let j=(i+1u)&63u;
    let q=clamp(12.*t,0.,312.);
    let k=min(u32(q),311u);
    let offset=128u*k+select(0u,64u,receiver);
    let a0=mix(AirFeed[offset+i],AirFeed[offset+j],fract(a));
    let a1=mix(AirFeed[offset+128u+i],AirFeed[offset+128u+j],fract(a));
    return mix(a0,a1,q-f32(k));
}
fn emerged()->f32 {
    return AirFrame[14].z;
}

// The first curl rides the pressure front. Following curls draw on the
// moving sand around the bore. Work in material metres behind that front
// so the same folds stay together through a seek or a change of grid pitch.
fn bank_crest(p:vec3f,vent:vec4f,receiver:bool,flow:vec4f)->f32 {
    let age=vent.z;
    let h=p.y-vent.y;
    if age<=0. || vent.w>=5.5 || h<= -5. || h>=58. {return 0.;}
    let speed=AirFrame[6].x*flow.z*select(.68,.81,receiver);
    if speed<=.01 {return 0.;}
    let height=max(0.,h);
    let travel=height/speed;
    let root=vec2f(vent.x,0.);
    let wind=.72*AirFrame[7].zw+vec2f(select(1.35,3.75,receiver),0.);
    let xz=p.xz-root-wind*travel;
    let r=length(xz);
    let radial=r-8.1-select(.59,.72,receiver)*h;
    if r<2. || abs(radial)>21. {return 0.;}
    let u=xz/r;
    // Compare the filtered vertical impulse at tick four with a sector
    // of the moving curtain, all per unit bulk density. Keep the
    // launch direction's impulse after detachment. Sampling the latest
    // release instead would make an old crest pulse with every new rib.
    var lag=0.;
    if !receiver && AirFrame[17].y>.5 && AirFrame[13].z>0. {
        let source=clock::frame.eye.w-max(0.,age-4./12.);
        let impulse=release_at(u,source,false).y;
        let reference=(6.2831853*8.1/64.)*1.65*speed*speed/12.;
        let deficit=(reference-impulse)/(reference+impulse);
        // Approximate the delay as a distance. Start quadratically
        // as the sector expands. Keep the flight time derivative
        // above zero even for a high-impulse jet at large height.
        lag=AirFrame[13].z*.75*deficit*height*height/(height+2.*8.1/.59);
    }
    let s=h+lag-speed*age;
    if s>17.+3.15*AirFrame[13].z || vent.w-travel>3.5 {return 0.;}
    let seed=select(4.8,29.6,receiver);
    let swell=ring::collar_noise(vec3f(1.83*u,seed+.043*s));
    // Leave a split on the inside of the arc where the head passes.
    // The far side can rise past the crown without veiling the valves.
    let outward=select(-u.x,u.x,receiver)-.38*u.y;
    let flank=smoothstep(-.58,.34,outward+.38*swell.x);
    // Undo the outward roll in the radial / vertical section. Each roll
    // and its slope die before the nearest centre changes at 12 m.
    let span=6.6+4.7*smoothstep(0.,31.,h);
    let across=radial-4.6*swell.x;
    let amount=AirFrame[13].z;
    // The leading crest rolls into clear air. Discharge at this
    // azimuth supplies the curtain behind it. Avoid snapping the
    // vortex centre to a new position every 24 metres.
    var trail=vec4f(0.);
    var spread=0.;
    var speed_up=0.;
    var advance=0.;
    if amount>0. {
        // A fast outer sheet overtakes the roll. Integrate two
        // transport speeds on the same discharge history. Using only
        // the slow speed samples an empty vent at the crown.
        let delay=max(0.,h+lag-1.6)/speed;
        let now=clock::frame.eye.w;
        let slow=release_at(u,now-delay,receiver);
        let fast=release_at(u,now-.675*delay,receiver);
        // The outer population reaches clear air first. Advance the
        // leading edge and its roll together, or the slow cutoff
        // deletes the fast material even at high discharge.
        if !receiver {
            advance=amount*3.15*smoothstep(4.,19.,h)*smoothstep(.03,1.1,fast.x);
        }
        trail=mix(slow,fast,.47+.22*exp(-.0038*s*s));
        let v=trail.yz/max(.0001,trail.x);
        let weight=amount*smoothstep(.005,.22,trail.x);
        spread=weight*clamp(.086*(v.y-6.),-.84,.92);
        speed_up=weight*clamp(.11*(v.x-13.),-.93,.93);
    }
    let front=s-7.6*swell.z-advance;
    let live=smoothstep(0.,.51,age)*smoothstep(-5.,3.,h)*smoothstep(2.,5.,r)
        *(1.-smoothstep(2.,9.,front))*(1.-smoothstep(.1,3.5,vent.w-travel))
        *(1.-smoothstep(3.8,5.5,vent.w))*(1.-smoothstep(25.,51.,h-7.*swell.y));
    if live*flank<.001 {return 0.;}

    let q=vec2f(across-spread,front-speed_up);
    let repeated=vec2f(across,front-24.*round(front/24.));
    let core=max(0.,1.-dot(q,q)/(span*span));
    let periodic=max(0.,1.-dot(repeated,repeated)/(span*span));
    let turn=(4.6+.91*swell.y)*core*core*smoothstep(-2.,10.,h);
    let roll=(4.6+.91*swell.y)*periodic*periodic*smoothstep(-2.,10.,h);
    let old_back=vec2f(across,front)+(cos(roll)-1.)*repeated+sin(roll)*vec2f(-repeated.y,repeated.x);
    let back=mix(old_back,cos(turn)*q+sin(turn)*vec2f(-q.y,q.x),amount);
    let chart=vec3f(u*(2.1+.062*back.x),seed+.093*back.y);
    let fold=ring::collar_noise(1.72*chart+.42*swell);
    let tear=ring::collar_noise(3.57*chart+.67*fold);
    let width=(1.65+.047*max(0.,h))*(.64+.56*flow.w)
        *(1.+select(.38,.05,receiver)*amount*smoothstep(5.,15.,h));
    let depth=(back.x+.35*span+1.73*fold.z+.81*tear.x)/width;
    let broken=smoothstep(-.26,.35,swell.y+.67*fold.x+.35*tear.z);
    let curtain=exp(-.91*depth*depth)*broken*(.84+.36*fold.y+.27*tear.y);
    if curtain<.001 {return 0.;}

    var feed=1.;
    if AirFrame[11].w>0. {
        // Read the lip, not the ground below the drifting puff. The
        // measured load feeds the skirt even after the front detaches.
        let box=AirFrame[2];
        let grid=clamp((root+8.6*u-box.xz)/box.w+79.5,vec2f(0.),vec2f(158.9999));
        let load=bank_at(25600u+u32(grid.x)+160u*u32(grid.y),fract(grid)).x;
        feed=mix(1.,.34+1.18*load,AirFrame[11].w);
    }
    let burst=exp(-.0046*front*front);
    let old=1.47*burst+feed*(1.04+.83*periodic);
    // Thin sprays add in proportion to discharge. At high projected
    // loads most of a given footprint is already covered.
    let surge=1.-exp(-6.1*trail.x);
    let wake=1.-exp(-6.5*trail.w);
    let energy=surge*(1.18+1.64*burst+.62*core)+1.1*wake;
    // The continuing discharge after impact fills an expanding sheet.
    // Once the initial compression wave has passed, a fixed flux per
    // sector is diluted by circumference and by the thickness of the roll.
    var dilution=1.;
    if receiver && amount>0. {
        let fill=min(1.,(8.1*1.65)/(max(8.1,r)*width));
        dilution=mix(1.,fill,amount*smoothstep(4.,6.,age-travel));
    }
    return live*flank*curtain*mix(old,energy*dilution,amount);
}
fn airborne(j:u32)->f32 {
    let gains=AirFrame[7].xy;
    if max(gains.x,gains.y)<=0. {return 0.;}
    let box=AirFrame[2];
    let cell=vec3f(vec3u(j%160u,j/25600u,(j/160u)%160u))-vec3f(79.5,-.5,79.5);
    let p=box.xyz+box.w*cell;
    let flow=AirFrame[0];
    let a=AirFrame[8];
    let b=AirFrame[9];
    let amount=AirFrame[13].z;
    let free=mix(1.,emerged(),amount);
    // The rear bank clears first. Powder can rise in the lee of the
    // head before the forward rim has a free path into the air.
    let lip=AirFrame[14];
    let lee=smoothstep(1.,9.,lip.x-p.x);
    // Before there is room for an expanding curl, the ascending
    // spray follows the measured compression footprint. Limit the
    // upper front by distance travelled since clearing this bank.
    let rise=max(0.,lip.y-a.y+2.4);
    let room=max(smoothstep(7.,23.,lip.x-a.x),
        1.-smoothstep(.79*rise-1.8,1.17*rise+1.5,p.y-a.y));
    let swept=max(free,smoothstep(-2.3,7.2,lip.w)*lee)*mix(1.,room,amount);
    var billow=bank_sheet(p,a,false,flow)*swept+bank_sheet(p,b,true,flow);
    let loft=AirFrame[13].x;
    if loft>0. {
        let crest=bank_crest(p,a,false,flow)*swept+bank_crest(p,b,true,flow);
        // Retain strands at the lip without filling the gaps aloft.
        billow=mix(billow,mix(.59,.545,amount)*billow+crest,loft);
    }
    let skirt=ground_roll(p,b,flow)*(1.-.11*amount);
    let mantle=shoulder_sheet(p,flow)*free;
    let edge=min(min(80.-abs(cell.x),80.-abs(cell.z)),min(cell.y,128.-cell.y));
    return flow.y*smoothstep(0.,6.,edge)*(.095*gains.x*(billow+skirt)+.096*gains.y*mantle);
}
// Periodic two-phase backtraces keep a moving flow from stretching its
// fine pattern indefinitely. Both weights and their derivatives vanish
// at a wrap. Positive height in the lookup means downward settling.
fn falling_detail(xz:vec2f,h:f32,v:vec2f,time:f32)->vec3f {
    let phase=fract(.58*time);
    let a=(phase-.5)/.58;
    let b=(fract(phase+.5)-.5)/.58;
    let m=vec3f(.31*xz,.63*h+1.06*time);
    let velocity=vec3f(.31*v,0.);
    let ridge=ring::collar_noise(m-velocity*a);
    let gap=ring::collar_noise(m-velocity*b+vec3f(12.7,7.4,-8.1));
    return mix(gap,ridge,.5-.5*cos(6.2831853*phase));
}
// Undo one roll at the advancing edge of bank_roll::toe. The phase is
// distance behind its 11 m/s front. The displaced coordinates (x,z,h)
// carry the strands around the lip, never the terrain contact test.
fn toe_turn(xz:vec2f,ground:f32,h:f32,vent:vec4f)->vec3f {
    let age=vent.z;
    if age<=0. || age>=4.5 || h>=7. {return vec3f(0.);}
    let d=xz-vec2f(vent.x,0.)-.48*AirFrame[7].zw*age;
    let r=length(d);
    let travel=length(vec2f(max(0.,r-7.),.56*(ground-vent.y)));
    let q=vec2f(travel-11.*age,h-2.35);
    let core=max(0.,1.-dot(q,q)/(4.5*4.5));
    if core<=0. {return vec3f(0.);}
    let turn=2.46*core*core*smoothstep(3.,8.,r)*smoothstep(0.,.45,age)
        *(1.-smoothstep(3.5,4.5,age));
    let shift=(cos(turn)-1.)*q+sin(turn)*vec2f(-q.y,q.x);
    return vec3f(d*(shift.x/max(.001,r)),shift.y);
}
fn dune_sheet(w:vec3f,bed:vec4f,f:vec4f,area:f32,pitch:f32)->f32 {
    // The driven layer used to replace the toe even in an empty column.
    // Fill only its unoccupied fraction. The packet area stays separate.
    let toe=.34*bed.z*(1.-f.x);
    let load=f.x+toe;
    if load<=0. && area<=0. {return 0.;}
    let h=w.y-bed.x;
    let turn=smoothstep(0.,.38,bed.z)*(toe_turn(w.xz,bed.x,h,AirFrame[8])
                                       +toe_turn(w.xz,bed.x,h,AirFrame[9]));
    let v=mix(.27*AirFrame[7].zw,f.zw,smoothstep(.04,.35,f.x));
    // Limit texture stretch at the fastest launches. Only detail follows
    // this velocity. The mass and momentum remain on the measured grid.
    let velocity=v*inverseSqrt(1.+dot(v,v)/64.);
    let xz=w.xz+turn.xy-.17*smoothstep(.2,4.,h)*velocity;
    let y=h+turn.z;
    let t=clock::frame.eye.w;
    // Both scales descend at 3.66 m/s. Attenuate the smaller one as
    // cells widen, keeping the world coordinates fixed across the cut.
    let torn=falling_detail(xz,.46*y,velocity,t);
    let small=(1.-smoothstep(.57,1.16,pitch))*ring::collar_noise(
        vec3f(.47*(xz-.27*AirFrame[7].zw*t)+.49*torn.xy,.61*y+2.23*t));
    let grains=area*(1.+.66*torn.x+.26*small.y)*smoothstep(-1.6,.0,h);
    let depth=mix(f.y,bed.w,toe/max(.0001,load));
    let crest=max(1.02,depth*(.88+.29*torn.z+.15*small.x));
    // The Gaussian has variance crest²/4. Add the cell variance pitch²/12
    // and compensate the peak so widening the box preserves its integral.
    let width=sqrt(crest*crest+pitch*pitch/3.);
    let fall=(y-.55*crest)/width;
    let sheet=(crest/width)*exp(-2.*fall*fall)*smoothstep(-1.25,.24,h);
    let streak=smoothstep(-.56,.63,torn.y+.42*small.z+.32*torn.x);
    return grains+AirFrame[7].x*AirFrame[11].y*load*sheet*(.052+.32*streak*streak);
}
fn settling_layer(w:vec3f,box:vec4f,area:f32)->vec2f {
    // Camera and sun sample the folded field. Evaluate contact at the
    // inverse-mapped world point, or a two-metre fold can lift the foot.
    let q=clamp((w.xz-box.xz)/box.w+79.5,vec2f(0.),vec2f(158.9999));
    let j=u32(q.x)+160u*u32(q.y);
    let bed=bank_at(j,fract(q));
    let h=w.y-bed.x;
    let f=bank_at(25600u+j,fract(q));
    let amount=AirFrame[13].z;
    let weight=(1.-smoothstep(4.7,10.+3.*amount,h))*AirFrame[11].w;
    if weight<=0. || h< -1.6 {return vec2f(0.,weight);}
    var rolling=0.;
    if amount>0. {
        rolling=dune_sheet(w,bed,f,area,box.w);
        if amount>=1. {return vec2f(rolling,weight);}
    }
    let torn=falling_detail(w.xz,h,f.zw,clock::frame.eye.w);
    let small=ring::collar_noise(vec3f(.57*w.xz+.83*torn.xy,1.16*h+1.58*clock::frame.eye.w));
    let crest=max(.63,f.y*(.74+.39*torn.z)+.41*small.x);
    let fall=(h-.52*crest)/crest;
    let sheet=exp(-1.96*fall*fall)*smoothstep(-1.25,.24,h);
    let streak=smoothstep(-.58,.64,torn.y+.52*small.z+.33*torn.x);
    let load=AirFrame[7].x*AirFrame[11].y*f.x;
    let grains=area*clamp(1.+1.27*torn.x+.84*small.y,.11,2.21);
    let original=grains+load*sheet*(.046+.35*streak*streak);
    return vec2f(mix(original,rolling,amount),weight);
}
@compute @workgroup_size(128) fn lift_off(@builtin(global_invocation_id) id:vec3u){
    if AirFrame[2].w<=0. {return;}
    let j=id.x;
    let u=vec3f(vec3u(j%160u,j/25600u,(j/160u)%160u))-vec3f(79.5,-.5,79.5);
    let amount=AirFrame[13].z;
    let free=mix(1.,emerged(),amount);
    let box=AirFrame[2];
    let p=box.xyz+box.w*u;
    // Only the procedural eddies live in folded coordinates. Put
    // the ground, throat and displaced flight area in the same world
    // chart used to inject the particles and trace the light.
    let moving_cover=AirFrame[17].y>.5;
    var world=p;
    if AirFrame[12].w>0. {world=warp::dust_push(p,AirFrame[12]);}
    let point=select(p,world,moving_cover);
    let src=smooth_mass(point,AirFrame[1]);
    let base=lift(u,src.x)*mix(.009,1.,free);
    var veil=airborne(j);
    if AirFrame[13].w>0. && veil>1.e-5 {
        // A Poisson distribution of unresolved one-metre parcels
        // transmits exp(-L*(1-exp(-sigma))) over L metres. Apply this
        // once before light and camera integration, and never to the
        // measured near-bed population.
        let scale=max(AirFrame[11].x,.0001);
        let tau=veil*scale;
        let packed=select(1.-exp(-tau),tau*(1.-.5*tau),tau<.001);
        veil=mix(veil,packed/scale,AirFrame[13].w);
    }
    // Both source estimates overlap near release. Avoid adding a second
    // opaque copy of the same structure at the point of overlap.
    if AirFrame[10].z<=.5 {
        FineDust[j]=base+veil;
        return;
    }
    let neck=BurrowSpine[295];
    let delta=point-neck.origin.xyz;
    let along=dot(delta,neck.axis.xyz);
    let radial=length(delta-along*neck.axis.xyz);
    // The rising collar clears a channel through the bank. Its packet
    // estimate extends through the valves unless clipped before transport.
    let open=BurrowSpine[100794u].origin.y;
    let reach=BurrowSpine[100794u].across.w;
    let passage=smoothstep(-22.,-7.,along)*(1.-smoothstep(reach,reach+5.,along));
    let shoulder=7.7+open*2.5*smoothstep(-2.,6.,along);
    let outer=smoothstep(shoulder-.86,shoulder+1.83,radial);
    var clear=1.-passage*(1.-outer);
    if AirFrame[17].z>0. && AirFrame[15].w>.1 && clock::frame.eye.w<6. &&
       distance(world,AirFrame[15].xyz)<24. {
        let gap=edge_clearance(world);
        // The cylindrical approximation leaves a ring of empty air
        // between the lobes. Restrict it to the shaft behind the jaw.
        let transition=smoothstep(-8.,-1.,gap.y)*(1.-smoothstep(16.,24.,distance(world,AirFrame[15].xyz)));
        let free=max(smoothstep(.24,2.12,gap.x),smoothstep(.24,2.12,gap.y));
        clear=mix(clear,free,transition*(1.-smoothstep(5.,6.,clock::frame.eye.w)));
    }
    let fall=mix(.48,1.,smoothstep(-3.,8.,delta.y));
    let bank=max(base,veil)+.23*min(base,veil);
    var cloud=bank*clear*mix(1.,fall,passage);
    var column=BankRoll[j%25600u];
    if moving_cover {
        let q=clamp((world.xz-box.xz)/box.w+79.5,vec2f(0.),vec2f(158.9999));
        column=bank_at(u32(q.x)+160u*u32(q.y),fract(q));
    }
    let h=point.y-column.x;
    if AirFrame[11].y>0. {
        // A falling curtain flares at the slip face. Use the same bed
        // profile as the ballistic solver. Break up the dense foot with
        // tilted shear, then transport and light it with the upper dust.
        let moving=AirFrame[11].w>0. && h> -6. && h<16.;
        // A sparse packet cell can still contain rising contact
        // spray. Skip the empty foot only, never the whole voxel.
        if moving || (h> -3. && (src.y>0. || (column.z>0. && h<=13.))) {
            let time=clock::frame.eye.w;
            let drift=point.xz-AirFrame[7].zw*time;
            let eddy=ring::collar_noise(vec3f(.19*drift,.34*h-1.27*time));
            let under=1.-smoothstep(1.,14.,h);
            let curl=ring::collar_noise(vec3f(.30*drift+.63*eddy.xy,.63*h+.74*eddy.z-1.9*time));
            let broken=clamp(1.+under*(1.2*eddy.x+.77*curl.z),.14,2.35);
            // The low curl is a separate entrainment source. Its leading
            // edge rolls over dense sand and tears open at the windward lip.
            let height=max(.92,column.w);
            let above=(h-.53*height+1.33*eddy.z+.72*curl.y)/height;
            let sheet=exp(-2.35*above*above)*smoothstep(-2.,.7,h);
            let roll=sheet*column.z*AirFrame[7].x*AirFrame[11].y;
            let ribs=smoothstep(-.51,.46,eddy.y+.41*curl.x+.32*eddy.z);
            let lift_off_bank=.19*roll*(.18+2.15*ribs*ribs);
            let border=min(80.-abs(u.x),80.-abs(u.z));
            let edge=smoothstep(0.,5.,border);
            // src.y is the measured area already removed from explicit
            // grains. It can escape wherever the local bed opens, even
            // while the lip centre is under the dune. Clip in space once.
            // This grain area was taken from the coarse launch. The
            // pressure and the sliding skin are the only local paths
            // for escape before the coarse opening reaches air.
            let exposed=select(1.,free,AirFrame[17].z>0.);
            let low=src.y*select(mix(.008,1.,free),exposed*smoothstep(-box.w,.18,h),moving_cover);
            var near_bed=low*broken+lift_off_bank*edge;
            if moving {
                let driven=settling_layer(world,box,low);
                near_bed=mix(near_bed,driven.x*edge,driven.y);
            }
            cloud+=near_bed*clear;
        }
    }
    if amount>0. && clock::frame.eye.w<7.5 && u.y>1. && u.y<127. && abs(u.x)<78.5 && abs(u.z)<78.5 {
        if h> -1.1 && h<22. {
            // Tent deposited parcels, then one isotropic [1,6,1]
            // neighbourhood to soften subcell streaks. Clear only the
            // throat itself. Contact spray belongs on the outer lip.
            let center=f32(Spindrift[j]);
            let sides=f32(Spindrift[j-1u])+f32(Spindrift[j+1u])+f32(Spindrift[j-160u])+
                f32(Spindrift[j+160u])+f32(Spindrift[j-25600u])+f32(Spindrift[j+25600u]);
            let sigma=(6.*center+sides)/(12.*1048576.*box.w*box.w*box.w);
            let bore=1.-passage*(1.-smoothstep(1.85,5.23,radial));
            let clearance=smoothstep(select(-1.1,-.5*box.w,moving_cover),.17,h);
            if AirFrame[17].z>0. {
                // The projected charge is already local. Unresolved
                // clumps screen one another over one carrier cell.
                let length_m=max(.0001,box.w*AirFrame[11].x);
                let tau=sigma*length_m;
                let spray=select((1.-exp(-tau))/length_m,sigma*(1.-.5*tau),tau<.001);
                cloud+=amount*spray*bore*clearance;
            }else{
                let spray=amount*sigma/(1.+.38*sigma)*bore*clearance;
                cloud+=spray/(1.+.87*cloud);
            }
        }
    }
    // Air accelerates through the opening. At fixed flux, residence and
    // optical thickness decrease as approach speed rises. The axial
    // factor is the solid angle of a disk divided by 2 pi, with a soft
    // transverse cutoff. Evaluate in the frame of the measured aperture.
    let inlet=AirFrame[15];
    let motion=AirFrame[16];
    if cloud>0. && amount>0. && motion.y>.01 && inlet.w>.1 &&
       distance(world,inlet.xyz)<6.*inlet.w+8. {
        let offset=(world-inlet.xyz)/inlet.w;
        let z=dot(offset,motion.xyz);
        let r=length(offset-z*motion.xyz);
        let forward=max(0.,z);
        let disk=1.-forward*inverseSqrt(1.+forward*forward);
        let lateral=1.-smoothstep(.72,1.46,r/sqrt(1.+.35*forward*forward));
        let near=smoothstep(-2.45,-1.12,z)*(1.-smoothstep(3.6,4.9,z));
        let approach=motion.w*disk*lateral*near*smoothstep(.01,.57,motion.y);
        let drift=max(1.4,.6*length(AirFrame[7].zw));
        cloud*=mix(1.,drift/(drift+approach),amount);
    }
    if moving_cover {cloud*=smoothstep(-box.w,.0,h);}
    FineDust[j]=cloud;
}
