// Import bcc_field.wgsl, understory.wgsl and epiphytes.wgsl first.
// base is the unmodified material, du = fwidth(uv) before divergence. Use
// the anatomical face for underside. For a view-facing N and unit vectors
// U,V pointing towards increasing leaf UV, shade with normalize(N-U*slope.x
// -V*slope.y). The side correction is already applied. Film is the fraction
// of wet cuticle, intended for a separate dielectric lobe.
struct Cuticle { tissue: UnderstoryLeaf, slope: vec2f, film: f32 }

// p is in blade-length units. Derivatives below refer to this chart, never
// screen axes. Fade noise by its projected period and keep the lost power
// for roughness. Components are value, two slopes and lost power.
fn cu_field(p: vec2f, pitch: f32, pixel: f32, key: u32) -> vec4f {
    let keep = 1.-smoothstep(.243,.968,pitch*pixel);
    if keep<=0. { return vec4f(0,0,0,1); }
    let f = bcc_noise(vec3f(p*pitch,17.13),key);
    return vec4f(f.xyz*keep,1.-keep*keep);
}

// Periodic Gaussian cross-section and its derivative. Add pixel variance
// w²/12 to the width and conserve the integral. The gradient is scaled to
// a unit height/width ratio, so thinner veins also get proportionally lower.
fn cu_rib(phase: f32, grad: vec2f, sigma: f32, du: vec2f) -> vec3f {
    let x = fract(phase+.5)-.5;
    let w = dot(abs(grad),du);
    let inv = inverseSqrt(sigma*sigma+w*w/12.);
    let z = x*inv;
    let ratio = sigma*inv;
    let weight = ratio*exp(-.5*z*z);
    let keep = 1.-smoothstep(.399,.986,w);
    let direction = grad*inverseSqrt(max(.000001,dot(grad,grad)));
    return vec3f(mix(2.506628*sigma,weight,keep),-direction*(keep*weight*z*ratio));
}

struct cu_Blade {
    tissue: UnderstoryLeaf, slope: vec2f, margin: f32,
}

// The shield's chart origin sits at the stalk insertion ahead of the cleft.
// Oblique ribs grow off the midrib. In the two rear lobes they give way
// to a fan carried directly by the petiole. Blend to avoid crossed ribs.
fn cu_taro(base: UnderstoryLeaf, q: vec2f, du: vec2f, warp: vec3f, age: f32,
           tone: f32, fp: f32) -> cu_Blade {
    let r = length(q);
    let x = abs(q.x);
    let hand = sign(q.x);
    let cell = q.y-.612*x+.204*x*x;
    let front = smoothstep(-.051,.129,cell);
    let tip = saturate(q.y*1.17);
    let mid = cu_rib(q.x+.008*warp.x,vec2f(1,0)+.008*warp.yz,.0067-.0044*tip,du);
    let sweep = vec2f(hand*(-.612+.408*x),1.);
    let a = 10.*q.y+3.*tone;
    let phase = 8.53*cell+.12*sin(a)+.31*q.x+warp.x;
    let grad = 8.53*sweep+vec2f(.31,1.2*cos(a))+warp.yz;
    let branch = cu_rib(phase,grad,.036-.014*tip,du);
    let split = smoothstep(.056,.358,x);
    let fork = cu_rib(phase-.402*split,grad-vec2f(1.59*hand,0.),.021,du);
    let angle = atan2(x+.00001,q.y);
    let fan = angle*(11./us_tau)+.412*q.x+.14*sin(7.*r+4.*tone)+warp.x;
    let dr = q/max(.017,r);
    let radial = vec2f(q.y*hand,-x)*(11./us_tau)/max(.00029,r*r)
               + vec2f(.412,0.)+.98*cos(7.*r+4.*tone)*dr+warp.yz;
    let spoke = cu_rib(fan,radial,.032,du);
    let ribs = mix(spoke,(1.-.31*split)*branch+.49*split*fork,front);
    let neck = smoothstep(-.014,.079,q.y);
    let hub = exp(-dot(q,q)/.00063);
    let network = smoothstep(.012,.061,r);
    let vein = saturate(hub+network*(mid.x*neck+.79*ribs.x*(1.-mid.x*neck)));
    let flute = mix(sin(us_tau*fan)*(1.-smoothstep(.18,.63,dot(abs(radial),du))),
                    sin(us_tau*phase)*(1.-smoothstep(.18,.63,dot(abs(grad),du))),front);
    let tangent = mix(radial,grad,front);
    let folds = tangent*inverseSqrt(max(.01,dot(tangent,tangent)))*flute;
    let slope = .549*neck*mid.yz+network*(.348*ribs.yz+.117*folds)-.313*hub*dr;

    // Replace the broad filtered vein tint and optical path of ep_taro_leaf.
    // Adding a second set over the first would leave wide pale halos.
    let rim = length(q*vec2f(1.,select(1.14,.543,q.y>0.)));
    let wash = us_stripe(2.51*q.y+2.*x+tone,.434,13.*fp);
    let dry = smoothstep(1.207,1.398,age+.72*rim+.10*wash);
    let straw = vec3f(.279,.153,.041)*dry;
    let ink = vec3f(.256,.323,.117)*(1.-dry);
    let lamina = (base.albedo-.52*base.vein*ink-(.88+.47*base.vein)*straw)/(1.-.52*base.vein);
    let body = mix(lamina,ink,.52*vein)+(.88+.47*vein)*straw;
    let sigma = mix(vec3f(7.35,4.08,11.56),vec3f(4.28,7.22,12.04),dry);
    let tau = base.transmission*exp(-.315*sigma*(vein-base.vein));
    let leaf = UnderstoryLeaf(max(vec3f(0),body),tau,base.rough,vein);
    return cu_Blade(leaf,slope,smoothstep(.353,.476,rim));
}

// Alternating rows with smaller daughter veins. Only mature nest ferns
// carry rows of fertile spore cases, visible through the lower cuticle.
fn cu_oblique(base: UnderstoryLeaf, uv: vec2f, du: vec2f, warp: vec3f, width: f32,
              count: f32, sweep: f32, tone: f32, fertility: f32, underside: bool) -> cu_Blade {
    let x = 2.*uv.x-1.;
    let r = abs(x);
    let s = uv.y;
    let a = 12.*s+3.*tone;
    let phase = count*(s-sweep*r*(1.-.47*s))+.34*x+.142*sin(a)+warp.x;
    let grad = vec2f((.34-count*sweep*sign(x)*(1.-.47*s))*2./width,
        count*(1.+.47*sweep*r)+1.704*cos(a))+warp.yz;
    let major = cu_rib(phase,grad,.047,du);
    let fork = smoothstep(.21,.90,r);
    let child = cu_rib(phase-.38*fork,grad-vec2f(1.32*sign(x)/width,0.),.033,du);
    let mid = cu_rib(.5*x,vec2f(1./width,0.),.021-.013*s,du);
    let ribs = major*(1.-.31*fork)+.57*child*fork;
    let ripple = sin(us_tau*phase)*(1.-smoothstep(.19,.64,dot(abs(grad),du)));
    let folds = grad*inverseSqrt(max(.001,dot(grad,grad)))*ripple;
    let slope = .51*mid.yz+.275*ribs.yz+.076*folds;
    let spores = fertility*cu_rib(phase,grad,.132,du).x*smoothstep(.14,.29,r)
               *(1.-smoothstep(.53,.73,r))*smoothstep(.17,.33,s)*(1.-smoothstep(.74,.89,s));
    let rust = spores*f32(underside);
    let blade = base.albedo*(.982+.211*ribs.x-.23*mid.x);
    let albedo = mix(blade,vec3f(.129,.049,.011),rust);
    let tissue = UnderstoryLeaf(albedo,base.transmission*(1.-.55*spores),
        base.rough+.138*rust,max(base.vein,.63*ribs.x));
    return cu_Blade(tissue,slope+.19*rust*major.yz,smoothstep(.77,1.,r));
}

fn cu_palm(base: UnderstoryLeaf, uv: vec2f, du: vec2f, width: f32, tone: f32) -> cu_Blade {
    let x = uv.x-.5;
    let rib = cu_rib(x,vec2f(1./width,0.),.044-.024*uv.y,du);
    let pleat = cu_rib(7.*x+.24*uv.y+tone,vec2f(7./width,.24),.079,du);
    return cu_Blade(base,.493*rib.yz+.19*pleat.yz,smoothstep(.37,.5,abs(x)));
}

// Independent offsets and two attributes per site. Site coordinates are
// fixed in leaf space so wind, a moving light and the mirror see one skin.
fn cu_site(ij: vec2f, seed: u32) -> vec4f {
    let q = bitcast<vec2u>(vec2i(ij));
    var h = seed + q.x*0x8da6b343u + q.y*0xd8163841u;
    h = (h^(h>>16u))*0x7feb352du;
    h = (h^(h>>15u))*0x846ca68bu;
    h ^= h>>16u;
    return (vec4f((vec4u(h)>>vec4u(0,8,16,24))&vec4u(255u))+.5)/256.;
}

// Small vascular loops bound slightly inflated islands of tissue. Stretch
// the cells along the divergent secondary veins. Use the nearest two sites
// to differentiate the edge and the pillow in the same coordinates.
fn cu_areoles(p: vec2f, du: vec2f, warp: vec3f, key: u32) -> vec3f {
    let u = vec2f(33.,-5.71);
    let v = vec2f(-17.1*sign(p.x),43.7);
    let z = vec2f(dot(p,u),dot(p,v))+vec2f(2.7,-1.9)*warp.x;
    let a = u+2.7*warp.yz;
    let b = v-1.9*warp.yz;
    let w = max(dot(abs(a),du),dot(abs(b),du));
    let keep = 1.-smoothstep(.19,.885,w);
    if keep<=0. { return vec3f(0); }
    var first = vec3f(16.);
    var second = first;
    for (var j=-1;j<=1;j++) {
        for (var i=-1;i<=1;i++) {
            let o = vec2f(f32(i),f32(j));
            let site = cu_site(floor(z)+o,key);
            let d = fract(z)-o-.5-.79*(site.xy-.5);
            let trial = vec3f(dot(d,d),d);
            if trial.x < first.x {
                second = first;
                first = trial;
            } else if trial.x < second.x {
                second = trial;
            }
        }
    }
    let f = sqrt(max(first.x,.000001));
    let g = sqrt(max(second.x,.000001));
    let local = .5*(second.yz/g-first.yz/f);
    let row = a*local.x+b*local.y;
    let wall = cu_rib(min(.435,.5*(g-f)),row,.048,du);
    let height = (.19-first.x)*.67+.58*(wall.x-.211);
    let pillow = (a*first.y+b*first.z)/40.;
    return vec3f(height,.111*wall.yz-.107*pillow)*keep;
}

// A dry spot has a dark recessed centre, a yellow chlorophyll-loss ring
// and an intact outer margin. Keep support inside the jittered site's cell.
fn cu_lesion(q: vec2f, pixel: f32, age: f32, edge: f32, grain: f32, key: u32) -> vec4f {
    let z = 15.6*q;
    let w = 15.6*pixel;
    let keep = 1.-smoothstep(.105,.486,w);
    if keep<=0. { return vec4f(0.); }
    let rnd = cu_site(floor(z),key);
    let chance = .038+.242*age*age+.133*edge;
    if rnd.w>=chance { return vec4f(0.); }
    let offset = fract(z)-.5-.29*(rnd.xy-.5);
    let d = length(offset);
    let radius = (.054+.113*rnd.z*rnd.z)*clamp(1.+.176*grain,.76,1.16);
    let soft = min(.094,.085*radius+.47*w);
    let core = 1.-smoothstep(.72*radius-soft,.72*radius+soft,d);
    let ring = 1.-smoothstep(1.32*radius-soft,1.32*radius+soft,d);
    let grad = offset*(.114*(ring-core)/max(.001,d));
    return keep*vec4f(core,ring-core,grad);
}

// A pinned cap has height .30 R (1-r²/R²)². Its slope reaches zero
// at the contact circle. Suppress the specular tilt below a pixel radius.
fn cu_bead(p: vec2f, pixel: f32, key: u32) -> vec3f {
    let z = p*28.4;
    let spacing = 28.4*pixel;
    if spacing>.24 { return vec3f(0.); }
    let rnd = cu_site(floor(z),key);
    let radius = .053+.142*rnd.z*rnd.z;
    let r = (fract(z)-.5-.54*(rnd.xy-.5))/radius;
    let h = saturate(1.-dot(r,r));
    let keep = (1.-smoothstep(.32,1.24,spacing/radius))*smoothstep(.33,.71,rnd.w);
    return keep*vec3f(smoothstep(0.,.39,h),-1.2*h*r);
}

fn cuticle(base: UnderstoryLeaf, uv: vec2f, kind: u32, age: f32, tone: f32,
           du: vec2f, underside: bool) -> Cuticle {
    // Relative chart metric. Taro exactly inverts ep_taro's projection.
    // The narrow blades use mean aspect ratios. Only the renderer has the
    // local UV-to-metre map, so bead size scales with the specimen here.
    let scale = array<vec2f,10>(vec2f(.178,1),vec2f(0),vec2f(0),vec2f(0),
        vec2f(.55,1),vec2f(0),vec2f(.221,1),vec2f(1,1./.782),
        vec2f(.127,1),vec2f(0))[min(kind,9u)];
    if scale.x<=0. { return Cuticle(base,vec2f(0),0.); }
    let p = (uv-vec2f(.5,.296))*scale;
    let footprint = abs(du)*scale;
    let pixel = max(footprint.x,footprint.y);
    let near = 1.-smoothstep(.017,.076,pixel);
    let humid = .46+.23*(tone-.5)-.32*age;
    let face = select(1.,.14,underside);
    let film_mean = .194*face*humid;
    if near<=0. { return Cuticle(base,vec2f(0),film_mean); }
    let key = kind*123473u+u32(round(255.*age))*337u+u32(round(255.*tone));
    let cloud = cu_field(p,6.8,pixel,key+1u);
    let pulp = cu_field(p,23.7,pixel,key+2u);
    let grain = cu_field(p,83.6,pixel,key+3u);
    let warp = vec3f(.107*cloud.x+.047*pulp.x,.107*6.8*cloud.yz+.047*23.7*pulp.yz);
    var blade: cu_Blade;
    switch kind {
        case 0u: {
            blade = cu_oblique(base,uv,footprint,warp,scale.x,13.+8.*tone,.078,tone,0.,underside);
        }
        case 4u: {
            blade = cu_oblique(base,uv,footprint,warp,scale.x,8.+6.*tone,.276,tone,0.,underside);
        }
        case 6u: {
            let fertile = smoothstep(.41,.72,age)*smoothstep(.33,.68,tone);
            blade = cu_oblique(base,uv,footprint,warp,scale.x,23.+14.*tone,.113,tone,fertile,underside);
        }
        case 7u: {
            blade = cu_taro(base,p,footprint,warp,age,tone,max(du.y,.22*du.x));
        }
        default: { blade = cu_palm(base,uv,footprint,scale.x,tone); }
    }

    let tissue = blade.tissue;
    let loops = cu_areoles(p,footprint,warp,key+5u)*(1.-.75*tissue.vein);
    let spot = cu_lesion(p,pixel,age,blade.margin,grain.x,key+6u);
    let injury = spot.x+spot.y;
    let wet = saturate(humid+.61*cloud.x+.38*pulp.x-.14*blade.margin)*(1.-injury);
    let dew = cu_bead(p,pixel,key+7u)*saturate(1.9*wet)*f32(!underside);
    let film = saturate(.194*wet*face+.934*dew.x);
    let tint = vec3f(.32,.212,.058)*cloud.x+vec3f(.218,.178,.121)*pulp.x;
    let detail = .13*grain.x+.236*loops.x-.104*wet*face-.176*dew.x;
    let green = tissue.albedo*clamp(1.+tint+detail,vec3f(.45),vec3f(1.61));
    let amber = vec3f(.264,.151,.036)*(.97+.236*pulp.x);
    let color = green*(1.-injury)+vec3f(.053,.019,.006)*spot.x+amber*spot.y;
    let tau = tissue.transmission*exp(-.261*pulp.x-.112*loops.x-1.71*injury);

    let power = vec3f(.052,.070,.041);
    let texture_slope = power.x*cloud.yz+power.y*pulp.yz+power.z*grain.yz;
    // A wrinkle bends the two surfaces together. A vein bulges outwards
    // on both faces and stands prouder on the underside.
    let relief = select(1.,-1.,underside)*texture_slope+select(1.,1.24,underside)*blade.slope;
    let slope = relief+loops.yz+spot.zw+dew.yz;
    // The BCC component slope variance is .58471. Add the part lost to
    // filtering in GGX alpha², with alpha = perceptual roughness squared.
    let lost = .58471*dot(power*power,vec3f(cloud.w,pulp.w,grain.w));
    let rough = clamp(tissue.rough+.064*pulp.x+.17*injury-.053*wet*face-.093*dew.x,.213,.913);
    let broadened = sqrt(sqrt(rough*rough*rough*rough+lost));
    let leaf = UnderstoryLeaf(mix(base.albedo,color,near),mix(base.transmission,tau,near),
        mix(base.rough,broadened,near),mix(base.vein,tissue.vein,near));
    return Cuticle(leaf,slope*(near*inverseSqrt(1.+2.65*dot(slope,slope))),mix(film_mean,film,near));
}
