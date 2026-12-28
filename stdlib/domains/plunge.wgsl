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

// Isolated packets in release space. The compact profile (1 - r²)³ has
// axis variance R²/10. Match that to a filtered pixel and preserve its
// area. The four neighbours suffice since .327 + sqrt(.425²+5*.52²/6) < 1.
fn pl_beads(q: vec2f, span: vec2f) -> f32 {
    let largest = max(span.x,span.y);
    let mean = .08445; // pi/4 E[R²] for R uniformly distributed in [.22,.425]
    if largest>=.81 {return mean;}
    let k = pl_sites(q);
    let f = fract(q);
    let x = vec4f(f.x)-vec4f(0,1,0,1)-.654*(vec4f(k&vec4u(1023u))/1023.-.5);
    let y = vec4f(f.y)-vec4f(0,0,1,1)-.654*(vec4f((k>>vec4u(10u))&vec4u(1023u))/1023.-.5);
    let r = .22+.205*vec4f(k>>vec4u(22u))/1023.;
    let width = min(vec2f(.52),span);
    let variance = (5./6.)*width*width;
    let u = r*r+variance.x;
    let v = r*r+variance.y;
    let h = max(vec4f(0.),1.-x*x/u-y*y/v);
    let weight = dot(h*h*h,r*r*inverseSqrt(u*v));
    return mix(weight,mean,smoothstep(.41,.81,largest));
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
    let weave = pl_eddy(vec2f(8.72*p.x+.49*fold.y,16.5*birth-2.7*p.x+.47),max(9.1*fp,16.5*dt));
    let knot = pl_eddy(vec2f(14.3*p.x+.19*weave.y,79.2*birth+3.72*p.x-.38*fold.x),
                       max(15.1*fp,79.2*dt));
    let fine = pl_eddy(vec2f(47.9*p.x+.28*weave.z,283.*birth+8.2*p.x+.48*knot.z),
                       max(51.*fp,283.*dt));

    // Two neighbouring groups have different transverse launch velocities.
    // Their strands cross in projection but sit at different depths.
    let x = p.x-(.011+.094*stage)*fold.z-.032*stage*weave.y-.012*knot.x;
    let half_span = f.half_width*(1.-.16*stage+.084*stage*stage);
    let edge = abs(x)-half_span;
    let blur = .008+.54*fp;
    let inside = 1.-smoothstep(-blur,blur,edge+.047*stage*knot.z+.014*fine.x);
    let fringe = smoothstep(-.138,.024,edge);
    let notch = 1.-smoothstep(.013,.067,abs(x-.34*f.half_width-.033*weave.z));
    let pulse = .57*fold.x+.49*weave.x+.58*knot.y+.42*fine.y;
    let torn = smoothstep(-.41,.267,.198+pulse-.63*notch-.65*fringe);
    let supply = clamp(.951+.65*pulse-.49*notch,.092,1.71);
    let gaps = .073+.927*mix(.56+.44*torn,torn,.56+.44*broken);
    let front = pl_thread(x+.031*weave.x+.011*knot.z+.019,.143,.023-.009*broken,1.19*fp);
    let rear_x = p.x+(.026+.069*stage)*fold.z-.029*weave.z+.008*fine.y;
    let rear = pl_thread(rear_x-.017*knot.x-.035,.0783,.011-.004*broken,1.31*fp);

    // Discharge thins with speed. The water leaves nearly clear. Aeration
    // builds during flight instead of a dense white plug at the sill.
    let depth = .142*start_speed*inv_speed;
    let tau = depth*(2.33+41.2*stage);
    let dz = (.021+.123*stage)*fold.y+(.014+.049*stage)*weave.z+.013*knot.x;
    let main_profile = pl_profile(d-dz,.026+.179*depth+.009*broken,fp);
    let rear_profile = pl_profile(d-dz+(.055+.158*stage)*(.84+.41*fold.z),.024+.139*depth,fp);
    let core = supply*(.113+.47*gaps)*(1.-.62*fringe);
    let thick = front*(.17+1.12*gaps)*(.88+.46*knot.x);
    let thin = rear*(.19+.67*smoothstep(-.42,.46,weave.z-.72*knot.y+.42*fine.x));
    let sheet = tau*inside*((core+thick)*main_profile+thin*rear_profile);

    // Pulled-out edges carry isolated beads and bursts of smaller spray.
    // Keep their individual release times, even on a view through the jet.
    let radius = .014*sqrt(start_speed*inv_speed);
    let thread = pl_profile(edge-.039*stage-.037*weave.x,radius,fp)*radius;
    let streak = smoothstep(-.21,.44,knot.x+.59*weave.y+.63*fine.x);
    let streamer = 3.04*thread*streak*pl_profile(d-.71*dz-.048*stage,.0235,fp);
    let skirt = 1.-smoothstep(.008,.083+.172*broken,edge);
    let beads = pl_beads(vec2f(63.7*p.x+.38*knot.x,316.*birth+6.1*p.x+.34*weave.x),
                         vec2f(68.*fp,316.*dt));
    let bursts = pl_beads(vec2f(12.6*p.x-.55*fold.z,66.*birth+2.9*p.x+.24*weave.z),
                          vec2f(13.4*fp,66.*dt));
    let tuft = smoothstep(-.23,.72,knot.z+.42*weave.y+.52*fine.x);
    let particles = .038+.172*tuft+.96*beads+1.08*bursts;
    let spray = (.226+.74*broken)*skirt*particles
              * pl_profile(d-.63*dz-.04*stage,.062+.093*stage,fp);
    let tail = .048*stage*skirt*(.71+.54*weave.x)*pl_profile(d,.147+.082*stage,fp);
    let enter = smoothstep(-.213,-.037,age*start_speed);
    let fade = (1.-smoothstep(.31,.38,abs(p.x)-f.half_width))*(1.-smoothstep(.68,.87,abs(d)));
    return (enter*fade)*vec3f(sheet,streamer+spray,tail);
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
    // Track an outgoing ballistic fan back to its impact and then to the
    // original launch. Faster falls throw higher fans, up to a drag limit.
    let out_speed = clamp(.163*f.impact,.72,1.48);
    let age = r/out_speed;
    let pulse = pl_release(c.z,time-f.duration-age,fp);
    let packet = pl_eddy(vec2f(11.7*p.x+4.6*c.y,21.3*(time-age)+.72),14.*fp);
    let launch = clamp(.297*f.impact,1.21,3.15)*(.89+.31*pulse.x+.19*pulse.z+.19*packet.z);
    let y = age*(launch-4.905*age);
    let slope = (launch-9.81*age)/out_speed;
    let dist = (h-y)*inverseSqrt(1.+slope*slope);
    let bead = pl_beads(vec2f(51.3*p.x+11.7*c.y+.38*pulse.z,81.*(time-age)+.43*packet.y),
                        vec2f(58.*fp,81.*fp/out_speed));
    let breakage = smoothstep(-.27,.54,packet.x+.56*pulse.y);
    let fan = (.021+.221*breakage+.53*bead)*pl_profile(dist,.032+.071*age,fp)
             * (1.-smoothstep(.51,.82,age));
    let rim = 1.58*exp(-15.*r*r-9.7*h)*(.79+.68*packet.y+.65*bead);

    // A slow drifting plume peels into separate wisps above the impact.
    let cloud = pl_eddy(vec2f(3.17*p.x-.52*time-.37*h,3.41*h+2.61*c.y-1.14*time),4.3*fp);
    let wisp = pl_eddy(vec2f(9.2*p.x+3.9*c.y-.83*time+.61*cloud.z,
                            7.31*h-2.47*time+.72*cloud.y),10.7*fp);
    let vapour = smoothstep(-.42,.55,cloud.x+.46*cloud.y+.48*wisp.x+.18*pulse.z);
    let haze = .441*exp(-2.63*h-2.8*dot(c.xy,c.xy)+.69*c.y)*(.071+1.36*vapour);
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
    let flow = length(vec2f(c.x,c.y*select(1.27,.563,c.y>0.)));
    let pulse = pl_release(c.z,time-flow/.71,pixel);
    let raft = pl_eddy(vec2f(4.67*x.x-.54*flow,5.18*flow-2.12*time),5.7*pixel);
    let churn = pl_eddy(vec2f(17.4*x.x+.92*raft.z,22.1*flow-8.7*time+.49*raft.x),24.*pixel);
    let pin = pl_eddy(vec2f(75.7*x.x+.63*churn.z,86.1*flow-31.3*time+1.1*raft.y),98.*pixel);
    let hole = abs(.72*churn.x+.27*pin.z);
    // A minified field approaches zero. Preserve mean lace coverage
    // instead of filling the pool with the zero contour of that field.
    let detail = 1.-smoothstep(.0045,.038,pixel);
    let lace = mix(.31,1.-smoothstep(.047,.219+pixel*1.18,hole),detail);
    let core = (1.-smoothstep(.091,.328,r))*(.942+.057*pulse.x);
    let mass = .968-1.17*flow+.21*pulse.x+.31*raft.y+.19*churn.y+.14*pin.x;
    let patchiness = smoothstep(.037,.656,mass+.25*lace);
    let air = max(core,patchiness*(.51+.34*lace+.12*pin.y+.023*raft.z));

    let capillary = .000073/(f.scale*f.scale);
    let center = vec2f(x.x,c.y);
    let side = .61*f.half_width;
    let wave = .132*pl_wave(center+vec2f(side,.028),19.7,time,capillary,pixel)
             + .096*pl_wave(center-vec2f(side,.062),43.1,time,capillary,pixel)
             + .056*pl_wave(center,117.3,time,capillary,pixel);
    let fade = 1.-smoothstep(1.41,2.34,r);
    return fade*vec3f(clamp(air,0.,1.),wave);
}
