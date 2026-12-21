// Earth-size rocky planet. Unit directions in the rotating body frame, lengths
// in km. No chart, frame uniforms, texture dependencies or fragment derivatives
// are required by the caller. The returned radiance has no atmosphere on top.

// Rotate successive bands so even a highly oblique slice has no preferred axis.
const GEO_TURN = mat3x3f(.8,.6,0., -.36,.48,.8, .48,-.64,.6);

fn geoHash(seed: vec4u) -> vec4u {
    var h = seed;
    h ^= h >> vec4u(16u);
    h *= 0x7feb352du;
    h ^= h >> vec4u(15u);
    h *= 0x846ca68bu;
    return h ^ (h >> vec4u(16u));
}

// Compact simplex kernels. The fourth byte gives each gradient plane its
// own intercept. Otherwise EVERY simplex vertex lies at sea level and a
// threshold on just one octave prints the lattice. XYZ is d(value)/dp.
fn geoField(p: vec3f) -> vec4f {
    let cell = floor(p + dot(p,vec3f(1./3.)));
    let r = p - cell + dot(cell,vec3f(1./6.));
    // Resolve equal components in x, y, z order.
    let ahead = vec3f(step(r.y,r.x),step(r.z,r.y),1.-step(r.z,r.x));
    let a = min(ahead,1.-ahead.zxy);
    let b = max(ahead,1.-ahead.zxy);
    let u = r - a + 1./6.;
    let v = r - b + 1./3.;
    let w = r - .5;
    let x = vec4f(r.x,u.x,v.x,w.x);
    let y = vec4f(r.y,u.y,v.y,w.y);
    let z = vec4f(r.z,u.z,v.z,w.z);
    let ix = vec3u(vec3i(cell));
    let base = ix.x + ix.y*0x9e3779b9u + ix.z*0x85ebca6bu;
    let d = vec3u(1u,0x9e3779b9u,0x85ebca6bu);
    let h = geoHash(base+vec4u(0u,dot(vec3u(a),d),dot(vec3u(b),d),0x24234425u));
    let gx = vec4f(h & vec4u(255u))*(2./255.)-1.;
    let gy = vec4f((h >> vec4u(8u)) & vec4u(255u))*(2./255.)-1.;
    let gz = vec4f((h >> vec4u(16u)) & vec4u(255u))*(2./255.)-1.;
    let t = vec4f(h >> vec4u(24u))*(2./255.)-1.;
    let plane = gx*x + gy*y + gz*z + .11*t;
    let q = max(vec4f(0.),.5-x*x-y*y-z*z);
    let q3 = 245.*q*q*q;
    let weight = q3*q;
    let slope = -8.*q3*plane;
    return vec4f(dot(weight,gx)+dot(slope,x),dot(weight,gy)+dot(slope,y),
                 dot(weight,gz)+dot(slope,z),dot(weight,plane));
}

// fp is the footprint in lattice units. A kernel is smaller than a cell.
// Once a band falls below sample bandwidth only its zero mean remains.
fn geoBands(p: vec3f, fp: f32, count: u32) -> f32 {
    var q = p;
    var f = fp;
    var gain = 1.;
    var height = 0.;
    for (var j=0u; j<count && f<.36; j++) {
        height += gain*(1.-smoothstep(.13,.36,f))*geoField(q).w;
        q = GEO_TURN*q*2.117 + vec3f(2.8,5.1,1.2);
        f *= 2.117;
        gain *= .57;
    }
    return height;
}

// Mountain height and gradient. Each octave incises the parent from the
// valley floor up. A channel through the parent cuts off its tributaries,
// leaving dark, branching valleys instead of a pile of overlapping ridges.
fn geoRelief(p: vec3f, fp: f32) -> vec4f {
    // A long fold and a shorter fault steer the entire drainage system.
    // Displace the bed once so the smaller ribs share the same bends.
    let fold = geoField(p/164.+4.73);
    let fault = geoField(p/46.+2.86);
    let strike = vec3f(-4.,3.,12.)*(1.-smoothstep(21.,52.,fp));
    let slip = vec3f(3.4,-.8,1.1)*(1.-smoothstep(5.,14.,fp));
    var turn = GEO_TURN;
    var freq = 1./112.;
    var q = turn*(p+strike*fold.w+slip*fault.w)*freq;
    var rock = vec4f(0.,0.,0.,1.);
    var gain = .88;
    for (var j=0u; j<8u && freq*fp<.32; j++) {
        let field = geoField(q);
        // Each tributary bends toward its parent's valley. Asymmetric
        // banks leave a steep scarp and a long dip slope around each cut.
        let slope = transpose(turn)*field.xyz*freq + .58*rock.xyz;
        let s = field.w + .58*(rock.w-1.);
        // The bed narrows on steep slopes even when the parent octave is
        // resolved. Broaden the Lorentzian with the projected pixel and
        // preserve its area, or the shaded bank breaks into isolated dots.
        let ds = slope+dot(slope,strike)*fold.xyz/164.+dot(slope,slip)*fault.xyz/46.;
        let width = sqrt(1.+(7./6.)*fp*fp*dot(ds,ds));
        let cut = width/(width*width+7.*s*s);
        let bank = 1./(1.+abs(s));
        let incision = vec4f((-9.52*s*cut*cut/width-.16*bank*bank)*slope,.68*cut+.16*(1.-s*bank));
        // The mean incised fraction is in the base height.
        let w = gain*(1.-smoothstep(.105,.32,freq*fp));
        let lift = 1.+w*(.405-incision.w);
        rock = vec4f(rock.xyz*lift-w*rock.w*incision.xyz,rock.w*lift);
        gain *= .64;
        freq *= 2.09;
        turn = GEO_TURN*turn;
        q = GEO_TURN*q*2.09 + vec3f(2.12,6.49,1.16);
    }
    // Pull the slope back through the two displacements for the normal.
    let g = rock.xyz + dot(rock.xyz,strike)*fold.xyz/164. + dot(rock.xyz,slip)*fault.xyz/46.;
    return 2.55*vec4f(g,rock.w);
}

// Test the angular height of three progressively coarser sunward ridges.
// At high noon the local cosine alone suffices.
fn geoHorizon(p: vec3f, light: vec3f, mu: f32, fp: f32, belt: f32, height: f32) -> f32 {
    if (mu>.53 || belt<.04 || mu<=0.) { return 1.; }
    var distance = max(2.5,fp);
    var rise = 0.;
    for (var j=0u; j<3u; j++) {
        let next = geoRelief(6371.*normalize(p+distance*light),max(fp,.18*distance));
        rise = max(rise,belt*(next.w-height)/distance - distance/(2.*6371.));
        distance *= 3.;
    }
    return smoothstep(rise-.035,rise+.035,mu);
}

fn geoSite(c: vec2f, salt: u32) -> vec4f {
    let i = vec2u(vec2i(c));
    let h = geoHash(i.x+i.y*0x9e3779b9u+salt+vec4u(0u,31u,113u,417u));
    return vec4f(h >> vec4u(8u))*(1./16777216.);
}

// Area-normalized street lamps. Integrate the Gaussian against a pixel,
// then tend to the cell mean as the spacing becomes subpixel.
fn geoLamps(p: vec2f, fp: f32, density: f32, radius: f32, salt: u32) -> f32 {
    let mean = density*.032;
    if (fp>=.72) { return mean; }
    let h = geoSite(floor(p),salt);
    let d = fract(p)-(.12+.76*h.xy);
    // Radius in cell units. Hold the integral at .0102*pi so a smaller
    // emitter resolves to a sharper point and retains its distant flux.
    let v = radius*radius+.17*fp*fp;
    let activeLot = smoothstep(h.z-.05,h.z+.05,density);
    let peak = activeLot*(.38+3.72*pow(h.w,5.));
    return mix(peak*(.0102/v)*exp(-dot(d,d)/v),mean,smoothstep(.31,.72,fp));
}

// Cluster points along the coast, valley floors and links between towns.
// Regional radii follow a truncated inverse-rank law. Road width expands
// at conserved line energy. The core and its halo have distinct widths.
fn geoDistrict(p: vec2f, fp: f32, route: f32, occupied: f32) -> vec3f {
    let spacing = 104.;
    let cell = p/spacing;
    let first = floor(cell);
    let width = sqrt(2.4+.21*fp*fp);
    var roads = 0.;
    var metro = 0.;
    var core = 0.;
    for (var j=-1; j<=1; j++) {
        for (var k=-1; k<=1; k++) {
            let c = first + vec2f(f32(j),f32(k));
            let h = geoSite(c,0x1c672u);
            let center = c + .08 + .84*h.xy;
            let delta = spacing*(cell-center);
            let rank = .108/(1.108-h.z);
            let r = 6.+28.*rank;
            let d2 = dot(delta,delta);
            let v = r*r+.17*fp*fp;
            let vc = .043*r*r+.17*fp*fp;
            metro += rank*(r*r/v)*exp(-d2/v);
            core += rank*(.043*r*r/vc)*exp(-d2/vc);
            // The trunk road goes to a neighbouring town. Busy junctions
            // support a feeder along a second bearing.
            for (var link=0; link<2; link++) {
                if (link==1 && h.z<.42) { break; }
                let dir = select(vec2f(1.,floor(3.*h.w)-1.),vec2f(0.,1.),link==1);
                let next = c+dir;
                let b = geoSite(next,0x1c672u);
                let ab = spacing*(next+.08+.84*b.xy-center);
                let u = clamp(dot(delta,ab)/dot(ab,ab),0.,1.);
                let off = delta-u*ab;
                roads += (.25+.75*max(rank,b.z*b.z))*exp(-dot(off,off)/(width*width))*(1.55/width);
            }
        }
    }
    let web = (route+1.1*roads)*occupied;
    let glow = occupied*(metro+core);
    let lots = clamp(.032*occupied+1.05*web+2.85*glow,0.,1.);
    // A port or a rail junction can still be resolved after individual
    // streets have blended into their area mean in a grazing view.
    let points = .34*geoLamps(mat2x2f(.6,.8,-.8,.6)*p/21.,fp/21.,lots,.039,0x1481u)
               + .70*geoLamps(p/11.2,fp/11.2,lots,.055,0xda1du)
               + .98*geoLamps(mat2x2f(.8,.6,-.6,.8)*p/4.6,fp/4.6,lots,.083,0xe97au)
               + .88*geoLamps(mat2x2f(.28,-.96,.96,.28)*p/1.9,fp/1.9,lots,.10,0xb14eu);
    // Cool white commercial cores, warmer sparse residential streets.
    // The long atmospheric path filters the blue end of both spectra.
    let hue = mix(vec3f(1.,.77,.43),vec3f(1.,.98,.91),smoothstep(.025,.42,points+glow));
    return hue*((1.65+2.4*glow)*points+.043*web+.024*glow+.31*core*occupied);
}

fn geoSettlements(p: vec3f,n: vec3f,fp: f32,alt: f32,belt: f32,height: f32) -> vec3f {
    let reach = geoBands(p/440.+12.,fp/440.,3u);
    let low = 1.-belt*smoothstep(.45,2.6,height);
    let population = low*(.19+.81*smoothstep(-1.4,.53,reach));
    let channel = geoBands(p/351.+17.,fp/351.,4u);
    let bank = .051+.009*fp;
    let river = (.051/bank)*exp(-channel*channel/(bank*bank));
    let span = .074+.012*fp;
    let shore = (.074/span)*exp(-(alt-.058)*(alt-.058)/(span*span));
    let route = 1.65*shore+1.02*river+.95*belt*(1.-smoothstep(.55,1.25,height));
    // Triplanar population charts are seamless even over the poles. Bend the
    // links over lowland drainage divides before laying individual lamps.
    let q = p + 5.*geoField(p/147.).w*vec3f(.7,-.6,.4)
              + 7.*geoField(p/258.+1.5).w*vec3f(.2,.5,-.9);
    let a = n*n;
    let w = a*a*a*a;
    let weights = w/(w.x+w.y+w.z);
    var lights = vec3f(0.);
    if (weights.x>.001) { lights += weights.x*geoDistrict(q.yz,fp,route,population); }
    if (weights.y>.001) { lights += weights.y*geoDistrict(q.zx,fp,route,population); }
    if (weights.z>.001) { lights += weights.z*geoDistrict(q.xy,fp,route,population); }
    return lights;
}

// Anisotropic Cox–Munk slope density for clean water. Wind speed in m/s,
// local normal perturbations from long waves, unresolved variance retained
// in the short-wave distribution. Schlick F0 for water (IOR 1.333).
fn geoSea(p: vec3f, n: vec3f, view: vec3f, light: vec3f, fp: f32, depth: f32,
          key: vec3f, fill: vec3f) -> vec3f {
    let wind = clamp(4.7+1.8*geoBands(p/510.,fp/510.,4u),1.,13.);
    // Two independent swell directions break up the regular glint that
    // a single slice through the slope lattice would leave on calm water.
    let swell = .8*(1.-smoothstep(.55,2.6,fp));
    let ripple = .6*(1.-smoothstep(.38,1.65,fp));
    let chop = .0037*(swell*geoField(p/7.7).xyz
                     +ripple*(transpose(GEO_TURN)*geoField(GEO_TURN*p/4.9).xyz));
    let m = normalize(n + chop - n*dot(chop,n));
    let drift = cross(vec3f(.21,.37,-.86),m);
    let speed2 = dot(drift,drift);
    let along = drift*inverseSqrt(max(1.e-10,speed2));
    let across = cross(m,along);
    let nv = clamp(dot(m,view),.001,1.);
    let nl = clamp(dot(m,light),0.,1.);
    let h = (light+view)*inverseSqrt(max(1.e-10,dot(light+view,light+view)));
    let nh = clamp(dot(m,h),.08,1.);
    // The visible slope already carries part of the Cox–Munk variance.
    let sigma2 = vec2f(.00316*wind,.003+.00192*wind)-.00037*(swell*swell+ripple*ripple);
    let slope = vec2f(dot(h,along),dot(h,across))/nh;
    let tan2 = max(0.,1.-nh*nh)/(nh*nh);
    // At a calm pole the wind direction is undefined. Take its azimuthal mean.
    let exponent = mix(2.*tan2/(sigma2.x+sigma2.y),dot(slope,slope/sigma2),smoothstep(0.,.01,speed2));
    let pdf = exp(-.5*exponent)/(2.*sqrt(sigma2.x*sigma2.y)*nh*nh*nh*nh);
    let f = .0204+.9796*pow(1.-clamp(dot(view,h),0.,1.),5.);
    let smith = 1./((nv+sqrt(nv*nv+.024*(1.-nv*nv)))*(nl+sqrt(nl*nl+.024*(1.-nl*nl))));
    let glint = f*pdf*nl*smith;
    let reflected = .0204+.9796*pow(1.-nv,5.);
    // Attenuate bottom return through the water column. Deep water retains
    // a weak blue body response while the nearshore shelf returns cyan.
    let albedo = vec3f(.003,.014,.037)+vec3f(.009,.086,.081)*exp(-9.*depth);
    return (1.-reflected)*albedo*(key*nl+fill)+reflected*fill*vec3f(.16,.28,.45)+key*glint;
}

fn planetSurface(n: vec3f, view: vec3f, light: vec3f, fp: f32, shadow: f32, night: f32) -> vec3f {
    let p = n*6371.;
    let alt = geoBands(p/2210.+vec3f(109.82,20.14,33.06),fp/2210.,14u)-.12;
    let edge = .015*pow(max(.05,fp),.76);
    let land = smoothstep(-edge,edge,alt);
    let mu = dot(n,light);
    let day = smoothstep(-.07,.08,mu);
    let key = mix(vec3f(1.,.951,.89),vec3f(.117,.154,.211),night)*shadow*day;
    let sky = mix(vec3f(.006,.010,.018),vec3f(.046,.065,.094),day);
    let fill = mix(sky,vec3f(.016,.025,.049),night);
    var sea = vec3f(0.);
    if (land<1.) { sea = geoSea(p,n,view,light,fp,max(0.,-alt),key,fill); }
    if (land<=0.) { return sea; }

    let fold = (p/1300.+vec3f(9.49,2.99,17.29))*vec3f(1.,1.,1.5);
    let belt = smoothstep(.085,.33,alt)*smoothstep(-.09,1.05,geoBands(fold,fp/1300.,5u));
    let relief = geoRelief(p,fp);
    let slope = (.054+.736*belt)*relief.xyz;
    let m = normalize(n-slope+n*dot(n,slope));
    let snow = smoothstep(1.24,2.95,belt*relief.w);
    let horizon = geoHorizon(p,light,mu,fp,belt,relief.w);
    let stone = mix(vec3f(.058,.065,.056),vec3f(.115,.105,.099),smoothstep(.1,1.8,alt));
    let terrain = mix(stone,vec3f(.79,.84,.89),snow)*(fill+key*horizon*max(0.,dot(m,light)));
    var lamps = vec3f(0.);
    // Do not bleed population through the anti-aliased shoreline. Clouds
    // attenuate this emission on the way OUT, never on the light path in.
    let power = mix(.47*(1.-day),1.,night);
    if (alt>0. && power>0.) {
        lamps = geoSettlements(p,n,fp,alt,belt,relief.w)*power*smoothstep(0.,edge,alt);
    }
    return mix(sea,terrain,land)+lamps;
}

// ---------------------------------------------------------------------------
// Helium variant (iss-night-helium): organic clustered cities, curved road
// filaments, sodium-amber cloud-scatter glow channel, airmass reddening,
// and deeper midnight ocean with moonlit turquoise shelves.
// ---------------------------------------------------------------------------
struct PhSurface {
    base: vec3f,
    city: vec3f,
    cityBlur: f32,
}

struct PhCity {
    direct: vec3f,
    blur: f32,
}

fn phLamps(p: vec2f, fp: f32, density: f32, radius: f32, salt: u32) -> f32 {
    let mean = density*.021;
    if (fp>=.72) { return mean; }
    let h = geoSite(floor(p),salt);
    let d = fract(p)-(.14+.72*h.xy);
    let v = radius*radius+.19*fp*fp;
    let activeLot = smoothstep(h.z-.06,h.z+.06,density);
    let peak = activeLot*(.18+2.9*pow(h.w,6.));
    return mix(peak*(.0092/v)*exp(-dot(d,d)/v),mean,smoothstep(.28,.72,fp));
}

fn phDistrict(p: vec2f, fp: f32, route: f32, occupied: f32) -> vec4f {
    let spacing = 104.;
    let cell = p/spacing;
    let first = floor(cell);
    let width = sqrt(1.9+.21*fp*fp);
    var roads = 0.;
    var feeders = 0.;
    var apron = 0.;
    var metro = 0.;
    var core = 0.;
    for (var j=-1; j<=1; j++) {
        for (var k=-1; k<=1; k++) {
            let c = first + vec2f(f32(j),f32(k));
            let h = geoSite(c,0x1c672u);
            let center = c + .10 + .80*h.xy;
            let delta = spacing*(cell-center);
            // Skew city sizes: quiet rural interiors, rich varied clusters, dominant metro hubs.
            let rawRank = .102/(1.102-h.z);
            let rank = rawRank*smoothstep(.10,.50,h.z);
            let r = 6.5+35.*rawRank;
            // Subtle elliptical footprint so metros read organically, not as sterile circles.
            let ang = h.w*6.283185;
            let ca = cos(ang);
            let sa = sin(ang);
            let rot = vec2f(ca*delta.x-sa*delta.y, sa*delta.x+ca*delta.y)*vec2f(1.,1.32);
            let d2 = dot(rot,rot);
            let vApron = 1.65*r*r+.19*fp*fp;
            let vMetro = .46*r*r+.17*fp*fp;
            let vCore  = .046*r*r+.16*fp*fp;
            apron += rank*(1.65*r*r/vApron)*exp(-d2/vApron);
            metro += rank*(.46*r*r/vMetro)*exp(-d2/vMetro);
            core  += rank*(.046*r*r/vCore)*exp(-d2/vCore);
            // Single natural gently-curved arterial trunk + sparse secondary web.
            for (var link=0; link<2; link++) {
                if (link==1 && h.z<.36) { break; }
                let dir = select(vec2f(1.,floor(3.*h.w)-1.),vec2f(0.,1.),link==1);
                let next = c+dir;
                let b = geoSite(next,0x1c672u);
                let ab = spacing*(next+.10+.80*b.xy-center);
                let abLen2 = max(1.,dot(ab,ab));
                let u = clamp(dot(delta,ab)/abLen2,0.,1.);
                let perp = normalize(vec2f(-ab.y,ab.x));
                let bend = (b.w-.5)*11.*sin(u*3.14159265);
                let off = delta - u*ab - perp*bend;
                let rLink = max(rank,b.z*b.z*smoothstep(.14,.56,b.z));
                let wRoad = width*(.88+.36*rLink);
                roads += (.24+.76*rLink)*exp(-dot(off,off)/(wRoad*wRoad))*(1.55/wRoad);
                if (link==0 && h.z>.52) {
                    // Sparse diagonal spur only from major junctions (avoids symmetric eye-loops).
                    let diag = c + vec2f(0.,select(-1.,1.,h.x>.5));
                    let db = geoSite(diag,0x1c672u);
                    let ad = spacing*(diag+.10+.80*db.xy-center);
                    let ud = clamp(dot(delta,ad)/max(1.,dot(ad,ad)),0.,1.);
                    let offd = delta - ud*ad;
                    let wFeed = sqrt(1.25+.20*fp*fp);
                    feeders += (.16+.55*rLink)*exp(-dot(offd,offd)/(wFeed*wFeed))*1.05/wFeed;
                }
            }
        }
    }
    let web = (route + 1.15*roads + .62*feeders)*occupied;
    let fabric = occupied*(.48*apron + .95*metro + 1.45*core);
    let lots = clamp(.022*occupied + 1.12*web + 2.85*fabric, 0., 1.);
    // Crisp, tiny area-normalized sparks nested inside warm continuous metro fabric.
    let points = .34*phLamps(mat2x2f(.6,.8,-.8,.6)*p/21.,fp/21.,lots,.034,0x1481u)
               + .74*phLamps(p/11.0,fp/11.0,lots,.048,0xda1du)
               + 1.05*phLamps(mat2x2f(.8,.6,-.6,.8)*p/4.6,fp/4.6,lots,.070,0xe97au)
               + .82*phLamps(mat2x2f(.28,-.96,.96,.28)*p/1.95,fp/1.95,lots,.086,0xb14eu);
    let intensity = (.85+2.35*fabric)*points + .068*web + .088*occupied*apron + .26*occupied*metro + .72*occupied*core;
    // Rich sodium-amber outskirts -> luminous golden-ivory metro hubs.
    let heat = smoothstep(.03,.52,fabric + .55*points);
    let hue = mix(vec3f(1.,.65,.27),mix(vec3f(1.,.86,.58),vec3f(1.,.96,.85),smoothstep(.38,1.0,heat)),heat);
    let blur = occupied*(.26*apron + .58*metro + .92*core) + .11*web;
    return vec4f(hue*intensity, blur);
}

fn phSettlements(p: vec3f, n: vec3f, view: vec3f, fp: f32, alt: f32, belt: f32, height: f32) -> PhCity {
    // Keep vast rural interiors genuinely quiet while letting lowland valleys & basins shine.
    let reach = geoBands(p/420.+12.,fp/420.,3u);
    let low = 1.-belt*smoothstep(.34,2.15,height);
    let popBase = smoothstep(-.92,.62,reach);
    let population = low*(.075+.925*pow(popBase,1.25));
    // Non-uniform coastlines: busy harbor arcs glow brilliantly while remote headlands stay dark.
    let coastCluster = smoothstep(-.36,.52,geoBands(p/310.+vec3f(3.7,9.2,5.1),fp/310.,3u));
    let coastHarbor = smoothstep(-.05,.76,geoBands(p/145.+vec3f(-4.3,2.8,7.6),fp/145.,2u));
    let span = .070+.012*fp;
    let shore = (.070/span)*exp(-(alt-.052)*(alt-.052)/(span*span));
    let shoreMod = .12 + 2.35*coastCluster*(.32+.68*coastHarbor);
    // River corridors feed luminous valley webs inland.
    let channel = geoBands(p/351.+17.,fp/351.,4u);
    let bank = .048+.009*fp;
    let river = (.048/bank)*exp(-channel*channel/(bank*bank));
    let valleyMod = .26 + .74*smoothstep(-.35,.50,reach);
    let route = shore*shoreMod + 1.15*river*valleyMod + .68*belt*(1.-smoothstep(.45,1.12,height))*coastCluster;
    // Domain-warp triplanar charts subtly so arterial corridors follow terrain contours.
    let q = p + 9.*geoField(p/170.).w*vec3f(.7,-.6,.4)
              + 10.*geoField(p/280.+1.5).w*vec3f(.2,.5,-.9);
    let a = n*n;
    let w = a*a*a*a;
    let weights = w/(w.x+w.y+w.z);
    var acc = vec4f(0.);
    if (weights.x>.001) { acc += weights.x*phDistrict(q.yz,fp,route,population); }
    if (weights.y>.001) { acc += weights.y*phDistrict(q.zx,fp,route,population); }
    if (weights.z>.001) { acc += weights.z*phDistrict(q.xy,fp,route,population); }
    // Selective atmospheric reddening toward the grazing limb.
    let muView = max(dot(n,view),.075);
    let airmass = clamp(1./muView,1.,12.);
    let amberShift = mix(vec3f(1.),vec3f(1.,.78,.46),smoothstep(1.8,7.2,airmass));
    return PhCity(acc.rgb*amberShift, acc.w);
}

fn phSurface(n: vec3f, view: vec3f, light: vec3f, fp: f32, shadow: f32, night: f32) -> PhSurface {
    let p = n*6371.;
    let alt = geoBands(p/2210.+vec3f(109.82,20.14,33.06),fp/2210.,14u)-.12;
    let edge = .015*pow(max(.05,fp),.76);
    let land = smoothstep(-edge,edge,alt);
    let mu = dot(n,light);
    let day = smoothstep(-.07,.08,mu);
    // Slightly softer moonlight shadows so alpine relief stays readable without crunch.
    let softShadow = mix(1.,shadow,mix(1.,.65,night));
    let key = mix(vec3f(1.,.951,.89),vec3f(.125,.168,.235),night)*softShadow*day;
    let sky = mix(vec3f(.006,.010,.018),vec3f(.046,.065,.094),day);
    let fill = mix(sky,vec3f(.017,.028,.056),night);
    var sea = vec3f(0.);
    if (land<1.) {
        let baseSea = geoSea(p,n,view,light,fp,max(0.,-alt),key,fill);
        // Subtle jade-turquoise shoals under moonlight (like ISS Bahamas/Caribbean passes).
        let shelf = exp(-10.5*max(0.,-alt))*smoothstep(-.35,.0,alt);
        sea = baseSea + vec3f(.004,.024,.026)*shelf*(key*.65+fill);
    }
    var terrain = sea;
    var cityDirect = vec3f(0.);
    var cityBlur = 0.;
    if (land>0.) {
        let fold = (p/1300.+vec3f(9.49,2.99,17.29))*vec3f(1.,1.,1.5);
        let belt = smoothstep(.085,.33,alt)*smoothstep(-.09,1.05,geoBands(fold,fp/1300.,5u));
        let relief = geoRelief(p,fp);
        let slope = (.054+.736*belt)*relief.xyz;
        let m = normalize(n-slope+n*dot(n,slope));
        let snow = smoothstep(1.20,2.85,belt*relief.w);
        let horizon = geoHorizon(p,light,mu,fp,belt,relief.w);
        let stone = mix(vec3f(.050,.058,.052),vec3f(.102,.096,.094),smoothstep(.1,1.8,alt));
        let litTerrain = mix(stone,vec3f(.75,.83,.92),snow)*(fill+key*horizon*max(0.,dot(m,light)));
        terrain = mix(sea,litTerrain,land);
        let power = mix(.47*(1.-day),1.,night);
        if (alt>-.02 && power>0.) {
            let city = phSettlements(p,n,view,fp,max(0.,alt),belt,relief.w);
            cityDirect = city.direct*power*smoothstep(0.,edge,alt);
            // Smooth skyglow bleeds gently across nearby coastal clouds.
            cityBlur = city.blur*power*smoothstep(-.02,.015,alt);
        }
    } else if (alt>-.02 && night>0.) {
        let city = phSettlements(p,n,view,fp,0.,0.,0.);
        cityBlur = city.blur*night*smoothstep(-.02,.005,alt);
    }
    return PhSurface(terrain, cityDirect, cityBlur);
}

// A town supports a compact station, a wider residential catchment and
// light along the line to a larger neighbour. Choose at most one uphill
// link per town by population rank. Strict ascent precludes cycles, and
// no zero contour of sea level or noise is used as a luminous road.
fn geoRail(p:vec2f, fp:f32) -> vec4f {
    let cell = p/82.;
    let first = floor(cell);
    var sum = vec4f(0.);
    let blur = .17*fp*fp;
    for (var y=-1; y<=1; y++) {
        for (var x=-1; x<=1; x++) {
            let c = first+vec2f(f32(x),f32(y));
            let seed = geoSite(c,0x1c672u);
            let centre = c+.095+.81*seed.xy;
            let d = 82.*(cell-centre);
            let rank = .16/(1.16-seed.z);
            let r = 7.+34.*rank;
            let d2 = dot(d,d);
            let v = r*r*vec3f(.035,.59,1.52);
            let towns = rank*(v/(v+blur))*exp(-d2/(v+blur));
            // Rotate the search about each station. Intermittent,
            // short commuter spurs break up the long traffic lanes.
            let stepDir = select(-1.,1.,seed.w>.5);
            let dir = select(vec2f(1.,stepDir),vec2f(0.,stepDir),seed.x>.43);
            var link = 0.;
            for (var i=0; i<3; i++) {
                let adj = c+select(dir,vec2f(stepDir,f32(i-1)),i>0);
                let h = geoSite(adj,0x1c672u);
                if h.z<=seed.z { continue; }
                let ab = 82.*(adj+.095+.81*h.xy-centre);
                let t = saturate(dot(d,ab)/dot(ab,ab));
                let lateral = d-t*ab;
                let dRoad = dot(lateral,lateral);
                let widths = vec2f(.37,12.)+blur;
                let lanes = sqrt(vec2f(.37,12.)/widths)*exp(-dRoad/widths);
                link = (.25+.75*h.z)*dot(lanes,vec2f(1.,.27));
                break;
            }
            sum += vec4f(towns,link);
        }
    }
    return sum;
}

fn geoNetwork(p:vec3f, n:vec3f, fp:f32, alt:f32, belt:f32, height:f32) -> PhCity {
    let reach = geoBands(p/440.+12.,fp/440.,3u);
    let low = 1.-belt*smoothstep(.45,2.34,height);
    let hub = smoothstep(-.82,.61,reach);
    let parcels = geoBands(p/59.+7.16,fp/59.,4u);
    let yards = smoothstep(-.76,1.12,parcels);
    let district = smoothstep(-.84,1.32,geoBands(p/156.+3.85,fp/156.,3u));
    // Ports occupy selected lowland *areas* behind the shore. Even a
    // populous coastal region leaves stretches of dark water frontage.
    let port = (1.-smoothstep(.016,.29,alt))*district*district;
    let valley = belt*(1.-smoothstep(.45,1.43,height));
    let q = p + 6.*geoField(p/129.).w*vec3f(.7,-.6,.4)
              + 2.3*geoBands(p/48.+1.5,fp/48.,3u)*vec3f(.24,.52,-.9);
    let a = n*n;
    let w = a*a*a*a;
    let weights = w/(w.x+w.y+w.z);
    var rail = vec4f(0.);
    var points = 0.;
    for (var i=0; i<3; i++) {
        if weights[i]<=.001 { continue; }
        let chart = vec2f(q[(i+1)%3],q[(i+2)%3]);
        let town = geoRail(chart,fp);
        let density = low*(.10+.90*hub)*(.018+.35*district*yards+1.6*port+.98*valley+
                       3.2*town.y+.62*town.z+1.24*town.w);
        // Lamps stay in the undeformed chart. Warping the lot lattice
        // along with the railways stretches individual lamps into dashes.
        let s = vec2f(p[(i+1)%3],p[(i+2)%3]);
        let lots = saturate(density*(.17+1.38*yards)+.42*town.x*low);
        let lights = .29*geoLamps(mat2x2f(.6,.8,-.8,.6)*s/17.,fp/17.,lots,.041,0x1481u)
                    +.66*geoLamps(s/8.7,fp/8.7,lots,.055,0xda1du)
                    +.98*geoLamps(mat2x2f(.8,.6,-.6,.8)*s/4.3,fp/4.3,lots,.078,0xe97au)
                    +.92*geoLamps(mat2x2f(.28,-.96,.96,.28)*s/1.75,fp/1.75,lots,.094,0xb14eu);
        points += weights[i]*lights;
        rail += weights[i]*town;
    }
    let built = low*(.12+.88*hub);
    let nucleus = built*rail.x;
    let suburb = built*(rail.y+.24*rail.z+.27*port);
    let fabric = (.22+1.36*yards)*(.74+.26*district);
    let line = built*rail.w*(.22+.78*yards);
    let heat = smoothstep(.045,.67,.62*points+suburb+1.3*nucleus);
    let hue = mix(vec3f(1.,.64,.29),vec3f(1.,.975,.84),heat);
    let energy = points*(1.94+2.85*suburb)+.12*line+fabric*(.102*suburb+.83*nucleus);
    return PhCity(hue*energy, .66*nucleus+.36*suburb+.044*line);
}

// Return cloud-free direct light and the lower-frequency upward flux
// separately. The latter is integrated over blocks, never individual lamps.
fn geoBasin(n:vec3f, view:vec3f, light:vec3f, fp:f32, shadow:f32, night:f32) -> PhSurface {
    let p = n*6371.;
    let alt = geoBands(p/2210.+vec3f(109.82,20.14,33.06),fp/2210.,14u)-.12;
    let edge = .015*pow(max(.05,fp),.76);
    let land = smoothstep(-edge,edge,alt);
    let key = mix(vec3f(1.,.967,.936),vec3f(.149,.187,.248),night)*shadow;
    let fill = mix(vec3f(.053,.079,.14),vec3f(.012,.023,.045),night);
    var out = PhSurface(vec3f(0.),vec3f(0.),0.);
    if land<1. {
        let depth = max(0.,-alt);
        let reef = smoothstep(-.5,1.52,geoBands(p/114.+2.38,fp/114.,3u));
        let bottom = exp(-7.2*depth)*reef*vec3f(.008,.142,.103);
        out.base = geoSea(p,n,view,light,fp,depth,key,fill) + bottom*(fill+key*max(0.,dot(n,light)));
    }
    if land<=0. { return out; }
    let fold = (p/1300.+vec3f(9.49,2.99,17.29))*vec3f(1.,1.,1.5);
    let belt = smoothstep(.085,.33,alt)*smoothstep(-.09,1.05,geoBands(fold,fp/1300.,5u));
    let relief = geoRelief(p,.81*fp);
    let slope = (.078+1.45*belt)*relief.xyz;
    let m = normalize(n-slope+n*dot(n,slope));
    // Exposed faces retain rock. Collect snow on the shoulders above
    // the incision network and keep the valley bottoms dark.
    let drift = .24*geoBands(p/18.4,fp/18.4,4u);
    let snow = smoothstep(1.43,3.14,belt*(relief.w+drift)-.36*length(slope));
    let stone = mix(vec3f(.041,.050,.053),vec3f(.136,.120,.099),smoothstep(.06,1.6,alt));
    let terrain = mix(stone,vec3f(.82,.88,.96),snow)*(fill+key*max(0.,dot(m,light)));
    out.base = mix(out.base,terrain,land);
    if night>0. && alt>0. {
        let city = geoNetwork(p,n,fp,alt,belt,relief.w);
        out.city = city.direct*smoothstep(0.,edge,alt);
        out.cityBlur = city.blur*land;
    }
    return out;
}

// Rail lamps use the same rank graph and the same bent coordinates as
// geoNetwork. Resolve a separate line source so its flux does not depend
// on whether a subpixel industrial lot happened to get a lamp.
fn geoRailLight(p:vec3f, n:vec3f, fp:f32, belt:f32) -> f32 {
    let q = p + 6.*geoField(p/129.).w*vec3f(.7,-.6,.4)
              + 2.3*geoBands(p/48.+1.5,fp/48.,3u)*vec3f(.24,.52,-.9);
    let a = n*n;
    let w = a*a*a*a;
    let weights = w/(w.x+w.y+w.z);
    var rail = 0.;
    for (var i=0; i<3; i++) {
        if weights[i]<=.001 { continue; }
        let chart = vec2f(q[(i+1)%3],q[(i+2)%3]);
        rail += weights[i]*geoRail(chart,fp).w;
    }
    // Continue through low passes on the floor of the parent incision
    // in geoRelief. Convert the field value to a local distance in km.
    var passLight = 0.;
    if belt>.04 {
        let strike = vec3f(-4.,3.,12.)*(1.-smoothstep(21.,52.,.81*fp));
        let slip = vec3f(3.4,-.8,1.1)*(1.-smoothstep(5.,14.,.81*fp));
        let bed = p+strike*geoField(p/164.+4.73).w+slip*geoField(p/46.+2.86).w;
        let channel = geoField(GEO_TURN*bed/112.);
        let d = 112.*channel.w/max(1.,length(channel.xyz));
        let width = sqrt(.54+.17*fp*fp);
        passLight = belt*exp(-d*d/(width*width))*.73/width;
    }
    let traffic = smoothstep(-1.2,.72,geoBands(p/440.+12.,fp/440.,3u));
    return (.25+.75*traffic)*(.31*rail+.21*passLight);
}

// Relight the marine basin without moving the shore, reefs, faults or snow.
// Water gets a narrow lunar reflection. A brighter diffuse sky on the rock
// keeps the two materials distinct even outside the reflection path.
fn geoMoonCoast(n:vec3f, view:vec3f, light:vec3f, fp:f32, shadow:f32) -> PhSurface {
    let p = n*6371.;
    let alt = geoBands(p/2210.+vec3f(109.82,20.14,33.06),fp/2210.,14u)-.12;
    let edge = .015*pow(max(.05,fp),.76);
    let land = smoothstep(-edge,edge,alt);
    let mu = max(0.,dot(n,light));
    var out = PhSurface(vec3f(0.),vec3f(0.),0.);
    if land<1. {
        let depth = max(0.,-alt);
        let reef = smoothstep(-.5,1.52,geoBands(p/114.+2.38,fp/114.,3u));
        let bottom = exp(-7.2*depth)*reef*vec3f(.008,.142,.103);
        let beam = vec3f(.039,.068,.119)*shadow;
        let sky = vec3f(.015,.024,.053);
        out.base = geoSea(p,n,view,light,fp,depth,beam,sky)+bottom*(sky+beam*mu);
    }
    if land<=0. { return out; }
    let fold = (p/1300.+vec3f(9.49,2.99,17.29))*vec3f(1.,1.,1.5);
    let belt = smoothstep(.085,.33,alt)*smoothstep(-.09,1.05,geoBands(fold,fp/1300.,5u));
    let relief = geoRelief(p,.81*fp);
    let slope = (.078+1.45*belt)*relief.xyz;
    let m = normalize(n-slope+n*dot(n,slope));
    let drift = .24*geoBands(p/18.4,fp/18.4,4u);
    let snow = smoothstep(1.43,3.14,belt*(relief.w+drift)-.36*length(slope));
    let valley = smoothstep(-1.2,1.2,geoBands(p/149.+3.85,fp/149.,5u)-.55*alt);
    let ground = mix(vec3f(.082,.098,.11),vec3f(.164,.183,.096),valley);
    let beam = vec3f(.157,.196,.273)*shadow*max(0.,dot(m,light));
    let rock = mix(ground,vec3f(.82,.88,.96),snow)*(beam+vec3f(.016,.024,.042));
    out.base = mix(out.base,rock,land);

    if alt>0. {
        let city = geoNetwork(p,n,fp,alt,belt,relief.w);
        let habitable = smoothstep(0.,edge,alt)*(1.-smoothstep(1.02,1.55,belt*relief.w));
        // On inhabited shores a thin line of quays follows the high-water
        // mark. Broaden it by the sample cone at conserved integrated power.
        let width = sqrt(.0016+edge*edge);
        let d = (alt-.036)/width;
        let quay = exp(-d*d)*(.04/width)*smoothstep(.004,.083,city.blur);
        let route = geoRailLight(p,n,fp,belt)+.17*quay;
        out.city = habitable*(city.direct*vec3f(1.14,1.10,.96)+vec3f(1.,.61,.247)*route);
        out.cityBlur = habitable*(city.blur+.28*route);
    }
    return out;
}
