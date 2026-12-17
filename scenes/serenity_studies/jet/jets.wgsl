// Jet study handlers. Each variant row in variants.js names one gas handler
// here and one plume handler in plumes.wgsl; study.cjs writes the one-line
// dispatcher into gen/gas.wgsl. Handlers share the signature of jumpGas.

// Film-space beam with perspective-correct axial distance. Carry eddies
// in the coasting frame so they don't stretch with the advancing nozzle.
fn gasOriginal(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32) -> vec3f {
    if(intensity<=.001) { return vec3f(0.); }
    let fire = smoothstep(.14,1.,thrust);
    let pilot = min(1.,thrust/.14);
    let reach = .025+.142*heat+1.38*pilot*pilot*(1.-fire)+4.08*fire+travel;
    let end = jumpProject(-2.252-reach,focal);
    let axis = end.xy-nozzle.xy;
    let span = max(.00001,length(axis));
    let delta = p-nozzle.xy;
    let along = dot(delta,axis)/span;
    let across = dot(delta,vec2f(axis.y,-axis.x))/span;
    let fraction = max(0.,along/span);
    if(fraction>=1. || end.z<=0. || nozzle.z<=0.) { return vec3f(0.); }
    let z = 1./mix(1./nozzle.z,1./end.z,fraction);
    let d = reach*fraction*z/end.z;
    let spread = 1.-exp(-d*2.35);
    let radius = max(.86/gate,focal*(.049+.048*heat+spread*(.046+.302*fire)+min(.158,.021*d))/z);
    let lateral = across/radius;
    let cap = min(0.,along)/radius;
    let rr = lateral*lateral+cap*cap;
    if(rr>=9.) { return vec3f(0.); }
    let stream = d-travel-3.45*age;
    let fine = min(1.,radius*gate*.102);
    let swirl = jumpNoise(vec2f(2.6*stream,3.4*lateral+.6*age));
    let roll = jumpNoise(vec2f(5.2*stream+swirl,8.*lateral+1.3*swirl));
    let grain = jumpNoise(vec2f(13.*stream+roll,20.*lateral+1.5*roll))*fine;
    let billow = .61*swirl+.32*roll+.19*grain;
    let phase = 16.2*log(1.+1.73*d)-5.3*age;
    let cell = cos(phase)*exp(-.35*d);
    let q = lateral+spread*(.152*billow+.045*sin(2.*stream+3.*age));
    let radial = length(vec2f(q,cap))/(.89+.12*cell+.19*spread*billow);
    let cells = jumpSq(jumpSq(.5-.5*cell));
    let life = intensity*(1.-smoothstep(.13,1.,fraction))*(1.-smoothstep(5.8,9.,rr));
    let knot = exp(-radial*radial*(9.8-4.6*cells))*(1.+.81*cells);
    let edge = exp(-38.*jumpSq(radial-.71-.098*roll));
    let body = exp(-2.31*radial*radial);
    let strand = jumpNoise(vec2f(3.3*stream,24.*q+2.4*swirl+roll))*fine;
    let hot = life*knot*(.86+.39*billow+.21*strand)*(.86+1.34*fire);
    let flame = life*(body*(1.2+.74*billow+.39*strand)+edge*(.42+.31*roll+.12*grain));
    let halo = life*exp(-.63*rr);
    let ion = fire*life*exp(-19.*jumpSq(radial-.94))*(.19+.16*swirl+.11*strand);
    return vec3f(3.5,1.05+.79*fire,.18+.81*fire)*hot+vec3f(1.85,.38,.042)*flame
        +vec3f(.36,.086,.015)*halo+vec3f(.24*ion,.36*ion,max(0.,ion));
}



// ---------------------------------------------------------------- shared by the study handlers

// Released gas drifts back through the coasting frame at this speed (hull units per second),
// as in the original stream = d - travel - 3.45*age.
const jetDrift = 3.45;

// pcg3d: no lattice period, unlike jumpNoise's 256-cell table. Returns [-1,1).
fn jetHash(i:vec3i) -> f32 {
    var v = bitcast<vec3u>(i)*1664525u+1013904223u;
    v.x += v.y*v.z; v.y += v.z*v.x; v.z += v.x*v.y;
    v = v^(v>>vec3u(16u));
    v.x += v.y*v.z; v.y += v.z*v.x; v.z += v.x*v.y;
    return f32(v.x)*(1./2147483648.)-1.;
}

fn jetNoise(p:vec3f) -> f32 {
    let i = vec3i(floor(p));
    let f = fract(p);
    let w = f*f*(3.-2.*f);
    let x0 = mix(jetHash(i),jetHash(i+vec3i(1,0,0)),w.x);
    let x1 = mix(jetHash(i+vec3i(0,1,0)),jetHash(i+vec3i(1,1,0)),w.x);
    let x2 = mix(jetHash(i+vec3i(0,0,1)),jetHash(i+vec3i(1,0,1)),w.x);
    let x3 = mix(jetHash(i+vec3i(0,1,1)),jetHash(i+vec3i(1,1,1)),w.x);
    return mix(mix(x0,x1,w.y),mix(x2,x3,w.y),w.z);
}

// Value noise with its analytic gradient: (n, dn/dx, dn/dy, dn/dz).
fn jetNoiseD(p:vec3f) -> vec4f {
    let i = vec3i(floor(p));
    let f = fract(p);
    let w = f*f*(3.-2.*f);
    let dw = 6.*f*(1.-f);
    let a = jetHash(i);
    let b = jetHash(i+vec3i(1,0,0));
    let c = jetHash(i+vec3i(0,1,0));
    let e = jetHash(i+vec3i(1,1,0));
    let g = jetHash(i+vec3i(0,0,1));
    let h = jetHash(i+vec3i(1,0,1));
    let k = jetHash(i+vec3i(0,1,1));
    let m = jetHash(i+vec3i(1,1,1));
    let k1 = b-a; let k2 = c-a; let k3 = g-a;
    let k4 = a-b-c+e; let k5 = a-c-g+k; let k6 = a-b-g+h;
    let k7 = -a+b+c-e+g-h-k+m;
    let n = a+k1*w.x+k2*w.y+k3*w.z+k4*w.x*w.y+k5*w.y*w.z+k6*w.z*w.x+k7*w.x*w.y*w.z;
    let grad = dw*vec3f(k1+k4*w.y+k6*w.z+k7*w.y*w.z,k2+k5*w.z+k4*w.x+k7*w.z*w.x,k3+k6*w.x+k5*w.y+k7*w.x*w.y);
    return vec4f(n,grad);
}

// One octave on a rotated, offset lattice. With the lattice aligned to the
// beam, an edge at constant lateral runs along a row of cells and gets one
// bump per cell: an even row of scallops. Foreshortening up the trail turns
// any lattice line near 0 or 90 degrees into the same row, so every octave
// turns by a different angle between 20 and 69 degrees.
fn jetOct(p:vec2f,k:f32,t:f32) -> f32 {
    let r = .35+.85*fract(.618034*k+.3);
    let c = cos(r);
    let n = sin(r);
    return jetNoise(vec3f(c*p.x-n*p.y+17.3*k,n*p.x+c*p.y-9.1*k,t));
}

// The original's film-space axis: perspective-correct hull distance d behind the nozzle.
// foot is the hull distance one pixel spans along the axis. Up the trail it
// reaches a hull unit per pixel, and texture finer than that crawls.
struct JetFrame { inside:bool, along:f32, across:f32, fraction:f32, z:f32, d:f32, fire:f32, spread:f32, foot:f32 }

fn jetFrame(p:vec2f,nozzle:vec3f,focal:f32,gate:f32) -> JetFrame {
    let fire = smoothstep(.14,1.,thrust);
    let pilot = min(1.,thrust/.14);
    let reach = .025+.142*heat+1.38*pilot*pilot*(1.-fire)+4.08*fire+travel;
    let end = jumpProject(-2.252-reach,focal);
    let axis = end.xy-nozzle.xy;
    let span = max(.00001,length(axis));
    let delta = p-nozzle.xy;
    let along = dot(delta,axis)/span;
    let across = dot(delta,vec2f(axis.y,-axis.x))/span;
    let fraction = max(0.,along/span);
    let inside = fraction<1. && end.z>0. && nozzle.z>0.;
    let z = 1./mix(1./max(.0001,nozzle.z),1./max(.0001,end.z),fraction);
    let d = reach*fraction*z/max(.0001,end.z);
    let dz = -z*z*(1./max(.0001,end.z)-1./max(.0001,nozzle.z));
    let foot = abs(reach*(z+fraction*dz)/max(.0001,end.z))/(span*gate);
    return JetFrame(inside,along,across,fraction,z,d,fire,1.-exp(-d*2.35),foot);
}

// The original beam's hull radius at distance d.
fn jetRadius(j:JetFrame) -> f32 {
    return .049+.048*heat+j.spread*(.046+.302*j.fire)+min(.158,.021*j.d);
}

// The gas d behind the nozzle has the coasting-frame label
//   sigma = travel(te) + jetDrift*(te-13)
// fixed for its whole life. Invert it for the emission time te. The ship
// sits still before 12.96 s, then travel = L^2 (9 + 52 L^3), L = te - 12.96.
fn jetLabel(d:f32) -> f32 { return travel-d+jetDrift*(instant-13.); }

fn jetBirth(d:f32) -> f32 {
    let s = jetLabel(d)+.04*jetDrift;
    if(s<=0.) { return 12.96+s/jetDrift; }
    // Each term alone bounds the root from above, so Newton descends monotonically.
    var L = min(min(pow(s/52.,.2),sqrt(s/9.)),min(s/jetDrift,max(0.,instant-12.96)));
    for(var k=0; k<5; k++){
        let L2 = L*L;
        let g = L2*(9.+52.*L2*L)+jetDrift*L-s;
        L = max(0.,L-g/(18.*L+260.*L2*L2+jetDrift));
    }
    return 12.96+L;
}

// Keep a texture of F cycles per hull where one pixel spans foot hull: full
// above 6 px per cycle, gone below 2.
fn jetAA(F:f32,foot:f32) -> f32 { return saturate(1.5-3.*F*foot); }

// Heat left in a parcel of age a (seconds). 1 at the nozzle.
fn jetCool(a:f32) -> f32 { return exp(-max(0.,a-.35)/3.); }

// The film's palette and weights. cool = 1 and soot = 0 give exactly the
// original's light. Cooling gas keeps red longest: orange drifts to ember.
fn jetShade(radial:f32,rr:f32,life:f32,fire:f32,billow:f32,roll:f32,grain:f32,strand:f32,swirl:f32,
            cells:f32,cool:f32,soot:f32) -> vec3f {
    let knot = exp(-radial*radial*(9.8-4.6*cells))*(1.+.81*cells);
    let edge = exp(-38.*jumpSq(radial-.71-.098*roll));
    let body = exp(-2.31*radial*radial);
    let hot = (.4+.6*cool)*life*knot*(.86+.39*billow+.21*strand)*(.86+1.34*fire);
    let flame = life*(body*(1.2+.74*billow+.39*strand)+edge*(.42+.31*roll+.12*grain))*(.7+.3*cool);
    let halo = life*exp(-.63*rr);
    let ion = cool*fire*life*exp(-19.*jumpSq(radial-.94))*(.19+.16*swirl+.11*strand);
    let ember = mix(vec3f(1.05,.12,.016),vec3f(1.85,.38,.042),cool);
    let light = vec3f(3.5,1.05+.79*fire,.18+.81*fire)*hot+ember*flame
        +vec3f(.36,.086,.015)*halo+vec3f(.24*ion,.36*ion,max(0.,ion));
    return light*(1.-soot);
}

// Curl-noise displacement of the (label s, lateral l) domain from the
// potential psi = noise(ks*s, kl*l, phase). Divergence-free, so it folds the
// gas without bunching or tearing it. Returns (ds, dl).
fn jetCurl(s:f32,l:f32,ks:f32,kl:f32,phase:f32,amp:f32) -> vec2f {
    let n = jetNoiseD(vec3f(ks*s,kl*l,phase));
    return amp*vec2f(kl*n.z,-ks*n.y);
}

// Scale-space turbulence. Octave k has wavelength 4/2^k hull and is fixed
// to the gas. Its weight peaks where that wavelength matches the local eddy
// size ell, so as a parcel ages and widens its dominant octave falls: eddies
// grow by pairing into the next octave, and nothing zooms or swims.
// The spectrum is fractal above the eddy scale (energy falling 0.75 octave
// per octave) and cut off below it: a narrow band, even a moving one, reads
// as an even row of lumps. Returns (billow, roll, grain, sway): spectra cut
// off at 0, 1, 2 and -1.3 octaves from the eddy scale, each about unit
// variance. px is hull units per pixel.
fn jetBands(s:f32,lat:f32,a:f32,ell:f32,px:f32) -> vec4f {
    let c = log2(4./ell);
    let k0 = floor(c)-2.;
    var sum = vec4f(0.);
    var norm = vec4f(0.);
    var prev = 0.;
    for(var i=0; i<7; i++){
        let k = k0+f32(i);
        let f = .25*exp2(k);
        let aa = saturate(1.5-3.*f*px);
        // Each octave rides on the one before, as the film's roll rides on its swirl.
        let n = select(0.,jetOct(vec2f(f*s+.9*prev,1.3*f*lat+.5*prev),k,7.31*k+.22*f*a),aa>0.);
        prev = n;
        let dk = vec4f(k-c,k-c-1.,k-c-2.,k-c+1.3);
        let w = select(exp2(-.75*dk),exp(-1.2*dk*dk),dk<vec4f(0.));
        // Normalise before the antialias fade, so unresolved octaves average
        // out instead of the survivors being boosted into an even row.
        sum += aa*w*n;
        norm += w*w;
    }
    return sum/sqrt(max(norm,vec4f(.2)));
}

// Mass flow at emission time te: combustion pulses at 4.5 to 9.5 Hz with
// random strength. About one in three misfires and leaves a thin gap.
fn jetPulse(te:f32) -> f32 {
    let u = 7.*te+1.6*jetNoise(vec3f(1.1*te,5.,1.));
    let i = i32(floor(u));
    let h = jumpSq(.5+.5*jetHash(vec3i(i,7,3)));
    let lit = step(-.3,jetHash(vec3i(i,11,5)));
    return lit*(.25+.75*h)*jumpSq(jumpSq(sin(3.14159265*pow(fract(u),.8))));
}

// ---------------------------------------------------------------- variant handlers

// warp: the owner's suggestion alone. Two levels of curl-noise warp of the
// original's texture domain, growing with the parcel's age. Width and colour
// stay as the original.
fn gasWarp(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32) -> vec3f {
    if(intensity<=.001) { return vec3f(0.); }
    let j = jetFrame(p,nozzle,focal,gate);
    if(!j.inside) { return vec3f(0.); }
    let radius = max(.86/gate,focal*jetRadius(j)/j.z);
    let lateral = j.across/radius;
    let cap = min(0.,j.along)/radius;
    let rr = lateral*lateral+cap*cap;
    if(rr>=9.) { return vec3f(0.); }
    let a = instant-jetBirth(j.d);
    let s = jetLabel(j.d);
    let grow = j.spread*(.35+.65*smoothstep(0.,.9,a));
    let w1 = jetCurl(s,lateral,.85,1.2,.35*a+11.,.2*grow*jetAA(.85,j.foot));
    let s1 = s+w1.x;
    let l1 = lateral+w1.y;
    let w2 = jetCurl(s1,l1,2.3,3.1,.8*a+29.,.1*grow*jetAA(2.3,j.foot));
    let s2 = s1+w2.x;
    let l2 = l1+w2.y;
    let fine = min(1.,radius*gate*.102)*jetAA(13.,j.foot);
    let swirl = jetAA(2.6,j.foot)*jetOct(vec2f(2.6*s2,3.4*l2+.6*age),0.,3.);
    let roll = jetAA(5.2,j.foot)*jetOct(vec2f(5.2*s2+swirl,8.*l2+1.3*swirl),1.,7.);
    let grain = jetOct(vec2f(13.*s2+roll,20.*l2+1.5*roll),2.,13.)*fine;
    let billow = .61*swirl+.32*roll+.19*grain;
    let cell = cos(16.2*log(1.+1.73*j.d)-5.3*age)*exp(-.35*j.d);
    let q = l2+j.spread*.152*billow;
    let radial = length(vec2f(q,cap))/(.89+.12*cell+.19*j.spread*billow);
    let cells = jumpSq(jumpSq(.5-.5*cell));
    let life = intensity*(1.-smoothstep(.13,1.,j.fraction))*(1.-smoothstep(5.8,9.,rr));
    let strand = jetAA(3.3,j.foot)*jetNoise(vec3f(3.3*s2+.4*swirl,24.*q+2.4*swirl+roll,19.))*fine;
    return jetShade(radial,rr,life,j.fire,billow,roll,grain,strand,swirl,cells,1.,0.);
}

// selfsim: eddy size follows the local radius, and the radius follows the
// parcel's age. Old gas by the camera is wide, lumpy and cooler; young gas
// up the trail is narrow, fine and white-hot.
fn gasSelfsim(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32) -> vec3f {
    if(intensity<=.001) { return vec3f(0.); }
    let j = jetFrame(p,nozzle,focal,gate);
    if(!j.inside) { return vec3f(0.); }
    let a = instant-jetBirth(j.d);
    let R = jetRadius(j)+.3*max(0.,a-.08);
    let radius = max(.86/gate,focal*R/j.z);
    let lateral = j.across/radius;
    let cap = min(0.,j.along)/radius;
    let rr = lateral*lateral+cap*cap;
    if(rr>=9.) { return vec3f(0.); }
    let s = jetLabel(j.d);
    let px = max(R/(radius*gate),j.foot);
    let band = jetBands(s,lateral*R,a,.62*R,px);
    let billow = band.x;
    let roll = band.y;
    let grain = band.z;
    let swirl = .7*band.x+.3*band.w;
    let cell = cos(16.2*log(1.+1.73*j.d)-5.3*age)*exp(-.6*j.d);
    let q = lateral+j.spread*(.152*billow+.1*band.w);
    let radial = length(vec2f(q,cap))/(.89+.12*cell+.19*j.spread*billow);
    let cells = jumpSq(jumpSq(.5-.5*cell));
    let life = intensity*(1.-smoothstep(.13,1.,j.fraction))*(1.-smoothstep(5.8,9.,rr));
    let fine = min(1.,radius*gate*.102);
    let strand = jetAA(3.3,j.foot)*jetNoise(vec3f(3.3*s/R*.6,24.*q+2.4*swirl+roll,19.))*fine;
    return jetShade(radial,rr,life,j.fire,billow,roll,grain,strand,swirl,cells,jetCool(a),0.);
}

// pairing: discrete shear rollers shed at the nozzle every 0.34 hull. With
// age, neighbours pair (spacing doubles per generation) at a pace that varies
// along the trail, and a slow burst field switches stretches between calm
// and violent.
fn gasPairing(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32) -> vec3f {
    if(intensity<=.001) { return vec3f(0.); }
    let j = jetFrame(p,nozzle,focal,gate);
    if(!j.inside) { return vec3f(0.); }
    let a = instant-jetBirth(j.d);
    let R = jetRadius(j)+.3*max(0.,a-.08);
    let radius = max(.86/gate,focal*R/j.z);
    let lateral = j.across/radius;
    let cap = min(0.,j.along)/radius;
    let rr = lateral*lateral+cap*cap;
    if(rr>=9.) { return vec3f(0.); }
    let s = jetLabel(j.d);
    // Generation boundaries nest: generation g+1 keeps every other cell edge of g.
    let u0 = s/.34+.45*jetNoise(vec3f(2.65*s,41.,0.))+.8*jetNoise(vec3f(.088*s,43.,0.))+.25*lateral;
    let pace = .16*exp2(.9*jetNoise(vec3f(.12*s,91.,0.)));
    let G = log2(1.+a/pace);
    let g0 = floor(G);
    let blend = smoothstep(.2,.8,G-g0);
    let r0 = jetRoller(u0,g0);
    let r1 = jetRoller(u0,g0+1.);
    let ring = mix(r0,r1,blend)*jetAA(2.9*exp2(-g0-blend),j.foot);
    let burst = smoothstep(-.35,.45,jetNoise(vec3f(.16*s,3.7,.25*a)));
    let amp = j.spread*mix(.18,1.25,burst)*smoothstep(.04,.3,a);
    let fine = min(1.,radius*gate*.102)*jetAA(13.,j.foot);
    let swirl = jetAA(2.6,j.foot)*jetOct(vec2f(2.6*s,3.4*lateral+.6*age),0.,3.);
    let roll = jetAA(5.2,j.foot)*jetOct(vec2f(5.2*s+swirl,8.*lateral+1.3*swirl),1.,7.);
    let grain = jetOct(vec2f(13.*s+roll,20.*lateral+1.5*roll),2.,13.)*fine;
    let billow = .45*swirl+.25*roll+.15*grain+.5*amp*(ring-.45);
    let cell = cos(16.2*log(1.+1.73*j.d)-5.3*age)*exp(-.6*j.d);
    let q = lateral+j.spread*.1*billow;
    let radial = length(vec2f(q,cap))/(.89+.12*cell+.12*j.spread*billow+.34*amp*(ring-.3));
    let cells = jumpSq(jumpSq(.5-.5*cell));
    let life = intensity*(1.-smoothstep(.13,1.,j.fraction))*(1.-smoothstep(5.8,9.,rr));
    let strand = jetAA(3.3,j.foot)*jetNoise(vec3f(3.3*s+.4*swirl,24.*q+2.4*swirl+roll,19.))*fine;
    return jetShade(radial,rr,life,j.fire,billow,roll,grain,strand,swirl,cells,jetCool(a),0.);
}

// One generation of rollers: a bump per cell with its own height, skewed so
// the roller's front is steep and its back rolls over.
fn jetRoller(u0:f32,g:f32) -> f32 {
    let u = u0*exp2(-g);
    let i = i32(floor(u));
    let h = .5+.5*jetHash(vec3i(i,i32(g)+40,17));
    let x = pow(fract(u),.7);
    return (.35+.9*h)*jumpSq(sin(3.14159265*x));
}

// throttle: the engine's mass flow pulses unevenly at emission. Each parcel
// keeps the flux it was born with: bright swelling knots, thin dim gaps, and
// misfires. Close together where the ship was slow, long where it was fast.
fn gasThrottle(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32) -> vec3f {
    if(intensity<=.001) { return vec3f(0.); }
    let j = jetFrame(p,nozzle,focal,gate);
    if(!j.inside) { return vec3f(0.); }
    let te = jetBirth(j.d);
    let a = instant-te;
    let pulse = jetPulse(te);
    let R = (jetRadius(j)+.2*max(0.,a-.08))*(.86+.22*pulse*(1.+smoothstep(0.,.5,a)));
    let radius = max(.86/gate,focal*R/j.z);
    let lateral = j.across/radius;
    let cap = min(0.,j.along)/radius;
    let rr = lateral*lateral+cap*cap;
    if(rr>=9.) { return vec3f(0.); }
    let s = jetLabel(j.d);
    let fine = min(1.,radius*gate*.102)*jetAA(13.,j.foot);
    let swirl = jetAA(2.6,j.foot)*jetOct(vec2f(2.6*s,3.4*lateral+.6*age),0.,3.);
    let roll = jetAA(5.2,j.foot)*jetOct(vec2f(5.2*s+swirl,8.*lateral+1.3*swirl),1.,7.);
    let grain = jetOct(vec2f(13.*s+roll,20.*lateral+1.5*roll),2.,13.)*fine;
    let billow = .61*swirl+.32*roll+.19*grain;
    let cell = cos(16.2*log(1.+1.73*j.d)-5.3*age)*exp(-.6*j.d);
    let q = lateral+j.spread*.152*billow;
    let radial = length(vec2f(q,cap))/(.89+.12*cell+.19*j.spread*billow);
    let cells = jumpSq(jumpSq(.5-.5*cell));
    let flux = .55+.75*pulse;
    let life = flux*intensity*(1.-smoothstep(.13,1.,j.fraction))*(1.-smoothstep(5.8,9.,rr));
    let strand = jetAA(3.3,j.foot)*jetNoise(vec3f(3.3*s+.4*swirl,24.*q+2.4*swirl+roll,19.))*fine;
    return jetShade(radial,rr,life,j.fire,billow,roll,grain,strand,swirl,cells,jetCool(a)*(.75+.45*pulse),0.);
}

// billows: the young jet is continuous; past about half a second it breaks
// into separate puffs fixed to the gas, each with its own offset, size and
// cooling rate. Old puffs turn to ember red and dark soot.
fn gasBillows(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32) -> vec3f {
    if(intensity<=.001) { return vec3f(0.); }
    let j = jetFrame(p,nozzle,focal,gate);
    if(!j.inside) { return vec3f(0.); }
    let a = instant-jetBirth(j.d);
    let R = jetRadius(j)+.25*max(0.,a-.08);
    let radius = max(.86/gate,focal*R*1.9/j.z);
    let lateral = j.across/radius*1.9;
    let cap = min(0.,j.along)/radius*1.9;
    let rr = lateral*lateral+cap*cap;
    if(rr>=16.) { return vec3f(0.); }
    let s = jetLabel(j.d);
    let fine = min(1.,radius*gate*.054)*jetAA(13.,j.foot);
    let life = intensity*(1.-smoothstep(.13,1.,j.fraction));
    let cell = cos(16.2*log(1.+1.73*j.d)-5.3*age)*exp(-.6*j.d);
    let cells = jumpSq(jumpSq(.5-.5*cell));
    let swirl = jetAA(2.6,j.foot)*jetOct(vec2f(2.6*s,3.4*lateral+.6*age),0.,3.);
    let roll = jetAA(5.2,j.foot)*jetOct(vec2f(5.2*s+swirl,8.*lateral+1.3*swirl),1.,7.);
    let grain = jetOct(vec2f(13.*s+roll,20.*lateral+1.5*roll),2.,13.)*fine;
    let billow = .61*swirl+.32*roll+.19*grain;
    // The continuous stream thins out as the puffs take over.
    let young = 1.-smoothstep(.25,.75,a);
    let q = lateral+j.spread*.152*billow;
    let radial = length(vec2f(q,cap))/(.89+.12*cell+.19*j.spread*billow);
    var light = jetShade(radial,rr,life*young*(1.-smoothstep(5.8,9.,rr)),j.fire,billow,roll,grain,0.,swirl,cells,jetCool(a),0.);
    // Puffs: three neighbouring cells of 1.2 hull along the label.
    let lat = lateral*R;
    let u = s/1.2;
    var dens = 0.;
    var heatSum = 0.;
    for(var k=-1; k<=1; k++){
        let i = i32(floor(u))+k;
        let h1 = .5+.5*jetHash(vec3i(i,3,61));
        let h2 = jetHash(vec3i(i,5,61));
        let h3 = .5+.5*jetHash(vec3i(i,9,61));
        let centre = vec2f((f32(i)+.5+.35*(h1-.5))*1.2,.5*h2*R);
        let size = (.36+.26*h3)*R*(1.+.7*a);
        let off = (vec2f(s,lat)-centre)/size;
        let lump = jetNoise(vec3f(2.2*off+vec2f(f32(i)*7.7,0.),.3*a+f32(i)));
        let blob = exp(-1.4*dot(off,off)*(1.+.35*lump));
        let born = smoothstep(.2,.6,a)*(.6+.4*h3);
        dens += blob*born;
        heatSum += blob*born*exp(-a/(.5+.6*h1));
    }
    let warm = heatSum/max(.0001,dens);
    let puff = min(1.5,dens)*(1.-smoothstep(9.,16.,rr))*jetAA(.8,j.foot);
    let pr = sqrt(max(0.,1.-min(1.,puff)))*.9;
    let mottled = .5+.5*jetNoise(vec3f(4.*s,4.*lat/max(.05,R),.5*a+3.));
    let soot = (1.-warm)*smoothstep(.25,.9,puff)*(.25+.5*mottled);
    light += jetShade(pr,pr*pr,life*puff*.9,j.fire,billow,roll,grain,0.,swirl,0.,warm,0.)*(1.-soot)
        +life*puff*(1.-warm)*vec3f(.09,.035,.02);
    return light*(1.-.6*soot);
}

// mix: selfsim's scale-space eddies, one level of age-growing curl warp,
// gentle throttle knots, cooling with age, and soot in the oldest gas.
fn gasMix(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32) -> vec3f {
    if(intensity<=.001) { return vec3f(0.); }
    let j = jetFrame(p,nozzle,focal,gate);
    if(!j.inside) { return vec3f(0.); }
    let te = jetBirth(j.d);
    let a = instant-te;
    let pulse = jetPulse(te);
    let R = (jetRadius(j)+.3*max(0.,a-.08))*(.9+.16*pulse*(1.+smoothstep(0.,.5,a)));
    let radius = max(.86/gate,focal*R/j.z);
    let lateral = j.across/radius;
    let cap = min(0.,j.along)/radius;
    let rr = lateral*lateral+cap*cap;
    if(rr>=9.) { return vec3f(0.); }
    let s0 = jetLabel(j.d);
    let grow = j.spread*(.15+.85*smoothstep(0.,1.,a));
    let w = jetCurl(s0,lateral,.45,1.1,.3*a+11.,.18*grow*jetAA(.45,j.foot));
    let s = s0+w.x;
    let l = lateral+w.y;
    let px = max(R/(radius*gate),j.foot);
    let band = jetBands(s,l*R,a,.62*R,px);
    let billow = band.x;
    let roll = band.y;
    let grain = band.z;
    let swirl = .7*band.x+.3*band.w;
    let cell = cos(16.2*log(1.+1.73*j.d)-5.3*age)*exp(-.6*j.d);
    // Calm and violent stretches along the gas.
    let burst = mix(.45,1.35,smoothstep(-.35,.45,jetNoise(vec3f(.16*s0,3.7,.25*a))));
    let q = l+j.spread*burst*(.152*billow+.06*band.w);
    let radial = length(vec2f(q,cap))/(.89+.12*cell+.19*j.spread*billow);
    let cells = jumpSq(jumpSq(.5-.5*cell));
    let life = (.8+.35*pulse)*intensity*(1.-smoothstep(.13,1.,j.fraction))*(1.-smoothstep(5.8,9.,rr));
    let fine = min(1.,radius*gate*.102);
    let strand = jetAA(3.3,j.foot)*jetNoise(vec3f(2.*s/R,24.*q+2.4*swirl+roll,19.))*fine;
    let soot = smoothstep(.7,1.6,a)*smoothstep(.1,.8,band.w)*.45;
    return jetShade(radial,rr,life,j.fire,billow,roll,grain,strand,swirl,cells,jetCool(a)*(.85+.25*pulse),soot);
}

fn gasNone(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32) -> vec3f {
    return vec3f(0.);
}

{{GAS_CHOICE}}
