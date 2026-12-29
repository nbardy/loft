//@import "creek_waterfall.wgsl"
// World metres, Y up. Wave stores (height relative to mean, cover, young, air).
struct RiWaterField {
    h: f32, grad: vec2f, hess: vec3f,
    cover: f32, young: f32, air: f32, valid: f32,
}
struct RiPebble3D { albedo: vec3f, n_shaded: vec3f, rough: f32, cover: f32 }

fn ri_bank(xz: vec2f, center: vec2f, radius: vec2f, flow: vec2f) -> f32 {
    let d = xz - center;
    let rho = length(d / max(radius, vec2f(1e-6)));
    let r = min(radius.x, radius.y);
    if (rho >= 1.6 || r <= 0.0) { return 0.0; }
    let along = dot(d, flow) * inverseSqrt(max(dot(d,d) * dot(flow,flow), 1e-12));
    let w = min(0.5*r, clamp(0.32*sqrt(radius.x*radius.y), 0.025, 0.14));
    let t = ((rho - 1.0)*r - 0.48*w) / (0.46*w);
    let collar = exp(-t*t) * smoothstep(0.42, 1.0, rho) * (1.0 - smoothstep(1.25, 1.6, rho));
    // Preserve the 2:1 bank/scour profile without growing boulder berms above 22 mm.
    return min(0.022, 0.14*r) * collar * (0.25 - 0.75*along);
}

// Radius includes the contact penumbra. Apply only to indirect diffuse.
fn ri_contact_ao(xz: vec2f, center: vec2f, radius: vec2f) -> f32 {
    let r = min(radius.x, radius.y);
    if (r <= 0.0) { return 1.0; }
    let decay = min(0.24*r, clamp(0.17*r, 0.012, 0.085));
    let t = max(0.0, 4.0 + (length((xz-center)/radius) - 1.0)*r/decay);
    return 1.0 - 0.52 * exp(-t) * (1.0 - smoothstep(2.0, 4.0, t));
}

// Multiply dry albedo by 1 - 0.58*W once. Feather the air coat across the waterline.
fn ri_wet_shelf(h_above_water: f32, grain: f32, spray: f32, connected: f32) -> vec3f {
    let tide = cw_sat(connected);
    let pore = cw_sat(grain);
    let h_mod = h_above_water + (pore - 0.5) * 0.09;
    let wet = max(cw_sat(spray), tide * (1.0 - smoothstep(0.10, 0.34, h_mod)));
    let coat = tide * smoothstep(-0.005, 0.025, h_above_water) * (1.0 - smoothstep(0.08, 0.22, h_mod));
    return vec3f(wet, coat, 0.06 + 0.06*pore);
}

fn ri_meniscus_slope(dist_into_water: f32, pixel_m: f32) -> f32 {
    let p = max(pixel_m, 1e-6);
    let edges = max(vec2f(0.0), dist_into_water + vec2f(-0.5, 0.5)*p);
    let rim = exp(-edges / 0.002719);
    return 0.002 * (rim.y - rim.x) / p;
}

// Even after warping, jitter + support + displacement <= .24 + .68 + sqrt(3)*.04 < 1.
const RI_FRAMES = array<mat3x3f, 2>(
    mat3x3f(2,-2,1, 1,2,2, -2,-1,2) * (1.0/3.0),
    mat3x3f(-20,20,10, 4,-10,28, 22,20,4) * (1.0/30.0));
fn ri_pebble3d(p_world: vec3f, n_geo: vec3f, foot_m: f32, sediment_mask: f32, sand_albedo: vec3f) -> RiPebble3D {
    let n = n_geo * inverseSqrt(max(dot(n_geo,n_geo), 1e-12));
    let sand = vec4f(sand_albedo, 0.2267); // linear RGB, roughness^4
    let mean = vec4f(0.252, 0.22325, 0.1815, 0.095965);
    var material = sand;
    var cover = 0.0;
    var grad = vec3f(0.0);
    var weight = 1e-16; // epsilon^4, epsilon = 0.1 mm
    // Silt covers the lower 0.6 mm of a clast. Squared height gives a broad
    // fourth-power colour shoulder while the fourth moment still blends relief.
    let silt = 0.0006 * 0.0006;
    var area_sum = silt;
    var pigment = silt * sand;
    var slope = vec3f(0.0);
    for (var layer = 0; layer < 2; layer++) {
        let s = select(0.140, 0.054, layer == 1);
        let resolved = 1.0 - smoothstep(0.25, 0.50, foot_m/s);
        // Cell averages of remaining sand coverage and half the tangent slope variance.
        let area = (1.0 - cover) * select(0.38065, 0.25169, layer == 1);
        let variance = select(0.002655, 0.001401, layer == 1);
        material += area * (mean - sand) + vec4f(0,0,0,variance);
        cover += area;
        if (resolved <= 0.0) { continue; }
        let q = RI_FRAMES[layer];
        let x = q*p_world/s + vec3f(7.31, -1.42, 4.93)*f32(layer);
        var local_slope = vec3f(0.0);
        for (var i = 0; i < 8; i++) {
            let node = vec3i(floor(x)) + vec3i(i & 1, (i >> 1u) & 1, i >> 2u);
            let key = bitcast<vec3u>(node) * vec3u(0x8da6b343u, 0xd8163841u, 0xcb1ab31fu);
            var h = key.x ^ key.y ^ key.z ^ 0x9e3779b9u;
            h = (h ^ (h >> 16u))*0x7feb352du;
            h = (h ^ (h >> 15u))*0x846ca68bu;
            h ^= h >> 16u;
            let seed = unpack4x8unorm(h).xyz;
            let d = x - vec3f(node) - (0.48*seed - 0.24);
            let radius = 0.38 + 0.30*f32((h >> 24u) & 63u)/63.0;
            if (dot(d,d) >= (radius+0.07)*(radius+0.07)) { continue; }
            // Three oblique waves with independent per-stone phases, in cell units.
            let phase = CW_TAU * (d.yzx + 0.53*d.zxy + seed.zxy);
            let v = d + 0.04*sin(phase);
            let u = 1.0 - dot(v,v)/(radius*radius);
            if (u <= 0.0) { continue; }
            let lens = 0.10*s*radius*u*u;
            let face = lens*lens;
            let mineral = select(vec4f(0.140,0.143,0.142,0.14776), vec4f(0.372,0.318,0.242,0.05308), h >= 0xc0000000u);
            let stone = select(vec4f(0.248,0.216,0.171,0.09151), mineral, h >= 0x80000000u);
            area_sum += face;
            pigment += face*stone;
            weight += face*face;
            // Apply the warp's transposed Jacobian before rotating back to world space.
            let dv = (0.04*CW_TAU)*cos(phase)*v;
            local_slope -= face*lens * (0.40*u/radius) * (v + dv.zxy + 0.53*dv.yzx);
        }
        slope += transpose(q)*local_slope;
        material = mix(material, pigment/area_sum, resolved);
        cover = mix(cover, 1.0 - silt/area_sum, resolved);
        let root = sqrt(sqrt(weight)); // H + epsilon is at least 0.1 mm.
        grad = mix(grad, slope/(root*root*root), resolved);
    }
    let mask = cw_sat(sediment_mask);
    let m = mix(sand, material, mask);
    let bumped = n - mask * (grad - n*dot(n,grad));
    return RiPebble3D(m.rgb, bumped * inverseSqrt(max(dot(bumped,bumped), 1e-12)), sqrt(sqrt(m.w)), mask*cover);
}

// origin is sample (0,0). Mesh nodes use even Wave indices, mean_y is local at xz.
fn ri_level(w_tex: texture_2d<f32>, xz: vec2f, origin: vec2f, pitch: f32, mean_y: f32) -> f32 {
    let last = (vec2i(textureDimensions(w_tex)) - 1) / 2;
    let cell = clamp((xz-origin)/max(2.0*pitch, 1e-6), vec2f(0), vec2f(last));
    let a = vec2i(cell);
    let b = min(a+1, last);
    let f = fract(cell);
    let side = select(vec2i(a.x,b.y), vec2i(b.x,a.y), f.x >= f.y);
    return mean_y + (1.0-max(f.x,f.y))*textureLoad(w_tex, 2*a, 0).r
        + abs(f.x-f.y)*textureLoad(w_tex, 2*side, 0).r + min(f.x,f.y)*textureLoad(w_tex, 2*b, 0).r;
}

fn ri_cubic(t: f32) -> mat3x4f {
    let a = 1.0-t;
    return mat3x4f(vec4f(a*a*a, 4.0-6.0*t*t+3.0*t*t*t, 4.0-6.0*a*a+3.0*a*a*a, t*t*t)/6.0,
                   vec4f(-a*a, t*(3.0*t-4.0), a*(4.0-3.0*a), t*t)*0.5,
                   vec4f(a, 3.0*t-2.0, 1.0-3.0*t, t));
}

fn ri_eval_field(w_tex: texture_2d<f32>, xz: vec2f, origin: vec2f, pitch: f32, mean_y: f32, mean_grad_z: f32) -> RiWaterField {
    let last = vec2i(textureDimensions(w_tex))-1;
    let uv = (xz-origin)/max(pitch, 1e-6);
    let valid = pitch > 0.0 && all(uv >= vec2f(1)) && all(uv <= vec2f(last-1));
    let base = vec2i(floor(uv))-1;
    let x = ri_cubic(fract(uv.x));
    let z = ri_cubic(fract(uv.y));
    var value = vec4f(0);
    var g = vec2f(0);
    var h = vec3f(0);
    for (var j = 0; j < 4; j++) {
        for (var i = 0; i < 4; i++) {
            let tap = textureLoad(w_tex, clamp(base + vec2i(i,j), vec2i(0), last), 0);
            value += tap * (x[0][i]*z[0][j]);
            g += tap.r * vec2f(x[1][i]*z[0][j], x[0][i]*z[1][j]);
            h += tap.r * vec3f(x[2][i]*z[0][j], x[1][i]*z[1][j], x[0][i]*z[2][j]);
        }
    }
    let inv = 1.0/max(pitch, 1e-6);
    let foam = saturate(value.gba);
    return RiWaterField(mean_y + value.x, g*inv + vec2f(0,mean_grad_z), h*inv*inv,
                        foam.x, foam.y, foam.z, select(0.0, 1.0, valid));
}

// Scalar gain on visible direct light. The site owns occlusion, transmission and receiver cosine.
fn ri_caustic(w_tex: texture_2d<f32>, bed_p: vec3f, n_bed: vec3f, l_sun: vec3f,
              origin: vec2f, pitch: f32, mean_y: f32, mean_grad_z: f32, foot_m: f32) -> f32 {
    let l = l_sun * inverseSqrt(max(dot(l_sun,l_sun), 1e-12));
    if (l.y <= 0.0) { return 0.0; }
    let bed = ri_eval_field(w_tex, bed_p.xz, origin, pitch, mean_y, mean_grad_z);
    // A missing refracted path leaves the site's direct light at unit gain.
    if (bed.valid == 0.0 || bed.h <= bed_p.y) { return 1.0; }
    let eta = CW_ETA_AIR_TO_WATER;
    let flat = refract(-l, vec3f(0,1,0), eta);
    var delta = (bed.h-bed_p.y) * flat.xz / flat.y;
    let identity = mat2x2f(1,0,0,1);
    for (var pass_id = 0; pass_id < 2; pass_id++) {
        let w = ri_eval_field(w_tex, bed_p.xz + delta, origin, pitch, mean_y + mean_grad_z*delta.y, mean_grad_z);
        let h = w.h - bed_p.y;
        let inv = inverseSqrt(1.0 + dot(w.grad,w.grad));
        let n = vec3f(-w.grad.x, 1, -w.grad.y) * inv;
        let c = dot(l,n);
        let b = sqrt(1.0 - eta*eta*(1.0-c*c));
        let t = -eta*l + (eta*c-b)*n;
        if (w.valid == 0.0 || h <= 0.0 || c <= 0.0 || t.y >= -1e-4) { return 1.0; }
        let d = t.xz / -t.y;
        let residual = delta + h*d;
        var jac = identity;
        for (var i = 0; i < 2; i++) {
            let u = vec3f(-w.hess[i], 0, -w.hess[i+1]);
            let dn = (u - n*dot(n,u))*inv;
            let dt = (eta-eta*eta*c/b)*dot(l,dn)*n + (eta*c-b)*dn;
            // Entry height changes with q even on a constant creek grade.
            jac[i] += d*w.grad[i] + h*(dt.xz + d*dt.y)/(-t.y);
        }
        let det = determinant(jac);
        if (pass_id == 1) {
            let face = smoothstep(-0.02, 0.08, -dot(n_bed,t));
            let s2 = 0.013 + 0.0096*h*h;
            let k = min(4.0, sqrt((1.0+s2)/(det*det+s2)));
            let eps = max(0.006, 0.5*foot_m);
            let trust = (1.0-smoothstep(eps, 3.0*eps, length(residual))) * smoothstep(0.0, 0.12, det) * face;
            return mix(1.0, k, trust * (1.0-smoothstep(0.015, 0.05, foot_m)));
        }
        var rhs = residual;
        if (abs(det) < 0.08) {
            rhs = transpose(jac)*rhs;
            jac = transpose(jac)*jac + 0.01*identity;
        }
        let step_q = mat2x2f(jac[1].y,-jac[0].y,-jac[1].x,jac[0].x)*rhs / determinant(jac);
        delta -= step_q * min(1.0, 0.12/max(length(step_q), 1e-6));
    }
    return 1.0;
}

fn ri_fall_pos(lip_p: vec3f, lip_vel: vec3f, tau: f32) -> vec3f {
    return lip_p + lip_vel*tau - vec3f(0, 0.5*CW_G*tau*tau, 0);
}
fn ri_fall_tau(drop_y: f32, v_down: f32) -> f32 {
    let d = max(0.0, drop_y);
    return 2.0*d / max(sqrt(v_down*v_down + 2.0*CW_G*d) + v_down, 1e-8);
}
fn ri_dimple(r: f32, width: f32, amplitude: f32) -> vec2f {
    let u = r/(width*width);
    let x = r*u;
    return amplitude*exp(-x)*vec2f(1.0-x, (x-2.0)*2.0*u);
}
fn ri_impact_ring(r: f32, age: f32, r_drop: f32, v_impact: f32, air: f32, cover: f32) -> vec2f {
    if (age <= 0.0 || age >= 0.73 || r_drop <= 0.0 || v_impact <= 0.0 || r < 0.0) { return vec2f(0); }
    let power = min(5.3, pow(r_drop/0.002, 3.0)*v_impact/3.0);
    let amp = power*exp(-2.87*air-1.32*cover)*(1.0-smoothstep(0.4672, 0.73, age));
    if (amp < 0.032) { return vec2f(0); }
    let rc = sqrt(sqrt(0.126*r_drop*r_drop*r_drop*v_impact*v_impact/CW_G));
    let s = age * sqrt((CW_G + CW_TENSION_OVER_RHO/(rc*rc))/rc);
    var event = vec2f(0);
    var scale = 0.51*amp;
    if (s < 3.78 && r < 3.8*rc) {
        let a = (s-0.69)/0.49;
        let b = (s-2.04)/0.56;
        let cavity = exp(-a*a)*smoothstep(0.0, 0.219, s);
        let jet = exp(-b*b);
        event = rc*cw_sat(amp)*(ri_dimple(r, 0.96*rc, -0.431*cavity) + ri_dimple(r, 0.53*rc, 0.896*jet));
        scale *= 1.0 - 0.81*cavity - 0.23*jet;
    }
    let lo = min(0.245, 0.014+0.386*age);
    let hi = min(0.287, 0.025+0.429*age);
    if (r >= hi) { return event; }
    let f = cw_sat((r-lo)/(hi-lo));
    let dm = -6.0*f*(1.0-f)/(hi-lo);
    // At 5 cm pitch k >= 63 vanishes. kr <= 16.359, so the first angular alias is 2 J40.
    var ring = vec2f(0);
    for (var i = 0; i < 10; i++) {
        let k = 6.0*(f32(i)+0.5);
        let omega = sqrt(k*(CW_G + CW_TENSION_OVER_RHO*k*k));
        let decay = exp(-k*k*(0.5*0.0034*0.0034 + 2.0*CW_VISCOSITY*age));
        var radial = vec2f(0);
        for (var m = 0; m < 10; m++) {
            let c = k*cos((f32(m)+0.5)*CW_PI/20.0);
            radial += vec2f(cos(c*r), -c*sin(c*r));
        }
        let band = 1.0 - smoothstep(0.60*CW_PI, CW_PI, 0.05*k);
        ring -= 9.6e-9 * k*k*decay*sin(omega*age)/omega * band*radial;
    }
    return event + scale*((1.0-smoothstep(lo, hi, r))*ring + vec2f(0, dm*ring.x));
}
