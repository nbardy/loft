// Unit distance to the planet center. All radiances are scene linear.

// Avalanche integer lattice addresses before converting to f32. A dot
// product with small strides repeats planes in the finer octaves.
fn lsHash(seed: vec4u) -> vec4f {
    var v = seed;
    v^=v>>vec4u(16u);
    v*=0x7feb352du;
    v^=v>>vec4u(15u);
    v*=0x846ca68bu;
    v^=v>>vec4u(16u);
    return vec4f(v>>vec4u(8u))*(1./16777216.);
}
fn lsNoise(p: vec3f) -> f32 {
    var f: vec3f = fract(p);
    f=f*f*(3.-2.*f);
    let i = vec3u(vec3i(floor(p)));
    let y = 0x9e3779b9u;
    let z = 0x85ebca6bu;
    let v = i.x+i.y*y+i.z*z+vec4u(0u,1u,y,y+1u);
    let s = mix(lsHash(v),lsHash(v+z),f.z);
    return mix(mix(s.x,s.y,f.x),mix(s.z,s.w,f.x),f.y);
}

// Each point stays within a padded cell, including across longitude zero.
// Its angular area is conserved as the image footprint widens.
fn lsStars(uv: vec2f,latitude: f32,cells: f32,density: f32,radius: f32,pixel: f32) -> vec3f {
    let p = uv*cells;
    var id: vec2f = floor(p);
    id.x=id.x-cells*floor(id.x/cells);
    let seed = u32(id.x)+u32(id.y)*u32(cells)+u32(cells)*0x9e3779b9u;
    let rnd = lsHash(seed+vec4u(0u,0x74ba26a3u,0xe290db69u,0x50b7162du));
    let chance = density*latitude;
    if(rnd.z>=chance) { return vec3f(0.); }
    let peak = 1.-rnd.z/chance;
    let q = (fract(p)-(.19+.62*rnd.xy))*vec2f(latitude,1.);
    let d2 = dot(q,q);
    let r = radius*(.56+.44*peak);
    let fp = pixel*cells*.159155;
    let variance = r*r+fp*fp;
    let disc = exp2(-d2/variance)+.05*exp2(-d2/(variance*5.));
    let edge = 1.-smoothstep(.135,.19,length(q)/latitude);
    let tint = mix(vec3f(1.,.58,.27),vec3f(.54,.81,1.),rnd.w);
    return tint*(edge*disc*(r*r/variance)*(.08+.92*peak*peak*peak));
}

// ---- Stars study. Everything from here to `fn district` replaces lsDeep. ----
// Each variant is one handler `fn sky<Name>(ray,pixel)`, bracketed by
// `// variant NAME` and `// end NAME` so study.cjs can hash it alone.
// lsDeep dispatches on Lens row 11 (written by study.cjs only).

// dispatch
// Study-only instruments in Lens row 11 (y, z, w), all zero in the film:
// |y| >= 1 zooms the sky by |y| about the pixel (z, w), which moves to the frame
// centre: the camera ray is re-aimed in the image plane and the footprint
// shrinks by the same factor, so this is a narrower lens, not an upscaled crop.
// y < 0 makes the dust handlers return .05 x their transmittance instead.
// y <= -10 (round 5) renders term -y-10 of the starlight band alone (1 glow, 2 glow through dust,
// 3 scattered light, 4 the glow's front-layer share), unzoomed.
var<private> probe: bool;
var<private> term: u32;
var<private> zoomAnchor: vec2f;
var<private> zoomFactor: f32;
fn lsDeep(seen: vec3f,footprint: f32) -> vec3f {
    zoomFactor = 1.;
    // The film path passes the camera's own ray through untouched. Note: since
    // reveal2 (round 2) the larger shader makes the Metal compiler round
    // skyOriginal differently in a few pixels (9 of 624000 at 16.5 s, by one
    // 8-bit code); round 1's shader and an unreachable switch both match
    // fitted-native exactly, so it is codegen, not a change to the maths.
    if(Lens[11].y==0.) { return skyOf(seen,footprint); }
    let y = Lens[11].y;
    term = select(0u,u32(-y-10.),y<=-10.);
    probe = y<0. && y>-10.;
    let zoom = select(max(1.,abs(y)),1.,y<=-10.);
    let anchor = (Lens[11].zw/dims-.5)*vec2f(2.,-2.)*extent;
    zoomAnchor = anchor;
    zoomFactor = zoom;
    let q = vec2f(dot(seen,rightAxis),dot(seen,upAxis))/dot(seen,forwardAxis);
    let at = anchor+q/zoom;
    return skyOf(normalize(forwardAxis+rightAxis*at.x+upAxis*at.y),footprint/zoom);
}
fn skyOf(ray: vec3f,pixel: f32) -> vec3f {
    switch u32(Lens[11].x) {
        case 0u: { return skyOriginal(ray,pixel); }
        case 1u: { return skyReveal(ray,pixel); }
        case 2u: { return skyReveal2(ray,pixel); }
        case 3u: { return skyReveal2Bold(ray,pixel); }
        case 4u: { return skyBand(ray,pixel); }
        case 5u: { return skyCluster(ray,pixel); }
        case 6u: { return skyNursery(ray,pixel); }
        case 7u: { return skyDeep(ray,pixel); }
        case 8u: { return skyVeil(ray,pixel); }
        case 9u: { return skyRift(ray,pixel); }
        case 10u: { return skyLanesSmall(ray,pixel); }
        case 11u: { return skyLanesBold(ray,pixel); }
        case 12u: { return skyLanesLeast(ray,pixel); }
        case 13u: { return skyThreads(ray,pixel); }
        case 14u: { return skyChimneys(ray,pixel); }
        case 15u: { return skyNight(ray,pixel); }
        case 16u: { return skyNightLess(ray,pixel); }
        case 17u: { return skyNightMore(ray,pixel); }
        case 18u: { return skyNightRich(ray,pixel); }
        case 19u: { return skyStreamers(ray,pixel); }
        case 20u: { return skyStarlight(ray,pixel); }
        case 21u: { return skyStarlightRich(ray,pixel); }
        case 22u: { return skyStarlightGlare(ray,pixel); }
        case 23u: { return skyStarlightV3(ray,pixel); }
        case 24u: { return skyStarlightV4(ray,pixel); }
        // study.cjs refuses unknown names; an index that slips past it is loud magenta.
        default: { return vec3f(40.,0.,40.); }
    }
}
// end dispatch

const TAU = 6.2831853;
// Composition frame of the closing shot. The ship flies along +z and winks
// out at VANISH (pixel 880,96 of 1200x520 at 14.3 s). Its jet drew the
// great circle whose pole is JET_POLE; ALONG points from VANISH toward the
// lower-left corner, where the jet left the frame.
const VANISH = vec3f(.0190,-.0050,.9998);
const JET_POLE = vec3f(.2765,.9610,0.);
const ALONG = vec3f(.9608,-.2764,-.0196);
// Stellar counts: N(>F) ~ F^-ALPHA. 1.25 is between a disc population (1.0)
// and a uniform Euclidean one (1.5): each magnitude fainter is ~3.2x as many.
const ALPHA = 1.25;
// Where the eye rests once the ship is gone: below and left of the vanishing
// point, near the upper-right third of the frame (850,160 at 16.5 s). It sits
// past the right edge at 7.0 and 13.1 s, so a focal object stays out of those.
const FOCUS_L = .07;
const FOCUS_B = -.07;

// Longitude along the jet's circle (0 at VANISH, + toward lower left) and
// latitude off it (+ toward the upper left of the frame).
fn galactic(ray: vec3f) -> vec2f {
    return vec2f(atan2(dot(ray,ALONG),dot(ray,VANISH)),asin(clamp(dot(ray,JET_POLE),-1.,1.)));
}
fn sphere(l: f32,b: f32) -> vec3f {
    return normalize((VANISH*cos(l)+ALONG*sin(l))*cos(b)+JET_POLE*sin(b));
}
fn fbm(p: vec3f) -> f32 {
    return (.5*lsNoise(p)+.25*lsNoise(2.03*p+17.)+.125*lsNoise(4.07*p+31.)+.0625*lsNoise(8.13*p+47.))/.9375;
}
fn ridge(n: f32) -> f32 { return 1.-abs(2.*n-1.); }

// Blackbody colour at unit luminance, 3000 K (t=0) to 15000 K (t=1).
fn starTint(t: f32) -> vec3f {
    let k = clamp(t,0.,1.)*4.;
    var c: vec3f;
    if(k<1.) { c=mix(vec3f(1.,.38,.11),vec3f(1.,.60,.34),k); }
    else if(k<2.) { c=mix(vec3f(1.,.60,.34),vec3f(1.,.87,.77),k-1.); }
    else if(k<3.) { c=mix(vec3f(1.,.87,.77),vec3f(.78,.83,1.),k-2.); }
    else { c=mix(vec3f(.78,.83,1.),vec3f(.50,.62,1.),k-3.); }
    return c/dot(c,vec3f(.2126,.7152,.0722));
}

// One population of point stars. Fluxes are in micro radiance-steradians,
// drawn from a Pareto law between `faint` and `bright`. Stars sit anywhere in
// their cell; the 2x2 nearest cells cover every star within half a cell, so
// there is no padding lattice. Each disc integrates to its flux whatever the
// footprint (the lsStars idea), with sigma >= .53 px so the sampled sum does
// not ripple as the camera drifts. Occupancy is scaled by the cell's own
// latitude, so density per steradian is uniform and nothing changes at the
// lsDeep frame's poles or at longitude zero. `limit` fades stars fainter
// than it (0 shows all). `hot` biases colour toward blue-white.
struct Stars { cells: f32, occupancy: f32, bright: f32, faint: f32, hot: f32, limit: f32, halo: f32 }
fn stars(ray: vec3f,s: Stars,pixel: f32,salt: u32) -> vec3f {
    let p = vec3f(dot(ray,vec3f(-.7682,0.,.6402)),
                dot(ray,vec3f(-.1809,.9593,-.2170)),
                dot(ray,vec3f(.6141,.2825,.7369)));
    let lat = length(p.xz);
    if(lat<.05 || s.occupancy<=0.) { return vec3f(0.); }
    let shift = lsHash(vec4u(salt*0x9e3779b9u+vec4u(0u,1u,2u,3u))).xy*vec2f(s.cells,1.);
    let cell = TAU/s.cells;
    let P = vec2f(atan2(p.x,p.z),asin(clamp(p.y,-1.,1.)))/cell+shift;
    let base = floor(P-.5);
    let variance = .72*pixel*pixel+2.2e-8;
    let halo = variance+1.2e-5;
    let span = 1.-pow(s.faint/s.bright,ALPHA);
    var sum: vec3f = vec3f(0.);
    for(var j=0; j<2; j++){
        for(var i=0; i<2; i++){
            let id = base+vec2f(f32(i),f32(j));
            let wrap = id.x-s.cells*floor(id.x/s.cells);
            let seed = u32(wrap)+u32(id.y+s.cells)*u32(s.cells)+salt*0x632be5abu;
            let rnd = lsHash(seed+vec4u(0u,0x74ba26a3u,0xe290db69u,0x50b7162du));
            let chance = min(.97,s.occupancy)*cos((id.y+.5-shift.y)*cell);
            if(rnd.z<chance){
                let flux = s.faint*pow(1.-rnd.z/chance*span,-1./ALPHA);
                let o = P-id-rnd.xy;
                let d = o*vec2f(lat,1.)*cell;
                let r2 = dot(d,d);
                let window = 1.-smoothstep(.38,.5,max(abs(o.x),abs(o.y)));
                let seen = select(1.,smoothstep(.5*s.limit,s.limit,flux),s.limit>0.);
                let warm = fract(rnd.w*251.);
                let t = select(.62*rnd.w*rnd.w,.55+.45*rnd.w,warm<s.hot);
                let disc = exp(-r2/(2.*variance))/(TAU*variance)+s.halo*exp(-r2/(2.*halo))/(TAU*halo);
                sum+=mix(vec3f(1.),starTint(t),.8)*(flux*seen*window*disc/(1.+s.halo));
            }
        }
    }
    return 1.e-6*sum;
}
// A single named star with the same footprint.
fn star(ray: vec3f,at: vec3f,flux: f32,tint: vec3f,pixel: f32) -> vec3f {
    let d = ray-at;
    let r2 = dot(d,d);
    let variance = .72*pixel*pixel+2.2e-8;
    let halo = variance+1.6e-5;
    let disc = .93*exp(-r2/(2.*variance))/(TAU*variance)+.07*exp(-r2/(2.*halo))/(TAU*halo);
    return 1.e-6*flux*disc*tint;
}
// The foreground: a few brilliant stars and a few hundred bright ones. They are
// near, so dust in any variant lies behind them.
fn nearby(ray: vec3f,pixel: f32,limit: f32,clump: f32) -> vec3f {
    return stars(ray,Stars(60.,.32,19.,1.,.5,limit,.12),pixel,11u)
          +stars(ray,Stars(200.,.47*clump,1.,.1,.45,limit,.03),pixel,12u);
}
// The resolved background: ~2300 stars in frame at unit density, then the
// grain of the faintest (individually below the noise, they read as texture).
fn distant(ray: vec3f,pixel: f32,limit: f32,density: f32,grain: f32) -> vec3f {
    return stars(ray,Stars(560.,.5*density,.14,.025,.35,limit,0.),pixel,13u)
          +stars(ray,Stars(1600.,grain,.025,.005,.3,limit,0.),pixel,14u);
}
fn darkTeal(ray: vec3f) -> vec3f {
    return vec3f(.0037,.0074,.0088)*(.8+.4*fbm(ray*2.3+5.));
}

// variant original
fn skyOriginal(ray: vec3f,pixel: f32) -> vec3f {
    // A broad inclined dust layer. Independent rotated samples break up
    // the filaments without feeding their intensity back into position.
    let p = vec3f(dot(ray,vec3f(-.7682,0.,.6402)),
                dot(ray,vec3f(-.1809,.9593,-.2170)),
                dot(ray,vec3f(.6141,.2825,.7369)));
    let altitude = dot(ray,planetAxis);
    let lane = altitude+.14*dot(ray,vec3f(-.61,-.15,-.78))-.419;
    let column = exp2(-38.*lane*lane);
    let q = vec3f(p.x,2.*lane,p.z);
    let a = lsNoise(q*5.4+13.);
    let b = lsNoise(q.zxy*11.9+3.7);
    let c = lsNoise(p*38.3-5.1);
    let d = lsNoise(q.yzx*48.5+9.7);
    let e = lsNoise(p*181.7);
    let gas = .34*a+.26*b+.19*c+.13*d+.08*e;
    let mist = smoothstep(.32,.81,gas);
    let clumps = smoothstep(.53,.77,.55*gas+.28*d+.17*e);
    var sky: vec3f = vec3f(.0038,.0077,.0091)+vec3f(.0028,.0058,.0062)*a;
    sky+=vec3f(.008,.013,.013)*mist*(.47+2.8*column);
    sky+=vec3f(.008,.0047,.0018)*clumps*(.55+column);

    let latitude = length(p.xz);
    if(latitude>.025){
        let uv = vec2f(atan2(p.x,p.z),asin(clamp(p.y,-1.,1.)))*.159154943+.5;
        // Modulate the faint population's number density, not the positions
        // of the nearer stars. Keep clear gaps between the associations.
        let cluster = clumps*(.39+.61*mist);
        sky+=vec3f(.24,.137,.065)*lsStars(uv,latitude,2711.,.012+.69*cluster,.071,pixel);
        sky+=.28*lsStars(uv,latitude,1301.,.054+.28*cluster,.044,pixel);
        sky+=.60*lsStars(uv,latitude,463.,.079,.030,pixel);
    }
    return sky;
}
// end original

// The galactic band shared by `band` and `reveal`. Its midline runs just below
// the jet's line and passes the focus. `adapt` is 1 for the full sky; below 1
// the glow dims and stars fainter than the adapted limit fade.
fn milkyWay(ray: vec3f,pixel: f32,adapt: f32) -> vec3f {
    let g = galactic(ray);
    let b = g.y-(FOCUS_B+.03*(g.x-FOCUS_L))-.04*(fbm(vec3f(g.x*1.7,4.1,2.9))-.5);
    let side = .3+.7*exp(-abs(g.x-FOCUS_L)/.7);
    let disc = exp(-b*b/(2.*.075*.075))*side;
    let dl = g.x-FOCUS_L;
    let bulge = exp(-dl*dl/(2.*.12*.12)-b*b/(2.*.06*.06));
    let core = exp(-dl*dl/(2.*.035*.035)-b*b/(2.*.022*.022));
    // Three scales of light: the envelope, star clouds (~100 px) and a mottle
    // of ~15 px that keeps the glow from reading as smoke.
    let clouds = smoothstep(.28,.76,fbm(ray*6.+3.));
    let mottle = .45+1.1*fbm(ray*42.+7.);
    // Dust at three scales: a soft rift along the band, clouds of it, and wisps.
    let rift = exp(-pow((b-.016-.03*(fbm(ray*4.)-.45))/.024,2.))*smoothstep(.3,.6,fbm(ray*9.+5.));
    let clump = smoothstep(.52,.74,fbm(ray*8.+vec3f(5.,1.,9.)));
    let wisps = smoothstep(.58,.8,fbm(ray*31.+2.))*smoothstep(.4,.6,fbm(ray*5.+2.));
    let tau = exp(-b*b/(2.*.1*.1))*(2.6*rift+1.2*clump+.9*wisps);
    // Dust reddens what it does not hide.
    let through = exp(-tau*vec3f(.8,1.,1.25));
    let glow = (vec3f(.50,.82,.92)*.019*disc*(.3+1.3*clouds)
               +vec3f(1.,.86,.66)*(.07*bulge*(.5+.9*clouds)+.13*core))*mottle;
    let limit = mix(.1,.0,adapt);
    let far = distant(ray,pixel,limit,.7+16.*disc*clouds+6.*bulge,min(.95,(1.6*disc+bulge)*(.25+clouds)));
    let near = nearby(ray,pixel,limit,1.+.8*disc);
    return darkTeal(ray)+(mix(.35,1.,adapt)*glow+far)*through+near;
}

// variant band
fn skyBand(ray: vec3f,pixel: f32) -> vec3f {
    return milkyWay(ray,pixel,1.);
}
// end band

// variant cluster
fn skyCluster(ray: vec3f,pixel: f32) -> vec3f {
    // A globular cluster at the focus, King profile with core .007 rad and
    // tidal radius .14 rad: a small unresolved core, giants resolving outward.
    // A loose blue open cluster balances it at lower left.
    let r = length(ray-sphere(FOCUS_L,FOCUS_B));
    let edge = 1./sqrt(1.+400.);
    let king = pow(max(0.,1./sqrt(1.+r*r/(.0095*.0095))-edge),2.)/pow(1.-edge,2.);
    var sky: vec3f = darkTeal(ray)+vec3f(.0015,.003,.0035)*smoothstep(.4,.8,fbm(ray*3.+8.));
    sky+=vec3f(1.,.86,.66)*(.08*king+.012*sqrt(king));
    sky+=stars(ray,Stars(700.,80.*king,2.,.06,.35,0.,.03),pixel,21u);
    sky+=stars(ray,Stars(1500.,40.*king,.06,.015,.25,0.,0.),pixel,22u);
    let open = length(ray-sphere(.5,-.02));
    sky+=stars(ray,Stars(400.,.9*exp(-open*open/(2.*.035*.035)),2.5,.12,.95,0.,.06),pixel,23u);
    let clump = exp(2.2*(fbm(ray*3.1+2.)-.47));
    return sky+nearby(ray,pixel,0.,clump)+distant(ray,pixel,0.,.8*clump,.1*clump);
}
// end cluster

// variant nursery
// Dark pillars standing on the cavity wall, pointing at the stars: an angular
// noise picks a few fingers, narrowing from the wall to a ragged tip.
fn pillars(r: f32,around: vec3f,ray: vec3f,R: f32) -> f32 {
    let tip = R*(.55+.2*lsNoise(around*7.));
    let th = mix(.72,.6,saturate((r-tip)/(R-tip)));
    let finger = smoothstep(th-.03,th+.03,lsNoise(around*1.8+4.)+.1*(fbm(ray*30.)-.5));
    return finger*smoothstep(tip-.008,tip+.01,r)*(1.-smoothstep(R*1.05,R*1.35,r));
}
fn skyNursery(ray: vec3f,pixel: f32) -> vec3f {
    // Gas lit from inside by a knot of hot stars at the focus. They have blown
    // a ragged cavity: teal light inside, a gold rim where it meets the wall,
    // dust outside that hides and reddens the stars behind it, and pillars
    // seen in silhouette against the glow, lit only on the tips that face the
    // stars (the mask sampled .004 rad nearer the centre, subtracted).
    // Centred right of the focus so the bubble stays past the frame edge at
    // 7.0 and 13.1 s.
    let center = sphere(0.,-.1);
    let e1 = normalize(cross(JET_POLE,center));
    let e2 = cross(center,e1);
    let x = vec2f(dot(ray,e1),dot(ray,e2));
    let r = length(x);
    let around = vec3f(x/max(r,1.e-4),0.);
    let R = .1*(1.+.8*(fbm(around*2.+ray*1.5+7.)-.47));
    let s = r/R;
    let w = vec3f(fbm(ray*6.+1.),fbm(ray*6.+9.),fbm(ray*6.+17.));
    let turb = .45+1.*fbm(ray*16.+2.2*(w-.45));
    let light = 1./(1.+r*r/(.08*.08));
    let inner = 1.-smoothstep(.5,1.05,s);
    let rim = exp(-pow((s-.97)/.2,2.))*(.3+1.4*fbm(ray*20.+9.));
    let glow = vec3f(.33,.9,.93)*.07*inner*turb*light
              +vec3f(1.,.78,.5)*.1*rim*turb*(.5+.5*light)*smoothstep(.3,.7,fbm(around*3.+ray*4.+5.))
              +vec3f(.45,.9,1.)*.03*exp(-r*r/(2.*.03*.03));
    let m0 = pillars(r,around,ray,R);
    let m1 = pillars(r-.004,around,ray,R);
    let tips = saturate(m0-m1);
    let outside = smoothstep(.95,1.25,s)*smoothstep(.3,.6,fbm(ray*6.+11.))*exp(-r*r/(2.*.3*.3));
    let tau = 3.*outside+4.*m0;
    let through = exp(-tau*vec3f(.8,1.,1.25));
    var sky: vec3f = (darkTeal(ray)+distant(ray,pixel,0.,1.3,.15))*through+glow*exp(-4.*m0);
    sky+=vec3f(1.,.86,.66)*.3*tips*light;
    sky+=stars(ray,Stars(300.,.95*exp(-r*r/(2.*.022*.022)),5.,.8,1.,0.,.1),pixel,31u);
    return sky+nearby(ray,pixel,0.,1.);
}
// end nursery

// variant deep
fn skyDeep(ray: vec3f,pixel: f32) -> vec3f {
    // No gas: a near-black floor, a power law of stars clustered by a
    // lognormal density, one brilliant blue-white star by the vanishing point
    // and three faint galaxies far behind.
    let clump = exp(3.4*(fbm(ray*3.1+2.)-.47));
    let fine = exp(2.4*(fbm(ray*9.+5.)-.47));
    var sky: vec3f = vec3f(.0034,.0066,.0080)+vec3f(.0006,.0012,.0014)*exp(-pow(dot(ray,JET_POLE)/.25,2.));
    sky+=nearby(ray,pixel,0.,clump)+distant(ray,pixel,0.,1.3*clump*fine,.3*clump*fine);
    let bright = sphere(.03,-.045);
    sky+=star(ray,bright,24.,vec3f(.80,.88,1.15),pixel);
    let c = 1.-dot(ray,bright);
    sky+=vec3f(.5,.75,1.)*(.03/(1.+c/1.2e-5)+.004/(1.+c/2.e-4));
    for(var k=0u; k<3u; k++){
        let h = lsHash(vec4u(k*0x9e3779b9u+vec4u(5u,6u,7u,8u)));
        let at = sphere(mix(-.3,.75,h.x),mix(-.2,.2,h.y));
        let a = normalize(cross(at,JET_POLE)*cos(h.z*TAU)+JET_POLE*sin(h.z*TAU));
        let d = ray-at;
        let u = dot(d,a);
        let v = length(d-u*a-dot(d,at)*at);
        let major = .004+.004*h.w;
        let w = .72*pixel*pixel;
        sky+=vec3f(1.,.82,.62)*2.5e-6*exp(-u*u/(2.*(major*major+w))-v*v/(2.*(.35*major*.35*major+w)))/(TAU*major*.35*major);
    }
    return sky;
}
// end deep

// variant veil
fn skyVeil(ray: vec3f,pixel: f32) -> vec3f {
    // Dust drawn along the jet's line by domain warping, lit by one bright
    // star at the focus: blue where it scatters, dark where it only hides the
    // stars behind it.
    let lamp = sphere(FOCUS_L,FOCUS_B);
    let q = vec3f(dot(ray,ALONG),3.*dot(ray,JET_POLE),dot(ray,VANISH))*5.;
    let w = vec3f(fbm(q*.8+1.),fbm(q*.8+7.),fbm(q*.8+13.));
    let q2 = q+2.4*(w-.45);
    let fibre = pow(ridge(fbm(q2*1.6)),4.)+.6*pow(ridge(fbm(q2*4.3+5.)),6.);
    let sheet = smoothstep(.3,.72,fbm(q2*.7+3.));
    let dust = sheet*(.3+1.4*fibre);
    let theta2 = 2.*(1.-dot(ray,lamp));
    let light = 1./(1.+theta2/(.11*.11));
    let tau = 1.1*dust;
    var sky: vec3f = darkTeal(ray)*exp(-.5*tau)+distant(ray,pixel,0.,1.2,.1)*exp(-tau);
    sky+=vec3f(.40,.76,1.)*.07*dust*light+vec3f(.3,.6,.7)*.003*sheet;
    sky+=star(ray,lamp,16.,vec3f(.78,.9,1.12),pixel)+vec3f(.45,.75,1.)*.004/(1.+theta2/4.e-5);
    return sky+nearby(ray,pixel,0.,1.);
}
// end veil

// variant reveal
fn skyReveal(ray: vec3f,pixel: f32) -> vec3f {
    // The band, adapting as the jet's glare clears: before 14.45 s only stars
    // brighter than .1 (about 300 in frame) and a third of the glow; by 16.6 s
    // every star and the full band. An explicit function of film time `instant`.
    return milkyWay(ray,pixel,smoothstep(14.45,16.6,instant));
}
// end reveal

// variant rift
fn skyRift(ray: vec3f,pixel: f32) -> vec3f {
    // A dense star cloud around the focus, cut by a dark river that runs on
    // along the jet's line. Optical depth falls off smoothly from its spine,
    // so its edges are soft and broken, faintly reddened and rimmed.
    let g = galactic(ray);
    let dl = g.x-FOCUS_L;
    let db = g.y-FOCUS_B;
    let cloud = exp(-dl*dl/(2.*.3*.3)-db*db/(2.*.13*.13))*(.4+.9*fbm(ray*5.))*(.55+.9*fbm(ray*40.+3.));
    let line = .01+.05*(fbm(vec3f(g.x*3.,0.,2.))-.45);
    let width = .022+.03*fbm(ray*4.+3.);
    let spine = exp(-pow((g.y-line)/width,2.));
    let tau = 4.*spine*(.45+.8*fbm(ray*10.+6.))+.8*smoothstep(.55,.8,fbm(ray*28.+1.))*spine
             +1.1*smoothstep(.58,.78,fbm(ray*7.+20.))*cloud;
    let through = exp(-tau*vec3f(.8,1.,1.25));
    let glow = vec3f(.55,.88,.95)*.045*cloud;
    let rim = vec3f(1.,.66,.45)*.022*cloud*spine*(1.-spine)*smoothstep(.4,.7,fbm(ray*16.));
    let far = distant(ray,pixel,0.,.6+8.*cloud,min(.95,1.4*cloud));
    return darkTeal(ray)+(glow+far)*through+rim+nearby(ray,pixel,0.,1.);
}
// end rift
// variant reveal2
// Round 2 of `reveal`. Until 13.2 s it returns the original sky unchanged (and
// costs nothing more); it crosses over under the jet's glare by 14.6 s, then
// adapts from 14.2 to 15.8 s and holds until the film's own fade (16.77 s).
fn reveal2Sky(ray: vec3f,pixel: f32,bold: f32) -> vec3f {
    if(instant<13.2) { return skyOriginal(ray,pixel); }
    let next = milkyWay2(ray,pixel,smoothstep(14.2,15.8,instant),bold);
    if(instant>=14.6) { return next; }
    return mix(skyOriginal(ray,pixel),next,smoothstep(13.2,14.6,instant));
}
fn skyReveal2(ray: vec3f,pixel: f32) -> vec3f {
    return reveal2Sky(ray,pixel,0.);
}
// Two- and three-octave fbm for the large shapes.
fn fbm2(p: vec3f) -> f32 { return .667*lsNoise(p)+.333*lsNoise(2.03*p+17.); }
fn fbm3(p: vec3f) -> f32 { return .5714*lsNoise(p)+.2857*lsNoise(2.03*p+17.)+.1429*lsNoise(4.07*p+31.); }
// Orange (t=0) through white to blue-white (t=1), unit luminance.
fn leanTint(t: f32) -> vec3f {
    let c = select(mix(vec3f(1.,.87,.77),vec3f(.55,.68,1.),2.*t-1.),mix(vec3f(1.,.45,.18),vec3f(1.,.87,.77),2.*t),t<.5);
    return c/dot(c,vec3f(.2126,.7152,.0722));
}
// `stars` with two savings. Sparse layers (`wide` false) look in one cell and
// keep stars .2 cell from its edges, which holds every disc (and halo) inside
// it; dense layers search the 2x2 nearest cells as before. The halo
// exponential is evaluated only for layers that have one.
fn leanStars(ray: vec3f,s: Stars,wide: bool,pixel: f32,salt: u32) -> vec3f {
    if(s.occupancy<=0.) { return vec3f(0.); }
    let p = vec3f(dot(ray,vec3f(-.7682,0.,.6402)),
                dot(ray,vec3f(-.1809,.9593,-.2170)),
                dot(ray,vec3f(.6141,.2825,.7369)));
    let lat = length(p.xz);
    if(lat<.05) { return vec3f(0.); }
    let shift = lsHash(vec4u(salt*0x9e3779b9u+vec4u(0u,1u,2u,3u))).xy*vec2f(s.cells,1.);
    let cell = TAU/s.cells;
    let P = vec2f(atan2(p.x,p.z),asin(clamp(p.y,-1.,1.)))/cell+shift;
    let base = select(floor(P),floor(P-.5),wide);
    let n = select(1,2,wide);
    let pad = select(.2,0.,wide);
    let spread = select(.6,1.,wide);
    let variance = .72*pixel*pixel+2.2e-8;
    let halo = variance+1.2e-5;
    let span = 1.-pow(s.faint/s.bright,ALPHA);
    var sum: vec3f = vec3f(0.);
    for(var j=0; j<n; j++){
        for(var i=0; i<n; i++){
            let id = base+vec2f(f32(i),f32(j));
            let wrap = id.x-s.cells*floor(id.x/s.cells);
            let seed = u32(wrap)+u32(id.y+s.cells)*u32(s.cells)+salt*0x632be5abu;
            let rnd = lsHash(seed+vec4u(0u,0x74ba26a3u,0xe290db69u,0x50b7162du));
            let chance = min(.97,s.occupancy)*cos((id.y+.5-shift.y)*cell);
            if(rnd.z<chance){
                let flux = s.faint*pow(1.-rnd.z/chance*span,-1./ALPHA);
                let seen = select(1.,smoothstep(.5*s.limit,s.limit,flux),s.limit>0.);
                if(seen>0.){
                    let o = P-id-(pad+spread*rnd.xy);
                    let d = o*vec2f(lat,1.)*cell;
                    let r2 = dot(d,d);
                    let window = select(1.,1.-smoothstep(.38,.5,max(abs(o.x),abs(o.y))),wide);
                    let t = select(.62*rnd.w*rnd.w,.55+.45*rnd.w,fract(rnd.w*251.)<s.hot);
                    var disc = exp(-r2/(2.*variance))/(TAU*variance);
                    if(s.halo>0.) { disc=(disc+s.halo*exp(-r2/(2.*halo))/(TAU*halo))/(1.+s.halo); }
                    sum+=mix(vec3f(1.),leanTint(t),.8)*(flux*seen*window*disc);
                }
            }
        }
    }
    return 1.e-6*sum;
}
// The richer band. Star clouds are made of resolved stars (a 1000-cell layer,
// Pareto .03 to 1.2, occupancy following the clouds) over a mottled glow; dust
// is a rift plus ridged lanes that branch (each finer octave of ridges is
// weighted by the coarser one, so branches grow off lanes) and filaments.
// The band is wider toward the lower left so the whole diagonal carries
// structure. The faint grain appears only inside thick clouds and the plain
// field's faint end is held at .04 where the band is thin: AV1 at CRF 42 kept
// that grain in some 64 px blocks and dropped it in others. `bold` 1 pushes
// light 1.7x, dust 1.45x and star counts 1.7x.
fn milkyWay2(ray: vec3f,pixel: f32,adapt: f32,bold: f32) -> vec3f {
    let light = 1.+.7*bold;
    let dusty = 1.+.45*bold;
    let count = 1.+.7*bold;
    let g = galactic(ray);
    let dl = g.x-FOCUS_L;
    let b = g.y-(FOCUS_B+.03*dl)-.04*(lsNoise(vec3f(g.x*1.7,4.1,2.9))-.5);
    let side = .45+.55*exp(-abs(dl)/.9);
    let width = .085+.03*saturate(dl/.6);
    let disc = exp(-b*b/(2.*width*width))*side;
    let reach = exp(-b*b/(2.*(width+.045)*(width+.045)))*side;
    let limit = mix(.12,0.,adapt);
    let clump = exp(1.6*(lsNoise(ray*3.1+2.)-.5));
    var sky: vec3f = vec3f(.0037,.0074,.0088);
    let near = leanStars(ray,Stars(60.,.32,19.,1.,.5,limit,.12),false,pixel,11u)
              +leanStars(ray,Stars(200.,.47*count*clump,1.,.1,.45,limit,0.),false,pixel,12u);
    var far: vec3f = leanStars(ray,Stars(560.,.5*count*(.7+.3*clump),.14,mix(.04,.022,saturate(2.*disc)),.35,limit,0.),true,pixel,13u);
    if(reach>.02){
        let bulge = exp(-dl*dl/(2.*.12*.12)-b*b/(2.*.06*.06));
        let core = exp(-dl*dl/(2.*.05*.05)-b*b/(2.*.026*.026));
        let clouds = smoothstep(.3,.75,fbm3(ray*6.+3.));
        let thick = saturate(1.6*disc*clouds+bulge);
        let warp = vec3f(lsNoise(ray*5.+1.),lsNoise(ray*5.+9.),0.);
        let path = b-.016-.03*(lsNoise(ray*4.)-.5);
        let rift = exp(-path*path/(.018*.018))*smoothstep(.3,.6,lsNoise(ray*9.+5.));
        // Ridges of two-octave fbm stretched 2.6x along the band, so lanes run
        // with it; each octave is swizzled so the value-noise lattice does not
        // draw boxes, and a single-octave ridge would.
        let frame = vec3f(dot(ray,ALONG),dot(ray,JET_POLE),dot(ray,VANISH));
        let q = frame*vec3f(7.,18.,7.)+1.5*warp;
        let r1 = ridge(fbm2(q));
        let r2 = ridge(fbm2(q.zxy*2.1+7.));
        let r3 = ridge(lsNoise(q.yzx*4.3+3.));
        let lanes = (pow(r1,5.)+.6*r1*pow(r2,8.)+.4*r1*r2*pow(r3,10.))*smoothstep(.45,.7,lsNoise(ray*4.+2.));
        // Filaments only where the band is thick enough to show them.
        var fibres = 0.;
        if(reach>.25){
            let f = (frame*vec3f(26.,60.,26.)).zxy+3.*warp;
            fibres=pow(ridge(fbm2(f)),10.)*smoothstep(.5,.75,lsNoise(ray*8.+3.));
        }
        let tau = reach*dusty*(3.*rift+2.*lanes+.8*fibres);
        let through = exp(-tau*vec3f(.8,1.,1.25));
        if(probe) { return .05*through; }
        let mottle = .5+lsNoise(ray*30.+7.);
        var knots = 0.;
        if(core>.01) { knots=core*(.4+1.1*fbm2(ray*45.)); }
        let glow = light*mottle*(vec3f(.45,.8,.88)*.022*disc*(.3+1.3*clouds)
                  +vec3f(1.,.86,.66)*(.08*bulge*(.5+.9*clouds)+.13*knots));
        // The grain uses 1300 cells: at 1800 its half cell (1.75 px at 1200 wide)
        // was near 3 sigma, the window clipped discs, and summed flux crawled.
        far+=leanStars(ray,Stars(1000.,min(.95,1.4*count*max(0.,thick-.02)),1.2,.03,.4,limit,0.),true,pixel,15u)
            +leanStars(ray,Stars(1300.,.9*smoothstep(.2,.55,thick),.03,.01,.3,limit,0.),true,pixel,16u);
        sky+=(mix(.3,1.,adapt)*glow+far)*through;
    } else {
        if(probe) { return vec3f(.05); }
        sky+=far;
    }
    return sky+near;
}
// end reveal2
// variant reveal2-bold
fn skyReveal2Bold(ray: vec3f,pixel: f32) -> vec3f {
    // reveal2 pushed: 1.7x light, 1.45x dust, 1.7x stars. Where too much begins.
    return reveal2Sky(ray,pixel,1.);
}
// end reveal2-bold

// ---- Round 3: continuum dust (shared by lanes-small, lanes-bold, lanes-least, threads, chimneys) ----
// The light and the stars are reveal2's; only the dust is new. It follows the
// causal three-scale idea of stdlib/materials/continuum.wgsl, carried over
// from slopes on a surface to extinction on the sky:
//   macro  three lanes placed along the band, always live: a centre that
//          wanders, a half width, breaks into clouds, a sharp edge facing the
//          band's midline and a soft edge facing out.
//   meso/  one displacement field D moves the lane edges, octave by octave
//   micro  (2.2x finer, amplitude x .623: a fractal edge of dimension ~1.4,
//          as measured for molecular cloud boundaries). An octave is drawn only
//          while its cells span two pixels or more; finer octaves are folded
//          into the edge width (an edge Phi(d/w) displaced by Gaussian noise
//          of variance s^2 averages to Phi(d/sqrt(w^2+s^2))), the way unresolved
//          slope variance folds into roughness. Octaves stop as soon as no edge
//          lies within the displacement they could still add.
//   Streaks (zero-mean in opacity), comet-shaped globules and their lit heads
//   live near the edges the macro scale placed; each is drawn when resolved
//   and replaced by its exact mean when not, so a zoom adds detail without
//   changing the average.
struct Dust { tau: f32, width: f32, second: f32, breaks: f32, reach: f32, shear: f32, across: f32, halo: f32, slant: f32, globules: f32, rims: f32 }
struct DustSample { through: vec3f, rim: f32 }

// 2D value noise from one four-lane hash (lsNoise is 3D and costs two).
fn dn(p: vec2f,salt: u32) -> f32 {
    let i = vec2u(vec2i(floor(p)));
    var f: vec2f = fract(p);
    f=f*f*(3.-2.*f);
    let h = lsHash(i.x+i.y*0x9e3779b9u+salt*0x632be5abu+vec4u(0u,1u,0x9e3779b9u,0x9e3779bau));
    return mix(mix(h.x,h.y,f.x),mix(h.z,h.w,f.x),f.y);
}
// Two independent 1D value noises from one hash.
fn dn1(x: f32,salt: u32) -> vec2f {
    let i = u32(i32(floor(x)));
    var f: f32 = fract(x);
    f=f*f*(3.-2.*f);
    let h = lsHash(vec4u(i,i+1u,i,i+1u)+salt*0x632be5abu+vec4u(0u,0u,0x51ed27u,0x51ed27u));
    return mix(h.xz,h.yw,f);
}
// Logistic approximation of the Gaussian CDF.
fn edgeCdf(x: f32) -> f32 { return 1./(1.+exp(-1.702*x)); }
// A comet-shaped globule: round head toward the core, tail twice as long away.
fn comet(o: vec2f,toward: vec2f,s: f32) -> f32 {
    let u = -dot(o,toward);
    let v = o.x*toward.y-o.y*toward.x;
    let su = select(s,2.*s,u>0.);
    return exp(-.5*(u*u/(su*su)+v*v/(s*s)));
}
// Streaks: odd functions of value noise (symmetric about .5), so their mean
// is exactly zero; long along the direction `slant` from the lane, five
// octaves 2.8x apart, each drawn only once resolved. Weights sum to 1.
fn streaks(l: f32,y: f32,dth: f32,d: Dust) -> f32 {
    var m = 0.;
    var f = 110.;
    var c = .3;
    for(var j=0u; j<5u; j++){
        let g = 1.-smoothstep(.25,.5,f*dth);
        if(g<=0.) { break; }
        let t = d.slant+select(-.12,.12,(j&1u)==1u);
        let p = vec2f(cos(t)*l+sin(t)*y,-sin(t)*l+cos(t)*y)*vec2f(.12,1.)*f+vec2f(3.7,9.1)*f32(j);
        m+=g*c*clamp(3.*(dn(p,80u+j)-.5),-1.,1.);
        f*=2.8;
        c*=.8;
    }
    return m;
}
fn continuumDust(l: f32,b: f32,dl: f32,reach: f32,pixel: f32,d: Dust) -> DustSample {
    // Angle per pixel: `pixel` is .39 |fwidth(ray)|, about .62 of it.
    let dth = 1.6*pixel;
    // Near the bright core the lanes thin and soften into one smooth rift.
    let cs = exp(-dl*dl/(2.*.09*.09)-b*b/(2.*.045*.045));
    // Macro. x: centre above the midline, y: wander, z: half width, w: depth.
    var lane = array<vec4f,3>(vec4f(.016,.03,.013,d.tau),vec4f(-.036,.02,.006,.7*d.second*d.tau),vec4f(.062,.025,.008,.55*d.second*d.tau));
    var dS = array<f32,3>(1e3,1e3,1e3);
    var dF = array<f32,3>(1e3,1e3,1e3);
    var wF = array<f32,3>(1.,1.,1.);
    var tau = array<f32,3>(0.,0.,0.);
    var centre = 0.;
    var live = false;
    for(var k=0u; k<3u; k++){
        let L = lane[k];
        if(L.w<=0.) { continue; }
        let n = dn1(l*(4.+1.3*f32(k))+3.1*f32(k),7u*k+1u);
        let c = L.x+L.y*(2.*n.x-1.);
        let h = d.width*L.z*(.55+.9*n.y);
        if(k==0u) { centre=c; }
        // The sharp edge faces the band's midline, the soft one faces out.
        let s = select(1.,-1.,L.x>0.);
        let y = b-c;
        dS[k]=h-s*y;
        dF[k]=h+s*y;
        wF[k]=.9*h+.004;
        // Clouds along the lane: depth between .15 and 1, gaps where the noise is under `breaks`;
        // the main rift always crosses the core, thinned there.
        var clouds = mix(.15,1.,smoothstep(d.breaks,d.breaks+.35,dn(vec2f(l*6.,b*9.)+vec2f(13.1*f32(k),4.7),20u+k)));
        if(k==0u) { clouds=max(clouds,.8*cs); }
        tau[k]=L.w*clouds*saturate(1.6*reach)*(1.-.55*cs);
        // Far outside both edges a lane cannot reach this pixel.
        if(dS[k]<-.07 || dF[k]<-.07-4.*wF[k]) { tau[k]=0.; }
        live=live || tau[k]>.01;
    }
    if(!live) { return DustSample(vec3f(1.),0.); }

    // Meso and micro: the edge displacement cascade.
    let ws = .00012+.006*cs;
    let smax = max(sqrt(1.+d.shear*d.shear),d.across);
    var p = vec2f(l+d.shear*b,d.across*b)/.03;
    var f = smax/.03;
    var a = d.reach*(1.-.5*cs);
    var rest = a/(1.-.623);
    var D = 0.;
    var Dsoft = 0.;
    var fold = 0.;
    for(var i=0u; i<8u; i++){
        rest-=a;
        let g = 1.-smoothstep(.25,.5,f*dth);
        // Unresolved: this octave and all finer ones become edge width
        // (.184 is the variance of 2n-1 for this noise; 1/(1-.623^2) sums the rest).
        if(g<=0.) { fold+=.301*a*a; break; }
        let reachLeft = a+rest+4.*sqrt(ws*ws+.3*dth*dth+.301*a*a);
        var gap = 1e3;
        for(var k=0u; k<3u; k++){
            if(tau[k]>.01) {
                gap=min(gap,abs(dS[k]+D)-reachLeft);
                if(a>.003) { gap=min(gap,abs(dF[k]+Dsoft)-a-rest-4.*wF[k]); }
            }
        }
        // Causal skip: no edge lies within what the finer octaves can still move.
        if(gap>0.) { break; }
        D+=g*a*(2.*dn(p,40u+i)-1.);
        fold+=(1.-g*g)*.184*a*a;
        if(a>.003) { Dsoft=D; }
        p=mat2x2f(.79,.61,-.61,.79)*p*2.2+vec2f(5.3,1.7);
        f*=2.2;
        a*=.623;
    }
    let we = sqrt(ws*ws+fold+.3*dth*dth);

    var T = vec3f(1.);
    var rim = 0.;
    var zone = 0.;
    var weave = 0.;
    var woven = false;
    for(var k=0u; k<3u; k++){
        if(tau[k]<=.01) { continue; }
        let cS = edgeCdf((dS[k]+D)/we);
        let cF = edgeCdf((dF[k]+Dsoft)/wF[k]);
        let cover = cS*cF;
        if(cover<.002) { continue; }
        if(!woven) { weave=streaks(l,b-centre,dth,d); woven=true; }
        // Inside, the same displacement field mottles the depth: coarse at 1x, finer as it resolves.
        let t = tau[k]*max(0.,1.+.6*D/max(d.reach*1.3,1e-4));
        let depth = 1.-exp(-t);
        let a0 = cover*depth;
        let thin = 4.*cF*(1.-cF)+.35;
        // Zero-mean modulation of opacity, capped so it never exceeds 1.
        let k2 = min(d.halo*thin,(1.-a0)/max(a0,1e-4));
        let opacity = cover*(1.-exp(-t*vec3f(.7,1.,1.35)))*(1.+k2*weave);
        T*=1.-min(opacity,vec3f(1.));
        // A lit rim on the sharp edge (it faces the core); its integral
        // across the edge is fixed, so it narrows and brightens as it resolves.
        rim+=4.*cS*(1.-cS)*(.0006/we)*cF*depth;
        zone=max(zone,(4.*cS*(1.-cS)+thin-.35)*saturate(tau[k]));
    }

    // Globules in three sizes near the edges, heads lit toward the core.
    if(d.globules>0. && zone>0.) {
        let occ = d.globules*saturate(zone);
        let toward = -normalize(vec2f(dl,b)+vec2f(1e-5,0.));
        var s0 = .0011;
        for(var j=0u; j<3u; j++){
            let g = smoothstep(.45,1.,s0/dth);
            // E[comet] per cell: occ * 3 pi E[s^2] / C^2 with C = 16 s0, E[s^2] = 1.053 s0^2.
            let mean = occ*.0388;
            var spot = 0.;
            var lit = 0.;
            if(g>0.){
                let C = 16.*s0;
                let cell = floor(vec2f(l,b)/C);
                let id = vec2u(vec2i(cell));
                let r = lsHash(id.x+id.y*0x9e3779b9u+(60u+j)*0x632be5abu+vec4u(0u,0x74ba26a3u,0xe290db69u,0x50b7162du));
                if(r.z<occ){
                    let sg = s0*(.6+.8*r.w);
                    let local = vec2f(l,b)/C-cell;
                    let o = (local-.4-.2*r.xy)*C;
                    let window = 1.-smoothstep(.38,.5,max(abs(local.x-.5),abs(local.y-.5)));
                    spot=window*comet(o,toward,sg);
                    lit=window*max(0.,comet(o,toward,sg)-comet(o+.7*sg*toward,toward,sg));
                }
            }
            let dark = g*spot+(1.-g)*mean;
            T*=1.-.85*min(vec3f(1.),dark*vec3f(.8,1.,1.15));
            rim+=g*lit+(1.-g)*.183*mean;
            s0*=.32;
        }
    }
    return DustSample(T,d.rims*rim);
}
// The band of reveal2 (same light and stars) with the continuum dust.
fn milkyWay3(ray: vec3f,pixel: f32,adapt: f32,d: Dust) -> vec3f {
    let g = galactic(ray);
    let dl = g.x-FOCUS_L;
    let b = g.y-(FOCUS_B+.03*dl)-.04*(lsNoise(vec3f(g.x*1.7,4.1,2.9))-.5);
    let side = .45+.55*exp(-abs(dl)/.9);
    let width = .085+.03*saturate(dl/.6);
    let disc = exp(-b*b/(2.*width*width))*side;
    let reach = exp(-b*b/(2.*(width+.045)*(width+.045)))*side;
    let limit = mix(.12,0.,adapt);
    let clump = exp(1.6*(lsNoise(ray*3.1+2.)-.5));
    var sky: vec3f = vec3f(.0037,.0074,.0088);
    let near = leanStars(ray,Stars(60.,.32,19.,1.,.5,limit,.12),false,pixel,11u)
              +leanStars(ray,Stars(200.,.47*clump,1.,.1,.45,limit,0.),false,pixel,12u);
    var far: vec3f = leanStars(ray,Stars(560.,.5*(.7+.3*clump),.14,mix(.04,.022,saturate(2.*disc)),.35,limit,0.),true,pixel,13u);
    if(reach>.02){
        let dust = continuumDust(g.x,b,dl,reach,pixel,d);
        if(probe) { return .05*dust.through; }
        let bulge = exp(-dl*dl/(2.*.12*.12)-b*b/(2.*.06*.06));
        let core = exp(-dl*dl/(2.*.05*.05)-b*b/(2.*.026*.026));
        let clouds = smoothstep(.3,.75,fbm3(ray*6.+3.));
        let thick = saturate(1.6*disc*clouds+bulge);
        let mottle = .5+lsNoise(ray*30.+7.);
        var knots = 0.;
        if(core>.01) { knots=core*(.4+1.1*fbm2(ray*45.)); }
        let glow = mottle*(vec3f(.45,.8,.88)*.022*disc*(.3+1.3*clouds)
                  +vec3f(1.,.86,.66)*(.08*bulge*(.5+.9*clouds)+.13*knots));
        far+=leanStars(ray,Stars(1000.,min(.95,1.4*max(0.,thick-.02)),1.2,.03,.4,limit,0.),true,pixel,15u)
            +leanStars(ray,Stars(1300.,.9*smoothstep(.2,.55,thick),.03,.01,.3,limit,0.),true,pixel,16u);
        let lit = mix(.3,1.,adapt)*glow;
        sky+=(lit+far)*dust.through+lit*dust.rim*vec3f(1.1,1.,.85);
    } else {
        if(probe) { return vec3f(.05); }
        sky+=far;
    }
    return sky+near;
}
// The reveal2 timeline: the original sky until 13.2 s, crossing under the jet's glare by 14.6 s.
fn reveal3Sky(ray: vec3f,pixel: f32,d: Dust) -> vec3f {
    if(instant<13.2) { return skyOriginal(ray,pixel); }
    let next = milkyWay3(ray,pixel,smoothstep(14.2,15.8,instant),d);
    if(instant>=14.6) { return next; }
    return mix(skyOriginal(ray,pixel),next,smoothstep(13.2,14.6,instant));
}
// Dust(tau, width, second, breaks, reach, shear, across, halo, slant, globules, rims)
// variant lanes-small
fn skyLanesSmall(ray: vec3f,pixel: f32) -> vec3f {
    // Feathered lanes, a small cut from reveal2: main rift and two side lanes.
    return reveal3Sky(ray,pixel,Dust(2.5,2.8,1.1,.2,.014,.3,.8,.6,.3,.35,.3));
}
// end lanes-small
// variant lanes-bold
fn skyLanesBold(ray: vec3f,pixel: f32) -> vec3f {
    // Feathered lanes, a bold cut: thinner side lanes, more breaks.
    return reveal3Sky(ray,pixel,Dust(2.2,2.2,.9,.25,.013,.3,.8,.6,.3,.3,.3));
}
// end lanes-bold
// variant lanes-least
fn skyLanesLeast(ray: vec3f,pixel: f32) -> vec3f {
    // Only the main rift, broken into clouds: the least dust that still reads as a galaxy.
    return reveal3Sky(ray,pixel,Dust(2.,2.,0.,.4,.012,.3,.8,.6,.3,.25,.3));
}
// end lanes-least
// variant threads
fn skyThreads(ray: vec3f,pixel: f32) -> vec3f {
    // Bold-cut amount as long threads: edges split into strands along the lane, strong parallel streaks.
    return reveal3Sky(ray,pixel,Dust(2.2,2.2,.9,.25,.007,.1,2.2,.74,0.,.15,.2));
}
// end threads
// variant chimneys
fn skyChimneys(ray: vec3f,pixel: f32) -> vec3f {
    // One strong broken rift with wisps rising off it at right angles, as in edge-on galaxies.
    return reveal3Sky(ray,pixel,Dust(2.8,2.6,.5,.3,.013,0.,.8,.74,1.4,.25,.3));
}
// end chimneys

// ---- Round 4: one star density, dust as a field (night, night-less, night-more, night-rich, streamers) ----
// From scenes/serenity_studies/research/NIGHT_SKY_AND_ORBITAL_CLOUDS.md, sections 3.1 to 3.6, step 1:
//   stars   fourteen magnitude layers, V = -1 to 20 in 1.5 mag steps, counted from the Gaia fit
//           log10 N(<V) = .34 + .62 V - .0097 V^2 over the sky and the latitude law g(b, V). A layer is
//           drawn as stars while its cells span 2.4 pixels or more and handed to the glow below 1.2 pixels,
//           so the band's light IS its stars: total brightness is the same whether resolved or not, and
//           zooming in resolves fainter layers.
//   dust    a lognormal optical depth field with a k^-2.7 spectrum (12 octaves of rotated value noise,
//           amplitude 2^-.35 per octave), drawn only to the footprint; the unresolved log-variance is
//           folded into the pixel's mean transmittance by 3-point Gauss-Hermite, so the mean holds as
//           octaves resolve. It lies in a layer .45 as thick as the stars (sandwich): a star at depth u
//           sees only the dust in front of it, and the glow sees the slab average.
//   light   stars are a camera PSF (Gaussian core, sigma .6 px, flux-normalised; a Moffat wing for
//           V < 5), dust scatters some of the band's light back (diffuse galactic light).
// Differences from the note: the stellar profile multiplies g(b,V) by a longitude/bulge/cloud factor
// with mean 1 instead of a second latitude law (g already holds latitude); bulge stars are the faint
// ones (they are 8 kpc away); the zoom-detail of a k^-2.7 field is not flat but falls as zoom^-.35.
struct Night { dust: f32, clouds: f32, bulge: f32, streamers: f32 }

// Radiance x sr of a V = 0 star: the film's exposure (the band's glow then matches reveal2's).
const NIGHT_K = 1.3e-4;
const SANDWICH = .45;
const REDDEN = vec3f(.78,1.,1.30);
// A fixed rotation per dust octave, so no octave shares the lattice's axes.
const DUST_ROT = mat3x3f(.5244,.8074,-.2704,-.6185,.5795,.5307,.5851,-.1110,.8033);

// The note's A = .5 + .08 (V-4)^2, w = .30 - .01 V gave the band only 3x the light of the sky at
// |b| = .35 in a first render, and no band read. This law gives 9x (2.7x at V = 6, 23x at V = 14):
// nearer the measured plane-to-pole contrast of faint counts. Still to be fitted to a Gaia map.
fn latitudeGain(b: f32,v: f32) -> f32 {
    let A = min(40.,1.+.25*(v-3.)*(v-3.));
    let w = max(.06,.25-.012*v);
    return (1.+A*exp(-abs(b)/w))/(1.+A*w*(1.-exp(-1./w)));
}
// Mean transmittance of the glow from a star slab with a centred dust slab of relative thickness SANDWICH.
fn sandwichMix(t: vec3f) -> vec3f {
    let e = exp(-t);
    return .5*(1.-SANDWICH)*(1.+e)+SANDWICH*(1.-e)/max(t,vec3f(1e-4));
}
fn hotTint(h: f32) -> vec3f {
    let c = mix(starTint(.22),starTint(.8),h);
    return c/dot(c,vec3f(.2126,.7152,.0722));
}
// Resolved part of the unit-variance dust log-field: x the field, y its share of the variance, z the three
// coarsest octaves alone (always resolved, used to steer the filaments without moving them under zoom).
fn dustLog(ray: vec3f,dth: f32) -> vec3f {
    var p = ray*4.;
    var f = 4.;
    var a = 1.;
    var g = 0.;
    var coarse = 0.;
    var resolved = 0.;
    for(var i=0u; i<12u; i++){
        let w = 1.-smoothstep(.25,.5,f*dth);
        if(w<=0.) { break; }
        let n = a*(2.*lsNoise(p+vec3f(17.3*f32(i)))-1.);
        g+=w*n;
        if(i<3u) { coarse+=n; }
        resolved+=w*w*a*a;
        p=DUST_ROT*p*2.;
        f*=2.;
        a*=.7846;
    }
    // .1366 is the variance of 2n-1 for this noise, 2.596 the sum of a^2 over all twelve octaves.
    let norm = 1./sqrt(.1366*2.596);
    return vec3f(g*norm,resolved/2.596,coarse*norm);
}
// Filaments: ridged noise stretched 3:1 along the band, meandering with the coarse dust; each octave
// is its exact mean (E[ridge^4] = .356) until resolved.
fn filaments(ray: vec3f,coarse: f32,dth: f32) -> f32 {
    let q = vec3f(dot(ray,ALONG),dot(ray,JET_POLE)+.012*coarse,dot(ray,VANISH));
    var F = 0.;
    var f = 70.;
    for(var i=0u; i<2u; i++){
        let w = 1.-smoothstep(.25,.5,f*dth);
        var r = .356;
        if(w>0.) {
            let n = ridge(lsNoise(q*vec3f(f/3.,f,f/3.)+vec3f(5.1*f32(i))));
            r=mix(.356,n*n*n*n,w);
        }
        F+=r*select(1.,.6,i==1u);
        f*=2.6;
    }
    return F/(1.6*.356);
}
// One magnitude layer of stars, positioned in the same sphere frame as `stars`; `wide` searches the 2x2
// nearest cells (cells under 10 px), otherwise one cell. Positions are padded to .2-.8 of the cell in
// both modes, so a star never moves when its layer changes mode.
fn nightLayer(P0: vec2f,lat: f32,cells: f32,occ: f32,v0: f32,slope: f32,hot: f32,wide: bool,dth: f32,
              tauEff: f32,wing: f32,vlim: f32,salt: u32) -> vec3f {
    let shift = lsHash(vec4u(salt*0x9e3779b9u+vec4u(0u,1u,2u,3u))).xy*vec2f(cells,1.);
    let cell = TAU/cells;
    let P = P0/cell+shift;
    let base = select(floor(P),floor(P-.5),wide);
    let n = select(1,2,wide);
    let variance = .36*dth*dth;
    let alpha2 = 6.25*dth*dth;
    let span = pow(10.,1.5*slope)-1.;
    var sum = vec3f(0.);
    for(var j=0; j<n; j++){
        for(var i=0; i<n; i++){
            let id = base+vec2f(f32(i),f32(j));
            let wrap = id.x-cells*floor(id.x/cells);
            let seed = u32(wrap)+u32(id.y+cells)*u32(cells)+salt*0x632be5abu;
            let rnd = lsHash(seed+vec4u(0u,0x74ba26a3u,0xe290db69u,0x50b7162du));
            let chance = min(.9,occ)*cos((id.y+.5-shift.y)*cell);
            if(rnd.z<chance){
                let v = v0+log2(1.+rnd.z/chance*span)*.30103/slope;
                let seen = smoothstep(vlim+.5,vlim-.5,v);
                let o = P-id-(.2+.6*rnd.xy);
                let d = o*vec2f(lat,1.)*cell;
                let r2 = dot(d,d);
                var disc = exp(-r2/(2.*variance))/(TAU*variance);
                if(wing>0.) { disc=(1.-wing)*disc+wing*.477*pow(1.+r2/alpha2,-2.5)/alpha2; }
                let t = select(.62*rnd.w*rnd.w,.55+.45*rnd.w,fract(rnd.w*251.)<hot);
                let depth = clamp((fract(rnd.w*61.7)-.5*(1.-SANDWICH))/SANDWICH,0.,1.);
                sum+=mix(vec3f(1.),starTint(t),.8)*exp(-tauEff*depth*REDDEN)*(NIGHT_K*exp2(-1.3288*v)*seen*disc);
            }
        }
    }
    return sum;
}
fn nightSky(ray: vec3f,pixel: f32,adapt: f32,nt: Night) -> vec3f {
    let dth = 1.6*pixel;
    let g = galactic(ray);
    let dl = g.x-FOCUS_L;
    let b = g.y-(FOCUS_B+.03*dl)-.04*(lsNoise(vec3f(g.x*1.7,4.1,2.9))-.5);
    let side = .45+.55*exp(-abs(dl)/.9);
    let bulge = exp(-dl*dl/(2.*.12*.12)-b*b/(2.*.06*.06));
    let core = exp(-dl*dl/(2.*.05*.05)-b*b/(2.*.026*.026));
    // Star clouds: a lognormal factor of mean 1 on the distant layers.
    let gc = (2.*fbm3(ray*6.+3.)-1.)/.242;
    let clouds = exp(nt.clouds*gc-.5*nt.clouds*nt.clouds);

    // Dust: macro depth on a wandering midplane, lognormal at every resolved scale, filaments.
    let mid = .014+.028*(2.*dn1(dl*4.+1.3,3u).x-1.);
    let sh = 1./cosh((b-mid)/.045);
    let plane = sh*sh;
    let soft = exp(-dl*dl/(2.*.09*.09)-b*b/(2.*.045*.045));
    let tau0 = nt.dust*2.2*plane*side*(1.-.5*soft);
    let sigma = mix(.5,1.,plane);
    let G = dustLog(ray,dth);
    let tauR = tau0*exp(sigma*G.x-.5*sigma*sigma*G.y)*(1.+1.5*filaments(ray,G.z,dth))/2.5;
    let su = sigma*sqrt(max(0.,1.-G.y));
    let m0 = exp(-1.7321*su-.5*su*su);
    let m1 = exp(-.5*su*su);
    let m2 = exp(1.7321*su-.5*su*su);
    let tDust = exp(-tauR*m0)/6.+exp(-tauR*m1)*2./3.+exp(-tauR*m2)/6.;
    let tauEff = -log(max(tDust,1e-6));
    let tGlow = sandwichMix(tauR*m0*REDDEN)/6.+sandwichMix(tauR*m1*REDDEN)*2./3.+sandwichMix(tauR*m2*REDDEN)/6.;

    // The streamers variant: a foreground dark cloud crossing the band, in front of every star.
    var tFront = vec3f(1.);
    if(nt.streamers>0.){
        let ca = cos(1.15);
        let sa = sin(1.15);
        let x = vec2f(g.x-.47,b+.01);
        let along = x.x*ca+x.y*sa;
        let across = -x.x*sa+x.y*ca+.018*sin(along*13.+1.)+.012*(G.z);
        let width = .022*(1.+.8*smoothstep(-.02,.12,along));
        let body = exp(-across*across/(width*width))*smoothstep(-.32,-.12,along)*(1.-smoothstep(.12,.3,along))
                  +.8*exp(-dot(x,x)/(2.*.035*.035));
        // Mostly strands: the filament field carries most of the depth, so the cloud is not a flat cut-out.
        let ts = nt.streamers*1.6*body*exp(.8*G.x-.32*G.y)*(.3+1.4*filaments(ray,G.z,dth))/1.7;
        let sv = .8*sqrt(max(0.,1.-G.y));
        tFront=(exp(-ts*exp(-1.7321*sv-.5*sv*sv)*REDDEN)+4.*exp(-ts*exp(-.5*sv*sv)*REDDEN)+exp(-ts*exp(1.7321*sv-.5*sv*sv)*REDDEN))/6.;
        if(probe) { return .05*vec3f(tDust)*tFront.g; }
    }
    if(probe) { return vec3f(.05*tDust); }

    // Stars: magnitude layers. Sphere frame shared with `stars`.
    let p = vec3f(dot(ray,vec3f(-.7682,0.,.6402)),dot(ray,vec3f(-.1809,.9593,-.2170)),dot(ray,vec3f(.6141,.2825,.7369)));
    let lat = length(p.xz);
    let P0 = vec2f(atan2(p.x,p.z),asin(clamp(p.y,-1.,1.)));
    let vlim = mix(6.,40.,adapt);
    var resolved = vec3f(0.);
    var glow = vec3f(0.);
    var source = vec3f(0.);
    for(var j=0u; j<14u; j++){
        let v0 = -1.+1.5*f32(j);
        let vm = v0+.75;
        let s = .62-.0194*vm;
        let nbar = (exp2(3.3219*(.34+.62*(v0+1.5)-.0097*(v0+1.5)*(v0+1.5)))-exp2(3.3219*(.34+.62*v0-.0097*v0*v0)))/(2.*TAU);
        let meanF = s/(s-.4)*(pow(10.,1.5*(s-.4))-1.)/(pow(10.,1.5*s)-1.)*exp2(-1.3288*v0);
        let far = smoothstep(6.,13.,vm);
        let local = nbar*latitudeGain(b,vm)*side*(1.+nt.bulge*far*(bulge+2.*core))*mix(1.,clouds,far);
        let hot = clamp(.75-.02*vm,.35,.7)*(1.-.6*bulge);
        let tint = hotTint(hot);
        let light = NIGHT_K*local*meanF;
        source+=light*tint;
        // Cells sized for the band's mean density at this magnitude.
        let cells = round(TAU/sqrt(.4/(3.*nbar*latitudeGain(0.,vm))));
        let cell = TAU/cells;
        let w = smoothstep(1.2,2.4,cell/dth);
        let occ = local*cell*cell;
        let kept = min(.9,occ)/max(occ,1e-9);
        glow+=light*tint*(1.-w*kept);
        if(w>0. && lat>.05){
            resolved+=w*nightLayer(P0,lat,cells,occ,v0,s,hot,cell/dth<10.,dth,tauEff,select(0.,.1,v0<4.),vlim,100u+j);
        }
    }
    let lit = mix(.3,1.,adapt);
    // Study instrument (round 5): the band's terms one at a time, to find the brown fog.
    switch term {
        case 1u: { return lit*glow; }
        case 2u: { return lit*glow*tGlow; }
        case 3u: { return lit*.35*(1.-tDust)*source*vec3f(.9,1.,1.12); }
        case 4u: { return lit*glow*.5*(1.-SANDWICH); }
        default: {}
    }
    var sky = vec3f(.0030,.0059,.0070)+lit*(glow*tGlow+.35*(1.-tDust)*source*vec3f(.9,1.,1.12))+resolved;
    return sky*tFront;
}
fn reveal4Sky(ray: vec3f,pixel: f32,nt: Night) -> vec3f {
    if(instant<13.2) { return skyOriginal(ray,pixel); }
    let next = nightSky(ray,pixel,smoothstep(14.2,15.8,instant),nt);
    if(instant>=14.6) { return next; }
    return mix(skyOriginal(ray,pixel),next,smoothstep(13.2,14.6,instant));
}
// Night(dust, clouds, bulge, streamers)
// variant night
fn skyNight(ray: vec3f,pixel: f32) -> vec3f {
    // The foundation at about lanes-bold's amount of dust.
    return reveal4Sky(ray,pixel,Night(1.,.3,5.,0.));
}
// end night
// variant night-less
fn skyNightLess(ray: vec3f,pixel: f32) -> vec3f {
    // Half the dust.
    return reveal4Sky(ray,pixel,Night(.5,.3,5.,0.));
}
// end night-less
// variant night-more
fn skyNightMore(ray: vec3f,pixel: f32) -> vec3f {
    // 1.8 times the dust.
    return reveal4Sky(ray,pixel,Night(1.8,.3,5.,0.));
}
// end night-more
// variant night-rich
fn skyNightRich(ray: vec3f,pixel: f32) -> vec3f {
    // A brighter bulge of faint stars and strong star clouds.
    return reveal4Sky(ray,pixel,Night(1.,.75,11.,0.));
}
// end night-rich
// variant streamers
fn skyStreamers(ray: vec3f,pixel: f32) -> vec3f {
    // A near dark cloud with filament streamers crossing the band, in front of every star.
    return reveal4Sky(ray,pixel,Night(.8,.4,6.,1.));
}
// end streamers

// ---- Round 5: starlight (starlight, starlight-rich, starlight-glare) ----
// Round 4's sky with three changes, from the round 5 notes in PREDICTIONS.md:
//   fog     the band's glow is white-balanced integrated starlight (neutral to slightly blue in the disc,
//           warm only in the bulge); the dust's front layer is thinner (sandwich .7: 15% of the light in
//           front instead of 27.5%), its scattered light is .1 instead of .35, its midplane sits beside the
//           star clouds' and the clouds open where the coarse dust is thin, so lanes cut bright light.
//   stars   each star is the pixel integral of a Gaussian PSF (sigma .5 px) over the actual pixel square,
//           computed from the star's projected screen position: a star's pixels sum to its flux wherever
//           it sits. The few brightest (V < 4) add a halo in pixel units (camera glare), coloured while the
//           core saturates white in the film curve; `glare` 1 adds a stronger halo and two diffraction spikes.
//   cost    per-layer constants (counts, mean flux, cell counts, latitude law) in tables.
struct Starlight { dust: f32, clouds: f32, bulge: f32, glare: f32 }
const SANDWICH5 = .7;
// x: first magnitude, y: count slope, z: mean stars per sr over the sky, w: mean flux (V = 0 units).
const LAYER_A = array<vec4f,14>(vec4f(-1,0.62485,0.31264,1.0706),vec4f(0.5,0.59575,2.4134,0.271744),vec4f(2,0.56665,16.82,0.0689846),vec4f(3.5,0.53755,105.811,0.0175146),vec4f(5,0.50845,600.65,0.00444731),vec4f(6.5,0.47935,3075.76,0.00112939),vec4f(8,0.45025,14202,0.000286835),vec4f(9.5,0.42115,59102.5,0.0000728554),vec4f(11,0.39205,221545,0.0000185066),vec4f(12.5,0.36295,747489,0.00000470135),vec4f(14,0.33385,2.26796e+6,0.00000119439),vec4f(15.5,0.30475,6.18080e+6,3.03452e-7),vec4f(17,0.27565,1.51068e+7,7.70997e-8),vec4f(18.5,0.24655,3.30471e+7,1.95897e-8));
// x, y: the latitude law's A and w at the layer's middle magnitude, z: 1 / its sphere mean, w: cells round the circle.
const LAYER_B = array<vec4f,14>(vec4f(3.64063,0.253,0.525379,15),vec4f(1.76563,0.235,0.709706,37),vec4f(1.01563,0.217,0.820888,91),vec4f(1.39063,0.199,0.784365,242),vec4f(2.89063,0.181,0.657411,674),vec4f(5.51563,0.163,0.52712,1769),vec4f(9.26563,0.145,0.426957,4293),vec4f(14.1406,0.127,0.357759,9736),vec4f(20.1406,0.109,0.312979,20833),vec4f(27.2656,0.091,0.287263,42392),vec4f(35.5156,0.073,0.278347,82615),vec4f(40,0.06,0.294118,148554),vec4f(40,0.06,0.294118,232247),vec4f(40,0.06,0.294118,343502));

// erf to 1.2e-4 (Winitzki's approximation, a = .147).
fn erfApprox(x: f32) -> f32 {
    let x2 = x*x;
    return sign(x)*sqrt(1.-exp(-x2*(1.27324+.147*x2)/(1.+.147*x2)));
}
// Share of a unit Gaussian (sigma s, in pixels) falling in a pixel whose centre is d pixels away.
fn pixelShare(d: vec2f,s: f32) -> f32 {
    let k = .70711/s;
    return .25*(erfApprox((d.x+.5)*k)-erfApprox((d.x-.5)*k))*(erfApprox((d.y+.5)*k)-erfApprox((d.y-.5)*k));
}
// Screen position, in pixels, of a direction: the camera's own projection (and the study zoom).
fn screenPixel(v: vec3f) -> vec2f {
    let q = vec2f(dot(v,rightAxis),dot(v,upAxis))/dot(v,forwardAxis);
    return (q-zoomAnchor)*zoomFactor*dims/(2.*extent);
}
fn starlightTint(h: f32) -> vec3f {
    let c = mix(vec3f(.93,.99,1.06),vec3f(1.,.86,.68),h);
    return c/dot(c,vec3f(.2126,.7152,.0722));
}
// Mean transmittance of the glow from a star slab with a centred dust slab of relative thickness SANDWICH5.
fn sandwich5(t: vec3f) -> vec3f {
    let e = exp(-t);
    return .5*(1.-SANDWICH5)*(1.+e)+SANDWICH5*(1.-e)/max(t,vec3f(1e-4));
}
struct Pixel { at: vec2f, solid: f32, dth: f32 }
fn starlightLayer(P0: vec2f,px: Pixel,cells: f32,occ: f32,v0: f32,slope: f32,hot: f32,wide: bool,
                  tauEff: f32,glare: f32,vlim: f32,salt: u32) -> vec3f {
    let shift = lsHash(vec4u(salt*0x9e3779b9u+vec4u(0u,1u,2u,3u))).xy*vec2f(cells,1.);
    let cell = TAU/cells;
    let P = P0/cell+shift;
    let base = select(floor(P),floor(P-.5),wide);
    let n = select(1,2,wide);
    let span = pow(10.,1.5*slope)-1.;
    let bright = v0<4.;
    var sum = vec3f(0.);
    for(var j=0; j<n; j++){
        for(var i=0; i<n; i++){
            let id = base+vec2f(f32(i),f32(j));
            let wrap = id.x-cells*floor(id.x/cells);
            let seed = u32(wrap)+u32(id.y+cells)*u32(cells)+salt*0x632be5abu;
            let rnd = lsHash(seed+vec4u(0u,0x74ba26a3u,0xe290db69u,0x50b7162du));
            let chance = min(.9,occ)*cos((id.y+.5-shift.y)*cell);
            if(rnd.z<chance){
                let v = v0+log2(1.+rnd.z/chance*span)*.30103/slope;
                let seen = smoothstep(vlim+.5,vlim-.5,v);
                let local = .2+.6*rnd.xy;
                // The star's direction from its cell position, then its offset from this pixel in pixels.
                let sp = (id+local-shift)*cell;
                let cl = cos(sp.y);
                let dir = vec3f(-.7682,0.,.6402)*(sin(sp.x)*cl)+vec3f(-.1809,.9593,-.2170)*sin(sp.y)+vec3f(.6141,.2825,.7369)*(cos(sp.x)*cl);
                let d = screenPixel(dir)-px.at;
                let share = pixelShare(d,.5);
                let t = select(.62*rnd.w*rnd.w,.55+.45*rnd.w,fract(rnd.w*251.)<hot);
                let colour = mix(vec3f(1.),starTint(t),.75);
                let depth = clamp((fract(rnd.w*61.7)-.5*(1.-SANDWICH5))/SANDWICH5,0.,1.);
                let lit = exp(-tauEff*depth*REDDEN)*(NIGHT_K*exp2(-1.3288*v)*seen/px.solid);
                if(bright){
                    // Camera glare in pixel units, the shape Bruneton 2020 fits for bloom from Spencer et al. 1995's
                    // f1: (1 + r/r0)^-3, normalised by 1/(pi r0^2); 6% of the light (r0 1.5 px), 14% (r0 3 px) with
                    // `glare`, in the star's full colour while its core saturates white; spikes with `glare`.
                    let r0 = mix(1.5,3.,glare);
                    let x = 1.+length(d)/r0;
                    let halo = 1./(3.14159*r0*r0*x*x*x);
                    let hw = mix(.06,.14,glare);
                    let spikes = glare*.5*(exp(-abs(d.x)/7.)*exp(-d.y*d.y/.5)+exp(-abs(d.y)/7.)*exp(-d.x*d.x/.5))/(4.*7.*1.2533*.7071);
                    let edge = 1.-smoothstep(.36,.5,max(abs(P.x-id.x-.5),abs(P.y-id.y-.5)));
                    sum+=(colour*(1.-hw-.04*glare)*share+starTint(t)*edge*(hw*halo+.04*spikes))*lit;
                    continue;
                }
                sum+=colour*share*lit;
            }
        }
    }
    return sum;
}
fn starlightSky(ray: vec3f,pixel: f32,adapt: f32,st: Starlight) -> vec3f {
    let dth = 1.6*pixel;
    let g = galactic(ray);
    let dl = g.x-FOCUS_L;
    let b = g.y-(FOCUS_B+.03*dl)-.04*(lsNoise(vec3f(g.x*1.7,4.1,2.9))-.5);
    let side = .45+.55*exp(-abs(dl)/.9);
    let bulge = exp(-dl*dl/(2.*.12*.12)-b*b/(2.*.06*.06));
    let core = exp(-dl*dl/(2.*.05*.05)-b*b/(2.*.026*.026));

    // Dust: as round 4, rougher (sigma_ln 1.3 in the plane), its midplane .025 above the stars'.
    let mid = .025+.028*(2.*dn1(dl*4.+1.3,3u).x-1.);
    let sh = 1./cosh((b-mid)/.04);
    let plane = sh*sh;
    let soft = exp(-dl*dl/(2.*.09*.09)-b*b/(2.*.045*.045));
    let tau0 = st.dust*2.6*plane*side*(1.-.5*soft);
    let sigma = mix(.6,1.3,plane);
    let G = dustLog(ray,dth);
    let tauR = tau0*exp(sigma*G.x-.5*sigma*sigma*G.y)*(1.+1.5*filaments(ray,G.z,dth))/2.5;
    let su = sigma*sqrt(max(0.,1.-G.y));
    let m0 = exp(-1.7321*su-.5*su*su);
    let m1 = exp(-.5*su*su);
    let m2 = exp(1.7321*su-.5*su*su);
    let tDust = exp(-tauR*m0)/6.+exp(-tauR*m1)*2./3.+exp(-tauR*m2)/6.;
    let tauEff = -log(max(tDust,1e-6));
    let front = .5*(1.-SANDWICH5);
    let tGlow = sandwich5(tauR*m0*REDDEN)/6.+sandwich5(tauR*m1*REDDEN)*2./3.+sandwich5(tauR*m2*REDDEN)/6.;
    if(probe) { return vec3f(.05*tDust); }

    // Star clouds open where the coarse dust is thin.
    let gc = ((2.*fbm3(ray*6.+3.)-1.)/.242-.6*G.z)/1.17;
    let clouds = exp(st.clouds*gc-.5*st.clouds*st.clouds);

    let p = vec3f(dot(ray,vec3f(-.7682,0.,.6402)),dot(ray,vec3f(-.1809,.9593,-.2170)),dot(ray,vec3f(.6141,.2825,.7369)));
    let lat = length(p.xz);
    let P0 = vec2f(atan2(p.x,p.z),asin(clamp(p.y,-1.,1.)));
    let cosF = dot(ray,forwardAxis);
    let spacing = 2.*extent.x/(dims.x*zoomFactor);
    let px = Pixel(screenPixel(ray),spacing*spacing*cosF*cosF*cosF,dth);
    let vlim = mix(6.,40.,adapt);
    var resolved = vec3f(0.);
    var glow = vec3f(0.);
    var source = vec3f(0.);
    var layerA = LAYER_A;
    var layerB = LAYER_B;
    for(var j=0u; j<14u; j++){
        let la = layerA[j];
        let lb = layerB[j];
        let vm = la.x+.75;
        let far = smoothstep(6.,13.,vm);
        let gain = (1.+lb.x*exp(-abs(b)/lb.y))*lb.z;
        let bulgeShare = st.bulge*far*(bulge+2.*core);
        let local = la.z*gain*side*(1.+bulgeShare)*mix(1.,clouds,far);
        let tint = starlightTint(bulgeShare/(1.+bulgeShare));
        let light = NIGHT_K*local*la.w*tint;
        source+=light;
        let cell = TAU/lb.w;
        let w = smoothstep(1.2,2.4,cell/dth);
        let occ = local*cell*cell;
        let kept = min(.9,occ)/max(occ,1e-9);
        glow+=light*(1.-w*kept);
        if(w>0. && lat>.05){
            let hot = .55*(1.-.6*bulge);
            resolved+=w*starlightLayer(P0,px,lb.w,occ,la.x,la.y,hot,cell/dth<10.,tauEff,st.glare,vlim,200u+j);
        }
    }
    let lit = mix(.3,1.,adapt);
    let scattered = .1*(1.-tDust)*source;
    // Study instrument: the terms of the band, one at a time (see lsDeep).
    switch term {
        case 1u: { return lit*glow; }
        case 2u: { return lit*glow*tGlow; }
        case 3u: { return lit*scattered; }
        case 4u: { return lit*glow*front; }
        default: {}
    }
    return vec3f(.0030,.0059,.0070)+lit*(glow*tGlow+scattered)+resolved;
}
fn reveal5Sky(ray: vec3f,pixel: f32,st: Starlight) -> vec3f {
    if(instant<13.2) { return skyOriginal(ray,pixel); }
    let next = starlightSky(ray,pixel,smoothstep(14.2,15.8,instant),st);
    if(instant>=14.6) { return next; }
    return mix(skyOriginal(ray,pixel),next,smoothstep(13.2,14.6,instant));
}
// Starlight(dust, clouds, bulge, glare)
// variant starlight
fn skyStarlight(ray: vec3f,pixel: f32) -> vec3f {
    // The fog fixed and the stars integrated over their pixels, at about lanes-bold's dust.
    return reveal5Sky(ray,pixel,Starlight(1.,.5,6.,0.));
}
// end starlight
// variant starlight-rich
fn skyStarlightRich(ray: vec3f,pixel: f32) -> vec3f {
    // The same with a richer core: twice the bulge and strong star clouds.
    return reveal5Sky(ray,pixel,Starlight(1.,.85,12.,0.));
}
// end starlight-rich
// variant starlight-glare
fn skyStarlightGlare(ray: vec3f,pixel: f32) -> vec3f {
    // Bolder stars: a wider, stronger halo and diffraction spikes on the brightest.
    return reveal5Sky(ray,pixel,Starlight(1.,.5,6.,1.));
}
// end starlight-glare
// variant starlight-v3
const SANDWICH_V3 = .86;
const REDDEN_V3 = vec3f(.74,1.,1.38);
fn sandwichV3(t: vec3f) -> vec3f {
    let e = exp(-t);
    return .5*(1.-SANDWICH_V3)*(1.+e)+SANDWICH_V3*(1.-e)/max(t,vec3f(1e-4));
}
fn starlightV3Layer(P0: vec2f,px: Pixel,cells: f32,occ: f32,v0: f32,slope: f32,hot: f32,wide: bool,
                    tauEff: f32,vlim: f32,salt: u32) -> vec3f {
    let shift = lsHash(vec4u(salt*0x9e3779b9u+vec4u(0u,1u,2u,3u))).xy*vec2f(cells,1.);
    let cell = TAU/cells;
    let P = P0/cell+shift;
    let base = select(floor(P),floor(P-.5),wide);
    let n = select(1,2,wide);
    let span = pow(10.,1.5*slope)-1.;
    let hasHalo = v0<6.5;
    var sum = vec3f(0.);
    for(var j=0; j<n; j++){
        for(var i=0; i<n; i++){
            let id = base+vec2f(f32(i),f32(j));
            let wrap = id.x-cells*floor(id.x/cells);
            let seed = u32(wrap)+u32(id.y+cells)*u32(cells)+salt*0x632be5abu;
            let rnd = lsHash(seed+vec4u(0u,0x74ba26a3u,0xe290db69u,0x50b7162du));
            let chance = min(.9,occ)*cos((id.y+.5-shift.y)*cell);
            if(rnd.z<chance){
                let v = v0+log2(1.+rnd.z/chance*span)*.30103/slope;
                let seen = smoothstep(vlim+.5,vlim-.5,v);
                let local = .2+.6*rnd.xy;
                let sp = (id+local-shift)*cell;
                let cl = cos(sp.y);
                let dir = vec3f(-.7682,0.,.6402)*(sin(sp.x)*cl)+vec3f(-.1809,.9593,-.2170)*sin(sp.y)+vec3f(.6141,.2825,.7369)*(cos(sp.x)*cl);
                let d = screenPixel(dir)-px.at;
                let t = select(.62*rnd.w*rnd.w,.55+.45*rnd.w,fract(rnd.w*251.)<hot);
                let colour = mix(vec3f(1.),starTint(t),.78);
                let depth = clamp((fract(rnd.w*61.7)-.5*(1.-SANDWICH_V3))/SANDWICH_V3,0.,1.);
                let lit = exp(-tauEff*depth*REDDEN_V3)*(NIGHT_K*exp2(-1.3288*v)*seen/px.solid);
                if(hasHalo){
                    // Flux-scaled perceptual star-size hierarchy across V < 6.5:
                    // crisp pixel-integrated core plus continuous Spencer/Moffat chromatic bloom.
                    let tier = saturate((6.5-v)/6.5);
                    let t2 = tier*tier;
                    let share = pixelShare(d,mix(.5,.64,t2));
                    let r0 = mix(1.05,3.8,t2);
                    let x = 1.+length(d)/r0;
                    let halo = 1./(3.14159*r0*r0*x*x*x);
                    let hw = mix(.05,.24,tier);
                    let hero = smoothstep(2.2,.4,v);
                    let spikes = hero*.5*(exp(-abs(d.x)/6.5)*exp(-d.y*d.y/.45)+exp(-abs(d.y)/6.5)*exp(-d.x*d.x/.45))/(4.*6.5*1.2533*.6708);
                    let edge = 1.-smoothstep(.34,.49,max(abs(P.x-id.x-.5),abs(P.y-id.y-.5)));
                    let boost = 1.+.22*tier;
                    sum+=(colour*(1.-hw-.025*hero)*share+starTint(t)*edge*(hw*halo+.025*spikes))*lit*boost;
                    continue;
                }
                sum+=colour*pixelShare(d,.5)*lit;
            }
        }
    }
    return sum;
}
fn starlightV3Sky(ray: vec3f,pixel: f32,adapt: f32) -> vec3f {
    let dth = 1.6*pixel;
    let g = galactic(ray);
    let dl = g.x-FOCUS_L;
    let b = g.y-(FOCUS_B+.03*dl)-.04*(lsNoise(vec3f(g.x*1.7,4.1,2.9))-.5);
    let side = .45+.55*exp(-abs(dl)/.9);
    let bulge = exp(-dl*dl/(2.*.12*.12)-b*b/(2.*.06*.06));
    let core = exp(-dl*dl/(2.*.05*.05)-b*b/(2.*.026*.026));

    // Crisp dark dust rifts: main midplane plus a bifurcating branch cutting into bright star clouds.
    let mid = .025+.028*(2.*dn1(dl*4.+1.3,3u).x-1.);
    let sh = 1./cosh((b-mid)/.038);
    let plane = sh*sh;
    let mid2 = -.032+.022*(2.*dn1(dl*5.2+4.7,9u).x-1.);
    let sh2 = 1./cosh((b-mid2)/.022);
    let branch = .48*sh2*sh2*smoothstep(.28,.72,dn(vec2f(dl*3.8,b*7.)+vec2f(4.1,2.3),17u));
    let planeTot = min(1.35,plane+branch);
    let soft = exp(-dl*dl/(2.*.09*.09)-b*b/(2.*.045*.045));
    let tau0 = 1.35*2.75*planeTot*side*(1.-.42*soft);
    let sigma = mix(.65,1.45,saturate(planeTot));
    let G = dustLog(ray,dth);
    let tauR = tau0*exp(sigma*G.x-.5*sigma*sigma*G.y)*(1.+2.1*filaments(ray,G.z,dth))/3.1;
    let su = sigma*sqrt(max(0.,1.-G.y));
    let m0 = exp(-1.7321*su-.5*su*su);
    let m1 = exp(-.5*su*su);
    let m2 = exp(1.7321*su-.5*su*su);
    let tDust = exp(-tauR*m0)/6.+exp(-tauR*m1)*2./3.+exp(-tauR*m2)/6.;
    let tauEff = -log(max(tDust,1e-6));
    let front = .5*(1.-SANDWICH_V3);
    let tGlow = sandwichV3(tauR*m0*REDDEN_V3)/6.+sandwichV3(tauR*m1*REDDEN_V3)*2./3.+sandwichV3(tauR*m2*REDDEN_V3)/6.;
    if(probe) { return vec3f(.05*tDust); }

    // Multi-scale granulated star clouds: macro pockets where coarse dust thins,
    // meso star-cloud billows, and pixel-antialiased unresolved-star granulation.
    let gcMacro = ((2.*fbm3(ray*5.5+3.)-1.)/.242-.75*G.z)/1.25;
    let gcMeso = (2.*fbm3(ray*17.+vec3f(8.3,2.1,5.7))-1.)/.242;
    let aaGran = 1.-smoothstep(.22,.48,48.*dth);
    let gran = 1.+.38*aaGran*(2.*lsNoise(ray*48.+vec3f(3.7,11.2,7.1))-1.);
    let gc = .72*gcMacro+.42*gcMeso;
    let clouds = clamp(exp(1.05*gc-.55),.12,5.5)*gran;
    let discBank = 1.+.55*smoothstep(.05,.55,dl)*exp(-b*b/(2.*.065*.065));

    let p = vec3f(dot(ray,vec3f(-.7682,0.,.6402)),dot(ray,vec3f(-.1809,.9593,-.2170)),dot(ray,vec3f(.6141,.2825,.7369)));
    let lat = length(p.xz);
    let P0 = vec2f(atan2(p.x,p.z),asin(clamp(p.y,-1.,1.)));
    let cosF = dot(ray,forwardAxis);
    let spacing = 2.*extent.x/(dims.x*zoomFactor);
    let px = Pixel(screenPixel(ray),spacing*spacing*cosF*cosF*cosF,dth);
    let vlim = mix(6.,40.,adapt);
    var resolved = vec3f(0.);
    var glow = vec3f(0.);
    var source = vec3f(0.);
    var layerA = LAYER_A;
    var layerB = LAYER_B;
    for(var j=0u; j<14u; j++){
        let la = layerA[j];
        let lb = layerB[j];
        let vm = la.x+.75;
        let far = smoothstep(6.,13.,vm);
        let gain = (1.+lb.x*exp(-abs(b)/lb.y))*lb.z;
        let bulgeShare = 15.*far*(bulge+2.2*core);
        let local = la.z*gain*side*discBank*(1.+bulgeShare)*mix(1.,clouds,far);
        let cTint = mix(vec3f(.86,.96,1.12),vec3f(1.05,.90,.72),bulgeShare/(1.+bulgeShare));
        let tint = cTint/dot(cTint,vec3f(.2126,.7152,.0722));
        let light = NIGHT_K*local*la.w*tint;
        source+=light;
        let cell = TAU/lb.w;
        let w = smoothstep(1.2,2.4,cell/dth);
        let occ = local*cell*cell;
        let kept = min(.9,occ)/max(occ,1e-9);
        glow+=light*(1.-w*kept);
        if(w>0. && lat>.05){
            let hot = .55*(1.-.55*bulge);
            resolved+=w*starlightV3Layer(P0,px,lb.w,occ,la.x,la.y,hot,cell/dth<10.,tauEff,vlim,200u+j);
        }
    }
    let lit = mix(.3,1.,adapt);
    let scattered = .045*(1.-tDust)*source*vec3f(.82,.92,1.08);
    switch term {
        case 1u: { return lit*glow; }
        case 2u: { return lit*glow*tGlow; }
        case 3u: { return lit*scattered; }
        case 4u: { return lit*glow*front; }
        default: {}
    }
    return vec3f(.0020,.0045,.0060)+lit*(glow*tGlow+scattered)+resolved;
}
fn skyStarlightV3(ray: vec3f,pixel: f32) -> vec3f {
    if(instant<13.2) { return skyOriginal(ray,pixel); }
    let next = starlightV3Sky(ray,pixel,smoothstep(14.2,15.8,instant));
    if(instant>=14.6) { return next; }
    return mix(skyOriginal(ray,pixel),next,smoothstep(13.2,14.6,instant));
}
// end starlight-v3

// variant starlight-v4
// Full-frame sweeping Milky Way astrophotography sky:
//   - Continuous diagonal band from lower-left sapphire spiral arm through sculpted golden core
//   - Crisp multi-branch dark Barnard rifts carving deep into dense sparkling star clusters
//   - Subtle photographic H-alpha rose-crimson star-forming knots along rift bays
//   - 10 compositional chromatic hero anchor stars with razor-thin optical diffraction spikes
fn starlightV4Hero(ray: vec3f,px: Pixel,at: vec3f,flux: f32,col: vec3f) -> vec3f {
    let d = screenPixel(at)-px.at;
    let r2 = dot(d,d);
    if(r2>6400. || dot(ray,at)<.5) { return vec3f(0.); }
    let r = sqrt(r2);
    let core = pixelShare(d,.54)*1.85;
    let halo = 1./(3.14159*2.6*2.6*pow(1.+r/2.6,3.));
    let wide = .012/(1.+r2/55.);
    // Diagonal 45-deg optical diffraction cross (sub-pixel razor thin, photographic)
    let u = .7071068*(d.x+d.y);
    let v = .7071068*(d.x-d.y);
    let spLen = mix(10.,22.,saturate((flux-.9)/1.8));
    let sp = .095*(exp(-abs(u)/spLen)*exp(-v*v/.22)+exp(-abs(v)/spLen)*exp(-u*u/.22));
    return flux*(mix(vec3f(1.),col,.28)*core + col*(.22*halo + wide + sp));
}
fn starlightV4Sky(ray: vec3f,pixel: f32,adapt: f32) -> vec3f {
    let dth = 1.6*pixel;
    let g = galactic(ray);
    let dl = g.x-FOCUS_L;
    let warp = .045*(lsNoise(vec3f(g.x*1.9,3.7,2.1))-.5)+.02*(lsNoise(vec3f(g.x*4.3,1.2,6.4))-.5);
    let b = g.y-(FOCUS_B+.02*dl)-warp;

    // Continuous sweeping spiral-arm band across the full frame (no isolated corner smudge).
    let armLong = .56+.44*exp(-pow(dl-.10,2.)/(2.*.62*.62));
    let armLat = exp(-b*b/(2.*.130*.130));
    let broadArm = exp(-b*b/(2.*.23*.23));
    let dlCore = dl-.06;
    let bulge = exp(-dlCore*dlCore/(2.*.19*.19)-b*b/(2.*.082*.082));
    let core = exp(-dlCore*dlCore/(2.*.075*.075)-b*b/(2.*.036*.036));

    // Multi-branch dark Great Rift + Barnard dust lanes carving deep into clouds and stars.
    let mid1 = .014+.032*(2.*dn1(dl*3.8+1.1,3u).x-1.);
    let sh1 = 1./cosh((b-mid1)/.033);
    let mid2 = -.038+.026*(2.*dn1(dl*5.1+4.4,9u).x-1.);
    let sh2 = 1./cosh((b-mid2)/.021);
    let mid3 = .060+.024*(2.*dn1(dl*6.4+7.9,13u).x-1.);
    let sh3 = 1./cosh((b-mid3)/.019);
    let rift1 = sh1*sh1;
    let rift2 = .72*sh2*sh2*smoothstep(.20,.65,dn(vec2f(dl*3.4,b*6.5)+vec2f(4.1,2.3),17u));
    let rift3 = .48*sh3*sh3*smoothstep(.32,.76,dn(vec2f(dl*4.8,b*8.2)+vec2f(1.7,5.9),23u));
    let planeTot = min(1.55,rift1+rift2+rift3);
    let tau0 = 3.85*planeTot*armLong*(1.-.18*core);
    let sigma = mix(.75,1.62,saturate(planeTot));
    let G = dustLog(ray,dth);
    let fil = filaments(ray,G.z,dth);
    let tauR = tau0*exp(sigma*G.x-.5*sigma*sigma*G.y)*(1.+2.5*fil)/3.5;
    let su = sigma*sqrt(max(0.,1.-G.y));
    let m0 = exp(-1.7321*su-.5*su*su);
    let m1 = exp(-.5*su*su);
    let m2 = exp(1.7321*su-.5*su*su);
    let tDust = exp(-tauR*m0)/6.+exp(-tauR*m1)*2./3.+exp(-tauR*m2)/6.;
    let tauEff = -log(max(tDust,1e-6));
    let tGlow = sandwichV3(tauR*m0*REDDEN_V3)/6.+sandwichV3(tauR*m1*REDDEN_V3)*2./3.+sandwichV3(tauR*m2*REDDEN_V3)/6.;
    if(probe) { return vec3f(.05*tDust); }

    // Multi-scale granulated star clouds: sculpted pockets + fine unresolved-star sparkle (never flat fog).
    let gcMacro = ((2.*fbm3(ray*4.8+2.4)-1.)/.242-.72*G.z)/1.25;
    let gcMeso = (2.*fbm3(ray*16.+vec3f(8.3,2.1,5.7))-1.)/.242;
    let aaGran1 = 1.-smoothstep(.20,.46,54.*dth);
    let aaGran2 = 1.-smoothstep(.20,.46,128.*dth);
    let gran1 = 2.*lsNoise(ray*54.+vec3f(3.7,11.2,7.1))-1.;
    let gran2 = 2.*lsNoise(ray*128.+vec3f(19.1,4.3,13.7))-1.;
    let gran = max(.25,1.+.48*aaGran1*gran1+.36*aaGran2*gran2);
    let gc = .70*gcMacro+.48*gcMeso;
    let clouds = clamp(exp(.92*gc-.56),.12,3.4)*gran;

    // Luminous star-cloud banks sweeping smoothly from lower-left sapphire arm to warm golden core.
    let armPockets = 1.+1.18*armLat*(.52+.48*smoothstep(.15,.75,fbm3(ray*6.8+vec3f(1.2,4.8,9.1))))
                     +.52*broadArm*smoothstep(.30,.80,fbm3(ray*9.6+vec3f(5.1,1.7,3.3)));

    let p = vec3f(dot(ray,vec3f(-.7682,0.,.6402)),dot(ray,vec3f(-.1809,.9593,-.2170)),dot(ray,vec3f(.6141,.2825,.7369)));
    let lat = length(p.xz);
    let P0 = vec2f(atan2(p.x,p.z),asin(clamp(p.y,-1.,1.)));
    let cosF = dot(ray,forwardAxis);
    let spacing = 2.*extent.x/(dims.x*zoomFactor);
    let px = Pixel(screenPixel(ray),spacing*spacing*cosF*cosF*cosF,dth);
    let vlim = mix(6.,40.,adapt);
    var resolved = vec3f(0.);
    var glow = vec3f(0.);
    var source = vec3f(0.);
    var layerA = LAYER_A;
    var layerB = LAYER_B;
    for(var j=0u; j<14u; j++){
        let la = layerA[j];
        let lb = layerB[j];
        let vm = la.x+.75;
        let far = smoothstep(5.5,12.5,vm);
        let gain = (1.+lb.x*exp(-abs(b)/lb.y))*lb.z;
        let bulgeShare = 5.4*far*(bulge+1.45*core);
        // Strongly cluster resolved stars inside bright galactic clouds & arms.
        let cloudCluster = mix(1.+.65*armLat,clouds*armPockets,far);
        let local = la.z*gain*armLong*(1.+bulgeShare)*cloudCluster;
        // Rich warm-gold core vs cool sapphire-silver spiral arm star clouds.
        let armBlue = vec3f(.68,.88,1.26);
        let coreGold = vec3f(1.16,.89,.62);
        let cTint = mix(armBlue,coreGold,saturate(bulgeShare/(1.05+bulgeShare)));
        let tint = cTint/dot(cTint,vec3f(.2126,.7152,.0722));
        let light = NIGHT_K*local*la.w*tint;
        source+=light;
        let cell = TAU/lb.w;
        let w = smoothstep(1.2,2.4,cell/dth);
        let occ = local*cell*cell;
        let kept = min(.9,occ)/max(occ,1e-9);
        glow+=light*(1.-w*kept);
        if(w>0. && lat>.05){
            let hot = .62*(1.-.46*bulge);
            resolved+=w*starlightV3Layer(P0,px,lb.w,occ,la.x,la.y,hot,cell/dth<10.,tauEff,vlim,260u+j);
        }
    }

    // Subtle photographic H-alpha rose-crimson star-forming knots & blue reflection wisps along the arm.
    let ha1 = exp(-pow(dl-.08,2.)/(2.*.044*.044)-pow(b+.032,2.)/(2.*.022*.022));
    let ha2 = exp(-pow(dl-.34,2.)/(2.*.056*.056)-pow(b-.028,2.)/(2.*.026*.026));
    let ha3 = exp(-pow(dl-.58,2.)/(2.*.052*.052)-pow(b+.018,2.)/(2.*.026*.026));
    let haTex = smoothstep(.34,.76,fbm3(ray*24.+vec3f(2.1,7.4,4.9)))*(.55+.45*gran);
    let hAlpha = (ha1+.92*ha2+.78*ha3)*haTex*vec3f(.078,.015,.028)*tDust;
    let blueRef = exp(-pow(dl-.46,2.)/(2.*.16*.16)-pow(b-.048,2.)/(2.*.055*.055))
                 *smoothstep(.36,.78,fbm3(ray*16.+vec3f(6.2,1.9,8.4)))*vec3f(.010,.022,.044)*tDust;

    // 10 compositional hero anchor stars distributed across the full 16.0s frame
    // (dl in [-0.15..+0.78], b in [-0.17..+0.20]) with vivid blackbody tints & razor-thin optical spikes.
    let hStars =
        starlightV4Hero(ray,px,sphere(FOCUS_L+.68,FOCUS_B+.04), 2.55,vec3f(.68,.84,1.30)) +
        starlightV4Hero(ray,px,sphere(FOCUS_L+.26,FOCUS_B-.11), 2.30,vec3f(1.26,.80,.44)) +
        starlightV4Hero(ray,px,sphere(FOCUS_L+.44,FOCUS_B+.14), 1.95,vec3f(.76,.92,1.24)) +
        starlightV4Hero(ray,px,sphere(FOCUS_L-.08,FOCUS_B+.11), 2.10,vec3f(1.06,.98,.88)) +
        starlightV4Hero(ray,px,sphere(FOCUS_L+.14,FOCUS_B+.17), 1.55,vec3f(.66,.82,1.32)) +
        starlightV4Hero(ray,px,sphere(FOCUS_L+.56,FOCUS_B-.12), 1.75,vec3f(1.22,.76,.40)) +
        starlightV4Hero(ray,px,sphere(FOCUS_L+.36,FOCUS_B-.01), 1.45,vec3f(.82,.94,1.18)) +
        starlightV4Hero(ray,px,sphere(FOCUS_L+.04,FOCUS_B-.14), 1.65,vec3f(1.14,.90,.66)) +
        starlightV4Hero(ray,px,sphere(FOCUS_L+.74,FOCUS_B+.15), 1.35,vec3f(.74,.88,1.26)) +
        starlightV4Hero(ray,px,sphere(FOCUS_L-.14,FOCUS_B-.06), 1.50,vec3f(1.20,.84,.50));

    let lit = mix(.3,1.,adapt);
    // Gentle shoulder on diffuse glow so the golden core stays rich & sculpted (never flat white fog).
    let rawGlow = glow*tGlow*.95;
    let sculptedGlow = rawGlow/(vec3f(1.)+.65*rawGlow);
    let scattered = .020*(1.-tDust)*source*vec3f(.76,.88,1.14);
    return vec3f(.0011,.0025,.0042)+lit*(sculptedGlow+scattered+hAlpha+blueRef)+1.28*resolved+lit*hStars;
}
fn skyStarlightV4(ray: vec3f,pixel: f32) -> vec3f {
    if(instant<13.2) { return skyOriginal(ray,pixel); }
    let next = starlightV4Sky(ray,pixel,smoothstep(14.2,15.8,instant));
    if(instant>=14.6) { return next; }
    return mix(skyOriginal(ray,pixel),next,smoothstep(13.2,14.6,instant));
}
// end starlight-v4

// Group lit buildings around shared streets, with dark lots between them.
// Keep the grid in the planet frame. Broaden unresolved windows toward
// their mean area before they become single-pixel flashes.
fn district(p: vec2f,fp: f32) -> vec3f {
    let block = vec2u(vec2i(floor(p)));
    let plan = lsHash((block.x+block.y*0x9e3779b9u)+vec4u(0u,31u,113u,417u));
    let lots = p*vec2f(5.,4.);
    let id = vec2u(vec2i(floor(lots)));
    let seed = lsHash((id.x+id.y*0x85ebca6bu)+vec4u(47u,101u,233u,319u));
    let u = fract(lots)-.5;
    let d = u-.34*(seed.yz-.5);
    let r = vec2f(.045,.062)+vec2f(.116,.094)*seed.zy;
    let w = sqrt(r*r+vec2f(25.,16.)*fp*fp);
    let area = r.x*r.y/(w.x*w.y);
    let building = exp2(-dot(d/w,d/w))*area;
    let halo = .099*exp2(-9.*dot(d,d));
    let lit = smoothstep(.68,.98,seed.x+.37*plan.x);
    let brightness = lit*(.055+2.3*pow(seed.w,6.))*(.16+.84*plan.x);
    let tint = mix(vec3f(1.,.53,.23),vec3f(.52,.79,1.),smoothstep(.33,.73,.68*plan.y+.32*seed.z));
    let road = abs(fract(p)-.5)-.444;
    let kerb = min(abs(road.x),abs(road.y));
    let line = sqrt(.000032+fp*fp);
    let street = .00056/line*exp2(-kerb*kerb/(line*line));
    return tint*((building+halo)*brightness+street*plan.z*plan.z*(.25+.75*seed.y));
}

// Only the camera needs derivatives. Reflected rays can occur after
// a material branch and already have a nonzero cone width.
fn orbitSky(ray: vec3f,rough: f32) -> vec3f {
    return orbitRadiance(ray,rough,select(0.,.39*length(fwidth(ray)),rough==0.));
}

fn orbitRadiance(ray: vec3f,rough: f32,pixel: f32) -> vec3f {
    let mu = dot(ray,planetAxis);
    let radius = sqrt(max(1.e-5,1.-planetCos*planetCos));
    let limb = (mu-planetCos)/radius;
    // The metal and the camera see the same sunlit tangent. Convolve each
    // atmospheric layer with the reflected cone at constant line energy.
    let width = sqrt(.00135*.00135+pixel*pixel+.44*rough*rough*rough*rough);
    let t = mu-sqrt(max(0.,(mu-planetCos)*(mu+planetCos)));
    let n = (t*ray-planetAxis)/radius;
    let day = .18+.82*smoothstep(-.36,.64,dot(n,sunDir));
    let forward = pow(max(0.,dot(ray,sunDir)),8.);
    var space: vec3f = vec3f(.006,.012,.014);
    if(rough==0. && limb<width) { space=lsDeep(ray,pixel); }
    var ground: vec3f = vec3f(.029,.046,.052);
    var cloud: f32 = 0.;
    if(limb>0. && rough==0.){
        // Foreshortening comes from the sphere hit. Fade the smallest
        // cloud scales into their mean as the view approaches tangency.
        let q = n*vec3f(23.,54.,23.);
        let a = lsNoise(q);
        let b = lsNoise(2.7*q.yzx+8.1);
        let c = lsNoise(6.1*q.zxy-3.4);
        let d = lsNoise(n*417.);
        let cloudDetail = smoothstep(.0,.038,limb);
        cloud=smoothstep(.34,.76,.33*a+.31*b+mix(.18,.22*c+.14*d,cloudDetail));
        ground=mix(vec3f(.009,.022,.029),vec3f(.094,.115,.119),cloud*cloud);
    }
    var terrain: vec3f = ground*day;
    if(cityLights && limb>0.){
        // Use the ray/sphere intersection in a fixed frame. The camera
        // and metal see the same globe. A rough lobe sees the city mean.
        terrain*=vec3f(.55,.62,.68);
        let grazing = max(.001,mu-t);
        let pitch = t*pixel/grazing;
        if(rough==0. && pitch<.0016){
            let x = vec2f(dot(n,vec3f(.909,.416,0.)),dot(n,vec3f(.094,-.205,.974)));
            let q = mat2x2f(.81,.586,-.586,.81)*x*165.;
            let zone = lsNoise(n*61.)*.54+lsNoise(n*139.+13.)*.32+lsNoise(n*428.)*.14;
            let window = smoothstep(.429,.648,zone)*(1.-.88*cloud)*(1.-smoothstep(.00044,.0016,pitch));
            let town = district(q,165.*pitch)+.62*district(mat2x2f(.962,-.273,.273,.962)*q*2.2,363.*pitch);
            terrain+=window*(town+vec3f(.013,.012,.011));
        }else { terrain+=vec3f(.009,.008,.006); }
    }
    var base: vec3f = mix(space,terrain,smoothstep(-width,width,limb));
    let haze = .037+width;
    let halo = .006+width;
    let sunlight = day*(.84+1.13*forward);
    let h = abs(limb);
    base+=vec3f(.048,.083,.096)*(.037/haze)*sunlight*exp2(-h*(select(2.2,.95,limb>0.))/haze);
    base+=vec3f(.20,.28,.29)*(.006/halo)*sunlight*exp2(-h/halo);
    return base+vec3f(1.68,1.91,1.98)*sunlight*(.00135/width)*exp2(-limb*limb/(width*width));
}

// Compress and advect the side jets in hull coordinates. Use the same camera
// ray as the planet so the two tracks maintain registration in a bank.
fn plume(ray: vec3f,x: f32) -> vec3f {
    let delta = vec2f(x,-.033)-eye.xy;
    let z = dot(delta,ray.xy)/max(.0001,dot(ray.xy,ray.xy));
    let d = -.445-eye.z-ray.z*z;
    if(d<0. || z<0.) { return vec3f(0.); }
    let radial = delta-ray.xy*z;
    let radius = .054+.039*d;
    if(dot(radial,radial)>radius*radius*16.) { return vec3f(0.); }
    let cell = cos(29.*log(1.+d)-.7*instant)*exp(-.91*d);
    let flow = lsNoise(vec3f(radial*24.,7.*(d-1.25*instant)+x));
    let spread = radius*(.91+.11*cell+.34*(flow-.5));
    let r2 = dot(radial,radial)/(spread*spread);
    let core = exp(-3.*r2)*(1.-.65*cell)*(.47+flow);
    let flame = exp(-.84*r2)*(.1+.37*flow);
    return exp(-1.47*d)*(vec3f(1.84,.87,.38)*core+vec3f(.95,.26,.041)*flame);
}
