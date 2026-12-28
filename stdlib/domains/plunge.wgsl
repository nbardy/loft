// Falling water from a level lip. World lengths in metres, time in seconds.
// +Y is up. The sheet leaves on +Z and reaches the pool at lip.z + reach.
// A point renderer can query the same flow in camera, light and mirror rays.
struct Plunge {
    lip: vec3f,
    width: f32,
    reach: f32,
    level: f32,
}

// Work at the scale of a 72 cm spillway. Dividing lengths by S and time
// by sqrt(S) leaves gravity unchanged. Return optical densities divided by
// S so integrating a scaled ray preserves optical depth.
struct pl_Flight {
    scale: f32,
    half_width: f32,
    run: f32,
    drop: f32,
    duration: f32,
    speed: f32,
    impact: f32,
}
fn pl_flight(a: Plunge) -> pl_Flight {
    let s = clamp(a.width/.72,.32,1.75);
    let run = a.reach/s;
    let h = (a.lip.y-a.level)/s;
    let down = sqrt(.43*.43+19.62*h);
    let duration = 2.*h/(down+.43);
    let u = run/duration;
    return pl_Flight(s,.5*a.width/s,run,h,duration,u,sqrt(u*u+down*down));
}

// The two material coordinates are distance across the lip and birth time.
fn pl_sites(q: vec2f) -> vec4u {
    let c = bitcast<vec2u>(vec2i(floor(q)))*vec2u(0x98d4f27bu,0xe367b905u);
    var k = vec4u(c.x+c.y)+vec4u(0u,0x98d4f27bu,0xe367b905u,0x7c3cab80u);
    k = (k^(k>>vec4u(16u)))*0x7feb352du;
    k = (k^(k>>vec4u(15u)))*0x846ca68bu;
    return k^(k>>vec4u(16u));
}

fn pl_eddy(q: vec2f, span: f32) -> vec3f {
    if span>=.93 {return vec3f(0.);}
    let k = pl_sites(q);
    let f = fract(q);
    let t = f*f*(3.-2.*f);
    let w = vec4f(1.-t.x,t.x,1.-t.x,t.x)*vec4f(1.-t.y,1.-t.y,t.y,t.y);
    let raw = vec3f(dot(w,vec4f(k&vec4u(1023u))),
                    dot(w,vec4f((k>>vec4u(10u))&vec4u(1023u))),
                    dot(w,vec4f((k>>vec4u(20u))&vec4u(1023u))));
    return (raw*(2./1023.)-1.)*(1.-smoothstep(.21,.93,span));
}

// Gaussian of unit area convolved with the second moment of a pixel.
// A distant thread gets wider and dimmer together.
fn pl_profile(d: f32, sigma: f32, fp: f32) -> f32 {
    let inv = inverseSqrt(sigma*sigma+fp*fp/12.);
    let r = d*inv;
    return .39894228*inv*exp(-.5*r*r);
}

fn pl_release(x: f32, birth: f32, fp: f32) -> vec3f {
    return pl_eddy(vec2f(5.61*x+.72,3.13*birth+.86*x+.31),5.67*fp);
}

// Four births bracketing a sample in (launch site, release time).
// The compact profile (1 - r²)³ has axis variance R²/10. Match that
// to a filtered pixel and preserve area. No other birth can contribute
// since .327 + sqrt(.425² + 5*.52²/6) < 1.
struct pl_Packets {
    offset: vec4f,
    velocity: vec4f,
    weight: vec4f,
}
fn pl_packets(q: vec2f, span: vec2f) -> pl_Packets {
    let k = pl_sites(q);
    let f = fract(q);
    let x = vec4f(f.x)-vec4f(0,1,0,1)-.654*(vec4f(k&vec4u(255u))/255.-.5);
    let y = vec4f(f.y)-vec4f(0,0,1,1)-.654*(vec4f((k>>vec4u(8u))&vec4u(255u))/255.-.5);
    let z = (2./255.)*vec4f((k>>vec4u(16u))&vec4u(255u))-1.;
    let r = .22+.205*vec4f(k>>vec4u(24u))/255.;
    let width = min(vec2f(.52),span);
    let variance = (5./6.)*width*width;
    let u = r*r+variance.x;
    let v = r*r+variance.y;
    let h = max(vec4f(0.),1.-x*x/u-y*y/v);
    return pl_Packets(y,z,h*h*h*r*r*inverseSqrt(u*v));
}
fn pl_beads(q: vec2f, span: vec2f) -> f32 {
    let largest = max(span.x,span.y);
    if largest>=.81 {return .08445;}
    let k = pl_packets(q,span);
    return mix(dot(k.weight,vec4f(1.)),.08445,smoothstep(.41,.81,largest));
}

// Each birth has its own velocity in the third dimension. travel is
// (v, Δv, a/2) scaled by the birth interval and its square. Evaluating
// at the packet's actual age keeps its centre fixed across a ray march.
// A broad depth envelope times a 2-D particle mask made long streaks.
fn pl_drops(q: vec2f, span: vec2f, d: f32, spread: f32, sigma: f32,
            travel: vec3f, fp: f32) -> f32 {
    let largest = max(span.x,span.y);
    // π/4 E[R²] = .08445. A uniform velocity contributes spread²/3.
    let mean = .08445*pl_profile(d,sqrt(sigma*sigma+spread*spread/3.),fp);
    if largest>=.81 {return mean;}
    let k = pl_packets(q,span);
    let motion = k.offset*(travel.x+travel.y*k.velocity+travel.z*k.offset);
    let inv = inverseSqrt(sigma*sigma+fp*fp/12.);
    let z = (d-spread*k.velocity-motion)*inv;
    let density = .39894228*inv*dot(k.weight,exp(-.5*z*z));
    return mix(density,mean,smoothstep(.41,.81,largest));
}

// Each fold can break into a necklace of thin, faster strands. Across
// the fold narrow Gaussian strands approach their line average at distance.
fn pl_thread(x: f32, pitch: f32, radius: f32, fp: f32) -> f32 {
    let offset = pitch*(fract(x/pitch+.5)-.5);
    let line = 2.5066283*radius;
    return mix(line*pl_profile(offset,radius,fp),line/pitch,smoothstep(.34,.84,fp/pitch));
}

// Project onto the ballistic centreline. Start with the positive root of
// drop = .43 age + 4.905 age². One tangent correction handles the rounded
// shoulder where samples at the same height may straddle the crest.
fn pl_curtain(f: pl_Flight, p: vec3f, time: f32, fp: f32) -> vec3f {
    if abs(p.x)>=f.half_width+.38 {return vec3f(0.);}
    let y = f.drop-p.y;
    let d0 = sqrt(.43*.43+19.62*max(y,0.));
    let t0 = 2.*max(0.,y)/(.43+d0);
    let change = (f.speed*(p.z-f.speed*t0)+d0*min(0.,y))/(d0*d0+f.speed*f.speed);
    let age = t0+clamp(change,-.19,.19);
    let down = .43+9.81*max(0.,age);
    let inv_speed = inverseSqrt(f.speed*f.speed+down*down);
    let residual = y-age*(.43+4.905*max(0.,age));
    let d = ((p.z-f.speed*age)*down-residual*f.speed)*inv_speed;
    if abs(d)>=.87 {return vec3f(0.);}

    let start_speed = sqrt(f.speed*f.speed+.43*.43);
    // The closest-point age describes the curved lip. Once in free fall,
    // parcels at the same height share a birth time across the sheet depth.
    // Using the tangent correction throughout smears short pulses together.
    let flight = mix(age,t0,smoothstep(.046,.257,t0/f.duration));
    let stage = clamp(flight/f.duration,0.,1.);
    let broken = smoothstep(.055,.841,stage);
    let birth = time-flight;
    let dt = fp/max(start_speed,d0);
    let fold = pl_release(p.x,birth,fp);
    let weave = pl_eddy(vec2f(8.72*p.x+.33*fold.y,10.1*birth-2.7*p.x+.47),max(9.1*fp,10.1*dt));
    let knot = pl_eddy(vec2f(19.3*p.x+.19*weave.y,46.2*birth+3.72*p.x-.38*fold.x),
                       max(20.1*fp,46.2*dt));
    let fine = pl_eddy(vec2f(47.9*p.x+.28*weave.z,198.*birth+8.2*p.x+.48*knot.z),
                       max(51.*fp,198.*dt));

    // Two teeth on the lip starve neighbouring folds. The thicker tongues
    // contract in flight. Thin curtains on the far side overtake the gaps
    // with a different transverse speed, so the split survives a side view.
    let neck = 1.-.193*stage;
    let x = (p.x-(.009+.056*stage)*fold.z-.019*stage*weave.y)/neck;
    let edge = abs(x)-f.half_width;
    let blur = .007+.61*fp/neck;
    let inside = 1.-smoothstep(-blur,blur,edge+.023*stage*knot.z+.007*fine.x);
    let fringe = smoothstep(-.091,.012,edge);
    let notch = abs(x+.27*f.half_width+.013*weave.z);
    let slit = abs(x-.53*f.half_width-.021*fold.x+.006*knot.x);
    let feed = (.087+.913*smoothstep(.011,.049+blur,notch))
             * (.152+.848*smoothstep(.006,.038+blur,slit));
    let pulse = .61*fold.x+.52*weave.x+.39*knot.y+.24*fine.y;
    let torn = smoothstep(-.52,.214,.14+.83*pulse-.42*fringe-.16*broken);
    let supply = clamp(.986+.69*pulse-.29*fringe,.224,1.535);
    // One outer filament joins the sheaf below the lip. Sideways
    // speed is constant in free flight. After contact the merged
    // stream shares the neighbouring fold's transverse drift.
    let merge = min(.143,.261*stage)*smoothstep(.016,.148,x);
    let front = pl_thread(x+merge+.022*fold.y+.014*weave.x+.005*knot.z-.018,
                          .131,.019-.006*broken,1.12*fp/neck);
    let rear_x = p.x+(.018+.059*stage)*fold.z-.019*weave.z+.004*fine.y
                 -.082*stage*(1.-smoothstep(-.174,.007,p.x));
    let rear = pl_thread(rear_x-.007*knot.x-.029,.0783,.011-.003*broken,1.21*fp);
    let behind = 1.-smoothstep(-.061,blur,abs(rear_x)-f.half_width*(.97-.118*stage));

    // Depth falls as inverse speed. The aerated cross section grows with
    // flight time. Keep a thin web between ridges and let holes go dark.
    let depth = .154*start_speed*inv_speed;
    let tau = depth*(1.79+45.3*stage);
    let dz = (.017+.101*stage)*fold.y+(.009+.041*stage)*weave.z+.006*knot.x;
    let back_z = -(.042+.091*stage)+.056*stage*fold.x-.026*weave.y;
    let web = (.071+.419*torn)*supply;
    let ridge = front*(.263+1.41*torn)*(.943+.36*knot.x);
    let thin = rear*(.311+.861*smoothstep(-.42,.46,weave.z-.65*knot.y+.33*fine.x));
    let sheet = tau*(inside*feed*(web+ridge)*pl_profile(d-dz,.019+.112*depth,fp)
                    +behind*thin*pl_profile(d-back_z,.018+.081*depth,fp));

    // Breakaway parcels fan outward. A fixed site and birth move on
    // x = x₀ + uₓ age, z = z₀ + (u ± Δu) age, y = h - v age - g age²/2.
    // Use vertical flight time throughout the free spray. Reusing the lip's
    // closest-point time stretches a single birth through the sheet depth.
    let fall = clamp(t0/f.duration,0.,1.);
    let lag = time-t0;
    let fan_x = (p.x-.031*fall)/(1.+.369*fall);
    let skirt = 1.-smoothstep(-.043,.037+.056*broken,abs(fan_x)-f.half_width);
    let sd = p.z-f.speed*t0;
    let period = fp/d0;
    let mist_speed = .397/f.duration;
    let beads = pl_drops(vec2f(77.3*fan_x,194.*lag+4.31*fan_x+.42),
                         vec2f(78.7*fp,194.*period),sd,.031+.397*fall,.017,
                         vec3f(f.speed,mist_speed,0.)/194.,fp);
    let clump_x = (p.x+.024*fall)/(1.+.266*fall);
    let bursts = pl_drops(vec2f(51.6*clump_x+.67,79.*lag-3.7*clump_x+.24),
                          vec2f(52.1*fp,79.*period),sd-.042*fall,.027+.228*fall,.021,
                          vec3f(f.speed+.042/f.duration,.228/f.duration,0.)/79.,fp);
    let tuft = smoothstep(-.36,.53,knot.z+.42*weave.y+.29*fine.x);
    let spray = (.097+.903*smoothstep(.067,.58,fall))*skirt
              * ((.123+.471*tuft)*beads+(.096+.288*tuft)*bursts);
    let tail = .029*stage*skirt*(.71+.54*weave.x)*pl_profile(d,.147+.082*stage,fp);
    let enter = smoothstep(-.213,-.037,age*start_speed);
    let fade = (1.-smoothstep(.31,.38,abs(p.x)-f.half_width))*(1.-smoothstep(.68,.87,abs(d)));
    return (enter*fade)*vec3f(sheet,spray,tail);
}

// Nearest point on the elongated impact, and distance from that point in
// the pool plane. Keep the sampler shared between droplets and surface foam.
fn pl_contact(f: pl_Flight, xz: vec2f) -> vec3f {
    let site = clamp(xz.x,-.84*f.half_width,.84*f.half_width);
    return vec3f(xz.x-site,xz.y-f.run,site);
}

fn pl_rebound(f: pl_Flight, p: vec3f, time: f32, fp: f32) -> vec2f {
    let c = pl_contact(f,p.xz);
    let h = max(0.,p.y);
    let r = length(c.xy);
    if h>=1.34 || r>=1.02 {return vec2f(0.);}
    // Unroll the impact line plus both curved ends to distribute launch
    // sites over azimuth. The sharpest turn is hidden in the churn.
    let sector = c.z+.284*atan2(c.x,abs(c.y)+.005);
    let side = c.y/max(r,.015);
    let out_speed = clamp(.15*f.impact,.72,1.43);
    let age = r/out_speed;
    let birth = time-age;
    let pulse = pl_release(c.z,birth-f.duration,fp);
    let splash = pl_eddy(vec2f(6.7*sector+.73*side,9.3*birth+1.47*sector),10.1*fp);
    let burst = smoothstep(-.36,.59,splash.x+.62*pulse.y);

    // The dense, low splash and the faster spindrift have independent
    // release times. At the gorge's impact speed the highest droplets
    // reach 36 cm. A single radial height field would join them in a wall.
    let dx = fp*max(1.,.284/max(.057,r));
    let dt = fp/out_speed;
    let launch = clamp(.187*f.impact,.96,1.87);
    let low = pl_drops(vec2f(29.6*sector+.39*side,23.3*birth-1.93*sector+.842),
                       vec2f(29.6*dx,23.3*dt),h-age*(launch-4.905*age),.72*age,.017,
                       vec3f(launch-9.81*age,.72,-4.905/23.3)/23.3,fp);
    let fast = 1.46*launch;
    let high = pl_drops(vec2f(43.8*sector-.63*side+.93,24.1*birth+2.81*sector-.35),
                        vec2f(43.8*dx,24.1*dt),h-age*(fast-4.905*age),.89*age,.012,
                        vec3f(fast-9.81*age,.89,-4.905/24.1)/24.1,fp);
    let fan = smoothstep(.026,.117,r)*((.096+.546*burst)*low+(.017+.263*burst)*high);
    let froth = pl_eddy(vec2f(14.6*p.x+6.9*c.y,17.7*h+9.8*c.y-7.6*time),19.2*fp);
    let rim = 2.19*exp(-28.*r*r-16.9*h)*(.937+.43*froth.y+.46*froth.z);

    // A slow drifting plume peels into separate wisps above the impact.
    let cloud = pl_eddy(vec2f(3.17*p.x-.52*time-.37*h,3.41*h+2.61*c.y-1.14*time),4.3*fp);
    let wisp = pl_eddy(vec2f(9.2*p.x+3.9*c.y-.83*time+.61*cloud.z,
                            7.31*h-2.47*time+.72*cloud.y),10.7*fp);
    let vapour = smoothstep(-.42,.55,cloud.x+.46*cloud.y+.48*wisp.x+.18*pulse.z);
    let haze = .193*exp(-3.52*h-3.7*dot(c.xy,c.xy)+.69*c.y)*(.054+1.21*vapour);
    let fade = (1.-smoothstep(.68,1.02,r))*(1.-smoothstep(.86,1.34,h));
    return fade*vec2f(fan+rim,haze);
}

// Extinction coefficients (1/m) for the intact curtain, spray and mist.
// With S = clamp(width/.72,.32,1.75), the enclosing box is
// X lip.x ± (width/2 + .88 S), Y [level − .075 S, lip.y + .18 S],
// Z [lip.z − .24 S, lip.z + reach + 1.02 S]. All faces fade to zero.
fn plunge_density(a: Plunge, p: vec3f, t: f32, fp: f32) -> vec3f {
    if a.width<=0. || a.lip.y<=a.level || a.reach<=0. {return vec3f(0.);}
    let f = pl_flight(a);
    let q = (p-vec3f(a.lip.x,a.level,a.lip.z))/f.scale;
    let wall = f.half_width+.88-abs(q.x);
    let bottom = q.y+.075;
    let top = f.drop+.18-q.y;
    let edge = min(q.z+.24,f.run+1.02-q.z);
    if min(min(wall,bottom),min(top,edge))<=0. {return vec3f(0.);}
    let envelope = smoothstep(0.,.22,wall)*smoothstep(0.,.075,bottom)
                 * smoothstep(0.,.128,top)*smoothstep(0.,.14,edge);
    let time = t*inverseSqrt(f.scale);
    let pixel = max(0.,fp)/f.scale;
    let sheet = pl_curtain(f,q,time,pixel);
    let spray = pl_rebound(f,q,time,pixel);
    return vec3f(sheet.x,sheet.yz+spray)*(envelope/f.scale);
}

// First derivative of a spreading capillary-gravity wave, including its
// radial decay. The softened radius gives zero tilt at the source.
fn pl_wave(q: vec2f, k: f32, t: f32, capillary: f32, fp: f32) -> vec2f {
    let r = sqrt(dot(q,q)+.000225);
    let omega = sqrt(k*(9.81+capillary*k*k));
    let phase = k*r-omega*t;
    let fade = exp(-1.19*r-k*k*fp*fp/24.);
    return (q/r)*(cos(phase)-1.19*sin(phase)/k)*fade;
}

// Surface foam coverage and additive height slopes (dh/dx, dh/dz).
// The foam reaches farther downstream. Ring sources stay near the jet.
fn plunge_foam(a: Plunge, xz: vec2f, t: f32, fp: f32) -> vec3f {
    if a.width<=0. || a.lip.y<=a.level || a.reach<=0. {return vec3f(0.);}
    let f = pl_flight(a);
    let x = (xz-a.lip.xz)/f.scale;
    let c = pl_contact(f,x);
    let r = length(c.xy);
    if r>=2.34 {return vec3f(0.);}
    let time = t*inverseSqrt(f.scale)-f.duration;
    let pixel = max(0.,fp)/f.scale;
    // The bubble raft is stretched downstream. Shear it before measuring
    // distance to the impact, so its banks can split into drifting strips.
    let run = max(0.,c.y);
    let raft = pl_eddy(vec2f(5.67*x.x-.54*run,3.18*c.y-1.52*time),6.2*pixel);
    let across = x.x+(.027+.183*run)*raft.z-.087*run;
    let across_bank = max(0.,abs(across)-.75*f.half_width);
    let flow = length(vec2f(across_bank,(c.y+.055*raft.x)*select(1.37,.493,c.y>0.)));
    let pulse = pl_release(c.z,time-flow/.71,pixel);
    let churn = pl_eddy(vec2f(17.4*across+.49*raft.z,15.1*c.y-7.7*time+.62*raft.x),21.*pixel);
    let pins = pl_beads(vec2f(36.7*across+.63*churn.z,28.1*c.y-13.2*time+1.1*raft.y),
                        vec2f(38.7,31.4)*pixel);
    let hole = abs(.79*churn.x+.23*raft.z);
    // A minified field approaches zero. Preserve mean lace coverage
    // instead of filling the pool with the zero contour of that field.
    let detail = 1.-smoothstep(.0045,.041,pixel);
    let lace = mix(.287,1.-smoothstep(.024,.172+pixel*1.18,hole),detail);
    let core = (1.-smoothstep(.041,.221,r+.051*churn.y+.034*raft.z))*(.842+.146*pulse.x);
    let mass = .637-1.33*flow+.23*pulse.x+.39*raft.y+.27*churn.y;
    let patchiness = smoothstep(.041,.581,mass+.18*lace);
    let air = max(core,patchiness*(.269+.51*lace+.334*pins+.112*raft.z));

    let capillary = .000073/(f.scale*f.scale);
    let center = vec2f(x.x,c.y);
    let side = .61*f.half_width;
    let wave = .132*pl_wave(center+vec2f(side,.028),19.7,time,capillary,pixel)
             + .096*pl_wave(center-vec2f(side,.062),43.1,time,capillary,pixel)
             + .056*pl_wave(center,117.3,time,capillary,pixel);
    let fade = 1.-smoothstep(1.41,2.34,r);
    return fade*vec3f(clamp(air,0.,1.),wave);
}
