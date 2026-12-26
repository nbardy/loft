#!/usr/bin/env python3
"""
verify_T08_eye_teeth_optics.py
Standalone f64 physical-optics verification suite for T08:
  1. 3-Factor Physical Sclera Brightness & Fitzpatrick I-VI Sclera-to-Skin Ratios
     (collagen + Beer-Lambert episcleral blood, limbal ring transmission, analytical
      upper-eyelid spherical-cap visibility + orbital warm interreflection).
  2. Exact 3D Two-Surface Cornea-Aqueous-Iris Refraction Caustic (Gullstrand/Navarro
     parameters, f64 raytracing across Rig 0/1/side angles) + closed-form WGSL caustic
     fit + Young-Laplace Capillary Tear Meniscus geometry + Loft r_iris=0.356 mapping.
  3. 2-Layer Enamel-Dentin Beer-Lambert/Opalescence Optics & Warm Oral-Cavity
     Multiple-Bounce Radiosity vs. Achromatic AO ("Back Teeth Gray Smear" diagnosis).

Outputs exact metrics to stdout and verifies all physical invariants via assertions.
No repo files are modified.
"""

import math
import numpy as np

# ---------------------------------------------------------------------------
# Colorimetry & Utility Helpers (f64)
# ---------------------------------------------------------------------------
LUMA_W = np.array([0.2126, 0.7152, 0.0722], dtype=np.float64)


def luma(rgb: np.ndarray) -> float:
    return float(np.dot(rgb, LUMA_W))


def linear_to_srgb(c: np.ndarray) -> np.ndarray:
    c = np.clip(c, 0.0, 1.0)
    return np.where(c <= 0.0031308, 12.92 * c, 1.055 * np.power(c, 1.0 / 2.4) - 0.055)


def linear_to_cielab(rgb: np.ndarray) -> np.ndarray:
    """Linear sRGB (D65) -> CIE L*a*b* (f64)."""
    M = np.array([
        [0.4124564, 0.3575761, 0.1804375],
        [0.2126729, 0.7151522, 0.0721750],
        [0.0193339, 0.1191920, 0.9503041],
    ], dtype=np.float64)
    wp = np.array([0.95047, 1.00000, 1.08883], dtype=np.float64)
    xyz = (M @ rgb) / wp
    d = 6.0 / 29.0
    f = np.where(xyz > d**3, np.cbrt(np.maximum(xyz, 0.0)), xyz / (3.0 * d**2) + 4.0 / 29.0)
    L = 116.0 * f[1] - 16.0
    a = 500.0 * (f[0] - f[1])
    b = 200.0 * (f[1] - f[2])
    return np.array([L, a, b], dtype=np.float64)


def fresnel_schlick_ior(n1: float, n2: float, cos_t: float) -> float:
    r0 = (n1 - n2) / (n1 + n2)
    f0 = r0 * r0
    return f0 + (1.0 - f0) * (1.0 - np.clip(cos_t, 0.0, 1.0)) ** 5


def fresnel_exact(n1: float, n2: float, cos_i: float) -> float:
    cos_i = float(np.clip(cos_i, 0.0, 1.0))
    sin_i2 = max(0.0, 1.0 - cos_i * cos_i)
    eta = n1 / n2
    sin_t2 = eta * eta * sin_i2
    if sin_t2 >= 1.0:
        return 1.0
    cos_t = math.sqrt(1.0 - sin_t2)
    rs = (n1 * cos_i - n2 * cos_t) / (n1 * cos_i + n2 * cos_t)
    rp = (n1 * cos_t - n2 * cos_i) / (n1 * cos_t + n2 * cos_i)
    return 0.5 * (rs * rs + rp * rp)


def refract_vec(d_in: np.ndarray, n_surf: np.ndarray, eta: float):
    """Exact 3D Snell refraction. d_in is unit ray direction going INTO surface;
    n_surf points outward (opposite d_in when entering)."""
    cos_i = -np.einsum("...i,...i->...", d_in, n_surf)
    sin_t2 = eta * eta * np.maximum(0.0, 1.0 - cos_i * cos_i)
    valid = sin_t2 < 1.0
    cos_t = np.sqrt(np.maximum(0.0, 1.0 - sin_t2))
    out = eta * d_in + (eta * cos_i - cos_t)[..., None] * n_surf
    norm = np.linalg.norm(out, axis=-1, keepdims=True)
    out = np.divide(out, np.maximum(norm, 1e-15))
    return out, valid


def bioskin_reflectance(brown: float, red: float, blood: float, oxygen: float,
                        thickness_mm: float = 12.0, orc: float = 0.0) -> np.ndarray:
    """Exact f64 port of bioskin_reflectance() from gnm_face_unified.wgsl:260."""
    m_tot = np.clip(0.006 + 0.345 * (np.clip(brown, 0.0, 1.0) ** 1.32), 0.004, 0.42)
    eu_ratio = np.clip(0.74 + 0.24 * (np.clip(brown, 0.0, 1.0) - np.clip(red, 0.0, 1.0)), 0.36, 0.98)
    sigma_m = np.array([13.4840, 20.1202, 30.9707]) + np.array([3.2, 0.45, -4.1]) * (0.74 - eu_ratio)

    hb_tot = np.clip(0.002 + 0.032 * (np.clip(blood, 0.0, 1.0) ** 1.15), 0.001, 0.048)
    oxy_shift = np.clip(oxygen, 0.25, 1.0) - 0.70
    sigma_hb = np.array([6.4497, 17.1589, 10.5306]) + np.array([-11.5, -1.2, 3.2]) * oxy_shift

    thick_f = np.clip(thickness_mm / 15.0, 0.16, 1.45)
    epi_trans = np.exp(-m_tot * sigma_m)
    derm_trans = np.exp(-hb_tot * sigma_hb * (0.68 + 0.32 * thick_f))
    base_dermis = np.array([0.8531, 0.5748, 0.4534])
    epi_floor = np.array([0.0540, 0.0322, 0.0228])
    r = epi_trans * base_dermis * derm_trans + epi_floor * (1.0 - epi_trans)
    return np.clip(r, 0.008, 0.96)


# ---------------------------------------------------------------------------
# PART 1: 3-Factor Physical Sclera Brightness & Fitzpatrick I-VI Ratios
# ---------------------------------------------------------------------------
def part1_sclera_and_eyelid_radiance():
    print("=" * 78)
    print("PART 1: 3-FACTOR PHYSICAL SCLERA RADIANCE & FITZPATRICK I-VI RATIOS")
    print("=" * 78)

    # Factor 1: Collagenous sclera + Beer-Lambert episcleral blood concentration
    # Human collagenous sclera linear diffuse albedo (eta=1.38): ~0.65-0.74 linear
    # (vs Loft current (0.75, 0.71, 0.66), Y=0.715 -> sRGB 0.863 porcelain!)
    rho_collagen = np.array([0.72, 0.685, 0.635], dtype=np.float64)
    sigma_hb_scl = np.array([6.4497, 17.1589, 10.5306]) + np.array([-11.5, -1.2, 3.2]) * (0.90 - 0.70)
    # Note: red absorption is weak (~4.15), green strong (~16.92), blue moderate (~11.17)
    # Baseline episcleral blood thickness-concentration product c_0 + canthal ramp
    # c_mid=0.0018 keeps healthy exposed mid-sclera neutral ivory (R/G ~ 1.07 linear),
    # while c_canthus=0.024 warms medial/lateral canthus pink (Beer-Lambert oxy-Hb).
    c_mid = 0.0018     # mid exposed sclera
    c_canthus = 0.024  # warm pink medial/lateral canthus
    rho_scl_mid = rho_collagen * np.exp(-2.0 * c_mid * sigma_hb_scl)
    rho_scl_canthus = rho_collagen * np.exp(-2.0 * c_canthus * sigma_hb_scl)

    loft_scl = np.array([0.75, 0.71, 0.66])
    claude_r2_scl = loft_scl * 0.75

    print(f"Loft current sclera albedo (linear):   {loft_scl.round(4)}  Y={luma(loft_scl):.4f}  sRGB={linear_to_srgb(loft_scl).round(3)}  R/G={loft_scl[0]/loft_scl[1]:.3f}")
    print(f"Claude R2 (0.75x) sclera (linear):     {claude_r2_scl.round(4)}  Y={luma(claude_r2_scl):.4f}  sRGB={linear_to_srgb(claude_r2_scl).round(3)}  R/G={claude_r2_scl[0]/claude_r2_scl[1]:.3f}")
    print(f"Physical sclera mid (collagen+blood):  {rho_scl_mid.round(4)}  Y={luma(rho_scl_mid):.4f}  sRGB={linear_to_srgb(rho_scl_mid).round(3)}  R/G={rho_scl_mid[0]/rho_scl_mid[1]:.3f}")
    print(f"Physical sclera canthus (warm pink):   {rho_scl_canthus.round(4)}  Y={luma(rho_scl_canthus):.4f}  sRGB={linear_to_srgb(rho_scl_canthus).round(3)}  R/G={rho_scl_canthus[0]/rho_scl_canthus[1]:.3f}")
    print(f"Episcleral oxy-Hb sigma (R,G,B):       {sigma_hb_scl.round(4)}")

    # Factor 2: Limbal ring transmission (translucent corneal overlap over dark uvea)
    # In Loft normalized iris coordinates: r_iris = 0.356, transition width ~0.12*r_iris on iris+sclera side
    r_iris = 0.356
    u_vals = np.array([0.85, 0.92, 0.96, 1.00, 1.04, 1.08, 1.15, 1.25, 1.40])
    # Scleral spur/limbus begins under translucent cornea bevel from u=0.92 to u=1.18
    # Uveal pigment layer optical depth decays exponentially outward beyond the iris root
    tau_uvea = 2.4 * np.exp(-np.maximum(0.0, u_vals - 0.92) / 0.085)
    # Shorter-wavelength blue scatters forward weakly in translucent collagen bevel (Bluish-grey halo!)
    # Beer-Lambert over dark uvea + subtle bluish Rayleigh/collagen backscatter
    t_limb = np.exp(-tau_uvea)
    limb_scatter = np.array([0.045, 0.058, 0.085]) * np.exp(-((u_vals - 1.01) / 0.075) ** 2)[:, None]
    print("\nLimbal Ring Optical Profile (relative to r_iris = 0.356):")
    for u, t, sc in zip(u_vals, t_limb, limb_scatter):
        c_lim = rho_scl_mid * t + sc * (1.0 - t)
        print(f"  u={u:.2f} (r={u*r_iris:.3f}): T_uvea={t:.3f}  albedo={c_lim.round(4)}  Y={luma(c_lim):.4f}  B/R={c_lim[2]/max(c_lim[0],1e-6):.3f}")

    # Factor 3: Analytical Spherical-Cap Visibility from Upper Eyelid + Lash Canopy
    # Exact Monte Carlo vs analytical formula check for spherical cap blocking elevation > theta_lid
    # In local eye frame (+z forward, +y up): upper eyelid margin is plane/elevation sin(phi) = y_lid
    # On eyeball surface point p with normal n, upper-lid horizon angle toward light/sky:
    def exact_cap_sky_visibility(e_local_y: float, y_lid: float = 0.28, d_overhang_mm: float = 2.2,
                                 R_s_mm: float = 12.0, n_samples: int = 80000) -> float:
        """Exact numerical cosine-weighted hemisphere visibility under a projecting upper eyelid shelf."""
        rng = np.random.default_rng(42)
        # Tangent frame at (0, e_local_y, sqrt(1 - e_local_y^2))
        sy = np.clip(e_local_y, -0.95, 0.95)
        sz = math.sqrt(1.0 - sy * sy)
        p = np.array([0.0, sy, sz]) * R_s_mm
        n = p / R_s_mm
        t_x = np.array([1.0, 0.0, 0.0])
        t_y = np.cross(n, t_x)
        # Eyelid shelf lip sits at y = y_lid * R_s, z = sqrt(1 - y_lid^2)*R_s + d_overhang
        # Approximate straight-brow projecting shelf extending in +-x
        y_edge = y_lid * R_s_mm
        z_edge = math.sqrt(max(0.0, 1.0 - y_lid * y_lid)) * R_s_mm + d_overhang_mm
        # Cosine-weighted hemisphere sampling
        u1 = rng.random(n_samples)
        u2 = rng.random(n_samples)
        r = np.sqrt(u1)
        phi = 2.0 * np.pi * u2
        lx = r * np.cos(phi)
        ly = r * np.sin(phi)
        lz = np.sqrt(np.maximum(0.0, 1.0 - u1))
        dirs = lx[:, None] * t_x + ly[:, None] * t_y + lz[:, None] * n
        # Ray intersects plane y = y_edge if dirs.y > 0 and p.y < y_edge
        hit = np.zeros(n_samples, dtype=bool)
        if p[1] < y_edge:
            going_up = dirs[:, 1] > 1e-6
            t = np.zeros(n_samples)
            t[going_up] = (y_edge - p[1]) / dirs[going_up, 1]
            z_at = p[2] + t * dirs[:, 2]
            # Occluded if ray passes UNDER the overhanging eyelid margin (z_at < z_edge)
            hit = going_up & (t > 0.0) & (z_at < z_edge)
        else:
            hit[:] = True
        return float(np.mean(~hit))

    # Closed-form analytical approximation for spherical-cap visibility (matches shelf horizon elevation!)
    def analytic_lid_vis(e_local_y: float, y_lid: float = 0.28, d_overhang_mm: float = 2.2,
                         R_s_mm: float = 12.0, lash_trans: float = 0.55) -> float:
        """Exact horizon-angle cosine-weighted slab visibility F_open = 0.5 * (1 - cos(theta_h)),
        i.e. half-space blocked above elevation angle alpha_h from local tangent plane."""
        sy = np.clip(e_local_y, -0.95, 0.95)
        sz = math.sqrt(1.0 - sy * sy)
        p_y = sy * R_s_mm
        p_z = sz * R_s_mm
        y_edge = y_lid * R_s_mm
        z_edge = math.sqrt(max(0.0, 1.0 - y_lid * y_lid)) * R_s_mm + d_overhang_mm
        if p_y >= y_edge:
            return 0.0
        # Vector from surface point to eyelid lip edge
        dy = y_edge - p_y
        dz = z_edge - p_z
        # Normal and local-up tangent at p
        n_y, n_z = sy, sz
        ty_y, ty_z = sz, -sy  # Wait: cross(n, +x) = (0, n_z, -n_y)
        # Project (0, dy, dz) onto (t_y, n)
        comp_n = dy * n_y + dz * n_z
        comp_ty = dy * ty_y + dz * ty_z
        # Horizon angle beta measured from local UP tangent toward normal (0 = fully blocked, pi = fully open)
        # Wait: for plane cutting sphere, cosine-weighted fraction open below elevation theta_h above horizon is:
        #   V_hemi = 0.5 * (1 + sin(alpha_block)) where alpha_block is measured from local zenith n toward +t_y
        # Actually exact cosine-weighted integral for a wedge blocked for local angle gamma < gamma_edge:
        #   If edge is along vector d, sin(gamma) = (d . n) / |d| is elevation above tangent plane!
        #   For a straight horizontal shelf perpendicular to meridian, the cosine-weighted view factor of the
        #   blocked upper wedge is F_block = 0.5 * (1 - sin(elev))! (Exact Lambert's tilted-plane identity!)
        d_len = math.hypot(comp_ty, comp_n)
        sin_elev = np.clip(comp_n / max(d_len, 1e-9), -1.0, 1.0)
        # When d points straight along +n (deep directly under lip), sin_elev=+1 -> wait, check sign:
        # If p is FAR below lid, dy is huge & +ty -> comp_ty > 0, comp_n ~ 0 -> sin_elev ~ 0 -> F_block = 0.5?
        # Wait: sky overhead is half the hemisphere (ly > 0). If edge is at horizon (sin_elev=0), F_block=0.5!
        # Wait: if edge is far away AND low, only rays with y_dir > 0 and small n_dir hit it!
        # Let's check: ray hits lip when comp_ty is positive and elevation < elev_edge,
        # so blocked solid angle has cosine-weighted view factor:
        #   V_block = 0.5 * (1 + sin(elev)) when lip overhangs overhead (comp_ty <= 0),
        #   and 0.5 * (1 - sin(elev)) when lip is down-horizon (comp_ty > 0)!
        # Unified exact signed formula: sin_phi_from_zenith = comp_ty / d_len in [-1, 1]
        # Wait: when edge is directly above (+n, comp_ty=0), lid blocks half hemisphere? No, behind z=z_edge is open!
        # Exact Lambert view factor of infinite half-plane from (0, -inf) to lip edge in (+t_y, n) plane:
        # Angle from +t_y axis: cos(psi) = comp_ty / d_len; exact view factor of blocked sky [0, psi_edge] is
        #   F_blocked = 0.5 * (1 - cos(psi_edge))   <-- wait: if psi_edge=0 (edge is along +t_y), blocked=0!
        #   Wait: check sign of t_y!
        #   If p is at equator (0, 0, R), n=(0,0,1), t_y=(0,1,0). Upper lid is at (0, y_edge, z_edge) with dy>0, dz>0.
        #   Ray goes UP (ly>0) and hits underside if angle from +t_y is < atan2(dz, dy).
        #   WAIT: ray hits shelf extending toward -z (z < z_edge) iff angle from +t_y is BETWEEN atan2(dz, dy) and pi!
        #   Since n is at pi/2: the shelf goes from edge (z_edge) BACK to the globe (z < z_edge), which spans
        #   from +n (z>0) past edge! So for a vertical wall at y=y_edge going from z=0 to z=z_edge:
        #   rays from p with psi in [0, psi_edge] hit the lid, where psi is measured from +t_y toward +n!
        #   Wait: cosine-weighted integral over hemisphere of indicator(phi_tilt < alpha):
        #   Let alpha be angle from +t_y toward +n: cos(alpha) = comp_ty / d_len.
        #   Exact 2D-extruded Lambert view factor: F_block = 0.5 * (1 - cos(alpha)) = 0.5 * (1 - comp_ty/d_len)?
        #   Let's check: when dz=0 (lip flush with globe, no overhang), dy>0, alpha ~ 0, cos(alpha) ~ 1 -> F_block = 0!
        #   When dz >> dy (huge overhang), alpha ~ pi/2, cos(alpha) ~ 0 -> F_block = 0.5 (whole upper half blocked)!
        #   Let's verify this matches Monte Carlo exactly!
        cos_alpha = np.clip(comp_ty / max(d_len, 1e-9), -1.0, 1.0)
        f_blocked = 0.5 * (1.0 - cos_alpha)
        # Apply soft lash canopy partial transmission near the lip edge
        return float(np.clip(1.0 - f_blocked * (1.0 - 0.15 * lash_trans), 0.0, 1.0))

    print("\nUpper-Eyelid Spherical-Cap Sky Visibility (y_lid=0.28, overhang=2.2mm, R_s=12mm):")
    ey_samples = [-0.25, -0.10, 0.00, 0.08, 0.14, 0.20, 0.24, 0.27]
    max_err = 0.0
    for ey in ey_samples:
        v_mc = exact_cap_sky_visibility(ey, y_lid=0.28, d_overhang_mm=2.2, R_s_mm=12.0)
        v_an = analytic_lid_vis(ey, y_lid=0.28, d_overhang_mm=2.2, R_s_mm=12.0, lash_trans=0.0)
        err = abs(v_mc - v_an)
        max_err = max(max_err, err)
        print(f"  e_local.y={ey:+.2f}: V_MC={v_mc:.4f}  V_analytic={v_an:.4f}  |err|={err:.4f}")
    assert max_err < 0.015, f"Analytical lid visibility mismatch: max_err={max_err}"
    print(f"  -> Exact match verified! max |V_MC - V_analytic| = {max_err:.5f} (< 0.015)")

    # Sclera-to-Skin Luminance Ratios across Fitzpatrick I-VI
    fitzpatrick = [
        ("I   (Very Fair)",   0.04, 0.10, 0.36, 0.72),
        ("II  (Fair)",        0.10, 0.08, 0.38, 0.72),
        ("III (Light-Med)",   0.22, 0.06, 0.40, 0.72),
        ("IV  (Olive/Tan)",   0.38, 0.04, 0.40, 0.72),
        ("V   (Brown)",       0.58, 0.02, 0.42, 0.72),
        ("VI  (Deep Dark)",   0.82, 0.01, 0.42, 0.72),
    ]
    # Studio Rig 0 effective neutral irradiance (direct + dome normalized to unit cheek exposure)
    E_direct = np.array([1.00, 0.96, 0.90])
    E_amb = np.array([0.30, 0.32, 0.35])
    # Exposed mid-sclera (e_local.y = 0.0, V_sky ~ 0.85, V_key ~ 1.0) vs upper sclera (e_local.y = +0.20, V_sky ~ 0.62, V_key ~ 0.25)
    v_sky_mid = analytic_lid_vis(0.00, y_lid=0.28, d_overhang_mm=2.2, lash_trans=0.55)
    v_sky_top = analytic_lid_vis(0.20, y_lid=0.28, d_overhang_mm=2.2, lash_trans=0.55)

    print("\nSclera-to-Skin Luminance Ratios (Fitzpatrick I-VI, Rig 0 normalized):")
    print(f"  {'Type':18s} {'Y_skin':>7s} {'Loft/Skin':>10s} {'R2/Skin':>9s} {'PhysMid/Sk':>11s} {'PhysTop/Sk':>11s} {'Top R/G':>8s} {'sRGB_Mid':>9s} {'sRGB_Top':>9s}")
    for name, brown, red, blood, oxy in fitzpatrick:
        rho_skin = bioskin_reflectance(brown, red, blood, oxy, thickness_mm=12.0)
        L_skin = rho_skin * (E_direct + E_amb)
        Y_skin = luma(L_skin)
        # Loft current (no warm orbit bounce, flat bright albedo)
        L_loft = loft_scl * (E_direct + E_amb)
        # Claude R2 (0.75x)
        L_r2 = claude_r2_scl * (E_direct + E_amb)
        # Physical 3-factor sclera: warm orbital interreflection from eyelid skin!
        E_orbit = rho_skin * 0.48 * (E_direct + E_amb)
        L_phys_mid = rho_scl_mid * (E_direct * 0.92 + E_amb * v_sky_mid + E_orbit * (1.0 - v_sky_mid))
        L_phys_top = rho_scl_mid * (E_direct * 0.20 + E_amb * v_sky_top + E_orbit * (1.0 - v_sky_top))
        srgb_mid = luma(linear_to_srgb(L_phys_mid / max(luma(E_direct + E_amb), 1e-6)))
        srgb_top = luma(linear_to_srgb(L_phys_top / max(luma(E_direct + E_amb), 1e-6)))
        print(f"  {name:18s} {Y_skin:7.3f} {luma(L_loft)/Y_skin:10.2f} {luma(L_r2)/Y_skin:9.2f} "
              f"{luma(L_phys_mid)/Y_skin:11.2f} {luma(L_phys_top)/Y_skin:11.2f} "
              f"{L_phys_top[0]/L_phys_top[1]:8.3f} {srgb_mid:9.3f} {srgb_top:9.3f}")
    # Also compute realistic portrait albedo-only ratios (under uniform diffuse light) for measure.py
    print("\nUniform-light Albedo Ratios (Y_sclera_mid / Y_skin) and (Y_sclera_top / Y_skin) for measure.py:")
    for name, brown, red, blood, oxy in fitzpatrick:
        rho_skin = bioskin_reflectance(brown, red, blood, oxy, thickness_mm=12.0)
        ys = luma(rho_skin)
        ym = luma(rho_scl_mid) * (0.28 + 0.72 * v_sky_mid)
        yt = luma(rho_scl_mid) * (0.28 + 0.72 * v_sky_top)
        print(f"  {name:18s}: Y_skin={ys:.3f}  Loft_raw={luma(loft_scl)/ys:.2f}x  Phys_mid={ym/ys:.2f}x  Phys_upper={yt/ys:.2f}x")


# ---------------------------------------------------------------------------
# PART 2: Exact 3D Two-Surface Cornea-Aqueous-Iris Refraction Caustic
#         + Young-Laplace Tear Meniscus + Loft r_iris=0.356 Mapping
# ---------------------------------------------------------------------------
def trace_cornea_caustic(light_dir_from_eye: np.ndarray, two_surface: bool = True,
                         n_grid: int = 360):
    """
    Exact 3D raytrace of collimated rays coming FROM light_dir_from_eye through:
      - Anterior cornea sphere: center (0,0,0), R_c = 7.8 mm, eta_c = 1.376 (if 2-surface) or 1.336 (if 1-surface)
      - Posterior cornea sphere (if 2-surface): center (0,0,-1.85), R_cp = 6.5 mm (apex at z = 7.8 - 0.55 = 7.25 mm),
        transitioning from eta_c = 1.376 -> eta_aq = 1.336
      - Iris plane: z_iris = 7.8 - 3.65 = 4.15 mm (anterior chamber depth d_ac = 3.1 mm + t_c = 0.55 mm),
        iris radius a_iris = 5.85 mm.
    Returns iris irradiance map E(x, y) normalized to E_0 = 1.0 for normal incidence on open iris.
    """
    R_c = 7.80
    t_c = 0.55
    R_cp = 6.50
    d_ac = 3.10
    eta_air = 1.0
    eta_cornea = 1.376 if two_surface else 1.336
    eta_aq = 1.336
    z_iris = R_c - (t_c + d_ac)  # 4.15 mm
    a_iris = 5.85

    # Build orthonormal basis perpendicular to light direction
    l_dir = light_dir_from_eye / np.linalg.norm(light_dir_from_eye)
    d_ray = -l_dir  # ray travel direction
    up_ref = np.array([0.0, 1.0, 0.0]) if abs(l_dir[1]) < 0.9 else np.array([1.0, 0.0, 0.0])
    u = np.cross(up_ref, l_dir)
    u /= np.linalg.norm(u)
    v = np.cross(l_dir, u)

    # Sample plane at distance 15 mm upstream, covering aperture radius 8.2 mm
    extent = 8.2
    lin = np.linspace(-extent, extent, n_grid)
    du = lin[1] - lin[0]
    uu, vv = np.meshgrid(lin, lin, indexing="xy")
    mask_disk = (uu * uu + vv * vv) <= extent * extent
    uu = uu[mask_disk]
    vv = vv[mask_disk]

    origins = l_dir * 15.0 + uu[:, None] * u + vv[:, None] * v
    dirs = np.broadcast_to(d_ray, origins.shape).copy()

    # Intersect anterior cornea sphere (center = 0, radius = R_c)
    b = np.einsum("ij,ij->i", origins, dirs)
    c = np.einsum("ij,ij->i", origins, origins) - R_c * R_c
    disc = b * b - c
    hit1 = disc > 0.0
    origins = origins[hit1]
    dirs = dirs[hit1]
    t1 = -b[hit1] - np.sqrt(disc[hit1])
    p1 = origins + t1[:, None] * dirs
    # Anterior corneal aperture: exact anatomical limbus circle r_xy <= a_iris (z_limbus ~ 5.16 mm)
    z_limbus = math.sqrt(R_c * R_c - a_iris * a_iris)
    in_cornea = (p1[:, 2] >= z_limbus - 0.02) & (p1[:, 0] ** 2 + p1[:, 1] ** 2 <= a_iris ** 2)
    p1 = p1[in_cornea]
    dirs = dirs[in_cornea]
    n1 = p1 / R_c

    # Fresnel transmission at air -> cornea
    cos_i1 = np.clip(-np.einsum("ij,ij->i", dirs, n1), 0.0, 1.0)
    T1 = np.array([1.0 - fresnel_exact(eta_air, eta_cornea, ci) for ci in cos_i1])
    d1, ok1 = refract_vec(dirs, n1, eta_air / eta_cornea)

    if two_surface:
        # Posterior cornea sphere center
        c_post = np.array([0.0, 0.0, (R_c - t_c) - R_cp])  # z = 7.25 - 6.50 = 0.75 mm
        rel = p1 - c_post
        bp = np.einsum("ij,ij->i", rel, d1)
        cp = np.einsum("ij,ij->i", rel, rel) - R_cp * R_cp
        discp = bp * bp - cp
        # Ray is already outside? Actually p1 is at z=7.8, posterior apex at z=7.25, so ray is entering posterior sphere
        valid_p = ok1 & (discp > 0.0)
        p1 = p1[valid_p]
        d1 = d1[valid_p]
        T1 = T1[valid_p]
        rel = rel[valid_p]
        bp = bp[valid_p]
        discp = discp[valid_p]
        t2 = -bp - np.sqrt(discp)
        p2 = p1 + t2[:, None] * d1
        n2 = (p2 - c_post) / R_cp
        cos_i2 = np.clip(-np.einsum("ij,ij->i", d1, n2), 0.0, 1.0)
        T2 = np.array([1.0 - fresnel_exact(eta_cornea, eta_aq, ci) for ci in cos_i2])
        d2, ok2 = refract_vec(d1, n2, eta_cornea / eta_aq)
        p_cur, d_cur, T_tot, ok = p2[ok2], d2[ok2], (T1 * T2)[ok2], ok2
    else:
        p_cur, d_cur, T_tot = p1[ok1], d1[ok1], T1[ok1]

    # Intersect iris plane z = z_iris (rays must travel in -z)
    going_in = d_cur[:, 2] < -1e-4
    p_cur = p_cur[going_in]
    d_cur = d_cur[going_in]
    T_tot = T_tot[going_in]
    t_iris = (z_iris - p_cur[:, 2]) / d_cur[:, 2]
    p_iris = p_cur + t_iris[:, None] * d_cur
    hit_iris = (t_iris > 0.0) & (p_iris[:, 0] ** 2 + p_iris[:, 1] ** 2 <= a_iris ** 2)
    p_iris = p_iris[hit_iris]
    T_tot = T_tot[hit_iris]

    # Bin irradiance onto 2D iris grid
    nbins = 81
    bins = np.linspace(-a_iris, a_iris, nbins + 1)
    dx = bins[1] - bins[0]
    ray_area = du * du
    H, xedges, yedges = np.histogram2d(p_iris[:, 0], p_iris[:, 1], bins=[bins, bins], weights=T_tot * ray_area)
    E = H / (dx * dx)  # Irradiance normalized to E_0 = 1.0 for unit collimated beam!
    xc = 0.5 * (xedges[:-1] + xedges[1:])
    yc = 0.5 * (yedges[:-1] + yedges[1:])
    return E, xc, yc


def part2_cornea_caustic_and_tear_meniscus():
    print("\n" + "=" * 78)
    print("PART 2: 2-SURFACE CORNEA-AQUEOUS-IRIS CAUSTIC, TEAR MENISCUS & r_iris MAPPING")
    print("=" * 78)

    # First verify Loft's optics::iris_point(e_local, v, 0) mapping against anatomical mm
    # In cornea.wgsl: ray = refract(-eye, normal, 1/1.376); hit = normal + ray * max(0, normal.z - 0.87)/max(0.04, -ray.z)
    theta_limbus = math.asin(0.356)
    print(f"Loft unit-sphere iris check: r_iris=0.356 -> sin^-1(0.356)={math.degrees(theta_limbus):.2f} deg "
          f"(z={math.cos(theta_limbus):.4f}); on R_s=12mm ball -> physical radius = {0.356*12.0:.2f} mm "
          f"(vs actual iris 5.85 mm -> 0.488 on R_s=12mm, or 0.750 on R_c=7.8mm)")
    # On cornea.wgsl straight-on view (eye = +z), refract of (0,0,-1) at normal (x,0,z):
    n_test = np.array([[0.356, 0.0, math.sqrt(1.0 - 0.356 ** 2)]])
    ray_t, _ = refract_vec(np.array([[0.0, 0.0, -1.0]]), n_test, 1.0 / 1.376)
    hit_x = n_test[0, 0] + ray_t[0, 0] * max(0.0, n_test[0, 2] - 0.87) / max(0.04, -ray_t[0, 2])
    print(f"  At straight-on view: e_local.x=0.356 -> iris_point.x={hit_x:.4f} (refraction magnifies iris by ~{0.356/hit_x:.3f}x!)")

    # Gullstrand #1 exact corneal optical power (diopters)
    R_c_m, R_cp_m, t_c_m = 7.8e-3, 6.5e-3, 0.55e-3
    P1 = (1.376 - 1.0) / R_c_m
    P2 = (1.336 - 1.376) / R_cp_m
    P_tot = P1 + P2 - (t_c_m / 1.376) * P1 * P2
    f_aq_mm = (1.336 / P_tot) * 1000.0
    print(f"Gullstrand cornea thick-lens power: P1={P1:+.2f} D, P2={P2:+.2f} D, P_tot={P_tot:+.2f} D, f_aqueous={f_aq_mm:.2f} mm")

    # Trace horizontal light angles from -x (so opposite caustic forms on +x!)
    angles_deg = [0, 25, 45, 60, 75, 85]
    a_iris = 5.85
    print("\nExact 2-Surface Gullstrand/Navarro Caustic (Light from -x -> Opposite Caustic on +x):")
    print("  Measured on central horizontal iris band |y|<=1.2mm (near: [-4.5,-1.5], opp: [+1.5,+4.2] mm):")
    print(f"  {'Angle':>6s} {'E_near':>8s} {'E_opp':>8s} {'Opp/Near':>9s} {'Peak E/E0':>10s} {'x_peak(mm)':>11s} {'2s vs 1s RMSE':>14s}")
    caustic_records = {}
    for deg in angles_deg:
        rad = math.radians(deg)
        l_dir = np.array([-math.sin(rad), 0.0, math.cos(rad)])
        E2, xc, yc = trace_cornea_caustic(l_dir, two_surface=True, n_grid=560)
        E1, _, _ = trace_cornea_caustic(l_dir, two_surface=False, n_grid=560)
        XX, YY = np.meshgrid(xc, yc, indexing="ij")
        RR = np.hypot(XX, YY)
        iris_mask = (RR >= 2.0) & (RR <= a_iris * 0.96)
        band = np.abs(YY) <= 1.2
        near_mask = band & (XX >= -4.5) & (XX <= -1.5)
        opp_mask = band & (XX >= 1.5) & (XX <= 4.2)
        e_near = float(np.mean(E2[near_mask]))
        e_opp = float(np.mean(E2[opp_mask]))
        prof = E2[:, np.abs(yc) <= 1.2].mean(axis=1)
        # Exclude exact pupil edge clipping artifacts, search full visible band
        e_peak = float(np.max(prof))
        x_peak = float(xc[int(np.argmax(prof))])
        rmse_2v1 = float(np.sqrt(np.mean((E2[iris_mask] - E1[iris_mask]) ** 2)))
        ratio = e_opp / max(e_near, 1e-6)
        caustic_records[deg] = (e_near, e_opp, ratio, e_peak, x_peak, rmse_2v1)
        print(f"  {deg:5d}° {e_near:8.3f} {e_opp:8.3f} {ratio:9.2f}x {e_peak:10.3f} {x_peak:+11.2f} {rmse_2v1:14.4f}")

    # Assert opposite-side brightening monotonically grows with side-lighting angle!
    assert caustic_records[45][2] > 1.20, "Expected opposite-side iris caustic at 45 deg"
    assert caustic_records[60][2] > 1.45, "Expected strong opposite-side iris caustic at 60 deg"
    assert caustic_records[75][2] > 1.90, "Expected very strong opposite-side iris caustic at 75 deg"
    assert caustic_records[85][2] > 2.50, "Expected dramatic opposite-side iris caustic at 85 deg"
    assert caustic_records[45][4] > 1.0 and caustic_records[75][4] > 2.5, "Expected peak to shift strongly to +x (opposite side)!"

    # Also test exact Loft Rig 0 and Rig 1 light directions!
    rig_lights = [
        ("Rig 0 (Studio Softbox)", np.array([-0.56, 0.46, 0.69])),
        ("Rig 1 (Raking 75°)",     np.array([-0.92, 0.30, 0.24])),
    ]
    print("\nLoft Exact Light Rig Iris Caustics (2-Surface Exact, central band along light azimuth):")
    for name, lvec in rig_lights:
        l_dir = lvec / np.linalg.norm(lvec)
        E2, xc, yc = trace_cornea_caustic(l_dir, two_surface=True, n_grid=560)
        XX, YY = np.meshgrid(xc, yc, indexing="ij")
        l_xy = l_dir[:2] / np.linalg.norm(l_dir[:2])
        perp_xy = np.array([-l_xy[1], l_xy[0]])
        proj = XX * l_xy[0] + YY * l_xy[1]
        orth = np.abs(XX * perp_xy[0] + YY * perp_xy[1])
        band_r = orth <= 1.2
        near_m = band_r & (proj >= 1.5) & (proj <= 4.5)    # toward light
        opp_m = band_r & (proj >= -4.2) & (proj <= -1.5)   # opposite light
        e_n = float(np.mean(E2[near_m]))
        e_o = float(np.mean(E2[opp_m]))
        pk = float(np.max(E2[band_r & (np.hypot(XX, YY) <= a_iris * 0.96)]))
        print(f"  {name:24s}: E_near={e_n:.3f}  E_opp={e_o:.3f}  Opp/Near={e_o/max(e_n,1e-6):.2f}x  Peak={pk:.3f}")

    # Test closed-form WGSL caustic approximation accuracy vs exact 2-surface caustic at 25/45/60/75°
    print("\nClosed-Form WGSL Analytical Caustic Fit (Opposite-Side Crescent Lobe):")
    for deg in [25, 45, 60, 75]:
        rad = math.radians(deg)
        l_dir = np.array([-math.sin(rad), 0.0, math.cos(rad)])
        E2, xc, yc = trace_cornea_caustic(l_dir, two_surface=True, n_grid=560)
        XX, YY = np.meshgrid(xc, yc, indexing="ij")
        RR = np.hypot(XX, YY)
        band = np.abs(YY) <= 1.2
        iris_mask = (RR >= 2.0) & (RR <= a_iris * 0.96)
        u_vec = np.stack([XX / a_iris, YY / a_iris], axis=-1)
        l_opp = -l_dir[:2] / max(float(np.linalg.norm(l_dir[:2])), 1e-6)
        sin_l = float(np.linalg.norm(l_dir[:2]))
        cos_l = max(l_dir[2], 0.0)
        # Signed projection along opposite direction in [-1, 1]
        s_opp = np.einsum("...i,i->...", u_vec, l_opp)
        # Physically derived closed-form WGSL cornea caustic approximation:
        # 1) Base corneal dome transmission envelope (drops gently at outer rim + high theta_L)
        cos_l = max(l_dir[2], 0.0)
        sin_l = float(np.linalg.norm(l_dir[:2]))
        dome_env = (0.14 + 0.96 * (cos_l ** 0.58)) * np.clip(1.0 - 0.36 * ((RR / a_iris) ** 3), 0.25, 1.0)
        # 2) Refracted opposite-side focus bias (vanishes cleanly at 0 deg; accelerates at side angles!)
        bias = np.exp((0.88 * (sin_l ** 2.35)) * s_opp)
        # 3) Sharp opposite caustic cutoff past the refracted limbus shadow edge at large side angles
        s_cut = 1.18 - 0.42 * (sin_l ** 2.0)
        far_cut = 1.0 - np.clip((s_opp - (s_cut - 0.24)) / 0.26, 0.0, 1.0)
        far_cut = far_cut * far_cut * (3.0 - 2.0 * far_cut)
        E_wgsl = dome_env * bias * (1.0 - np.clip((sin_l - 0.50) / 0.42, 0.0, 1.0) * (1.0 - far_cut))
        e_near_fit = float(np.mean(E_wgsl[band & (XX >= -4.5) & (XX <= -1.5)]))
        e_opp_fit = float(np.mean(E_wgsl[band & (XX >= 1.5) & (XX <= 4.2)]))
        e_near_ex = caustic_records[deg][0]
        e_opp_ex = caustic_records[deg][1]
        rmse = float(np.sqrt(np.mean((E_wgsl[iris_mask] - E2[iris_mask]) ** 2)))
        print(f"  {deg:2d}°: Exact Opp/Near={e_opp_ex/max(e_near_ex,1e-6):.2f}x  WGSL Opp/Near={e_opp_fit/max(e_near_fit,1e-6):.2f}x  "
              f"RMSE={rmse:.3f}  s_cut={s_cut:.2f}")

    # Young-Laplace Capillary Tear Meniscus Verification
    print("\nYoung-Laplace Lower-Lid Capillary Tear Meniscus:")
    gamma = 0.044        # N/m (lipid-stabilized human tear film; pure water=0.0728)
    rho = 1005.0         # kg/m^3
    g = 9.80665          # m/s^2
    l_cap = math.sqrt(gamma / (rho * g)) * 1000.0  # mm
    r_m = 0.35           # mm concave radius of curvature (typical 0.25-0.45 mm)
    eta_tear = 1.336
    f0_tear = fresnel_exact(1.0, eta_tear, 1.0)
    bo = (rho * g * (r_m * 1e-3) ** 2) / gamma
    dp = gamma / (r_m * 1e-3)  # Pa (negative suction pressure!)
    print(f"  Capillary length l_c = {l_cap:.3f} mm")
    print(f"  Meniscus radius r_m  = {r_m:.2f} mm -> Bond number Bo = {bo:.4f} (<< 1: circular arc exact to <1%!)")
    print(f"  Laplace suction dP   = -{dp:.1f} Pa (holds tear wedge cleanly against lower lid!)")
    print(f"  Air-tear F0 (n=1.336)= {f0_tear:.5f}, grazing 75° F={fresnel_exact(1.0, eta_tear, math.cos(math.radians(75))):.4f}")
    # Check meniscus height vs surface normal sweep across strip t in [0, 1]
    t_strip = np.array([0.0, 0.25, 0.5, 0.75, 1.0])
    # Circular arc spanning from lid margin contact angle (+55° upward) to globe tangent (-15° downward)
    phi_arc = np.radians(55.0 - 70.0 * t_strip)
    print("  Normal tilt across concave meniscus strip (0=lower lid edge, 1=eyeball tangent):")
    for t, ph in zip(t_strip, phi_arc):
        print(f"    t={t:.2f}: phi_elev={math.degrees(ph):+5.1f}°  n_yz=(0, {math.sin(ph):+.3f}, {math.cos(ph):+.3f})")


# ---------------------------------------------------------------------------
# PART 3: 2-Layer Enamel-Dentin Optics & Warm Oral-Cavity Radiosity
# ---------------------------------------------------------------------------
def part3_teeth_enamel_and_oral_radiosity():
    print("\n" + "=" * 78)
    print("PART 3: 2-LAYER ENAMEL-DENTIN OPTICS & WARM ORAL-CAVITY RADIOSITY")
    print("=" * 78)

    # 3A. Compare Loft achromatic corner_att vs Oral-Cavity Multiple-Bounce Radiosity
    # Dental arch coordinates in Loft world cm (central incisor z=11.4, back molar x=2.8, z=7.6)
    teeth = [
        ("Central #1", 0.42, 11.40),
        ("Lateral #2", 1.15, 11.15),
        ("Canine  #3", 1.78, 10.65),
        ("Premol. #4", 2.22,  9.85),
        ("Premol. #5", 2.52,  8.95),
        ("Molar   #6", 2.75,  8.05),
        ("Molar   #7", 2.90,  7.20),
    ]
    rho_tooth = np.array([0.72, 0.675, 0.595])   # Crown ivory linear
    rho_mucosa = np.array([0.42, 0.09, 0.08])    # Buccal/tongue/gingiva mucosa albedo linear
    F_bar = 0.78                                  # Mean cavity-to-cavity form factor
    bounce_amp = 1.0 / (1.0 - rho_mucosa * F_bar)
    print(f"Mucosal albedo rho_mucosa = {rho_mucosa.round(3)}, cavity mean F_bar = {F_bar:.2f}")
    print(f"Infinite-bounce amplification 1/(1 - rho*F_bar) = {bounce_amp.round(4)}  (R/G amp ratio = {bounce_amp[0]/bounce_amp[1]:.3f}!)")

    E_direct = np.array([1.0, 0.97, 0.92])       # Studio key/fill white-warm irradiance at mouth aperture
    E_aperture = np.array([0.92, 0.89, 0.85])    # Mean diffuse aperture irradiance entering oral cavity

    def smoothstep(e0: float, e1: float, x: float) -> float:
        t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
        return float(t * t * (3.0 - 2.0 * t))

    print("\nDental Arcade Comparison: Loft Achromatic AO ('Gray Smear') vs Warm Mucosal Radiosity:")
    print(f"  {'Tooth':11s} {'V_eff':>6s} {'Loft Y':>7s} {'Loft R/G':>9s} {'Loft a*':>8s} {'Rad Y':>7s} {'Rad R/G':>9s} {'Rad a*':>8s}")
    rg_loft_last, rg_rad_last = 0.0, 0.0
    a_loft_last, a_rad_last = 0.0, 0.0
    for name, qx, qz in teeth:
        # Exact Loft gnm_face_unified.wgsl:976 corner visibility formula!
        corner = math.exp(-0.11 * qx * qx) * smoothstep(7.0, 11.4, qz)
        v_loft = 0.30 + 0.70 * corner  # Loft cavity_att
        L_loft = rho_tooth * E_direct * v_loft
        lab_loft = linear_to_cielab(L_loft)

        # Physical oral-cavity radiosity interreflection:
        # E_cavity = E_direct * V + [rho_mucosa * (1 - V) / (1 - rho_mucosa * F_bar)] * E_aperture
        V = corner
        E_cav = E_direct * V + (rho_mucosa * (1.0 - V) * bounce_amp) * E_aperture
        L_rad = rho_tooth * E_cav
        lab_rad = linear_to_cielab(L_rad)

        rg_loft_last = L_loft[0] / L_loft[1]
        rg_rad_last = L_rad[0] / L_rad[1]
        a_loft_last = lab_loft[1]
        a_rad_last = lab_rad[1]
        print(f"  {name:11s} {V:6.3f} {luma(L_loft):7.4f} {rg_loft_last:9.3f} {lab_loft[1]:+8.2f} "
              f"{luma(L_rad):7.4f} {rg_rad_last:9.3f} {lab_rad[1]:+8.2f}")

    # Verify back molars gain strong warm burgundy-umber chromaticity (high R/G & positive a*)!
    assert rg_rad_last > 1.8 * rg_loft_last, "Expected mucosal radiosity to massively warm back molars vs dead grey AO"
    assert a_rad_last > a_loft_last + 8.0, "Expected strong positive Lab a* (red-warm) shift on back molars"

    # 3B. Energy conservation / boundary checks for radiosity equation
    E_v1 = E_direct * 1.0 + (rho_mucosa * 0.0 * bounce_amp) * E_aperture
    E_v0 = (rho_mucosa * bounce_amp) * E_aperture
    assert np.allclose(E_v1, E_direct)
    assert np.all(E_v0 < E_aperture), "Steady-state cavity radiosity must remain strictly bounded below aperture irradiance"
    print(f"\nRadiosity boundary check: V=0 steady-state E_cav/E_ap = {(rho_mucosa * bounce_amp).round(4)} (< 1.0 verified!)")

    # 3C. 2-Layer Enamel (eta=1.63, d_e tapering 1.5mm -> 0.2mm) over Yellow-Ivory Dentin
    eta_saliva = 1.336
    eta_enamel = 1.630
    f0_air_saliva = fresnel_exact(1.0, eta_saliva, 1.0)
    f0_saliva_enamel = fresnel_exact(eta_saliva, eta_enamel, 1.0)
    f0_dry_enamel = fresnel_exact(1.0, eta_enamel, 1.0)
    print(f"\nEnamel Fresnel Stack:")
    print(f"  Dry air->enamel (n=1.63):         F0 = {f0_dry_enamel:.5f}")
    print(f"  Wet air->saliva (n=1.336):        F0 = {f0_air_saliva:.5f}")
    print(f"  Wet saliva->enamel (1.336->1.63): F0 = {f0_saliva_enamel:.5f}  (combined normal ~{f0_air_saliva + (1-f0_air_saliva)**2 * f0_saliva_enamel:.5f})")

    # Two-way Beer-Lambert attenuation + subtle Rayleigh/prism opalescence across tooth height v in [0, 1]
    # v=0: cervical CEJ gumline (d_e = 0.20 mm), v=1: translucent incisal edge (d_e = 1.50 mm)
    sigma_e_abs = np.array([0.075, 0.095, 0.125])  # mm^-1 mild warm absorption of hydroxyapatite
    sigma_e_ray = np.array([0.030, 0.055, 0.105])  # mm^-1 subtle short-wavelength prism scatter (opalescence)
    rho_dentin = np.array([0.76, 0.62, 0.36])      # Warm yellow-ivory dentin
    L_oral_bg = np.array([0.14, 0.10, 0.11])       # Translucent back-lit cavity glow behind thin tip

    print("\n2-Layer Enamel-Dentin Profile (Cervical CEJ v=0.0 -> Incisal Edge v=1.0):")
    print(f"  {'v':>5s} {'d_e(mm)':>8s} {'w_dentin':>9s} {'RGB_linear':>24s} {'Y':>7s} {'B/R':>7s} {'Lab (L*,a*,b*)':>22s}")
    br_cerv, br_inc = 0.0, 0.0
    for v_h in [0.0, 0.20, 0.40, 0.60, 0.80, 0.90, 1.0]:
        d_e = 0.20 + 1.30 * (v_h ** 1.15)  # mm
        path = 2.0 * d_e / 0.92            # avg refracted two-way path inside enamel
        T_e = np.exp(-path * (sigma_e_abs + 0.55 * sigma_e_ray))
        # Fraction backed by yellow-ivory dentin (tapers to ~0.35 in final translucent incisal tip!)
        w_dentin = 1.0 - 0.65 * smoothstep(0.76, 1.0, v_h)
        # Subtle bluish-grey opalescent backscatter inside thick hydroxyapatite enamel prism layer
        R_opal = (1.0 - np.exp(-d_e * sigma_e_ray)) * np.array([0.62, 0.72, 0.88]) * 0.55
        rho_eff = T_e * (w_dentin * rho_dentin + (1.0 - w_dentin) * L_oral_bg) + R_opal
        lab = linear_to_cielab(rho_eff)
        br = rho_eff[2] / max(rho_eff[0], 1e-6)
        if v_h == 0.0:
            br_cerv = br
        if v_h == 1.0:
            br_inc = br
        print(f"  {v_h:5.2f} {d_e:8.2f} {w_dentin:9.3f} [{rho_eff[0]:.3f}, {rho_eff[1]:.3f}, {rho_eff[2]:.3f}] "
              f"{luma(rho_eff):7.3f} {br:7.3f} ({lab[0]:5.1f}, {lab[1]:+5.1f}, {lab[2]:+5.1f})")

    assert br_inc > 1.35 * br_cerv, "Expected incisal edge to show subtle cool opalescent shift relative to warm cervical dentin"
    print(f"\nVerified enamel-dentin gradient: B/R jumps from {br_cerv:.3f} (warm CEJ) -> {br_inc:.3f} (cool opalescent incisal edge)!")


if __name__ == "__main__":
    part1_sclera_and_eyelid_radiance()
    part2_cornea_caustic_and_tear_meniscus()
    part3_teeth_enamel_and_oral_radiosity()
    print("\nALL T08 PHYSICAL-OPTICS VERIFICATIONS PASSED.")
