//@import "../materials/river_interface.wgsl"
struct SrCam {
    eye: vec3f, fwd: vec3f, right: vec3f, up: vec3f,
    tan_half_fov: f32, aspect: f32, near_z: f32, far_z: f32,
}

fn sr_project(cam: SrCam, p: vec3f) -> vec3f {
    let v = p-cam.eye;
    let z = dot(v,cam.fwd);
    let xy = vec2f(dot(v,cam.right)/cam.aspect, -dot(v,cam.up));
    return vec3f(0.5 + 0.5*xy/max(z*cam.tan_half_fov, 1e-8), z);
}

// Radial range belongs to the texel's center ray, even during subpixel refinement.
fn sr_solid(img: texture_2d<f32>, cam: SrCam, res: vec2f, px: vec2i, water_y: f32) -> vec4f {
    if (any(px < vec2i(0)) || any(vec2f(px) >= res)) { return vec4f(0); }
    let raw = textureLoad(img, px, 0);
    let ndc = (2.0*(vec2f(px)+0.5)/res - 1.0) * cam.tan_half_fov;
    let ray = cam.fwd + cam.right*(ndc.x*cam.aspect) - cam.up*ndc.y;
    let z = raw.a * inverseSqrt(max(dot(ray,ray), 1e-12));
    if (z <= 0.0 || z < cam.near_z || z > cam.far_z || cam.eye.y + z*ray.y <= water_y) { return vec4f(0); }
    return vec4f(abs(raw.rgb), z);
}

fn sr_ssr_hit(opaque_tex: texture_2d<f32>, cam: SrCam, res: vec2f, p_water: vec3f,
              dir_refl: vec3f, max_dist: f32, water_y: f32) -> vec4f {
    if (dot(dir_refl,dir_refl) < 1e-12 || any(res <= vec2f(0))) { return vec4f(0); }
    let dir = dir_refl * inverseSqrt(max(dot(dir_refl,dir_refl), 1e-12));
    let eye_ray = p_water - cam.eye;
    let bisector = dir - eye_ray * inverseSqrt(max(dot(eye_ray,eye_ray), 1e-12));
    let pixel = 2.0*cam.tan_half_fov/res.y;
    let p = pixel * dot(eye_ray,cam.fwd);
    let origin = p_water + max(0.003, 0.45*p)*bisector*inverseSqrt(max(dot(bisector,bisector), 1e-12));
    let a = sr_project(cam, origin);
    if (a.z <= cam.near_z || a.z >= cam.far_z || any(a.xy < vec2f(0)) || any(a.xy >= vec2f(1))) { return vec4f(0); }
    let dz = dot(dir,cam.fwd);
    var dist = max_dist;
    if (dz < 0.0) { dist = min(dist, (cam.near_z-a.z)/dz); }
    if (dz > 0.0) { dist = min(dist, (cam.far_z-a.z)/dz); }
    if (dir.y < 0.0) { dist = min(dist, (water_y-origin.y)/dir.y); }
    let bias = max(0.025, 2.0*p);
    if (dist <= bias) { return vec4f(0); }
    let b = sr_project(cam, origin + dist*dir);
    let duv = b.xy - a.xy;
    let bound = select(a.xy, 1.0-a.xy, duv > vec2f(0)) / max(abs(duv), vec2f(1e-10));
    // Keep the twelfth probe inside the half-open viewport when a clipped UV would be 1.
    let limit = min(1.0, 0.999999*min(bound.x,bound.y));
    // (screen fraction, signed view-depth error). Empty sky is open until a solid crossing.
    var front = vec2f(0, -1e10);
    var back = vec2f(0);
    for (var i = 1; i <= 16; i++) {
        var u = 0.5*(front.x+back.x);
        if (i <= 12) { u = limit*pow(f32(i)/12.0, 1.65); }
        if (i == 16 && front.y > -1e10 && back.y-front.y > 1e-6) {
            u = mix(front.x, back.x, saturate(-front.y/(back.y-front.y)));
        }
        let uv = a.xy + u*duv;
        if (any(uv < vec2f(0)) || any(uv >= vec2f(1))) { return vec4f(0); }
        let z = 1.0/mix(1.0/a.z, 1.0/b.z, u);
        let solid = sr_solid(opaque_tex, cam, res, vec2i(uv*res), water_y);
        let err = select(-1e10, z-solid.w, solid.w > 0.0);
        if (err >= 0.0) {
            back = vec2f(u,err);
            i = max(i,12); // Refine the first bracket with three midpoints and one secant.
        } else {
            if (i == 12) { return vec4f(0); }
            front = vec2f(u,err);
        }
    }
    let hit = select(back, front, -front.y < back.y);
    let z = 1.0/mix(1.0/a.z, 1.0/b.z, hit.x);
    let t_hit = dist*hit.x*z/b.z;
    let tau = clamp(0.06 + 0.035*t_hit, 0.06, 0.55);
    if (t_hit <= bias || origin.y+t_hit*dir.y <= water_y || abs(hit.y) >= tau) { return vec4f(0); }
    let px = (a.xy + hit.x*duv)*res;
    let base = floor(px-0.5);
    // Ray uncertainty grows with travel. Neighbouring texels still have to
    // describe the same surface, even when the ray allows half a metre of slack.
    let band = min(tau, 0.04 + 3.0*pixel*z);
    var sum = vec4f(0);
    var support = 0.0;
    for (var i = 0; i < 4; i++) {
        let coord = base + vec2f(f32(i & 1), f32(i >> 1u));
        let tap = sr_solid(opaque_tex, cam, res, vec2i(coord), water_y);
        if (tap.w <= 0.0) { continue; }
        let w = 1.0 - abs(coord + 0.5 - px);
        let agree = 1.0 - smoothstep(0.25*band, band, abs(tap.w - (z-hit.y)));
        support += agree;
        sum += w.x*w.y*agree*vec4f(tap.rgb, 1.0);
    }
    let border = min(px, res-px);
    let edge = smoothstep(0.0, 48.0, min(border.x,border.y));
    let reach = smoothstep(bias, 2.0*bias, t_hit) * (1.0 - smoothstep(0.65*max_dist, max_dist, t_hit));
    let fit = 1.0 - smoothstep(0.35*tau, tau, abs(hit.y));
    // A lone texel can have unit bilinear weight at its centre. Fade it to
    // the analytic reflection unless a second tap corroborates its depth.
    let confidence = edge * reach * fit * smoothstep(1.0, 2.0, support) * smoothstep(0.25, 1.0, sum.w);
    return vec4f(sum.rgb/max(sum.w, 1e-8), saturate(confidence));
}

// The lip spans world X. Eliminate travel from YZ, then test both roots against the finite strip.
fn sr_fall_reflect_hit(p_water: vec3f, dir_refl: vec3f, lip_center: vec3f, lip_width: f32,
                       lip_vel: vec3f, drop_height: f32) -> vec4f {
    let dir = dir_refl * inverseSqrt(max(dot(dir_refl,dir_refl), 1e-12));
    let d = lip_center - p_water;
    let a = -0.5*CW_G*dir.z;
    let b = lip_vel.y*dir.z - lip_vel.z*dir.y;
    let c = d.y*dir.z - d.z*dir.y;
    let disc = b*b - 4.0*a*c;
    if (disc < 0.0 || lip_width <= 0.0 || drop_height <= 0.0) { return vec4f(0); }
    let q = -0.5*(b + select(-sqrt(disc), sqrt(disc), b >= 0.0));
    var roots = vec2f(-1);
    if (abs(a) > 1e-8) { roots.x = q/a; }
    if (abs(q) > 1e-8) { roots.y = c/q; }
    let end = ri_fall_tau(drop_height, -lip_vel.y);
    var hit = vec4f(0);
    for (var i = 0; i < 2; i++) {
        let tau = roots[i];
        if (tau < 0.0 || tau > end) { continue; }
        let sheet = ri_fall_pos(d, lip_vel, tau);
        let t = dot(sheet.yz,dir.yz) / max(dot(dir.yz,dir.yz), 1e-12);
        let u = 0.5 + (t*dir.x - sheet.x)/lip_width;
        if (t > 0.0 && u >= 0.0 && u <= 1.0 && (hit.w == 0.0 || t < hit.z)) { hit = vec4f(u,tau,t,1); }
    }
    return hit;
}

fn sr_fresnel_water(cos_theta: f32) -> f32 {
    return cw_fresnel(cos_theta);
}

// Signed apparent Y relative to a flat water plane at zero. Keep physical Y for shading.
fn sr_apparent_lift_y(eye_y: f32, bed_y: f32, horiz_r: f32) -> f32 {
    if (bed_y >= 0.0 || eye_y <= 0.0) { return bed_y; }
    let eta = CW_ETA_AIR_TO_WATER;
    let r = max(horiz_r, 0.0);
    let h2 = eye_y*eye_y;
    var air = max(0.0, r + 1.1347*bed_y);
    for (var i = 0; i < 4; i++) {
        let d = sqrt(h2 + (1.0-eta*eta)*air*air);
        let residual = air - bed_y*eta*air/d - r;
        air = clamp(air - residual/(1.0 - bed_y*eta*h2/(d*d*d)), 0.0, r);
    }
    return bed_y*eta*eye_y/sqrt(h2 + (1.0-eta*eta)*air*air);
}

fn sr_aa(c: vec3f, w: vec3f, e: vec3f, n: vec3f, s: vec3f, range_c: f32,
         range_nb: vec4f, med_c: f32, med_nb: vec4f) -> vec3f {
    let center = abs(c);
    if (range_c <= 0.0) { return center; }
    let tol = max(0.015, 0.025*range_c);
    let ok = select(vec4f(0), vec4f(1), med_nb == vec4f(med_c)) * step(vec4f(1e-6), range_nb);
    let valid = ok * (1.0-smoothstep(vec4f(0.35*tol), vec4f(tol), abs(range_nb-range_c)));
    let luma = vec3f(0.2126, 0.7152, 0.0722);
    let y = dot(center,luma);
    let diff = valid*(vec4f(dot(abs(w),luma), dot(abs(e),luma), dot(abs(n),luma), dot(abs(s),luma))-y);
    let axis = 0.02 + y*0.05 + abs(diff.xz-diff.yw);
    let k = valid / axis.xxyy;
    let total = dot(k,vec4f(1));
    if (total <= 0.0) { return center; }
    let avg = (k.x*abs(w) + k.y*abs(e) + k.z*abs(n) + k.w*abs(s))/total;
    let contrast = abs(dot(avg,luma)-y)/(0.04+y+dot(avg,luma));
    return mix(center, avg, 0.35*smoothstep(0.06, 0.32, contrast)*saturate(dot(valid,vec4f(0.5))));
}
