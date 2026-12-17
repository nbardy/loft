// Planet study. orbitRadiance(rough==0) in the forked limb.wgsl lands here; the
// hull's reflections (rough>0) never do, so the ship's lighting cannot shift.
//
// Footprint rule: psFade(f,px) takes every new scale to its mean before its
// period drops below ~3 pixels (0.35 cycles per pixel). px is the pixel's
// length on the unit globe along the foreshortened axis.

var<private> planetVariant: u32;

struct PsGlobe {
    ray: vec3f, n: vec3f,
    mu: f32, limb: f32, width: f32, radius: f32,
    cosv: f32, pitch: f32, px: f32, pixel: f32, day: f32,
}

// One case per row of variants.js. An id with no row paints magenta.
fn studyPlanet(ray: vec3f,pixel: f32) -> vec3f {
    let g = psGlobe(ray,pixel);
    switch planetVariant {
        case 0u: { return orbitOriginal(ray,0.,pixel); }
        case 1u: { return variantWeather(g); }
        case 2u: { return variantCoasts(g); }
        case 3u: { return variantCities(g); }
        case 4u: { return variantRelief(g); }
        case 5u: { return variantAtmosphere(g); }
        case 6u: { return variantStorms(g); }
        case 7u: { return variantBlend(g); }
        case 8u: { return variantCrisp(g); }
        case 9u: { return variantCharted(g); }
        case 10u: { return variantFinal(g); }
        case 11u: { return variantSoft(g); }
        default: { return vec3f(4.,0.,4.); }
    }
}

// ---------------------------------------------------------------- geometry

fn psGlobe(ray: vec3f,pixel: f32) -> PsGlobe {
    let mu = dot(ray,planetAxis);
    let radius = sqrt(max(1.e-5,1.-planetCos*planetCos));
    let limb = (mu-planetCos)/radius;
    let width = sqrt(.00135*.00135+pixel*pixel);
    let t = mu-sqrt(max(0.,(mu-planetCos)*(mu+planetCos)));
    let n = (t*ray-planetAxis)/radius;
    let grazing = max(.001,mu-t);
    let pitch = t*pixel/grazing;
    let day = .18+.82*smoothstep(-.36,.64,dot(n,sunDir));
    // pixel is .39|fwidth(ray)|, about .62 of one pixel's angle: px is one whole pixel.
    return PsGlobe(ray,n,mu,limb,width,radius,grazing/radius,pitch,1.6*pitch,pixel,day);
}

// Where the ray meets a shell h above the ground, as a unit normal. Clouds
// drawn there slide over the ground as the camera moves (parallax).
fn psShell(g: PsGlobe,h: f32) -> vec3f {
    let r = g.radius*(1.+h);
    let t = g.mu-sqrt(max(0.,g.mu*g.mu-(1.-r*r)));
    return normalize(t*g.ray-planetAxis);
}

// The point on a layer h above n that stands between n and the sun.
fn psSunward(n: vec3f,h: f32) -> vec3f {
    let s = dot(n,sunDir);
    return normalize(n+h*(sunDir-s*n)/max(.25,s));
}

// A flat chart of the visible cap. Its pole is the planet axis, so the cap
// the camera sees is near the chart's centre and barely distorted.
fn psChart(n: vec3f) -> vec2f {
    return vec2f(dot(n,vec3f(.909,.416,0.)),dot(n,vec3f(.094,-.205,.974)));
}

// ---------------------------------------------------------------- noise

fn psFade(f: f32,px: f32) -> f32 { return 1.-smoothstep(.15,.35,f*px); }

const PS_ROT = mat3x3f(.80,.36,-.48,-.60,.48,-.64,0.,.80,.60);

// Each octave is rotated, so no lattice plane survives the sum.
fn psFbm(p: vec3f,f0: f32,octaves: i32,gain: f32,px: f32) -> f32 {
    var q = p*f0;
    var f = f0;
    var a = 1.;
    var s = 0.;
    var total = 0.;
    for(var i = 0; i<octaves; i++){
        let w = psFade(f,px);
        var v = .5;
        if(w>0.) { v = mix(.5,lsNoise(q),w); }
        s += a*v;
        total += a;
        a *= gain;
        f *= 2.03;
        q = PS_ROT*q*2.03+vec3f(1.7,9.2,4.1);
    }
    return s/total;
}

// Sharp crests where the noise crosses its median; .42 is the unresolved mean.
fn psRidged(p: vec3f,f0: f32,octaves: i32,px: f32) -> f32 {
    var q = p*f0;
    var f = f0;
    var a = 1.;
    var s = 0.;
    var total = 0.;
    var prev = 1.;
    for(var i = 0; i<octaves; i++){
        let w = psFade(f,px);
        var v = .42;
        if(w>0.) {
            let r = 1.-abs(2.*lsNoise(q)-1.);
            v = mix(.42,r*r,w);
        }
        // Finer crests grow on the crests of coarser ones, so ranges branch.
        s += a*v*(.35+.65*prev);
        prev = v;
        total += a;
        a *= .5;
        f *= 2.03;
        q = PS_ROT*q*2.03+vec3f(3.1,.4,7.7);
    }
    return s/total;
}

fn psHash2(c: vec2f,salt: u32) -> vec4f {
    let i = vec2u(vec2i(c));
    return lsHash((i.x+i.y*0x9e3779b9u+salt)+vec4u(0u,0x6c8e9cf5u,0xb5297a4du,0x1b56c4e9u));
}

fn psHash3(c: vec3f,salt: u32) -> vec4f {
    let i = vec3u(vec3i(c));
    return lsHash((i.x+i.y*0x9e3779b9u+i.z*0x85ebca6bu+salt)+vec4u(0u,0x6c8e9cf5u,0xb5297a4du,0x1b56c4e9u));
}

// ---------------------------------------------------------------- the original, in parts

const PS_DARK = vec3f(.009,.022,.029);
const PS_BRIGHT = vec3f(.094,.115,.119);
const PS_CITY = vec3f(.55,.62,.68);

fn psCloud(g: PsGlobe,n: vec3f) -> f32 {
    let q = n*vec3f(23.,54.,23.);
    let a = lsNoise(q);
    let b = lsNoise(2.7*q.yzx+8.1);
    let c = lsNoise(6.1*q.zxy-3.4);
    let d = lsNoise(n*417.);
    let cloudDetail = smoothstep(.0,.038,g.limb);
    return smoothstep(.34,.76,.33*a+.31*b+mix(.18,.22*c+.14*d,cloudDetail));
}

fn psZone(n: vec3f) -> f32 {
    return smoothstep(.429,.648,lsNoise(n*61.)*.54+lsNoise(n*139.+13.)*.32+lsNoise(n*428.)*.14);
}

// The original district lights under a caller's mask. `far` is the mask's
// mean, used where the footprint is too coarse to show buildings.
fn psTown(g: PsGlobe,mask: f32,far: f32) -> vec3f {
    if(g.pitch<.0016){
        let q = mat2x2f(.81,.586,-.586,.81)*psChart(g.n)*165.;
        let window = mask*(1.-smoothstep(.00044,.0016,g.pitch));
        let town = district(q,165.*g.pitch)+.62*district(mat2x2f(.962,-.273,.273,.962)*q*2.2,363.*g.pitch);
        return window*(town+vec3f(.013,.012,.011));
    }
    return far*vec3f(.009,.008,.006);
}

// Ground and cloud as the original paints them, before lights.
fn psGround(g: PsGlobe,surface: vec3f,cover: f32) -> vec3f {
    var c = mix(surface,PS_BRIGHT,cover)*g.day;
    if(cityLights) { c *= PS_CITY; }
    return c;
}

// The original space, haze, halo and limb line. terrain is used where limb>0.
fn psFinish(g: PsGlobe,terrain: vec3f) -> vec3f {
    var space: vec3f = vec3f(.006,.012,.014);
    if(g.limb<g.width) { space=lsDeep(g.ray,g.pixel); }
    var surface = terrain;
    if(g.limb<=0.) { surface = vec3f(.029,.046,.052)*g.day; }
    let forward = pow(max(0.,dot(g.ray,sunDir)),8.);
    var base: vec3f = mix(space,surface,smoothstep(-g.width,g.width,g.limb));
    let haze = .037+g.width;
    let halo = .006+g.width;
    let sunlight = g.day*(.84+1.13*forward);
    let h = abs(g.limb);
    base+=vec3f(.048,.083,.096)*(.037/haze)*sunlight*exp2(-h*(select(2.2,.95,g.limb>0.))/haze);
    base+=vec3f(.20,.28,.29)*(.006/halo)*sunlight*exp2(-h/halo);
    return base+vec3f(1.68,1.91,1.98)*sunlight*(.00135/g.width)*exp2(-g.limb*g.limb/(g.width*g.width));
}

// ---------------------------------------------------------------- shared physical layers

// Continents: a warped fBm reaching ~1200 cycles; coast detail fades with px.
const PS_SEA = .47;
fn psLand(n: vec3f,px: f32) -> f32 {
    let w = vec3f(lsNoise(n*3.1+.5),lsNoise(n*3.1+4.4),lsNoise(n*3.1+9.9))-.5;
    return psFbm(n+.22*w+vec3f(.31,.17,.53),4.3,9,.55,px);
}
// The field changes ~8 per unit near the coast, so one pixel spans ~8px of it.
fn psLandMask(l: f32,px: f32) -> f32 {
    let e = .002+5.*px;
    return smoothstep(PS_SEA-e,PS_SEA+e,l);
}

// Cox-Munk sea: a Beckmann lobe with slope variance s2, Schlick Fresnel.
fn psGlint(g: PsGlobe,s2: f32) -> f32 {
    let v = -g.ray;
    let hv = normalize(sunDir+v);
    let c = max(.05,dot(hv,g.n));
    let t2 = (1.-c*c)/(c*c);
    let d = exp(-t2/s2)/(3.14159*s2*c*c*c*c);
    let f = .02+.98*pow(1.-max(0.,dot(hv,v)),5.);
    return f*d/(4.*max(.05,g.cosv));
}

// Weather. Winds are zonal about this pole, which puts the view near 40 degrees.
const PS_POLE = vec3f(.556,.727,.402);

// x front band, y warm-sector deck, z cold-sector weight (unused since the cell layer was cut).
fn psSynoptic(n: vec3f,px: f32) -> vec3f {
    let z = dot(n,PS_POLE);
    // Meridional frequency 2.4 times zonal: systems are long east-west.
    let s = n+1.4*z*PS_POLE;
    let w = vec3f(lsNoise(s*4.7+2.1),lsNoise(s*4.7+7.7),lsNoise(s*4.7+13.3))-.5;
    let sw = s+.13*w;
    let field = psFbm(sw,5.2,3,.5,px);
    let along = psFbm(sw+3.3,17.,3,.5,px);
    let front = exp2(-pow((field-.5)/.035,2.))*smoothstep(.36,.6,along);
    return vec3f(front,smoothstep(.5,.6,field),1.-smoothstep(.4,.5,field));
}

// x opacity, y top height in globe radii.
fn psWeather(n: vec3f,px: f32) -> vec2f {
    let syn = psSynoptic(n,px);
    let fine = psFbm(n*vec3f(1.,2.3,1.)+.7,40.,6,.55,px);
    let front = syn.x*smoothstep(.3,.62,fine+.1);
    let deck = .75*syn.y*smoothstep(.45,.72,fine);
    let a = max(front,deck);
    let top = (front*.0032+deck*.0022)/max(1.e-3,front+deck);
    return vec2f(a,top);
}

// Settlement. x metro density (power-law sizes), y highway lines between metros.
fn psMetros(x: vec2f,px: f32) -> vec2f {
    let S = 22.;
    let p = x*S;
    let i = floor(p);
    let fc = px*S;
    let line = sqrt(.0009+fc*fc);
    var dens = 0.;
    var road = 0.;
    for(var j = -1; j<=1; j++){
        for(var k = -1; k<=1; k++){
            let c = i+vec2f(f32(j),f32(k));
            let h = psHash2(c,0x51ed27u);
            let a = c+.15+.7*h.xy;
            let size = pow(h.z,5.);
            let r = .10+.42*size;
            let d = p-a;
            dens += (.25+2.2*size)*exp2(-dot(d,d)/(r*r));
            // Each metro links east and north unless the link's hash drops it.
            for(var e = 0; e<2; e++){
                let o = select(vec2f(0.,1.),vec2f(1.,0.),e==0);
                let hn = psHash2(c+o,0x51ed27u);
                let b = c+o+.15+.7*hn.xy;
                let keep = step(.34,fract(h.w*7.31+f32(e)*.53));
                let ab = b-a;
                let u = clamp(dot(d,ab)/dot(ab,ab),0.,1.);
                let dd = d-ab*u;
                let rank = .3+.7*max(size,pow(hn.z,5.));
                road += keep*rank*(.03/line)*exp2(-dot(dd,dd)/(line*line));
            }
        }
    }
    return vec2f(dens,road);
}

// Where people live: near coasts and rivers, on land, gathered round metros.
// x is the lit-window mask, y the smooth population used for glow and roads.
fn psSettled(g: PsGlobe,l: f32,land: f32,px: f32) -> vec3f {
    let coast = exp2(-pow((l-PS_SEA)/.02,2.));
    let river = 1.-smoothstep(.0,.03,abs(psFbm(g.n+vec3f(8.,2.,5.),13.,4,.5,px)-.5));
    let people = land*(.16+.9*coast+.55*river);
    let m = psMetros(psChart(g.n),px);
    return vec3f(smoothstep(.03,.4,people*m.x),people*m.x,land*m.y);
}

fn psLights(g: PsGlobe,l: f32,land: f32,cover: f32,strength: f32) -> vec3f {
    let s = psSettled(g,l,land,g.px);
    var c = psTown(g,s.x*(1.-.88*cover),.3);
    // Roads and the glow of cities seen through cloud: cloud spreads the light.
    c += vec3f(.016,.0105,.0055)*s.z*(1.-.85*cover)*(1.-smoothstep(.0006,.002,g.pitch));
    c += vec3f(.011,.0080,.0052)*cover*min(s.y,1.5);
    return c*strength;
}

fn psAerial(g: PsGlobe,c: vec3f,tau: f32) -> vec3f {
    let T = exp(-tau/max(.06,g.cosv));
    return c*T+vec3f(.026,.047,.056)*g.day*(1.-T);
}

// ---------------------------------------------------------------- variants

fn variantWeather(g: PsGlobe) -> vec3f {
    var terrain = vec3f(0.);
    if(g.limb>0.){
        let nc = psShell(g,.0025);
        let cl = psWeather(nc,g.px);
        // The original field stays as a thin high veil over the new systems.
        let veil = psCloud(g,nc);
        let a = 1.-(1.-cl.x)*(1.-.45*veil*veil);
        let shadow = psWeather(psSunward(g.n,.0025),g.px).x;
        let ground = PS_DARK*(1.-.6*shadow);
        let top = PS_BRIGHT*(.78+.32*cl.y/.0032);
        terrain = mix(ground,top,a)*g.day;
        if(cityLights) {
            terrain *= PS_CITY;
            terrain += psTown(g,psZone(g.n)*(1.-.88*a),1.);
        }
    }
    return psFinish(g,terrain);
}

fn variantCoasts(g: PsGlobe) -> vec3f {
    var terrain = vec3f(0.);
    if(g.limb>0.){
        let l = psLand(g.n,g.px);
        let land = psLandMask(l,g.px);
        let shelf = smoothstep(PS_SEA-.045,PS_SEA,l)*(1.-land);
        let soil = psFbm(g.n+vec3f(4.,4.,1.),25.,5,.55,g.px);
        let ocean = mix(vec3f(.0045,.013,.020),vec3f(.010,.033,.038),shelf*shelf);
        let ground = mix(vec3f(.018,.027,.024),vec3f(.040,.044,.037),soil);
        let cloud = psCloud(g,g.n);
        let a = .8*cloud*cloud;
        var surface = mix(ocean,ground,land);
        surface += vec3f(.75,.88,.95)*.3*psGlint(g,.022)*(1.-land)*(1.-a);
        terrain = psGround(g,surface,a);
        if(cityLights) { terrain += psTown(g,psZone(g.n)*(1.-.88*a),1.); }
    }
    return psFinish(g,terrain);
}

fn variantCities(g: PsGlobe) -> vec3f {
    var terrain = vec3f(0.);
    if(g.limb>0.){
        let cloud = psCloud(g,g.n);
        terrain = psGround(g,PS_DARK,cloud*cloud);
        if(cityLights) {
            let l = psLand(g.n,g.px);
            // People thin out across the coast over ~.03 of the field instead of at a cut line.
            terrain += psLights(g,l,smoothstep(PS_SEA-.035,PS_SEA+.03,l),cloud,1.3);
        }
    }
    return psFinish(g,terrain);
}

fn psHeight(n: vec3f,l: f32,px: f32) -> f32 {
    let belt = 1.-smoothstep(.0,.075,abs(psFbm(n+vec3f(5.1,.3,2.2),6.5,3,.5,px)-.5));
    let crests = psRidged(n+vec3f(.9,3.3,.1),34.,7,px);
    let hills = psFbm(n+vec3f(2.,1.,7.),60.,5,.5,px);
    return smoothstep(PS_SEA,PS_SEA+.06,l)*(.3*hills+belt*crests);
}

fn variantRelief(g: PsGlobe) -> vec3f {
    var terrain = vec3f(0.);
    if(g.limb>0.){
        let l = psLand(g.n,g.px);
        let land = psLandMask(l,g.px);
        // Slope along the sun's azimuth over a pixel-sized step. A face tilted
        // by slope brightens by 1+slope*tan(i): grazing light shows relief.
        let st = normalize(sunDir-dot(sunDir,g.n)*g.n);
        let dstep = max(1.5*g.px,.0004);
        let h0 = psHeight(g.n,l,g.px);
        let h1 = psHeight(normalize(g.n+dstep*st),l,g.px);
        let s = dot(g.n,sunDir);
        let tanI = sqrt(max(0.,1.-s*s))/max(.2,s);
        let slope = .015*(h1-h0)/dstep;
        let shade = clamp(1.+slope*tanI,.35,1.9);
        let snow = smoothstep(.5,.7,h0)*land;
        let rock = mix(PS_DARK,vec3f(.024,.031,.030),land)*mix(1.,shade,land);
        let surface = mix(rock,vec3f(.098,.118,.124)*shade,snow);
        let cloud = psCloud(g,g.n);
        terrain = psGround(g,surface,cloud*cloud);
        if(cityLights) { terrain += psTown(g,psZone(g.n)*(1.-.88*cloud),1.); }
    }
    return psFinish(g,terrain);
}

fn variantAtmosphere(g: PsGlobe) -> vec3f {
    var terrain = vec3f(0.);
    if(g.limb>0.){
        let cloud = psCloud(g,g.n);
        var c = psGround(g,PS_DARK,cloud*cloud);
        // day is flat over this disc (n.sun is .64-.93). Follow Lambert about its mean.
        c *= mix(1.,max(0.,dot(g.n,sunDir))/.74,.75);
        c = psAerial(g,c,.045);
        if(cityLights) { c += psTown(g,psZone(g.n)*(1.-.88*cloud),1.)*exp(-.045/max(.06,g.cosv)); }
        terrain = c;
    }
    var c = psFinish(g,terrain);
    // Two thin scattering layers above the line, at constant line energy.
    let sun = g.day*(.84+1.13*pow(max(0.,dot(g.ray,sunDir)),8.));
    let w1 = sqrt(.0009*.0009+g.pixel*g.pixel);
    let w2 = sqrt(.0012*.0012+g.pixel*g.pixel);
    c += vec3f(1.2,1.35,1.4)*.12*sun*(.0009/w1)*exp2(-pow((g.limb+.0048)/w1,2.));
    c += vec3f(.75,1.25,1.35)*.06*sun*(.0012/w2)*exp2(-pow((g.limb+.0115)/w2,2.));
    return c;
}

// The cyclone sits where the camera sees it from 8.5 s to 12 s, left of the hull.
const PS_EYE = vec3f(-.2544,.9225,.2904);

fn psVortex(n: vec3f) -> vec3f {
    let k = PS_EYE;
    let r = length(n-k);
    let ang = 3.2*exp2(-r/.022);
    return n*cos(ang)+cross(k,n)*sin(ang)+k*dot(k,n)*(1.-cos(ang));
}

// x opacity, y lit factor, z shadow, for scattered storm towers.
fn psTowers(n: vec3f,px: f32) -> vec3f {
    let w = psFade(420.,px);
    if(w<=0.) { return vec3f(.03,1.,.02); }
    let S = 40.;
    let x = psChart(n)*S;
    let i = floor(x);
    let sd = normalize(psChart(sunDir-dot(sunDir,n)*n)+vec2f(1.e-5,0.));
    let wd = normalize(psChart(cross(PS_POLE,n))+vec2f(1.e-5,0.));
    let s = dot(n,sunDir);
    let reach = .2*sqrt(max(0.,1.-s*s))/max(.25,s);
    var a = 0.;
    var lit = 1.;
    var shadow = 0.;
    for(var j = -1; j<=1; j++){
        for(var k = -1; k<=1; k++){
            let c = i+vec2f(f32(j),f32(k));
            let h = psHash2(c,0x7a3d11u);
            if(h.w>.12) { continue; }
            let R = .05+.08*h.z;
            let d = x-c-.2-.6*h.xy;
            let dome = smoothstep(R,.3*R,length(d));
            let along = vec2f(dot(d,wd),dot(d,vec2f(-wd.y,wd.x)));
            let anvil = .6*exp2(-2.*(pow((along.x-.25)/.45,2.)+pow(along.y/(.6*R+.06),2.)));
            let ds = d+reach*sd;
            let fall = smoothstep(R,.3*R,length(ds));
            let top = max(dome,anvil);
            if(top>a) { a = top; lit = 1.+.5*dot(d/R,sd)*dome; }
            shadow = max(shadow,fall*(1.-top));
        }
    }
    return mix(vec3f(.03,1.,.02),vec3f(a,lit,shadow),w);
}

fn variantStorms(g: PsGlobe) -> vec3f {
    var terrain = vec3f(0.);
    if(g.limb>0.){
        let nc = psShell(g,.0025);
        let r = length(nc-PS_EYE);
        var cloud = psCloud(g,psVortex(nc));
        // Spiral bands, a dense eyewall and a clear eye.
        let b0 = normalize(cross(PS_EYE,vec3f(0.,0.,1.)));
        let b1 = cross(PS_EYE,b0);
        let q = nc-PS_EYE;
        let arms = .5+.5*cos(2.*atan2(dot(q,b1),dot(q,b0))+7.5*log(max(r,.002)/.01));
        let core = exp2(-r/.025);
        cloud = max(cloud,core*mix(.7,1.,arms)*smoothstep(.35,.75,cloud+.25*core));
        cloud = max(cloud,.8*exp2(-pow((r-.0055)/.002,2.)));
        // The eye is thin cloud over sea, not a hole: keep a floor.
        cloud *= mix(.55,1.,smoothstep(.002,.0042,r));
        let tw = psTowers(nc,g.px);
        let shade = 1.-.55*tw.z;
        let a = max(cloud*cloud,tw.x);
        let top = PS_BRIGHT*mix(1.,tw.y*1.12,tw.x);
        terrain = mix(PS_DARK*shade,top,a)*g.day;
        if(cityLights) {
            terrain *= PS_CITY;
            terrain += psTown(g,psZone(g.n)*(1.-.88*a),1.);
        }
    }
    return psFinish(g,terrain);
}

fn variantBlend(g: PsGlobe) -> vec3f {
    var terrain = vec3f(0.);
    if(g.limb>0.){
        let l = psLand(g.n,g.px);
        let land = psLandMask(l,g.px);
        let shelf = smoothstep(PS_SEA-.045,PS_SEA,l)*(1.-land);
        // Half-contrast coasts: the original ground stays the mean.
        let coast = mix(mix(vec3f(.0055,.0155,.023),vec3f(.011,.030,.035),shelf*shelf),vec3f(.014,.028,.032),land);
        let surface = mix(PS_DARK,coast,.6);
        let nc = psShell(g,.0025);
        // The original cloud plus the weather fronts at 60%, both on the parallax shell.
        let veil = psCloud(g,nc);
        let cloud = 1.-(1.-veil*veil)*(1.-.6*psWeather(nc,g.px).x);
        let shadow = psWeather(psSunward(g.n,.0025),g.px).x;
        var c = psGround(g,surface*(1.-.4*shadow),cloud);
        c = psAerial(g,c,.03);
        if(cityLights) {
            // Half the original scatter keeps the familiar sparkle; the network adds structure.
            c += .5*psTown(g,psZone(g.n)*(1.-.88*cloud),1.)+psLights(g,l,smoothstep(PS_SEA-.035,PS_SEA+.03,l),cloud,.8);
        }
        terrain = c;
    }
    return psFinish(g,terrain);
}

// ---------------------------------------------------------------- round 2: crisp cloud, charted coasts

// Quintic gradient noise, mean 0, std .1909. Three lsHash calls per four corners
// give each corner a gradient in [-1,1]^3.
fn psGrad(p: vec3f) -> f32 {
    let i = floor(p);
    let f = p-i;
    let u = f*f*f*(f*(f*6.-15.)+10.);
    let b = vec3u(vec3i(i));
    let v = b.x+b.y*0x9e3779b9u+b.z*0x85ebca6bu+vec4u(0u,1u,0x9e3779b9u,0x9e3779bau);
    let fx = vec4f(f.x,f.x-1.,f.x,f.x-1.);
    let fy = vec4f(f.y,f.y,f.y-1.,f.y-1.);
    let w = v+0x85ebca6bu;
    let d0 = (lsHash(v)*2.-1.)*fx+(lsHash(v+0x5bd1e995u)*2.-1.)*fy+(lsHash(v+0x27d4eb2fu)*2.-1.)*f.z;
    let d1 = (lsHash(w)*2.-1.)*fx+(lsHash(w+0x5bd1e995u)*2.-1.)*fy+(lsHash(w+0x27d4eb2fu)*2.-1.)*(f.z-1.);
    let d = mix(d0,d1,u.z);
    return mix(mix(d.x,d.y,u.x),mix(d.z,d.w,u.x),u.y);
}

// High-frequency cloud texture, rank-normalised to ~uniform on [0,1]. x: the value,
// y: how much of the full texture survives the footprint (1 sharp, 0 all faded).
// Each faded octave is removed from the variance, so the rank map stays honest
// as px grows and the threshold below returns to the original's mean. Gain .72
// keeps energy in the fine octaves, so thresholded edges fray instead of rounding.
// The window [.2,.42] cycles per pixel lets the finest octave reach a 2.4-5 px period.
fn psTexture(n: vec3f,px: f32) -> vec2f {
    let z = dot(n,PS_POLE);
    let s = n+1.1*z*PS_POLE;
    let w = vec3f(lsNoise(s*31.+1.3),lsNoise(s*31.+5.9),lsNoise(s*31.+8.2))-.5;
    var q = (s+.006*w)*110.;
    var f = 110.;
    var a = 1.;
    var sum = 0.;
    var total = 0.;
    var spread = 0.;
    for(var i = 0; i<7; i++){
        let wt = 1.-smoothstep(.2,.42,f*px);
        var v = .5;
        // Gradient noise: thresholded value noise prints its cube lattice as stair-steps.
        if(wt>0.) { v = .5+wt*psGrad(q); }
        sum += a*v;
        total += a;
        spread += a*a*wt*wt;
        a *= .72;
        f *= 2.03;
        q = PS_ROT*q*2.03+vec3f(1.7,9.2,4.1);
    }
    // One psGrad tap has std .1909 (measured on the CPU, out/.../gradstd.cjs);
    // the full seven-octave sum has .0852.
    let sigma = .1909*sqrt(spread)/total;
    let u = .5+.5*tanh(.8*(sum/total-.5)/max(sigma,1.e-4));
    return vec2f(u,sigma/.0852);
}

// The original cloud coverage c² kept as the local mean; within it a threshold
// of the uniform texture: P(u < c²) = c², so cells, holes and frayed edges
// appear without moving the mean. The smoothstep's own width w adds .19w where
// c² is near zero; that bias is taken back so clear air stays clear.
// x opacity, y the texture value (for top relief inside the cloud).
fn psCrispCloud(g: PsGlobe,n: vec3f,px: f32) -> vec2f {
    // Only the original's two coarse taps set the mean: thresholding its 140- and
    // 417-cycle taps (unrotated value noise) printed their cube lattice as stair-steps.
    let q = n*vec3f(23.,54.,23.);
    let c = smoothstep(.34,.76,.33*lsNoise(q)+.31*lsNoise(2.7*q.yzx+8.1)+.18);
    let base = c*c;
    let t = psTexture(n,px);
    let w = .14;
    let cut = max(0.,smoothstep(-w,w,base-t.x)-.19*w*(1.-smoothstep(0.,w,base)));
    return vec2f(mix(base,cut,.75*t.y),mix(.5,t.x,t.y));
}

// x opacity, y cloud-top light (sunward edges and bumpy tops), z ground shadow
// (cloud standing .002 above the sun ray). All three average to the original.
fn psCrispLayer(g: PsGlobe,gain: f32) -> vec3f {
    let st = normalize(sunDir-dot(sunDir,g.n)*g.n+vec3f(1.e-6));
    let a = psCrispCloud(g,g.n,g.px);
    let a1 = psCrispCloud(g,normalize(g.n+1.5*g.px*st),g.px).x;
    let sh = gain*psCrispCloud(g,psSunward(g.n,.002),g.px).x;
    // Cloud that ends toward the sun is its lit face; cloud that begins is its shaded one.
    let lit = clamp(1.+1.6*(a.x-a1),.55,1.6)*(.62+.76*a.y);
    return vec3f(gain*a.x,lit,sh);
}

fn variantCrisp(g: PsGlobe) -> vec3f {
    var terrain = vec3f(0.);
    if(g.limb>0.){
        let cl = psCrispLayer(g,1.);
        // 1.05 returns the light the shadows take from the mean ground.
        let ground = PS_DARK*(1.-.5*cl.z)*1.03;
        terrain = mix(ground,PS_BRIGHT*cl.y,cl.x)*g.day;
        if(cityLights) {
            terrain *= PS_CITY;
            terrain += psTown(g,psZone(g.n)*(1.-.88*cl.x),1.);
        }
    }
    return psFinish(g,terrain);
}

// Charted ground: sea, shelf and a cool teal-grey land, lights gathered on the coasts.
const PS_CHART_SEA = .455;
fn psCharted(g: PsGlobe,cloudGain: f32,landGain: f32,lightGain: f32) -> vec3f {
    let l = psLand(g.n,g.px);
    let e = .002+5.*g.px;
    let land = smoothstep(PS_CHART_SEA-e,PS_CHART_SEA+e,l);
    let shelf = smoothstep(PS_CHART_SEA-.04,PS_CHART_SEA,l)*(1.-land);
    let tex = psFbm(g.n+vec3f(4.,4.,1.),30.,6,.55,g.px);
    let sea = mix(PS_DARK*.95,vec3f(.011,.028,.034),shelf);
    let rock = vec3f(.015,.029,.036)*(.85+.3*tex);
    let surface = mix(PS_DARK,mix(sea,rock,land),landGain);
    let cl = psCrispLayer(g,cloudGain);
    var c = mix(surface*(1.-.5*cl.z)*1.05,PS_BRIGHT*cl.y,cl.x)*g.day;
    if(cityLights) {
        c *= PS_CITY;
        // Coasts and metros hold the people; interiors are dark and the sea has none.
        let coast = exp2(-pow((l-PS_CHART_SEA)/.025,2.));
        let m = psMetros(psChart(g.n),g.px);
        let people = land*(.12+1.3*coast)*(.35+m.x);
        let mask = smoothstep(.05,.45,people);
        c += lightGain*(.7+.9*min(m.x,2.))*psTown(g,mask*(1.-.88*cl.x),.33);
    }
    return c;
}

fn variantCharted(g: PsGlobe) -> vec3f {
    var terrain = vec3f(0.);
    if(g.limb>0.) { terrain = psCharted(g,.85,1.,1.3); }
    return psFinish(g,terrain);
}

fn variantFinal(g: PsGlobe) -> vec3f {
    var terrain = vec3f(0.);
    // Judged at film size: charted's coast and lights, with fuller cloud and the coast at
    // 85% contrast. A world-fixed clear anticyclone under the hull was tried and cut: at the
    // size that hid it behind the hull it barely lowered the silhouette band (1.48 to 1.36)
    // and it cost 5% of the mean.
    if(g.limb>0.) { terrain = psCharted(g,.92,.85,1.25); }
    return psFinish(g,terrain);
}
fn psWisps(n: vec3f,px: f32) -> f32 {
    // Round 3 (soft). Density wisps: three octaves of gradient noise, stretched
    // east-west, mean .5. (Comments sit inside so final's cache key is unchanged.)
    let z = dot(n,PS_POLE);
    var q = (n+1.1*z*PS_POLE)*160.;
    var f = 160.;
    var a = 1.;
    var s = 0.;
    var total = 0.;
    for(var i = 0; i<3; i++){
        s += a*psFade(f,px)*psGrad(q);
        total += a;
        a *= .7;
        f *= 2.06;
        q = PS_ROT*q*2.06+vec3f(4.1,.7,2.3);
    }
    return .5+s/total;
}

// Charted's land with six octaves (to ~160 cycles): the same coasts at large scale,
// without the small isolated lakes and inlets that read as objects.
fn psBroadLand(n: vec3f,px: f32) -> f32 {
    let w = vec3f(lsNoise(n*3.1+.5),lsNoise(n*3.1+4.4),lsNoise(n*3.1+9.9))-.5;
    return psFbm(n+.22*w+vec3f(.31,.17,.53),4.3,6,.55,px);
}

fn variantSoft(g: PsGlobe) -> vec3f {
    var terrain = vec3f(0.);
    if(g.limb>0.){
        let st = normalize(sunDir-dot(sunDir,g.n)*g.n+vec3f(1.e-6));
        // The original's own soft body; wisps modulate it, mostly where it is thin.
        let c = psCloud(g,g.n);
        let body = c*c;
        let thin = 1.-smoothstep(.1,.7,body);
        let a = clamp(body*(1.+3.6*thin*(psWisps(g.n,g.px)-.5)),0.,1.);
        let c1 = psCloud(g,normalize(g.n+.004*st));
        let lit = 1.+(body-c1*c1);
        let cs = psCloud(g,psSunward(g.n,.002));
        let shadow = .35*cs*cs;
        // Charted's coast at 78% contrast.
        let l = psBroadLand(g.n,g.px);
        let e = .002+5.*g.px;
        let land = smoothstep(PS_CHART_SEA-e,PS_CHART_SEA+e,l);
        let shelf = smoothstep(PS_CHART_SEA-.04,PS_CHART_SEA,l)*(1.-land);
        let tex = psFbm(g.n+vec3f(4.,4.,1.),30.,6,.55,g.px);
        let sea = mix(PS_DARK*.95,vec3f(.011,.028,.034),shelf);
        let rock = vec3f(.015,.029,.036)*(.85+.3*tex);
        let surface = mix(PS_DARK,mix(sea,rock,land),.78);
        terrain = mix(surface*(1.-shadow),PS_BRIGHT*lit,a)*g.day;
        if(cityLights) {
            terrain *= PS_CITY;
            // Lights hug the shore; interiors hold few, so land does not read as a star field.
            let coast = exp2(-pow((l-PS_CHART_SEA)/.025,2.));
            let m = psMetros(psChart(g.n),g.px);
            let mask = smoothstep(.08,.55,land*(.05+1.3*coast)*(.35+m.x));
            // Round 2: gain .85 (from 1.25) and flatter metros. Packed brighter lights carried
            // the original district shimmer into the motion residual (1.6x at 7 s) and +6% mean.
            terrain += .85*(.8+.5*min(m.x,2.))*psTown(g,mask*(1.-.88*a),.33);
        }
    }
    return psFinish(g,terrain);
}
