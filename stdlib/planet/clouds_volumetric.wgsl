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

const WC_RADIUS = 6371.;
const WC_HEIGHT = vec3f(2.,6.,12.);
const WC_DEPTH = vec3f(1.6,3.6,2.);

// Area fraction and vertical optical depth *within* the cloudy fraction.
// Only synoptic fronts travel through the full cyclone. Cumulus and
// edge erosion condense locally, so shear can't stretch every scale.
fn wcColumn(p: vec3f, layer: i32, fp: f32) -> vec2f {
    let pole = normalize(vec3f(.27,.22,.94));
    let n = normalize(p);
    let local = WC_RADIUS*n;
    if layer==0 {
        // Boundary-layer rolls. Leave clear lanes between fields of
        // towers. Even when the towers are unresolved these gaps remain.
        let humidity = wcJet(local/435. + 13.1).x + .62*wcJet(local/118. - 2.27).x;
        let wet = smoothstep(-.64,1.54,humidity);
        if wet<=0. { return vec2f(0.); }
        let drift = .52*cross(n,wcJet(local/110.+9.84).yzw);
        let rolls = wcSpectrum((local+drift)/21., fp/21., .82, 5);
        let w = sqrt(.19 + 2.3*rolls.y);
        let tops = smoothstep(2.44-w,2.44+w,rolls.x+.93*wet);
        return vec2f(wet*tops,.65+1.85*wet);
    }
    // The surface curl of a scalar is tangent and divergence free.
    let cyclone = normalize(vec3f(-.126,1.,.185));
    let v = wcTwist(n,cyclone,.043,2.25);
    let flow = cross(v,wcJet(v*5.7 + 2.84).yzw);
    let a = v*WC_RADIUS + 4.6*flow;
    let b = a + .73*cross(v,wcJet(a/218. + 9.84).yzw);
    let across = pole*dot(b,pole);
    if layer==1 {
        let d = length(n-cyclone)*WC_RADIUS;
        let ascent = exp(-d*d/76000.)*smoothstep(21.,58.,d);
        let air = wcSpectrum((b+.56*across)/516., fp*1.68/516., .76, 7);
        let rag = wcSpectrum(local/22.7,fp/22.7,.71,4);
        let w = sqrt(.70 + 2.4*(air.y+.27*rag.y));
        let water = air.x+.85*ascent+.52*rag.x;
        let cover = smoothstep(2.03-w,2.03+w,water);
        return vec2f(cover,.13+.68*smoothstep(1.4,4.1,water));
    }
    // Cirrus outflow. Wisps of ice sediment out of the fast jet,
    // picking up finer turbulence below it while retaining their tilt.
    let lee = b + 82.*cross(pole,v);
    let ice = .12+.88*smoothstep(-.58,1.38,wcJet(lee/638. + 3.9).x);
    let s = wcSpectrum((lee+3.1*across)/191., fp*4.2/191., .78, 6);
    let fall = wcSpectrum((local+1.72*across)/44.,fp*2.76/44.,.72,3);
    let w = sqrt(1.21 + 2.4*(s.y+.30*fall.y));
    let cover = smoothstep(.83-w,.83+w,s.x+.55*fall.x);
    return vec2f(ice*cover,.125+.032*clamp(fall.x,-1.5,1.5));
}

// Average transmittance, not opacity's exponent. A ray at grazing
// incidence through 10% broken cloud must still leave 90% open sky.
fn wcOpacity(column: vec2f, slant: f32) -> f32 {
    return column.x*(1.-exp(-slant*column.y));
}

// March the actual ray toward the source through each overlying shell.
// Integrate one column over the spherical chord, including the large
// horizontal offset at sunrise. Neither view opacity nor a screen-space
// displacement can give the shadow on the underside of a second deck.
fn wcSun(p: vec3f, light: vec3f, first: i32, fp: f32) -> f32 {
    let b = dot(p,light);
    let impact2 = dot(p,p)-b*b;
    if b<0. && impact2<WC_RADIUS*WC_RADIUS { return 0.; }
    var visibility = 1.;
    for (var i=first; i<3; i++) {
        let r = WC_RADIUS + WC_HEIGHT[i];
        let exitD = sqrt(max(0.,r*r-impact2));
        let q = p + (exitD-b)*light;
        visibility *= 1.-wcOpacity(wcColumn(q,i,fp),r/max(exitD,1.));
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
    let inv = inverseSqrt(max(.0784,1.5184-1.44*dot(ray,light)));
    let phase = .4816*inv*inv*inv;
    let tint = mix(vec3f(.98,1.,1.06),vec3f(.097,.128,.170),night);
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
        let dx = max(.84,fp);
        let sunward = p+tangent*(dx/max(.001,length(tangent)));
        // Directional finite difference of cloud-top height in the
        // light's normal section. As the sun rakes a tower its near
        // face brightens while the opposite face drops into shadow.
        let slope = depth*.82*(wcOpacity(wcColumn(sunward,i,fp),1.)-wcOpacity(cloud,1.))/dx;
        let cosine = (mu-slope*length(tangent))*inverseSqrt(1.+slope*slope);
        let rise = smoothstep(-.085,.16,mu);
        let diffuse = (.034+.13*rise) + .71*sun*max(0.,cosine);
        // g = .72 Henyey-Greenstein, attenuated through a thick deck.
        let silver = .048*sun*phase*exp(-.72*cloud.y);
        let source = tint*(diffuse+silver)*mix(vec3f(1.,.61,.35),vec3f(1.),max(rise,night));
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
// A rising plume supplies both the bright head and its sheared wake.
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
    var q = wcTwist(small,normalize(vec3f(-.52,-.36,.81)),.076,-2.1);
    // Four scales of pressure-driven flow. Two short steps through
    // each field turn a streak around an eddy without folding its tip.
    var scale = 8.;
    for (var i=0; i<4; i++) {
        let weight = 1.-smoothstep(.14,.38,stormFp*scale);
        let speed = weight*(.002+.009*abs(n.y)+.006*locale+.002*f32(i))/scale;
        for (var j=0; j<2; j++) {
            let wind = wcJet(q*scale+vec3f(4.34,-1.2,7.87)).yzw;
            q = normalize(q + speed*cross(q,wind));
        }
        scale *= 2.14;
    }
    let jet = .092*sin(q.y*27.+.65) + .028*sin(q.y*46.-.4);
    let parcel = vec3f(q.x*cos(jet)-q.z*sin(jet), q.y, q.z*cos(jet)+q.x*sin(jet));
    // Pigment is stretched by the jet, convection erupts through that
    // layer at shorter wavelengths in the unadvected frame.
    let pigment = wcSpectrum(parcel*vec3f(9.,39.,9.),stormFp*39.,.78,6).x;
    let convection = wcSpectrum(n*62.+1.37,fp*62.,.72,4).x;
    let lat = parcel.y+.0024*pigment;
    let equator = 1.-smoothstep(.046,.158,abs(lat+.018));
    let streak = sin(144.*lat+.76*sin(33.*lat)+.31*pigment);
    let bands = .43+.19*sin(21.*lat+.35)+.145*sin(53.*lat+.7)
        + .079*streak + .083*pigment + .034*convection;
    let ochre = mix(vec3f(.155,.038,.018),vec3f(.89,.54,.20),saturate(bands));
    let cream = mix(vec3f(.11,.23,.28),vec3f(.95,.87,.69),saturate(.29+.46*bands+.082*pigment));
    let polar = smoothstep(.48,.94,abs(n.y));
    let belts = mix(ochre,cream,max(.82*polar,.94*equator));
    let x = dot(q-centre,east);
    let y = dot(q-centre,north);
    let wake = smoothstep(-.08,.20,x)*(1.-smoothstep(.31,.92,x))*smoothstep(.46,.9,dot(centre,n));
    let uplift = locale + .56*wake;
    // An ammonia plume with a dense updraft and a wider veil. Add
    // projected variance to each Gaussian and preserve its integral.
    let offset = y+.026+.004*pigment+.0016*convection;
    let variance = vec2f(.00028,.00128);
    let width = variance+.52*stormFp*stormFp;
    let plume = sqrt(variance/width)*exp(-.5*offset*offset/width);
    let tau = uplift*dot(plume,vec2f(1.76,.43));
    let foam = 1.-exp(-tau);
    let frost = .37+.36*plume.x+.13*pigment+.074*convection+.09*streak;
    let pale = mix(vec3f(.87,.27,.058),vec3f(1.,.93,.66),saturate(frost));
    return mix(belts,pale,foam);
}

// ---------------------------------------------------------------------------
// Helium variant (iss-night-helium): gossamer moonlit clouds with forward
// scattering and a smooth cloud-scatter weight for upward sodium city glow.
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
    if layer==0 {
        let humidity = wcJet(local/435. + 13.1).x + .62*wcJet(local/118. - 2.27).x;
        let wet = smoothstep(-.56,1.62,humidity);
        if wet<=0. { return vec2f(0.); }
        let drift = .52*cross(n,wcJet(local/110.+9.84).yzw);
        let rolls = wcSpectrum((local+drift)/21., fp/21., .78, 5);
        // Mesoscale breakup keeps distant marine stratus lacy instead of flat grey sheets.
        let breakup = .35 + .65*smoothstep(-.45,.75,wcJet(local/180. + vec3f(5.2,-3.8,1.9)).x);
        let w = sqrt(.24 + 2.4*rolls.y);
        let tops = smoothstep(2.54-w,2.54+w,rolls.x+.90*wet);
        return vec2f(wet*tops*breakup,.38+1.18*wet*breakup);
    }
    let cyclone = normalize(vec3f(-.126,1.,.185));
    let v = wcTwist(n,cyclone,.043,2.25);
    let flow = cross(v,wcJet(v*5.7 + 2.84).yzw);
    let a = v*WC_RADIUS + 4.6*flow;
    let b = a + .73*cross(v,wcJet(a/218. + 9.84).yzw);
    let across = pole*dot(b,pole);
    if layer==1 {
        let d = length(n-cyclone)*WC_RADIUS;
        let ascent = exp(-d*d/76000.)*smoothstep(21.,58.,d);
        let air = wcSpectrum((b+.56*across)/516., fp*1.68/516., .74, 7);
        let rag = wcSpectrum(local/22.7,fp/22.7,.68,4);
        let w = sqrt(.78 + 2.4*(air.y+.24*rag.y));
        let water = air.x+.85*ascent+.46*rag.x;
        let cover = smoothstep(1.96-w,1.96+w,water);
        return vec2f(cover,.105+.46*smoothstep(1.35,4.1,water));
    }
    let lee = b + 82.*cross(pole,v);
    let ice = .16+.84*smoothstep(-.62,1.35,wcJet(lee/638. + 3.9).x);
    let s = wcSpectrum((lee+3.1*across)/191., fp*4.2/191., .76, 6);
    let fall = wcSpectrum((local+1.72*across)/44.,fp*2.76/44.,.70,3);
    let w = sqrt(1.30 + 2.4*(s.y+.30*fall.y));
    let cover = smoothstep(.66-w,.66+w,s.x+.55*fall.x);
    return vec2f(ice*cover,.095+.034*clamp(fall.x,-1.5,1.5));
}

fn phSun(p: vec3f, light: vec3f, first: i32, fp: f32) -> f32 {
    let b = dot(p,light);
    let impact2 = dot(p,p)-b*b;
    if b<0. && impact2<WC_RADIUS*WC_RADIUS { return 0.; }
    var visibility = 1.;
    for (var i=first; i<3; i++) {
        let r = WC_RADIUS + WC_HEIGHT[i];
        let exitD = sqrt(max(0.,r*r-impact2));
        let q = p + (exitD-b)*light;
        visibility *= 1.-wcOpacity(phColumn(q,i,fp),r/max(exitD,1.));
    }
    return visibility;
}

fn phClouds(origin: vec3f, ray: vec3f, light: vec3f, pixel: f32, night: f32) -> PhClouds {
    var result = PhClouds(vec3f(0.),1.,1.,0.);
    let centre = -dot(origin,ray);
    let impact = length(cross(origin,ray));
    if centre<=0. || impact>=WC_RADIUS+13. { return result; }
    let inv = inverseSqrt(max(.0784,1.5184-1.44*dot(ray,light)));
    let phase = .4816*inv*inv*inv;
    // Luminous cool silver-blue moonlight instead of muddy slate-grey.
    let tint = mix(vec3f(.98,1.,1.06),vec3f(.128,.172,.242),night);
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
        let dx = max(.95,fp);
        let sunward = p+tangent*(dx/max(.001,length(tangent)));
        let slope = depth*.48*(wcOpacity(phColumn(sunward,i,fp),1.)-wcOpacity(cloud,1.))/dx;
        let cosine = (mu-slope*length(tangent))*inverseSqrt(1.+slope*slope);
        let rise = smoothstep(-.085,.16,mu);
        let diffuse = (.060+.13*rise) + .54*sun*max(0.,cosine);
        let silver = .098*sun*phase*exp(-.60*cloud.y);
        let source = tint*(diffuse+silver)*mix(vec3f(1.,.61,.35),vec3f(1.),max(rise,night));
        // Weight upward sodium skyglow scatter highest in thin/medium low-to-mid decks.
        let layerWeight = select(select(1.,.85,i==1),.38,i==2);
        result.glowScatter += result.transmittance*opacity*exp(-.42*cloud.y)*layerWeight;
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
