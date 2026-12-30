// Track A, Cook #3. Kac–Rice counts for a stationary Gaussian height
// field (Gardashov, 2011, doi:10.2478/s13533-011-0016-4). The theorem
// determines a first moment. The finite lipid lobe and its transition to
// GGX below are a rendering model. No Poisson or universal tail assumption.
const KRG_PI = 3.141592653589793;

// Angular-frequency moments (m40,m31,m22,m13,m04). Use principal axes
// for extreme aspect ratios to avoid cancellation in the determinants.
// Returns (H4 = E[det(Hessian)^2], Delta4 = det(cov(Hessian)), eta).
fn krg_invariants(m4: array<f32,5>) -> vec3f {
    let a = m4[0];
    let b = m4[1];
    let c = m4[2];
    let d = m4[3];
    let e = m4[4];
    let h4 = a*e - 4.0*b*d + 3.0*c*c;
    if h4 <= 0.0 { return vec3f(0); }
    let delta4 = max(0.0, a*c*e + 2.0*b*c*d - a*d*d - b*b*e - c*c*c);
    let ratio = (delta4 / h4) / sqrt(h4);
    return vec3f(h4, delta4, saturate(27.0*ratio*ratio));
}

// Shape factor for E|det(Hessian)| = sqrt(H4) c(eta). Evaluate once
// per spectrum. The normalized quadratic form has eigenvalues A,-B,-C
// with A=B+C. Condition on the angle of the two negative coordinates.
// Their squared radius is exponential, so twice the negative part has
// conditional mean 4w sqrt(w/(w+A)), w=B cos²(t)+C sin²(t). This real
// integral avoids cancellation in the characteristic-function integral.
fn krg_c(eta: f32) -> f32 {
    if eta <= 0.0 { return 2.0/KRG_PI; }
    if eta >= 1.0 { return 2.0/3.0; }
    // At the separable end the two terms in the smallest w nearly
    // cancel. Keep the positive eigenvalue in its analytic interval.
    let a = clamp(cos(acos(sqrt(eta))/3.0) * inverseSqrt(3.0), 0.5, inverseSqrt(3.0));
    let gap = sqrt(max(0.0, 1.0-3.0*a*a));
    var sum = 0.0;
    for (var i = 0u; i < 32u; i++) {
        let w = 0.5 * (a + gap * cos((f32(i)+0.5)*(KRG_PI/32.0)));
        sum += w * sqrt(w/(w+a));
    }
    return clamp(sum * (4.0/32.0), 2.0/KRG_PI, 2.0/3.0);
}

// Exact Gaussian first-moment reduction. cov_g = (m20,m11,m02).
// With height and position in mm the result is hits/mm² at target slope.
// Density at zero is the calibration for krg_eval_aniso_glint.
fn krg_density(slope: vec2f, cov_g: vec3f, m4: array<f32,5>) -> f32 {
    let det_g = cov_g.x*cov_g.z - cov_g.y*cov_g.y;
    let inv = krg_invariants(m4);
    if cov_g.x <= 0.0 || det_g <= 0.0 || inv.x <= 0.0 { return 0.0; }
    let y = slope.y - slope.x * (cov_g.y/cov_g.x);
    let radius2 = slope.x*slope.x/cov_g.x + y*y*(cov_g.x/det_g);
    let origin = sqrt(inv.x) * krg_c(inv.z) / (2.0*KRG_PI*sqrt(det_g));
    return origin * exp(-0.5*radius2);
}

struct KRG_Lobe {
    ggx: f32,
    slope: vec2f,
    mean: f32,
    weight: f32,
}

// h is unit length in the slope covariance eigenframe. Use OpenPBR
// perceptual roughness r, alpha = r² and var(s_i) = alpha_i²/2.
// footprint_mm is the side of an equal-area square in rest space.
fn krg_lobe(h: vec3f, footprint_mm: f32, rough_uv: vec2f, density: f32) -> KRG_Lobe {
    if h.z <= 0.0 { return KRG_Lobe(0, vec2f(0), 0, 0); }
    let r = saturate(rough_uv);
    let alpha = max(vec2f(0.001), r*r);
    let xy = h.xy / alpha;
    let q = dot(xy,xy) + h.z*h.z;
    let ggx = 1.0 / (KRG_PI * alpha.x * alpha.y * q*q);
    let fp = max(footprint_mm, 0.0);
    // Retire discrete micro-glints before a pixel spans one cell pitch (keeping
    // krg_tent exact on width <= 1.0) and before micro_breakup.wgsl transfers
    // sub-mm pore/furrow slope variance into skin.narrow.alpha. Also taper when
    // rough_uv already carries heavy variance-folded slope broadening.
    let cells_per_px = fp*sqrt(max(density,0.0));
    let fade = (1.0-smoothstep(0.08, 0.30, fp)) *
               (1.0-smoothstep(0.45, 1.00, cells_per_px)) *
               (1.0-smoothstep(0.55, 0.85, max(r.x, r.y)));
    if fade == 0.0 || density <= 0.0 {
        return KRG_Lobe(ggx, vec2f(0), 0, 0);
    }
    let slope = -xy / max(h.z, 1e-8);
    let g = exp(-dot(slope,slope));
    // rho(s)/rho(0) = g, so the expected count is area * density * g.
    // Taper sparse film below one cell/mm² and bound sebum share so E[NDF] == ggx
    // with zero negative clamping or asymmetric clip shift at close-up.
    let expected = fp*fp*density*g;
    let w = 0.35 * smoothstep(0.0, 1.0, density) * fade * inverseSqrt(1.0+expected);
    return KRG_Lobe(ggx, slope, g, w);
}

const KRG_TAU2 = 0.140625; // (lipid width 0.12 / skin width 0.32)^2

// Within a cell, estimate the angular spread from an isotropic Gaussian
// spectrum in the normalized slope frame. For m22=q, m40=m04=3q,
// rho(0)=2q/(pi sqrt(3) sigma²). A box of side w adds 4q w²/12 per
// component. Rescale to unit total variance so GGX keeps its debit.
// The spatial tents below account separately for crossing cell borders.
fn krg_lipid_width2(width_cells: f32) -> f32 {
    let spread = (KRG_PI*sqrt(3.0)/6.0)*width_cells*width_cells;
    return (KRG_TAU2+spread)/(1.0+spread);
}

// A permanent Gaussian-distributed center per material cell. Use open
// interval midpoints so log(u) is finite even for seed zero.
fn krg_filtered_flake(slope: vec2f, seed: u32, tau2: f32) -> f32 {
    var h = vec2u(seed, seed ^ 0x9e3779b9u);
    h = (h ^ (h >> vec2u(16u))) * 0x7feb352du;
    h = (h ^ (h >> vec2u(15u))) * 0x846ca68bu;
    h ^= h >> vec2u(16u);
    let uv = (vec2f(h >> vec2u(9u)) + 0.5) / 8388608.0;
    let angle = (2.0*KRG_PI)*uv.y;
    // Center and kernel variances always sum to one in these units.
    let center = sqrt(-(1.0-tau2)*log(uv.x)) * vec2f(cos(angle),sin(angle));
    let delta = slope-center;
    return exp(-dot(delta,delta)/tau2) / tau2;
}

fn krg_flake(slope: vec2f, seed: u32) -> f32 {
    return krg_filtered_flake(slope,seed,KRG_TAU2);
}

// Returns a replacement NDF in sr^-1. Keep the Smith and Fresnel factors
// outside. By Gaussian convolution E[flake] = exp(-|slope|²). Subtracting
// this mean preserves GGX in expectation without dividing by a rare event.
// For a resolved cell use a stable object-space ID, never a pixel/frame ID.
fn krg_eval_aniso_glint(h_local: vec3f, footprint_mm: f32, rough_uv: vec2f,
                        cell_seed: u32, density_per_mm2: f32) -> f32 {
    let lobe = krg_lobe(h_local, footprint_mm, rough_uv, density_per_mm2);
    if lobe.weight == 0.0 { return lobe.ggx; }
    let width = max(0.0,footprint_mm)*sqrt(density_per_mm2);
    let flake = krg_filtered_flake(lobe.slope,cell_seed,krg_lipid_width2(width));
    return lobe.ggx * (1.0 + lobe.weight * (flake-lobe.mean));
}

// Integral of three adjacent linear tents over a box, |x| <= 1/2,
// width <= 1. Only the central knot can be inside the box.
fn krg_tent(x: f32, width: f32) -> vec3f {
    let overlap = max(0.0, 0.5*width-abs(x));
    let extra = 0.5*overlap*overlap / max(width, 1e-20);
    return vec3f(max(-x,0.0)+extra, 1.0-abs(x)-2.0*extra, max(x,0.0)+extra);
}

// Use this for a continuous material chart. A single cell ID cannot tell
// which neighbors overlap a moving pixel. Integrate their coverage exactly
// for a square footprint, holding h and roughness constant inside the box.
fn krg_eval_aniso_field(h_local: vec3f, footprint_mm: f32, rough_uv: vec2f,
                        rest_mm: vec2f, seed: u32, density_per_mm2: f32) -> f32 {
    let lobe = krg_lobe(h_local, footprint_mm, rough_uv, density_per_mm2);
    if lobe.weight == 0.0 { return lobe.ggx; }
    let frequency = sqrt(density_per_mm2);
    let p = rest_mm * frequency;
    let cell = floor(p + 0.5);
    let width = max(0.0,footprint_mm) * frequency;
    let tau2 = krg_lipid_width2(width);
    let wx = krg_tent(p.x-cell.x, width);
    let wy = krg_tent(p.y-cell.y, width);
    var flake = 0.0;
    for (var j = 0u; j < 3u; j++) {
        if wy[j] == 0.0 { continue; }
        for (var i = 0u; i < 3u; i++) {
            if wx[i] == 0.0 { continue; }
            let id = bitcast<vec2u>(vec2i(cell) + vec2i(i32(i),i32(j)) - 1);
            let key = seed ^ (id.x*0x8da6b343u) ^ (id.y*0xd8163841u);
            flake += wx[i]*wy[j]*krg_filtered_flake(lobe.slope,key,tau2);
        }
    }
    return lobe.ggx * (1.0 + lobe.weight * (flake-lobe.mean));
}
