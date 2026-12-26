// Rotate model-space offsets with the deforming triangle. Orthonormal frames
// keep the hair's arc length independent of the skin's stretch.
fn safely(v:vec3f, fallback:vec3f)->vec3f {
    let d=dot(v,v);
    return select(fallback,v*inverseSqrt(max(d,1e-16)),d>1e-16);
}
fn basis(a:vec3f,b:vec3f,c:vec3f)->mat3x3f {
    let t=safely(b-a,vec3f(1,0,0));
    let axis=select(vec3f(0,1,0),vec3f(0,0,1),abs(t.y)>.9);
    let n=safely(cross(t,c-a),normalize(cross(t,axis)));
    return mat3x3f(t,cross(n,t),n);
}

// Prescribed wind, root to tip. Every step projects onto the rest sphere.
fn follow(parent:vec3f, step:vec3f, deflection:vec3f)->vec3f {
    return parent+length(step)*safely(step+deflection,safely(step,vec3f(0,1,0)));
}

// Length of intersection with a one-pixel box perpendicular to the fiber.
// A subpixel strand needs raster support wider than its physical diameter.
fn coverage(signed_pixels:f32, radius:f32)->f32 {
    let x=abs(signed_pixels);
    return clamp(min(x+.5,radius)-max(x-.5,-radius),0.,1.);
}
fn layer(color:vec3f, opacity:f32)->vec4f {
    let optical=-log(max(.0001,1.-opacity));
    return vec4f(color,1.)*optical;
}
fn over(background:vec3f, sum:vec4f)->vec3f {
    return mix(background,sum.xyz/max(1e-6,sum.w),1.-exp(-sum.w));
}

// Symmetric CDF so the end and start windows of adjacent segments agree.
fn gauss_cdf(x: f32) -> f32 {
    let t = clamp(x, -6.0, 6.0);
    return 0.5 * (1.0 + tanh(t * 0.79788456 * (1.0 + 0.044715 * t * t)));
}

fn coverage_gauss(d_px: f32, r_px: f32, sigma_px: f32) -> f32 {
    if r_px <= 0.45 {
        let s_eff = sqrt(sigma_px * sigma_px + r_px * r_px * (1.0 / 3.0));
        let peak = min(1.0, (2.0 * r_px) / (2.50662827 * s_eff));
        return min(1.0, peak * exp(-0.5 * (d_px * d_px) / max(s_eff * s_eff, 1e-6)));
    }
    return clamp(gauss_cdf((d_px + r_px) / sigma_px) - gauss_cdf((d_px - r_px) / sigma_px), 0.0, 1.0);
}

fn longitudinal_gauss(s_px: f32, len_px: f32, sigma_px: f32) -> f32 {
    return clamp(gauss_cdf((len_px - s_px) / sigma_px) - gauss_cdf(-s_px / sigma_px), 0.0, 1.0);
}

// Variance of the longitudinal scattering angle over a pixel footprint.
fn curvature_var(t_prev: vec3f, t_curr: vec3f, t_next: vec3f, seg_len_cm: f32,
                 wo_world: vec3f, wi_world: vec3f, world_px_cm: f32, sigma_px: f32) -> f32 {
    let dt = (t_next - t_prev) / max(2.0 * seg_len_cm, 0.05);
    let t_prime = dt - t_curr * dot(t_curr, dt);
    let kappa = length(t_prime);
    let n_f = safely(t_prime, vec3f(0.0));
    let so = dot(t_curr, wo_world);
    let si = dot(t_curr, wi_world);
    let cos_o = max(sqrt(max(0.0, 1.0 - so * so)), 0.18);
    let cos_i = max(sqrt(max(0.0, 1.0 - si * si)), 0.18);
    let sigma_s = sigma_px * world_px_cm / cos_o;
    let dtheta_ds = dot(n_f, wo_world) / cos_o + dot(n_f, wi_world) / cos_i;
    return min(sigma_s * sigma_s * kappa * kappa * dtheta_ds * dtheta_ds, 0.35);
}

// Portable pack2x16float layout for finite, nonnegative radiance and opacity.
// The release validator excludes SHADER_FLOAT16_IN_FLOAT32. Match the
// continuum codec's round-to-nearest-even, including subnormal half values.
fn pack_half2(v: vec2f) -> u32 {
    let x = clamp(v, vec2f(0.0), vec2f(65504.0));
    let bits = bitcast<vec2u>(x);
    let rounded = bits + 0xfffu + ((bits >> vec2u(13u)) & vec2u(1u));
    let normal = (rounded - 0x38000000u) >> vec2u(13u);
    let small = vec2u(round(min(x, vec2f(0.00006103515625)) * 16777216.0));
    let h = select(normal, small, x < vec2f(0.00006103515625));
    return h.x | (h.y << 16u);
}

fn unpack_half2(word: u32) -> vec2f {
    let h = vec2u(word & 0xffffu, word >> 16u);
    let normal = bitcast<vec2f>((h << vec2u(13u)) + 0x38000000u);
    return select(normal, vec2f(h) / 16777216.0, h < vec2u(0x400u));
}
