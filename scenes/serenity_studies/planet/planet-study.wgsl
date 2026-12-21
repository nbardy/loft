// Planet study. orbitRadiance(rough==0) in the forked limb.wgsl lands here; the
// hull's reflections (rough>0) never do, so the ship's lighting cannot shift.
//
// Footprint rule: psFade(f,px) takes every new scale to its mean before its
// period drops below ~3 pixels (0.35 cycles per pixel). px is the pixel's
// length on the unit globe along the foreshortened axis.

{{PLANET_SURFACE}}
{{PLANET_WEATHER}}
{{PLANET_AIR}}
{{PLANET_ORBIT}}

var<private> planetVariant: u32;
// Enabled only for the stratified orbital camera. The two film exposures
// use the column mean for unresolved detail, including on moving shots.
var<private> psResolveTops: bool;
// Round 5: > 0 renders a top-down patch of the globe (the chart view) instead of the camera's view.
var<private> planetChart: f32;

struct PsGlobe {
    ray: vec3f, n: vec3f,
    mu: f32, limb: f32, width: f32, radius: f32,
    cosv: f32, pitch: f32, px: f32, pixel: f32, day: f32,
}

// One case per row of variants.js. An id with no row paints magenta.
fn studyPlanet(ray: vec3f,pixel: f32) -> vec3f {
    var g = psGlobe(ray,pixel);
    if(planetChart>0.) { g = pcChartGlobe(ray); }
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
        case 12u: { return variantWeb(g); }
        case 13u: { return variantAlpine(g); }
        case 14u: { return variantDaylit(g); }
        case 15u: { return variantMoonlit(g); }
        case 16u: { return variantAll(g); }
        case 17u: { return variantQuiet(g); }
        case 18u: { return diagAlpineCloud(g); }
        case 19u: { return diagBody(g); }
        case 20u: { return diagWisps(g); }
        case 21u: { return variantCalm(g); }
        case 22u: { return variantFlow(g); }
        case 23u: { return variantCells(g); }
        case 24u: { return variantMix(g); }
        case 25u: { return diagCalm(g); }
        case 26u: { return diagFlow(g); }
        case 27u: { return diagCells(g); }
        case 28u: { return diagMix(g); }
        case 29u: { return variantClean(g); }
        case 30u: { return diagSnowAlpine(g); }
        case 31u: { return diagSnowBent(g); }
        case 32u: { return variantMoonlitClean(g); }
        case 33u: { return diagMoonCloud(g); }
        case 34u: { return diagMoonCloudOld(g); }
        case 35u: { return issNight(g); }
        case 36u: { return issTerminator(g); }
        case 37u: { return cassiniRinged(g); }
        case 38u: { return issSunglint(g); }
        case 39u: { return issNightHelium(g); }
        case 40u: { return issNightAstra2(g); }
        case 41u: { return issSunglintAstra2(g); }
        case 42u: { return cassiniOutbreak(g); }
        case 43u: { return issNightSunglint(g); }
        case 44u: { return cassiniRingedV3(g); }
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
const PR_SEA = .455;
// ---------------------------------------------------------------- round 4: toward the ISS photographs
// Soft is the base. New: a land field moved off soft's dark bay; snow ranges cut by a
// dendritic valley net; settlement as lines (coasts, valley floors, rivers, highways) lit
// by point lights that saturate in metros and bloom through cloud; a day cloud with
// regimes, relief and cast shadows at the film's real sun (phase 87-111 deg, sun from the
// upper right); a sea glint; and an airglow shell for the moonlit variant.
// (Section comments sit after a const so the cache keys of earlier variants do not move.)
const PR_AMBER = vec3f(1.,.56,.22);

// Soft's land with one more octave, moved on the globe: soft's field put a dark bay above
// the upper fin at 10.25 s.
fn prLand(n: vec3f,px: f32) -> f32 {
    let w = vec3f(lsNoise(n*3.1+.5),lsNoise(n*3.1+4.4),lsNoise(n*3.1+9.9))-.5;
    return psFbm(n+.22*w+vec3f(1.93,.61,2.47),4.3,7,.55,px);
}

fn prLandMask(l: f32,px: f32) -> f32 {
    let e = .002+5.*px;
    return smoothstep(PR_SEA-e,PR_SEA+e,l);
}

// A line where the field v crosses zero. k = |dv/dn|, so the line is w0/k wide on the
// globe; once that is under ~.8 px it widens and dims at constant energy (no aliasing).
fn prLine(v: f32,k: f32,w0: f32,px: f32) -> f32 {
    let w = sqrt(w0*w0+pow(.8*k*px,2.));
    return (w0/w)*exp2(-v*v/(w*w));
}

// Snow ranges. Mountain regions are lumps of coarse noise inland (a contour band read as a road).
// Inside, a ridged multifractal of gradient noise: each octave's crests are its zero-crossings,
// and each finer octave is weighted by the coarser crest it sits on, so crests branch off crests
// and the troughs between them form a dendritic net. (Zero-crossing valleys read as mazes.) Snow
// lies on the crests; the troughs are the valley floors where rivers, roads and towns run. As an
// octave fades it becomes its mean (.5).
// x snow, y valley floor, z belt.
fn prAlps(n: vec3f,l: f32,px: f32) -> vec3f {
    let inland = smoothstep(PR_SEA+.008,PR_SEA+.04,l);
    let belt = inland*smoothstep(.58,.67,psFbm(n+vec3f(5.1,.3,2.2),7.,3,.5,px));
    if(belt<=.001) { return vec3f(0.); }
    let w = vec3f(lsNoise(n*37.+1.3),lsNoise(n*37.+6.1),lsNoise(n*37.+2.9))-.5;
    var q = (n+.004*w)*70.;
    var f = 70.;
    var e = 0.;
    var total = 0.;
    var a = 1.;
    var prev = 1.;
    for(var i = 0; i<5; i++){
        var r = .5;
        // A crest: 1 at the zero-crossing, falling over |g| = .3 (std .19).
        if(psFade(f,px)>0.) { r = mix(.5,1.-smoothstep(0.,.3,abs(psGrad(q))),psFade(f,px)); }
        e += a*r*(.3+.7*prev);
        total += a;
        prev = r;
        a *= .55;
        f *= 2.1;
        q = PS_ROT*q*2.1+vec3f(2.3,5.1,.9);
    }
    e /= total;
    let rag = psFbm(n+vec3f(.4,2.2,6.),40.,4,.6,px);
    let cover = smoothstep(.4,.6,belt*(.6+.6*rag));
    // A wide ramp: a narrow one printed camouflage blotches.
    let snow = cover*smoothstep(.2,.62,e);
    return vec3f(snow,cover*(1.-smoothstep(.2,.4,e)),belt);
}

// Where lights are. x the line web (coast, valley floors, rivers, highways), y metro
// density (smooth: cores and bloom), z the density of point lights.
fn prSettle(g: PsGlobe,l: f32,land: f32,alps: vec3f) -> vec3f {
    // The land field changes ~8 per unit of n at the coast; lights sit just inland.
    let reach = smoothstep(.45,.6,psFbm(g.n+vec3f(9.,2.,6.),8.,2,.5,g.px));
    // Settled and empty stretches alternate along the shore, so no coast is lit all round.
    let coast = land*prLine(l-PR_SEA-.004,8.,.006,g.px)*(.25+.75*smoothstep(.4,.6,psFbm(g.n+vec3f(2.,7.,3.),16.,3,.5,g.px)));
    let river = land*(1.-alps.z)*reach*prLine(psGrad((g.n+vec3f(3.,1.,4.))*24.),.7*24.,.035,g.px);
    let m = psMetros(psChart(g.n),g.px);
    let web = coast+.9*alps.y+.6*river+.5*min(m.y,1.)*land;
    // Points sit on the web; metros make them denser and fill their own cores.
    return vec3f(web,land*m.x,land*(web*(.7+.6*min(m.x,2.))+.5*smoothstep(1.,2.2,m.x)));
}

// Point lights: one candidate per cell of an S-cell chart grid, lit where the density d
// beats the cell's hash. Blobs widen with the footprint at constant energy (as lsStars) and
// the layer becomes its exact mean, d E[b] pi r^2/ln2, before a cell spans 3 px.
fn prPoints(x: vec2f,S: f32,d: f32,px: f32,salt: u32) -> f32 {
    let r = .09;
    let mean = clamp(d,0.,1.)*.97*3.14159*r*r/.6931;
    let fade = psFade(S,px);
    if(fade<=0.) { return mean; }
    let p = x*S;
    let h = psHash2(floor(p),salt);
    let b = .4+4.*pow(h.z,6.);
    let keep = smoothstep(h.w-.08,h.w+.08,d);
    let q = fract(p)-(.2+.6*h.xy);
    let fp = .45*S*px;
    let v = r*r+fp*fp;
    return mix(mean,b*keep*(r*r/v)*exp2(-dot(q,q)/v),fade);
}

// Lights as a web: amber points along the lines, denser and brighter in metros so their cores
// saturate to white, a faint continuous glow on the lines, and a city's light spread by the
// cloud above it.
fn prLights(g: PsGlobe,s: vec3f,cover: f32,gain: f32) -> vec3f {
    let x = psChart(g.n);
    let m = min(s.y,1.5);
    let d = s.z;
    let pts = .3*prPoints(x,90.,.6*d,g.px,0x1a2b3cu)+.8*prPoints(x,220.,d,g.px,0x4d5e6fu)
        +.9*prPoints(x,540.,d,g.px,0x70a1b2u)+.7*prPoints(x,1300.,d,g.px,0xc3d4e5u);
    let through = 1.-.85*cover;
    var c = PR_AMBER*(.12*pts*(1.+1.5*m*m)+.012*s.x)*through;
    c += vec3f(1.,.62,.3)*s.y*(.0004+.010*cover);
    return c*gain;
}

// Soft's cloud. x opacity, y top light, z ground shadow. streak is the wisp strength (soft 3.6).
fn prSoft(g: PsGlobe,streak: f32) -> vec3f {
    let st = normalize(sunDir-dot(sunDir,g.n)*g.n+vec3f(1.e-6));
    let c = psCloud(g,g.n);
    let body = c*c;
    let thin = 1.-smoothstep(.1,.7,body);
    let a = clamp(body*(1.+streak*thin*(psWisps(g.n,g.px)-.5)),0.,1.);
    let c1 = psCloud(g,normalize(g.n+.004*st));
    let cs = psCloud(g,psSunward(g.n,.002));
    return vec3f(a,1.+(body-c1*c1),.35*cs*cs);
}

// Fine puffs for cumulus fields: three octaves of gradient noise from 280 cycles, each faded
// by the footprint. Returned in units of the full field's std, so it shrinks toward 0 as it fades.
fn prPuffs(n: vec3f,px: f32) -> f32 {
    var q = n*190.+vec3f(3.3,1.1,7.4);
    var f = 190.;
    var a = 1.;
    var s = 0.;
    for(var i = 0; i<3; i++){
        s += a*psFade(f,px)*psGrad(q);
        a *= .6;
        f *= 2.07;
        q = PS_ROT*q*2.07+vec3f(5.,2.,8.);
    }
    return s/(.1909*1.2124);
}

// Day cloud in regimes, after the day photograph: soft's layout; where a coarse field says
// "convective" the cover is broken by fine puffs (a multiplicative texture: a threshold of them
// read as paper cut-outs at 12 s); elsewhere a smooth sheet
// with wisps; long fronts on top. x opacity, y top texture.
fn prCover(g: PsGlobe,n: vec3f) -> vec2f {
    let c = psCloud(g,n);
    let body = c*c;
    let thin = 1.-smoothstep(.1,.7,body);
    let sheet = clamp(body*(1.+3.6*thin*(psWisps(n,g.px)-.5)),0.,1.);
    let conv = smoothstep(.42,.58,psFbm(n+vec3f(7.,3.,1.),7.,2,.5,g.px));
    let z = prPuffs(n,g.px);
    let cum = clamp(body*(1.+1.1*z),0.,1.);
    let front = psSynoptic(n,g.px).x*smoothstep(.3,.62,psFbm(n*vec3f(1.,2.3,1.)+.7,40.,4,.55,g.px)+.1);
    return vec2f(max(mix(sheet,cum,conv),.85*front),.5+.25*clamp(z,-2.,2.));
}

// x opacity, y top light, z ground shadow. The sun stands 25-50 deg above the ground and the
// phase angle is 87-111 deg, so about half of every cumulus is in its own shade and its shadow
// falls toward the lower left on screen, a few pixels long.
fn prDay(g: PsGlobe) -> vec3f {
    let st = normalize(sunDir-dot(sunDir,g.n)*g.n+vec3f(1.e-6));
    let a = prCover(g,g.n);
    // Relief over a fixed .0012 step (a 1.5 px step printed blocky edges).
    let a1 = prCover(g,normalize(g.n+.0012*st)).x;
    let sh = prCover(g,psSunward(g.n,.0018)).x;
    // Cloud that ends toward the sun is its lit face; cloud that begins is its shaded one.
    let lit = clamp(1.+3.*(a.x-a1),.4,1.6)*(.7+.6*a.y);
    return vec3f(a.x,lit,.6*sh);
}

// Soft's surface palette. deep scales the open sea; snow lays the ranges over the land.
fn prGround(g: PsGlobe,l: f32,land: f32,alps: vec3f,deep: f32,snow: f32) -> vec3f {
    let shelf = smoothstep(PR_SEA-.04,PR_SEA,l)*(1.-land);
    let tex = psFbm(g.n+vec3f(4.,4.,1.),30.,6,.55,g.px);
    let sea = mix(PS_DARK*.95*deep,vec3f(.011,.028,.034),shelf);
    let rock = vec3f(.015,.029,.036)*(.85+.3*tex);
    var s = mix(PS_DARK*deep,mix(sea,rock,land),.78);
    return mix(s,vec3f(.085,.10,.115),alps.x*snow);
}

// psFinish with the atmosphere as arguments: haze, halo and limb-line colours (scaled by the
// light the planet is in) and the airglow strength.
struct PrAir { haze: vec3f, halo: vec3f, line: vec3f, glow: f32, }

fn prFinish(g: PsGlobe,terrain: vec3f,air: PrAir) -> vec3f {
    var space: vec3f = vec3f(.006,.012,.014);
    if(g.limb<g.width) { space=lsDeep(g.ray,g.pixel); }
    var surface = terrain;
    if(g.limb<=0.) { surface = vec3f(.029,.046,.052)*g.day*length(air.haze)/.1361; }
    let forward = pow(max(0.,dot(g.ray,sunDir)),8.);
    var base: vec3f = mix(space,surface,smoothstep(-g.width,g.width,g.limb));
    let haze = .037+g.width;
    let halo = .006+g.width;
    let sunlight = g.day*(.84+1.13*forward);
    let h = abs(g.limb);
    base+=air.haze*(.037/haze)*sunlight*exp2(-h*(select(2.2,.95,g.limb>0.))/haze);
    base+=air.halo*(.006/halo)*sunlight*exp2(-h/halo);
    base+=air.line*sunlight*(.00135/g.width)*exp2(-g.limb*g.limb/(g.width*g.width));
    if(air.glow>0.){
        // Airglow seen edge-on. limb is in radians off the edge; a shell h radii up stands
        // 1.49 h off it. Green O(1S) 557.7 nm near 95 km of an Earth-sized planet (h .015,
        // 1.2e-3 thick), red O(1D) 630 nm diffuse near 250 km (h .035). Constant line energy.
        // Round 2 measure: a 1.2e-3 shell drew a laser line; the photographs show a soft olive band.
        let wg = sqrt(.0045*.0045+g.pixel*g.pixel);
        base+=air.glow*vec3f(.026,.042,.006)*(.0045/wg)*exp2(-pow((g.limb+.0222)/wg,2.));
        base+=air.glow*vec3f(.014,.003,.0022)*exp2(-pow((g.limb+.052)/.016,2.));
    }
    return base;
}

fn prSoftAir() -> PrAir { return PrAir(vec3f(.048,.083,.096),vec3f(.20,.28,.29),vec3f(1.68,1.91,1.98),0.); }
// The day photograph: a deeper blue haze over a thin blue-white line.
fn prDayAir() -> PrAir { return PrAir(vec3f(.030,.068,.125),vec3f(.13,.25,.37),vec3f(1.30,1.78,2.45),0.); }

fn variantWeb(g: PsGlobe) -> vec3f {
    var terrain = vec3f(0.);
    if(g.limb>0.){
        let cl = prSoft(g,3.6);
        let l = prLand(g.n,g.px);
        let land = prLandMask(l,g.px);
        terrain = mix(prGround(g,l,land,vec3f(0.),.85,0.)*(1.-cl.z),PS_BRIGHT*cl.y,cl.x)*g.day;
        if(cityLights) {
            terrain *= PS_CITY;
            terrain += prLights(g,prSettle(g,l,land,vec3f(0.)),cl.x,1.2);
        }
    }
    return prFinish(g,terrain,prSoftAir());
}

fn variantAlpine(g: PsGlobe) -> vec3f {
    var terrain = vec3f(0.);
    if(g.limb>0.){
        let cl = prSoft(g,3.6);
        let l = prLand(g.n,g.px);
        let land = prLandMask(l,g.px);
        let alps = prAlps(g.n,l,g.px);
        terrain = mix(prGround(g,l,land,alps,.85,1.)*(1.-cl.z),PS_BRIGHT*cl.y,cl.x)*g.day;
        if(cityLights) {
            terrain *= PS_CITY;
            terrain += prLights(g,prSettle(g,l,land,alps),cl.x,1.);
        }
    }
    return prFinish(g,terrain,prSoftAir());
}

// The film's real light, read as the day photograph: no city lights (they vanish in sunlight).
fn variantDaylit(g: PsGlobe) -> vec3f {
    var terrain = vec3f(0.);
    if(g.limb>0.){
        var cl = prDay(g);
        // The day photograph's cloud is either there or not: opacity pushed toward 0 and 1.
        cl.x = smoothstep(.04,.5,cl.x);
        let l = prLand(g.n,g.px);
        let land = prLandMask(l,g.px);
        let alps = prAlps(g.n,l,g.px);
        let shelf = smoothstep(PR_SEA-.04,PR_SEA,l)*(1.-land);
        let tex = psFbm(g.n+vec3f(4.,4.,1.),30.,6,.55,g.px);
        let sea = mix(vec3f(.0016,.0042,.0072),vec3f(.004,.016,.018),shelf);
        var ground = mix(sea,vec3f(.007,.009,.008)*(.8+.4*tex),land);
        ground = mix(ground,vec3f(.05,.058,.066),alps.x);
        // Lambert about its mean: n.sun runs .64-.91 over the frame.
        let lambert = mix(1.,max(0.,dot(g.n,sunDir))/.76,.6);
        let glint = vec3f(.8,.86,.92)*.6*psGlint(g,.05)*(1.-land)*(1.-cl.x);
        terrain = (mix(ground*(1.-cl.z),vec3f(.05,.055,.061)*cl.y,cl.x)*lambert+glint)*g.day;
    }
    return prFinish(g,terrain,prDayAir());
}

// Not the film's light: the planet in night under a full moon standing where the sun is. The
// reflected light keeps soft's level but turns blue-grey; lights and airglow carry the image;
// the sunlit limb line and haze drop to a moonlit rim.
fn variantMoonlit(g: PsGlobe) -> vec3f {
    var terrain = vec3f(0.);
    if(g.limb>0.){
        let cl = prSoft(g,5.);
        let a = .8*cl.x;
        let l = prLand(g.n,g.px);
        let land = prLandMask(l,g.px);
        let alps = prAlps(g.n,l,g.px);
        let shelf = smoothstep(PR_SEA-.04,PR_SEA,l)*(1.-land);
        let tex = psFbm(g.n+vec3f(4.,4.,1.),30.,6,.55,g.px);
        let sea = mix(vec3f(.0012,.0028,.0055),vec3f(.003,.010,.013),shelf);
        // 1.4x after the first measure (mean .56 of soft): moonlight need not be darker than soft.
        var ground = mix(sea,vec3f(.007,.010,.013)*(.8+.4*tex),land);
        ground = mix(ground,vec3f(.084,.10,.133),alps.x);
        terrain = mix(ground*(1.-cl.z),vec3f(.077,.092,.119)*cl.y,a)*g.day;
        terrain += prLights(g,prSettle(g,l,land,alps),a,1.4);
    }
    let s = prSoftAir();
    return prFinish(g,terrain,PrAir(.35*s.haze*vec3f(.8,.95,1.2),.3*s.halo,.12*s.line,1.));
}

// Everything in the film's light: day cloud with relief and shadow, deep sea and glint, snow
// ranges, the light web, the bluer limb.
fn variantAll(g: PsGlobe) -> vec3f {
    var terrain = vec3f(0.);
    if(g.limb>0.){
        let cl = prDay(g);
        let l = prLand(g.n,g.px);
        let land = prLandMask(l,g.px);
        let alps = prAlps(g.n,l,g.px);
        let glint = vec3f(.8,.86,.92)*.4*psGlint(g,.05)*(1.-land)*(1.-cl.x);
        terrain = (mix(prGround(g,l,land,alps,.6,1.)*(1.-cl.z),PS_BRIGHT*.9*cl.y,cl.x)+glint)*g.day;
        if(cityLights) {
            terrain *= PS_CITY;
            terrain += prLights(g,prSettle(g,l,land,alps),cl.x,1.);
        }
    }
    return prFinish(g,terrain,prDayAir());
}

// The restrained one: soft with the bay gone, the sea a little deeper, half-strength snow and
// the light web at .8.
fn variantQuiet(g: PsGlobe) -> vec3f {
    var terrain = vec3f(0.);
    if(g.limb>0.){
        let cl = prSoft(g,3.6);
        let l = prLand(g.n,g.px);
        let land = prLandMask(l,g.px);
        let alps = prAlps(g.n,l,g.px);
        terrain = mix(prGround(g,l,land,alps,.8,.5)*(1.-cl.z),PS_BRIGHT*cl.y,cl.x)*g.day;
        if(cityLights) {
            terrain *= PS_CITY;
            terrain += prLights(g,prSettle(g,l,land,alps),cl.x,.7);
        }
    }
    return prFinish(g,terrain,prSoftAir());
}
const PD_GAIN = .12;
// ---------------------------------------------------------------- round 5 diagnostics: the cloud layer alone
// Grey = cloud opacity x PD_GAIN on the globe, black off it. No ground, lights or limb.
fn pdGrey(g: PsGlobe,v: f32) -> vec3f {
    if(g.limb<=0.) { return vec3f(0.); }
    return vec3f(PD_GAIN*v);
}
fn diagAlpineCloud(g: PsGlobe) -> vec3f { return pdGrey(g,prSoft(g,3.6).x); }
fn diagBody(g: PsGlobe) -> vec3f { let c = psCloud(g,g.n); return pdGrey(g,c*c); }
fn diagWisps(g: PsGlobe) -> vec3f { return pdGrey(g,psWisps(g.n,g.px)); }
const PC_RINV = mat3x3f(.80,-.60,0.,.36,.48,.80,-.48,-.64,.60);
// ---------------------------------------------------------------- round 5: cloud without a grid
// psCloud's value noise holds extremes at its lattice nodes (variance 8x the cell centre's) on the
// world axes, and psWisps lays an axis-aligned gradient-noise weave over all thin cloud: together
// a 90-degree grid (A4 .16-.37 against .086 for isotropic blobs). Here every lattice is bent,
// every octave turned its own way, and texture follows the wind. PC_RINV is PS_ROT's inverse.

// Gradient noise on a bent lattice: the sample point moves ~.6 cell (std) along a smooth field
// three times coarser than the cell, so no lattice plane stays straight for more than a few cells.
fn pcBent(q: vec3f) -> f32 {
    let r = q*.31+vec3f(7.7,1.9,4.3);
    let w = vec3f(psGrad(r),psGrad(r+vec3f(31.4,5.2,0.)),psGrad(r+vec3f(2.6,27.1,9.8)));
    return psGrad(q+3.*w);
}

// psCloud's body rebuilt: the same frequencies (23/54, 62, 140, 417) and weights, the same mean
// and std (.0965; psGrad std .1909, so x.922), on bent lattices turned R, R^2 and R^-1, at
// non-commensurate ratios. k stretches across the zonal wind (psCloud: 2.35x along world y).
fn pcBody(g: PsGlobe,m: vec3f,k: f32) -> f32 {
    let z = dot(m,PS_POLE);
    let q0 = (m+(k-1.)*z*PS_POLE)*23.;
    let a = pcBent(q0);
    let b = psFade(62.,g.px)*pcBent(PS_ROT*q0*2.71+vec3f(8.1,1.3,4.7));
    let c = psFade(140.,g.px)*pcBent(PS_ROT*PS_ROT*q0*6.13+vec3f(3.4,6.6,.9));
    let d = psFade(417.,g.px)*pcBent(PC_RINV*q0*18.13+vec3f(5.5,2.2,7.3));
    let detail = smoothstep(0.,.038,g.limb);
    return smoothstep(.34,.76,.5+.922*(.33*a+.31*b+detail*(.22*c+.14*d)));
}

// The two coarse octaves only, for the smooth sunward light and the blurred shadow.
fn pcCoarse(m: vec3f,k: f32) -> f32 {
    let z = dot(m,PS_POLE);
    let q0 = (m+(k-1.)*z*PS_POLE)*23.;
    return smoothstep(.34,.76,.5+.922*(.33*pcBent(q0)+.31*pcBent(PS_ROT*q0*2.71+vec3f(8.1,1.3,4.7))));
}

// Streaks along the wind instead of the uniform weave: three bent octaves from 160 cycles, k times
// finer across the wind than along it, with a strength that varies by region (zero in places).
fn pcStreaks(n: vec3f,m: vec3f,k: f32,px: f32) -> f32 {
    let z = dot(m,PS_POLE);
    let q = (m+(k-1.)*z*PS_POLE)*160.;
    let s = psFade(160.*k,px)*pcBent(PC_RINV*q)+.7*psFade(370.*k,px)*pcBent(PS_ROT*q*2.31+vec3f(1.,4.,2.))
        +.49*psFade(830.*k,px)*pcBent(PS_ROT*PS_ROT*q*5.19+vec3f(6.,1.,3.));
    let amp = smoothstep(.4,.62,psFbm(n+vec3f(6.,2.,8.),6.,2,.5,px));
    return .5+amp*s/2.19;
}

// A wind: the globe point carried through two warps by gradient noise, the second fed by the first.
// Displacement gradients ~.5, so bands bend, curl and fold. strength scales both.
fn pcWind(n: vec3f,strength: f32) -> vec3f {
    let r1 = n*5.+vec3f(.3,.7,1.1);
    let w1 = vec3f(psGrad(r1),psGrad(r1+vec3f(13.,0.,0.)),psGrad(r1+vec3f(0.,17.,0.)));
    // Halved after the first chart render, where .15/.05 folded the deck like marbled paint.
    let s1 = n+.07*strength*w1;
    let r2 = s1*13.+vec3f(2.,5.,8.);
    let w2 = vec3f(psGrad(r2),psGrad(r2+vec3f(11.,3.,0.)),psGrad(r2+vec3f(0.,7.,19.)));
    return normalize(s1+.025*strength*w2);
}

// Worley F2-F1 (0 on a rim), in cell units.
fn pcWorley(p: vec3f,salt: u32) -> f32 {
    let i = floor(p);
    var f1 = 9.;
    var f2 = 9.;
    for(var x = -1; x<=1; x++){
        for(var y = -1; y<=1; y++){
            for(var z = -1; z<=1; z++){
                let c = i+vec3f(f32(x),f32(y),f32(z));
                let d = length(c+psHash3(c,salt).xyz-p);
                if(d<f1) { f2 = f1; f1 = d; } else if(d<f2) { f2 = d; }
            }
        }
    }
    return f2-f1;
}

// Cell modulation with mean 1: closed (bright cells, thin dark rims) where the deck is thick, open
// (dark cells, bright walls) where it is thin; 75- and 140-cycle cells blended by region.
// E[smoothstep(0,.3,F2-F1)] = .538 (measured), hence 1.26 and 1.14.
fn pcCells(n: vec3f,body: f32,px: f32) -> f32 {
    let sz = smoothstep(.35,.65,psFbm(n+vec3f(2.,8.,5.),3.,2,.5,px));
    let f = mix(75.,140.,sz);
    let fade = psFade(f,px);
    if(fade<=0.) { return 1.; }
    let p = PC_RINV*n;
    let d = mix(pcWorley(p*75.,0x2c1b3au),pcWorley(p*140.+3.7,0x51d7e3u),sz);
    let s = smoothstep(0.,.3,d);
    let closed = (.4+1.6*s)/1.26;
    let open = (.4+1.6*(1.-s))/1.14;
    return mix(1.,mix(open,closed,smoothstep(.15,.5,body)),fade);
}

// Soft's layer around a body: x opacity, y top light, z ground shadow. tex is the streak texture.
fn pcLayer(g: PsGlobe,c: f32,c1: f32,cs: f32,tex: f32,cells: f32) -> vec3f {
    let body = c*c;
    let thin = 1.-smoothstep(.1,.7,body);
    let a = clamp(body*cells*(1.+3.6*thin*(tex-.5)),0.,1.);
    return vec3f(a,1.+(body-c1*c1),.35*cs*cs);
}

fn pcSt(g: PsGlobe) -> vec3f { return normalize(sunDir-dot(sunDir,g.n)*g.n+vec3f(1.e-6)); }

fn pcCalm(g: PsGlobe) -> vec3f {
    let c = pcBody(g,g.n,2.35);
    return pcLayer(g,c,pcCoarse(normalize(g.n+.004*pcSt(g)),2.35),pcCoarse(psSunward(g.n,.002),2.35),pcStreaks(g.n,g.n,2.5,g.px),1.);
}

fn pcFlow(g: PsGlobe) -> vec3f {
    let m = pcWind(g.n,1.);
    let c = pcBody(g,m,3.);
    let c1 = pcCoarse(pcWind(normalize(g.n+.004*pcSt(g)),1.),3.);
    let cs = pcCoarse(pcWind(psSunward(g.n,.002),1.),3.);
    return pcLayer(g,c,c1,cs,pcStreaks(g.n,m,4.,g.px),1.);
}

fn pcCellular(g: PsGlobe) -> vec3f {
    let c = pcBody(g,g.n,2.35);
    let cells = pcCells(g.n,c*c,g.px);
    return pcLayer(g,c,pcCoarse(normalize(g.n+.004*pcSt(g)),2.35),pcCoarse(psSunward(g.n,.002),2.35),
        .5+.4*(pcStreaks(g.n,g.n,2.5,g.px)-.5),cells);
}

// Types by region: the wind's strength varies (bands where it is strong), cells over the sea, and
// popcorn convection over land that stops at coasts, valley floors and snow (as over the rivers in
// the ISS view of the Congo basin), so alpine's lights and ranges stay clear.
fn pcMix(g: PsGlobe,l: f32,land: f32,alps: vec3f) -> vec3f {
    let wind = smoothstep(.45,.62,psFbm(g.n+vec3f(3.,3.,9.),2.5,2,.5,g.px));
    let m = pcWind(g.n,wind);
    let k = mix(2.35,3.,wind);
    let c = pcBody(g,m,k);
    let sea = (1.-land)*smoothstep(.4,.6,psFbm(g.n+vec3f(9.,1.,4.),4.,2,.5,g.px));
    let cells = mix(1.,pcCells(g.n,c*c,g.px),sea);
    let st = pcSt(g);
    var cl = pcLayer(g,c,pcCoarse(pcWind(normalize(g.n+.004*st),wind),k),pcCoarse(pcWind(psSunward(g.n,.002),wind),k),
        pcStreaks(g.n,m,mix(2.5,4.,wind),g.px),cells);
    let lanes = (1.-exp2(-pow((l-PR_SEA)/.02,2.)))*(1.-alps.y)*(1.-alps.x);
    let warm = land*lanes*smoothstep(.45,.6,psFbm(g.n+vec3f(1.,6.,2.),6.,2,.5,g.px));
    let pf = psFade(260.,g.px);
    // Two bent octaves in units of their std (.1909 x 1.166); the top ~15% are the cumulus tops.
    let zp = (pcBent(PS_ROT*g.n*260.)+.6*psFade(540.,g.px)*pcBent(PC_RINV*g.n*540.+3.))/.2226;
    let pop = smoothstep(.9,1.7,zp);
    let popA = .45*warm*mix(.12,pop,pf);
    cl.x = 1.-(1.-cl.x)*(1.-popA);
    return cl;
}

// Alpine's ground, snow and lights under a given cloud layer (x opacity, y light, z shadow).
fn pcAlpine(g: PsGlobe,cl: vec3f,l: f32,land: f32,alps: vec3f) -> vec3f {
    var terrain = vec3f(0.);
    if(g.limb>0.){
        terrain = mix(prGround(g,l,land,alps,.85,1.)*(1.-cl.z),PS_BRIGHT*cl.y,cl.x)*g.day;
        if(cityLights) {
            terrain *= PS_CITY;
            terrain += prLights(g,prSettle(g,l,land,alps),cl.x,1.);
        }
    }
    return prFinish(g,terrain,prSoftAir());
}

fn variantCalm(g: PsGlobe) -> vec3f {
    if(g.limb<=0.) { return pcAlpine(g,vec3f(0.),0.,0.,vec3f(0.)); }
    let l = prLand(g.n,g.px);
    return pcAlpine(g,pcCalm(g),l,prLandMask(l,g.px),prAlps(g.n,l,g.px));
}
fn variantFlow(g: PsGlobe) -> vec3f {
    if(g.limb<=0.) { return pcAlpine(g,vec3f(0.),0.,0.,vec3f(0.)); }
    let l = prLand(g.n,g.px);
    return pcAlpine(g,pcFlow(g),l,prLandMask(l,g.px),pcAlps(g.n,l,g.px));
}
fn variantCells(g: PsGlobe) -> vec3f {
    if(g.limb<=0.) { return pcAlpine(g,vec3f(0.),0.,0.,vec3f(0.)); }
    let l = prLand(g.n,g.px);
    return pcAlpine(g,pcCellular(g),l,prLandMask(l,g.px),pcAlps(g.n,l,g.px));
}
fn variantMix(g: PsGlobe) -> vec3f {
    if(g.limb<=0.) { return pcAlpine(g,vec3f(0.),0.,0.,vec3f(0.)); }
    let l = prLand(g.n,g.px);
    let land = prLandMask(l,g.px);
    let alps = prAlps(g.n,l,g.px);
    return pcAlpine(g,pcMix(g,l,land,alps),l,land,alps);
}
fn diagCalm(g: PsGlobe) -> vec3f { return pdGrey(g,pcCalm(g).x); }
fn diagFlow(g: PsGlobe) -> vec3f { return pdGrey(g,pcFlow(g).x); }
fn diagCells(g: PsGlobe) -> vec3f { return pdGrey(g,pcCellular(g).x); }
fn diagMix(g: PsGlobe) -> vec3f {
    let l = prLand(g.n,g.px);
    let land = prLandMask(l,g.px);
    return pdGrey(g,pcMix(g,l,land,prAlps(g.n,l,g.px)).x);
}

// The chart view, for measuring the cloud as a satellite sees it: the screen becomes a flat
// patch .6 globe radii wide, looking straight down at the ground under screen (-.5,.3) at 10.25 s,
// with the same footprint per pixel as the film's 2400 frame there (px = .6/width). No
// foreshortening, so a lattice shows as peaks on two perpendicular axes of the spectrum.
const PC_CHART_N = vec3f(-.2485,.9134,.3225);
fn pcChartGlobe(ray: vec3f) -> PsGlobe {
    let f = dot(ray,forwardAxis);
    let uv = vec2f(dot(ray,rightAxis)/(f*extent.x),dot(ray,upAxis)/(f*extent.y));
    let e1 = normalize(cross(PC_CHART_N,vec3f(0.,0.,1.)));
    let e2 = cross(PC_CHART_N,e1);
    let n = normalize(PC_CHART_N+.3*(uv.x*e1+uv.y*(extent.y/extent.x)*e2));
    let px = .6/dims.x;
    return PsGlobe(ray,n,1.,1.,.00135,.83,1.,px/1.6,px,px,1.);
}

// Round 5 finding: the grid the owner saw is mostly alpine's snow, not its cloud. prAlps' crest is
// 1 - smoothstep(0,.3,|psGrad|), and gradient noise is exactly 0 at every lattice node, so every node
// of the dominant 70-cycle octave is a snow peak: a cubic lattice of peaks with round holes between,
// barely moved by its .05-cell warp. pcAlps is prAlps unchanged except that the crests are taken on
// pcBent's bent lattice, so the snow keeps its octaves, thresholds and amount.
fn pcAlps(n: vec3f,l: f32,px: f32) -> vec3f {
    let inland = smoothstep(PR_SEA+.008,PR_SEA+.04,l);
    let belt = inland*smoothstep(.58,.67,psFbm(n+vec3f(5.1,.3,2.2),7.,3,.5,px));
    if(belt<=.001) { return vec3f(0.); }
    let w = vec3f(lsNoise(n*37.+1.3),lsNoise(n*37.+6.1),lsNoise(n*37.+2.9))-.5;
    var q = (n+.004*w)*70.;
    var f = 70.;
    var e = 0.;
    var total = 0.;
    var a = 1.;
    var prev = 1.;
    for(var i = 0; i<5; i++){
        var r = .5;
        if(psFade(f,px)>0.) { r = mix(.5,1.-smoothstep(0.,.3,abs(pcBent(q))),psFade(f,px)); }
        e += a*r*(.3+.7*prev);
        total += a;
        prev = r;
        a *= .55;
        f *= 2.1;
        q = PS_ROT*q*2.1+vec3f(2.3,5.1,.9);
    }
    e /= total;
    let rag = psFbm(n+vec3f(.4,2.2,6.),40.,4,.6,px);
    let cover = smoothstep(.4,.6,belt*(.6+.6*rag));
    return vec3f(cover*smoothstep(.2,.62,e),cover*(1.-smoothstep(.2,.4,e)),belt);
}

// Calm's cloud over alpine with the snow lattice bent too: both sources of the grid removed.
fn variantClean(g: PsGlobe) -> vec3f {
    if(g.limb<=0.) { return pcAlpine(g,vec3f(0.),0.,0.,vec3f(0.)); }
    let l = prLand(g.n,g.px);
    return pcAlpine(g,pcCalm(g),l,prLandMask(l,g.px),pcAlps(g.n,l,g.px));
}
fn diagSnowAlpine(g: PsGlobe) -> vec3f { let l = prLand(g.n,g.px); return pdGrey(g,prAlps(g.n,l,g.px).x); }
fn diagSnowBent(g: PsGlobe) -> vec3f { let l = prLand(g.n,g.px); return pdGrey(g,pcAlps(g.n,l,g.px).x); }

// ---------------------------------------------------------------- round 6: moonlit, grid-free (the owner's default)
// pcBody with both threshold edges lowered by .019: the bent body made 18% less cloud than psCloud
// (top-down chart, cloud-calm against cloud-alpine); on the body's Gaussian model this one shift returns it.
fn pmBody(g: PsGlobe,m: vec3f,k: f32) -> f32 {
    let z = dot(m,PS_POLE);
    let q0 = (m+(k-1.)*z*PS_POLE)*23.;
    let a = pcBent(q0);
    let b = psFade(62.,g.px)*pcBent(PS_ROT*q0*2.71+vec3f(8.1,1.3,4.7));
    let c = psFade(140.,g.px)*pcBent(PS_ROT*PS_ROT*q0*6.13+vec3f(3.4,6.6,.9));
    let d = psFade(417.,g.px)*pcBent(PC_RINV*q0*18.13+vec3f(5.5,2.2,7.3));
    let detail = smoothstep(0.,.038,g.limb);
    return smoothstep(.321,.741,.5+.922*(.33*a+.31*b+detail*(.22*c+.14*d)));
}
fn pmCoarse(m: vec3f,k: f32) -> f32 {
    let z = dot(m,PS_POLE);
    let q0 = (m+(k-1.)*z*PS_POLE)*23.;
    return smoothstep(.321,.741,.5+.922*(.33*pcBent(q0)+.31*pcBent(PS_ROT*q0*2.71+vec3f(8.1,1.3,4.7))));
}

// Moonlit's cloud (wisp strength 5, as prSoft(g,5.)) rebuilt on clean's bent lattices, with streaks
// along the wind in place of the uniform weave. x opacity, y top light, z ground shadow.
fn pmCloud(g: PsGlobe) -> vec3f {
    let c = pmBody(g,g.n,2.35);
    let body = c*c;
    let thin = 1.-smoothstep(.1,.7,body);
    let a = clamp(body*(1.+5.*thin*(pcStreaks(g.n,g.n,2.5,g.px)-.5)),0.,1.);
    let c1 = pmCoarse(normalize(g.n+.004*pcSt(g)),2.35);
    let cs = pmCoarse(psSunward(g.n,.002),2.35);
    return vec3f(a,1.+(body-c1*c1),.35*cs*cs);
}

// variantMoonlit line for line, with two changes: the cloud is pmCloud and the snow is pcAlps. The lights
// still take moonlit's own valley field (prAlps), so the light web is exactly moonlit's.
fn variantMoonlitClean(g: PsGlobe) -> vec3f {
    var terrain = vec3f(0.);
    if(g.limb>0.){
        let cl = pmCloud(g);
        let a = .8*cl.x;
        let l = prLand(g.n,g.px);
        let land = prLandMask(l,g.px);
        let alps = pcAlps(g.n,l,g.px);
        let shelf = smoothstep(PR_SEA-.04,PR_SEA,l)*(1.-land);
        let tex = psFbm(g.n+vec3f(4.,4.,1.),30.,6,.55,g.px);
        let sea = mix(vec3f(.0012,.0028,.0055),vec3f(.003,.010,.013),shelf);
        var ground = mix(sea,vec3f(.007,.010,.013)*(.8+.4*tex),land);
        ground = mix(ground,vec3f(.084,.10,.133),alps.x);
        terrain = mix(ground*(1.-cl.z),vec3f(.077,.092,.119)*cl.y,a)*g.day;
        terrain += prLights(g,prSettle(g,l,land,prAlps(g.n,l,g.px)),a,1.4);
    }
    let s = prSoftAir();
    return prFinish(g,terrain,PrAir(.35*s.haze*vec3f(.8,.95,1.2),.3*s.halo,.12*s.line,1.));
}
fn diagMoonCloud(g: PsGlobe) -> vec3f { return pdGrey(g,.8*pmCloud(g).x); }
fn diagMoonCloudOld(g: PsGlobe) -> vec3f { return pdGrey(g,.8*prSoft(g,5.).x); }

// The shot and ray tracer share a body-fixed frame. Pin the prime meridian
// to a hull direction, never the moving camera. Columns are east, up and
// downrange. The second reference handles a nadir along the first.
fn psOrbitFrame() -> mat3x3f {
    let up = normalize(-planetAxis);
    var meridian = vec3f(.750,-.560,.351);
    if abs(dot(up,meridian))>.99 { meridian = vec3f(0.,0.,1.); }
    let east = normalize(cross(up,meridian));
    return mat3x3f(east,up,cross(east,up));
}

fn psEarth(g:PsGlobe, light:vec3f, night:f32) -> vec3f {
    return psEarthView(g,light,night,false);
}

fn psEarthView(g:PsGlobe, light:vec3f, night:f32, marine:bool) -> vec3f {
    // Set the suborbital latitude once for the entire sequence. The bridge,
    // exterior and chart all pass over the same inhabited coast.
    let a = -.054;
    let latitude = mat3x3f(1.,0.,0., 0.,cos(a),sin(a), 0.,-sin(a),cos(a));
    let frameToBody = latitude*transpose(psOrbitFrame());
    let ray = frameToBody*g.ray;
    let origin = latitude[1]*(6371./g.radius);
    // Chart views are orthographic samples of the same terrain around the
    // sub-orbital point. Do not project a second perspective camera on top.
    if planetChart>0. {
        let f = dot(g.ray,forwardAxis);
        let here = .3*vec2f(dot(g.ray,rightAxis),dot(g.ray,upAxis))/(f*extent.x);
        let n = latitude*normalize(vec3f(-here.x,1.,here.y+.16));
        if marine { return planetMarine(n*6791.,-n,light,g.px*6371./420.,night,vec3f(0.),false); }
        return planetEarth(n*6791.,-n,light,g.px*6371./420.,night,vec3f(0.));
    }
    var space = vec3f(0.);
    if g.limb<g.pixel*1.6 {
        // Preserve the film's stellar reveal. Daylight exposure loses the
        // distant stars, and the night camera suppresses the old teal floor.
        let adapt = smoothstep(13.2,15.8,instant);
        space = lsDeep(g.ray,g.pixel)*night*mix(.32,1.,adapt);
        // At the moonlit exposure a sparse foreground survives above the
        // limb. The end-of-burn catalogue takes over with the Milky Way.
        let latitude = length(g.ray.xz);
        if night>0. && latitude>.025 && adapt<1. {
            let uv = vec2f(atan2(g.ray.x,g.ray.z),asin(clamp(g.ray.y,-1.,1.)))*.159155+.5;
            space += (1.-adapt)*lsStars(uv,latitude,713.,.104,.062,g.pixel);
        }
    }
    if marine {
        let gain = mix(.63,1.,smoothstep(13.2,15.8,instant));
        return planetMarine(origin,ray,light,1.6*g.pixel,night,space*gain,psResolveTops);
    }
    return planetEarth(origin,ray,light,1.6*g.pixel,night,space);
}

fn issNight(g:PsGlobe) -> vec3f {
    return psEarth(g,normalize(vec3f(-.54,.62,.57)),1.);
}
fn issTerminator(g:PsGlobe) -> vec3f {
    return psEarth(g,normalize(vec3f(-.073,-.303,.950)),0.);
}
fn issSunglint(g:PsGlobe) -> vec3f {
    return psEarth(g,normalize(vec3f(.18,.55,.816)),0.);
}
fn issNightAstra2(g:PsGlobe) -> vec3f {
    return psEarthView(g,normalize(vec3f(-.54,.62,.57)),1.,true);
}
fn issSunglintAstra2(g:PsGlobe) -> vec3f {
    return psEarthView(g,normalize(vec3f(.18,.55,.816)),0.,true);
}
fn issNightSunglint(g:PsGlobe) -> vec3f {
    // Match the Sunglint meridian and incidence, including in the chart
    // and the moving cockpit, without changing the earlier sky handlers.
    let light = normalize(vec3f(.18,.55,.816));
    let a = -.054;
    let latitude = mat3x3f(1.,0.,0., 0.,cos(a),sin(a), 0.,-sin(a),cos(a));
    if planetChart>0. {
        let f = dot(g.ray,forwardAxis);
        let here = .3*vec2f(dot(g.ray,rightAxis),dot(g.ray,upAxis))/(f*extent.x);
        let n = latitude*normalize(vec3f(-here.x,1.,here.y+.16));
        return planetMoonCoast(n*6791.,-n,light,g.px*6371./420.,vec3f(0.),false);
    }
    var space = vec3f(0.);
    if g.limb<g.pixel*1.6 {
        let adapt = smoothstep(13.2,15.8,instant);
        space = lsDeep(g.ray,g.pixel)*mix(.32,1.,adapt);
        let lat = length(g.ray.xz);
        if lat>.025 && adapt<1. {
            let uv = vec2f(atan2(g.ray.x,g.ray.z),asin(clamp(g.ray.y,-1.,1.)))*.159155+.5;
            space += (1.-adapt)*lsStars(uv,lat,713.,.104,.062,g.pixel);
        }
        space *= mix(.63,1.,adapt);
    }
    let ray = latitude*transpose(psOrbitFrame())*g.ray;
    return planetMoonCoast(latitude[1]*(6371./g.radius),ray,light,1.6*g.pixel,space,psResolveTops);
}
fn cassiniRingedV3(g:PsGlobe) -> vec3f {
    let q = transpose(psOrbitFrame())*g.ray;
    let pole = normalize(vec3f(0.,.0035,1.));
    let ray = vec3f(-q.x,0.,0.)+pole*q.y+vec3f(0.,pole.z,-pole.y)*q.z;
    // The footprint steers the storm's shear advection. Keep a .90 pixel
    // cone on its eight strata. Changing the multiply in the shared sky
    // loop can move a channel in the approved plates by one code value.
    let cone = g.pixel*select(1.,.90/.46,psResolveTops);
    return planetMarbled(pole/g.radius,ray,normalize(vec3f(-.93,.17,.17)),1.6*cone);
}
fn cassiniOutbreak(g:PsGlobe) -> vec3f {
    return psCassini(g,true);
}
fn cassiniRinged(g:PsGlobe) -> vec3f {
    return psCassini(g,false);
}
fn psCassini(g:PsGlobe, outbreak:bool) -> vec3f {
    let q = transpose(psOrbitFrame())*g.ray;
    // View just above the equator. Solar elevation deliberately differs
    // from the observer's so the ring shadow is distinct from the rings.
    let pole = normalize(vec3f(0.,.0035,1.));
    let ray = vec3f(-q.x,0.,0.)+pole*q.y+vec3f(0.,pole.z,-pole.y)*q.z;
    return giantDisk(pole/g.radius,ray,normalize(vec3f(-.93,.17,.17)),1.6*g.pixel,vec3f(0.),outbreak);
}

fn issNightHelium(g:PsGlobe) -> vec3f {
    let light = normalize(vec3f(-.54,.62,.57));
    let night = 1.;
    let a = -.054;
    let latitude = mat3x3f(1.,0.,0., 0.,cos(a),sin(a), 0.,-sin(a),cos(a));
    let frameToBody = latitude*transpose(psOrbitFrame());
    let ray = frameToBody*g.ray;
    let origin = latitude[1]*(6371./g.radius);
    if planetChart>0. {
        let f = dot(g.ray,forwardAxis);
        let here = .3*vec2f(dot(g.ray,rightAxis),dot(g.ray,upAxis))/(f*extent.x);
        let n = latitude*normalize(vec3f(-here.x,1.,here.y+.16));
        return phEarth(n*6791.,-n,light,g.px*6371./420.,night,vec3f(0.));
    }
    var space = vec3f(0.);
    if g.limb<g.pixel*1.6 {
        let adapt = smoothstep(13.2,15.8,instant);
        // Velvety obsidian deep space so the sapphire limb and razor airglow dominate.
        space = lsDeep(g.ray,g.pixel)*night*mix(.18,1.,adapt);
        let lat = length(g.ray.xz);
        if night>0. && lat>.025 && adapt<1. {
            let uv = vec2f(atan2(g.ray.x,g.ray.z),asin(clamp(g.ray.y,-1.,1.)))*.159155+.5;
            space += (1.-adapt)*.58*lsStars(uv,lat,713.,.095,.056,g.pixel);
        }
    }
    return phEarth(origin,ray,light,1.6*g.pixel,night,space);
}
