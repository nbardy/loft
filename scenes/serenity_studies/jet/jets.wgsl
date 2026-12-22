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
struct JetFrame { inside:bool, along:f32, across:f32, fraction:f32, z:f32, d:f32, fire:f32, spread:f32, foot:f32, normal:vec2f }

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
    return JetFrame(inside,along,across,fraction,z,d,fire,1.-exp(-d*2.35),foot,vec2f(axis.y,-axis.x)/span);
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
    return jetShadeSplit(radial,radial,rr,life,fire,billow,roll,grain,strand,swirl,cells,cool,soot);
}

// jetShade with the white-hot core on its own radial coordinate (the ribbon).
fn jetShadeSplit(hotRadial:f32,radial:f32,rr:f32,life:f32,fire:f32,billow:f32,roll:f32,grain:f32,strand:f32,
                 swirl:f32,cells:f32,cool:f32,soot:f32) -> vec3f {
    let knot = exp(-hotRadial*hotRadial*(9.8-4.6*cells))*(1.+.81*cells);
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

// ---------------------------------------------------------------- round 2: the mix, leaning to warp and knots

// The mix's knobs. warp: 0 is the mix's single gentle level; 1 adds a strong
// second level and triples the first. knots: 0.3 is the mix's gentle pulses;
// 1 carries throttle knots, swelling with age, the whole way down the trail.
// ribbon: 1 puts the white-hot core on its own snaking line. handoff > 0
// fades the beam out between that age and 2.2 times it (a lingering volume
// takes over). drift > 0 replaces the film's steady 3.45 hull/s drift with
// one that dies away over that many seconds, so the gas stays where it was laid.
// Round 3. fill: 0 is knotwarp's thin spine; 1 gives back the original's
// volume (no thinning or dimming between knots, the centre cone on the axis
// under the folds, a 22% wider core, no soot). stay > 0: the beam is not
// switched off with the ship; each parcel keeps the flux it was laid with,
// swells by swell hull, separates into puffs, cools to lit smoke and fades
// over stay seconds (drift must be > 0).
struct JetKnobs { warp:f32, knots:f32, ribbon:f32, handoff:f32, drift:f32, fill:f32, stay:f32, swell:f32 }

fn jetTravel(L:f32) -> f32 { let L2 = L*L; return L2*(9.+52.*L2*L); }

// How far gas of age a has drifted back from where it was laid.
fn jetDrifted(a:f32,tau:f32) -> f32 { return jetDrift*tau*(1.-exp(-a/tau)); }

// Emission time of the gas now u hull ahead of the ignition point, when it
// drifts back by jetDrifted. g(L) = travel(L) - D(A-L) - u is increasing and
// convex in L, so Newton from an upper bound descends without overshoot.
// Gas behind the launch point returns 12.96 (the launch cloud's back cap).
fn jetBirthW(u:f32,tau:f32) -> f32 {
    let A = max(0.,instant-12.96);
    if(-jetDrifted(A,tau)-u>=0.) { return 12.96; }
    let s = max(0.,u+jetDrift*tau);
    var L = min(min(pow(s/52.,.2),sqrt(s/9.)),A);
    for(var k=0; k<6; k++){
        let L2 = L*L;
        let e = exp(-(A-L)/tau);
        let g = L2*(9.+52.*L2*L)-jetDrift*tau*(1.-e)-u;
        L = clamp(L-g/(18.*L+260.*L2*L2+jetDrift*e),0.,A);
    }
    return 12.96+L;
}

fn jetMixer(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32,k:JetKnobs) -> vec3f {
    let stays = k.stay>0.;
    if(intensity<=.001 && !stays) { return vec3f(0.); }
    let j = jetFrame(p,nozzle,focal,gate);
    if(!j.inside) { return vec3f(0.); }
    var te = 0.;
    var s0 = 0.;
    // Staying gas: where it sits now, ahead of the ignition point.
    let u = travel-j.d;
    if(stays){
        te = jetBirthW(u,k.drift);
        // Where the gas was one second of drift ago: fixed to young gas, still
        // for old gas, and never crushed in the launch pile.
        let a0 = instant-te;
        s0 = u+jetDrifted(a0,k.drift)-jetDrifted(max(0.,a0-1.),k.drift);
    } else if(k.drift>0.){
        te = jetBirthW(u,k.drift);
        s0 = jetTravel(te-12.96)+jetDrift*(te-13.);
    } else {
        te = jetBirth(j.d);
        s0 = jetLabel(j.d);
    }
    let a = instant-te;
    let pulse = jetPulse(te);
    let kn = k.knots;
    let f = k.fill;
    // Staying gas: separation of knots into puffs, and the launch end. All gas
    // behind the launch point has the clamped emission time 12.96, so a
    // cylinder there has constant age, label and radius: round 2's straight
    // line. Here it is a rounded cap (radius and flux both fall off).
    let sep = select(0.,smoothstep(.5,2.,a),stays);
    let zEnd = -2.252-jetDrifted(max(0.,instant-12.96),max(k.drift,.01));
    let endCap = select(1.,exp(-jumpSq(max(0.,zEnd-(u-2.252))/.7)),stays);
    // A knot keeps swelling as it ages, so it is still a bulge by the camera.
    let R = (jetRadius(j)+.3*min(max(0.,a-.08),select(1e3,.8,stays))+k.swell*(1.-exp(-max(0.,a-.5)/1.8)))
        *((1.-.14*kn*(1.-f))+kn*pulse*(.35+.3*smoothstep(0.,1.,a)+.6*sep))*(.4+.6*sqrt(endCap));
    let radius = max(.86/gate,focal*R/j.z);
    let lateral = j.across/radius;
    let cap = min(0.,j.along)/radius;
    let rr = lateral*lateral+cap*cap;
    if(rr>=9.) { return vec3f(0.); }
    let grow = j.spread*(.15+.85*smoothstep(0.,1.,a));
    let w1 = jetCurl(s0,lateral,.45,1.1,.3*a+11.,(.18+.5*k.warp)*grow*jetAA(.45,j.foot));
    let w2 = jetCurl(s0+w1.x,lateral+w1.y,1.25,2.3,.7*a+29.,.22*k.warp*grow*jetAA(1.25,j.foot));
    let s = s0+w1.x+w2.x;
    // Folding the smooth radial profile itself is what read as marble by the
    // camera. The lateral warp bends the silhouette fully, the core a third as
    // much, and eases by 40% in the oldest gas.
    // fill keeps the warp off the core, so the body stays on the axis.
    let l = lateral+(w1.y+w2.y)*(.35*(1.-.7*f)+.65*smoothstep(.2,.9,abs(lateral)))*(1.-.4*smoothstep(.6,1.4,a));
    let px = max(R/(radius*gate),j.foot);
    let band = jetBands(s,l*R,a,.62*R,px);
    let billow = band.x;
    let roll = band.y;
    let grain = band.z;
    let swirl = .7*band.x+.3*band.w;
    let cell = cos(16.2*log(1.+1.73*j.d)-5.3*age)*exp(-.6*j.d);
    // Round 1's mix pushed its edge mostly with the eddy-scale band, one tooth
    // per eddy: the even comb at 14 s. The edge now leans on the broad band,
    // and a contrasty burst field groups the tips into ragged clusters.
    let burst = mix(.3,1.55,smoothstep(-.4,.5,jetNoise(vec3f(.13*s0,3.7,.25*a))));
    let q = l+j.spread*burst*(.09*billow+.13*band.w);
    // Grain on the radial scale roughens the warped iso-lines: folds, not marble.
    let radial = length(vec2f(q,cap))/(.89+.12*cell+.19*j.spread*billow+.1*j.spread*grain*(.5+.5*k.warp));
    let off = k.ribbon*.9*grow*jetNoise(vec3f(.42*s0+.7*w1.x,53.,.3*a+2.));
    let core = length(vec2f(q-off,1.3*cap))/(.72+.12*cell);
    let cells = jumpSq(jumpSq(.5-.5*cell));
    let fade = select(1.,1.-smoothstep(k.handoff,2.2*k.handoff,a),k.handoff>0.);
    // Staying gas keeps the flux it was laid with (the engine winds down as
    // the film's intensity does, by emission time), ends in the round cap,
    // and fades over stay seconds; the film's screen-fraction fade is dropped.
    // Between knots it thins with age, so the knots stand as separate puffs.
    let laid = 1.-smoothstep(13.72,14.57,te);
    let flux = select(intensity*(1.-smoothstep(.13,1.,j.fraction)),
        laid*endCap*exp(-max(0.,a-.8)/max(k.stay,.01))*mix(1.,.12+1.5*sqrt(pulse),sep),stays);
    let life = fade*((1.-.45*kn*(1.-f))+1.25*kn*pulse)*flux*(1.-smoothstep(5.8,9.,rr));
    // Strands are streaks along the axis (about 7:1). Under a strong warp they
    // follow the folds as veins: round 1's marble. They take a third of the
    // warp, at a lower lateral frequency, and fade with age as the warp grows.
    let fine = min(1.,radius*gate*.102);
    let sw = s0+.3*(s-s0);
    let qw = lateral+.3*(l-lateral)+(q-l);
    let strand = jetAA(3.3,j.foot)*jetNoise(vec3f(2.*sw/R,14.*qw+1.6*swirl+roll,19.))*fine*(1.-(.3+.6*k.warp)*smoothstep(.3,1.,a));
    let soot = (1.-f)*smoothstep(.7,1.6,a)*smoothstep(.1,.8,band.w)*.45;
    let cool = min(1.15,jetCool(a*(1.-.4*kn*pulse))*((1.-.5*kn*(1.-f))+.8*kn*pulse));
    // The centre cone: the body without the lateral warp, on the axis.
    let radial0 = length(vec2f(lateral+(q-l),cap))/(.89+.12*cell+.19*j.spread*billow);
    // The ribbon dims the flame body by 45% and lays a white-hot line on the
    // snaking core, so the core reads against the body instead of under it.
    let rib = k.ribbon*life*exp(-10.*core*core)*(.8+.5*pulse)*(.5+.5*cool);
    let hotR = mix(mix(radial,core,k.ribbon),radial0,.8*f)*(1.-.22*f);
    let flame = jetShadeSplit(hotR,mix(radial,radial0,.4*f),rr,life*(1.-.45*k.ribbon),j.fire,billow,roll,grain,strand,swirl,cells,cool,soot)
        +vec3f(3.5,1.84,.99)*rib;
    if(!stays) { return flame; }
    // Cooling to smoke lit by the sun: the side of each puff facing the sun
    // (projected on the film, across the axis) is bright, the far side dark.
    let sun2 = vec2f(dot(sunDir,rightAxis),-dot(sunDir,upAxis));
    let side = dot(sun2,j.normal)/max(1e-3,length(sun2));
    let lit = saturate(.5+.65*side*clamp(q,-1.6,1.6)+.25*billow);
    let heatK = exp(-max(0.,a-.5)/.8);
    let puff = life*exp(-1.5*radial*radial)*(1.+.35*billow)*smoothstep(.3,1.2,a);
    let smoke = vec3f(.55,.5,.46)*(.12+.88*lit*lit)+vec3f(.03,.045,.06);
    return flame*heatK+smoke*puff*(1.-heatK)*.9;
}

// ---------------------------------------------------------------- round 2: a trail that lingers in the world

// grow: hull of radius a parcel gains (from 0.45), reached over growTime s.
// fade: dissipation time (s). drift: how fast the drift dies (s). heat: how
// long the ember glow lasts (s). eddy: eddy size as a multiple of 0.6 R.
struct JetLinger { grow:f32, growTime:f32, fade:f32, drift:f32, heat:f32, eddy:f32 }

// The camera's world z (ship frame plus travel). Once travel passes 16 hull
// (t > 13.5 s) preview.js holds aim.z = -.76+.64 smooth(12.67,13.76,t) and its
// coasting range at 7.65+.44 = 8.09 (Lens[4].w is the distance to the ship,
// not this range). Rebuilding it avoids cancelling eye.z and travel, two
// 1e5-sized floats whose f32 rounding would shake the smoke by a pixel a frame.
fn jetEyeZ() -> f32 {
    if(travel<16.) { return eye.z+travel; }
    let u = saturate((instant-12.67)/1.09);
    return -.76+.64*u*u*(3.-2.*u)-8.09*forwardAxis.z;
}

const jetRot = mat3x3f(0.,.8,.6,-.8,.36,-.48,-.6,-.48,.64);

// Exhaust as a world-fixed volume, ray-marched in log depth. Each sample finds
// the parcel there (its emission time, so its age), which sets its radius,
// eddy size, warp, heat and fade. Density is a level set of a Gaussian tube
// plus scale-space fbm whose threshold rises with age: continuous at first,
// separate billows later. Lit by the sun on the level set's normal.
fn jetSmoke(p:vec2f,focal:f32,gate:f32,k:JetLinger) -> vec3f {
    let A = instant-12.96;
    if(A<=.3) { return vec3f(0.); }
    let v = normalize(forwardAxis+(p.x*rightAxis-p.y*upAxis)/focal);
    let E = vec3f(eye.xy,jetEyeZ());
    let Rmax = .45+k.grow;
    let Rb = 2.1*Rmax;
    let a2 = dot(v.xy,v.xy);
    let b = dot(E.xy,v.xy);
    let disc = b*b-a2*(dot(E.xy,E.xy)-Rb*Rb);
    if(disc<=0. || a2<1e-8) { return vec3f(0.); }
    let h = sqrt(disc);
    var s0 = (-b-h)/a2;
    var s1 = (-b+h)/a2;
    let zEnd = -2.252-jetDrifted(A,k.drift);
    if(abs(v.z)>1e-5){
        let t0 = (zEnd-1.2*Rmax-E.z)/v.z;
        let t1 = (400.-E.z)/v.z;
        s0 = max(s0,min(t0,t1));
        s1 = min(s1,max(t0,t1));
    }
    s0 = max(s0,.25);
    if(s1<=s0) { return vec3f(0.); }
    let N = 56;
    let dl = log(s1/s0)/f32(N);
    let pix = 1./(focal*gate);
    var trans = 1.;
    var light = vec3f(0.);
    // A fixed per-pixel offset of the log steps (interleaved gradient noise)
    // turns the step slices, rings around the vanishing point, into fine grain.
    let jitter = fract(52.9829189*fract(dot(p*gate,vec2f(.06711056,.00583715))));
    for(var i=0; i<N; i++){
        let s = s0*exp((f32(i)+jitter)*dl);
        let P = E+s*v;
        let r2 = dot(P.xy,P.xy);
        if(r2>Rb*Rb) { continue; }
        let u = P.z+2.252;
        let te = jetBirthW(u,k.drift);
        let a = instant-te;
        if(a<.25) { continue; }
        let R = .45+k.grow*(1.-exp(-a/k.growTime));
        let rr = r2/(R*R);
        if(rr>4.4) { continue; }
        let L = te-12.96;
        // Gas laid while the ship was slow piles up: the launch cloud. Softened
        // (exponent .6) so the fast, thin far trail still reads as a thread.
        let lam = pow(6./(6.+18.*L+260.*L*L*L*L),.6);
        let cap = exp(-jumpSq(max(0.,zEnd-P.z)/(.5*R)));
        let mass = lam*cap*pow(.45/R,1.2)*exp(-max(0.,a-.5)/k.fade)*smoothstep(.25,.6,a);
        if(mass<.003) { continue; }
        let step = s*dl;
        // Antialias by the pixel and a quarter step: a coarser cut by the step
        // removed the eddy octaves on rays that run far up the trail.
        let px = max(s*pix,.25*step);
        let ell = k.eddy*.6*R;
        let sq = sqrt(.45/R);
        // Axial noise coordinate: where the gas was one second of drift ago.
        // The emission position T(te) alone is crushed about 8 times in the
        // launch pile (all of it laid within 0.2 hull) and stretched the noise
        // into streaks; this one is fixed to young gas, and old gas is still.
        let e = u+jetDrifted(a,k.drift)-jetDrifted(max(0.,a-1.),k.drift);
        var q = vec3f(e,P.xy*sq);
        // Curl of (psi,psi,psi): a divergence-free fold that grows with age.
        let wn = jetNoiseD(q*(.42/k.eddy)+vec3f(5.2,1.7,-3.3));
        let wamp = 2.*ell*(.2+.8*smoothstep(0.,1.5*k.growTime,a))*saturate(1.5-1.26*px/k.eddy);
        q += wamp*vec3f(wn.z-wn.w,wn.w-wn.y,wn.y-wn.z);
        // Scale-space fbm on fixed octaves (2.4 .. .15 hull): the weights move
        // to coarser octaves as the eddy size grows, so nothing zooms or swims.
        let c = log2(2.4/ell);
        var F = 0.;
        var G = vec3f(0.);
        var norm = 0.;
        var f = 1./2.4;
        var qq = q;
        var B = mat3x3f(1.,0.,0.,0.,1.,0.,0.,0.,1.);
        for(var o=0; o<5; o++){
            let dk = f32(o)-c;
            let w = select(exp2(-.8*dk),exp(-.9*dk*dk),dk<0.);
            let aa = saturate(1.5-3.*f*px);
            norm += w*w;
            if(aa*w>.01){
                let n = jetNoiseD(qq*f+vec3f(7.13*f32(o),-3.1*f32(o),1.7*f32(o)));
                F += aa*w*n.x;
                G += aa*w*f*(B*n.yzw);
            }
            qq = jetRot*qq;
            B = B*transpose(jetRot);
            f *= 2.;
        }
        let nn = 1./sqrt(max(norm,.2));
        F *= nn;
        G *= nn;
        // The noise is scaled by the root of the envelope, so the cloud ends
        // softly inside the march's bound instead of at a cut.
        let env = exp(-rr);
        let se = sqrt(env);
        let gam = 1.2+.8*smoothstep(0.,2.5,a);
        let th = .25+.45*smoothstep(.5,3.5,a);
        let field = env+gam*F*se;
        let dens = smoothstep(th,th+.4,field);
        if(dens<=0.) { continue; }
        let sigma = 2.5*dens*mass;
        let grad = vec3f(-2.*env*P.xy/(R*R),0.)+gam*se*vec3f(sq*G.y,sq*G.z,G.x);
        let nrm = -grad/max(1e-4,length(grad));
        let lit = saturate(.5+.5*dot(nrm,sunDir));
        let heatK = exp(-max(0.,a-.4)/k.heat)*(.35+.65*dens);
        let smoke = vec3f(.62,.58,.54)*(.05+.95*lit*lit)+vec3f(.03,.045,.06);
        let ember = mix(vec3f(.55,.07,.012),vec3f(1.6,.42,.07),heatK);
        let col = mix(smoke,1.6*ember,heatK);
        let alpha = 1.-exp(-sigma*step);
        light += trans*alpha*col;
        trans *= 1.-alpha;
        if(trans<.02) { break; }
    }
    return light;
}

// ---------------------------------------------------------------- round 2 handlers

fn gasWarpmix(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32) -> vec3f {
    return jetMixer(p,nozzle,age,focal,gate,intensity,JetKnobs(1.,.3,0.,0.,0.,0.,0.,0.));
}

fn gasKnots(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32) -> vec3f {
    return jetMixer(p,nozzle,age,focal,gate,intensity,JetKnobs(0.,1.,0.,0.,0.,0.,0.,0.));
}

fn gasKnotwarp(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32) -> vec3f {
    return jetMixer(p,nozzle,age,focal,gate,intensity,JetKnobs(1.,1.,0.,0.,0.,0.,0.,0.));
}

fn gasRibbon(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32) -> vec3f {
    return jetMixer(p,nozzle,age,focal,gate,intensity,JetKnobs(.7,.8,1.,0.,0.,0.,0.,0.));
}

fn gasLingerShort(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32) -> vec3f {
    return jetMixer(p,nozzle,age,focal,gate,intensity,JetKnobs(0.,.3,0.,.3,.5,0.,0.,0.))
        +jetSmoke(p,focal,gate,JetLinger(.6,1.2,1.,.5,.45,1.));
}

fn gasLingerLong(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32) -> vec3f {
    return jetMixer(p,nozzle,age,focal,gate,intensity,JetKnobs(0.,.3,0.,.3,.5,0.,0.,0.))
        +jetSmoke(p,focal,gate,JetLinger(.9,2.,3.5,.5,.6,1.));
}

fn gasLingerBig(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32) -> vec3f {
    return jetMixer(p,nozzle,age,focal,gate,intensity,JetKnobs(0.,.3,0.,.3,.7,0.,0.,0.))
        +jetSmoke(p,focal,gate,JetLinger(1.8,3.,5.,.7,.8,1.7));
}

// ---------------------------------------------------------------- round 3 handlers

fn gasKwCore(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32) -> vec3f {
    return jetMixer(p,nozzle,age,focal,gate,intensity,JetKnobs(1.,1.,0.,0.,0.,.35,0.,0.));
}

fn gasKwFull(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32) -> vec3f {
    return jetMixer(p,nozzle,age,focal,gate,intensity,JetKnobs(1.,1.,0.,0.,0.,.7,0.,0.));
}

fn gasKwFullest(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32) -> vec3f {
    return jetMixer(p,nozzle,age,focal,gate,intensity,JetKnobs(1.,1.,0.,0.,0.,1.,0.,0.));
}

fn gasStay(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32) -> vec3f {
    return jetMixer(p,nozzle,age,focal,gate,intensity,JetKnobs(1.,1.,0.,0.,.5,.7,2.5,.55));
}

// ---------------------------------------------------------------- final round: straight, then waves

// The original at the nozzle, kw-full down the trail. The clock is the
// parcel's age, never older than the main engine (12.96 s), so the first
// instants of the launch are the original. The body hands over over w0..w1;
// kw-full's warp and knots grow with g: a smoothstep g0..g1, or with tau > 0
// a logistic of centre g0 and e-fold time tau (shear-layer growth that
// saturates as the layer thickens). Where w = 0 the original is untouched.
fn jetOnset(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32,
            w0:f32,w1:f32,g0:f32,g1:f32,tau:f32) -> vec3f {
    if(intensity<=.001) { return vec3f(0.); }
    let j = jetFrame(p,nozzle,focal,gate);
    if(!j.inside) { return vec3f(0.); }
    let ae = min(instant-jetBirth(j.d),instant-12.96);
    let w = smoothstep(w0,w1,ae);
    var g = smoothstep(g0,g1,ae);
    if(tau>0.) { g = 1./(1.+exp(-(ae-g0)/tau)); }
    var light = vec3f(0.);
    if(w<1.) { light += (1.-w)*gasOriginal(p,nozzle,age,focal,gate,intensity); }
    if(w>0.) { light += w*jetMixer(p,nozzle,age,focal,gate,intensity,JetKnobs(g,g,0.,0.,0.,.7,0.,0.)); }
    return light;
}

fn gasOnsetShort(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32) -> vec3f {
    return jetOnset(p,nozzle,age,focal,gate,intensity,.06,.18,.1,.35,0.);
}

fn gasOnsetLong(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32) -> vec3f {
    return jetOnset(p,nozzle,age,focal,gate,intensity,.25,.5,.35,.9,0.);
}

fn gasOnsetGrowth(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32) -> vec3f {
    return jetOnset(p,nozzle,age,focal,gate,intensity,.2,.4,.3,0.,.07);
}

// Near-camera tamed mixer for final-tamed: identical to jetMixer (kw-full) for
// gas further than 8 hull from the lens, and smoothly tames radius bloat,
// sideways curl lobes, knot glare and core widening as old gas passes close to
// the camera lens (z ~ 2.1..6 hull at 14 s), eliminating the broad X-shaped flare.
fn jetMixerTamed(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32,k:JetKnobs) -> vec3f {
    if(intensity<=.001) { return vec3f(0.); }
    let j = jetFrame(p,nozzle,focal,gate);
    if(!j.inside) { return vec3f(0.); }
    let te = jetBirth(j.d);
    let a = min(instant-te,max(0.,instant-12.96)+.05);
    let pulse = jetPulse(te);
    let kn = k.knots;
    let f = k.fill;
    let near = smoothstep(3.2,10.5,j.z);
    let lensFade = mix(.42,1.,smoothstep(2.,6.8,j.z));
    let knRad = kn*mix(.12,1.,near);
    let swellAge = .3*min(max(0.,a-.08),.65)*mix(.1,1.,near);
    let R = (jetRadius(j)+swellAge)
        *((1.-.14*knRad*(1.-f))+knRad*pulse*(.35+.3*smoothstep(0.,1.,a)));
    let radius = max(.86/gate,focal*R/j.z);
    let lateral = j.across/radius;
    let cap = min(0.,j.along)/radius;
    let rr = lateral*lateral+cap*cap;
    if(rr>=9.) { return vec3f(0.); }
    let grow = j.spread*(.15+.85*smoothstep(0.,1.,a));
    let warpNear = k.warp*mix(.08,1.,near);
    let s0 = jetLabel(j.d);
    let w1 = jetCurl(s0,lateral,.45,1.1,.3*a+11.,(.08+.56*warpNear)*grow*jetAA(.45,j.foot));
    let w2 = jetCurl(s0+w1.x,lateral+w1.y,1.25,2.3,.7*a+29.,.22*warpNear*grow*jetAA(1.25,j.foot));
    let s = s0+w1.x+w2.x;
    let l = lateral+(w1.y+w2.y)*(.35*(1.-.7*f)+.65*smoothstep(.2,.9,abs(lateral)))*(1.-.4*smoothstep(.6,1.4,a));
    let px = max(R/(radius*gate),j.foot);
    let band = jetBands(s,l*R,a,.62*R,px);
    let billow = band.x;
    let roll = band.y;
    let grain = band.z;
    let swirl = .7*band.x+.3*band.w;
    let cell = cos(16.2*log(1.+1.73*j.d)-5.3*age)*exp(-.6*j.d);
    let burst = mix(.3,mix(.55,1.55,near),smoothstep(-.4,.5,jetNoise(vec3f(.13*s0,3.7,.25*a))));
    let q = l+j.spread*burst*(.09*billow+.13*band.w);
    let radial = length(vec2f(q,cap))/(.89+.12*cell+.19*j.spread*billow+.1*j.spread*grain*(.5+.5*warpNear));
    let cells = jumpSq(jumpSq(.5-.5*cell));
    let flux = intensity*(1.-smoothstep(.13,1.,j.fraction))*lensFade;
    let knFlux = kn*mix(.15,1.,near);
    let life = ((1.-.45*knFlux*(1.-f))+1.25*knFlux*pulse)*flux*(1.-smoothstep(5.8,9.,rr));
    let fine = min(1.,radius*gate*.102);
    let sw = s0+.3*(s-s0);
    let qw = lateral+.3*(l-lateral)+(q-l);
    let strand = jetAA(3.3,j.foot)*jetNoise(vec3f(2.*sw/R,14.*qw+1.6*swirl+roll,19.))*fine*(1.-(.3+.6*warpNear)*smoothstep(.3,1.,a));
    let soot = (1.-f)*smoothstep(.7,1.6,a)*smoothstep(.1,.8,band.w)*.45;
    let cool = min(1.15,jetCool(a*(1.-.4*knFlux*pulse))*((1.-.5*knFlux*(1.-f))+.8*knFlux*pulse)*mix(.68,1.,near));
    let radial0 = length(vec2f(lateral+(q-l),cap))/(.89+.12*cell+.19*j.spread*billow);
    let hotR = mix(radial,radial0,.8*f)*(1.-.22*f*near);
    return jetShadeSplit(hotR,mix(radial,radial0,.4*f),rr,life,j.fire,billow,roll,grain,strand,swirl,cells,cool,soot);
}

fn gasFinalTamed(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32) -> vec3f {
    if(intensity<=.001) { return vec3f(0.); }
    let j = jetFrame(p,nozzle,focal,gate);
    if(!j.inside) { return vec3f(0.); }
    let ae = min(instant-jetBirth(j.d),instant-12.96);
    let w = smoothstep(.2,.4,ae);
    let g = 1./(1.+exp(-(ae-.3)/.07));
    var light = vec3f(0.);
    if(w<1.) { light += (1.-w)*gasOriginal(p,nozzle,age,focal,gate,intensity); }
    if(w>0.) { light += w*jetMixerTamed(p,nozzle,age,focal,gate,intensity,JetKnobs(g,g,0.,0.,0.,.7,0.,0.)); }
    return light;
}

fn gasNone(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32) -> vec3f {
    return vec3f(0.);
}

{{GAS_CHOICE}}

// The launch clock drives the engine, but each parcel keeps its own heat
// after shutdown. A finite drift distance keeps old eddies off the lens.
fn gasFinalStaged(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32) -> vec3f {
    if(age<=0.) { return gasOriginal(p,nozzle,age,focal,gate,intensity); }
    if(age>=3.) { return vec3f(0.); }
    flashShoulder = .055*smoothstep(0.,.015,age)*(1.-smoothstep(.58,.78,age));
    let j = jetFrame(p,nozzle,focal,gate);
    if(!j.inside) { return vec3f(0.); }
    let u = travel-j.d;
    let te = jetBirthW(u,.56);
    let dt = max(0.,instant-te);
    let disperse = smoothstep(.9,5.,j.d)*smoothstep(.16,.72,dt);
    let ignition = smoothstep(.02,.19,age);
    var gas = vec3f(0.);
    if(disperse<1. && intensity>.001) {
        let collimated = p+j.normal*j.across*(.48*ignition);
        gas = (1.-disperse)*gasOriginal(collimated,nozzle,age,focal,gate,intensity);
    }
    if(disperse>0. && te<14.32) {
        // Fixed hot radius, even after the live engine's fire signal dies.
        let R = .38*mix(1.,2.85,disperse);
        let radius = max(.86/gate,focal*R/j.z);
        let l = j.across/radius;
        if(abs(l)<2.8) {
            let s = u+jetDrifted(dt,.56);
            let w = jetCurl(s,l,.38,1.12,.38*dt+11.,.55*disperse*jetAA(.38,j.foot));
            let v = jetCurl(s+w.x,l+w.y,1.07,2.1,.63*dt+29.,.16*disperse*jetAA(1.07,j.foot));
            // Keep a luminous spine through the folds. Use a less distorted
            // second field so the fine vapor does not stretch with each curl.
            let q = l+(.51+.36*smoothstep(.15,.92,abs(l)))*(w.y+v.y);
            let mist = jetBands(s+.16*w.x,(l+.13*v.y)*R,dt,.42*R,max(j.foot,R/(radius*gate)));
            let b = jetBands(s+w.x+v.x,q*R,dt,.85*R,max(j.foot,R/(radius*gate)));
            let r = abs(q+.18*b.w+.1*b.x)/max(.45,.95+.21*b.x+.09*b.z);
            let warm = (1.-smoothstep(.34,1.65,dt))*(1.-smoothstep(1.25,2.18,age));
            let hot = exp(-7.*r*r)*warm*warm*(.92+.31*b.y);
            let flame = exp(-1.95*r*r)*max(.06,1.+.54*b.x+.32*b.y+.17*b.z);
            let veil = exp(-16.*jumpSq(r-.87-.12*b.y))*(.52+.21*b.z);
            let ember = mix(vec3f(.82,.155,.055),vec3f(2.1,.68,.17),warm);
            let light = vec3f(4.,2.6,1.35)*hot+ember*flame+vec3f(.49,.145,.19)*veil;
            let density = clamp(.96+.36*mist.x+.23*mist.y+.14*mist.z,.09,1.85);
            let life = (1.-smoothstep(.76,1.,j.fraction))*smoothstep(-3.9,2.4,u+.42*mist.w)*(1.-smoothstep(13.78,14.32,te))
                *(1.-smoothstep(1.23,2.68,dt))*(1.-smoothstep(2.15,3.,age));
            gas += max(vec3f(0.),light)*density*life*disperse*(1.-smoothstep(1.9,2.8,abs(l)));
        }
    }
    // Soft shoulder in optical depth before jump's 1-exp(-gas) screen.
    let excess = max(vec3f(0.),gas-2.4);
    return mix(gas,gas-excess+2.*(1.-exp(-.5*excess)),ignition);
}

// Curl of a three-component potential, in the coasting frame. Independent
// gradients avoid the preferred diagonal of a single repeated potential.
fn jetVorticity(q:vec3f) -> vec3f {
    let x = jetNoiseD(q).yzw;
    let y = jetNoiseD(q+vec3f(6.3,-7.8,4.2)).yzw;
    let z = jetNoiseD(q+vec3f(-3.1,5.5,9.7)).yzw;
    return vec3f(z.y-y.z,x.z-z.x,y.x-x.y);
}

fn gasFinalVolumetric(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32) -> vec3f {
    if(instant<=12.96) { return gasOriginal(p,nozzle,age,focal,gate,intensity); }
    if(age>=3.) { return vec3f(0.); }
    flashShoulder = .055*smoothstep(-.04,.01,age)*(1.-smoothstep(2.15,3.,age));

    // Translate both ray and cylinder to the ignition frame. Here P.z is
    // travel - d, without cancellation once the ship is thousands of hulls away.
    let E = vec3f(eye.xy,jetEyeZ()+2.252);
    let v = normalize(forwardAxis+(p.x*rightAxis-p.y*upAxis)/focal);
    let fire = smoothstep(.14,1.,thrust);
    let tail = .025+.142*heat+1.38*jumpSq(min(1.,thrust/.14))*(1.-fire)+4.08*fire;
    let end = max(tail,jetDrifted(age+.04,.56)+2.5*smoothstep(.14,.65,age));
    let bound = 2.25*.38*mix(1.,2.85,smoothstep(.16,.72,age+.04));
    let a = dot(v.xy,v.xy);
    let b = dot(E.xy,v.xy);
    let c = dot(E.xy,E.xy)-bound*bound;
    let disc = b*b-a*c;
    if(disc<0. || (a<1e-10 && c>0.)) { return vec3f(0.); }
    var lo = .001;
    var hi = 1e5;
    if(a>=1e-10) {
        lo = max(lo,(-b-sqrt(disc))/a);
        hi = (-b+sqrt(disc))/a;
    }
    if(abs(v.z)>1e-6) {
        let ends = (vec2f(-end,min(travel,jetTravel(1.36)))-E.z)/v.z;
        lo = max(lo,min(ends.x,ends.y));
        hi = min(hi,max(ends.x,ends.y));
    } else if(E.z < -end || E.z>travel) { return vec3f(0.); }
    if(hi<=lo) { return vec3f(0.); }
    // SceneDepth stores projected forward depth, not distance down a unit ray.
    let z = textureLoad(SceneDepth,vec2i(.5*dims+p*gate),0);
    if(z<1.) { hi = min(hi,depthAB.y/((depthAB.x-z)*dot(v,forwardAxis))); }
    if(hi<=lo) { return vec3f(0.); }

    // Space samples uniformly in asinh about the closest approach. This
    // resolves the narrow core even inside the much wider old smoke bound.
    let center = clamp(-b/max(1e-10,a),lo,hi);
    let axisZ = E.z+center*v.z;
    let axisAge = instant-jetBirthW(axisZ,.56);
    let width = mix(.18,.52,smoothstep(.16,.72,axisAge))/sqrt(max(.0001,a));
    let span = asinh((vec2f(lo,hi)-center)/width);
    let du = (span.y-span.x)/28.;
    // A narrow, decorrelated stratum keeps jitter from turning into diagonal
    // hatching when viewing the narrow, distant core almost end on.
    let offset = .5+.055*jetHash(vec3i(vec2i(p*gate+dims*.5),38));
    var light = vec3f(0.);
    var trans = 1.;
    for(var i=0; i<28; i++){
        let x = span.x+(f32(i)+offset)*du;
        let t = center+width*sinh(x);
        let ds = width*cosh(x)*du;
        let P = E+t*v;
        let d = max(0.,travel-P.z);
        let te = jetBirthW(P.z,.56);
        let dt = max(0.,instant-te);
        let disperse = smoothstep(.9,5.,d)*smoothstep(.16,.72,dt);
        let spread = 1.-exp(-2.35*d);
        let R = mix(.09+.29*spread,.38*2.85,disperse);
        let r3 = length(P.xy)/R;
        if(r3>=2.25) { continue; }
        let cap = smoothstep(-end,.45,P.z)*mix(1.,smoothstep(-2.8,3.5,P.z),disperse);
        let decay = (1.-smoothstep(13.78,14.32,te))*(1.-smoothstep(1.23,2.68,dt));
        let life = mix(intensity,decay,disperse)*cap*(1.-smoothstep(1.85,2.25,r3))*(1.-smoothstep(2.15,3.,age));
        if(life<=.0001) { continue; }

        // Advect each fold with its own parcel. The small eddies turn in a
        // rotated lattice so no advancing front exposes a row of cells.
        // Parcel spacing stretches as the nozzle accelerates. Compress
        // the axial coordinate accordingly, before differentiating the field.
        let u = P.z+jetDrifted(dt,.56);
        // A ray one degree off axis traverses tens of hulls. Linear
        // axial frequencies would alias into rings around the vanishing point.
        let s = 2.7*asinh(.54*u);
        let q = vec3f(P.xy,s*.65);
        let curl = jetVorticity(q+.38*dt*vec3f(.64,-.91,1.3));
        let turn = .57*s+.83*dt;
        let spin = vec2f(cos(turn),sin(turn));
        let eddy = vec2f(dot(P.xy,spin),dot(P.xy,vec2f(-spin.y,spin.x)));
        let flow = vec3f(eddy,.49*s)+.24*disperse*curl;
        let px = max(t/(gate*focal),ds*.16*length(vec2f(length(v.xy),.92*v.z/sqrt(1.+jumpSq(.54*u)))));
        let roll = jetNoise(jetRot*flow*2.8+vec3f(7.8,1.7,dt))*jetAA(2.8,px);
        let grain = jetNoise(7.3*flow+roll*.58)*jetAA(7.3,px);
        let fine = jetNoise(18.*jetRot*q+grain*.57)*jetAA(18.,px);
        let strand = jetNoise(vec3f(eddy*vec2f(7.5,16.),s*1.4)+.67*roll)*jetAA(10.,px);
        let folds = .85*roll+.57*grain+.32*fine+.23*strand;
        let cell = cos(16.2*log(1.+1.73*d)-5.3*age)*exp(-.35*d);
        let neck = .86+.1*cell+.13*folds*spread;
        let radial = P.xy/R+(.041*spread+.36*disperse)*curl.xy;
        let r = length(radial)/max(.52,neck);
        let warm = (1.-smoothstep(.34,1.65,dt))*(1.-smoothstep(1.25,2.18,age));
        let spine = length(P.xy/R+.14*disperse*curl.xy);
        let core = (.74*exp(-11.*r*r)+.40*exp(-16.*spine*spine))*
            (1.+.86*jumpSq(jumpSq(.5-.5*cell)))*max(.45,1.+.41*strand+.26*grain);
        // Compressible flame tongues break into bright, thin fronts with
        // low-density voids. The outer cold soot wraps those fronts in 3D.
        let front = r-.42*folds*spread;
        let rim = exp(-80.*jumpSq(front-.71))*(1.-disperse);
        let flame = .52*rim+exp(-2.95*r*r)*mix(.44,1.88,smoothstep(-.32,.57,folds))
            *mix(1.,(1.-smoothstep(.23,1.15,front)),disperse);
        let smoke = exp(-19.*jumpSq(front-.82))*smoothstep(-.51,.52,folds+.16*curl.z);
        // Inner faces see the core. The cold outer lobes attenuate light
        // from behind and scatter a smaller forward component toward the eye.
        let inward = dot(-v.xy,radial)/max(.01,length(radial));
        let scatter = exp(-3.8*max(0.,r-.38))*(1.+.48*inward);
        let shell = smoke*(.25+2.08*disperse);
        let gas = .39*core+.33*flame;
        let emissive = vec3f(6.5,3.86,2.05)*core*warm*warm
                     + mix(vec3f(.95,.22,.065),vec3f(2.2,.69,.15),warm)*flame;
        let copper = mix(vec3f(.75,.14,.07),vec3f(1.78,.52,.17),warm);
        let source = emissive+shell*scatter*copper;
        let sigma = gas+shell;
        // Declining deposited mass per unit length offsets the longer paths
        // through the vanishing point while keeping the young nozzle bright.
        let column = 1./sqrt(1.+.096*max(0.,u));
        let stepT = exp(-sigma*life*ds*column/R);
        light += trans*(1.-stepT)*source/max(.00001,sigma);
        trans *= stepT;
        if(trans<.006) { break; }
    }
    jetTransmission = trans;
    let excess = max(vec3f(0.),light-2.4);
    return light-excess+2.*(1.-exp(-.5*excess));
}

// Inverse differential rotation in a meridional section. The eye wanders
// around the circumference, but is fixed within each section. The angle
// and its slope vanish before we switch to the neighbouring annulus.
fn jetRollSection(q:vec2f,az:f32,phase:f32,strength:f32) -> vec2f {
    let wave = vec2f(cos(az),sin(az));
    let x = q.y + .41*sin(3.*az+phase) + .24*sin(5.*az-phase);
    let id = floor(x+.5);
    let meander = jetNoise(vec3f(2.3*wave,id+phase));
    let local = vec2f(q.x-.18-.46*meander,1.55*(x-id));
    let k = max(0.,1.-dot(local,local)/.55);
    let angle = strength*(4.2+1.6*meander)*k*k;
    let delta = (cos(angle)-1.)*local+sin(angle)*vec2f(-local.y,local.x);
    return q+delta/vec2f(1.,1.55);
}

// Unwind the shell before drawing on it (salt_maw's unravel and fray).
// Each shear translates one coordinate by a function of the other two.
// Circular embeddings keep both ends of the azimuth chart identical.
fn jetFibreSheet(xy:vec2f,s:f32,dt:f32,grow:f32,diffusion:f32) -> vec3f {
    let h = length(xy)-.69;
    let az = atan2(xy.y,xy.x+1e-7) + grow*.105*sin(4.6*h+2.7*s);
    let rim = vec2f(cos(az),sin(az));
    let lift = jetNoise(vec3f(2.1*rim,1.76*s+.37*dt));
    let depth = h+grow*(.57*lift+.19*sin(4.*az-3.7*s));
    let phi = az+grow*.084*sin(5.3*depth-3.9*s);
    let lip = jetRollSection(vec2f(depth,s),phi,.48*dt,grow);
    let fold = jetRollSection(lip*1.83+vec2f(.38,3.7),phi+1.3,-.53*dt,-.72*grow);
    let q = (fold-vec2f(.38,3.7))/1.83;
    let axis = vec2f(cos(phi),sin(phi));
    let cloud = jetNoise(vec3f(3.4*axis,2.7*q.y+8.1));
    let a = phi+.12*cloud+.058*q.x;
    let thread = vec2f(cos(a),sin(a));
    let cord = jetNoise(vec3f(8.3*thread,3.*q.x+.91*q.y+13.));
    let fray = (1.-diffusion)*jetNoise(vec3f(19.7*thread,6.4*q.x+1.4*q.y+.71*cord));
    let lint = jumpSq(1.-diffusion)*jetNoise(vec3f(38.2*thread,11.8*q.x+3.1*q.y+.69*fray));
    let split = .84*cloud+.86*cord+.61*fray+.35*lint;
    let torn = smoothstep(-.28,.49,split);
    let w = q.x+.118*cord+.056*fray+.026*lint;
    // Conserve the integrated brightness as the hot front broadens.
    let width = mix(79.,4.5,diffusion);
    let sheet = sqrt(width/79.)*exp(-width*w*w)*(.009+4.5*torn*torn*torn);
    let pocket = exp(-19.*jumpSq(w-.16))*smoothstep(.04,.57,-split);
    return vec3f(sheet,pocket,split);
}

// Intersect the expanding annulus with overlapping lobes in the coasting
// frame. Jitter + maximum radius stays below one cell so eight corners suffice.
fn jetBillow(q:vec3f) -> f32 {
    let p = jetRot*(q*vec3f(2.82,2.82,3.4));
    let cell = vec3i(floor(p));
    var edge = -1.;
    for(var i=0; i<8; i++) {
        let k = cell+vec3i(i&1,(i>>1)&1,i>>2);
        let jitter = vec3f(jetHash(k),jetHash(k+17),jetHash(k-13));
        let d = p-vec3f(k)-.18*jitter;
        edge = max(edge,.435+.13*jetHash(k+37)-length(d));
    }
    let swell = jetNoise(q*2.85+7.3);
    let skin = jetNoise(jetRot*q*9.8+.72*swell);
    let detail = jetNoise(q*23.+.68*skin);
    let erosion = .089*skin+.047*detail+.027*jetNoise(jetRot*q*51.+detail);
    // Bound the perturbation so omitted neighbours have zero density.
    let cloud = edge+clamp(.235*swell+erosion,-.35,.17);
    let shell = length(q.xy)-.76-.32*swell-.13*skin;
    return smoothstep(-.065,.065,cloud)*exp(-7.1*shell*shell);
}

fn jetFibreWake(p:vec2f,focal:f32,gate:f32,age:f32) -> vec3f {
    // In ignition coordinates P.z = travel - d. Clip to the oldest
    // shell, the youngest possible release time and the visible hull.
    let E = vec3f(eye.xy,jetEyeZ()+2.252);
    let v = normalize(forwardAxis+(p.x*rightAxis-p.y*upAxis)/focal);
    let last = min(travel-.9,jetTravel(clamp(age+.04-.16,0.,1.36)));
    if(last<=-3.9 || v.z<=0.) { return vec3f(0.); }
    let a = max(1e-10,dot(v.xy,v.xy));
    let b = dot(E.xy,v.xy);
    let bound = 2.2*.38*mix(1.,2.38,smoothstep(.16,.72,age+.04));
    let disc = b*b-a*(dot(E.xy,E.xy)-bound*bound);
    if(disc<=0.) { return vec3f(0.); }
    let lo = max((-b-sqrt(disc))/a,(-3.9-E.z)/v.z);
    let hi = min(min((-b+sqrt(disc))/a,(last-E.z)/v.z),jumpSceneRange(p,gate,v));
    if(hi<=lo || lo<=0.) { return vec3f(0.); }

    // Log range tracks perspective and the stretching parcel spacing.
    // One fixed random phase per pixel avoids both bands and temporal boil.
    let pixel = floor(.5*dims+p*gate);
    let offset = .5+.5*jetHash(vec3i(vec2i(pixel),38));
    let steps = 40.+8.*saturate(log(hi/lo));
    // Birth time is smooth over a range step. Interpolate it at the
    // finer quadrature points needed to catch thin folded surfaces.
    let du = log(hi/lo)/steps;
    var light = vec3f(0.);
    var trans = 1.;
    let fade = 1.-smoothstep(2.4,3.,age);
    var birth = jetBirthW(E.z+lo*v.z,.56);
    for(var j=0; j<i32(ceil(steps)); j++) {
        let span = min(1.,steps-f32(j));
        let far = lo*exp((f32(j)+span)*du);
        let next = jetBirthW(E.z+far*v.z,.56);
        for(var i=0; i<16; i++) {
            let weight = (f32(i)+offset)/16.;
            let t = lo*exp((f32(j)+span*weight)*du);
            let ds = t*du*span/16.;
            let P = E+t*v;
            let te = mix(birth,next,weight);
            let dt = max(0.,instant-te);
            let grow = smoothstep(.9,5.,travel-P.z)*smoothstep(.16,.72,dt);
            let R = .38*mix(1.,2.38,grow);
            let xy = P.xy/R;
            let r = length(xy);
            if(r>=2.2 || grow<=0.) { continue; }
            let u = P.z+jetDrifted(dt,.56);
            let s = 1.84*asinh(.36*u);
            // At 13.8 s even the oldest parcel has puff < .47. Broaden
            // the hot sheet before adding any cold smoke to the wake.
            let puff = smoothstep(.42,1.30,dt);
            let smoke = smoothstep(.48,1.,puff);
            var source = vec3f(0.);
            var sigma = 0.;
            var breakup = 0.;
            if(smoke<1.) {
                // Curl in an oblique meridional plane. Each octave rides
                // the previous fold, with separate phases across the tube.
                let axis = vec2f(5.,12.)/13.;
                let side = vec2f(axis.y,-axis.x);
                let l = dot(xy,axis);
                let z = dot(xy,side);
                let w = jetCurl(s,l,1.27,1.63,.57*dt+.49*z+11.,.31*grow);
                let f = jetCurl(s+w.x,l+w.y,3.26,4.31,.76*dt+1.21*z+29.,.056*grow);
                let g = jetCurl(s+w.x+f.x,l+w.y+f.y,8.2,9.6,dt+2.7*z+5.,.005*grow);
                let roll = w+f+g;
                let flow = xy+(.31*roll.x*side+roll.y*axis)*(.48+.53*smoothstep(.05,.85,r));
                let sheet = jetFibreSheet(flow,s+.62*roll.x,dt,grow,smoothstep(.39,1.,puff));
                breakup = sheet.z;
                let warm = (1.-smoothstep(.34,1.65,dt))*(1.-smoothstep(1.37,2.42,age));
                let spine = flow+.092*grow*vec2f(sin(4.2*s+dt),sin(5.1*s-dt));
                let core = exp(-13.*dot(spine,spine))*max(.035,1.09+1.14*sheet.z+.52*jetNoise(vec3f(flow*9.,s*3.)));
                let fire = sheet.x*smoothstep(.14,.45,r);
                let soot = 3.1*sheet.y*smoothstep(.25,.65,r);
                let backlight = exp(-3.*max(0.,r-.28))*(1.+.72*dot(v.xy,xy)/max(.01,r));
                let temp = warm*(1.-smoothstep(.44,1.4,r));
                let copper = mix(vec3f(1.,.199,.085),vec3f(3.21,1.2,.29),temp);
                source = core*(copper+vec3f(4.8,3.55,1.94)*warm*warm)
                    + copper*(fire*(.69+.69*temp)+soot*backlight*.23);
                sigma = .36*core+.51*fire+soot;
            }
            if(smoke>0.) {
                // Restore axial detail near the eye: using only logarithmic
                // distance stretches the nearest clouds into long streaks.
                let parcel = vec3f(xy,1.65*s+.16*u);
                let curl = jetVorticity(1.36*parcel+vec3f(.3,-.42,.51)*dt);
                let q = parcel+.052*curl+.009*jetVorticity(5.2*parcel+.43*curl+dt);
                let density = jetBillow(q);
                let soot = 10.6*density;
                let radius = length(q.xy);
                let heatLeft = 1.-smoothstep(.89,2.24,dt);
                let ember = exp(-10.*radius*radius)*(1.4+jetNoise(q*3.));
                var lit = vec3f(.084,.077,.083);
                if(density>.001) {
                    // Trace back toward the core, resolving the nearest
                    // lobe first so its underside can catch the light.
                    let inner = vec3f(-q.xy,0.);
                    let nearSoot = jetBillow(q+.095*inner);
                    let tau = radius*(2.1*nearSoot+1.86*jetBillow(q+.32*inner)+1.4*jetBillow(q+.64*inner));
                    let glow = exp(-tau-1.34*max(0.,radius-.43));
                    lit += vec3f(.29,.153,.089)*max(0.,density-nearSoot);
                    lit += mix(vec3f(1.68,.34,.09),vec3f(3.54,1.74,.55),glow)*glow*(.09+heatLeft);
                }
                let coal = vec3f(5.8,2.32,.72)*ember*heatLeft;
                source = mix(source,soot*lit+coal,smoke);
                sigma = mix(sigma,soot+.55*ember,smoke);
                breakup = mix(breakup,density,smoke);
            }
            let life = fade*grow*smoothstep(-3.9,2.4,P.z+.53*breakup)*(1.-smoothstep(13.78,14.32,te))
                *(1.-smoothstep(1.31,2.89,dt))*(1.-smoothstep(1.72,2.2,r));
            // Long sightlines see more of each stretched parcel.
            let stepT = exp(-sigma*life*ds/(R*sqrt(1.+.079*u*u)));
            light += trans*(1.-stepT)*source/max(.00001,sigma);
            trans *= stepT;
        }
        birth = next;
        if(trans<.004) { break; }
    }
    jetTransmission = trans;
    return light;
}

fn gasFinalFibre3d(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32) -> vec3f {
    if(age<=0.) { return gasOriginal(p,nozzle,age,focal,gate,intensity); }
    if(age>=3.) { return vec3f(0.); }
    flashShoulder = .055*smoothstep(0.,.015,age);
    // Retain the staged Mach cells analytically. The thin nozzle is
    // narrower than one volume sample on nearly axial rays.
    let j = jetFrame(p,nozzle,focal,gate);
    let ignition = smoothstep(.02,.19,age);
    var column = vec3f(0.);
    if(j.inside && intensity>.001) {
        let dt = instant-jetBirthW(travel-j.d,.56);
        let disperse = smoothstep(.9,5.,j.d)*smoothstep(.16,.72,dt);
        if(disperse<1.) {
            let collimated = p+j.normal*j.across*(.48*ignition);
            column = (1.-disperse)*gasOriginal(collimated,nozzle,age,focal,gate,intensity);
        }
    }
    let wake = jetFibreWake(p,focal,gate,age);
    let gas = column*jetTransmission+wake;
    let excess = max(vec3f(0.),gas-2.4);
    return mix(gas,gas-excess+2.*(1.-exp(-.5*excess)),ignition);
}
