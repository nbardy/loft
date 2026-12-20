// Engine study fork of ../../lab/swarm.wgsl. render.cjs appends the block from shape.js (gen/swarm.wgsl):
//   SHAPED   locate() follows the shape's wall (engineDelta), so embers stay inside the new glass;
//   FEED_ON  an ember is born at the mouth of its feed tube, pushed along the tube and eased into its orbit
//            over FEED_TIME seconds (feedMove); Fly.feed = (mouth, -(tube + 1));
//   VENT_ON  the ring leak: embers by the hull end seep out of the seam between ring and glass (ventMove);
//            Fly.feed = (start, leak second).
// All off (today, no tubes, no vent) is the lab's swarm.
// Lab fork of ../camera/swarm.wgsl: adds the glow curve (Dials rows 266, 267) to drift. Camera study fork of ../embers/swarm.wgsl: the station law reads Dials row 265.
// Resident counterpart of fireflies.js. The strongest possible feed is
// 140 * 1.12 births/s. At most ceil(17 * 156.8) = 2666 births can overlap,
// so the next slot on this ring is always dead, even after a feed change.
const slots = 3072u;
const dt = 1. / 96.;
const pitch = .7853981633974483;
// Study fork. The inbox ring is 128 ticks instead of 32, so a relay can be
// delayed by up to 127 ticks (1.3 s). With the film's 30-tick cap and 32-slot
// arithmetic folded into &127 the original dynamics are unchanged.
const ring = 128u;
const wrap = 127u;
// Study rows follow the 5 header rows and 256 brush segments.
//   261: (relay stretch s/unit, lag cap ticks, relay quantum ticks, glow linger)
//   262: up to four scheduled pilot cues in film seconds, negative = empty
//   263: (pin start s, pin ramp s, trace row of film tick 0, unused)
//   264: (ember look, spawn edge, pilot core radius, unused). Zero edge or
//        core keeps the film's own expression, so its pixels do not change.
const study = 261u;

struct ChamberState {
    draw:vec4u, // drawIndirect at byte zero
    tick:u32, births:u32, alignment:f32, light:f32,
    opening:f32, heat:f32, thrust:f32, pressure:f32,
    sectors:array<f32,8>, spill:vec4f,
    charge:f32, supplied:f32, hinge:f32, hingeSpeed:f32,
    seed:u32, cursor:u32, power:f32, valve:f32,
    driver:f32, fire:u32, relayBias:vec2f, rings:vec4f,
}
struct Fly {
    pos:vec3f, glow:f32, velocity:vec3f, escape:f32,
    id:u32, phase:f32, age:f32, elapsed:f32,
    life:f32, azimuth:f32, roll:f32, spin:f32,
    circulation:f32, depth:f32, volatility:f32, spread:f32,
    speed:f32, draw:f32, station:f32, gap:f32,
    energy:f32, link:u32, ticks:u32, lastFire:u32,
    mirror:vec4f, strike:vec4f,
    feed:vec4f,
}
struct Sprite { posGlow:vec4f, velocityEscape:vec4f, clock:vec4f, strike:vec4f }

// Host rows (spawn/s, Hz, radius, pull), (echoes, flight, lead ticks,
// segment count), (cos roll, sin roll, tangent, brush radius), (clocks, brush x, brush y, held),
// then (presentation lag, relay bias, spin, unused) and up to 256 swept
// segments (ax, ay, bx, by) in 1200 x 520 pixels.
@group(1) @binding(0) var<storage,read> Dials: array<vec4f>;
@group(1) @binding(1) var<storage,read_write> Vessel: array<ChamberState>;
@group(1) @binding(2) var<storage,read_write> Flies: array<Fly>;
@group(1) @binding(3) var<storage,read_write> Inbox: array<atomic<u32>>;
@group(1) @binding(4) var<storage,read_write> Cells: array<atomic<u32>>;
@group(1) @binding(5) var<storage,read_write> Sprites: array<Sprite>;
// The original film's drive state per tick: (pressure, light, charge, hinge),
// (hinge speed, 0, 0, 0). Used only after the pin start time.
struct TraceRow { a:vec4f, b:vec4f }
@group(1) @binding(6) var<storage,read> Trace: array<TraceRow>;

fn seconds()->f32 {return (f32(Vessel[0].tick)-Dials[1].z)*dt;}
// Camera study: where along the bulb a fly circulates. Dials row 265 =
// (middle, half range); zero is the film's 1.743 +- .25 (z -1.49 to -1.99 of a
// bulb that runs from -1.354 to -2.127).
fn stationAt(roll:f32)->f32 {
    let law=Dials[265];
    if law.y==0. {return 1.743+.25*sin(roll);}
    return law.x+law.y*sin(roll);
}
fn locate(a:ptr<function,Fly>) {
    let z=(*a).station;
    let d=max(0.,z-2.252);
    (*a).escape=smoothstep(2.21,2.35,z);
    let u=saturate((z-1.354)/.845);
    var wall=.433-.075*u-.264*u*u;
    var slope=(.075+.528*u)/.845;
    if SHAPED {
        let dw=engineDelta(min(z,2.199));
        wall+=dw.x;
        slope-=dw.y;
    }
    let shell=(wall-.009)*(.026+.943*(*a).depth)*(.926+.066*sin((*a).roll*2.3));
    // Crossing the glass stores one stationary, half-second afterimage.
    // The coal bounces back. Only its optical discharge escapes here.
    let age=select(10.,f32((*a).ticks-(*a).lastFire)*dt,(*a).lastFire!=0u);
    let swell=max(max(0.,1.-abs(age-.13)/.13),.56*max(0.,1.-abs((*a).age-.09)/.09));
    let gap=wall-shell-wall*(.25+.34*(*a).volatility)*smoothstep(.38,.98,(*a).depth)*swell*(1.-smoothstep(1.98,2.025,z));
    let radial=vec2f(cos((*a).azimuth),sin((*a).azimuth));
    if gap<=0. && (*a).gap>0. && ((*a).strike.w==0. || f32((*a).ticks)-(*a).strike.w>48.) {
        // Some adapters approximate sine and cosine independently. Only
        // pay for exact projection at impact, so the mark lies on the glass.
        (*a).strike=vec4f(wall*normalize(radial),-z,f32((*a).ticks));
    }
    (*a).gap=gap;
    let throat=.018+.047*(*a).depth;
    let r=mix(wall-abs(gap),throat,smoothstep(2.025,2.196,z))
        +(*a).spread*(1.-exp(-1.72*d))*(.51+.134*sin((*a).roll)+.043*d);
    (*a).pos=vec3f(r*radial,-z);
    (*a).mirror=vec4f(vec3f(radial,-slope)*(2.*abs(gap)/(1.+slope*slope)),0.);
}

// Engine study: a stable per-ember random number (PCG of the birth id).
fn engineHash(x:u32)->f32 {
    let v=x*747796405u+2891336453u;
    let w=((v>>((v>>28u)+4u))^v)*277803737u;
    return f32((w>>22u)^w)/4294967296.;
}
// Along the tube from the plate entry to the mouth for half the feed time (through the sight glass), then out of the
// mouth with a push, eased into the orbit that locate() gives.
fn feedMove(a:ptr<function,Fly>) {
    let e=(*a).elapsed;
    let k=u32(-(*a).feed.w)-1u;
    let ta=.5*FEED_TIME;
    if e<ta {
        let s=e/ta;
        let p0=FEED_PATH[3u*k].xyz; let p1=FEED_PATH[3u*k+1u].xyz; let p2=FEED_PATH[3u*k+2u].xyz;
        (*a).pos=select(mix(p1,p2,2.*s-1.),mix(p0,p1,2.*s),s<.5);
        return;
    }
    let e2=e-ta;
    let t2=FEED_TIME-ta;
    let jet=(*a).feed.xyz+FEED_DIR[k].xyz*FEED_PUSH*(1.-exp(-e2/(.3*t2)));
    (*a).pos=mix(jet,(*a).pos,smoothstep(.15*t2,t2,e2));
}
fn ventPort(azimuth:f32)->u32 {
    let n=i32(VENT_PORTS);
    return u32((i32(floor(azimuth/(6.2831853/f32(n))))%n+n)%n);
}
// To the seam at its port (.22 s), then out and aft on a cone with drag.
fn ventMove(a:ptr<function,Fly>) {
    let s=seconds()-(*a).feed.w;
    let id=(*a).id;
    let h=vec3f(engineHash(id*3u+1u),engineHash(id*5u+2u),engineHash(id*11u+5u));
    let paz=(f32(ventPort((*a).azimuth))+.5)*6.2831853/f32(VENT_PORTS);
    let radial=vec3f(cos(paz),sin(paz),0.);
    var p=mix((*a).feed.xyz,vec3f(radial.xy*VENT_R,-VENT_T),smoothstep(0.,.22,s));
    let side=vec3f(-radial.y,radial.x,0.);
    let dir=normalize(radial+vec3f(0.,0.,-VENT_AFT)+.7*(h.x-.5)*side+.5*(h.y-.5)*vec3f(0.,0.,1.));
    let speed=mix(VENT_SPEED.x,VENT_SPEED.y,h.z);
    let drag=mix(VENT_DRAG.x,VENT_DRAG.y,h.x);
    p+=dir*speed*drag*(1.-exp(-max(0.,s-.22)/drag));
    (*a).pos=p;
    (*a).escape=1.;
}

// The feed is serial (at most two births per tick). Keep the reference
// LCG stream in birth order, independent of grid insertion and drag events.
fn randomUnit()->f32 {
    Vessel[0].seed=Vessel[0].seed*1664525u+1013904223u;
    return min(.99999994,f32(Vessel[0].seed)/4294967296.);
}
fn inject() {
    var a:Fly;
    Vessel[0].births++;
    a.id=Vessel[0].births;
    a.life=9.+8.*randomUnit();
    let sector=floor(randomUnit()*8.);
    a.azimuth=(sector+.76*(randomUnit()-.5))*pitch;
    a.roll=-1.36+.21*randomUnit();
    let signSpin=select(1.,-1.,randomUnit()<.24);
    a.spin=signSpin*(.47+.67*randomUnit());
    a.circulation=.74+.48*randomUnit();
    let depth=randomUnit();
    // Study: a fly's radius is proportional to depth, so depth = u^(1/edge)
    // gives a density over the disc proportional to r^(edge-2). The film's
    // 1.45 is edge .69, r^-1.31: half the swarm inside a third of the radius.
    let edge=Dials[study+3u].y;
    a.depth=select(pow(depth,1./max(edge,.01)),pow(depth,1.45),edge==0.);
    a.phase=randomUnit();
    a.age=2.;
    a.volatility=randomUnit();
    a.spread=.38+.76*randomUnit();
    a.speed=.76+.88*randomUnit();
    a.station=stationAt(a.roll);
    locate(&a);
    if FEED_ON {
        let k=feedTube(a.azimuth,a.id);
        a.feed=vec4f(FEED_MOUTH[k].xyz,-f32(k)-1.);
        a.pos=FEED_PATH[3u*k].xyz;
    }
    let i=Vessel[0].cursor;
    Flies[i]=a;
    // Signals queued for a previous occupant must die with that occupant.
    for(var k=0u;k<ring;k++) {atomicStore(&Inbox[ring*i+k],0u);}
    Vessel[0].cursor=(i+1u)%slots;
}
@compute @workgroup_size(64)
fn feed(@builtin(global_invocation_id) gid:vec3u) {
    atomicStore(&Cells[gid.x],0u);
    if gid.x!=0u {return;}
    if Vessel[0].tick==0u {
        Vessel[0].seed=0x413ea3u;
        Vessel[0].driver=.28;
    }
    let drive=Vessel[0].driver+Dials[0].y*dt;
    Vessel[0].driver=fract(drive);
    Vessel[0].fire=u32(drive>=1.);
    Vessel[0].tick++;
    // A cue sheet replaces the periodic pilot until its last cue. The
    // periodic clock then restarts from zero at that cue.
    let cue=Dials[study+1u];
    let last=max(max(cue.x,cue.y),max(cue.z,cue.w));
    if last>=0. {
        let now=seconds();
        if now<=last+.5*dt {
            let hit=(abs(vec4f(now)-cue)<vec4f(.5*dt)) & (cue>=vec4f(0.));
            Vessel[0].fire=u32(any(hit));
            Vessel[0].driver=0.;
        }
    }
    let angle=Dials[4].z*(f32(Vessel[0].tick)*dt);
    Vessel[0].relayBias=Dials[4].y*vec2f(cos(angle),sin(angle));
    let t=seconds();
    let flight=Dials[1].y;
    Vessel[0].power=flight*smoothstep(12.96,13.19,t);
    Vessel[0].valve=flight*(.61*smoothstep(8.87,12.29,t)+.1*smoothstep(8.85,9.18,t));
    let supply=1.-flight*smoothstep(12.25,12.88,t);
    Vessel[0].supplied+=dt*Dials[0].x*supply*(1.+.12*Vessel[0].light)
        *(1.-.85*smoothstep(.09,.32,Vessel[0].pressure));
    while Vessel[0].supplied>=1. {
        inject();
        Vessel[0].supplied-=1.;
    }
}

fn scattered(p:vec3f)->bool {
    let d=p.z+2.19;
    if d<=0. || (Dials[1].w==0. && Dials[3].w==0.) {return false;}
    let uv=vec2f(600,260)+vec2f(-p.x*Dials[2].x+p.y*Dials[2].y,-p.x*Dials[2].y-p.y*Dials[2].x)
        *(520./(Dials[2].z*max(.001,d)));
    if Dials[1].w==0. {return distance(uv,Dials[3].yz)<Dials[2].w;}
    for(var k=0u;k<u32(Dials[1].w);k++) {
        let s=Dials[5u+k];
        let v=s.zw-s.xy;
        let offset=uv-s.xy;
        let delta=offset-v*saturate(dot(offset,v)/max(dot(v,v),1.e-12));
        if dot(delta,delta)<Dials[2].w*Dials[2].w {return true;}
    }
    return false;
}
fn scatterPhase(id:u32)->f32 {
    // PCG permutation of the stable birth id and the gesture tick.
    let v=id*747796405u+Vessel[0].tick*2891336453u;
    let w=((v>>((v>>28u)+4u))^v)*277803737u;
    return f32((w>>22u)^w)/4294967296.;
}

// Each cell spans at least one interaction radius. Clamp the far exhaust
// into edge cells and retain the Euclidean distance test on every contact.
fn cell(p:vec3f)->vec3i {
    let size=select(max(.0625,Dials[0].z),.56,Dials[1].y!=0.);
    return vec3i(clamp((p+vec3f(0,0,1.8))/size+8.,vec3f(0),vec3f(15)));
}
fn indexOf(c:vec3i)->u32 {return u32(c.x+16*(c.y+16*c.z));}

// Multiplying simultaneous 1+pull factors becomes integer addition in log2
// space. Leave the high bit for the heat front. All simultaneous
// 3072 * 2^21 * (log2(1.1) + 23*log2(1.0035)) < 1.64e9 < 2^31.
// Lab fork: a finite signal speed only moves a sender's nudge to a later slot. A sender adds at most once per slot
// (its next flash is a whole period later, 64 ticks at the fastest clock, against delays under 127 ticks that are the
// same for a given receiver), so a slot still holds at most one nudge per neighbour: the bound is unchanged.
// Atomic addition and OR then commute even at the peak of a wave.
const ignition = 0x80000000u;
const scaleLog = 2097152.;
fn strength(pull:f32)->u32 {return u32(round(scaleLog*log2(1.+pull)));}
@compute @workgroup_size(64)
fn drift(@builtin(global_invocation_id) gid:vec3u) {
    let i=gid.x;
    if Flies[i].id==0u {return;}
    var a=Flies[i];
    a.ticks++;
    a.elapsed=f32(a.ticks)*dt;
    if a.elapsed>=a.life {Flies[i].id=0u; return;}
    let prev=a.pos;
    var vented=false;
    if VENT_ON {
        let now=seconds();
        // The ring leak: an ember near the hull end of the bulb leaves by the port of the seam it is beside while
        // that port flickers open, at a rate per second of VENT_SHARE x drive pressure.
        let port=ventPort(a.azimuth);
        let open=smoothstep(.55,.95,sin(6.2831853*now*VENT_FLICKER*(.8+.5*engineHash(port*31u+7u))+2.39996*f32(port)));
        if a.feed.w<=0. && a.escape==0. && a.station<VENT_STATION && a.elapsed>FEED_TIME+.1
            && engineHash(a.id*977u+Vessel[0].tick*2654435761u)<VENT_SHARE*Vessel[0].pressure*open*dt {
            a.feed=vec4f(a.pos,now);
            a.life=a.elapsed+mix(VENT_LIFE.x,VENT_LIFE.y,engineHash(a.id*7u+3u));
        }
        vented=a.feed.w>0.;
    }
    if vented {
        ventMove(&a);
    } else {
    if a.station<2.252 {
        a.roll+=dt*a.circulation*(1.16+Vessel[0].pressure);
        a.azimuth+=dt*a.spin*(1.+.94*Vessel[0].pressure+.37*sin(a.roll*1.6));
        if Dials[1].y!=0. && (seconds()>=12.96 || (a.station>1.91 && a.volatility<Vessel[0].valve)) {
            a.draw=max(a.draw,1.23*a.speed);
        }
        if a.draw>0. {
            a.draw+=Vessel[0].power;
            a.station+=dt*a.draw;
        } else {a.station=stationAt(a.roll);}
    } else {
        a.draw+=Vessel[0].power;
        a.station+=dt*a.draw;
        a.azimuth+=dt*a.spin*(1.9+1.8*sin(a.roll));
        a.roll+=dt*3.7;
    }
    if a.station>=6.1 {Flies[i].id=0u; return;}
    locate(&a);
    if FEED_ON && a.elapsed<FEED_TIME {feedMove(&a);}
    }
    a.velocity=96.*(a.pos-prev);
    let pending=atomicExchange(&Inbox[ring*i+(Vessel[0].tick&wrap)],0u);
    a.age+=dt;
    // Ignore replies for the first 15% of a cycle. Without this
    // refractory interval, a dense returning wave can retrigger itself.
    let rate=select(Dials[0].y,1.25,a.escape>.5);
    if a.age*rate>=.15 {a.phase=min(1.,a.phase*exp2(f32(pending & ~ignition)/scaleLog));}
    if scattered(a.pos) {a.phase=scatterPhase(a.id);}
    a.phase+=dt*rate;
    let envelope=smoothstep(0.,.095,a.elapsed)*(1.-smoothstep(a.life-.45,a.life,a.elapsed));
    a.energy=0.;
    if a.phase>=1. {
        a.phase=0.;
        a.age=0.;
        a.energy=.76*envelope*(1.-a.escape);
    }
    // Study: a wider core keeps the pilot supplied when the axis is sparse.
    let core=Dials[study+3u].z;
    let center=dot(a.pos.xy,a.pos.xy)<select(core*core,.059*.059,core==0.);
    let contact=(pending & ignition)!=0u;
    let cool=a.lastFire==0u || f32(a.ticks-a.lastFire)*dt*Dials[0].y>.54;
    if Dials[0].w>0. && a.escape==0. && ((Vessel[0].fire!=0u && center) || contact) && cool {
        a.lastFire=a.ticks;
        a.energy+=.24*envelope;
    }
    let age=select(10.,f32(a.ticks-a.lastFire)*dt,a.lastFire!=0u);
    // Study: linger stretches both decay times. At 1 the division is exact.
    let linger=Dials[study].w;
    // Lab fork: Dials row 267 = (attack s, curve on, 0, 0), row 266 = (knee level L, fast time constant s, tail time
    // constant s, wave-ignition length factor). Off, the film's two single exponentials are taken unchanged.
    // On, each envelope is rise * ((1-L) exp(-(t-hold)/tFast) + L exp(-(t-hold)/tSlow)), the time constants scaled
    // per ember as the film's rates are (escape for the clock flash, volatility for the wave ignition).
    var pulse:f32;
    var hot:f32;
    let curveOn=Dials[267].y!=0.;
    if !curveOn {
        pulse=smoothstep(0.,.021,a.age)*exp(-max(0.,a.age-.025)*(13.+4.*a.escape)/linger);
        hot=smoothstep(0.,.022,age)*exp(-max(0.,age-.046)*(6.+3.*a.volatility)/linger);
    }else{
        let c=Dials[266];
        let attack=Dials[267].x;
        let kc=13./(13.+4.*a.escape)*linger;
        let kw=7.5/(6.+3.*a.volatility)*c.w*linger;
        let dc=max(0.,a.age-attack-.004);
        let dw=max(0.,age-attack-.025);
        pulse=smoothstep(0.,attack,a.age)*((1.-c.x)*exp(-dc/(c.y*kc))+c.x*exp(-dc/(c.z*kc)));
        hot=smoothstep(0.,attack+.001,age)*((1.-c.x)*exp(-dw/(c.y*kw))+c.x*exp(-dw/(c.z*kw)));
    }
    // Match the lab's light mix without altering clock or relay timing.
    let localLight=(1.-smoothstep(.4,.55,Dials[0].y))*(1.-smoothstep(.11,.135,Dials[0].z));
    let flight=Dials[1].y!=0.;
    let pilotGain=select(1.-.68*localLight,.84,flight);
    let base=select(.16+.52*localLight,.46,flight);
    let flicker=select(.28-.01*localLight,.12,flight);
    let fuel=select(.95,base+flicker*a.volatility,Dials[0].w>0.);
    let burn=pilotGain*hot*(.72+.28*a.volatility)+pulse*mix(fuel,1.,a.escape)+.23*a.escape;
    a.glow=envelope*saturate(burn-.006)*(1.-smoothstep(3.65,6.1,a.station));
    // Store slot+1 so zero is the empty list. The next dispatch sees all
    // links, regardless of the order in which threads exchanged heads.
    a.link=atomicExchange(&Cells[indexOf(cell(a.pos))],i+1u);
    Flies[i]=a;
}

// Nicky Case's fireflies. One flash advances each neighbour next tick.
// Reflect only the first bounce against the tangent plane at the source.
@compute @workgroup_size(64)
fn signal(@builtin(global_invocation_id) gid:vec3u) {
    let i=gid.x;
    if Flies[i].id==0u || (Flies[i].age!=0. && Flies[i].lastFire!=Flies[i].ticks) {return;}
    let a=Flies[i];
    let outside=a.escape>.5;
    let relay=a.lastFire==a.ticks;
    // Study: the host supplies the relay stretch (seconds per unit of path)
    // and the lag cap, so the front speed is independent of the clock.
    let stretch=Dials[study].x;
    let cap=u32(Dials[study].y);
    let quantum=max(1u,u32(Dials[study].z));
    let r=length(a.pos.xy);
    let radius=select(Dials[0].z,.56,outside);
    let direct=strength(select(Dials[0].w,.056,outside));
    if direct==0u {return;}
    let c=cell(a.pos);
    let lo=max(c-1,vec3i(0));
    let hi=min(c+1,vec3i(15));
    for(var z=lo.z;z<=hi.z;z++) {
        for(var y=lo.y;y<=hi.y;y++) {
            for(var x=lo.x;x<=hi.x;x++) {
                var head=atomicLoad(&Cells[indexOf(vec3i(x,y,z))]);
                while head!=0u {
                    let j=head-1u;
                    head=Flies[j].link;
                    if i==j {continue;}
                    let d=a.pos-Flies[j].pos;
                    if dot(d,d)>=radius*radius {continue;}
                    if relay && Flies[j].escape==0. {
                        let receiver=Flies[j].pos.xy;
                        let rb=length(receiver);
                        let dr=rb-r;
                        // Lab fork, Dials row 268 = (signal speed u/s, 0 = instant; wave distance blend 0 axis .. 1 true;
                        // any direction; 0). All zero is the film: the original test and travel term below.
                        let lab=Dials[268];
                        if dr>.004 || (lab.z!=0. && rb>.0001 && length(d)>.0001) {
                            var travel=(96.*dr+.09*96.*length(d))*stretch;
                            if lab.y!=0. || lab.z!=0. {
                                // Distance along the radius from the axis (film) to the true distance between the embers;
                                // inward hops (dr < 0) travel by |dr|.
                                travel=(96.*mix(abs(dr),length(d),lab.y)+.09*96.*length(d))*stretch;
                            }
                            // dr > .004 keeps rb nonzero. Use one direction
                            // per tick, independent of the camera and draw order.
                            let skew=1.+dot(receiver,Vessel[0].relayBias)/rb;
                            let lag=min(cap,1u+u32(ceil(travel*skew)));
                            // A coarse relay clock delivers ignitions only on
                            // multiples of the quantum, so fronts advance in steps.
                            let due=min(Vessel[0].tick+cap,(Vessel[0].tick+lag+quantum-1u)/quantum*quantum);
                            atomicOr(&Inbox[ring*j+(due&wrap)],ignition);
                        }
                    }
                    if a.age!=0. {continue;}
                    // Lab fork: a finite signal speed delays the nudge by its distance; 0 is the film's next tick.
                    // The host keeps speed >= 96*radius/126 so the delay is at most 127 ticks and never wraps the ring.
                    var arrive=Vessel[0].tick+1u;
                    if Dials[268].x>0. {arrive+=min(126u,u32(ceil(96.*length(d)/Dials[268].x)));}
                    atomicAdd(&Inbox[ring*j+(arrive&wrap)],direct);
                    if Dials[1].x==0. || outside || Flies[j].escape>0. {continue;}
                    let path=length(d+a.mirror.xyz);
                    if path<.42 {
                        let echo=Vessel[0].tick+4u+u32(ceil(96.*path/1.84));
                        atomicAdd(&Inbox[ring*j+(echo&wrap)],strength(.035*Dials[0].w*(1.-path/.42)));
                    }
                }
            }
        }
    }
}

// Each lane owns 24 consecutive slots. Compact with a short prefix sum,
// reducing photometry in a fixed order so draw order and pressure replay.
struct Totals {
    light:f32, flashes:f32, clock:vec2f,
    sectors:array<f32,8>, spill:vec4f, rings:vec4f,
}
var<workgroup> sums:array<Totals,128>;
var<workgroup> offsets:array<u32,128>;

fn publish(total:Totals,count:u32) {
    Vessel[0].draw=vec4u(6u,count,0u,0u);
    Vessel[0].alignment=saturate(length(total.clock)/f32(max(1u,count)));
    for(var k=0u;k<8u;k++) {Vessel[0].sectors[k]=saturate(total.sectors[k]*.045);}
    Vessel[0].rings=1.-exp(-.062*total.rings);
    let flux=total.spill.w;
    Vessel[0].spill=vec4f(total.spill.xyz/max(1.e-6,flux),1.-exp(-flux*.21));
    Vessel[0].light+=(1.-exp(-.003*total.light)-Vessel[0].light)*dt*12.;
    Vessel[0].charge+=.00016*total.flashes*clamp(.8/Dials[0].y,1.,1.5);
    let transfer=Vessel[0].charge*dt*4.;
    Vessel[0].charge-=transfer;
    let power=Vessel[0].power;
    let bleed=select(.23,.036+power*4.,Dials[1].y!=0.);
    let p=saturate(Vessel[0].pressure+transfer-dt*Vessel[0].pressure*bleed);
    Vessel[0].pressure=p;
    if Dials[1].y!=0. {
        let goal=power+(1.-power)*saturate(.26*p+.76*smoothstep(.09,.75,p)+.066*Vessel[0].light);
        Vessel[0].hingeSpeed+=dt*(42.*(goal-Vessel[0].hinge)-10.*Vessel[0].hingeSpeed);
        Vessel[0].hinge+=dt*Vessel[0].hingeSpeed;
    }
    let t=seconds();
    // Study: pin the drive to the original film's trace after the pin start,
    // so heat, opening and pressure later in the flight match the original.
    let pin=Dials[study+2u];
    let w=smoothstep(pin.x,pin.x+pin.y,t);
    if w>0. {
        let row=Trace[u32(max(0,i32(Vessel[0].tick)-i32(Dials[1].z)+i32(pin.z)))];
        Vessel[0].pressure=mix(Vessel[0].pressure,row.a.x,w);
        Vessel[0].light=mix(Vessel[0].light,row.a.y,w);
        Vessel[0].charge=mix(Vessel[0].charge,row.a.z,w);
        Vessel[0].hinge=mix(Vessel[0].hinge,row.a.w,w);
        Vessel[0].hingeSpeed=mix(Vessel[0].hingeSpeed,row.b.x,w);
    }
    let pinned=Vessel[0].pressure;
    let pause=Dials[1].y*smoothstep(12.47,12.66,t)*(1.-smoothstep(12.93,13.06,t));
    Vessel[0].opening=saturate(Vessel[0].hinge);
    Vessel[0].heat=saturate((.057+.21*pinned+.33*Vessel[0].light)*(1.-.77*pause)+power);
    Vessel[0].thrust=power+(1.-power)*.14*smoothstep(9.,12.44,t)*(1.-.93*pause);
}

@compute @workgroup_size(128)
fn collect(@builtin(local_invocation_index) lane:u32) {
    let first=lane*24u;
    var local:Totals;
    var count=0u;
    for(var i=first;i<first+24u;i++) {
        if Flies[i].id==0u {continue;}
        let a=Flies[i];
        count++;
        let weight=a.glow*(1.-a.escape);
        local.light+=weight;
        local.rings[min(3u,u32(length(a.pos.xy)*11.))]+=weight;
        local.flashes+=a.energy;
        // A coherent cluster shares the same trigonometric approximation
        // error. Unit length prevents that bias appearing as lost synchrony.
        let theta=8.*pitch*(a.phase-.5);
        local.clock+=normalize(vec2f(cos(theta),sin(theta)));
        let sector=a.azimuth/pitch;
        let j=u32(i32(floor(sector)))&7u;
        local.sectors[j]+=weight*(1.-fract(sector));
        local.sectors[(j+1u)&7u]+=weight*fract(sector);
        let d=a.pos.z+2.252;
        let flux=a.escape*a.glow*a.glow/(1.+3.*d*d);
        local.spill+=vec4f(a.pos,1.)*flux;
    }
    sums[lane]=local;
    offsets[lane]=count;
    workgroupBarrier();
    if lane==0u {
        var total:Totals;
        var live=0u;
        for(var j=0u;j<128u;j++) {
            let n=offsets[j];
            offsets[j]=live;
            live+=n;
            total.light+=sums[j].light;
            total.rings+=sums[j].rings;
            total.flashes+=sums[j].flashes;
            total.clock+=sums[j].clock;
            total.spill+=sums[j].spill;
            for(var k=0u;k<8u;k++) {total.sectors[k]+=sums[j].sectors[k];}
        }
        publish(total,live);
    }
    workgroupBarrier();
    var dst=offsets[lane];
    for(var i=first;i<first+24u;i++) {
        if Flies[i].id==0u {continue;}
        let a=Flies[i];
        let elapsed=select(1.,(f32(a.ticks)-a.strike.w)*dt,a.strike.w!=0.);
        Sprites[dst]=Sprite(vec4f(a.pos,a.glow),vec4f(a.velocity,a.escape),
                            vec4f(a.phase,f32(a.id),a.age,a.elapsed),vec4f(a.strike.xyz,elapsed));
        dst++;
    }
}
