// Moving oral aperture and wet tissue, in head-local mm (+Y up, +Z forward).
// Inés (Rafael Carício) supplies the rim convention and penumbra model.
// Nobody (Ediz Ege Mercan) informs the enamel, papillae and cavity return.
// The angular integration, filtered relief and two-interface shading below
// use no textures. Supply the posed rims once per head, rest charts per hit.
//   let light = oral_aperture_light_visible(a, p, key, fill, key_vis);
//   let s = oral_dental_surface(a, p, upper, tooth_weight, stain, age, seed, fp);
//   let rgb = oral_shade(s, oral_arch_frame(n, upper), view, light);
// Use oral_gnm_tongue on head-local rest positions and oral_cavity_mucosa
// on the mouth lining. Only the external lips take exterior lighting.

// Each curve is uniformly spaced across its own [left X, right X] interval.
// Each vec4 packs upper Y, lower Y, upper Z, lower Z at the same X.
struct ORAL_Aperture {
    lip_x_mm: vec2f,
    arch_x_mm: vec2f,
    lip_rim: array<vec4f, 33>,
    incisal: array<vec4f, 17>,
}

// Unit direction toward the source and linear RGB irradiance normal to it.
struct ORAL_Lamp {
    dir: vec3f,
    irradiance: vec3f,
}

struct ORAL_Light {
    key: ORAL_Lamp,
    fill: ORAL_Lamp,
    bounce: vec3f,
}

const ORAL_PI = 3.14159265359;
const ORAL_KEY_RADIUS = 0.36;
const ORAL_FILL_RADIUS = 0.66;

fn oral_lip_at(a: ORAL_Aperture, x: f32) -> vec4f {
    let u = 32.0 * saturate((x - a.lip_x_mm.x) / max(0.001, a.lip_x_mm.y - a.lip_x_mm.x));
    let i = min(31u, u32(u));
    return mix(a.lip_rim[i], a.lip_rim[i + 1u], u - f32(i));
}

fn oral_arch_at(a: ORAL_Aperture, x: f32) -> vec4f {
    let u = 16.0 * saturate((x - a.arch_x_mm.x) / max(0.001, a.arch_x_mm.y - a.arch_x_mm.x));
    let i = min(15u, u32(u));
    return mix(a.incisal[i], a.incisal[i + 1u], u - f32(i));
}

// Integrate a separable soft source between two margins. Both limits clip
// the SAME source. Multiplying independent smoothsteps leaks 25% of the
// light through two coincident opaque edges at the centre of a closed mouth.
fn oral_window(p: vec3f, slope: vec2f, bounds: vec2f, rim: vec4f,
               spread: vec2f, occluder: vec2f) -> f32 {
    let dz = max(rim.zw - p.z, vec2f(0));
    let gap = (rim.xy - p.y - slope.y * dz) * vec2f(1, -1);
    let blocked = occluder * (1.0 - smoothstep(-spread, spread, gap));
    let height = saturate(1.0 - blocked.x - blocked.y);
    let x = p.x + 0.5 * slope.x * (dz.x + dz.y);
    let r = 0.5 * (spread.x + spread.y);
    let width = smoothstep(-r, r, x - bounds.x) - smoothstep(-r, r, x - bounds.y);
    return height * mix(1.0, saturate(width), max(occluder.x, occluder.y));
}

// Test the lip seal at the projected aperture, never at the shaded
// tooth's own X. The lateral stomion can be tucked under an open smile.
fn oral_open_gate(rim: vec4f) -> f32 {
    return smoothstep(0.0,0.35,rim.x-rim.y);
}

fn oral_visibility(a: ORAL_Aperture, p: vec3f, dir: vec3f, radius: f32) -> f32 {
    if (dir.z <= 0.0 || a.lip_x_mm.y <= a.lip_x_mm.x) { return 0.0; }
    let slope = dir.xy / max(0.05,dir.z);
    // Project both edges independently. A protruding lower jaw can have a
    // different lateral intersection from the fixed upper incisors.
    let x = p.x + slope.x * max(oral_lip_at(a,p.x).zw-p.z,vec2f(0));
    let top = oral_lip_at(a,x.x);
    let bottom = oral_lip_at(a,x.y);
    // Even a curved, fully closed seam with unequal Z can otherwise show
    // a false opening between the upper and lower projected columns.
    let seal = oral_open_gate(oral_lip_at(a,0.5*(x.x+x.y)));
    if (seal == 0.0) { return 0.0; }
    let rim = vec4f(top.x,bottom.y,top.z,bottom.w);
    let spread = 0.55 + radius*max(rim.zw-p.z,vec2f(0));
    let lips = oral_window(p,slope,a.lip_x_mm,rim,spread,vec2f(1));

    let tx = p.x + slope.x*max(oral_arch_at(a,p.x).zw-p.z,vec2f(0));
    let upper = oral_arch_at(a,tx.x);
    let lower = oral_arch_at(a,tx.y);
    let arch = vec4f(upper.x,lower.y,upper.z,lower.w);
    let path = max(arch.zw-p.z,vec2f(0));
    // Release a tooth's own edge at contact, retaining the occlusion of the
    // opposite arch behind it. Depth comes entirely from the live geometry.
    let teeth = oral_window(p,slope,a.arch_x_mm,arch,0.55+radius*path,
                            smoothstep(vec2f(0),vec2f(1.9),path));
    return smoothstep(0.0,0.24,dir.z)*seal*lips*teeth;
}

// Cosine-weighted escape fraction G. The marginal CDF of either slope
// s is (1 + s / sqrt(1+s*s)) / 2. Integrate all 32 lip segments, clip
// each angular interval against the two incisal edges independently.
fn oral_escape(a: ORAL_Aperture, p: vec3f) -> f32 {
    let dx = (a.lip_x_mm.y-a.lip_x_mm.x)/32.0;
    if (dx <= 0.0) { return 0.0; }
    let tooth = oral_arch_at(a,p.x);
    let reach = max(0.0,0.5*(tooth.z+tooth.w)-p.z);
    var g = 0.0;
    for (var i = 0u; i < 32u; i++) {
        let rim = 0.5*(a.lip_rim[i]+a.lip_rim[i+1u]);
        let gate = oral_open_gate(rim);
        if (gate == 0.0) { continue; }
        let x = a.lip_x_mm.x+dx*(f32(i)+0.5);
        let depth = max(0.55,0.5*(rim.z+rim.w)-p.z);
        let tx = mix(p.x,x,saturate(reach/depth));
        let arch = oral_arch_at(a,tx);
        let path = arch.zw-p.z;
        let side = min(tx-a.arch_x_mm.x,a.arch_x_mm.y-tx);
        let y = (rim.xy-p.y)/max(vec2f(0.55),rim.zw-p.z);
        let y_arch = (arch.xy-p.y)/max(vec2f(0.55),path);
        let wall = smoothstep(vec2f(0),vec2f(1.9),path);
        let clipped = vec2f(min(y.x,y_arch.x),max(y.y,y_arch.y));
        let s = vec4f((x-p.x+vec2f(-0.5,0.5)*dx)/depth,mix(y,clipped,wall));
        let c = s*inverseSqrt(1.0+s*s);
        let width = (c.y-c.x)*mix(1.0,smoothstep(-1.0,1.0,side),max(wall.x,wall.y));
        g += gate*width*max(0.0,c.z-c.w);
    }
    return saturate(0.25*g);
}

// Visibility from the external shadow map applies to the direct key.
// Neighboring walls can still collect light. A closed seal gives G = 0
// and zero direct flux, so even the glossy return is exactly black.
fn oral_aperture_light_visible(a: ORAL_Aperture, p_mm: vec3f, key: ORAL_Lamp,
                               fill: ORAL_Lamp, key_vis: f32) -> ORAL_Light {
    let k = saturate(key_vis)*oral_visibility(a,p_mm,key.dir,ORAL_KEY_RADIUS);
    let f = oral_visibility(a,p_mm,fill.dir,ORAL_FILL_RADIUS);
    let g = oral_escape(a,p_mm);
    let rho = vec3f(0.56,0.215,0.185);
    let incoming = key.irradiance*(.18+.82*saturate(key.dir.z))
                 + fill.irradiance*(.35+.65*saturate(fill.dir.z));
    let retained = rho*(1.0-.65*g);
    let bounce = incoming*pow(g,.72)*(1.45*retained/(1.0-retained));
    return ORAL_Light(ORAL_Lamp(key.dir,key.irradiance*k),
                      ORAL_Lamp(fill.dir,fill.irradiance*f),bounce);
}

fn oral_aperture_light(a: ORAL_Aperture, p_mm: vec3f, key: ORAL_Lamp, fill: ORAL_Lamp) -> ORAL_Light {
    return oral_aperture_light_visible(a,p_mm,key,fill,1.0);
}

// Intrinsic material. Slope is d(height_mm)/d(chart_mm). Alpha is the
// GGX slope parameter of the saliva film. F0 is for the dry substrate.
// Pass the full pixel footprint in rest-chart mm as fp_mm, zero for a point.
struct ORAL_Surface {
    albedo: vec3f,
    transmission: vec3f,
    slope: vec2f,
    alpha: f32,
    f0: f32,
    wetness: f32,
    wrap: f32,
}

// The X axis follows the arch around the molars. Its tangent stays
// defined even on a cheek-facing tooth where projecting +X would vanish.
// Lower crowns have a reflected chart, with the root pointing DOWN.
fn oral_arch_frame(normal: vec3f, is_upper: bool) -> mat3x3f {
    let n = normalize(select(vec3f(0,0,1),normal,dot(normal,normal)>1e-12));
    let t = select(cross(vec3f(0,1,0),n),vec3f(1,0,0)-n*n.x,abs(n.y)>0.9999);
    let x = normalize(t);
    return mat3x3f(x,select(-1.0,1.0,is_upper)*cross(n,x),n);
}

// Nearest point on the live incisal polyline in the occlusal plane.
// Accumulate signed arc length from the central contact. Extend the last
// segment posteriorly to keep the chart moving past the last sample.
fn oral_arch_chart(a: ORAL_Aperture, p: vec3f, is_upper: bool) -> vec2f {
    let center = 0.5*(a.arch_x_mm.x+a.arch_x_mm.y);
    let side = select(-1,1,p.x>=center);
    let dx = f32(side)*(a.arch_x_mm.y-a.arch_x_mm.x)/16.0;
    let start = a.incisal[8];
    var prev = vec3f(center,select(start.yw,start.xz,is_upper));
    var best = 1e20;
    var arc = 0.0;
    var chart = vec2f(0);
    for (var i = 1; i <= 9; i++) {
        let row = a.incisal[u32(8+side*min(i,8))];
        let next = select(vec3f(center+dx*f32(i),select(row.yw,row.xz,is_upper)),
                          prev-vec3f(0,0,34),i==9);
        let span = next-prev;
        let v = p.xz-prev.xz;
        let t = saturate(dot(v,span.xz)/max(1e-6,dot(span.xz,span.xz)));
        let d = v-t*span.xz;
        let length_mm = length(span.xz);
        if (dot(d,d)<best) {
            best = dot(d,d);
            chart = vec2f(f32(side)*(arc+t*length_mm),
                          select(-1.0,1.0,is_upper)*(p.y-prev.y-t*span.y));
        }
        arc += length_mm;
        prev = next;
    }
    return chart;
}

// X from tooth centre, Y from incisal edge toward root. Crown = width,
// height in mm. Yellowing controls dentin absorption independently of pose.
fn oral_enamel(xy_mm: vec2f, crown_mm: vec2f, yellowing: f32, age: f32,
                grain: vec4f, fp_mm: f32) -> ORAL_Surface {
    let dx = 2.0 / max(0.1, crown_mm.x);
    let x = xy_mm.x * dx;
    let h = max(0.0, xy_mm.y);
    let margin = crown_mm.y - h;
    let cervical = 1.0 - smoothstep(0.0, 3.5, margin);
    let wear = smoothstep(24.0,84.0,age)*(0.55+0.45*grain.x);
    let stain = saturate(yellowing+0.21*wear+0.11*(grain.y-0.5));
    let dentin = mix(vec3f(0.635, 0.555, 0.435), vec3f(0.560, 0.428, 0.292), stain);
    let core = mix(vec3f(0.69, 0.63, 0.54), dentin, 0.37 + 0.63 * cervical);
    let band = 1.0 - smoothstep(0.0, (1.55+0.16*cos(9.6*x))*(1.0-0.42*wear),h);
    let width = sqrt(0.09 * 0.09 + fp_mm * fp_mm / 6.0);
    let edge = (h - 0.10) / width;
    let scatter = 0.050 * (0.09 / width) * exp(-edge * edge);
    let thin = smoothstep(0.68, 1.0, abs(x));
    let approximal = mix(vec3f(1),vec3f(1.04,0.80,0.50),thin*0.38);
    // A narrow craze originates at the worn edge. Conserve optical
    // depth under minification and let the saliva bridge the fissure.
    let crack_w = sqrt(0.024*0.024+fp_mm*fp_mm/6.0);
    let crack_x = xy_mm.x-(grain.z-0.5)*0.61*crown_mm.x+0.048*sin(3.1*h+5.0*grain.x);
    let crack = wear*smoothstep(0.29,0.75,grain.y)*(1.0-smoothstep(1.0,3.5+3.0*grain.z,h))
              * exp(-crack_x*crack_x/(crack_w*crack_w))*0.024/crack_w;
    let worn = mix(vec3f(0.445,0.461,0.475),dentin,wear*0.61);
    let body = (mix(core,worn,band)+scatter)*approximal*exp(-crack*vec3f(0.18,0.26,0.39));
    let through = 0.24 * band * vec3f(1, 0.94, 0.86) + 0.10 * thin * vec3f(1, 0.62, 0.30);
    // Perikymata at eight cycles/mm fade into slope variance. The margin
    // draws a saliva meniscus whose normal tips in the root direction.
    let bead = 1.0 - smoothstep(0.03, 0.42, abs(margin));
    let gain = 1.0 - smoothstep(0.028, 0.0625, fp_mm);
    let wave = 0.048 * sin(16.0 * ORAL_PI * h + 1.7 * x * x);
    let ridge = gain * wave * vec2f(3.4 * x * dx / (16.0 * ORAL_PI), 1.0);
    let slope = vec2f(0.035 * sin(8.1 * x), -0.26 * bead) + ridge;
    let dry = saturate(grain.w+0.17*wear);
    let film = 0.074 * mix(0.55,1.0,dry) * (1.0 - 0.60 * bead);
    let alpha = sqrt(film * film + 0.25 * 0.048 * 0.048 * (1.0 - gain * gain));
    let wetness = mix(0.92-0.22*dry,1.0,bead);
    return ORAL_Surface(body, through, slope, alpha, 0.056, wetness, 0.20);
}

fn oral_tooth_enamel(xy_mm: vec2f, crown_mm: vec2f, yellowing: f32, fp_mm: f32) -> ORAL_Surface {
    return oral_enamel(xy_mm,crown_mm,yellowing,24.0,vec4f(0.5,0.5,0.5,1.0),fp_mm);
}

// Two branching vessel depths. Each strand's attenuation is proportional
// to its filtered cross section, in optical density before exponentiation.
fn oral_capillaries(xy: vec2f, fp: f32) -> vec3f {
    let y = xy.y;
    let x = xy.x+0.21*sin(2.6*y+0.7*xy.x)+0.09*sin(5.1*y);
    let trunk = x-3.8*floor(x/3.8+0.5);
    let branch = trunk-0.52*max(0.0,4.8-y);
    let w = sqrt(vec2f(0.082*0.082,0.045*0.045)+fp*fp/6.0);
    let d = vec2f(trunk,branch)/w;
    let veins = exp(-d*d)*vec2f(0.082,0.045)/w;
    let density = veins.x+0.62*veins.y*smoothstep(0.0,0.7,4.8-y);
    return exp(-vec3f(0.051,0.30,0.23)*density*smoothstep(0.42,2.7,y));
}

// X is signed distance along the free margin from an interdental papilla.
// Y runs apically from the margin through attached gum to alveolar mucosa.
fn oral_gingiva(xy_mm: vec2f, fp_mm: f32) -> ORAL_Surface {
    let y = max(0.0, xy_mm.y);
    let attached = smoothstep(0.1, 1.4, y);
    let mucosa = smoothstep(3.0, 5.5, y);
    let keratin = mix(vec3f(0.455, 0.268, 0.236), vec3f(0.392, 0.182, 0.164), attached);
    let color = mix(keratin, vec3f(0.285, 0.070, 0.064), mucosa)*oral_capillaries(xy_mm,fp_mm);
    let w2 = 0.55 + fp_mm * fp_mm / 6.0;
    let ridge = exp(-xy_mm.x * xy_mm.x / w2 - 0.25 * y * y) * sqrt(0.55 / w2);
    let bead = 1.0 - smoothstep(0.0, 0.46, y);
    let slope = -0.15 * ridge * vec2f(2.0 * xy_mm.x / w2, 0.5 * y) + vec2f(0, 0.40 * bead);
    let film = mix(0.085 + 0.052 * attached * (1.0 - mucosa), 0.060, bead);
    return ORAL_Surface(color * (1.0 + 0.10 * ridge), vec3f(0), slope, film, mix(0.060,0.15,bead),
                        1.0 - 0.32 * attached * (1.0 - mucosa), 0.75);
}

fn oral_cell(cell: vec2i) -> vec4f {
    let k = bitcast<vec2u>(cell) * vec2u(0x8da6b343u, 0xd8163841u);
    var h = k.x + k.y + 0x9e3779b9u;
    h = (h ^ (h >> 16u)) * 0x7feb352du;
    h = (h ^ (h >> 15u)) * 0x846ca68bu;
    h ^= h >> 16u;
    return vec4f((vec4u(h) >> vec4u(0, 8, 16, 24)) & vec4u(255)) / 255.0;
}

// Seven anatomical crown widths and heights per quadrant, in mm. The
// mesh supplies tooth coverage. Interpolate around its cervical boundary
// instead of switching tissue abruptly on a single interpolated weight.
fn oral_dental_surface(a: ORAL_Aperture, p: vec3f, is_upper: bool, tooth_weight: f32,
                       yellowing: f32, age: f32, seed: u32, fp_mm: f32) -> ORAL_Surface {
    let chart = oral_arch_chart(a,p,is_upper);
    let upper = array<vec2f,7>(vec2f(8.5,10.5),vec2f(6.6,9.1),vec2f(7.6,10.3),
        vec2f(7.1,8.6),vec2f(6.8,8.0),vec2f(10.4,7.5),vec2f(9.8,7.1));
    let lower = array<vec2f,7>(vec2f(5.5,9.1),vec2f(5.9,9.5),vec2f(6.9,10.6),
        vec2f(7.0,8.6),vec2f(7.2,8.1),vec2f(11.0,7.6),vec2f(10.6,7.2));
    var along = abs(chart.x);
    var id = 0u;
    var crown = select(lower[0],upper[0],is_upper);
    for (var j = 1u; j < 7u; j++) {
        if (along <= crown.x) { break; }
        along -= crown.x;
        crown = select(lower[j],upper[j],is_upper);
        id = j;
    }
    let side = select(-1.0,1.0,chart.x>=0.0);
    let quadrant = select(0u,2u,is_upper)+select(0u,1u,side>0.0);
    let grain = oral_cell(vec2i(i32(7u*quadrant+id),bitcast<i32>(seed)));
    let x = side*(along-0.5*crown.x);
    let papilla = x-select(-0.5,0.5,x>=0.0)*crown.x;
    let scallop = 1.45*exp(-papilla*papilla/1.8);
    let recession = 0.95*smoothstep(40.0,80.0,age)*grain.w;
    let height = crown.y+recession-scallop;
    let gum = oral_gingiva(vec2f(papilla,chart.y-height),fp_mm);
    let enamel = oral_enamel(vec2f(x,chart.y),vec2f(crown.x,height),yellowing,age,grain,fp_mm);
    let width = min(0.5,0.17+0.40*fp_mm);
    let t = smoothstep(0.5-width,0.5+width,tooth_weight);
    // Fold the unresolved normal difference at the saliva meniscus.
    let delta = enamel.slope-gum.slope;
    let a2 = mix(gum.alpha*gum.alpha,enamel.alpha*enamel.alpha,t)
           + 0.5*t*(1.0-t)*dot(delta,delta);
    return ORAL_Surface(mix(gum.albedo,enamel.albedo,t),t*enamel.transmission,
                        mix(gum.slope,enamel.slope,t),sqrt(a2),mix(gum.f0,enamel.f0,t),
                        mix(gum.wetness,enamel.wetness,t),mix(gum.wrap,enamel.wrap,t));
}

// Mouth lining, including the posterior wall. Use a rest chart in mm,
// Y positive into the mouth. The light integral supplies cavity darkness.
fn oral_cavity_mucosa(xy_mm: vec2f, fp_mm: f32) -> ORAL_Surface {
    let phase = dot(xy_mm,vec2f(1.7,0.59))+0.38*sin(2.2*xy_mm.y);
    let folds = (1.0-smoothstep(0.4,1.4,fp_mm))*cos(phase);
    let body = vec3f(0.335,0.078,0.069)*oral_capillaries(xy_mm,fp_mm);
    let slope = 0.038*folds*vec2f(1.7,0.59+0.836*cos(2.2*xy_mm.y));
    return ORAL_Surface(body,vec3f(0),slope,0.103,0.035,0.89,0.84);
}

// Signed distance along the vermilion from the live stomion. Positive
// runs onto the exterior lip, negative runs inside onto wet mucosa.
fn oral_inner_lip(vermilion: vec3f, xy_mm: vec2f, is_upper: bool,
                  gap_mm: f32, fp_mm: f32) -> ORAL_Surface {
    let width = select(1.5,3.0,is_upper);
    let wet = 1.0-smoothstep(0.0,width,xy_mm.y);
    let inside = 1.0-smoothstep(-0.65,0.25,xy_mm.y);
    let mucosa = oral_cavity_mucosa(vec2f(xy_mm.x,-xy_mm.y),fp_mm);
    let w = sqrt(0.24*0.24+fp_mm*fp_mm/6.0);
    let contact = exp(-pow(abs(xy_mm.y)/w,1.6))*0.24/w*(1.0-smoothstep(0.0,1.5,gap_mm));
    let r = 1.0-0.47*contact;
    let tissue = mix(vermilion,mucosa.albedo,inside)*vec3f(r,vec2f(pow(r,1.6)));
    let slope = inside*mucosa.slope*vec2f(1,-1);
    let alpha = mix(sqrt(select(0.011,0.025,is_upper)),0.061,wet);
    return ORAL_Surface(tissue,vec3f(0),slope,alpha,0.035,mix(0.32,0.95,wet),0.68);
}

// Exterior lip-seal darkening and vascular compression (Nobody agiz/dudakboya.wgsl).
// Chromatic transmission extinguishes green and blue faster than red as the lips
// press together, releasing smoothly to vec3f(1.0) once the gap exceeds 4.5 mm.
fn oral_exterior_lip_seal(gap_mm: f32, dist_mm: f32, width_mm: f32) -> vec3f {
    let p = 1.0 - smoothstep(0.4, 4.5, gap_mm);
    let u = max(dist_mm, 0.0) / max(width_mm, 0.1);
    let g = exp(-select(0.0, pow(u, 1.6), u > 0.0));
    let r = mix(1.0, 1.0 - 0.52 * p * g, 1.0);
    let gb = pow(r, 1.6);
    return vec3f(r, gb, gb);
}

// dilNokta. Isolated saliva lenses near the tip, on a coarser 1.05 mm
// lattice independent of the papillae. Return coverage and height slope.
fn oral_saliva(xy_mm: vec2f, fp: f32) -> vec3f {
    let grid = xy_mm/1.05;
    let grain = oral_cell(vec2i(floor(grid)));
    let d = 1.05*(fract(grid)-0.25-0.50*grain.xy);
    let r = mix(0.055,0.11,grain.z);
    let w2 = r*r+fp*fp/6.0;
    let tip = (1.0-smoothstep(4.0,18.0,xy_mm.y))*(1.0-smoothstep(0.18,0.46,fp));
    let spot = tip*step(0.56,grain.w)*exp(-dot(d,d)/w2)*r*r/w2;
    return vec3f(spot,-0.58*r*spot*d/w2);
}

// Dorsal rest chart, X lateral and Y posterior from the tip. The compact
// cubic bump and its analytic slope vanish before the 3x3 stencil changes.
fn oral_tongue(xy_mm: vec2f, coating: f32, fp_mm: f32) -> ORAL_Surface {
    let pitch = 0.47;
    let gain = 1.0 - smoothstep(0.07, 0.5 * pitch, fp_mm);
    var slope = vec2f(0);
    var relief = vec3f(0);
    if (gain > 0.0) {
        let grid = xy_mm / pitch;
        let base = vec2i(floor(grid));
        for (var j = -1; j <= 1; j++) {
            for (var i = -1; i <= 1; i++) {
                let offset = vec2i(i, j);
                let seed = oral_cell(base + offset);
                let d = pitch * (fract(grid) - vec2f(offset) - 0.2 - 0.6 * seed.xy);
                let fungiform = step(0.965, seed.z);
                let drop = step(0.78, seed.w);
                let r = mix(0.19, 0.28, fungiform);
                let t = max(0.0, 1.0 - dot(d, d) / (r * r));
                let height = mix(0.026, 0.042, fungiform);
                slope -= 6.0 * height * d * t * t / (r * r);
                relief += vec3f(1, fungiform, drop) * t * t * t;
            }
        }
    }
    // For h*(1-r²/R²)^3, integral of the bump = pi*R²/4 and that of
    // squared slope = 1.2*pi*h². Carry the lost variance into alpha².
    let density = ORAL_PI / (pitch * pitch);
    let large = 0.035 * 0.28 * 0.28;
    let area = large + 0.965 * 0.19 * 0.19;
    let mean = 0.25 * density * vec3f(area, large, 0.22 * area);
    let detail = saturate(mix(mean, relief, gain));
    let dorsal = smoothstep(3.0, 30.0, xy_mm.y) * (1.0 - smoothstep(7.0, 22.0, abs(xy_mm.x)));
    let base_color = mix(vec3f(0.385, 0.128, 0.118), vec3f(0.51, 0.263, 0.240),
                         saturate(coating) * dorsal);
    let color = mix(base_color * (1.0 + 0.14 * detail.x), vec3f(0.36, 0.085, 0.082), detail.y);
    let drop = oral_saliva(xy_mm,fp_mm);
    let film = mix(0.112+0.055*detail.x,0.026,saturate(drop.x+0.31*detail.z));
    // Mean squared height of the two populations, in mm². Keep the
    // constant expression arithmetic-only for Naga's abstract floats.
    let h2 = 0.965 * 0.026 * 0.026 + 0.035 * 0.042 * 0.042;
    let alpha = sqrt(film * film + 0.6 * density * h2 * (1.0 - gain * gain));
    return ORAL_Surface(color,vec3f(0),gain*slope+drop.yz,alpha,0.035,
                        0.68+0.32*saturate(detail.z+drop.x),0.80);
}

// GNM v4.0 tip landmark. Absolute head Z would coat the anterior tip
// as heavily as the dorsum. Use the undeformed position for both axes.
fn oral_gnm_tongue(rest_mm: vec3f, coating: f32, fp_mm: f32) -> ORAL_Surface {
    return oral_tongue(vec2f(rest_mm.x,117.890-rest_mm.z),coating,fp_mm);
}

// Substrate. Integrate the radial GGX kernel over a disk in the half
// direction plane. Its primitive follows from div(x/(a²+|x|²)).
// Rationalize the dim tail to avoid subtracting nearly equal values.
fn oral_gloss(nv: f32, nl: f32, nh: f32, alpha: f32, radius: f32) -> f32 {
    let a2 = max(1e-6,alpha*alpha);
    let r2 = 0.25*radius*radius;
    let delta = r2-(1.0+(a2-1.0)*nh*nh);
    let root = sqrt(delta*delta+4.0*r2*a2);
    var d = 0.0;
    if (delta > 0.0) {
        d = 0.5*(1.0+delta/root)/(ORAL_PI*r2);
    } else {
        d = 2.0*a2/(ORAL_PI*root*(root-delta));
    }
    let v = nl * sqrt(a2 + (1.0 - a2) * nv * nv);
    let l = nv * sqrt(a2 + (1.0 - a2) * nl * nl);
    return 0.5*nl*d/max(1e-6,v+l);
}

// Saliva. Convolve each box edge with the marginal GGX slope CDF.
// A small film slope sharpens the softbox outline without turning a
// finite emitter into a point highlight or smearing the free margin.
fn oral_wet_box(n: vec3f, v: vec3f, l: vec3f, half_size: vec2f, alpha: f32) -> f32 {
    let r = reflect(-v,n);
    let z = dot(r,l);
    if (z <= 0.0 || dot(n,v) <= 0.0) { return 0.0; }
    let up = select(vec3f(0,1,0),vec3f(0,0,1),abs(l.y)>0.98);
    let x = normalize(cross(up,l));
    let q = vec2f(dot(r,x),dot(r,cross(l,x)))/max(0.001,z);
    let size = max(half_size,vec2f(0.001));
    let hi = size-q;
    let lo = -size-q;
    let w2 = max(1e-6,4.0*alpha*alpha);
    let coverage = saturate(0.5*(hi*inverseSqrt(w2+hi*hi)-lo*inverseSqrt(w2+lo*lo)));
    let projected = 4.0*size.x*size.y/(1.0+0.66*dot(size,size));
    return coverage.x*coverage.y*smoothstep(0.0,0.1,dot(n,l))/projected;
}

fn oral_box_response(s: ORAL_Surface, n: vec3f, v: vec3f, lamp: ORAL_Lamp,
                     radius: f32, half_size: vec2f) -> vec3f {
    let cos_l = dot(n, lamp.dir);
    let nl = saturate(cos_l);
    let nv = saturate(dot(n, v));
    let hv = v + lamp.dir;
    let half_dir = hv * inverseSqrt(max(1e-8, dot(hv, hv)));
    let nh = saturate(dot(n, half_dir));
    let edge = pow(1.0 - saturate(dot(v, half_dir)), 5.0);
    // Immersion changes the tooth/saliva contrast. Share energy between
    // the wet film (n=1.333) and substrate instead of adding a white glint.
    let eta = (1.0 + sqrt(s.f0)) / (1.0 - sqrt(s.f0));
    let contrast = (eta - 1.333) / (eta + 1.333);
    let film = s.wetness * mix(0.0204, 1.0, edge);
    let base = mix(mix(s.f0, contrast * contrast, s.wetness), 1.0, edge);
    let spec = film * oral_wet_box(n,v,lamp.dir,half_size,s.alpha)
             + (1.0 - film) * base * oral_gloss(nv, nl, nh, 0.145, radius);
    let wrap = max(0.0, cos_l + s.wrap) / ((1.0 + s.wrap) * (1.0 + s.wrap));
    // Through-light enters from the back. Its path survives even when the
    // half vector vanishes for diametrically opposed view and light.
    let body = s.albedo * wrap * (1.0 - film) * (1.0 - base) + s.transmission * saturate(-cos_l);
    return lamp.irradiance * (body / ORAL_PI + spec);
}

// A radius alone specifies a square emitter of equal projected area.
fn oral_lamp_response(s: ORAL_Surface, n: vec3f, v: vec3f, lamp: ORAL_Lamp, radius: f32) -> vec3f {
    return oral_box_response(s,n,v,lamp,radius,vec2f(max(0.001,0.886227*radius)));
}

// Orthonormal head-local frame columns follow chart X, chart Y, normal.
// View points toward the camera. Return scene-linear radiance.
fn oral_shade(s: ORAL_Surface, frame: mat3x3f, view: vec3f, light: ORAL_Light) -> vec3f {
    let n = frame * normalize(vec3f(-s.slope, 1.0));
    let key = oral_box_response(s,n,view,light.key,ORAL_KEY_RADIUS,vec2f(0.304,0.294));
    let fill = oral_box_response(s,n,view,light.fill,ORAL_FILL_RADIUS,vec2f(0.61,0.175));
    return key + fill + light.bounce * s.albedo * ((1.0 - s.f0) / ORAL_PI);
}
