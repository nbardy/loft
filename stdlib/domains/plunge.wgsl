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

// Three continuous fields from four integer addresses. The two coordinates
// on the falling sheet are distance across the lip and time of release.
fn pl_eddy(q: vec2f, span: f32) -> vec3f {
    if span>=.93 {return vec3f(0.);}
    let c = bitcast<vec2u>(vec2i(floor(q)))*vec2u(0x98d4f27bu,0xe367b905u);
    var k = vec4u(c.x+c.y)+vec4u(0u,0x98d4f27bu,0xe367b905u,0x7c3cab80u);
    k = (k^(k>>vec4u(16u)))*0x7feb352du;
    k = (k^(k>>vec4u(15u)))*0x846ca68bu;
    k = k^(k>>vec4u(16u));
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
    let stage = clamp(age/f.duration,0.,1.);
    let broken = smoothstep(.073,.934,stage);
    let birth = time-age;
    let fold = pl_release(p.x,birth,fp);
    let tow = pl_eddy(vec2f(21.7*(p.x+.017*fold.z)-.25,9.49*birth-2.7*p.x+.47),23.*fp);
    let hair = pl_eddy(vec2f(77.3*(p.x+.008*fold.y+.004*tow.z),29.7*birth+3.1*p.x),81.*fp);

    let drift = (.007+.041*stage)*fold.z+.018*stage*tow.y;
    let x = p.x-drift;
    let half_span = f.half_width*(1.-.094*stage+.146*stage*stage);
    let edge = abs(x)-half_span;
    let blur = .015+.029*broken+.53*fp;
    let inside = 1.-smoothstep(-blur,blur,edge);
    // A high spot on the sill feeds less water. Its surviving strands
    // travel with their launch pulse, and neighbouring pulses can rejoin.
    let notch = 1.-smoothstep(.012,.063,abs(x-.34*f.half_width));
    let flux = (1.-.52*notch)*(1.+.34*fold.x+.26*tow.x+.18*hair.x);
    let torn = smoothstep(-.08,.50,.31+.67*fold.x+.41*tow.x+.25*hair.z-.83*notch);
    let cover = mix(1.,.068+.932*torn,broken);
    let dz = (.026+.095*stage)*fold.y+(.008+.036*stage)*tow.z+.008*broken*hair.x;

    // Conservation of discharge thins the sheet. Air entrainment increases
    // scattering per length. Split some of the optical depth between folds.
    let depth = .142*start_speed*inv_speed;
    let tau = depth*(16.6+102.*broken)*flux;
    let separate = (.081+.226*broken)*(.91+.37*tow.y);
    let curtain = pl_profile(d-dz,.021+.206*depth+.009*broken,fp);
    let rear = pl_profile(d-dz+(.046+.109*broken)*(.83+.33*fold.z),.019+.119*depth,fp);
    let sheet = tau*inside*cover*mix(curtain,rear,separate);

    // A thin fast ligament escapes each margin. Its centre drifts out,
    // while its transverse radius shrinks with the square root of stretch.
    let radius = .016*sqrt(start_speed*inv_speed);
    let thread = pl_profile(edge-(.011+.054*stage)*(.86+.41*tow.x),radius,fp)*radius;
    let bead = smoothstep(-.72,.43,tow.z+.54*hair.y+.11);
    let streamer = 2.64*thread*bead*pl_profile(d-.71*dz-.041*stage,.021,fp);
    let skirt = 1.-smoothstep(.018,.11+.178*broken,edge);
    let pellets = max(.08,1.+.58*tow.x+.63*hair.y);
    let broken_air = (.038+.33*broken+.21*(1.-cover))*skirt*pellets
                   * pl_profile(d-.72*dz,.054+.114*stage,fp);
    let tail = .053*stage*skirt*pl_profile(d,.147+.082*stage,fp);
    let enter = smoothstep(-.213,-.037,age*start_speed);
    let fade = (1.-smoothstep(.31,.38,abs(p.x)-f.half_width))*(1.-smoothstep(.68,.87,abs(d)));
    return (enter*fade)*vec3f(sheet,streamer+broken_air,tail);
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
    let launch = clamp(.318*f.impact,1.21,3.15)*(.96+.22*pulse.x+.14*pulse.z);
    let y = age*(launch-4.905*age);
    let slope = (launch-9.81*age)/out_speed;
    let dist = (h-y)*inverseSqrt(1.+slope*slope);
    let packet = pl_eddy(vec2f(18.7*p.x+4.6*c.y,14.3*(time-age)+.72),21.*fp);
    let bead = max(.03,.83+1.13*packet.x+.74*pulse.y);
    let fan = .331*bead*pl_profile(dist,.037+.082*age,fp)
             * (1.-smoothstep(.57,.92,age));
    let rim = 2.46*exp(-14.*r*r-8.1*h)*(.83+.57*packet.y);
    // Slowly advected vapour collects above the fast fan and drifts forward.
    let cloud = pl_eddy(vec2f(2.7*p.x-.37*time,2.9*h+1.98*c.y-.83*time),3.4*fp);
    let haze = .617*exp(-2.71*h-2.8*dot(c.xy,c.xy)+.69*c.y)
              * (.84+.42*cloud.x+.22*cloud.y+.11*pulse.x);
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
