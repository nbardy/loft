// Observer outside the layers. Directions are unit length, light points to
// the source, pixel is the full angular footprint. No camera or texture state.
// Distances for the terrestrial atmosphere are km, ring distances are radii.
const AIR_R = 6371.;
const AIR_H = vec2f(8.,1.2); // molecule and aerosol scale heights
const AIR_RAY = vec3f(.0464,.108,.265); // optical depths at zenith
const AIR_MIE = .014;

// Outward Chapman column in vertical columns. Keeping both the linear and
// quadratic rise of altitude along the ray gives erfcx(x), x=mu*sqrt(r/2H).
// This rational form matches its value and derivative at zero and the
// plane-parallel 1/mu limit. One evaluation for both scale heights.
fn airColumn(h:f32, mu:f32) -> vec2f {
    let q = sqrt((AIR_R+h)/(2.*AIR_H));
    let x = q*mu;
    return exp(-h/AIR_H)*1.772454*q*(1.+.48*x)/(1.+x*(1.608379+.850778*x));
}

fn airTau(column:vec2f) -> vec3f {
    return AIR_RAY*column.x+AIR_MIE*column.y;
}

// A source below the local horizontal can still reach an elevated sample.
// Traverse both halves of the tangent column, minus the unused outward tail.
fn airSource(p:vec3f, light:vec3f) -> vec3f {
    let r = length(p);
    let mu = dot(p,light)/r;
    var c = airColumn(max(0.,r-AIR_R),abs(mu));
    var visible = 1.;
    if mu < 0. {
        let h = r*sqrt(max(0.,1.-mu*mu))-AIR_R;
        let horizon = sqrt(max(0.,1.-(AIR_R*AIR_R)/(r*r)));
        visible = smoothstep(-.00465,.00465,horizon+mu);
        c = 2.*airColumn(max(0.,h),0.)-c;
    }
    return visible*exp(-max(vec3f(0.),airTau(c)));
}

// Henyey-Greenstein phase times pi, for incident irradiance/pi = 1.
fn airPhase(c:f32, g:f32) -> f32 {
    let k = inverseSqrt(max(.0001,1.+g*g-2.*g*c));
    return .25*(1.-g*g)*k*k*k;
}

// One half chord through a layer with a parabolic vertical profile.
// The emissivity is quartic in distance along the ray (parabola in r²),
// so three-point Gauss quadrature integrates it exactly. A box pixel adds
// fp²/12 to width²/20. Conserve vertical radiance as the layer broadens.
fn airShell(b:f32, altitude:f32, width:f32, fp:f32) -> f32 {
    let r = AIR_R+altitude;
    let w = sqrt(width*width+1.666667*fp*fp);
    let lo = r-.5*w;
    let hi = r+.5*w;
    let a = (lo-b)*(lo+b);
    let start = sqrt(max(0.,a));
    let end = sqrt(max(0.,(hi-b)*(hi+b)));
    let d = end-start;
    let s = start+d*vec3f(.112701665,.5,.887298335);
    let u = (s*s-a)/(2.*r*w);
    return d*(width/w)*dot(4.*u*(1.-u),vec3f(5.,8.,5.)/18.);
}

// behind already contains the cloud composite. cloudTransmission is needed
// separately because the decks also occult light scattered on the far arc.
fn planetAir(origin:vec3f, ray:vec3f, light:vec3f, pixel:f32, night:f32, behind:vec3f,
             cloudTransmission:f32) -> vec3f {
    return airLayers(origin,ray,light,pixel,night,behind,cloudTransmission,false);
}

fn airLayers(origin:vec3f, ray:vec3f, light:vec3f, pixel:f32, night:f32, behind:vec3f,
             cloudTransmission:f32, resolved:bool) -> vec3f {
    let t = -dot(origin,ray);
    let closest = origin+t*ray;
    let b = length(closest);
    let fp = t*pixel;
    if t<=0. || b>AIR_R+320.+fp { return behind; }
    let h = max(0.,b-AIR_R);
    let r = AIR_R+h;
    let nearEnd = sqrt(max(0.,(r-b)*(r+b)));
    // A ray to the surface sees only the near half of each shell.
    let far = select(0.,1.,b>AIR_R);
    let c = airColumn(h,nearEnd/r);
    let total = airTau(c)*(1.+far);
    let transmit = exp(-total);
    let cosTheta = dot(ray,light);
    let phaseR = .1875*(1.+cosTheta*cosTheta);
    let phaseM = .9*airPhase(cosTheta,.76);
    // Effective single-scattering albedo above the tropopause. Use the
    // blue transmission window of stratospheric ozone and redistribute a
    // small share of the existing extinction into a fine aerosol aureole.
    let upper = vec3f(.49,.78,1.)*mix(vec3f(phaseR),vec3f(airPhase(cosTheta,.84)),vec3f(.012,.037,.066));
    var scatter = vec3f(0.);
    if h<80. {
        // The view optical depth of each interval is a difference of
        // Chapman tails. Only the incident field needs point sampling.
        // Keep samples dense in the first scale height at every elevation.
        var column = c;
        var s = nearEnd;
        var tr = exp(-airTau(c));
        for (var i=1; i<=8; i++) {
            let alt = h+.875*f32(i*i);
            let radius = AIR_R+alt;
            let edge = sqrt(max(0.,(radius-b)*(radius+b)));
            let next = airColumn(alt,edge/radius);
            let interval = max(column-next,vec2f(0.));
            let phase = mix(vec3f(phaseR),upper,(1.-night)*smoothstep(18.,29.,alt));
            let albedo = (AIR_RAY*interval.x*phase+AIR_MIE*interval.y*phaseM)
                /max(airTau(interval),vec3f(1.e-10));
            let trNext = exp(-airTau(next));
            let offset = (.5*(s+edge))*ray;
            var incident = airSource(closest-offset,light);
            if far>0. {
                // Far-side attenuation divided by near-side attenuation.
                incident += cloudTransmission*exp(airTau(column+next)-total)*airSource(closest+offset,light);
            }
            scatter += albedo*incident*max(vec3f(0.),trNext-tr);
            tr = trNext;
            column = next;
            s = edge;
        }
    }
    let illumination = mix(vec3f(1.,.973,.92),select(vec3f(.045,.075,.110),vec3f(.049,.089,.163),resolved),night);
    var color = transmit*behind+illumination*scatter;

    // Detached stratospheric haze. The forward lobe turns warm at sunset
    // through the slant column. At night use a cool twilight source function
    // for the elevated layer, independently exposed from the moonlit ground.
    let ice = airShell(b,17.,3.2,fp);
    if ice>0. {
        let s = sqrt(max(0.,(AIR_R+17.-b)*(AIR_R+17.+b)));
        let incident = airSource(closest-s*ray,light);
        // At sunset only a thin, almost edge-on deck can put the upper
        // haze in shadow without hiding the lower amber sky. Project the
        // actual illumination ray from the haze into the 12 km ice deck.
        // Long gravity waves lift and lower its inversion by under 1 km.
        let p = closest-s*ray;
        let chord = max(0.,-dot(p,light));
        let tangent = p+chord*light;
        let wave = .58*sin(dot(tangent,vec3f(.013,.004,.007)))
                  +.23*sin(dot(tangent,vec3f(.037,-.012,.024)));
        let cone = sqrt(fp*fp+chord*chord*.0093*.0093);
        let frost = airShell(length(tangent),12.+wave,1.6,cone);
        let extinction = .026+.008*sin(dot(tangent,vec3f(.009,.002,.011)))+.032*(1.-cloudTransmission);
        let direct = exp(-2.*extinction*frost);
        let source = mix(incident*airPhase(cosTheta,.855)*direct,incident*select(vec3f(.068,.235,.54),vec3f(.093,.34,.79),resolved),night);
        let iceTr = exp(-.0034*ice);
        // Keep the hidden half behind the lower air column on grazing rays.
        color = mix(source,color+far*cloudTransmission*transmit*(1.-iceTr)*(source-behind),iceTr);
    }

    // The lower vibrational emission is quenched below the oxygen
    // maximum. Split the peaks by 6 km (about two pixels at 420 km)
    // and vary the emissivity along the tangent, never in film space.
    if resolved && night>0. {
        let tangent = closest/max(b,1.);
        let wave = sin(dot(tangent,vec3f(19.,7.,13.)))+.55*sin(dot(tangent,vec3f(-11.,23.,17.)));
        let gold = phAirShellAsym(b,88.+wave,3.1,7.2,fp);
        let green = phAirShellAsym(b,94.+wave,1.9,7.3,fp);
        let red = airShell(b,232.,107.,fp);
        let glow = (vec3f(.032,.021,.0024)*(gold/390.)+vec3f(.012,.061,.014)*(green/370.))*(1.+.19*wave)
                  +vec3f(.006,.00066,.00046)*(red/1450.);
        return color+night*(1.+far*transmit*cloudTransmission)*glow;
    }

    // Atomic oxygen nightglow. The two lines emit all along their chords,
    // even over dark terrain. Only the far chord traverses the dense air.
    if night>0. {
        let green = airShell(b,95.,7.5,fp);   // O(1S), 557.7 nm
        let ruby = airShell(b,245.,94.,fp);   // O(1D), 630 nm
        let glow = vec3f(.024,.066,.0071)*(green/378.)+vec3f(.0026,.00035,.00016)*(ruby/1370.);
        color += night*(1.+far*transmit)*glow;
    }
    return color;
}

// The limb, occultation and shadow cylinder share the cloud-top ellipsoid.
const RING_SCALE = vec3f(1.,1./.93,1.);

// Equatorial ice rings, +Y north. Approximate C, B, Cassini Division, A,
// Encke and F radii and characteristic normal optical depths from NASA's
// Saturnian Rings Fact Sheet (nssdc.gsfc.nasa.gov/planetary/factsheet/satringfact.html).
// Filter projected coverage separately from density. Exponentiating a
// footprint-averaged depth would make a subpixel ring opaque edge-on.
fn ringBand(r:f32, width:f32, lo:f32, hi:f32) -> f32 {
    return max(0.,min(r+.5*width,hi)-max(r-.5*width,lo))/width;
}

// x: intercepted fraction of background, y: singly scattered fraction.
// Integrate extinction over the observer and source paths in the same slab.
fn ringSlab(tau:f32, eyeMu:f32, sunMu:f32, reflection:bool) -> vec2f {
    let a = tau/eyeMu;
    let b = tau/sunMu;
    let opaque = 1.-exp(-a);
    if reflection { return vec2f(opaque,(1.-exp(-a-b))*sunMu/(eyeMu+sunMu)); }
    // Divided difference of exp(-x), including equal incidence and exit.
    let delta = abs(a-b);
    let ratio = select((1.-exp(-delta))/max(delta,1.e-4),1.-.5*delta,delta<1.e-4);
    return vec2f(opaque,a*exp(-min(a,b))*ratio);
}

fn ringProfile(r:f32, width:f32, eyeMu:f32, sunMu:f32, reflection:bool) -> vec2f {
    let w = max(.00001,width);
    if r+.5*w<1.236 || r-.5*w>2.328 { return vec2f(0.); }
    let c = ringBand(r,w,1.236,1.526);
    let b = ringBand(r,w,1.526,1.951);
    let division = ringBand(r,w,1.951,2.026);
    let a = ringBand(r,w,2.026,2.269)-ringBand(r,w,2.214,2.220);
    let f = ringBand(r,w,2.324,2.328);
    // Aperiodic radial density waves, integrated with a Gaussian matching
    // the pixel variance. The same structures modulate the cast shadow.
    let modes = vec3f(81.,307.,811.);
    let waves = dot(sin(modes*r+vec3f(0.,1.3,4.1))*exp(-modes*modes*(w*w/24.)),vec3f(.26,.17,.12));
    let dust = ringSlab(.08*(1.+waves),eyeMu,sunMu,reflection);
    return c*dust + b*ringSlab(1.45*(1.+waves),eyeMu,sunMu,reflection)
        + division*ringSlab(.009,eyeMu,sunMu,reflection)
        + a*ringSlab(.49*(1.+waves),eyeMu,sunMu,reflection) + f*dust;
}

// Surface point and footprint in planet radii. The finite source softens
// the same projected gaps that are resolved by the primary camera ray.
fn ringShadow(p:vec3f, light:vec3f, pixel:f32) -> f32 {
    if abs(light.y)<1.e-5 || p.y*light.y>=0. { return 1.; }
    let t = -p.y/light.y;
    let ring = p+t*light;
    let r = length(ring);
    let slope = dot(ring,light)/(max(r,.0001)*light.y);
    let width = sqrt((pixel*pixel+t*t*.001*.001)*(1.+slope*slope));
    return 1.-ringProfile(r,width,abs(light.y),1.,true).x;
}

fn planetRings(origin:vec3f, ray:vec3f, light:vec3f, pixel:f32, behind:vec3f) -> vec3f {
    let o = origin*RING_SCALE;
    let v = ray*RING_SCALE;
    let d = -dot(o,v)/dot(v,v);
    let b = length(o+d*v);
    let surface = d-sqrt(max(0.,1.-b*b)/dot(v,v));
    let phase = airPhase(dot(ray,light),.77);
    var color = behind;
    // Thin, forward-scattering upper haze on the giant. Taper at the
    // terminator, including the shadow of the rings on the limb itself.
    let fp = max(.00001,d*pixel);
    if d>0. && abs(b-1.)<.04+fp {
        let atLimb = (origin+surface*ray)/max(1.,b);
        let n = normalize(atLimb*RING_SCALE*RING_SCALE);
        let lit = smoothstep(-.14,.19,dot(n,light))*ringShadow(atLimb,light,fp);
        let width = sqrt(.0014*.0014+fp*fp*.25);
        let haze = exp(-abs(b-1.)/width)*(.0014/width);
        color += vec3f(.28,.52,.93)*lit*haze*(.22+.81*phase);
    }
    if abs(ray.y)<1.e-6 { return color; }
    let t = -origin.y/ray.y;
    if t<=0. || (b<1. && surface>0. && t>surface) { return color; }
    let p = origin+t*ray;
    let r = length(p);
    let slope = dot(p,ray)/(max(.0001,r)*ray.y);
    let width = t*pixel*sqrt(1.+slope*slope);
    let reflection = light.y*origin.y>0.;
    let ring = ringProfile(r,width,abs(ray.y),max(.001,abs(light.y)),reflection);
    // The shadow cylinder cuts a curved notch out of the far arc.
    let l = normalize(light*RING_SCALE);
    let shadow = length(p+max(0.,-dot(p,l))*l);
    let sun = smoothstep(1.-fp,1.+fp,shadow);
    let ice = mix(vec3f(.66,.85,1.),vec3f(.38,.74,1.),smoothstep(1.91,2.30,r));
    let dust = vec3f(.49,.72,1.)*phase;
    let scattered = .88*ring.y*(.53*ice+dust*.46);
    return color*(1.-ring.x)+scattered*(.055+.945*sun);
}

// ---------------------------------------------------------------------------
// Helium variant (iss-night-helium): crisp luminous sapphire Rayleigh horizon,
// stronger moonlit aerial veil toward the limb, dark stratospheric gap, and a
// razor-thin asymmetric multi-species airglow ribbon (Na/OH gold underside +
// O(1S) 557.7 nm emerald peak + gravity-wave breathing + O(1D) ruby veil).
// ---------------------------------------------------------------------------
fn phAirShellAsym(b: f32, altitude: f32, widthLo: f32, widthHi: f32, fp: f32) -> f32 {
    let r = AIR_R + altitude;
    let wLo = sqrt(widthLo*widthLo + .9*fp*fp);
    let wHi = sqrt(widthHi*widthHi + 1.2*fp*fp);
    let lo = r - wLo;
    let hi = r + wHi;
    let start = sqrt(max(0.,(lo-b)*(lo+b)));
    let end = sqrt(max(0.,(hi-b)*(hi+b)));
    if (end<=start) { return 0.; }
    let d = end - start;
    // 5-point midpoint quadrature along the tangent chord.
    var sum = 0.;
    for (var i=0; i<5; i++) {
        let s = start + d*((f32(i)+.5)*.2);
        let alt = sqrt(b*b + s*s) - AIR_R;
        let below = alt < altitude;
        var p = 0.;
        if (below) {
            let u = clamp((alt-(altitude-wLo))/max(1.e-4,wLo),0.,1.);
            // Steep lower quenching boundary.
            p = u*u*(3.-2.*u);
        } else {
            let u = clamp((alt-altitude)/max(1.e-4,wHi),0.,1.);
            // Soft exponential-like upper fading skirt.
            let t = 1.-u;
            p = t*t*exp(-1.15*u);
        }
        sum += p;
    }
    let conserve = (widthLo+widthHi)/max(1.e-4,wLo+wHi);
    return (d*.2)*sum*conserve;
}

fn phAir(origin: vec3f, ray: vec3f, light: vec3f, pixel: f32, night: f32, behind: vec3f,
         cloudTransmission: f32) -> vec3f {
    let t = -dot(origin,ray);
    let closest = origin+t*ray;
    let b = length(closest);
    let fp = t*pixel;
    if t<=0. || b>AIR_R+340.+fp { return behind; }
    let h = max(0.,b-AIR_R);
    let r = AIR_R+h;
    let nearEnd = sqrt(max(0.,(r-b)*(r+b)));
    let far = select(0.,1.,b>AIR_R);
    let c = airColumn(h,nearEnd/r);
    // Slightly richer nocturnal aerial optical path so distant oceans and cities
    // melt into curved blue-slate haze approaching the limb.
    let tauScale = mix(1.,1.38,night);
    let total = airTau(c)*tauScale*(1.+far);
    let transmit = exp(-total);
    let cosTheta = dot(ray,light);
    let phaseR = .1875*(1.+cosTheta*cosTheta);
    let phaseM = .9*airPhase(cosTheta,.76);
    let upper = vec3f(.52,.82,1.)*mix(vec3f(phaseR),vec3f(airPhase(cosTheta,.84)),vec3f(.012,.038,.068));
    var scatter = vec3f(0.);
    if h<82. {
        var column = c;
        var s = nearEnd;
        var tr = exp(-airTau(c)*tauScale);
        for (var i=1; i<=8; i++) {
            let alt = h+.875*f32(i*i);
            let radius = AIR_R+alt;
            let edge = sqrt(max(0.,(radius-b)*(radius+b)));
            let next = airColumn(alt,edge/radius);
            let interval = max(column-next,vec2f(0.));
            let phase = mix(vec3f(phaseR),upper,smoothstep(16.,29.,alt));
            let albedo = (AIR_RAY*interval.x*phase+AIR_MIE*interval.y*phaseM)
                /max(airTau(interval),vec3f(1.e-10));
            let trNext = exp(-airTau(next)*tauScale);
            let offset = (.5*(s+edge))*ray;
            var incident = airSource(closest-offset,light);
            if far>0. {
                incident += cloudTransmission*exp(airTau(column+next)*tauScale-total)*airSource(closest+offset,light);
            }
            scatter += albedo*incident*max(vec3f(0.),trNext-tr);
            tr = trNext;
            column = next;
            s = edge;
        }
    }
    // Crisp cerulean-sapphire moonlight scattering at the horizon.
    let illumination = mix(vec3f(1.,.973,.92),vec3f(.074,.140,.252),night);
    var color = transmit*behind + illumination*scatter;

    // Delicate luminous cyan-blue stratospheric rim haze right at ~16.5 km,
    // leaving a crisp dark stratospheric gap (30-78 km) beneath the airglow.
    let ice = airShell(b,16.5,2.7,fp);
    if ice>0. {
        let s = sqrt(max(0.,(AIR_R+16.5-b)*(AIR_R+16.5+b)));
        let p = closest-s*ray;
        let incident = airSource(p,light);
        let chord = max(0.,-dot(p,light));
        let tangent = p+chord*light;
        let wave = .58*sin(dot(tangent,vec3f(.013,.004,.007)))
                  +.23*sin(dot(tangent,vec3f(.037,-.012,.024)));
        let cone = sqrt(fp*fp+chord*chord*.0093*.0093);
        let frost = airShell(length(tangent),12.+wave,1.6,cone);
        let extinction = .026+.008*sin(dot(tangent,vec3f(.009,.002,.011)))+.032*(1.-cloudTransmission);
        let direct = exp(-2.*extinction*frost);
        let source = mix(incident*airPhase(cosTheta,.855)*direct,incident*vec3f(.12,.38,.78),night);
        let iceTr = exp(-.0048*ice);
        color = mix(source,color+far*cloudTransmission*transmit*(1.-iceTr)*(source-behind),iceTr);
    }

    // Unified, razor-thin asymmetric emerald-gold airglow ribbon with gravity waves
    // and a whisper-thin velvety O(1D) crimson veil hovering far above.
    if night>0. {
        let nTan = normalize(closest);
        let gw = 1. + .16*sin(dot(nTan,vec3f(19.,7.,13.)))
                    + .09*sin(dot(nTan,vec3f(-11.,23.,17.)))
                    + .05*sin(dot(nTan,vec3f(37.,-29.,19.)));
        let naGold = phAirShellAsym(b, 91.2, 2.5, 6.2, fp);    // Tightly coupled Na/OH warm underside
        let greenPeak = phAirShellAsym(b, 94.0, 2.3, 11.2, fp); // O(1S) 557.7 nm seamless emerald peak
        let ruby = airShell(b, 236., 98., fp);                  // O(1D) 630 nm delicate crimson veil
        let glow = vec3f(.026,.023,.0042)*(naGold/390.)*gw
                 + vec3f(.021,.056,.0125)*(greenPeak/430.)*gw
                 + vec3f(.0076,.00095,.00068)*(ruby/1390.);
        color += night*(1.+far*transmit)*glow;
    }
    return color;
}
