// Eye-local axes in mm. +Z is gaze, +Y is up, -X is nasal (mirror the
// right eye AND its directions). With eye = weye_gnm_eye(left), multiply
// position_mm - eye.center_mm and all directions by weye_gnm_axes(left).
// Add the center back to the mirrored position before calling trace.
// Example, with live fitted curves in eye and a projected footprint in mm:
//   let iris = WEYE_Iris(WEYE_HAZEL, huy_pupil_radius_mm(60000.0,age), age, 7u);
//   let h = weye_trace_eye(eye, position_mm, view, iris, fp);
//   let c = weye_caustic(h.iris_mm, key.direction);
//   let rgb = weye_shade_eye(eye, h, key, fill, ambient, c);
// The eye mesh supplies coverage. Keep eye radiance out of the skin blur.
// The same eye drives all three wet patches. No atlas or bake is required.
//
// GNM v4.0 shell fit. LUT coordinates follow Loft tier3_caustic_eye.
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

const WEYE_GLOBE = 14.600;
const WEYE_CORNEA = 7.242;
const WEYE_CORNEA_Z = 8.980;
const WEYE_APEX = WEYE_CORNEA_Z + WEYE_CORNEA; // 16.222 mm
const WEYE_BLEND_MM = 0.25;
const WEYE_IRIS_Z = 13.044;
const WEYE_IRIS_RADIUS = 5.256;
const WEYE_IRIS_Y = 0.9576;
const WEYE_GNM_PUPIL_MM = 2.625; // mesh landmark, supply live pupil to WEYE_Iris
// Preserve Inés's axial spacings on the measured anterior sphere. The
// posterior apex is 0.54 mm behind the front, its center 0.41 mm ahead.
const WEYE_POST_Z = WEYE_CORNEA_Z + 0.41;
const WEYE_POST_R = WEYE_APEX - 0.54 - WEYE_POST_Z;
const WEYE_AQUEOUS = 1.336;
const WEYE_IOR = vec3f(1.372, 1.376, 1.384);
const WEYE_LID_MM = 1.74;
const WEYE_CONTACT_MM = 0.14;
const WEYE_UPPER = 1.0;
const WEYE_LOWER = -1.0;

// Cubic Bézier heights in mm relative to the globe center. Both curves
// travel linearly in x from span_mm.x to span_mm.y and meet at the canthi.
struct WEYE_Eye {
    center_mm: vec3f,
    radius_mm: f32,
    span_mm: vec2f,
    upper_mm: vec4f,
    lower_mm: vec4f,
}

fn weye_gnm_axes(left: bool) -> vec3f {
    return vec3f(select(-1.0,1.0,left),1.0,1.0);
}

// GNM v4.0 neutral. Fit each cubic to both canthi and the measured
// apex/nadir with zero slope there. Replace the curves with posed rows
// for animation. Keep the asymmetric centers in the original head frame.
fn weye_gnm_eye(left: bool) -> WEYE_Eye {
    return WEYE_Eye(select(vec3f(-30.867,303.113,99.006),vec3f(30.839,303.164,98.915),left),
        WEYE_GLOBE,select(vec2f(-10.175,12.700),vec2f(-10.209,12.778),left),
        select(vec4f(-2.684,5.16,5.84,-2.180),vec4f(-2.795,5.06,5.79,-2.314),left),
        select(vec4f(-2.684,-6.50,-7.60,-2.180),vec4f(-2.795,-6.55,-7.66,-2.314),left));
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

// Signed distance and gradient of the same two spheres for contact,
// analytic reflection and all the wet patches. The derivative of the blend
// weight cancels in the polynomial smooth minimum.
fn weye_field(p: vec3f) -> vec4f {
    let q = p - vec3f(0,0,WEYE_CORNEA_Z);
    let fs = length(p) - WEYE_GLOBE;
    let fc = length(q) - WEYE_CORNEA;
    let w = saturate(0.5 + 0.5*(fs-fc)/WEYE_BLEND_MM);
    return vec4f(mix(weye_unit(p),weye_unit(q),w),
                 mix(fs,fc,w) - WEYE_BLEND_MM*w*(1.0-w));
}

fn weye_cap_z(xy: vec2f) -> f32 {
    return WEYE_CORNEA_Z + sqrt(max(0.0,WEYE_CORNEA*WEYE_CORNEA-dot(xy,xy)));
}

fn weye_front(eye: WEYE_Eye, xy_mm: vec2f) -> f32 {
    let scale = weye_scale(eye);
    let q = xy_mm / scale;
    let r2 = dot(q,q);
    // Continue the shelf past the equator with a positive, C1 tail.
    let edge2 = 0.94 * 0.94 * WEYE_GLOBE * WEYE_GLOBE;
    let z = sqrt(WEYE_GLOBE * WEYE_GLOBE - min(r2,edge2));
    let sclera = z / (1.0 + max(0.0,r2-edge2)/(2.0*z*z));
    if (r2 >= WEYE_CORNEA*WEYE_CORNEA) { return scale*sclera; }
    let cap = weye_cap_z(q);
    var height = max(cap,sclera);
    if (abs(cap-sclera) < 0.55) {
        for (var i = 0; i < 2; i++) {
            let f = weye_field(vec3f(q,height));
            height -= f.w / max(0.15,f.z);
        }
    }
    return scale*height;
}

// Apply after the blink sweep. The old hard cutoff inside the sclera
// left a ring of unprotected vertices. Fade only near the globe equator.
fn weye_lid_contact(eye: WEYE_Eye, p_mm: vec3f) -> vec3f {
    let q = p_mm - eye.center_mm;
    let radius = length(q.xy);
    if (q.z <= 0.0 || radius >= eye.radius_mm) { return p_mm; }
    let u = (q.x-eye.span_mm.x)/max(eye.span_mm.y-eye.span_mm.x,0.001);
    let dy = abs(weye_lids(eye,u)-q.y);
    let dx = q.x-clamp(q.x,eye.span_mm.x,eye.span_mm.y);
    let band = 1.0-smoothstep(3.5,4.0,length(vec2f(dx,min(dy.x,dy.y))));
    let envelope = 1.0-smoothstep(0.90,1.0,radius/eye.radius_mm);
    let correction = weye_front(eye,q.xy) + WEYE_CONTACT_MM - q.z;
    return p_mm + vec3f(0,0,band*envelope*clamp(correction,0.0,0.86));
}

// Project to the two anterior edges separately. A bulging cornea can
// already be in front of the shelf. Projecting a further 1.74 mm there
// clips the upper catchlight before the lid reaches it.
fn weye_lid_clearance(eye: WEYE_Eye, p: vec3f, ray: vec3f) -> f32 {
    let span = max(eye.span_mm.y-eye.span_mm.x,0.001);
    let u = (p.x-eye.span_mm.x)/span;
    let y = weye_lids(eye,u);
    let z = vec2f(weye_front(eye,vec2f(p.x,y.x)),weye_front(eye,vec2f(p.x,y.y)));
    let dz = max(vec2f(0),z+WEYE_CONTACT_MM+WEYE_LID_MM-p.z);
    let slope = ray.xy/max(0.12,ray.z);
    let lo = p.xy + slope*dz.x;
    let hi = p.xy + slope*dz.y;
    let lower = weye_lids(eye,(lo.x-eye.span_mm.x)/span).x;
    let upper = weye_lids(eye,(hi.x-eye.span_mm.x)/span).y;
    let side = min(min(lo.x,hi.x)-eye.span_mm.x,eye.span_mm.y-max(lo.x,hi.x));
    return min(weye_gap(eye,p.xy),min(side,min(lo.y-lower,upper-hi.y)));
}

fn weye_flag_at(eye: WEYE_Eye, p: vec3f, ray: vec3f, blur_mm: f32) -> f32 {
    let w = max(blur_mm,0.012);
    return smoothstep(-w,w,weye_lid_clearance(eye,p,ray))
         * smoothstep(0.0,0.035,weye_gap(eye,p.xy));
}

fn weye_flag(eye: WEYE_Eye, xy_mm: vec2f, ray: vec3f, blur_mm: f32) -> f32 {
    return weye_flag_at(eye,vec3f(xy_mm,weye_front(eye,xy_mm)),ray,blur_mm);
}

fn weye_fresnel(cosine: f32, ior: f32) -> f32 {
    let c = saturate(cosine);
    let g = sqrt(ior*ior - 1.0 + c*c);
    let rs = (c-g)/(c+g);
    let rp = (ior*ior*c-g)/(ior*ior*c+g);
    return 0.5*(rs*rs+rp*rp);
}

// Signed near roots allow raster interpolation on either side of the
// analytic shell. The frontmost of the two spheres seeds the union solve.
struct WEYE_Surface {
    p: vec3f,
    n: vec3f,
    reflected: vec3f,
}

fn weye_surface(o: vec3f, v: vec3f) -> WEYE_Surface {
    let q = o - vec3f(0,0,WEYE_CORNEA_Z);
    let b = vec2f(dot(o,v),dot(q,v));
    let radius = vec2f(WEYE_GLOBE,WEYE_CORNEA);
    let disc = b*b - vec2f(dot(o,o),dot(q,q)) + radius*radius;
    if (all(disc < vec2f(0))) {
        return WEYE_Surface(o,weye_unit(o),reflect(-v,weye_unit(o)));
    }
    let roots = select(vec2f(1e4),b-sqrt(max(vec2f(0),disc)),disc >= vec2f(0));
    var t = min(roots.x,roots.y);
    for (var i = 0; i < 3; i++) {
        let f = weye_field(o-t*v);
        t += f.w/max(0.10,dot(f.xyz,v));
    }
    let p = o-t*v;
    let n = weye_unit(weye_field(p).xyz);
    return WEYE_Surface(p,n,reflect(-v,n));
}

fn weye_iris_base(xy: vec2f) -> f32 {
    return WEYE_IRIS_Z + 0.0195*min(dot(xy,xy),WEYE_IRIS_RADIUS*WEYE_IRIS_RADIUS);
}

// Ray in the aqueous humor. A zero direction means that the ray misses
// the front cap or undergoes total internal reflection.
struct WEYE_Ray {
    p: vec3f,
    d: vec3f,
}

fn weye_posterior(p: vec3f, d: vec3f, ior: f32) -> WEYE_Ray {
    let center = vec3f(0,0,WEYE_POST_Z);
    let q = p-center;
    let b = dot(q,d);
    let disc = b*b-dot(q,q)+WEYE_POST_R*WEYE_POST_R;
    let miss = WEYE_Ray(p,vec3f(0));
    if (disc <= 0.0 || d.z >= -0.001) { return miss; }
    // want_exit = false. The far root is BEHIND the iris. The outward
    // normal of the anterior hemisphere already faces the incident ray.
    let t = -b-sqrt(disc);
    let p2 = p+t*d;
    if (t <= 0.0 || p2.z <= WEYE_POST_Z) { return miss; }
    let d2 = refract(d,weye_unit(p2-center),ior/WEYE_AQUEOUS);
    if (d2.z >= -0.001) { return miss; }
    return WEYE_Ray(p2,d2);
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

// For transmitted ray s, tangential Snell gives s = eta*d + k*n.
// Differentiate |s|² = 1 to eliminate dk. Carry the two entry tangents
// through BOTH interfaces to measure beam area on the iris.
fn weye_snell_delta(d: vec3f, s: vec3f, n: vec3f, eta: f32,
                    dd: vec3f, dn: vec3f) -> vec3f {
    let a = eta*dd + dot(s-eta*d,n)*dn;
    return a - n*(dot(s,a)/min(-0.0001,dot(s,n)));
}

fn weye_beam_delta(du: vec2f, l: vec3f, eta: f32, n: vec3f, d: vec3f,
                   post: WEYE_Ray, thickness: f32, depth: f32) -> vec2f {
    let dp = vec3f(du,-dot(du,n.xy)/n.z);
    let dd = weye_snell_delta(-l,d,n,1.0/eta,vec3f(0),dp/WEYE_CORNEA);
    let n2 = (post.p-vec3f(0,0,WEYE_POST_Z))/WEYE_POST_R;
    let a = dp+thickness*dd;
    let dp2 = a-d*(dot(a,n2)/min(-0.0001,dot(d,n2)));
    // At the limbal clamp the receiver moves along the posterior dome,
    // so its Jacobian ends here as well.
    if (depth == 0.0) { return dp2.xy; }
    let dd2 = weye_snell_delta(d,post.d,n2,eta/WEYE_AQUEOUS,dd,dp2/WEYE_POST_R);
    let b = dp2+depth*dd2;
    return b.xy-post.d.xy*(b.z/post.d.z);
}

// Invert the principal branch of the double-Snell map. Irradiance already
// includes projected beam area and both interface losses. Keep the green
// chief entry paired with the RGB flux even when the solution is in shadow.
fn weye_caustic(q: vec3f, light_dir: vec3f) -> WEYE_Caustic {
    let l = weye_unit(light_dir);
    var rgb = vec3f(0);
    var entry = q.xy;
    if (l.z <= 0.0 || length(q.xy) > WEYE_IRIS_RADIUS+0.25) {
        return WEYE_Caustic(rgb,entry);
    }
    for (var channel = 0u; channel < 3u; channel++) {
        let eta = WEYE_IOR[channel];
        let dz = max(0.0,weye_cap_z(q.xy)-q.z);
        var u = q.xy + dz*l.xy/sqrt(l.z*l.z+eta*eta-1.0);
        for (var j = 0; j < 6; j++) {
            u *= WEYE_IRIS_RADIUS/max(WEYE_IRIS_RADIUS,length(u));
            let p = vec3f(u,weye_cap_z(u));
            let n = (p-vec3f(0,0,WEYE_CORNEA_Z))/WEYE_CORNEA;
            let d = refract(-l,n,1.0/eta);
            let post = weye_posterior(p,d,eta);
            if (post.d.z >= -0.001) { break; }
            let thickness = length(post.p-p);
            let depth = max(0.0,(q.z-post.p.z)/post.d.z);
            let error = post.p.xy+depth*post.d.xy-q.xy;
            let jx = weye_beam_delta(vec2f(1,0),l,eta,n,d,post,thickness,depth);
            let jy = weye_beam_delta(vec2f(0,1),l,eta,n,d,post,thickness,depth);
            let det = jx.x*jy.y-jx.y*jy.x;
            if (j == 5 || dot(error,error) < 1e-6) {
                let aperture = 1.0-smoothstep(WEYE_IRIS_RADIUS-0.20,WEYE_IRIS_RADIUS,length(u));
                let valid = 1.0-smoothstep(0.015,0.12,length(error));
                let n2 = weye_unit(post.p-vec3f(0,0,WEYE_POST_Z));
                let transmit = (1.0-weye_fresnel(dot(n,l),eta))
                             * (1.0-weye_fresnel(-dot(n2,post.d),eta/WEYE_AQUEOUS));
                let area = max(0.0,dot(n,l))/n.z;
                rgb[channel] = valid*aperture*transmit*min(4.0,area/max(abs(det),0.01));
                if (channel == 1u) { entry = u; }
                break;
            }
            let adj = vec2f(jy.y*error.x-jy.x*error.y,jx.x*error.y-jx.y*error.x);
            u -= adj/select(min(det,-0.03),max(det,0.03),det >= 0.0);
        }
    }
    return WEYE_Caustic(rgb,entry);
}

// Optional on-load bake. Tile the sixteen light slices 8 by 2 in two
// 512x128 plates. Write rgb to one and entry_mm to the other (signed
// along/perpendicular in the light frame, e.g. a pair of half floats).
fn weye_caustic_lut_node(pixel: vec2u) -> WEYE_Caustic {
    let cell = pixel % vec2u(64);
    let slice = pixel.x/64u+8u*(pixel.y/64u);
    let r = WEYE_IRIS_RADIUS*f32(cell.x)/63.0;
    let phi = 3.14159265*f32(cell.y)/63.0;
    let xy = r*vec2f(cos(phi),sin(phi));
    let z = 0.05+0.95*f32(slice)/15.0;
    return weye_caustic(vec3f(xy,weye_iris_base(xy)),vec3f(sqrt(max(0.0,1.0-z*z)),0,z));
}

fn weye_caustic_lookup(flux: texture_2d<f32>, entries: texture_2d<f32>, linear: sampler,
                       xy: vec2f, light_dir: vec3f) -> WEYE_Caustic {
    let l = weye_unit(light_dir);
    if (l.z <= 0.0) { return WEYE_Caustic(vec3f(0),xy); }
    // The axial slice has no preferred azimuth. Choose the radial axis
    // there so the reconstructed entry still follows the actual iris hit.
    let axis = select(xy,l.xy,dot(l.xy,l.xy)>1e-10);
    let ex = select(vec2f(1,0),axis/max(length(axis),1e-6),length(axis)>1e-6);
    let ey = vec2f(-ex.y,ex.x);
    let uvw = weye_caustic_lut_coords(xy,l);
    let s = uvw.z*15.0;
    let a = min(14.0,floor(s));
    let ij = vec2f(uvw.x,select(0.0,uvw.y,dot(l.xy,l.xy)>1e-10))*63.0+0.5;
    let uv0 = (ij+64.0*vec2f(a-8.0*floor(a/8.0),floor(a/8.0)))/vec2f(512,128);
    let b = a+1.0;
    let uv1 = (ij+64.0*vec2f(b-8.0*floor(b/8.0),floor(b/8.0)))/vec2f(512,128);
    let rgb = mix(textureSampleLevel(flux,linear,uv0,0.0).rgb,
                  textureSampleLevel(flux,linear,uv1,0.0).rgb,s-a);
    let e = mix(textureSampleLevel(entries,linear,uv0,0.0).xy,
                textureSampleLevel(entries,linear,uv1,0.0).xy,s-a);
    // Unsigned azimuth alone folds upper entries onto the lower lid.
    return WEYE_Caustic(rgb,e.x*ex+select(-e.y,e.y,dot(xy,ey)>=0.0)*ey);
}

// The angular lattice is periodic, including its seed at the last cell.
// Integer avalanche from stdlib/noise/value3. No trig-based random state.
fn weye_hash(i: u32) -> f32 {
    var h = (i ^ (i >> 16u))*0x7feb352du;
    h = (h ^ (h >> 15u))*0x846ca68bu;
    return f32((h ^ (h >> 16u)) >> 8u)/16777216.0;
}

// Value and derivative with respect to turns. Hold the pixel footprint
// fixed while differentiating the filtered height field.
fn weye_band_slope(turn: f32, count: u32, seed: u32, fp_turn: f32) -> vec2f {
    let x = fract(turn)*f32(count);
    let i = u32(x) % count;
    let a = weye_hash(seed+i);
    let b = weye_hash(seed+(i+1u)%count);
    let aa = 1.0-smoothstep(0.28,0.85,fp_turn*f32(count));
    let t = fract(x);
    return aa*vec2f(2.0*mix(a,b,t*t*(3.0-2.0*t))-1.0,12.0*t*(1.0-t)*(b-a)*f32(count));
}

fn weye_band(turn: f32, count: u32, seed: u32, fp_turn: f32) -> f32 {
    return weye_band_slope(turn,count,seed,fp_turn).x;
}

// Columns are crypt depth and tangential fiber deflection, each carrying
// (value, d/dturn, d/drho). Both vanish smoothly at the crypt boundary.
fn weye_crypt_relief(turn: f32, radial: f32, collar_slope: f32, count: u32, seed: u32) -> mat2x3f {
    let x = fract(turn)*f32(count);
    let id = seed + u32(x)%count;
    let a = weye_hash(id)-0.5;
    let b = weye_hash(id+97u)-0.5;
    let du = 1.0/(0.217+0.19*b);
    let dv = 1.0/(0.126+0.084*a);
    let u = (fract(x)-0.5-0.31*a)*du;
    let v = (radial+0.071*b)*dv;
    let shape = max(0.0,1.0-u*u-v*v);
    let grad = -4.0*shape*vec2f(u*du*f32(count)-v*dv*collar_slope,v*dv);
    let depth = vec3f(shape*shape,grad);
    return mat2x3f(depth,u*depth/f32(count)+vec3f(0,du*depth.x,0));
}

fn weye_crypt(turn: f32, radial: f32, count: u32, seed: u32) -> vec2f {
    let c = weye_crypt_relief(turn,radial,0.0,count,seed);
    return vec2f(c[0].x,c[1].x);
}

struct WEYE_Stroma {
    z: f32,
    rho: f32,
    fiber_turn: f32,
    crypt: f32,
    ring: f32,
    texture_gain: f32,
    normal: vec3f,
}

fn weye_iris_xy(xy: vec2f) -> vec2f {
    return xy/vec2f(1.0,WEYE_IRIS_Y);
}

fn weye_stroma(xy: vec2f, pupil: f32, seed: u32, fp: f32) -> WEYE_Stroma {
    let uv = weye_iris_xy(xy);
    let r = length(uv);
    let dir = select(vec2f(1,0),uv/max(r,1e-6),r > 1e-6);
    let turn = atan2(dir.y,dir.x)/6.28318531;
    let ft = fp/(6.28318531*max(0.001,max(r,pupil)));
    let span = max(0.01,WEYE_IRIS_RADIUS-pupil);
    let rho = saturate((r-pupil)/span);
    let cloud = weye_band_slope(turn,11u,seed,ft);
    let lace = weye_band_slope(turn,46u,seed+53u,ft);
    let collar = vec2f(0.30,0)+0.055*cloud+0.018*lace;
    let crypt = weye_crypt_relief(turn,rho-collar.x-0.108,collar.y,11u,seed+227u);
    let inner = weye_crypt_relief(turn+0.21,rho-0.15,0.0,7u,seed+419u);
    let outer = weye_crypt_relief(turn-0.07,rho-0.855,0.0,19u,seed+623u);
    let pockets = (crypt + 0.52*inner + 0.7*outer)*(1.0-smoothstep(0.14,0.66,fp));
    let bend = 0.006*cloud+0.002*lace;
    let fiber = vec3f(turn+bend.x*rho,1.0+bend.y*rho,bend.x)-0.60*pockets[1];
    let bundle = weye_band_slope(fiber.x+0.002*rho,67u,seed+800u,ft);
    let bundle_grad = bundle.y*(fiber.yz+vec2f(0,0.002));
    let d = (rho-collar.x)/0.048;
    let ring = weye_bell(d)*(0.81+0.19*bundle.x);
    let ring_grad = -2.0*d*ring*vec2f(-collar.y,1)/0.048 + weye_bell(d)*0.19*bundle_grad;
    let t = saturate((rho-0.54)/0.24);
    let gain = 1.0-smoothstep(0.09,0.28,fp);
    let phase = 47.0*rho+2.3*cloud.x+lace.x;
    let amp = gain*t*t*(3.0-2.0*t);
    let furrow = amp*cos(phase);
    let furrow_grad = vec2f(0,gain*6.0*t*(1.0-t)*cos(phase)/0.24)
                    - amp*sin(phase)*vec2f(2.3*cloud.y+lace.y,47.0);
    let relief = 0.093*vec3f(ring,ring_grad)+0.026*vec3f(bundle.x,bundle_grad)
               - 0.19*pockets[0]+0.017*vec3f(furrow,furrow_grad);
    let edge = saturate(rho/0.08);
    let mask = edge*edge*(3.0-2.0*edge);
    let grad = mask*relief.yz+vec2f(0,relief.x*6.0*edge*(1.0-edge)/0.08);
    let slope = grad.x*vec2f(-dir.y,dir.x)/(6.28318531*max(r,0.001))
              + select(vec2f(0),grad.y*dir/span,rho > 0.0 && rho < 1.0);
    let normal = weye_unit(vec3f(-0.039*xy-0.62*weye_iris_xy(slope),1));
    return WEYE_Stroma(weye_iris_base(xy)+mask*relief.x,rho,fiber.x,pockets[0].x,ring,
                       1.0+0.32*bundle.x+0.13*cloud.x+0.10*furrow,normal);
}

// Sample a refracted ray at the given axial depth. d.z is negative.
fn weye_at_z(p: vec3f, d: vec3f, z: f32) -> vec2f {
    return p.xy + d.xy * (min(0.0,z-p.z)/min(-0.001,d.z));
}

// The front lamella, raised collarette and exposed crypt floor all take
// part in the first crossing. At portrait scale converge to the same bowl
// by fixed point iteration, fading out the march over a footprint octave.
fn weye_iris_depth(p: vec3f, d: vec3f, pupil: f32, seed: u32, fp: f32) -> f32 {
    // If the posterior cap dips under the limbal iris, stop AT the cap.
    // Marching farther in search of a crossing would sample the back wall.
    if (p.z <= weye_iris_base(p.xy)) { return p.z; }
    var coarse = WEYE_IRIS_Z;
    if (fp > 0.065) {
        for (var i = 0; i < 2; i++) {
            coarse = min(p.z,weye_stroma(weye_at_z(p,d,coarse),pupil,seed,fp).z);
        }
    }
    if (fp >= 0.135) { return coarse; }
    var front = min(WEYE_IRIS_Z+0.70,p.z);
    var back = front;
    for (var i = 0; i < 13; i++) {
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

// The original low-level depth API takes and returns a translated chart
// centered at 9.55. Keep its z differences intact for existing callers.
fn weye_depth(p: vec3f, d: vec3f, pupil: f32, seed: u32, fp: f32) -> f32 {
    let shift = WEYE_IRIS_Z-9.55;
    return weye_iris_depth(p+vec3f(0,0,shift),d,pupil,seed,fp)-shift;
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
    let r = length(weye_iris_xy(xy));
    let ft = fp/(6.28318531*max(0.001,max(pupil,r)));
    let seed = optics.seed+1021u;
    let deep = weye_band(s.fiber_turn-0.002*s.rho,150u,seed,ft);
    let mid = weye_band(s.fiber_turn+0.0024*s.rho,230u,seed+151u,ft);
    let fine = weye_band(s.fiber_turn+0.0009*mid,300u,seed+383u,ft);
    let wisps = weye_band(s.fiber_turn-0.0012*fine,260u,seed+691u,ft);
    let fibers = 1.0+0.22*deep+0.17*mid+0.13*fine+0.08*wisps;
    let density = max(vec3f(0.0),optics.pigment);
    let color = weye_pigment(s,density)*(1.0+0.38*s.ring)*s.texture_gain*fibers;
    let limbus = 1.0-0.83*smoothstep(0.78,0.985,s.rho+0.015*deep);
    let ruff = mix(0.24,1.0,smoothstep(0.0,0.094,s.rho));
    let arcus = weye_arcus(xy,optics.age_years,fp);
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
    let aperture = 1.0-smoothstep(WEYE_IRIS_RADIUS-0.12,WEYE_IRIS_RADIUS+0.20,length(hit.p.xy));
    var result = WEYE_Hit(hit,v,vec3f(7.0,0.0,WEYE_IRIS_Z),vec3f(0),0.0,pupil,fp,optics);
    if (aperture <= 0.0 || hit.p.z <= WEYE_IRIS_Z || dot(hit.n,v) <= 0.0) { return result; }
    let green = weye_posterior(hit.p,refract(-v,hit.n,1.0/WEYE_IOR.g),WEYE_IOR.g);
    if (green.d.z >= -0.001) { return result; }
    let z = weye_iris_depth(green.p,green.d,pupil,optics.seed,fp);
    let xy = weye_at_z(green.p,green.d,z);
    let edge = max(0.17,fp*0.6);
    let weight = aperture*(1.0-smoothstep(-edge,edge,length(weye_iris_xy(xy))-WEYE_IRIS_RADIUS));
    result.iris_weight = weight;
    result.iris_mm = vec3f(xy,z);
    if (weight > 0.0) {
        // Share the physical relief plane, then resolve the short chromatic
        // baseline on it. Never displace a final shaded color in screen space.
        let red = weye_posterior(hit.p,refract(-v,hit.n,1.0/WEYE_IOR.r),WEYE_IOR.r);
        let blue = weye_posterior(hit.p,refract(-v,hit.n,1.0/WEYE_IOR.b),WEYE_IOR.b);
        let zr = select(z,red.p.z,red.p.z<=weye_iris_base(red.p.xy));
        let zb = select(z,blue.p.z,blue.p.z<=weye_iris_base(blue.p.xy));
        let cr = weye_iris_color(weye_at_z(red.p,red.d,zr),pupil,optics,fp);
        let cg = weye_iris_color(xy,pupil,optics,fp);
        let cb = weye_iris_color(weye_at_z(blue.p,blue.d,zb),pupil,optics,fp);
        result.iris_color = vec3f(select(0.0,cr.r,red.d.z<0.0),cg.g,select(0.0,cb.b,blue.d.z<0.0));
    }
    return result;
}

// Lipid deposition starts at the superior and inferior poles. Keep the
// crescents continuous across the clear-cap to sclera transition.
fn weye_arcus(xy: vec2f, age: f32, fp: f32) -> f32 {
    let r = length(weye_iris_xy(xy));
    let polar = smoothstep(0.25,0.95,abs(xy.y)/max(r,0.001));
    let width = sqrt(0.29*0.29+fp*fp/6.0);
    return smoothstep(60.0,76.0,age)*(0.16+0.84*polar)
         * weye_bell((r-5.08)/width)*0.29/width;
}

// Surface, episcleral and deep paths. Add the blur in quadrature and
// keep the integrated absorption of a thin vessel as its peak falls.
fn weye_vessel(d: f32, radius: f32, fp: f32) -> f32 {
    let sigma = vec3f(0.0,0.07,0.30);
    let width = sqrt(sigma*sigma+radius*radius+fp*fp/6.0);
    let x = d/width;
    return dot(vec3f(0.55,0.31,0.14),exp(-x*x)*radius/width);
}

fn weye_sclera(h: WEYE_Hit) -> vec3f {
    let p = h.surface.p;
    let arc = WEYE_GLOBE*acos(clamp(weye_unit(p).z,-1.0,1.0));
    let q = p.xy * (arc/max(0.001,length(p.xy)));
    // Bring episcleral capillaries cleanly into the visible medial/lateral sclera
    // so crisp tortuous crimson filaments match Nobody 1:1 eye macro optics.
    let corner = smoothstep(5.3,11.4,arc);
    let nasal = 1.0-smoothstep(-6.0,4.0,q.x);
    let aged = smoothstep(18.0,88.0,h.optics.age_years);
    let white = mix(vec3f(0.64,0.61,0.57),vec3f(0.56,0.48,0.38),aged);
    let base = mix(white,vec3f(0.42,0.22,0.18),corner*(0.30+0.44*nasal));
    // At a fork split the cube of the parent radius (Murray's law).
    // Ramp into two branches instead of drawing over the parent twice.
    var veins = 0.0;
    for (var i = 0u; i < 6u; i++) {
        let phase = 6.28318531*weye_hash(h.optics.seed+i+2311u);
        let x = abs(q.x);
        let y = q.y + 0.34*sin(0.92*q.x+phase) + 0.16*sin(3.45*q.x+2.1*phase);
        let d = y - (f32(i)-2.5)*(1.26+0.054*x) - 0.52*cos(phase);
        let fork = max(0.0,11.2+sin(phase)-x);
        let sub_fork = max(0.0,8.8+0.7*cos(phase)-x);
        let radius = 0.048+0.012*sin(phase);
        let lateral = select(-1.0,1.0,cos(phase)>0.0);
        let split = smoothstep(0.0,0.48,fork);
        let sub_split = smoothstep(0.0,0.45,sub_fork);
        let trunk = weye_vessel(d+0.10*lateral*fork,radius*mix(1.0,0.88,split),h.fp);
        let branch = weye_vessel(d-(0.56+0.13*sin(phase))*lateral*fork,0.66*radius,h.fp);
        let twig = weye_vessel(d+(0.42+0.11*cos(phase))*lateral*sub_fork,0.46*radius,h.fp);
        veins += trunk+split*branch+0.75*sub_split*twig;
    }
    let vis_vein = veins*(0.20+0.95*corner)*(0.80+0.65*nasal)*(0.82+0.48*aged);
    let tissue = base*exp(-vec3f(0.14,1.65,1.58)*vis_vein);
    return mix(tissue,vec3f(0.37,0.38,0.36),0.43*weye_arcus(p.xy,h.optics.age_years,h.fp));
}

fn weye_incident(lamp: WEYE_Light) -> vec3f {
    return max(lamp.irradiance,vec3f(0.0))*saturate(lamp.visibility);
}

// Exact frontal projected solid angle of a tangent-plane rectangle with
// angular half-tangents s = (width/(2*dist), height/(2*dist)).
fn weye_rect_form_factor(s: vec2f) -> f32 {
    let inv = inverseSqrt(vec2f(1.0) + s * s);
    let terms = (s * inv) * atan(s.yx * inv);
    return 2.0 * (terms.x + terms.y);
}

// Odd-extended Abramowitz-Stegun 7.1.26 error function (max error < 1.5e-7).
fn weye_erf(x: f32) -> f32 {
    let a = abs(x);
    let t = 1.0 / (1.0 + 0.3275911 * a);
    let p = t * (0.254829592 + t * (-0.284496736 + t * (1.421413741
            + t * (-1.453152027 + t * 1.061405429))));
    let r = 1.0 - p * exp(-a * a);
    return select(-r, r, x >= 0.0);
}

// Tangent-plane two-zone nested softbox (0.65 outer diffuser, 0.35 inner 55% core)
// normalized by its exact nested projected solid angle so radiance matches
// plens_make_softbox / ltc_softbox_two_zone with zero fill/key inflation mismatch.
// Retain signed panel coordinates before abs() so the diffuser seam is single.
fn weye_softbox(ray: vec3f, lamp: WEYE_Light, blur: f32) -> vec3f {
    let l = weye_unit(lamp.direction);
    let z = dot(ray, l);
    if (lamp.visibility <= 0.0 || z <= 0.0) { return vec3f(0); }
    let up = select(vec3f(0, 1, 0), vec3f(0, 0, 1), abs(l.y) > 0.98);
    let x = weye_unit(cross(up, l));
    let y = cross(l, x);
    let size = max(lamp.half_size, vec2f(0.01));
    let panel = vec2f(dot(ray, x), dot(ray, y)) / (max(z, 0.01) * size);
    let uv = abs(panel);
    let w = clamp(vec2f(blur) / size, vec2f(0.025), vec2f(1.0));
    let edge = vec2f(1.0) - smoothstep(vec2f(1.0) - w, vec2f(1.0) + w, uv);
    let outer = edge.x * edge.y;
    let hw = clamp(vec2f(0.12) / size, w, vec2f(1.0));
    let halo_edge = vec2f(1.0) - smoothstep(vec2f(1.0) - hw, vec2f(1.0) + hw, uv);
    let halo = halo_edge.x * halo_edge.y;
    let wi = min(w, vec2f(0.55));
    let core_edge = vec2f(1.0) - smoothstep(vec2f(0.55) - wi, vec2f(0.55) + wi, uv);
    let inner = core_edge.x * core_edge.y;
    let f_outer = weye_rect_form_factor(size);
    let f_core = weye_rect_form_factor(0.55 * size);
    let projected = mix(f_core, f_outer, 0.65);
    let profile = 0.65 * (0.94 * outer + 0.06 * halo) + 0.35 * inner;
    // Single off-axis vertical diffuser seam on signed panel.x, energy-normalized
    // across outer and core zones so integrated reflected flux stays within 1%.
    let seam_w0 = 0.04;
    let seam_w = sqrt(seam_w0 * seam_w0 + 0.1225 * w.x * w.x);
    let seam_a = 0.28 * (seam_w0 / seam_w);
    let seam = 1.0 - seam_a * weye_bell((panel.x - 0.42) / seam_w);
    let seam_area = seam_a * seam_w * 0.886226925;
    let loss_outer = 0.5 * seam_area
        * (weye_erf((1.0 - 0.42) / seam_w) + weye_erf((1.0 + 0.42) / seam_w));
    let loss_core = (1.0 / 1.1) * seam_area
        * (weye_erf((0.55 - 0.42) / seam_w) + weye_erf((0.55 + 0.42) / seam_w));
    let seam_norm = projected / max(1e-6, projected - (0.65 * f_outer * loss_outer + 0.35 * f_core * loss_core));
    return weye_incident(lamp) * (smoothstep(0.0, 0.25, z) * profile * seam * seam_norm / max(projected, 1e-6));
}

// One lash distribution for both the aperture shadow and visible ribbons.
// X is in group units. Shear the chart before testing group membership,
// and invert that same shear when constructing a point on a ribbon.
const WEYE_UPPER_GROUPS = 37u;
const WEYE_LOWER_GROUPS = 23u;
const WEYE_UPPER_LASHES = 3u*WEYE_UPPER_GROUPS;
const WEYE_LASHES = WEYE_UPPER_LASHES+2u*WEYE_LOWER_GROUPS;
const WEYE_LASH_STEPS = 6u;
const WEYE_LASH_OFFSET = 0.33;

fn weye_closure(eye: WEYE_Eye) -> f32 {
    // A narrow canthus alone is no blink.
    let mid = weye_lids(eye,0.5);
    return 1.0-saturate((mid.y-mid.x)/max(0.64*eye.radius_mm,0.001));
}

// Group shear, signed distance beyond the lid and forward reach in mm.
// Upper lashes arch cleanly UPWARD (+Y) along a natural J-curve so dark curved
// tips silhouette above the upper lid; lower lashes sweep cleanly DOWNWARD (-Y).
fn weye_lash_path(upper: bool, blink: f32, t: f32) -> vec3f {
    let curl = select(0.44+0.42*t,-0.04+0.28*t+0.54*t*t-1.05*blink,upper);
    let reach = select(3.5,5.8,upper)*t;
    return vec3f(0.32*t,reach*curl,reach*(1.0-0.22*t*t));
}

fn weye_lash_fan(group: u32, i: u32, count: u32, t: f32) -> vec2f {
    let center = 0.5+0.34*(weye_hash(group)-0.5);
    let noise = weye_hash(group*3u+i+73u);
    let dx = (f32(i)+0.5)/f32(count)-0.5;
    let at = center+dx*(0.90-0.72*t)+0.18*(noise-0.5);
    let length_gate = 1.0-smoothstep(0.72+0.24*noise,0.90+0.22*noise,t);
    return vec2f(at,length_gate);
}

fn weye_lash_point(eye: WEYE_Eye, seed: u32, lash: u32, t: f32) -> vec4f {
    let upper = lash<WEYE_UPPER_LASHES;
    let local = select(lash-WEYE_UPPER_LASHES,lash,upper);
    let count = select(2u,3u,upper);
    let groups = f32(select(WEYE_LOWER_GROUPS,WEYE_UPPER_GROUPS,upper));
    let group = local/count;
    let fan = weye_lash_fan(seed+group,local%count,count,t);
    let path = weye_lash_path(upper,weye_closure(eye),t);
    let u = saturate((f32(group)+fan.x-0.5*path.x)/(groups-path.x));
    let side = select(WEYE_LOWER,WEYE_UPPER,upper);
    // Natural anatomical lash envelope: delicate inner corner, fullest at outer
    // 65-85%, uneven 2-3 hair tip clumps & organic curl stagger (zero comb teeth).
    let env = smoothstep(0.04,0.36,u)*(1.0-0.24*smoothstep(0.84,1.0,u));
    let len_var = 0.68+0.50*weye_hash(seed+lash*17u+31u);
    let scale = select(0.68,0.98,upper)*env*len_var;
    let clump_pull = ((f32(local%count)+0.5)/f32(count)-0.5)*(-0.36*t*t);
    let jitter = (weye_hash(seed+lash*11u+19u)-0.5)*0.56*t;
    let sweep = ((u-0.26)*select(0.72,0.96,upper)+jitter+clump_pull)*path.z*scale*(0.62+0.38*t);
    let curl_var = 0.80+0.42*weye_hash(seed+lash*43u+13u);
    // Anchor every segment to the curved tarsal shelf so roots stay flush
    // through both canthi with zero step discontinuity from t=0 to t=1/6.
    let root = weye_rim(eye,vec2f(u,0.5),side);
    let point = root+vec3f(sweep,side*path.y*scale*curl_var,path.z*scale);
    let taper = pow(max(0.0,1.0-0.88*t),1.35);
    let radius = select(0.028,0.044,upper)*taper*fan.y*smoothstep(0.02,0.14,u);
    return vec4f(eye.center_mm+weye_gnm_axes(eye.center_mm.x>0.0)*point,radius);
}

// Seven sections of the curved lash curtain. Project from the actual
// surface point to the roots, then follow the light through the tips.
// Root clumps stay on the live splines as the fissure compresses.
fn weye_lash_coverage(eye: WEYE_Eye, p: vec3f, ray: vec3f, fp: f32, seed: u32) -> f32 {
    let span = max(eye.span_mm.y-eye.span_mm.x,0.001);
    let slope = ray.xy/max(ray.z,0.12);
    let y = weye_lids(eye,(p.x-eye.span_mm.x)/span);
    let upper = p.y+2.0*slope.y > 0.5*(y.x+y.y);
    let side = select(-1.0,1.0,upper);
    let groups = f32(select(WEYE_LOWER_GROUPS,WEYE_UPPER_GROUPS,upper));
    let strands = select(2u,3u,upper);
    let root = vec2f(p.x,select(y.x,y.y,upper));
    let dz = weye_front(eye,root)+WEYE_CONTACT_MM+WEYE_LID_MM-p.z;
    let blink = weye_closure(eye);
    let width = sqrt(0.045*0.045+fp*fp/6.0);
    var opacity = 0.0;
    for (var j = 0u; j <= WEYE_LASH_STEPS; j++) {
        let t = f32(j)/f32(WEYE_LASH_STEPS);
        let guide = weye_lash_path(upper,blink,t);
        let path = dz+guide.z;
        if (path < 0.0) { continue; }
        let q = p.xy+path*slope;
        let u = (q.x-eye.span_mm.x)/span;
        if (u <= 0.0 || u >= 1.0) { continue; }
        let lids = weye_lids(eye,u);
        let gap = side*(q.y-select(lids.x,lids.y,upper))-WEYE_LASH_OFFSET-guide.y;
        let offset = gap/(0.25+0.22*t+fp);
        if (abs(offset)>3.6) { continue; }
        let band = weye_bell(offset);
        let x = u*groups-guide.x*(u-0.5);
        let group = u32(max(0.0,floor(x)))+seed;
        var cover = 0.0;
        for (var i = 0u; i < strands; i++) {
            let fan = weye_lash_fan(group,i,strands,t);
            cover += fan.y*weye_bell((fract(x)-fan.x)*span/(width*groups));
        }
        opacity = max(opacity,band*cover*0.045/width);
    }
    return saturate(opacity);
}

fn weye_lash_transmission(strands: f32) -> f32 {
    return 1.0-0.78*smoothstep(0.02,0.87,strands);
}

// A translucent edge broadens red more than blue. Test the actual
// aperture as well so touching lids never transmit a stray chief ray.
fn weye_entry_light(eye: WEYE_Eye, p: vec3f, ray: vec3f, blur_mm: f32,
                    fp: f32, seed: u32) -> vec3f {
    let gap = weye_lid_clearance(eye,p,ray);
    let w = max(blur_mm,0.012);
    let vis = smoothstep(-w,w,gap);
    let warm = vec3f(0.31,0.085,0.045)*smoothstep(-w-0.72,0.0,gap);
    let lash = weye_lash_coverage(eye,p,ray,fp+0.3*w,seed);
    let y = weye_lids(eye,(p.x-eye.span_mm.x)/max(eye.span_mm.y-eye.span_mm.x,0.001));
    return mix(warm,vec3f(1),vis)*weye_lash_transmission(lash)*smoothstep(0.0,0.12,y.y-y.x);
}

fn weye_crypt_shadow(h: WEYE_Hit, entry: vec2f) -> f32 {
    if (h.fp >= 0.135) { return 1.0; }
    let ray = weye_unit(vec3f(entry,weye_cap_z(entry))-h.iris_mm);
    var shadow = 0.0;
    for (var j = 1; j <= 4; j++) {
        let q = h.iris_mm + ray*(0.010+0.016*f32(j*j));
        let height = weye_stroma(q.xy,h.pupil,h.optics.seed,h.fp).z;
        shadow = max(shadow,smoothstep(0.006,0.070,height-q.z));
    }
    return 1.0-0.78*shadow*(1.0-smoothstep(0.065,0.135,h.fp));
}

fn weye_shade_eye_with_rim(eye: WEYE_Eye, h: WEYE_Hit, key: WEYE_Light, fill: WEYE_Light,
                           rim: WEYE_Light, ambient: vec3f, caustic: WEYE_Caustic) -> vec3f {
    let scale = weye_scale(eye);
    let p = h.surface.p*scale;
    let n = h.surface.n;
    let reflected = h.surface.reflected;
    let kl = weye_unit(key.direction);
    let fl = weye_unit(fill.direction);
    let ik = weye_incident(key)/3.14159265;
    let ib = weye_incident(fill)/3.14159265;
    let fp = h.fp*scale;
    let sky = max(ambient,vec3f(0));
    let open = weye_flag_at(eye,p,h.view,0.5*fp);
    if (open <= 0.0) { return vec3f(0); }
    let seed = h.optics.seed;
    let f = weye_entry_light(eye,p,fl,0.74+fp,fp,seed);
    let u = saturate((p.x-eye.span_mm.x)/max(.001,eye.span_mm.y-eye.span_mm.x));
    let lids = weye_lids(eye,u);
    var tissue = vec3f(0);
    if (h.iris_weight < 1.0) {
        let k = max(weye_entry_light(eye,p,kl,1.15+fp,fp,seed),vec3f(.24,.21,.19));
        let upper = mix(.42,1.,smoothstep(0.,3.2,lids.y-p.y));
        let lower = mix(.76,1.,smoothstep(0.,1.4,p.y-lids.x));
        let side = min(p.x-eye.span_mm.x,eye.span_mm.y-p.x);
        let corner = mix(.68,1.,smoothstep(0.,2.5,side));
        let ao = vec3f(mix(.54,1.,upper),upper,.96*upper)*lower*corner;
        tissue = ao*weye_sclera(h)*(sky + ik*k*saturate((dot(n,kl)+.22)/1.22)
                                      + ib*f*saturate((dot(n,fl)+.22)/1.22));
    }
    if (h.iris_weight > 0.0) {
        // Humanoit asymmetric eyelid margin contact on iris indirect/bounce light,
        // plus open-eye gap gating on residual light so closed lids never glow.
        let a = lids.y - p.y;
        let b = p.y - lids.x;
        let corners = smoothstep(0.02, 0.31, u) * (1.0 - smoothstep(0.76, 1.0, u));
        let contact = (0.16 + 0.84 * smoothstep(-0.6, 4.8, a))
                    * (0.33 + 0.67 * smoothstep(-0.13, 1.87, b))
                    * mix(0.47, 1.0, corners);
        let iris_contact = 0.65 + 0.35 * contact;
        let open_gap = smoothstep(0.12, 2.8, a + b);
        let entry = vec3f(caustic.entry_mm,weye_cap_z(caustic.entry_mm));
        // Scattered eyelid light survives a blocked chief ray. Keep the
        // separate geometric flags on the view and the specular ray.
        let k = max(weye_entry_light(eye,entry*scale,kl,1.55+fp,fp,seed),vec3f(.32,.28,.25)*open_gap);
        let fill_entry = max(f,vec3f(.30,.27,.24)*open_gap);
        let bounce = vec3f(.24,.19,.15)*(.35*ik+.65*ib+sky);
        let shadow = weye_crypt_shadow(h,caustic.entry_mm);
        let iris_n = weye_stroma(h.iris_mm.xy,h.pupil,seed,h.fp).normal;
        let incoming = weye_unit(entry-h.iris_mm);
        // Correct projected (flat receiver) irradiance only for relief.
        let tilt = clamp(dot(iris_n,incoming)/max(0.15,incoming.z),0.0,2.0);
        let direct = max(vec3f(0),caustic.rgb)*smoothstep(0.0,0.05,kl.z)*k*shadow*tilt;
        let root = 0.34*smoothstep(4.0,5.6,length(h.iris_mm.xy))*saturate(kl.z)*k;
        let iris = h.iris_color*((sky+bounce)*iris_contact*open_gap+ik*(direct+root)
                              + ib*fill_entry*(.35+.65*saturate(dot(iris_n,fl))));
        tissue = mix(tissue,iris,h.iris_weight);
    }
    // The upper flag is geometric. Key visibility affects only the key,
    // including when the fill and rim are the sole reflected sources.
    let blur = 0.018+0.11*h.fp;
    let boxes = weye_softbox(reflected,key,blur)+weye_softbox(reflected,fill,blur)
              + weye_softbox(reflected,rim,blur);
    let lash = weye_lash_coverage(eye,p,reflected,fp,seed);
    let flag = weye_flag_at(eye,p,reflected,0.05+0.5*fp)*weye_lash_transmission(lash);
    let spec = flag*(boxes+sky*(0.32+0.42*saturate(reflected.y)));
    return open*mix(tissue,spec,weye_fresnel(dot(n,h.view),WEYE_IOR.g));
}

fn weye_shade_eye(eye: WEYE_Eye, h: WEYE_Hit, key: WEYE_Light, fill: WEYE_Light,
                  ambient: vec3f, caustic: WEYE_Caustic) -> vec3f {
    return weye_shade_eye_with_rim(eye,h,key,fill,WEYE_Light(),ambient,caustic);
}

// Parametric patches, uv in [0,1]², u from medial to lateral. Use
// WEYE_LOWER or WEYE_UPPER for side. Reverse lower strip triangle winding.
// Pass a cell count, draw 6*grid.x*grid.y triangle-list vertices, then
// interpolate uv for the fragment helpers. Mirroring X also flips winding.
const WEYE_TEAR_GRID = vec2u(192,7);
const WEYE_CARUNCLE_GRID = vec2u(80,48);
const WEYE_LATERAL_GRID = vec2u(28,28);
const WEYE_WATERLINE_GRID = vec2u(192,10);

fn weye_patch_uv(vertex: u32, grid: vec2u, reverse: bool) -> vec2f {
    let quad = vertex/6u;
    let i = vertex%6u;
    let j = select(i,5u-i,reverse);
    let corner = vec2u(select(0u,1u,j==1u || j==2u || j==4u),select(0u,1u,j==2u || j>=4u));
    return vec2f(vec2u(quad%grid.x,quad/grid.x)+corner)/vec2f(grid);
}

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

// Meibomian ducts form a broken row just inside the lash roots.
fn weye_pore(uv: vec2f, side: f32) -> f32 {
    let row = select(27.0,34.0,side>0.0);
    let x = uv.x*row+0.09*sin(23.0*uv.x);
    let y = uv.y-0.39+0.014*sin(53.0*uv.x);
    return weye_bell(y/0.075)*weye_bell((fract(x)-0.5)/0.16)
         * smoothstep(0.0,0.12,min(uv.x,1.0-uv.x));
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
    // rafKose. Both shelves turn into the SAME outward fan at the
    // canthus. Fan width follows the blink instead of stretching skin.
    let y = weye_lids(eye,0.5);
    let span = mix(0.055,0.125,saturate((y.y-y.x)/9.416));
    let turn = smoothstep(1.0-span,1.0,uv.x)-1.0+smoothstep(0.0,span,uv.x);
    let axis = vec2f(sin(1.57079633*turn),side*max(0.0,cos(1.57079633*turn)));
    let xy = a.xy + axis*(WEYE_LASH_OFFSET*t*t+0.66*s+3.31*s*s);
    let z = mix(a.z+WEYE_LID_MM*(t+t*t*(1.0-t))+bow,weye_front(eye,xy)+0.86,s*s);
    return vec3f(xy,z-0.038*weye_pore(uv,side));
}

// siviAg. Quadratic controls in eye mm. The first point hugs the
// globe and the last is ON the curved waterline, including during blink.
fn weye_tear_arc(eye: WEYE_Eye, u: f32, side: f32, age: f32) -> mat3x3f {
    let a = weye_margin(eye,u,side);
    let lids = weye_lids(eye,u);
    let fade = smoothstep(0.015,0.16,u)*(1.0-smoothstep(0.9,1.0,u));
    let film = 0.20*mix(1.0,0.73,smoothstep(38.0,82.0,age))*select(1.0,0.55,side>0.0);
    let h = min(film*fade*(1.0+0.08*sin(23.0*u)),
                0.35*max(0.0,lids.y-lids.x));
    let xy = a.xy - vec2f(0.0,side*1.25*h);
    let attach = smoothstep(0.0,0.09,h);
    let start = vec3f(xy,weye_front(eye,xy)+mix(WEYE_CONTACT_MM,0.009,attach));
    let mid_xy = a.xy-vec2f(0.0,side*0.12*h);
    let bend = vec3f(mid_xy,weye_front(eye,mid_xy)+mix(WEYE_CONTACT_MM,0.028,attach));
    let end = weye_rim(eye,vec2f(u,0.5*h/WEYE_LID_MM),side);
    return mat3x3f(start,bend,end);
}

fn weye_arc_point(arc: mat3x3f, t: f32) -> vec3f {
    return mix(mix(arc[0],arc[1],t),mix(arc[1],arc[2],t),t);
}

fn weye_arc_tangent(arc: mat3x3f, t: f32) -> vec3f {
    return 2.0*mix(arc[1]-arc[0],arc[2]-arc[1],t);
}

fn weye_tear(eye: WEYE_Eye, uv: vec2f, side: f32) -> vec3f {
    return weye_arc_point(weye_tear_arc(eye,uv.x,side,32.0),uv.y);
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
    let lift = (0.58*dome+0.26*plica)*(1.0-v*v)*open;
    // Collapse the depth as well as the width at full blink, otherwise
    // the plica leaves an edge-on sliver in three-quarter views.
    let edge = mix(WEYE_CONTACT_MM,0.026,open*smoothstep(0.0,0.18,uv.x)*(1.0-pow(abs(v),8.0)));
    return vec3f(xy,weye_front(eye,xy)+edge+lift*weye_scale(eye));
}

// Outer canthal web. Finish on the same contact line as both shelves,
// with a small fold that collapses completely when the lids meet.
fn weye_lateral_canthus(eye: WEYE_Eye, uv: vec2f) -> vec3f {
    let span = max(0.001,eye.span_mm.y-eye.span_mm.x);
    let u = 1.0-(1.0-uv.x)*min(0.19,3.1*weye_scale(eye)/span);
    let y = weye_lids(eye,u);
    let xy = vec2f(mix(eye.span_mm.x,eye.span_mm.y,u),mix(y.x,y.y,uv.y));
    let fold = 4.0*uv.y*(1.0-uv.y)*smoothstep(0.0,0.9,y.y-y.x);
    let z = WEYE_CONTACT_MM+fold*(0.26*weye_bell((uv.x-0.64)/0.22)-0.09);
    return vec3f(xy,weye_front(eye,xy)+z);
}

// Metric normals of the actual patches. Center the stencil in parameter
// space and use one-sided tangents at boundaries. A collapsed end (or
// fully closed blink) has no area and uses a finite facing normal.
fn weye_patch_normal(du: vec3f, dv: vec3f) -> vec3f {
    let n = cross(du,dv);
    return select(vec3f(0,0,1),weye_unit(n),dot(n,n)>1e-16);
}

fn weye_tear_age_vertex(eye: WEYE_Eye, uv: vec2f, side: f32, age: f32) -> WEYE_Vertex {
    let arc = weye_tear_arc(eye,uv.x,side,age);
    let lo = weye_tear_arc(eye,saturate(uv.x-0.001),side,age);
    let hi = weye_tear_arc(eye,saturate(uv.x+0.001),side,age);
    let du = weye_arc_point(hi,uv.y)-weye_arc_point(lo,uv.y);
    let dv = weye_arc_tangent(arc,uv.y);
    return WEYE_Vertex(eye.center_mm+weye_arc_point(arc,uv.y),weye_patch_normal(du,side*dv),
                       vec3f(0.40,0.29,0.26),0.012,0.025);
}

fn weye_tear_meniscus_vertex(eye: WEYE_Eye, uv: vec2f, side: f32) -> WEYE_Vertex {
    return weye_tear_age_vertex(eye,uv,side,32.0);
}

fn weye_caruncle_vertex(eye: WEYE_Eye, uv: vec2f) -> WEYE_Vertex {
    let u = vec2f(0.002,0.0);
    let v = vec2f(0.0,0.003);
    let du = weye_caruncle(eye,saturate(uv+u))-weye_caruncle(eye,saturate(uv-u));
    let dv = weye_caruncle(eye,saturate(uv+v))-weye_caruncle(eye,saturate(uv-v));
    let pool = weye_bell((uv.y-0.23+0.055*sin(17.0*uv.x))/0.14);
    let capillary = weye_bell((uv.y-0.55-0.095*sin(8.0*uv.x))/0.038);
    let body = vec3f(0.31,0.13,0.11)*exp(-capillary*vec3f(0.04,0.53,0.5));
    let fade = (1.-smoothstep(.62,.96,uv.x))*smoothstep(0.,.16,uv.y)*smoothstep(0.,.16,1.-uv.y);
    return WEYE_Vertex(eye.center_mm+weye_caruncle(eye,uv),weye_patch_normal(du,dv),
                       body,fade,0.115-0.076*pool);
}

fn weye_lateral_canthus_vertex(eye: WEYE_Eye, uv: vec2f) -> WEYE_Vertex {
    let u = vec2f(0.002,0);
    let v = vec2f(0,0.003);
    let du = weye_lateral_canthus(eye,saturate(uv+u))-weye_lateral_canthus(eye,saturate(uv-u));
    let dv = weye_lateral_canthus(eye,saturate(uv+v))-weye_lateral_canthus(eye,saturate(uv-v));
    let body = mix(vec3f(0.45,0.26,0.21),vec3f(0.36,0.12,0.10),uv.x);
    return WEYE_Vertex(eye.center_mm+weye_lateral_canthus(eye,uv),weye_patch_normal(du,dv),
                       body,smoothstep(0.0,0.31,uv.x),0.105);
}

fn weye_waterline_vertex(eye: WEYE_Eye, uv: vec2f, side: f32) -> WEYE_Vertex {
    let u = vec2f(0.001,0.0);
    let v = vec2f(0.0,0.002);
    let du = weye_rim(eye,saturate(uv+u),side)-weye_rim(eye,saturate(uv-u),side);
    let dv = weye_rim(eye,saturate(uv+v),side)-weye_rim(eye,saturate(uv-v),side);
    let pore = weye_pore(uv,side);
    let skin = smoothstep(0.46,1.0,uv.y);
    let body = mix(vec3f(0.35,0.16,0.13),vec3f(0.28,0.15,0.13),skin);
    return WEYE_Vertex(eye.center_mm+weye_rim(eye,uv,side),weye_patch_normal(du,side*dv),
                       body,0.62*smoothstep(0.,.08,uv.y)*(1.0-skin),0.092-0.049*pore+0.21*skin);
}

// Premultiplied source-over. The clear meniscus reflects the two softboxes
// through its own concave normal, independently of key-side occlusion.
fn weye_shade_wet_vertex(wet: WEYE_Vertex, view: vec3f, key: WEYE_Light,
                         fill: WEYE_Light, ambient: vec3f) -> vec4f {
    let n = weye_unit(wet.normal);
    let v = weye_unit(view);
    let r = reflect(-v,n);
    let f = weye_fresnel(abs(dot(n,v)),WEYE_AQUEOUS);
    let k = weye_incident(key)*saturate(dot(n,weye_unit(key.direction)));
    let b = weye_incident(fill)*saturate(dot(n,weye_unit(fill.direction)));
    let diffuse = wet.body*(ambient+(k+b)/3.14159265);
    let spec = weye_softbox(r,key,wet.roughness) + weye_softbox(r,fill,wet.roughness);
    return vec4f(mix(wet.opacity*diffuse,spec+ambient,f),mix(wet.opacity,1.0,f));
}

// Fragment helpers return premultiplied radiance and coverage. Composite
// once after skin diffusion. Use the same age as weye_tear_age_vertex.
// gzYasYay. Integrate the curved interface over the pixel footprint.
// Project along the across-strip screen axis so a foreshortened arc
// loses coverage instead of becoming a full pixel of white.
fn weye_shade_tear_meniscus(eye: WEYE_Eye, uv: vec2f, side: f32, age: f32, fp_mm: f32,
                            view: vec3f, key: WEYE_Light, fill: WEYE_Light, ambient: vec3f) -> vec4f {
    let lids = weye_lids(eye,uv.x);
    let open_eye = smoothstep(0.12,2.8,lids.y-lids.x);
    let lid_open = smoothstep(0.06,0.30,lids.y-lids.x);
    if (lid_open <= 0.0) { return vec4f(0); }
    let arc = weye_tear_arc(eye,uv.x,side,age);
    let du = weye_margin(eye,saturate(uv.x+0.001),side)
           - weye_margin(eye,saturate(uv.x-0.001),side);
    let axis = weye_unit(cross(view,du));
    let fp = max(0.001,fp_mm);
    let speed = abs(dot(axis,weye_arc_tangent(arc,uv.y)));
    let half_span = 0.5*fp/max(0.001,speed);
    let lo = max(0.0,uv.y-half_span);
    let hi = min(1.0,uv.y+half_span);
    var sum = vec4f(0);
    var weight = 0.0;
    for (var i = 0; i < 5; i++) {
        let t = mix(lo,hi,(f32(i)+0.5)/5.0);
        let dv = weye_arc_tangent(arc,t);
        let w = abs(dot(axis,dv));
        let n = weye_patch_normal(du,side*dv);
        let wet = WEYE_Vertex(eye.center_mm+weye_arc_point(arc,t),n,vec3f(0.40,0.29,0.26),
                              0.012,0.025+0.06*(hi-lo));
        sum += w*weye_shade_wet_vertex(wet,view,key,fill,ambient);
        weight += w;
    }
    var tear = (sum/max(weight,5.0*fp/max(hi-lo,0.0001)))*lid_open;
    // Metric lower tear meniscus filament in mm along the projected arc:
    // variance-matched filter W^2 = 0.065^2 + fp^2/6 with gain 0.065/W conserves
    // integrated flux across 2x zoom and drops cleanly to 0 on lid closure.
    if (side < 0.0 && open_eye > 0.0) {
        let mid = weye_arc_point(arc,0.5);
        let arc_height = abs(dot(axis,arc[2]-arc[0]));
        let shift = min(0.035,0.2*arc_height)*sin(41.0*uv.x);
        let d = dot(axis,weye_arc_point(arc,uv.y)-mid)-shift;
        let w_fil = sqrt(0.065*0.065+fp*fp/6.0);
        let line = (0.065/w_fil)*weye_bell(d/w_fil);
        let corners = smoothstep(0.02,0.20,uv.x)*(1.0-smoothstep(0.80,0.98,uv.x));
        let fil_energy = (0.22*weye_incident(key)+0.35*weye_incident(fill))/3.14159265;
        tear = vec4f(tear.rgb+open_eye*corners*line*tear.a*fil_energy,tear.a);
    }
    return tear;
}

// gzPinarYuk / gzPinarIsil. Re-evaluate on the interpolated patch UV.
// Break up the glint pools by perturbing the actual reflection normal.
fn weye_shade_canthus(wet: WEYE_Vertex, uv: vec2f, fp_mm: f32, view: vec3f,
                      key: WEYE_Light, fill: WEYE_Light, ambient: vec3f) -> vec4f {
    let phase = vec2f(59.0*uv.x+5.0*sin(8.0*uv.y),38.0*uv.y+3.0*sin(12.0*uv.x));
    let gain = 1.0-smoothstep(0.07,0.27,fp_mm);
    let pool = weye_bell((uv.y-0.26+0.055*sin(17.0*uv.x))/0.18);
    let ripple = sin(phase);
    let film = pool*mix(0.42,smoothstep(-0.66,0.95,ripple.x+ripple.y),gain);
    var patch_v = wet;
    patch_v.normal = weye_unit(wet.normal+vec3f(0.097*gain*cos(phase),0));
    patch_v.roughness = mix(0.118,0.024,film);
    return weye_shade_wet_vertex(patch_v,view,key,fill,ambient)*smoothstep(0.0,0.12,wet.opacity);
}

fn weye_shade_waterline(wet: WEYE_Vertex, uv: vec2f, side: f32, fp_mm: f32, view: vec3f,
                        key: WEYE_Light, fill: WEYE_Light, ambient: vec3f) -> vec4f {
    // gzSuCizgi. Filter the 17 micron line in shelf mm and transfer the
    // unresolved pore relief into lobe width. Both lamps see the film.
    let w = sqrt(0.017*0.017+fp_mm*fp_mm/6.0);
    let line = (0.017/w)*weye_bell((uv.y-0.085)*2.0*WEYE_LID_MM/w);
    let gain = 1.0-smoothstep(0.08,0.32,fp_mm);
    let film = saturate(line+gain*weye_pore(uv,side));
    var patch_v = wet;
    patch_v.roughness = mix(0.092+0.028*(1.0-gain),0.027,film);
    return weye_shade_wet_vertex(patch_v,view,key,fill,ambient)*smoothstep(0.0,0.24,wet.opacity);
}
