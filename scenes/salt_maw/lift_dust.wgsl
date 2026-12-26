//@import "../../stdlib/core/frame_uniform.wgsl" as clock
//@import "collar.wgsl" as ring
//@import "shear_pair.wgsl" as warp
@group(1) @binding(4) var<storage,read> BankRoll:array<vec4f>;
//@import "turbulence.wgsl" as cloud
@group(1) @binding(0) var<storage,read_write> FineDust:array<f32>;
@group(1) @binding(1) var<storage,read> AirFrame:array<vec4f>;
@group(1) @binding(2) var<storage,read> HazeField:array<vec2u>;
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
    return weight*(.46+1.24*opening)*(.14*mist+1.4*d/(.88+.46*d));
}

// The head travels forward through its own expanding wake. Evaluate the
// test cone in the local tangent frame and release it down the flanks.
fn shoulder_sheet(p:vec3f,flow:vec4f)->f32 {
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
// The first curl rides the pressure front. Following curls draw on the
// moving sand around the bore. Work in material metres behind that front
// so the same folds stay together through a seek or a change of grid pitch.
fn bank_crest(p:vec3f,vent:vec4f,receiver:bool,flow:vec4f)->f32 {
    let age=vent.z;
    let h=p.y-vent.y;
    if age<=0. || vent.w>=5.5 || h<= -5. || h>=58. {return 0.;}
    let speed=AirFrame[6].x*flow.z*select(.68,.81,receiver);
    if speed<=.01 {return 0.;}
    let travel=max(0.,h)/speed;
    let s=h-speed*age;
    if s>17. || vent.w-travel>3.5 {return 0.;}
    let root=vec2f(vent.x,0.);
    let wind=.72*AirFrame[7].zw+vec2f(select(1.35,3.75,receiver),0.);
    let xz=p.xz-root-wind*travel;
    let r=length(xz);
    let radial=r-8.1-select(.59,.72,receiver)*h;
    if r<2. || abs(radial)>21. {return 0.;}
    let u=xz/r;
    let seed=select(4.8,29.6,receiver);
    let swell=ring::collar_noise(vec3f(1.83*u,seed+.043*s));
    // Leave a split on the inside of the arc where the head passes.
    // The far side can rise past the crown without veiling the valves.
    let outward=select(-u.x,u.x,receiver)-.38*u.y;
    let flank=smoothstep(-.58,.34,outward+.38*swell.x);
    let front=s-7.6*swell.z;
    let live=smoothstep(0.,.51,age)*smoothstep(-5.,3.,h)*smoothstep(2.,5.,r)
        *(1.-smoothstep(2.,9.,front))*(1.-smoothstep(.1,3.5,vent.w-travel))
        *(1.-smoothstep(3.8,5.5,vent.w))*(1.-smoothstep(25.,51.,h-7.*swell.y));
    if live*flank<.001 {return 0.;}

    // Undo the outward roll in the radial / vertical section. Each roll
    // and its slope die before the nearest centre changes at 12 m.
    let span=6.6+4.7*smoothstep(0.,31.,h);
    let across=radial-4.6*swell.x;
    let q=vec2f(across,front-24.*round(front/24.));
    let core=max(0.,1.-dot(q,q)/(span*span));
    let turn=(4.6+.91*swell.y)*core*core*smoothstep(-2.,10.,h);
    let back=vec2f(across,front)+(cos(turn)-1.)*q+sin(turn)*vec2f(-q.y,q.x);
    let chart=vec3f(u*(2.1+.062*back.x),seed+.093*back.y);
    let fold=ring::collar_noise(1.72*chart+.42*swell);
    let tear=ring::collar_noise(3.57*chart+.67*fold);
    let width=(1.65+.047*max(0.,h))*(.64+.56*flow.w);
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
    return live*flank*curtain*(1.47*burst+feed*(1.04+.83*core));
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
    var billow=bank_sheet(p,a,false,flow)+bank_sheet(p,b,true,flow);
    let loft=AirFrame[13].x;
    if loft>0. {
        let crest=bank_crest(p,a,false,flow)+bank_crest(p,b,true,flow);
        // Retain strands at the lip without filling the gaps aloft.
        billow=mix(billow,.59*billow+crest,loft);
    }
    let skirt=ground_roll(p,b,flow);
    let mantle=shoulder_sheet(p,flow);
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
fn settling_layer(p:vec3f,box:vec4f,area:f32)->vec2f {
    // Camera and sun sample the folded field. Evaluate contact at the
    // inverse-mapped world point, or a two-metre fold can lift the foot.
    let w=warp::dust_push(p,AirFrame[12]);
    let q=clamp((w.xz-box.xz)/box.w+79.5,vec2f(0.),vec2f(158.9999));
    let j=u32(q.x)+160u*u32(q.y);
    let h=w.y-bank_at(j,fract(q)).x;
    let f=bank_at(25600u+j,fract(q));
    let weight=(1.-smoothstep(4.7,10.,h))*AirFrame[11].w;
    if weight<=0. || h< -1.6 {return vec2f(0.,weight);}
    let torn=falling_detail(w.xz,h,f.zw,clock::frame.eye.w);
    let small=ring::collar_noise(vec3f(.57*w.xz+.83*torn.xy,1.16*h+1.58*clock::frame.eye.w));
    let crest=max(.63,f.y*(.74+.39*torn.z)+.41*small.x);
    let fall=(h-.52*crest)/crest;
    let sheet=exp(-1.96*fall*fall)*smoothstep(-1.25,.24,h);
    let streak=smoothstep(-.58,.64,torn.y+.52*small.z+.33*torn.x);
    let load=AirFrame[7].x*AirFrame[11].y*f.x;
    let grains=area*clamp(1.+1.27*torn.x+.84*small.y,.11,2.21);
    return vec2f(grains+load*sheet*(.046+.35*streak*streak),weight);
}
@compute @workgroup_size(128) fn lift_off(@builtin(global_invocation_id) id:vec3u){
    if AirFrame[2].w<=0. {return;}
    let j=id.x;
    let u=vec3f(vec3u(j%160u,j/25600u,(j/160u)%160u))-vec3f(79.5,-.5,79.5);
    let src=smooth_mass(AirFrame[2].xyz+AirFrame[2].w*u,AirFrame[1]);
    let base=lift(u,src.x);
    let veil=airborne(j);
    // Both source estimates overlap near release. Avoid adding a second
    // opaque copy of the same structure at the point of overlap.
    if AirFrame[10].z<.5 {
        FineDust[j]=base+veil;
        return;
    }
    let box=AirFrame[2];
    let p=box.xyz+box.w*u;
    let neck=BurrowSpine[295];
    let delta=p-neck.origin.xyz;
    let along=dot(delta,neck.axis.xyz);
    let radial=length(delta-along*neck.axis.xyz);
    // The rising collar clears a channel through the bank. Its packet
    // estimate extends through the valves unless clipped before transport.
    let open=BurrowSpine[100794u].origin.y;
    let reach=BurrowSpine[100794u].across.w;
    let passage=smoothstep(-22.,-7.,along)*(1.-smoothstep(reach,reach+5.,along));
    let shoulder=7.7+open*2.5*smoothstep(-2.,6.,along);
    let outer=smoothstep(shoulder-.86,shoulder+1.83,radial);
    let clear=1.-passage*(1.-outer);
    let fall=mix(.48,1.,smoothstep(-3.,8.,delta.y));
    let bank=max(base,veil)+.23*min(base,veil);
    var cloud=bank*clear*mix(1.,fall,passage);
    if AirFrame[11].y>0. {
        let column=BankRoll[j%25600u];
        // A falling curtain flares at the slip face. Use the same bed
        // profile as the ballistic solver. Break up the dense foot with
        // tilted shear, then transport and light it with the upper dust.
        let h=p.y-column.x;
        let moving=AirFrame[11].w>0. && h> -6. && h<16.;
        if !moving && (h<= -3. || (src.y<=0. && (column.z<=0. || h>13.))) {
            FineDust[j]=cloud;
            return;
        }
        let time=clock::frame.eye.w;
        let drift=p.xz-AirFrame[7].zw*time;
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
        var near_bed=src.y*broken+lift_off_bank*edge;
        if moving {
            let driven=settling_layer(p,box,src.y);
            near_bed=mix(near_bed,driven.x*edge,driven.y);
        }
        cloud+=near_bed*clear;
    }
    FineDust[j]=cloud;
}
