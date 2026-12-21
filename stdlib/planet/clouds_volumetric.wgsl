// Planet-centred km in the body's rotating frame. No textures, derivatives
// or screen coordinates. Add radiance to transmittance * surface radiance.
// Apply shadow to direct illumination only, before adding any city light.
struct PlanetClouds {
    radiance: vec3f,
    transmittance: f32,
    shadow: f32,
}

// Four corners of the enclosing simplex. The gradient of the same compact
// kernel supplies a stream function for the wind. Its support ends at the
// neighbouring tetrahedron's face, so switching tetrahedra adds no step.
fn wcCell(c: vec3f) -> u32 {
    let b = vec3u(vec3i(c));
    return b.x + b.y*0x9e3779b9u + b.z*0x85ebca6bu;
}

fn wcJet(q: vec3f) -> vec4f {
    let i = floor(q + dot(q, vec3f(1./3.)));
    let a = q - i + dot(i, vec3f(1./6.));
    // Consistent tie order also on the line a.x == a.y == a.z.
    let rank = vec3f(step(a.y,a.x), step(a.z,a.y), 1.-step(a.z,a.x));
    let j = min(rank, 1.-rank.zxy);
    let k = max(rank, 1.-rank.zxy);
    let p = transpose(mat4x3f(a, a-j+1./6., a-k+1./3., a-.5));
    var h = wcCell(i) + vec4u(0u, wcCell(j), wcCell(k), wcCell(vec3f(1.)));
    h ^= h >> vec4u(16u);
    h *= 0x7feb352du;
    h ^= h >> vec4u(15u);
    h *= 0x846ca68bu;
    h ^= h >> vec4u(16u);
    // Signed, unit-RMS gradient vectors from independent bytes.
    let x = vec4f(h & vec4u(255u)) / 127.5 - 1.;
    let y = vec4f((h >> vec4u(8u)) & vec4u(255u)) / 127.5 - 1.;
    let z = vec4f((h >> vec4u(16u)) & vec4u(255u)) / 127.5 - 1.;
    let kernel = max(vec4f(0.), .5 - p[0]*p[0] - p[1]*p[1] - p[2]*p[2]);
    let proj = p[0]*x + p[1]*y + p[2]*z;
    // Density 2 corners per unit volume. Integral of the squared
    // corner response gives RMS 0.00361, or 4.47 per axis after scaling
    // and differentiating. Keep coverage thresholds in standard deviations.
    let w3 = 277.*kernel*kernel*kernel;
    let w4 = w3*kernel;
    let d = mat3x4f(x,y,z);
    let grad = transpose(d)*w4 - transpose(p)*(8.*w3*proj);
    return vec4f(dot(w4,proj), grad);
}

// Rotate between octaves. Return the resolved field and the variance
// rejected by the pixel footprint. Feeding both into the condensation
// threshold retains broken, subpixel clouds as fractional coverage.
fn wcSpectrum(q: vec3f, width: f32, decay: f32, octaves: i32) -> vec2f {
    let turn = mat3x3f(.00,.80,.60, -.80,.36,-.48, -.60,-.48,.64);
    var u = q;
    var footprint = width;
    var amp = 1.;
    var sum = vec2f(0.);
    for (var i=0; i<octaves; i++) {
        let weight = 1.-smoothstep(.18,.46,footprint);
        if weight>0. { sum.x += amp*weight*wcJet(u).x; }
        sum.y += amp*amp*(1.-weight*weight);
        amp *= decay;
        footprint *= 2.13;
        u = turn*u*2.13 + vec3f(7.37,-3.21,4.63);
    }
    return sum;
}

fn wcTwist(n: vec3f, axis: vec3f, radius: f32, spin: f32) -> vec3f {
    let d = n-axis;
    let angle = spin*exp(-dot(d,d)/(radius*radius));
    let t = n - axis*dot(axis,n);
    return n + (cos(angle)-1.)*t + sin(angle)*cross(axis,t);
}

// C-infinity smooth filament crest around zero-crossings (no abs() cusp shimmer).
fn wcFilament(x: f32, sharpness: f32) -> f32 {
    return exp(-sharpness*x*x);
}

// Local tangent wind unit vector with smooth pole fallback.
fn wcWindDir(n: vec3f, pole: vec3f) -> vec3f {
    let t = cross(pole, n);
    let len2 = dot(t, t);
    return t*inverseSqrt(max(1.e-5, len2));
}

// Dual-lobe Henyey-Greenstein phase for forward Mie silver lining.
fn wcPhase(cosTheta: f32) -> f32 {
    let invBroad = inverseSqrt(max(.09, 1.3136 - 1.12*cosTheta));
    let invTight = inverseSqrt(max(.0256, 1.7056 - 1.68*cosTheta));
    let hgBroad = .6864*invBroad*invBroad*invBroad;
    let hgTight = .2944*invTight*invTight*invTight;
    return .62*hgBroad + .38*hgTight;
}

// Beer-Powder multi-scattering response: brightens thin sunlit turrets and
// deepens self-shadowing troughs so clouds sculpt volumetrically instead of
// flattening to mid-grey slabs.
fn wcPowder(tau: f32, cosTheta: f32) -> f32 {
    let forward = .5 + .5*saturate(cosTheta);
    let powder = 1. - exp(-2.35*tau);
    return mix(1., .68 + .82*powder, .42 + .35*forward);
}

const WC_RADIUS = 6371.;
const WC_HEIGHT = vec3f(2.,6.,12.);
const WC_DEPTH = vec3f(1.6,3.6,2.);

// Area fraction and vertical optical depth *within* the cloudy fraction.
// Only synoptic fronts travel through the full cyclone. Mesoscale streets,
// cumulus popcorn and edge erosion condense locally so shear can't smear
// every scale, while keeping orbital-scale breakup crisp (no flat grey sheets).
fn wcColumn(p: vec3f, layer: i32, fp: f32) -> vec2f {
    let pole = normalize(vec3f(.27,.22,.94));
    let n = normalize(p);
    let local = WC_RADIUS*n;
    let wind = wcWindDir(n, pole);
    let perp = cross(n, wind);
    if layer==0 {
        // Synoptic moisture envelopes leave broad clear-ocean corridors.
        let humidity = wcJet(local/420. + 13.1).x
                     + .64*wcJet(local/132. - 2.27).x
                     + .32*wcJet(local/64. + vec3f(3.7,-1.9,5.4)).x;
        let wet = smoothstep(-.30, 1.56, humidity);
        if wet<=0. { return vec2f(0.); }
        // Mesoscale trade-wind streets & cellular voids stay resolved even at
        // oblique orbital angles, preventing flat uniform grey stratus patches.
        let drift = 1.4*cross(n, wcJet(local/112. + 9.84).yzw);
        let q = local + drift;
        let alongWind = dot(q, wind);
        let acrossWind = dot(q, perp);
        let streetCoord = (q + .46*wind*alongWind)/78.;
        let streetJet = wcSpectrum(streetCoord + vec3f(5.1,-2.8,1.7), fp/62., .72, 4);
        let cellBreak = wcSpectrum(q/52. + vec3f(-4.3,6.1,2.4), fp/52., .70, 3);
        let cellVoid = 1. - .76*wcFilament(cellBreak.x + .25*acrossWind/140., 2.8);
        let mesoW = sqrt(.22 + .88*min(streetJet.y, 1.3));
        let meso = smoothstep(.28 - mesoW, .84 + mesoW, streetJet.x + .48*wet)*cellVoid;
        if meso<=.002 { return vec2f(0.); }
        // Fine boundary-layer cumulus popcorn & ragged turret skirts. Zero
        // flat milky base floor so clear lanes between towers stay dark.
        let rolls = wcSpectrum(q/17.5 + vec3f(2.1,8.3,-4.7), fp/17.5, .79, 5);
        let w = sqrt(.18 + .95*min(rolls.y, 1.25));
        let tops = smoothstep(1.66 - w, 1.66 + w, rolls.x + .98*wet + .50*meso);
        let cover = saturate(wet*meso*tops);
        // Core thickness rises sharply inside turrets while rims stay wispy.
        let core = smoothstep(.14, .88, tops*wet + .26*max(0., rolls.x));
        let tau = .12 + 2.65*core*meso;
        return vec2f(cover, tau);
    }
    // The surface curl of a scalar is tangent and divergence free.
    let cyclone = normalize(vec3f(-.126,1.,.185));
    let v = wcTwist(n,cyclone,.043,2.25);
    let flow = cross(v,wcJet(v*5.7 + 2.84).yzw);
    let a = v*WC_RADIUS + 4.6*flow;
    let b = a + .78*cross(v,wcJet(a/205. + 9.84).yzw);
    let across = pole*dot(b,pole);
    if layer==1 {
        let d = length(n-cyclone)*WC_RADIUS;
        let ascent = exp(-d*d/76000.)*smoothstep(21.,58.,d);
        // Honest footprint scaling retains mid-deck filamentary breakup toward the limb.
        let air = wcSpectrum((b + .54*across)/490., fp*1.08/490., .75, 7);
        // Mesoscale altocumulus breakup bridges synoptic air and fine turret rag.
        let meso = wcSpectrum((b + .40*across)/92. + vec3f(4.2,-1.6,7.1), fp*1.12/92., .72, 4);
        let rag = wcSpectrum((local + .38*wind*dot(local,wind))/21.5, fp/21.5, .72, 4);
        let w = sqrt(.48 + 1.05*min(air.y + .42*meso.y + .28*rag.y, 1.65));
        let water = air.x + .90*ascent + .48*meso.x + .48*rag.x;
        let cover = smoothstep(2.14 - w, 2.14 + w, water);
        let inner = smoothstep(1.30, 3.85, water);
        // Internal banded relief keeps wide decks sculptural instead of flat grey plates.
        let billow = .60 + .40*smoothstep(-.85, 1.05, meso.x + .58*rag.x);
        return vec2f(cover, (.065 + .92*inner)*billow);
    }
    // Cirrus outflow: sweeping curl-advected mares'-tail streaks and gossamer
    // ice filaments aligned to the local upper-level jet.
    let lee = b + 96.*cross(pole, v);
    let ice = .12 + .88*smoothstep(-.48, 1.38, wcJet(lee/590. + 3.9).x);
    let shearCoord = (lee + 2.6*wind*dot(lee, wind))/174.;
    let s = wcSpectrum(shearCoord, fp*1.85/174., .78, 6);
    let fall = wcSpectrum((local + 1.65*wind*dot(local, wind))/35., fp*1.40/35., .74, 4);
    // Crisp C-infinity silk threads etched inside whisper-thin cirrus veils.
    let thread = wcFilament(s.x + .46*fall.x, 4.2);
    let w = sqrt(.76 + 1.05*min(s.y + .34*fall.y, 1.55));
    let veil = smoothstep(1.06 - w, 1.06 + w, s.x + .52*fall.x);
    let cover = saturate(ice*(.36*veil + .72*thread*smoothstep(-.40, .70, s.x + .32*fall.x)));
    let tau = .026 + .128*clamp(veil + .52*thread, 0., 1.2) + .022*clamp(fall.x, -1.2, 1.4);
    return vec2f(cover, tau);
}

// Average transmittance, not opacity's exponent. A ray at grazing
// incidence through 10% broken cloud must still leave 90% open sky.
fn wcOpacity(column: vec2f, slant: f32) -> f32 {
    return column.x*(1.-exp(-slant*column.y));
}

// March the actual ray toward the source through each overlying shell.
// Integrate one column over the spherical chord, including the large
// horizontal offset at sunrise. Sharper shadow footprint retains crisp
// offset cloud shadows on sunlit ocean glint and lower cloud decks.
fn wcSun(p: vec3f, light: vec3f, first: i32, fp: f32) -> f32 {
    let b = dot(p,light);
    let impact2 = dot(p,p)-b*b;
    if b<0. && impact2<WC_RADIUS*WC_RADIUS { return 0.; }
    let shadowFp = min(fp, 4.8)*.46;
    var visibility = 1.;
    for (var i=first; i<3; i++) {
        let r = WC_RADIUS + WC_HEIGHT[i];
        let exitD = sqrt(max(0.,r*r-impact2));
        let q = p + (exitD-b)*light;
        let slant = min(4.6, r/max(exitD,1.));
        visibility *= 1.-wcOpacity(wcColumn(q,i,shadowFp),slant);
    }
    return visibility;
}

// Observer outside all three decks. Pixel is the camera ray cone angle
// in radians. Night changes the illuminant, never the weather or shadow.
fn planetClouds(origin: vec3f, ray: vec3f, light: vec3f, pixel: f32, night: f32) -> PlanetClouds {
    var result = PlanetClouds(vec3f(0.),1.,1.);
    let centre = -dot(origin,ray);
    let impact = length(cross(origin,ray));
    if centre<=0. || impact>=WC_RADIUS+13. { return result; }
    let cosTheta = dot(ray, light);
    let phase = wcPhase(cosTheta);
    // Crisp silvery-blue moonlight instead of muddy slate-grey.
    let tint = mix(vec3f(.99,1.,1.05),vec3f(.124,.168,.242),night);
    for (var i=2; i>=0; i--) {
        let r = WC_RADIUS + WC_HEIGHT[i];
        let depth = WC_DEPTH[i];
        let top = r+.5*depth;
        let base = r-.5*depth;
        let outer = sqrt(max(0.,(top-impact)*(top+impact)));
        let inner = sqrt(max(0.,(base-impact)*(base+impact)));
        if outer<=inner { continue; }
        // Midpoint quadrature in distance, not altitude. The chord
        // shrinks continuously to zero when the ray grazes a deck.
        let travel = centre-.5*(outer+inner);
        let p = origin + travel*ray;
        let n = normalize(p);
        let slant = (outer-inner)/depth;
        let fp = travel*pixel*sqrt(max(1.,slant));
        let cloud = wcColumn(p,i,fp);
        if cloud.x<=0. { continue; }
        let opacity = wcOpacity(cloud,slant);
        let mu = dot(n,light);
        let sun = wcSun(p,light,i+1,fp);
        let tangent = light-mu*n;
        let tLen = length(tangent);
        let tDir = tangent/max(.001, tLen);
        // Dual-scale sunward cloud-top normal relief: tight turret crests +
        // broad rolling dome shading. High cirrus stays silky and translucent.
        let dxFine = max(.76, fp*.85);
        let dxBroad = max(4.6, fp*2.8);
        let baseCol = wcOpacity(cloud, 1.);
        let sFine = (wcOpacity(wcColumn(p+tDir*dxFine,i,fp),1.)-baseCol)/dxFine;
        let sBroad = (wcOpacity(wcColumn(p+tDir*dxBroad,i,fp),1.)-baseCol)/dxBroad;
        let reliefGain = select(select(1.18, .82, i==1), .24, i==2);
        let slope = depth*reliefGain*(.68*sFine + .32*sBroad);
        let cosine = (mu-slope*tLen)*inverseSqrt(1.+slope*slope);
        // High ice cirrus holds direct twilight slightly past the ground terminator.
        let termOffset = select(select(-.085, -.095, i==1), -.118, i==2);
        let rise = smoothstep(termOffset, .155, mu);
        let powder = wcPowder(cloud.y, cosTheta);
        // Grounded shadow floor so cloud troughs retain depth and crisp contrast.
        let ambient = mix(.020, .020, night) + .125*rise;
        let direct = mix(.92, .80, night)*sun*max(0., cosine)*powder;
        // Forward-scatter silver lining glows brightly through thin margins & cirrus.
        let silverWeight = select(select(.084, .092, i==1), .124, i==2);
        let silver = silverWeight*sun*phase*exp(-.54*cloud.y);
        let warmTerm = mix(vec3f(1.,.58,.32),vec3f(1.),max(rise,night));
        let shadowCool = mix(vec3f(.74,.84,1.),vec3f(1.),smoothstep(.02,.32,direct+silver));
        let source = tint*((ambient*shadowCool) + (direct + silver)*warmTerm);
        result.radiance += result.transmittance*opacity*source;
        result.transmittance *= 1.-opacity;
    }
    if impact<WC_RADIUS {
        let chord = sqrt((WC_RADIUS-impact)*(WC_RADIUS+impact));
        let t = centre-chord;
        let fp = t*pixel*sqrt(WC_RADIUS/max(1.,chord));
        result.shadow = wcSun(origin+t*ray,light,0,fp);
    }
    return result;
}

// Gas-giant deck reflectance. Unit sphere, +Y spin axis, footprint in
// radii/pixel. Trace nested vortices back through the alternating jets.
// Combines Cassini PIA14900's silky laminar belts and luminous convective
// plume with Juno-style shear-bound eddies and delicate micro-filaments.
fn giantWeather(n: vec3f, fp: f32) -> vec3f {
    let centre = normalize(vec3f(-.34,.36,.87));
    let east = normalize(cross(vec3f(0.,1.,0.),centre));
    let north = cross(centre,east);
    let d = n-centre;
    let locale = exp(-dot(d,d)/.039);
    // Compression between zonal jets elongates the head. Do the
    // circulation in stretched coordinates and undo the stretch.
    let wide = n+.75*dot(n,north)*north;
    let twisted = wcTwist(wide,centre,.132,4.8);
    // In the rotating frame r*d(angle)/dr = -2*u*angle. Include
    // this shear in the ray footprint before tracing eddies or the
    // outside of the eye collapses to a dashed line at orbital scale.
    let u = dot(wide-centre,wide-centre)/(.132*.132);
    let shear = 9.6*u*exp(-u);
    let stormFp = fp*sqrt(1.+.78*shear*shear);
    let storm = normalize(twisted-(.75/1.75)*dot(twisted,north)*north);
    let small = wcTwist(storm,normalize(vec3f(.18,.29,.94)),.043,-3.2);
    let small2 = wcTwist(small,normalize(vec3f(-.52,-.36,.81)),.076,-2.1);
    // Extra subtle temperate oval eddies echo Cassini/Juno anticyclones.
    let ovalA = normalize(vec3f(.34,-.28,.90));
    let ovalB = normalize(vec3f(-.14,-.46,.87));
    var q = wcTwist(small2, ovalA, .036, 2.8);
    q = wcTwist(q, ovalB, .030, -2.5);
    // Four scales of pressure-driven flow. Two short steps through
    // each field turn a streak around an eddy without folding its tip.
    var scale = 8.;
    for (var i=0; i<4; i++) {
        let weight = 1.-smoothstep(.14,.38,stormFp*scale);
        let speed = weight*(.0018+.0078*abs(n.y)+.0068*locale+.0018*f32(i))/scale;
        for (var j=0; j<2; j++) {
            let wind = wcJet(q*scale+vec3f(4.34,-1.2,7.87)).yzw;
            q = normalize(q + speed*cross(q,wind));
        }
        scale *= 2.14;
    }
    let jet = .088*sin(q.y*27.+.65) + .026*sin(q.y*46.-.4);
    let parcel = vec3f(q.x*cos(jet)-q.z*sin(jet), q.y, q.z*cos(jet)+q.x*sin(jet));
    // Shear-zone envelope concentrates Juno-like curl turbulence along jet
    // boundaries while keeping zonal interiors silky and laminar like Cassini.
    let eqCalm = 1. - .62*(1. - smoothstep(.04, .18, abs(q.y + .018)));
    let shearRaw = abs(cos(q.y*24. + .35));
    let shearZone = pow(shearRaw, 2.2)*eqCalm + .52*locale;
    let pigment = wcSpectrum(parcel*vec3f(9.,39.,9.),stormFp*39.,.76,6).x;
    let satin = wcSpectrum(parcel*vec3f(5.5,86.,5.5)+vec3f(3.1,-2.4,5.7),stormFp*64.,.72,4).x;
    let convection = wcSpectrum(n*66.+1.37,fp*66.,.70,4).x;
    let lat = parcel.y + (.0009 + .0021*shearZone)*pigment;
    let equator = 1.-smoothstep(.044,.162,abs(lat+.018));
    // Crisp equatorial festoons (cool blue-grey plumes hugging the bright zone edge).
    let festoonBand = exp(-pow((lat-.118)/.024, 2.));
    let festoonWave = .5 + .5*sin(parcel.x*38. + 1.8*pigment + .6*satin);
    let festoon = festoonBand*smoothstep(.54, .92, festoonWave);
    let streak = sin(152.*lat+.74*sin(33.*lat)+.20*pigment);
    let bands = .45+.20*sin(21.*lat+.35)+.14*sin(53.*lat+.7)
        + .058*streak + (.022 + .068*shearZone)*pigment + .030*satin + .028*convection*shearZone;
    // Cassini PIA14900 warm terracotta/butterscotch belts & glassy pearlescent-cyan equator.
    let ochre = mix(vec3f(.165,.046,.020),vec3f(.91,.58,.24),saturate(bands));
    let cream = mix(vec3f(.15,.26,.32),vec3f(.97,.91,.76),saturate(.36+.46*bands+.045*pigment+.038*satin));
    let eqPearls = mix(cream, vec3f(.86,.94,.97), .48*equator*(.52+.48*smoothstep(-.5,.9,satin)));
    let polar = smoothstep(.50,.94,abs(n.y));
    var belts = mix(ochre, eqPearls, max(.80*polar,.95*equator));
    belts = mix(belts, vec3f(.17,.26,.35), .42*festoon);
    // Subtle bright anticyclonic oval cores.
    let ovalMask = exp(-dot(n-ovalA,n-ovalA)/.00055) + .82*exp(-dot(n-ovalB,n-ovalB)/.00038);
    belts = mix(belts, vec3f(.96,.90,.74), saturate(.62*ovalMask*(.65+.35*satin)));
    let x = dot(q-centre,east);
    let y = dot(q-centre,north);
    let wake = smoothstep(-.08,.20,x)*(1.-smoothstep(.31,.92,x))*smoothstep(.46,.9,dot(centre,n));
    let uplift = locale + .62*wake;
    // An ammonia plume with a dense luminous updraft and a wider curled veil.
    let offset = y+.026+.0042*pigment+.0018*convection;
    let variance = vec2f(.00026,.00124);
    let width = variance+.52*stormFp*stormFp;
    let plume = sqrt(variance/width)*exp(-.5*offset*offset/width);
    let tau = uplift*dot(plume,vec2f(1.98,.46));
    let foam = 1.-exp(-tau);
    let frost = .44+.40*plume.x+.12*pigment+.060*convection+.082*streak;
    let pale = mix(vec3f(.90,.34,.082),vec3f(1.,.96,.74),saturate(frost));
    return mix(belts,pale,foam);
}

// ---------------------------------------------------------------------------
// Helium variant (iss-night-helium): gossamer moonlit clouds with multi-scale
// breakup, forward scattering, and smooth scatter weight for upward city glow.
// ---------------------------------------------------------------------------
struct PhClouds {
    radiance: vec3f,
    transmittance: f32,
    shadow: f32,
    glowScatter: f32,
}

fn phColumn(p: vec3f, layer: i32, fp: f32) -> vec2f {
    let pole = normalize(vec3f(.27,.22,.94));
    let n = normalize(p);
    let local = WC_RADIUS*n;
    let wind = wcWindDir(n, pole);
    let perp = cross(n, wind);
    if layer==0 {
        let humidity = wcJet(local/420. + 13.1).x
                     + .62*wcJet(local/128. - 2.27).x
                     + .30*wcJet(local/62. + vec3f(4.1,-2.2,5.3)).x;
        let wet = smoothstep(-.30, 1.58, humidity);
        if wet<=0. { return vec2f(0.); }
        let drift = 1.35*cross(n, wcJet(local/110. + 9.84).yzw);
        let q = local + drift;
        let alongWind = dot(q, wind);
        let acrossWind = dot(q, perp);
        // Multi-scale wind-sheared street & cellular breakup replaces the flat grey bay blotch.
        let streetJet = wcSpectrum((q + .44*wind*alongWind)/76. + vec3f(5.2,-3.8,1.9), fp/60., .72, 4);
        let cellBreak = wcSpectrum(q/50. + vec3f(-3.9,5.8,2.1), fp/50., .70, 3);
        let cellVoid = 1. - .78*wcFilament(cellBreak.x + .24*acrossWind/145., 2.8);
        let mesoW = sqrt(.22 + .88*min(streetJet.y, 1.3));
        let meso = smoothstep(.28 - mesoW, .84 + mesoW, streetJet.x + .46*wet)*cellVoid;
        if meso<=.002 { return vec2f(0.); }
        let rolls = wcSpectrum(q/18. + vec3f(2.1,8.3,-4.7), fp/18., .77, 5);
        let w = sqrt(.20 + .95*min(rolls.y, 1.25));
        let tops = smoothstep(1.68 - w, 1.68 + w, rolls.x + .94*wet + .48*meso);
        let cover = saturate(wet*meso*tops);
        let core = smoothstep(.14, .88, tops*wet + .24*max(0., rolls.x));
        let tau = .09 + 1.65*core*meso;
        return vec2f(cover, tau);
    }
    let cyclone = normalize(vec3f(-.126,1.,.185));
    let v = wcTwist(n,cyclone,.043,2.25);
    let flow = cross(v,wcJet(v*5.7 + 2.84).yzw);
    let a = v*WC_RADIUS + 4.6*flow;
    let b = a + .76*cross(v,wcJet(a/205. + 9.84).yzw);
    let across = pole*dot(b,pole);
    if layer==1 {
        let d = length(n-cyclone)*WC_RADIUS;
        let ascent = exp(-d*d/76000.)*smoothstep(21.,58.,d);
        let air = wcSpectrum((b + .54*across)/490., fp*1.08/490., .74, 7);
        let meso = wcSpectrum((b + .38*across)/90. + vec3f(4.2,-1.6,7.1), fp*1.12/90., .70, 4);
        let rag = wcSpectrum((local + .38*wind*dot(local,wind))/21.5, fp/21.5, .70, 4);
        let w = sqrt(.50 + 1.05*min(air.y + .42*meso.y + .26*rag.y, 1.65));
        let water = air.x + .90*ascent + .46*meso.x + .44*rag.x;
        let cover = smoothstep(2.12 - w, 2.12 + w, water);
        let inner = smoothstep(1.30, 3.85, water);
        let billow = .58 + .42*smoothstep(-.85, 1.05, meso.x + .58*rag.x);
        return vec2f(cover, (.052 + .62*inner)*billow);
    }
    let lee = b + 96.*cross(pole, v);
    let ice = .14 + .86*smoothstep(-.50, 1.38, wcJet(lee/590. + 3.9).x);
    let shearCoord = (lee + 2.6*wind*dot(lee, wind))/174.;
    let s = wcSpectrum(shearCoord, fp*1.85/174., .76, 6);
    let fall = wcSpectrum((local + 1.65*wind*dot(local, wind))/35., fp*1.40/35., .72, 4);
    let thread = wcFilament(s.x + .46*fall.x, 4.2);
    let w = sqrt(.80 + 1.05*min(s.y + .34*fall.y, 1.55));
    let veil = smoothstep(1.02 - w, 1.02 + w, s.x + .52*fall.x);
    let cover = saturate(ice*(.34*veil + .74*thread*smoothstep(-.40, .70, s.x + .32*fall.x)));
    let tau = .022 + .108*clamp(veil + .52*thread, 0., 1.2) + .020*clamp(fall.x, -1.2, 1.4);
    return vec2f(cover, tau);
}

fn phSun(p: vec3f, light: vec3f, first: i32, fp: f32) -> f32 {
    let b = dot(p,light);
    let impact2 = dot(p,p)-b*b;
    if b<0. && impact2<WC_RADIUS*WC_RADIUS { return 0.; }
    let shadowFp = min(fp, 4.8)*.46;
    var visibility = 1.;
    for (var i=first; i<3; i++) {
        let r = WC_RADIUS + WC_HEIGHT[i];
        let exitD = sqrt(max(0.,r*r-impact2));
        let q = p + (exitD-b)*light;
        let slant = min(4.6, r/max(exitD,1.));
        visibility *= 1.-wcOpacity(phColumn(q,i,shadowFp),slant);
    }
    return visibility;
}

fn phClouds(origin: vec3f, ray: vec3f, light: vec3f, pixel: f32, night: f32) -> PhClouds {
    var result = PhClouds(vec3f(0.),1.,1.,0.);
    let centre = -dot(origin,ray);
    let impact = length(cross(origin,ray));
    if centre<=0. || impact>=WC_RADIUS+13. { return result; }
    let cosTheta = dot(ray, light);
    let phase = wcPhase(cosTheta);
    // Luminous cool silver-blue moonlight instead of muddy slate-grey.
    let tint = mix(vec3f(.99,1.,1.05),vec3f(.134,.180,.254),night);
    for (var i=2; i>=0; i--) {
        let r = WC_RADIUS + WC_HEIGHT[i];
        let depth = WC_DEPTH[i];
        let top = r+.5*depth;
        let base = r-.5*depth;
        let outer = sqrt(max(0.,(top-impact)*(top+impact)));
        let inner = sqrt(max(0.,(base-impact)*(base+impact)));
        if outer<=inner { continue; }
        let travel = centre-.5*(outer+inner);
        let p = origin + travel*ray;
        let n = normalize(p);
        let slant = (outer-inner)/depth;
        let fp = travel*pixel*sqrt(max(1.,slant));
        let cloud = phColumn(p,i,fp);
        if cloud.x<=0. { continue; }
        let opacity = wcOpacity(cloud,slant);
        let mu = dot(n,light);
        let sun = phSun(p,light,i+1,fp);
        let tangent = light-mu*n;
        let tLen = length(tangent);
        let tDir = tangent/max(.001, tLen);
        let dxFine = max(.82, fp*.85);
        let dxBroad = max(4.8, fp*2.8);
        let baseCol = wcOpacity(cloud, 1.);
        let sFine = (wcOpacity(phColumn(p+tDir*dxFine,i,fp),1.)-baseCol)/dxFine;
        let sBroad = (wcOpacity(phColumn(p+tDir*dxBroad,i,fp),1.)-baseCol)/dxBroad;
        let reliefGain = select(select(1.02, .72, i==1), .22, i==2);
        let slope = depth*reliefGain*(.68*sFine + .32*sBroad);
        let cosine = (mu-slope*tLen)*inverseSqrt(1.+slope*slope);
        let termOffset = select(select(-.085, -.095, i==1), -.118, i==2);
        let rise = smoothstep(termOffset, .155, mu);
        let powder = wcPowder(cloud.y, cosTheta);
        let ambient = mix(.034, .036, night) + .125*rise;
        let direct = .68*sun*max(0., cosine)*powder;
        let silverWeight = select(select(.098, .106, i==1), .136, i==2);
        let silver = silverWeight*sun*phase*exp(-.54*cloud.y);
        let warmTerm = mix(vec3f(1.,.58,.32),vec3f(1.),max(rise,night));
        let shadowCool = mix(vec3f(.74,.84,1.),vec3f(1.),smoothstep(.02,.32,direct+silver));
        let source = tint*((ambient*shadowCool) + (direct + silver)*warmTerm);
        // Weight upward sodium skyglow scatter highest in thin/medium low-to-mid decks.
        let layerWeight = select(select(1.,.86,i==1),.42,i==2);
        result.glowScatter += result.transmittance*opacity*exp(-.40*cloud.y)*layerWeight;
        result.radiance += result.transmittance*opacity*source;
        result.transmittance *= 1.-opacity;
    }
    if impact<WC_RADIUS {
        let chord = sqrt((WC_RADIUS-impact)*(WC_RADIUS+impact));
        let t = centre-chord;
        let fp = t*pixel*sqrt(WC_RADIUS/max(1.,chord));
        result.shadow = phSun(origin+t*ray,light,0,fp);
    }
    return result;
}
