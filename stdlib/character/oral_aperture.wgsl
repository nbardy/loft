// Moving oral aperture and wet tissue, in head-local mm (+Y up, +Z forward).
// Inés (Rafael Carício) supplies the rim convention and penumbra model.
// Nobody (Ediz Ege Mercan) informs the enamel, papillae and cavity return.
// The angular integration, filtered relief and two-interface shading below
// use no textures. Supply the posed rims once per head, rest charts per hit.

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

fn oral_visibility(a: ORAL_Aperture, p: vec3f, dir: vec3f, radius: f32) -> f32 {
    let slope = dir.xy / max(0.05, dir.z);
    // Project both edges independently. A protruding lower jaw can have a
    // different lateral intersection from the fixed upper incisors.
    let x = p.x + slope.x * max(oral_lip_at(a, p.x).zw - p.z, vec2f(0));
    let top = oral_lip_at(a, x.x);
    let bottom = oral_lip_at(a, x.y);
    let rim = vec4f(top.x, bottom.y, top.z, bottom.w);
    let spread = 0.55 + radius * max(rim.zw - p.z, vec2f(0));
    let lips = oral_window(p, slope, a.lip_x_mm, rim, spread, vec2f(1));
    let seal = smoothstep(0.0, 0.15, max(top.x - top.y, bottom.x - bottom.y));

    let tx = p.x + slope.x * max(oral_arch_at(a, p.x).zw - p.z, vec2f(0));
    let upper = oral_arch_at(a, tx.x);
    let lower = oral_arch_at(a, tx.y);
    let arch = vec4f(upper.x, lower.y, upper.z, lower.w);
    let path = max(arch.zw - p.z, vec2f(0));
    // Release a tooth's own edge at contact, retaining the occlusion of the
    // opposite arch behind it. Depth comes entirely from the live geometry.
    let teeth = oral_window(p, slope, a.arch_x_mm, arch, 0.52 + 0.46 * path,
                            smoothstep(vec2f(0), vec2f(1.9), path));
    return smoothstep(0.0, 0.24, dir.z) * seal * lips * teeth;
}

// Cosine-weighted escape fraction G. For a Lambertian hemisphere the
// marginal CDF of either ray slope s is (1 + s / sqrt(1+s*s)) / 2.
// Approximate the joint density by its marginals in eight horizontal bins.
// Each bin clips the angular lip interval to the nearer incisal opening.
fn oral_escape(a: ORAL_Aperture, p: vec3f) -> f32 {
    let local = oral_lip_at(a, p.x);
    let depth = max(0.55, 0.5 * (local.z + local.w) - p.z);
    let tooth = oral_arch_at(a, p.x);
    let reach = saturate((0.5 * (tooth.z + tooth.w) - p.z) / depth);
    let dx = (a.lip_x_mm.y - a.lip_x_mm.x) * 0.125;
    var g = 0.0;
    for (var i = 0u; i < 8u; i++) {
        let x = a.lip_x_mm.x + dx * (f32(i) + 0.5);
        let rim = a.lip_rim[4u * i + 2u];
        let tx = mix(p.x, x, reach);
        let arch = oral_arch_at(a, tx);
        let dz = 0.5 * (arch.z + arch.w) - p.z;
        let side = min(tx - a.arch_x_mm.x, a.arch_x_mm.y - tx);
        let y = (rim.xy - p.y) / max(0.55, 0.5 * (rim.z + rim.w) - p.z);
        let y_arch = (arch.xy - p.y) / max(0.52, dz);
        let wall = smoothstep(0.0, 1.9, dz);
        let clipped = vec2f(min(y.x, y_arch.x), max(y.y, y_arch.y));
        let s = vec4f((x - p.x + vec2f(-0.5, 0.5) * dx) / depth, mix(y, clipped, wall));
        let c = s * inverseSqrt(1.0 + s * s);
        let width = (c.y - c.x) * mix(1.0, smoothstep(-1.0, 1.0, side), wall);
        g += width * max(0.0, c.z - c.w);
    }
    return saturate(0.25 * g);
}

fn oral_aperture_light(a: ORAL_Aperture, p_mm: vec3f, key: ORAL_Lamp, fill: ORAL_Lamp) -> ORAL_Light {
    let k = oral_visibility(a, p_mm, key.dir, ORAL_KEY_RADIUS);
    let f = oral_visibility(a, p_mm, fill.dir, ORAL_FILL_RADIUS);
    let g = oral_escape(a, p_mm);
    let rho = vec3f(0.39, 0.118, 0.095);
    let incoming = key.irradiance * saturate(key.dir.z) + fill.irradiance * saturate(fill.dir.z);
    // Walls receive G of the exterior flux. Each subsequent bounce retains
    // rho * (1-G). Include the wall fraction once on the final path to p.
    let retained = rho * (1.0 - g);
    let bounce = incoming * g * retained / (1.0 - retained);
    return ORAL_Light(ORAL_Lamp(key.dir, key.irradiance * k),
                      ORAL_Lamp(fill.dir, fill.irradiance * f), bounce);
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

// X from tooth centre, Y from incisal edge toward root. Crown = width,
// height in mm. Yellowing controls dentin absorption independently of pose.
fn oral_tooth_enamel(xy_mm: vec2f, crown_mm: vec2f, yellowing: f32, fp_mm: f32) -> ORAL_Surface {
    let dx = 2.0 / max(0.1, crown_mm.x);
    let x = xy_mm.x * dx;
    let h = max(0.0, xy_mm.y);
    let margin = crown_mm.y - h;
    let cervical = 1.0 - smoothstep(0.0, 3.5, margin);
    let dentin = mix(vec3f(0.635, 0.555, 0.435), vec3f(0.560, 0.428, 0.292), saturate(yellowing));
    let core = mix(vec3f(0.69, 0.63, 0.54), dentin, 0.37 + 0.63 * cervical);
    let band = 1.0 - smoothstep(0.0, 1.55 + 0.16 * cos(9.6 * x), h);
    let width = sqrt(0.09 * 0.09 + fp_mm * fp_mm / 6.0);
    let edge = (h - 0.10) / width;
    let scatter = 0.050 * (0.09 / width) * exp(-edge * edge);
    let body = mix(core, vec3f(0.445, 0.461, 0.475), band) + scatter;
    let thin = smoothstep(0.68, 1.0, abs(x));
    let through = 0.24 * band * vec3f(1, 0.94, 0.86) + 0.10 * thin * vec3f(1, 0.62, 0.30);
    // Perikymata at eight cycles/mm fade into slope variance. The margin
    // draws a saliva meniscus whose normal tips in the root direction.
    let bead = 1.0 - smoothstep(0.03, 0.42, abs(margin));
    let gain = 1.0 - smoothstep(0.028, 0.0625, fp_mm);
    let wave = 0.048 * sin(16.0 * ORAL_PI * h + 1.7 * x * x);
    let ridge = gain * wave * vec2f(3.4 * x * dx / (16.0 * ORAL_PI), 1.0);
    let slope = vec2f(0.035 * sin(8.1 * x), -0.26 * bead) + ridge;
    let film = 0.074 * (1.0 - 0.60 * bead);
    let alpha = sqrt(film * film + 0.25 * 0.048 * 0.048 * (1.0 - gain * gain));
    return ORAL_Surface(body, through, slope, alpha, 0.056, 0.78 + 0.22 * bead, 0.20);
}

// X is signed distance along the free margin from an interdental papilla.
// Y runs apically from the margin through attached gum to alveolar mucosa.
fn oral_gingiva(xy_mm: vec2f, fp_mm: f32) -> ORAL_Surface {
    let y = max(0.0, xy_mm.y);
    let attached = smoothstep(0.1, 1.4, y);
    let mucosa = smoothstep(3.0, 5.5, y);
    let keratin = mix(vec3f(0.455, 0.268, 0.236), vec3f(0.392, 0.182, 0.164), attached);
    let color = mix(keratin, vec3f(0.285, 0.070, 0.064), mucosa);
    let w2 = 0.55 + fp_mm * fp_mm / 6.0;
    let ridge = exp(-xy_mm.x * xy_mm.x / w2 - 0.25 * y * y) * sqrt(0.55 / w2);
    let bead = 1.0 - smoothstep(0.0, 0.46, y);
    let slope = -0.15 * ridge * vec2f(2.0 * xy_mm.x / w2, 0.5 * y) + vec2f(0, 0.40 * bead);
    let film = mix(0.085 + 0.052 * attached * (1.0 - mucosa), 0.060, bead);
    return ORAL_Surface(color * (1.0 + 0.10 * ridge), vec3f(0), slope, film, 0.035,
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
    let film = mix(0.112 + 0.055 * detail.x, 0.041, detail.z);
    // Mean squared height of the two populations, in mm². Keep the
    // constant expression arithmetic-only for Naga's abstract floats.
    let h2 = 0.965 * 0.026 * 0.026 + 0.035 * 0.042 * 0.042;
    let alpha = sqrt(film * film + 0.6 * density * h2 * (1.0 - gain * gain));
    return ORAL_Surface(color, vec3f(0), gain * slope, alpha, 0.035, 0.68 + 0.32 * detail.z, 0.80);
}

// Correlated Smith GGX including incident cosine. Approximate the finite
// emitter by extending the variance of the half direction by radius²/16.
fn oral_gloss(nv: f32, nl: f32, nh: f32, alpha: f32, radius: f32) -> f32 {
    let a2 = alpha * alpha + radius * radius * 0.0625;
    let d = 1.0 + (a2 - 1.0) * nh * nh;
    let v = nl * sqrt(a2 + (1.0 - a2) * nv * nv);
    let l = nv * sqrt(a2 + (1.0 - a2) * nl * nl);
    return 0.5 * nl * a2 / (ORAL_PI * d * d * max(1e-6, v + l));
}

fn oral_lamp_response(s: ORAL_Surface, n: vec3f, v: vec3f, lamp: ORAL_Lamp, radius: f32) -> vec3f {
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
    let spec = film * oral_gloss(nv, nl, nh, s.alpha, radius)
             + (1.0 - film) * base * oral_gloss(nv, nl, nh, 0.145, radius);
    let wrap = max(0.0, cos_l + s.wrap) / ((1.0 + s.wrap) * (1.0 + s.wrap));
    // Through-light enters from the back. Its path survives even when the
    // half vector vanishes for diametrically opposed view and light.
    let body = s.albedo * wrap * (1.0 - film) * (1.0 - base) + s.transmission * saturate(-cos_l);
    return lamp.irradiance * (body / ORAL_PI + spec);
}

// Orthonormal head-local frame columns follow chart X, chart Y, normal.
// View points toward the camera. Return scene-linear radiance.
fn oral_shade(s: ORAL_Surface, frame: mat3x3f, view: vec3f, light: ORAL_Light) -> vec3f {
    let n = frame * normalize(vec3f(-s.slope, 1.0));
    let key = oral_lamp_response(s, n, view, light.key, ORAL_KEY_RADIUS);
    let fill = oral_lamp_response(s, n, view, light.fill, ORAL_FILL_RADIUS);
    return key + fill + light.bounce * s.albedo * ((1.0 - s.f0) / ORAL_PI);
}
