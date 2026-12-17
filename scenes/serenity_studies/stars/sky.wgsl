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
fn lsDeep(ray: vec3f,pixel: f32) -> vec3f {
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
