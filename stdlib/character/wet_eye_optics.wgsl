// Eye-local axes in mm. +Z is gaze, +Y is up, -X is nasal (mirror the
// right eye AND its directions). Use a common translated frame for positions.
// Example, with live fitted curves in eye and a projected footprint in mm:
//   let h = weye_trace_eye(eye, position_mm, view, WEYE_Iris(WEYE_HAZEL, 1.8, 34., 7u), fp);
//   let c = weye_caustic(h.iris_mm, key.direction);
//   let rgb = weye_shade_eye(eye, h, key, fill, ambient, c);
// The eye mesh supplies coverage. Keep eye radiance out of the skin blur.
// The same eye drives all three wet patches. No atlas or bake is required.
//
// Optical dimensions and LUT convention from Loft tier3_caustic_eye.
// Meniscus, plica, entry shadow and crypt relief follow Nobody (goz).
// Sphere reflection, lid flag and contact clearance follow Inés (eyes).
// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Ediz Ege Mercan (Nobody)
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.

const WEYE_GLOBE = 11.6;
const WEYE_APEX = 12.6;
const WEYE_CORNEA = 7.8;
const WEYE_IRIS_RADIUS = 5.9;
const WEYE_IOR = vec3f(1.372, 1.376, 1.384);
const WEYE_LID_MM = 1.74;
const WEYE_CONTACT_MM = 0.14;
const WEYE_UPPER = 1.0;
const WEYE_LOWER = -1.0;

// Cubic Bézier heights in mm relative to the globe center. Both curves
// travel linearly in x from span_mm.x to span_mm.y and meet at the canthi.
// Example for R=11.6: (-13,11), (-1,6.6,5.9,.2), (-1,-5.2,-4.6,.2).
struct WEYE_Eye {
    center_mm: vec3f,
    radius_mm: f32,
    span_mm: vec2f,
    upper_mm: vec4f,
    lower_mm: vec4f,
}

// Continuous optical densities (eumelanin, pheomelanin, stromal scattering).
const WEYE_DARK_BROWN = vec3f(1.18, 0.42, 0.42);
const WEYE_HAZEL      = vec3f(0.32, 0.73, 0.85);
const WEYE_BLUE       = vec3f(0.04, 0.02, 0.91);
const WEYE_GREEN      = vec3f(0.13, 0.43, 0.91);
const WEYE_ELF_GOLD   = vec3f(0.07, 1.25, 0.65);
const WEYE_ORC_AMBER  = vec3f(0.41, 1.50, 0.34);

struct WEYE_Iris {
    pigment: vec3f,
    pupil_mm: f32,   // actual radius, not diameter
    age_years: f32,
    seed: u32,
}

// Direction toward the emitter. Irradiance is linear RGB on a facing plane.
// half_size is the tangent of each half angle, e.g. (.304,.294) for the
// key, (.61,.175) for an opposite strip. Visibility belongs to this lamp.
struct WEYE_Light {
    direction: vec3f,
    irradiance: vec3f,
    visibility: f32,
    half_size: vec2f,
}

fn weye_unit(v: vec3f) -> vec3f {
    return v * inverseSqrt(max(dot(v, v), 1e-16));
}

fn weye_bell(x: f32) -> f32 {
    return exp(-x*x);
}

fn weye_scale(eye: WEYE_Eye) -> f32 {
    return max(eye.radius_mm, 0.01) / WEYE_GLOBE;
}

// Keep solid skin, the fluid contact line and the aperture test on one curve.
// Pass live posed curves directly when the rig has already applied its blink.
fn weye_blink(eye: WEYE_Eye, blink: f32) -> WEYE_Eye {
    let seam = mix(eye.lower_mm, eye.upper_mm, 0.16);
    let t = saturate(blink);
    return WEYE_Eye(eye.center_mm, eye.radius_mm, eye.span_mm,
                    mix(eye.upper_mm, seam, t), mix(eye.lower_mm, seam, t));
}

fn weye_lids(eye: WEYE_Eye, u: f32) -> vec2f {
    let t = saturate(u);
    let s = 1.0-t;
    let b = vec4f(s*s*s, 3.0*t*s*s, 3.0*t*t*s, t*t*t);
    return vec2f(dot(b, eye.lower_mm), dot(b, eye.upper_mm));
}

// Signed clearance from the posterior margin and the anterior lip of the
// lid. Follow x too: a grazing ray can exit through a canthus or hit its wall.
fn weye_gap(eye: WEYE_Eye, p: vec2f) -> f32 {
    let x = p.x - eye.span_mm.x;
    let width = max(eye.span_mm.y - eye.span_mm.x, 0.001);
    let y = weye_lids(eye, x/width);
    return min(min(x, width-x), min(p.y-y.x, y.y-p.y));
}

fn weye_flag(eye: WEYE_Eye, xy_mm: vec2f, ray: vec3f, blur_mm: f32) -> f32 {
    let travel = WEYE_LID_MM * ray.xy / max(ray.z, 0.12);
    let d = min(weye_gap(eye, xy_mm), weye_gap(eye, xy_mm + travel));
    let w = max(blur_mm, 0.012);
    // A closed fissure has zero area even when a sample is exactly on its seam.
    return smoothstep(-w, w, d) * smoothstep(0.0, 0.035, weye_gap(eye, xy_mm));
}

// Gradient and implicit value of the smooth union in reference mm.
// Blending the two axial heights instead moves the surface by up to
// 0.018 mm at the limbus, enough to bury the start of the tear film.
fn weye_field(p: vec3f) -> vec4f {
    let z = WEYE_APEX - p.z;
    let fs = length(p) - WEYE_GLOBE;
    let fc = (dot(p.xy,p.xy) + 0.8*z*z)/(2.0*WEYE_CORNEA) - z;
    let w = saturate(0.5 + 2.0*(fs-fc));
    let grad = mix(weye_unit(p), vec3f(p.xy, WEYE_CORNEA-0.8*z)/WEYE_CORNEA, w);
    return vec4f(grad,mix(fs,fc,w) - 0.25*w*(1.0-w));
}

// Front of the scaled optical surface. Beyond 0.85 R, a reciprocal tail
// matches the height and slope of the sclera. A straight tangent would
// send a wide medial canthus behind the globe's equator.
fn weye_front(eye: WEYE_Eye, xy_mm: vec2f) -> f32 {
    let scale = weye_scale(eye);
    let q = xy_mm / scale;
    let r2 = dot(q,q);
    let edge2 = 0.85 * 0.85 * WEYE_GLOBE * WEYE_GLOBE;
    let z = sqrt(WEYE_GLOBE * WEYE_GLOBE - min(r2, edge2));
    let sclera = z / (1.0 + max(0.0, r2-edge2)/(2.0*z*z));
    let cap = WEYE_APEX - r2 / (WEYE_CORNEA + sqrt(max(0.0, WEYE_CORNEA*WEYE_CORNEA - 0.8*r2)));
    var height = max(cap,sclera);
    if (abs(cap-sclera) < 0.50) {
        for (var i = 0; i < 2; i++) {
            let f = weye_field(vec3f(q,height));
            height -= f.w / max(0.15,f.z);
        }
    }
    return scale*height;
}

// Inés lidContact for a fitted lid vertex after the rig's blink sweep.
// Limit a single correction to 0.86 mm to protect the surrounding topology.
fn weye_lid_contact(eye: WEYE_Eye, p_mm: vec3f) -> vec3f {
    let q = p_mm - eye.center_mm;
    let correction = weye_front(eye, q.xy) + WEYE_CONTACT_MM - q.z;
    return p_mm + vec3f(0.0, 0.0, clamp(correction, 0.0, 0.86));
}

fn weye_fresnel(cosine: f32, ior: f32) -> f32 {
    let c = saturate(cosine);
    let g = sqrt(ior*ior - 1.0 + c*c);
    let rs = (c-g)/(c+g);
    let rp = (ior*ior*c-g)/(ior*ior*c+g);
    return 0.5*(rs*rs+rp*rp);
}

// Optical calculations below use reference mm (11.6 mm globe) like the
// 64×64×16 Tier 3 table. A signed near root accepts samples on either
// side of a coarse mesh. Never use the rasterized normal on the clear cap.
struct WEYE_Surface {
    p: vec3f,
    n: vec3f,
    reflected: vec3f,
}

fn weye_surface(o: vec3f, v: vec3f) -> WEYE_Surface {
    let b = dot(o,v);
    let globe = b*b - dot(o,o) + WEYE_GLOBE*WEYE_GLOBE;
    let sag = WEYE_APEX - o.z;
    let a = 1.0 - 0.2*v.z*v.z;
    let h = dot(o.xy,v.xy) + (WEYE_CORNEA-0.8*sag)*v.z;
    let disc = h*h - a*(dot(o.xy,o.xy) + sag*(0.8*sag-2.0*WEYE_CORNEA));
    if (max(globe,disc) < 0.0) {
        return WEYE_Surface(o, weye_unit(o), reflect(-v, weye_unit(o)));
    }
    var t = min(select(1e4, b-sqrt(max(0.0,globe)), globe >= 0.0),
                select(1e4, (h-sqrt(max(0.0,disc)))/a, disc >= 0.0));
    var p = o;
    var n = vec3f(0.0);
    for (var i = 0; i < 4; i++) {
        p = o - t*v;
        let f = weye_field(p);
        t += f.w / max(0.15, dot(f.xyz,v));
        n = weye_unit(f.xyz);
    }
    // Separate analytic 8 mm reflection sphere, tangent to the conic apex.
    // Blend normals through the limbus before reflecting to avoid a double box.
    let rel = o - vec3f(0.0,0.0,WEYE_APEX-8.0);
    let bv = dot(rel,v);
    let d = bv*bv - dot(rel,rel) + 64.0;
    let sphere = weye_unit(rel - (bv-sqrt(max(d,0.0)))*v);
    let cap = (1.0-smoothstep(5.4,6.3,length(p.xy))) * smoothstep(0.0,1.0,d)
            * smoothstep(8.0,9.5,p.z);
    return WEYE_Surface(p, n, reflect(-v, weye_unit(mix(n,sphere,cap))));
}

// Preserve the original node layout. Address the eight surrounding Quads
// with uvw*(63,63,15) in radius, unsigned azimuth, light cosine order.
fn weye_caustic_lut_coords(iris_xy_mm: vec2f, light_dir: vec3f) -> vec3f {
    let l = weye_unit(light_dir);
    let r = length(iris_xy_mm);
    let cos_phi = dot(iris_xy_mm,l.xy) / max(1e-8,r*length(l.xy));
    return saturate(vec3f(r/WEYE_IRIS_RADIUS, acos(clamp(cos_phi,-1.0,1.0))/3.14159265,
                          (l.z-0.05)/0.95));
}

// Use a sampled Tier 3 RGB and a paired entry in eye axes, or evaluate
// both here. entry_mm is the green chief ray in reference mm, not a UV.
struct WEYE_Caustic {
    rgb: vec3f,
    entry_mm: vec2f,
}

// Invert the Snell map from entry u to illuminated iris point q. With
// g the unnormalized conic normal, w = l + k*g is the reverse transmitted
// ray times eta. Differentiate |w|²=eta² to get dk, then differentiate
// q.xy = u - (z-q.z)*w.xy/w.z. The projected beam area divided by |det J|
// gives irradiance without splats, finite differences or another N.L.
// This follows the principal branch. A baked LUT can integrate multiple rays.
fn weye_caustic(q: vec3f, light_dir: vec3f) -> WEYE_Caustic {
    let l = weye_unit(light_dir);
    // Accumulate before packing. CPU WGSL interpreters can lose indexed
    // stores through a nested vector member (result.rgb[channel]).
    var rgb = vec3f(0.0);
    var entry = q.xy;
    if (l.z <= 0.0 || length(q.xy) > 6.4) { return WEYE_Caustic(rgb,entry); }
    for (var channel = 0u; channel < 3u; channel++) {
        let eta = WEYE_IOR[channel];
        let delta = eta*eta - 1.0;
        var u = q.xy + (WEYE_APEX-q.z)*l.xy / sqrt(l.z*l.z+delta);
        for (var j = 0; j < 5; j++) {
            u *= 6.4/max(6.4,length(u));
            let r2 = dot(u,u);
            let gz = sqrt(WEYE_CORNEA*WEYE_CORNEA-0.8*r2);
            let g = vec3f(u,gz);
            let dz = -u/gz;
            let depth = WEYE_APEX - r2/(WEYE_CORNEA+gz) - q.z;
            let a = dot(g,l);
            let root = sqrt(a*a+delta*dot(g,g));
            let k = (root-a)/dot(g,g);
            let w = l + k*g;
            let slope = w.xy/w.z;
            let dk = -k*(w.xy+0.8*w.z*dz)/root;
            let dt = (dz-depth*(gz*dk+0.8*k*dz)/w.z)/w.z;
            let shift = 1.0-depth*k/w.z;
            let jx = vec2f(shift,0.0) - w.xy*dt.x - u*(depth*dk.x/w.z);
            let jy = vec2f(0.0,shift) - w.xy*dt.y - u*(depth*dk.y/w.z);
            let det = jx.x*jy.y-jx.y*jy.x;
            let error = u - depth*slope - q.xy;
            if (j == 4) {
                let aperture = 1.0-smoothstep(5.5,6.3,length(u));
                let valid = (1.0-smoothstep(0.015,0.12,length(error))) * step(0.0,depth);
                let transmit = 1.0-weye_fresnel(a/length(g),eta);
                rgb[channel] = valid*aperture*transmit*min(4.0,max(0.0,a/gz)/max(abs(det),0.01));
                if (channel == 1u) { entry = u; }
            } else {
                let adj = vec2f(jy.y*error.x-jy.x*error.y, jx.x*error.y-jx.y*error.x);
                u -= adj / select(min(det,-0.03),max(det,0.03),det >= 0.0);
            }
        }
    }
    return WEYE_Caustic(rgb,entry);
}

// The angular lattice is periodic, including its seed at the last cell.
// Integer avalanche from stdlib/noise/value3. No trig-based random state.
fn weye_hash(i: u32) -> f32 {
    var h = (i ^ (i >> 16u))*0x7feb352du;
    h = (h ^ (h >> 15u))*0x846ca68bu;
    return f32((h ^ (h >> 16u)) >> 8u)/16777216.0;
}

fn weye_band(turn: f32, count: u32, seed: u32, fp_turn: f32) -> f32 {
    let x = fract(turn)*f32(count);
    let i = u32(x) % count;
    let a = weye_hash(seed+i);
    let b = weye_hash(seed+(i+1u)%count);
    let aa = 1.0-smoothstep(0.28,0.85,fp_turn*f32(count));
    return aa*(2.0*mix(a,b,smoothstep(0.0,1.0,fract(x)))-1.0);
}

// One irregular Fuchs crypt per sector. Compact support ends inside the
// sector. A signed tangential offset bends the fibers around both lips.
fn weye_crypt(turn: f32, radial: f32, count: u32, seed: u32) -> vec2f {
    let x = fract(turn)*f32(count);
    let id = seed + u32(x)%count;
    let a = weye_hash(id)-0.5;
    let b = weye_hash(id+97u)-0.5;
    let u = (fract(x)-0.5-0.31*a)/(0.217+0.19*b);
    let v = (radial+0.071*b)/(0.126+0.084*a);
    let shape = max(0.0, 1.0-u*u-v*v);
    return vec2f(shape*shape, u*shape*shape/f32(count));
}

struct WEYE_Stroma {
    z: f32,
    rho: f32,
    fiber_turn: f32,
    crypt: f32,
    ring: f32,
    texture_gain: f32,
}

fn weye_stroma(xy: vec2f, pupil: f32, seed: u32, fp: f32) -> WEYE_Stroma {
    let r = length(xy);
    let dir = select(vec2f(1.0,0.0),xy,r > 1e-6);
    let turn = atan2(dir.y,dir.x)/6.28318531;
    let ft = fp/(6.28318531*max(r,pupil));
    let rho = saturate((r-pupil)/(WEYE_IRIS_RADIUS-pupil));
    let cloud = weye_band(turn,11u,seed,ft);
    let lace = weye_band(turn,46u,seed+53u,ft);
    let collar = 0.30+0.055*cloud+0.018*lace;
    let main = weye_crypt(turn,rho-collar-0.108,11u,seed+227u);
    let inner = weye_crypt(turn+0.21,rho-0.15,7u,seed+419u);
    let outer = weye_crypt(turn-0.07,rho-0.855,19u,seed+623u);
    let pockets = (main + 0.52*inner + 0.7*outer) * (1.0-smoothstep(0.14,0.66,fp));
    let fiber = turn - 0.60*pockets.y + (0.006*cloud+0.002*lace)*rho;
    let bundle = weye_band(fiber+0.002*rho,67u,seed+800u,ft);
    let ring = weye_bell((rho-collar)/0.048)*(0.81+0.19*bundle);
    let furrow = smoothstep(0.54,0.78,rho) * (1.0-smoothstep(0.09,0.28,fp))
               * cos(47.0*rho + 2.3*cloud + lace);
    let height = 0.093*ring + 0.026*bundle - 0.19*pockets.x + 0.017*furrow;
    let z = 9.55-rho*(0.65-0.40*rho) + height*smoothstep(0.0,0.08,rho);
    return WEYE_Stroma(z,rho,fiber,pockets.x,ring,1.0+0.32*bundle+0.13*cloud+0.10*furrow);
}

// Sample a refracted ray at the given axial depth. d.z is negative.
fn weye_at_z(p: vec3f, d: vec3f, z: f32) -> vec2f {
    return p.xy + d.xy * (min(0.0,z-p.z)/min(-0.001,d.z));
}

// The front lamella, raised collarette and exposed crypt floor all take
// part in the first crossing. At portrait scale converge to the same bowl
// by fixed point iteration, fading out the march over a footprint octave.
fn weye_depth(p: vec3f, d: vec3f, pupil: f32, seed: u32, fp: f32) -> f32 {
    var coarse = 9.42;
    if (fp > 0.065) {
        for (var i = 0; i < 2; i++) {
            coarse = weye_stroma(weye_at_z(p,d,coarse),pupil,seed,fp).z;
        }
    }
    if (fp >= 0.135) { return coarse; }
    var front = min(9.71,p.z);
    var back = front;
    for (var i = 0; i < 8; i++) {
        back -= 0.09;
        if (back <= weye_stroma(weye_at_z(p,d,back),pupil,seed,fp).z) { break; }
        front = back;
    }
    for (var i = 0; i < 4; i++) {
        let z = (front+back)*0.5;
        if (z > weye_stroma(weye_at_z(p,d,z),pupil,seed,fp).z) {
            front = z;
        } else {
            back = z;
        }
    }
    return mix((front+back)*0.5,coarse,smoothstep(0.065,0.135,fp));
}

fn weye_pigment(s: WEYE_Stroma, density: vec3f) -> vec3f {
    // Effective two-way optical depths in linear RGB. Stromal Rayleigh
    // ratios are (550/lambda)^4. Pheomelanin concentrates near the pupil.
    let eu = density.x * (0.90+0.18*s.rho);
    let pheo = density.y * (1.29-0.53*s.rho+0.42*s.ring);
    let tau = eu*vec3f(1.72,2.70,4.10) + pheo*vec3f(0.22,0.44,2.27);
    let rayleigh = 1.0-exp(-density.z*vec3f(0.51,1.0,2.04));
    // At low yellow density, blue attenuation exposes the green band.
    // Only dense pigment clusters add a strong warm scattering component.
    let back = vec3f(0.035) + 0.45*rayleigh + vec3f(0.23,0.125,0.031)*smoothstep(0.34,1.65,pheo);
    let deep = vec3f(0.055,0.023,0.012)*(1.0-exp(-eu));
    return back*exp(-tau) + deep;
}

fn weye_iris_color(xy: vec2f, pupil: f32, optics: WEYE_Iris, fp: f32) -> vec3f {
    let s = weye_stroma(xy,pupil,optics.seed,fp);
    let r = length(xy);
    let ft = fp/(6.28318531*max(pupil,r));
    let seed = optics.seed+1021u;
    let deep = weye_band(s.fiber_turn-0.002*s.rho,150u,seed,ft);
    let mid = weye_band(s.fiber_turn+0.0024*s.rho,230u,seed+151u,ft);
    let fine = weye_band(s.fiber_turn+0.0009*mid,300u,seed+383u,ft);
    let fibers = 1.0+0.22*deep+0.17*mid+0.13*fine;
    let density = max(vec3f(0.0),optics.pigment);
    let color = weye_pigment(s,density)*(1.0+0.38*s.ring)*s.texture_gain*fibers;
    let limbus = 1.0-0.83*smoothstep(0.78,0.985,s.rho+0.015*deep);
    let ruff = mix(0.24,1.0,smoothstep(0.0,0.094,s.rho));
    let arcus = smoothstep(60.0,76.0,optics.age_years)*weye_bell((r-5.48)/0.24);
    let tissue = mix(color*limbus*ruff*(1.0-0.73*s.crypt),vec3f(0.37,0.38,0.36),0.43*arcus);
    let width = max(0.033,fp*0.65);
    return mix(vec3f(0.0021,0.0018,0.0017),tissue,smoothstep(-width,width,r-pupil+0.023*mid));
}

// View-dependent work shared by every lamp. p and iris_mm are reference
// coordinates. The eyelid and patch functions always take actual mm.
struct WEYE_Hit {
    surface: WEYE_Surface,
    view: vec3f,
    iris_mm: vec3f,
    iris_color: vec3f,
    iris_weight: f32,
    pupil: f32,
    fp: f32,
    optics: WEYE_Iris,
}

fn weye_trace_eye(eye: WEYE_Eye, position_mm: vec3f, view: vec3f,
                  optics: WEYE_Iris, footprint_mm: f32) -> WEYE_Hit {
    let scale = weye_scale(eye);
    let pupil = clamp(optics.pupil_mm/scale,0.65,4.6);
    let v = weye_unit(view);
    let hit = weye_surface((position_mm-eye.center_mm)/scale,v);
    let fp = max(0.001,footprint_mm/scale)/max(0.25,dot(v,hit.n));
    let aperture = 1.0-smoothstep(5.5,6.3,length(hit.p.xy));
    let green = refract(-v,hit.n,1.0/WEYE_IOR.g);
    var result = WEYE_Hit(hit,v,vec3f(7.0,0.0,9.3),vec3f(0.0),0.0,pupil,fp,optics);
    if (aperture <= 0.0 || hit.p.z < 9.0 || green.z >= -0.001) { return result; }
    let z = weye_depth(hit.p,green,pupil,optics.seed,fp);
    let xy = weye_at_z(hit.p,green,z);
    let edge = max(0.17,fp*0.6);
    let weight = aperture*(1.0-smoothstep(-edge,edge,length(xy)-WEYE_IRIS_RADIUS));
    result.iris_weight = weight;
    result.iris_mm = vec3f(xy,z);
    if (weight > 0.0) {
        // Share the physical relief plane, then resolve the short chromatic
        // baseline on it. Never displace a final shaded color in screen space.
        let red = refract(-v,hit.n,1.0/WEYE_IOR.r);
        let blue = refract(-v,hit.n,1.0/WEYE_IOR.b);
        let cr = weye_iris_color(weye_at_z(hit.p,red,z),pupil,optics,fp);
        let cg = weye_iris_color(xy,pupil,optics,fp);
        let cb = weye_iris_color(weye_at_z(hit.p,blue,z),pupil,optics,fp);
        result.iris_color = vec3f(cr.r,cg.g,cb.b);
    }
    return result;
}

fn weye_sclera(h: WEYE_Hit) -> vec3f {
    let p = h.surface.p;
    let arc = WEYE_GLOBE*acos(clamp(weye_unit(p).z,-1.0,1.0));
    let q = p.xy * (arc/max(0.001,length(p.xy)));
    let corner = smoothstep(6.2,15.0,arc);
    let nasal = 1.0-smoothstep(-6.0,4.0,q.x);
    let aged = smoothstep(18.0,88.0,h.optics.age_years);
    let white = mix(vec3f(0.64,0.61,0.57),vec3f(0.56,0.48,0.38),aged);
    let base = mix(white,vec3f(0.42,0.22,0.18),corner*(0.33+0.48*nasal));
    // Branches approach from the canthi. As a vessel becomes unresolved,
    // conserve its integrated optical depth by widening and reducing the peak.
    let width = sqrt(0.045*0.045 + h.fp*h.fp*0.26);
    var veins = 0.0;
    for (var i = 0u; i < 5u; i++) {
        let phase = 6.28318531*weye_hash(h.optics.seed+i+2311u);
        let x = abs(q.x);
        let y = q.y + 0.34*sin(0.86*q.x+phase) + 0.11*sin(2.13*q.x+phase);
        let d = y - (f32(i)-2.0)*(1.6+0.065*x) - 0.55*cos(phase);
        let fork = max(0.0,11.2+sin(phase)-x);
        veins += weye_bell(d/width) + 0.48*smoothstep(0.0,0.52,fork)
               * weye_bell((d-0.49*fork*cos(phase))/width);
    }
    return base*exp(-vec3f(0.12,0.91,0.84)*(veins*corner*0.045/width));
}

fn weye_incident(lamp: WEYE_Light) -> vec3f {
    return max(lamp.irradiance,vec3f(0.0))*saturate(lamp.visibility);
}

// Tangent-plane superellipse (p=2.4) with a sharp core and diffuse edge.
// Normalize by a small-box approximation to projected solid angle.
fn weye_softbox(ray: vec3f, lamp: WEYE_Light, blur: f32) -> vec3f {
    let l = weye_unit(lamp.direction);
    let up = select(vec3f(0,1,0),vec3f(0,0,1),abs(l.y)>0.98);
    let x = weye_unit(cross(up,l));
    let y = cross(l,x);
    let z = dot(ray,l);
    let size = max(lamp.half_size,vec2f(0.01));
    let uv = abs(vec2f(dot(ray,x),dot(ray,y)))/(max(z,0.01)*size);
    let a = pow(uv,vec2f(2.4));
    let d = pow(a.x+a.y,1.0/2.4);
    let w = clamp(blur/min(size.x,size.y),0.025,1.0);
    let core = 1.0-smoothstep(1.0-w,1.0+w,d);
    let halo = 1.0-smoothstep(0.44,1.56,d);
    let projected = 3.35*size.x*size.y/(1.0+0.57*dot(size,size));
    return weye_incident(lamp) * (smoothstep(0.0,0.25,z)*(0.9*core+0.1*halo)/projected);
}

fn weye_crypt_shadow(h: WEYE_Hit, entry: vec2f) -> f32 {
    if (h.fp >= 0.135) { return 1.0; }
    let r2 = min(41.0,dot(entry,entry));
    let z = WEYE_APEX-r2/(WEYE_CORNEA+sqrt(WEYE_CORNEA*WEYE_CORNEA-0.8*r2));
    let ray = weye_unit(vec3f(entry,z)-h.iris_mm);
    var shadow = 0.0;
    for (var j = 1; j <= 4; j++) {
        let q = h.iris_mm + ray*(0.010+0.016*f32(j*j));
        let height = weye_stroma(q.xy,h.pupil,h.optics.seed,h.fp).z;
        shadow = max(shadow,smoothstep(0.006,0.070,height-q.z));
    }
    return 1.0-0.78*shadow*(1.0-smoothstep(0.065,0.135,h.fp));
}

fn weye_shade_eye(eye: WEYE_Eye, h: WEYE_Hit, key: WEYE_Light, fill: WEYE_Light,
                  ambient: vec3f, caustic: WEYE_Caustic) -> vec3f {
    let scale = weye_scale(eye);
    let p = h.surface.p.xy*scale;
    let n = h.surface.n;
    let reflected = h.surface.reflected;
    let kl = weye_unit(key.direction);
    let fl = weye_unit(fill.direction);
    let ik = weye_incident(key)/3.14159265;
    let ib = weye_incident(fill)/3.14159265;
    let fp = h.fp*scale;
    let sky = max(ambient,vec3f(0.0));
    let open = weye_flag(eye,p,h.view,0.5*fp);
    var tissue = vec3f(0.0);
    if (h.iris_weight < 1.0) {
        let k = weye_flag(eye,p,kl,0.55+fp);
        let f = weye_flag(eye,p,fl,0.74+fp);
        tissue = weye_sclera(h)*(sky + ik*k*saturate((dot(n,kl)+0.22)/1.22)
                                    + ib*f*saturate((dot(n,fl)+0.22)/1.22));
    }
    if (h.iris_weight > 0.0) {
        // Only test the incoming key at its entry. Projected irradiance
        // already contains entrance Fresnel and the cosine of incidence.
        let k = weye_flag(eye,caustic.entry_mm*scale,kl,0.42+fp);
        let f = weye_flag(eye,p,fl,0.82+fp);
        let shadow = weye_crypt_shadow(h,caustic.entry_mm);
        let direct = max(vec3f(0.0),caustic.rgb)*smoothstep(0.0,0.05,kl.z)*k*shadow;
        let root = 0.18*smoothstep(4.0,5.6,length(h.iris_mm.xy))*saturate(kl.z)*k;
        let iris = h.iris_color*(sky + ik*(direct+root) + ib*(f*saturate(fl.z)));
        tissue = mix(tissue,iris,h.iris_weight);
    }
    // The same reflected ray tests the physical lid for both boxes. Each
    // lamp owns its visibility so a blocked key cannot erase the other one.
    let blur = 0.018 + 0.11*h.fp;
    let boxes = weye_softbox(reflected,key,blur) + weye_softbox(reflected,fill,blur);
    let spec = weye_flag(eye,p,reflected,0.05+0.5*fp) * boxes;
    let fresnel = weye_fresnel(dot(n,h.view),WEYE_IOR.g);
    return open*mix(tissue,spec+sky*(0.32+0.42*saturate(reflected.y)),fresnel);
}

// Parametric patches, uv in [0,1]², u from medial to lateral. Use
// WEYE_LOWER or WEYE_UPPER for side. Reverse lower strip triangle winding.
// Suggested grids: tears 192×7, caruncle 80×48, waterline 192×10. Evaluate
// position/normal at vertices, interpolate the remaining wet material data.
// body is linear reflectance, opacity excludes the Fresnel interface.
struct WEYE_Vertex {
    position_mm: vec3f,
    normal: vec3f,
    body: vec3f,
    opacity: f32,
    roughness: f32,
}

fn weye_margin(eye: WEYE_Eye, u: f32, side: f32) -> vec3f {
    let y = weye_lids(eye,u);
    let xy = vec2f(mix(eye.span_mm.x,eye.span_mm.y,u),mix(y.x,y.y,0.5+0.5*side));
    return vec3f(xy,weye_front(eye,xy)+WEYE_CONTACT_MM);
}

// rafAg. Across the tarsal plate, then roll over the lash-bearing edge.
// Use the very same cross section to attach the fluid's anterior endpoint.
fn weye_rim(eye: WEYE_Eye, uv: vec2f, side: f32) -> vec3f {
    let a = weye_margin(eye,uv.x,side);
    let t = min(1.0,2.0*uv.y);
    let s = max(0.0,2.0*uv.y-1.0);
    // Match the cross-section tangent on both sides of the lash edge.
    // A kink here splits a softbox glint into two parallel white lines.
    let bow = 0.14*sin(3.14159265*t)*(1.0-t);
    let dy = side*(0.33*t*t + 0.66*s + 3.31*s*s);
    let xy = a.xy + vec2f(0.0,dy);
    let z = mix(a.z+WEYE_LID_MM*(t+t*t*(1.0-t))+bow,weye_front(eye,xy)+0.86,s*s);
    return vec3f(xy,z);
}

fn weye_tear(eye: WEYE_Eye, uv: vec2f, side: f32) -> vec3f {
    let u = uv.x;
    let a = weye_margin(eye,u,side);
    let lids = weye_lids(eye,u);
    let fade = smoothstep(0.015,0.16,u)*(1.0-smoothstep(0.9,1.0,u));
    let h = min(0.25*mix(1.0,0.7,0.5+0.5*side)*fade*(1.0+0.08*sin(23.0*u)),
                0.35*max(0.0,lids.y-lids.x));
    let xy = a.xy - vec2f(0.0,side*1.25*h);
    let attach = smoothstep(0.0,0.09,h);
    let start = vec3f(xy,weye_front(eye,xy)+mix(WEYE_CONTACT_MM,0.009,attach));
    let bend = a - vec3f(0.0,side*0.12*h,0.10*attach);
    let end = weye_rim(eye,vec2f(u,0.5*h/WEYE_LID_MM),side);
    return mix(mix(start,bend,uv.y),mix(bend,end,uv.y),uv.y);
}

fn weye_caruncle(eye: WEYE_Eye, uv: vec2f) -> vec3f {
    let width = max(eye.span_mm.y-eye.span_mm.x,0.001);
    let u = uv.x*min(0.34,5.9*weye_scale(eye)/width);
    let y = weye_lids(eye,u);
    let xy = vec2f(mix(eye.span_mm.x,eye.span_mm.y,u),mix(y.x,y.y,uv.y));
    let v = 2.0*uv.y-1.0;
    let dome = weye_bell((uv.x-0.38-0.05*v)/0.26)*weye_bell((v+0.12)/0.72);
    let plica = weye_bell((uv.x-0.76+0.17*v*v)/0.066);
    let open = smoothstep(0.0,1.5,y.y-y.x);
    let lift = (0.98*dome+0.42*plica)*(1.0-v*v)*open;
    return vec3f(xy,weye_front(eye,xy)+0.026+lift*weye_scale(eye));
}

// Metric normals of the actual patches. Center the stencil in parameter
// space and use one-sided tangents at boundaries. A collapsed end (or
// fully closed blink) has no area and uses a finite facing normal.
fn weye_patch_normal(du: vec3f, dv: vec3f) -> vec3f {
    let n = cross(du,dv);
    return select(vec3f(0,0,1),weye_unit(n),dot(n,n)>1e-16);
}

fn weye_tear_meniscus_vertex(eye: WEYE_Eye, uv: vec2f, side: f32) -> WEYE_Vertex {
    let u = vec2f(0.001,0.0);
    let v = vec2f(0.0,0.004);
    let du = weye_tear(eye,saturate(uv+u),side)-weye_tear(eye,saturate(uv-u),side);
    let dv = weye_tear(eye,saturate(uv+v),side)-weye_tear(eye,saturate(uv-v),side);
    return WEYE_Vertex(eye.center_mm+weye_tear(eye,uv,side),weye_patch_normal(du,side*dv),
                       vec3f(0.40,0.29,0.26),0.035,0.035);
}

fn weye_caruncle_vertex(eye: WEYE_Eye, uv: vec2f) -> WEYE_Vertex {
    let u = vec2f(0.002,0.0);
    let v = vec2f(0.0,0.003);
    let du = weye_caruncle(eye,saturate(uv+u))-weye_caruncle(eye,saturate(uv-u));
    let dv = weye_caruncle(eye,saturate(uv+v))-weye_caruncle(eye,saturate(uv-v));
    let pool = weye_bell((uv.y-0.23+0.055*sin(17.0*uv.x))/0.14);
    let capillary = weye_bell((uv.y-0.55-0.095*sin(8.0*uv.x))/0.038);
    let body = vec3f(0.48,0.18,0.145)*exp(-capillary*vec3f(0.04,0.53,0.5));
    return WEYE_Vertex(eye.center_mm+weye_caruncle(eye,uv),weye_patch_normal(du,dv),
                       body,1.0-smoothstep(0.78,1.0,uv.x),0.115-0.076*pool);
}

fn weye_waterline_vertex(eye: WEYE_Eye, uv: vec2f, side: f32) -> WEYE_Vertex {
    let u = vec2f(0.001,0.0);
    let v = vec2f(0.0,0.002);
    let du = weye_rim(eye,saturate(uv+u),side)-weye_rim(eye,saturate(uv-u),side);
    let dv = weye_rim(eye,saturate(uv+v),side)-weye_rim(eye,saturate(uv-v),side);
    let pore = weye_bell((uv.y-0.39)/0.075)*weye_bell((fract(27.0*uv.x+0.09*sin(23.0*uv.x))-0.5)/0.18);
    let skin = smoothstep(0.46,1.0,uv.y);
    let body = mix(vec3f(0.49,0.22,0.18),vec3f(0.4,0.19,0.16),skin);
    return WEYE_Vertex(eye.center_mm+weye_rim(eye,uv,side),weye_patch_normal(du,side*dv),
                       body,0.91*(1.0-skin),0.092-0.049*pore+0.21*skin);
}

// Premultiplied source-over. The clear meniscus reflects the two softboxes
// through its own concave normal, independently of key-side occlusion.
fn weye_shade_wet_vertex(wet: WEYE_Vertex, view: vec3f, key: WEYE_Light,
                         fill: WEYE_Light, ambient: vec3f) -> vec4f {
    let n = weye_unit(wet.normal);
    let v = weye_unit(view);
    let r = reflect(-v,n);
    let f = weye_fresnel(abs(dot(n,v)),1.336);
    let k = weye_incident(key)*saturate(dot(n,weye_unit(key.direction)));
    let b = weye_incident(fill)*saturate(dot(n,weye_unit(fill.direction)));
    let diffuse = wet.body*(ambient+(k+b)/3.14159265);
    let spec = weye_softbox(r,key,wet.roughness) + weye_softbox(r,fill,wet.roughness);
    return vec4f(mix(wet.opacity*diffuse,spec+ambient,f),mix(wet.opacity,1.0,f));
}
