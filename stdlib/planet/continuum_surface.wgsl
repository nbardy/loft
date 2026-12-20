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
