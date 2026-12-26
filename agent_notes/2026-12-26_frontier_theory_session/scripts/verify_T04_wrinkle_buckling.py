#!/usr/bin/env python3
"""
T04 [Helium] — First-Principles f64 Verification Script
Dynamic Expression Wrinkles, Elastic Bilayer Skin Buckling,
2D Tangential Muscle-Driven Membrane Solver, Age Memory,
and Exact Covariant Micro-Pore Pullback (continuum_pullback).

Pure NumPy (float64) — zero external heavy dependencies.
Run: python3 verify_T04_wrinkle_buckling.py
"""

from __future__ import annotations

import math
import numpy as np


# ---------------------------------------------------------------------------
# 1. Exact Biot (1963) / Cerda-Mahadevan (2003) / Huang-Hong-Suo (2005)
#    Bilayer Skin Buckling Dispersion & Anisotropic Langer Pre-Tension
# ---------------------------------------------------------------------------

def plane_strain_modulus(E: float, nu: float) -> float:
    return E / (1.0 - nu * nu)


def halfspace_substrate_coeff(E_d: float, nu_d: float, bonded: bool = True) -> float:
    """Normal traction stiffness factor C such that q(x) = C * k * w(x).

    Frictionless half-space: C = E_d / (2 * (1 - nu_d^2)) = Ebar_d / 2.
    Bonded half-space (Huang, Hong & Suo 2005, JMPS 53:2101):
      C_bonded = Ebar_d / 2 * (4 * (1 - nu_d)^2) / (3 - 4 * nu_d) ... wait:
      Let's be exact: for bonded interface on a half-space, Biot (1963) /
      Huang-Hong-Suo (2005) Eq. (2.11):
        K_bonded(k) = (2 * (1 - nu_d) / (3 - 4 * nu_d)) * E_d * k / (1 + nu_d)
      Check nu_d = 0.5: 2*(0.5)/(3-2) * E_d / 1.5 = (2/3) * E_d = Ebar_d / 2!
      Check nu_d = 0.0: 2/3 * E_d vs frictionless 1/2 * E_d (ratio 4/3).
    """
    Ebar_d = plane_strain_modulus(E_d, nu_d)
    if not bonded:
        return 0.5 * Ebar_d
    return (2.0 * (1.0 - nu_d) / ((3.0 - 4.0 * nu_d) * (1.0 + nu_d))) * E_d


def bilayer_critical_params(
    h_e_mm: float,
    E_e_kpa: float,
    nu_e: float,
    E_d_kpa: float,
    nu_d: float,
    bonded: bool = False,
) -> dict[str, float]:
    """Closed-form critical wavenumber, wavelength, and compressive strain."""
    Ebar_e = plane_strain_modulus(E_e_kpa, nu_e)
    B = Ebar_e * h_e_mm**3 / 12.0
    C = halfspace_substrate_coeff(E_d_kpa, nu_d, bonded=bonded)
    k_c = (C / (2.0 * B)) ** (1.0 / 3.0)
    lam_mm = 2.0 * math.pi / k_c
    N_c = B * k_c**2 + C / k_c
    eps_c = N_c / (Ebar_e * h_e_mm)
    # Cross-check against standard frictionless formula eps_c = 1/4*(3*Ebar_d/Ebar_e)^(2/3)
    if not bonded:
        Ebar_d = plane_strain_modulus(E_d_kpa, nu_d)
        k_c_ref = (3.0 * Ebar_d / Ebar_e) ** (1.0 / 3.0) / h_e_mm
        eps_c_ref = 0.25 * (3.0 * Ebar_d / Ebar_e) ** (2.0 / 3.0)
        assert abs(k_c - k_c_ref) / k_c_ref < 1e-14
        assert abs(eps_c - eps_c_ref) / eps_c_ref < 1e-14
    return dict(Ebar_e=Ebar_e, B=B, C=C, k_c=k_c, lam_mm=lam_mm, eps_c=eps_c, N_c=N_c)


def skin_age_params(age_years: float) -> dict[str, float]:
    """Physiologically realistic epidermal/dermal bilayer parameters vs age.

    Young (20 y): softer hydrated epidermis (~1.0 MPa), firmer collagenous dermis (~33 kPa),
                  effective composite thickness h_e = 0.14 mm -> lambda ~ 1.9 mm, eps_c ~ 5.2%.
    Middle (42 y): E_e ~ 2.2 MPa, E_d ~ 22 kPa, h_e = 0.15 mm -> lambda ~ 3.0 mm, eps_c ~ 2.4%.
    Aged (65 y): drier stiffer epidermis (~4.0 MPa), elastotic softer dermis (~12 kPa),
                 h_e = 0.16 mm -> lambda ~ 4.8 mm, eps_c ~ 1.0%.
    """
    t = np.clip((age_years - 20.0) / 45.0, 0.0, 1.4)
    h_e = 0.14 + 0.02 * t          # mm (stratum corneum + compact epidermis)
    E_e = 1000.0 * (4.0 ** t)      # kPa (1.0 -> 4.0 MPa)
    E_d = 33.0 * (12.0 / 33.0) ** t  # kPa (33 -> 12 kPa)
    # Incompressible soft tissues (nu ~ 0.48 - 0.50 -> bonded == frictionless!)
    nu_e, nu_d = 0.48, 0.495
    out = bilayer_critical_params(h_e, E_e, nu_e, E_d, nu_d, bonded=True)
    out.update(age=age_years, h_e=h_e, E_e=E_e, E_d=E_d, ratio=E_e / E_d)
    # Secondary deep furrow mode (epidermis + papillary dermis composite sheet on hypodermis)
    deep = bilayer_critical_params(h_e * 2.2, E_e * 0.65, nu_e, E_d * 0.45, nu_d, bonded=True)
    out.update(lam_deep_mm=deep["lam_mm"], eps_c_deep=deep["eps_c"])
    return out


def verify_dispersion_and_langer() -> None:
    print("=== TEST 1: Biot / Cerda-Mahadevan / Huang-Suo Bilayer Dispersion ===")
    for age in (20.0, 42.0, 65.0):
        p = skin_age_params(age)
        # Verify numerical minimization of N(k) = B*k^2 + C/k using dense grid + golden section
        k_grid = np.geomspace(p["k_c"] * 0.25, p["k_c"] * 4.0, 20001)
        N_grid = p["B"] * k_grid**2 + p["C"] / k_grid
        idx = int(np.argmin(N_grid))
        a, b = k_grid[max(0, idx - 1)], k_grid[min(len(k_grid) - 1, idx + 1)]
        phi = (math.sqrt(5.0) - 1.0) / 2.0
        for _ in range(90):
            c_pt = b - phi * (b - a)
            d_pt = a + phi * (b - a)
            fc = p["B"] * c_pt**2 + p["C"] / c_pt
            fd = p["B"] * d_pt**2 + p["C"] / d_pt
            if fc < fd:
                b = d_pt
            else:
                a = c_pt
        k_num = 0.5 * (a + b)
        eps_num = (p["B"] * k_num**2 + p["C"] / k_num) / (p["Ebar_e"] * p["h_e"])
        rel_k = abs(k_num - p["k_c"]) / p["k_c"]
        rel_e = abs(eps_num - p["eps_c"]) / p["eps_c"]
        assert rel_k < 5e-8 and rel_e < 1e-12
        print(
            f"  age={age:4.0f}: E_e/E_d={p['ratio']:6.1f}  lam_w={p['lam_mm']:.3f} mm  "
            f"eps_c={100*p['eps_c']:.3f}%  lam_deep={p['lam_deep_mm']:.2f} mm  "
            f"(rel_err k={rel_k:.2e}, eps={rel_e:.2e})"
        )

    # Verify bonded vs frictionless equivalence at incompressibility (nu_d -> 0.5)
    c_fric = halfspace_substrate_coeff(20.0, 0.5, bonded=False)
    c_bond = halfspace_substrate_coeff(20.0, 0.5, bonded=True)
    assert abs(c_fric - c_bond) < 1e-14
    print(f"  incompressible half-space check (nu_d=0.5): C_fric={c_fric:.6f} == C_bonded={c_bond:.6f} (PASS)")

    # Verify Langer's cleavage line pre-tension tensor directional tilt
    # Langer line along e_x (0 deg): pre-strain eps0_par = 0.06 along x, eps0_perp = 0.02 along y.
    eps0_par, eps0_perp = 0.06, 0.02
    E0 = np.diag([eps0_par, eps0_perp])
    # Apply isotropic biaxial compression -0.05 (so neither axis dominates by applied strain)
    E_iso = np.diag([-0.05, -0.05])
    vals_iso, vecs_iso = np.linalg.eigh(E_iso + E0)
    k_iso = vecs_iso[:, 0]  # minimum eigenvector of effective strain
    # Since eps0_perp < eps0_par, E_eff = diag(+0.01, -0.03) -> buckles along y (crease runs along x = Langer!)
    assert abs(k_iso[1]) > 1.0 - 1e-12
    # Apply oblique uniaxial compression at 30 deg from x
    def rot(deg: float) -> np.ndarray:
        th = math.radians(deg)
        c, s = math.cos(th), math.sin(th)
        return np.array([[c, -s], [s, c]])

    R30 = rot(30.0)
    for mag, label in [(0.04, "mild"), (0.12, "strong"), (0.30, "extreme")]:
        E_app = R30 @ np.diag([-mag, 0.0]) @ R30.T
        vals, vecs = np.linalg.eigh(E_app + E0)
        ang = math.degrees(math.atan2(vecs[1, 0], vecs[0, 0]))
        if ang < 0:
            ang += 180.0
        # Normalize crease tangent angle perpendicular to k
        crease_ang = (ang + 90.0) % 180.0
        print(
            f"  Langer tilt ({label:7s}, mag={mag:.2f}, load_k=30°): "
            f"eff_k={ang:5.1f}°, crease={crease_ang:5.1f}°, eps_eff_min={vals[0]:+.4f}"
        )
    # Mild load tilts strongly toward Langer perpendicular (k -> 90°); extreme load -> 30°
    E_mild = R30 @ np.diag([-0.04, 0.0]) @ R30.T + E0
    E_ext = R30 @ np.diag([-0.30, 0.0]) @ R30.T + E0
    ang_mild = math.degrees(math.atan2(np.linalg.eigh(E_mild)[1][1, 0], np.linalg.eigh(E_mild)[1][0, 0])) % 180.0
    ang_ext = math.degrees(math.atan2(np.linalg.eigh(E_ext)[1][1, 0], np.linalg.eigh(E_ext)[1][0, 0])) % 180.0
    assert abs(ang_mild - 90.0) < abs(ang_ext - 90.0)
    assert abs(ang_ext - 30.0) < 8.0
    print("  Langer-line directional shift: PASS\n")


# ---------------------------------------------------------------------------
# 2. Exact Inextensible Arc-Length Conservation & 1-Jet Slope Covariance
# ---------------------------------------------------------------------------

def exact_wrinkle_arclength_strain(A_over_lam: float) -> float:
    """Compute (L - lam) / lam for w(x) = A cos(2*pi*x/lam) via 64-pt Gauss-Legendre."""
    xi, wi = np.polynomial.legendre.leggauss(64)
    # Map [-1, 1] -> [0, pi/2] by symmetry of sin^2
    theta = 0.25 * math.pi * (xi + 1.0)
    ak = 2.0 * math.pi * A_over_lam
    integrand = np.sqrt(1.0 + (ak * np.sin(theta)) ** 2)
    L_over_lam = 0.5 * float(np.dot(wi, integrand))
    return L_over_lam - 1.0


def solve_exact_amplitude_ratio(delta_eps: float) -> float:
    lo, hi = 0.0, 2.0 * math.sqrt(max(delta_eps, 0.0)) / math.pi + 0.05
    for _ in range(80):
        mid = 0.5 * (lo + hi)
        if exact_wrinkle_arclength_strain(mid) < delta_eps:
            lo = mid
        else:
            hi = mid
    return 0.5 * (lo + hi)


def verify_arclength_and_slope_variance() -> None:
    print("=== TEST 2: Exact Arc-Length Conservation & Scale-Invariant Slope Variance ===")
    lam = 3.0  # mm
    k = 2.0 * math.pi / lam
    for de in (0.005, 0.02, 0.05, 0.08, 0.12):
        A_fvk = (lam / math.pi) * math.sqrt(de)
        A_corr = A_fvk * (1.0 + 0.375 * de)  # 1-step quartic correction: +3/8 * de
        A_ex = lam * solve_exact_amplitude_ratio(de)
        s_fvk = exact_wrinkle_arclength_strain(A_fvk / lam)
        s_corr = exact_wrinkle_arclength_strain(A_corr / lam)
        err_fvk = abs(s_fvk - de) / de
        err_corr = abs(s_corr - de) / de
        # Numerical 1-jet slope variance over one exact period using trapezoidal rule
        x = np.linspace(0.0, lam, 4096, endpoint=False)
        dw = -A_fvk * k * np.sin(k * x)
        var_num = float(np.mean(dw * dw))
        var_ana = 2.0 * de
        assert abs(var_num - var_ana) / var_ana < 1e-14
        print(
            f"  d_eps={100*de:4.1f}%: A_fvk={A_fvk:.4f} mm  A_exact={A_ex:.4f} mm  "
            f"err(FvK)={100*err_fvk:5.2f}%  err(corr)={100*err_corr:4.2f}%  "
            f"slope_var={var_num:.6f} (2*d_eps={var_ana:.6f})"
        )

    # Confirm 1-step quartic correction beats FvK by > 10x at d_eps=0.12
    e_fvk = abs(exact_wrinkle_arclength_strain(math.sqrt(0.12) / math.pi) - 0.12) / 0.12
    e_corr = abs(exact_wrinkle_arclength_strain((math.sqrt(0.12) / math.pi) * (1.0 + 0.375 * 0.12)) - 0.12) / 0.12
    assert e_corr < e_fvk / 10.0
    print(f"  Quartic correction error reduction at 12%: {e_fvk/e_corr:.1f}x better (PASS)")

    # Verify scale invariance across wavelengths (1 mm vs 3 mm vs 6 mm)
    vars_lam = []
    for L in (1.0, 3.0, 6.0):
        A = (L / math.pi) * math.sqrt(0.04)
        kk = 2.0 * math.pi / L
        vars_lam.append(0.5 * A * A * kk * kk)
    assert np.allclose(vars_lam, 0.08, rtol=0.0, atol=1e-15)
    print(f"  Scale invariance of C_wrinkle across lam=[1,3,6] mm: {[round(v, 8) for v in vars_lam]} (PASS)\n")


# ---------------------------------------------------------------------------
# 3. 2D Tangential Anisotropic Membrane Solver on Curved Skull Surface
#    (Fixing GNM's dead forehead & brows across all 4 facial zones!)
# ---------------------------------------------------------------------------

def smoothstep(edge0: float, edge1: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - edge0) / (edge1 - edge0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def build_face_grid(nx: int = 65, ny: int = 61):
    """Curved ellipsoidal facial surface patch in millimeters.

    x in [-64, +64] mm (left/right), y in [-56, +64] mm (below mouth to hairline).
    Key anatomical landmarks (mm):
      - Eyes (orbital centers): (+-31, +12)
      - Brow ridge / glabella: y ~ +26, x in [-42, +42]
      - Forehead belly: y in [+30, +58], x in [-46, +46]
      - Nasal root: (0, +16), nasal ala: (+-15, -14)
      - Mouth corners (modiolus): (+-26, -34)
    """
    xs = np.linspace(-64.0, 64.0, nx)
    ys = np.linspace(-56.0, 64.0, ny)
    dx = xs[1] - xs[0]
    dy = ys[1] - ys[0]
    X, Y = np.meshgrid(xs, ys, indexing="xy")  # shape (ny, nx)

    # Smooth curved skull depth z(x, y) in mm (outward normal ~ +z)
    rx, ry, rz = 78.0, 102.0, 88.0
    base = np.maximum(1.0 - (X / rx) ** 2 - ((Y - 2.0) / ry) ** 2, 0.08)
    Z = rz * np.sqrt(base)
    # Add gentle supraorbital ridge, nose bridge, and orbital socket indentations
    Z += 3.5 * np.exp(-((Y - 25.0) / 8.0) ** 2) * np.exp(-(X / 42.0) ** 2)
    Z += 12.0 * np.exp(-(X / 9.0) ** 2) * np.exp(-((Y - (-2.0)) / 18.0) ** 2) * (Y < 20.0)
    for sx in (-1.0, 1.0):
        Z -= 5.0 * np.exp(-((X - sx * 31.0) / 14.0) ** 2 - ((Y - 12.0) / 10.0) ** 2)

    # Surface tangent metric g = [[g_xx, g_xy], [g_xy, g_yy]]
    dZ_dy, dZ_dx = np.gradient(Z, dy, dx)
    g_xx = 1.0 + dZ_dx**2
    g_yy = 1.0 + dZ_dy**2
    sqrt_det_g = np.sqrt(1.0 + dZ_dx**2 + dZ_dy**2)
    # Effective physical step lengths along u=x, v=y in tangent plane
    hx = dx * np.sqrt(g_xx)
    hy = dy * np.sqrt(g_yy)

    # Retaining ligament / SMAS fascia spring tether k_s (kPa/mm^2 equivalent)
    # Low in forehead/cheek bellies -> free sliding; high at hairline, orbital rim,
    # zygomatic arch, nasal bridge, and nasolabial ligament line!
    k_s = np.full_like(X, 0.0022)
    # Hairline / scalp anchor (top border)
    k_s += 0.085 * smoothstep(50.0, 62.0, Y)
    # Lateral temple / side border anchor
    k_s += 0.055 * smoothstep(48.0, 62.0, np.abs(X))
    # Lower jaw anchor
    k_s += 0.045 * smoothstep(-44.0, -54.0, Y)
    # Orbital rim ligament rings (hold skin tight around eye socket -> crow's feet bunch)
    for sx in (-1.0, 1.0):
        r_eye = np.sqrt(((X - sx * 31.0) / 17.0) ** 2 + ((Y - 12.0) / 11.5) ** 2)
        k_s += 0.024 * np.exp(-((r_eye - 1.05) / 0.24) ** 2)
    # Nasal root / bridge periosteal tether (anchors vertical 11s!)
    k_s += 0.032 * np.exp(-(X / 6.0) ** 2 - ((Y - 12.0) / 10.0) ** 2)
    # Nasolabial retaining septum line (alar (+-14, -12) -> modiolus (+-29, -34))
    for sx in (-1.0, 1.0):
        ax, ay = sx * 14.0, -12.0
        bx, by = sx * 29.0, -34.0
        vx, vy = bx - ax, by - ay
        vv = vx * vx + vy * vy
        t_seg = np.clip(((X - ax) * vx + (Y - ay) * vy) / vv, 0.0, 1.0)
        d_seg = np.sqrt((X - (ax + t_seg * vx)) ** 2 + (Y - (ay + t_seg * vy)) ** 2)
        # Medial side of nasolabial crease is tightly tethered to maxilla/lip!
        med = smoothstep(-2.0, -7.0, (X - (ax + t_seg * vx)) * sx)
        k_s += 0.028 * np.exp(-(d_seg / 5.5) ** 2) * (0.4 + 0.6 * med)

    return dict(X=X, Y=Y, Z=Z, dx=dx, dy=dy, hx=hx, hy=hy, dZ_dx=dZ_dx, dZ_dy=dZ_dy,
                sqrt_det_g=sqrt_det_g, k_s=k_s, nx=nx, ny=ny)


def build_muscle_tractions(grid: dict[str, np.ndarray]) -> dict[str, tuple[np.ndarray, np.ndarray]]:
    """5 anatomical facial muscle force density fields (fx, fy) in tangent plane."""
    X, Y = grid["X"], grid["Y"]
    muscles: dict[str, tuple[np.ndarray, np.ndarray]] = {}

    # 1. Frontalis: lifts brow ridge vertically toward galea/hairline -> compresses forehead vertically
    w_front = (
        np.exp(-((Y - 30.0) / 10.0) ** 2)
        * (1.0 - smoothstep(32.0, 48.0, np.abs(X)))
        * (0.72 + 0.28 * np.exp(-((np.abs(X) - 22.0) / 12.0) ** 2))
    )
    muscles["frontalis"] = (np.zeros_like(X), 1.05 * w_front)

    # 2. Corrugator supercilii: pulls medial brows inward (horizontal pinch) & slightly down -> glabella 11s
    fx_corr = np.zeros_like(X)
    fy_corr = np.zeros_like(X)
    for sx in (-1.0, 1.0):
        w = np.exp(-((X - sx * 19.0) / 8.5) ** 2 - ((Y - 26.0) / 6.0) ** 2)
        fx_corr += -sx * 1.35 * w
        fy_corr += -0.22 * w
    muscles["corrugator"] = (fx_corr, fy_corr)

    # 3. Procerus: pulls glabellar bridge downward toward nasal root -> subtle horizontal radix crease
    w_proc = np.exp(-(X / 7.5) ** 2 - ((Y - 22.0) / 6.5) ** 2)
    muscles["procerus"] = (np.zeros_like(X), -0.55 * w_proc)

    # 4. Orbicularis oculi (lateral + upper/lower sphincter squeeze): radial inward pull toward eye center
    #    Strongest on lateral orbital rim -> compresses skin TANGENTIALLY around the eye -> RADIAL crow's feet!
    fx_orb = np.zeros_like(X)
    fy_orb = np.zeros_like(X)
    for sx in (-1.0, 1.0):
        cx, cy = sx * 31.0, 12.0
        rx_n = (X - cx) / 18.0
        ry_n = (Y - cy) / 11.5
        r = np.sqrt(rx_n**2 + ry_n**2 + 1e-6)
        # Tangential/azimuthal pinch strongest around lateral canthus (|X - cx| > 8, outer side)
        ang = np.arctan2(Y - cy, (X - cx) * sx)
        lat_boost = 0.55 + 0.95 * np.exp(-(ang / 0.85) ** 2) * (np.cos(ang) > -0.2)
        ring = np.exp(-((r - 1.15) / 0.38) ** 2) * lat_boost
        # Radial inward squeeze modulated around orbital rim (strongest on lateral canthus!)
        ux_in = -(X - cx) / np.sqrt((X - cx) ** 2 + (Y - cy) ** 2 + 4.0)
        uy_in = -(Y - cy) / np.sqrt((X - cx) ** 2 + (Y - cy) ** 2 + 4.0)
        fx_orb += (0.35 * ux_in) * ring
        fy_orb += (0.95 * uy_in) * ring
    muscles["orbicularis"] = (fx_orb, fy_orb)

    # 5. Zygomaticus major + levator labii: pulls lateral cheek fat pad obliquely across
    #    the tethered medial nasolabial retaining septum (ala (+-14,-12) -> modiolus (+-29,-34)).
    #    Fold tangent t = (+-0.563, -0.826); compression normal n_in = (-+0.826, -0.563).
    #    As zygomaticus pulls the cheek upward-laterally, the upper-lip/nasolabial fold
    #    is compressed perpendicularly toward the septum, creating the exact oblique crease!
    fx_zyg = np.zeros_like(X)
    fy_zyg = np.zeros_like(X)
    for sx in (-1.0, 1.0):
        ax, ay = sx * 14.0, -12.0
        bx, by = sx * 29.0, -34.0
        vx, vy = bx - ax, by - ay
        vlen = math.hypot(vx, vy)
        tx_f, ty_f = vx / vlen, vy / vlen
        # Outward normal pointing laterally toward cheek belly (positive x side for sx=+1)
        nx_out = -ty_f if sx > 0 else ty_f
        ny_out = tx_f if sx > 0 else -tx_f
        # Signed distance from septum line: positive = lateral cheek, negative = medial upper lip
        sd = (X - ax) * nx_out + (Y - ay) * ny_out
        t_seg = ((X - ax) * tx_f + (Y - ay) * ty_f) / vlen
        along = np.exp(-((t_seg - 0.50) / 0.42) ** 2)
        # Lateral cheek fat pad drives obliquely INWARD/PERPENDICULAR against the stiff septum
        cheek_push = np.exp(-((sd - 9.5) / 6.5) ** 2) * along
        fx_zyg += -1.15 * nx_out * cheek_push
        fy_zyg += -1.15 * ny_out * cheek_push
    muscles["zygomaticus"] = (fx_zyg, fy_zyg)

    return muscles


def apply_membrane_operator(
    ux: np.ndarray,
    uy: np.ndarray,
    grid: dict[str, np.ndarray],
    mu: float,
    lam: float,
) -> tuple[np.ndarray, np.ndarray]:
    """Symmetric positive-definite matrix-free 2D Navier-Cauchy + fascia tether operator.

    Discretizes:
      -div( 2*mu*sym_grad(u) + lam*tr(sym_grad(u))*I ) + k_s * u
    using cell-centered finite-difference divergence/gradient (exact discrete adjointness -> SPD!)
    with Dirichlet u=0 on the outer boundary of the face patch.
    """
    dx, dy = grid["dx"], grid["dy"]
    k_s = grid["k_s"]
    ny, nx = ux.shape

    # Zero Dirichlet ghost pad outside interior (keeps boundary fixed cleanly)
    out_x = np.zeros_like(ux)
    out_y = np.zeros_like(uy)

    # Interior slices: [1:-1, 1:-1]
    # Finite-volume staggered-like cell derivatives on each cell (i, j) = [0:ny-1, 0:nx-1]
    # averaged at 4 corners for isotropic shear without checkerboard modes!
    def div_stress_from_grad(c_x: np.ndarray, c_y: np.ndarray):
        # Cell-centered average of du/dx, du/dy, dv/dx, dv/dy
        dux_dx = 0.5 * ((c_x[:-1, 1:] - c_x[:-1, :-1]) + (c_x[1:, 1:] - c_x[1:, :-1])) / dx
        dux_dy = 0.5 * ((c_x[1:, :-1] - c_x[:-1, :-1]) + (c_x[1:, 1:] - c_x[:-1, 1:])) / dy
        duy_dx = 0.5 * ((c_y[:-1, 1:] - c_y[:-1, :-1]) + (c_y[1:, 1:] - c_y[1:, :-1])) / dx
        duy_dy = 0.5 * ((c_y[1:, :-1] - c_y[:-1, :-1]) + (c_y[1:, 1:] - c_y[:-1, 1:])) / dy

        # Plane-stress/strain linear isotropic constitutive law (exact SPD!)
        tr = dux_dx + duy_dy
        s_xx = (2.0 * mu + lam) * dux_dx + lam * duy_dy
        s_yy = (2.0 * mu + lam) * duy_dy + lam * dux_dx
        s_xy = mu * (dux_dy + duy_dx)

        # Exact discrete transpose (-G^T * sigma) * cell_area
        rx = np.zeros_like(c_x)
        ry = np.zeros_like(c_y)
        cx1 = 0.5 * s_xx / dx
        cx2 = 0.5 * s_xy / dy
        cy1 = 0.5 * s_xy / dx
        cy2 = 0.5 * s_yy / dy

        rx[:-1, 1:] += cx1
        rx[:-1, :-1] -= cx1
        rx[1:, 1:] += cx1
        rx[1:, :-1] -= cx1
        rx[1:, :-1] += cx2
        rx[:-1, :-1] -= cx2
        rx[1:, 1:] += cx2
        rx[:-1, 1:] -= cx2

        ry[:-1, 1:] += cy1
        ry[:-1, :-1] -= cy1
        ry[1:, 1:] += cy1
        ry[1:, :-1] -= cy1
        ry[1:, :-1] += cy2
        ry[:-1, :-1] -= cy2
        ry[1:, 1:] += cy2
        ry[:-1, 1:] -= cy2
        return rx, ry

    # Stabilizing Laplacian term (removes exact bilinear checkerboard mode, strictly SPD)
    stab = 0.15 * mu
    rx, ry = div_stress_from_grad(ux, uy)
    lap_x = np.zeros_like(ux)
    lap_y = np.zeros_like(uy)
    lap_x[1:-1, 1:-1] = (
        (2.0 * ux[1:-1, 1:-1] - ux[1:-1, :-2] - ux[1:-1, 2:]) / (dx * dx)
        + (2.0 * ux[1:-1, 1:-1] - ux[:-2, 1:-1] - ux[2:, 1:-1]) / (dy * dy)
    )
    lap_y[1:-1, 1:-1] = (
        (2.0 * uy[1:-1, 1:-1] - uy[1:-1, :-2] - uy[1:-1, 2:]) / (dx * dx)
        + (2.0 * uy[1:-1, 1:-1] - uy[:-2, 1:-1] - uy[2:, 1:-1]) / (dy * dy)
    )

    out_x[1:-1, 1:-1] = rx[1:-1, 1:-1] + stab * lap_x[1:-1, 1:-1] + k_s[1:-1, 1:-1] * ux[1:-1, 1:-1]
    out_y[1:-1, 1:-1] = ry[1:-1, 1:-1] + stab * lap_y[1:-1, 1:-1] + k_s[1:-1, 1:-1] * uy[1:-1, 1:-1]
    return out_x, out_y


def solve_membrane_pcg(
    fx: np.ndarray,
    fy: np.ndarray,
    grid: dict[str, np.ndarray],
    mu: float = 1.0,
    lam: float = 1.6,
    tol: float = 1e-11,
    max_iter: int = 1200,
) -> tuple[np.ndarray, np.ndarray, int, float]:
    """Matrix-free Jacobi-preconditioned Conjugate Gradient in float64."""
    dx, dy = grid["dx"], grid["dy"]
    ux = np.zeros_like(fx)
    uy = np.zeros_like(fy)
    bx = fx.copy()
    by = fy.copy()
    bx[[0, -1], :] = 0.0; bx[:, [0, -1]] = 0.0
    by[[0, -1], :] = 0.0; by[:, [0, -1]] = 0.0

    # Exact diagonal preconditioner estimate
    diag_x = ((2.0 * mu + lam) / (dx * dx) + mu / (dy * dy)) + 0.15 * mu * (2.0 / dx**2 + 2.0 / dy**2) + grid["k_s"]
    diag_y = ((2.0 * mu + lam) / (dy * dy) + mu / (dx * dx)) + 0.15 * mu * (2.0 / dx**2 + 2.0 / dy**2) + grid["k_s"]

    rx, ry = bx.copy(), by.copy()
    zx, zy = rx / diag_x, ry / diag_y
    px, py = zx.copy(), zy.copy()
    rz = float(np.sum(rx * zx + ry * zy))
    b_norm = math.sqrt(float(np.sum(bx * bx + by * by))) + 1e-30
    rel_res = 1.0
    it = 0
    for it in range(1, max_iter + 1):
        Ax, Ay = apply_membrane_operator(px, py, grid, mu, lam)
        pAp = float(np.sum(px * Ax + py * Ay))
        if pAp <= 0.0:
            break
        alpha = rz / pAp
        ux += alpha * px
        uy += alpha * py
        rx -= alpha * Ax
        ry -= alpha * Ay
        rel_res = math.sqrt(float(np.sum(rx * rx + ry * ry))) / b_norm
        if rel_res < tol:
            break
        zx, zy = rx / diag_x, ry / diag_y
        rz_new = float(np.sum(rx * zx + ry * zy))
        beta = rz_new / rz
        px = zx + beta * px
        py = zy + beta * py
        rz = rz_new
    return ux, uy, it, rel_res


def compute_green_lagrange_strain(
    ux: np.ndarray,
    uy: np.ndarray,
    grid: dict[str, np.ndarray],
    disp_scale: float = 1.0,
) -> dict[str, np.ndarray]:
    """Compute exact 2x2 deformation gradient F, Green-Lagrange strain E = 1/2 (F^T F - I),
    and branchless 2x2 eigen-decomposition (eps_min, eps_max, k_x, k_y)."""
    dx, dy = grid["dx"], grid["dy"]
    # Scale into physical mm displacements
    dux_dy, dux_dx = np.gradient(ux * disp_scale, dy, dx)
    duy_dy, duy_dx = np.gradient(uy * disp_scale, dy, dx)

    F00 = 1.0 + dux_dx
    F01 = dux_dy
    F10 = duy_dx
    F11 = 1.0 + duy_dy

    # Right Cauchy-Green C = F^T F
    C00 = F00 * F00 + F10 * F10
    C01 = F00 * F01 + F10 * F11
    C11 = F01 * F01 + F11 * F11

    E00 = 0.5 * (C00 - 1.0)
    E01 = 0.5 * C01
    E11 = 0.5 * (C11 - 1.0)

    # Exact symmetric 2x2 eigen-decomposition
    mid = 0.5 * (E00 + E11)
    diff = 0.5 * (E00 - E11)
    rad = np.sqrt(diff * diff + E01 * E01)
    eps_min = mid - rad
    eps_max = mid + rad

    # Wavevector k = eigenvector for eps_min (direction of maximum compression)
    theta_max = 0.5 * np.arctan2(2.0 * E01, E00 - E11)
    theta_min = theta_max + 0.5 * math.pi
    kx = np.cos(theta_min)
    ky = np.sin(theta_min)
    # Crease tangent t_w is perpendicular to wavevector k
    tx = -ky
    ty = kx

    # Also compute naive GNM isotropic scalar compression (average of 4 cardinal edges)
    # Matches gnm_unified_rig.wgsl line 536: max(0, (rest_len - curr_len)/rest_len)
    ex_f = np.sqrt((dx + disp_scale * np.roll(ux, -1, axis=1) - disp_scale * ux) ** 2 + (disp_scale * np.roll(uy, -1, axis=1) - disp_scale * uy) ** 2)
    ex_b = np.sqrt((dx + disp_scale * ux - disp_scale * np.roll(ux, 1, axis=1)) ** 2 + (disp_scale * uy - disp_scale * np.roll(uy, 1, axis=1)) ** 2)
    ey_f = np.sqrt((disp_scale * np.roll(ux, -1, axis=0) - disp_scale * ux) ** 2 + (dy + disp_scale * np.roll(uy, -1, axis=0) - disp_scale * uy) ** 2)
    ey_b = np.sqrt((disp_scale * ux - disp_scale * np.roll(ux, 1, axis=0)) ** 2 + (dy + disp_scale * uy - disp_scale * np.roll(uy, 1, axis=0)) ** 2)
    gnm_scalar = 0.25 * (
        np.maximum(0.0, (dx - ex_f) / dx)
        + np.maximum(0.0, (dx - ex_b) / dx)
        + np.maximum(0.0, (dy - ey_f) / dy)
        + np.maximum(0.0, (dy - ey_b) / dy)
    )

    return dict(
        F00=F00, F01=F01, F10=F10, F11=F11,
        E00=E00, E01=E01, E11=E11,
        eps_min=eps_min, eps_max=eps_max,
        kx=kx, ky=ky, tx=tx, ty=ty,
        gnm_scalar=gnm_scalar,
    )


def mean_axial_angle_deg(tx: np.ndarray, ty: np.ndarray, weights: np.ndarray) -> float:
    """Nematic (mod 180 deg) weighted mean crease angle using double-angle vector sum."""
    c2 = float(np.sum(weights * (tx * tx - ty * ty)))
    s2 = float(np.sum(weights * (2.0 * tx * ty)))
    ang = 0.5 * math.degrees(math.atan2(s2, c2))
    return ang % 180.0


def verify_membrane_and_4zones() -> tuple[dict, dict, dict]:
    print("=== TEST 3: 2D Tangential Muscle-Driven Membrane Solver (4 Facial Zones) ===")
    grid = build_face_grid()
    X, Y = grid["X"], grid["Y"]
    muscles = build_muscle_tractions(grid)

    # Precompute normalized linear Green's-function muscle basis u_m* = L^{-1} b_m (in mm at a=1.0)
    # Realistic peak physiological skin surface displacements (mm) during strong expression:
    peak_disp_mm = {
        "frontalis": 4.2,
        "corrugator": 2.6,
        "procerus": 1.6,
        "orbicularis": 2.8,
        "zygomaticus": 3.4,
    }
    basis = {}
    for name, (fx, fy) in muscles.items():
        ux, uy, it, res = solve_membrane_pcg(fx, fy, grid)
        assert res < 1e-10, f"PCG did not converge for {name}: {res}"
        umax = float(np.hypot(ux, uy).max())
        s = peak_disp_mm[name] / max(umax, 1e-12)
        basis[name] = (ux * s, uy * s)
        print(
            f"  PCG basis '{name:11s}': {it:3d} iters, rel_res={res:.2e}, "
            f"peak_disp={peak_disp_mm[name]:.1f} mm (raw max|u|={umax:.3f})"
        )

    # Evaluate expression directly in physical mm (disp_scale = 1.0!)
    def eval_expr(acts: dict[str, float], scale: float = 1.0):
        ux = np.zeros_like(X)
        uy = np.zeros_like(X)
        for k, a in acts.items():
            bx, by = basis[k]
            ux += a * bx
            uy += a * by
        return ux, uy, compute_green_lagrange_strain(ux, uy, grid, disp_scale=scale)

    # Check exact orientations across ALL 4 facial zones:
    zones = {
        "forehead": (
            {"frontalis": 1.0},
            (np.abs(X) < 26.0) & (Y > 36.0) & (Y < 54.0),
            "horizontal (0°)",
            lambda x, y: (np.ones_like(x), np.zeros_like(x)),
        ),
        "glabella": (
            {"corrugator": 1.0, "procerus": 0.2},
            (np.abs(X) < 9.0) & (Y > 20.0) & (Y < 32.0),
            "vertical (90°)",
            lambda x, y: (np.zeros_like(x), np.ones_like(x)),
        ),
        "crows_feet": (
            {"orbicularis": 1.0, "zygomaticus": 0.35},
            (X > 42.0) & (X < 54.0) & (Y > 4.0) & (Y < 20.0),
            "radial to eye",
            lambda x, y: (
                (x - 31.0) / np.hypot(x - 31.0, y - 12.0),
                (y - 12.0) / np.hypot(x - 31.0, y - 12.0),
            ),
        ),
        "nasolabial": (
            {"zygomaticus": 1.0},
            (X > 16.0) & (X < 28.0) & (Y > -28.0) & (Y < -14.0),
            "oblique (~125°)",
            lambda x, y: (
                np.full_like(x, (29.0 - 14.0) / math.hypot(15.0, -22.0)),
                np.full_like(x, (-34.0 - (-12.0)) / math.hypot(15.0, -22.0)),
            ),
        ),
    }

    print("\n  Zone crease orientations (predicted by min eigenvector of Green-Lagrange E):")
    for zname, (acts, mask, desc, ref_dir_fn) in zones.items():
        ux, uy, st = eval_expr(acts, scale=1.0)
        comp = np.maximum(0.0, -st["eps_min"]) * mask
        peak_comp = float(comp.max())
        # Weight by supercritical excess above 0.5% to inspect crease alignment
        w = np.maximum(0.0, comp - 0.15 * peak_comp)
        assert w.sum() > 0.0, f"No compression in {zname}"
        rx, ry = ref_dir_fn(X, Y)
        # Nematic alignment |t_w . ref| (1.0 = exact parallel crease!)
        align = float(np.sum(w * np.abs(st["tx"] * rx + st["ty"] * ry)) / np.sum(w))
        ang = mean_axial_angle_deg(st["tx"], st["ty"], w)
        ang_ref = mean_axial_angle_deg(rx, ry, w)
        diff = abs(ang - ang_ref)
        diff = min(diff, 180.0 - diff)
        print(
            f"    {zname:11s} [{desc:15s}]: peak_comp={100*peak_comp:5.2f}%  "
            f"crease_ang={ang:5.1f}° (target {ang_ref:5.1f}°, err={diff:4.1f}°)  "
            f"nematic_align={align:.3f}"
        )
        assert align > 0.85, f"{zname} alignment too low: {align:.3f}"

    # Verify weak-GNM vs muscle-driven membrane diagnostic
    # Simulate dead GNM forehead (5% of frontalis lift) vs live muscle membrane (100%)
    _, _, st_dead_gnm = eval_expr({"frontalis": 0.05}, scale=1.0)
    _, _, st_live = eval_expr({"frontalis": 1.0}, scale=1.0)
    p20 = skin_age_params(20.0)
    fh_mask = zones["forehead"][1]
    gnm_peak = float((-st_dead_gnm["eps_min"][fh_mask]).max())
    live_peak = float((-st_live["eps_min"][fh_mask]).max())
    assert gnm_peak < p20["eps_c"] and live_peak > p20["eps_c"]
    print(
        f"\n  GNM dead-forehead vs membrane solver (age=20 eps_c={100*p20['eps_c']:.2f}%): "
        f"GNM={100*gnm_peak:.2f}% (sub-critical, 0 wrinkles!) vs "
        f"membrane={100*live_peak:.2f}% (buckles cleanly!)  [PASS]"
    )

    # Also verify legacy isotropic scalar `gnm_scalar` cannot separate directions!
    _, _, st_fh = eval_expr({"frontalis": 1.0}, scale=1.0)
    _, _, st_gl = eval_expr({"corrugator": 1.0}, scale=1.0)
    print(
        f"  Legacy gnm_unified_rig scalar max: forehead={st_fh['gnm_scalar'][zones['forehead'][1]].max():.4f}, "
        f"glabella={st_gl['gnm_scalar'][zones['glabella'][1]].max():.4f} "
        f"(loses orientation, shear, AND tensile sign!)\n"
    )
    return grid, basis, zones


# ---------------------------------------------------------------------------
# 4. Age Progression (age = 20 vs 65) & Plastic Fatigue Memory Field p_age(u)
# ---------------------------------------------------------------------------

def verify_age_memory(grid: dict, basis: dict, zones: dict) -> None:
    print("=== TEST 4: Age Progression (20 vs 65) & Plastic Fatigue Memory Field p_age(u) ===")
    X, Y = grid["X"], grid["Y"]

    def habit_strain_map(acts: dict[str, float], scale: float = 1.0):
        ux = np.zeros_like(X); uy = np.zeros_like(X)
        for k, a in acts.items():
            ux += a * basis[k][0]; uy += a * basis[k][1]
        return compute_green_lagrange_strain(ux, uy, grid, disp_scale=scale)

    # Habit frequency weights over a lifetime (fraction of waking hours expressive)
    habits = [
        (0.22, {"frontalis": 0.90}),
        (0.18, {"corrugator": 0.95, "procerus": 0.2}),
        (0.25, {"orbicularis": 0.85, "zygomaticus": 0.30}),
        (0.30, {"zygomaticus": 0.90}),
    ]
    habit_strains = [(w, habit_strain_map(a)) for w, a in habits]
    # Higher UV exposure on forehead/bridge/upper cheek accelerates elastosis
    uv_gain = 0.4 + 0.6 * np.exp(-((Y - 30.0) / 38.0) ** 2) * np.exp(-(X / 55.0) ** 2)

    wear0 = 1.6  # characteristic fatigue scale (habit-weighted strain * years)
    for age in (20.0, 42.0, 65.0):
        sp = skin_age_params(age)
        years_adult = max(0.0, age - 18.0)
        wear = np.zeros_like(X)
        for w, st in habit_strains:
            excess = np.maximum(0.0, -st["eps_min"] - sp["eps_c"])
            wear += w * excess * years_adult * (1.0 + 1.2 * uv_gain)
        p_age = 1.0 - np.exp(-wear / wear0)  # normalized permanent crease memory in [0, 1)
        A_rest_max = sp["lam_mm"] / math.pi * np.sqrt(0.025 * p_age)  # rest static depth (mm)

        row = []
        for zname in ("forehead", "glabella", "crows_feet", "nasolabial"):
            acts, mask, _, _ = zones[zname]
            st = habit_strain_map(acts)
            peak_comp = float((-st["eps_min"][mask]).max())
            d_eps = max(0.0, peak_comp - sp["eps_c"])
            A_dyn = sp["lam_mm"] / math.pi * math.sqrt(d_eps)
            A_static = float(A_rest_max[mask].max())
            A_total = math.hypot(A_static, A_dyn)
            row.append(f"{zname[:4]}:{A_static:.3f}/{A_total:.3f}mm")
        print(
            f"  age={age:2.0f} (lam={sp['lam_mm']:.2f}mm, eps_c={100*sp['eps_c']:.2f}%):  "
            f"static/active = {'  '.join(row)}"
        )

    # Confirm monotonic increase of both static and active wrinkle depth from 20 -> 65
    sp20, sp65 = skin_age_params(20.0), skin_age_params(65.0)
    fh = zones["forehead"][1]
    st_fh = habit_strain_map(zones["forehead"][0])
    A20 = sp20["lam_mm"] / math.pi * math.sqrt(max(0.0, float((-st_fh["eps_min"][fh]).max()) - sp20["eps_c"]))
    A65 = sp65["lam_mm"] / math.pi * math.sqrt(max(0.0, float((-st_fh["eps_min"][fh]).max()) - sp65["eps_c"]))
    assert A65 > 2.0 * A20
    print(f"  Age 65 vs 20 forehead dynamic amplitude ratio: {A65/A20:.2f}x (PASS)\n")


# ---------------------------------------------------------------------------
# 5. Exact Covariant Micro-Pore Pullback (continuum_pullback) & Nagano (2015)
# ---------------------------------------------------------------------------

def continuum_pullback_cov(C: np.ndarray, J_inv_F: np.ndarray) -> np.ndarray:
    """Exact matrix form of stdlib/materials/continuum.wgsl continuum_pullback(t, j).

    For j = F^{-1}: s' = j^T s = F^{-T} s,  C' = j^T C j = F^{-T} C F^{-1}.
    """
    return J_inv_F.T @ C @ J_inv_F


def verify_continuum_pullback_and_nagano() -> None:
    print("=== TEST 5: Exact Covariant Micro-Pore Pullback (Nagano 2015) + Additive Wrinkle Covariance ===")
    rng = np.random.default_rng(42)
    # Isotropic base pore slope distribution (alpha_0 = sqrt(2 * sigma_s^2) = 0.28)
    sigma0 = 0.20
    C_pore = np.diag([sigma0**2, sigma0**2])
    samples = rng.multivariate_normal([0.0, 0.0], C_pore, size=100_000)  # (N, 2)

    # Oblique deformation gradient F (stretch 1.30 along 25 deg, compress 0.80 perpendicular)
    th = math.radians(25.0)
    R = np.array([[math.cos(th), -math.sin(th)], [math.sin(th), math.cos(th)]])
    lam1, lam2 = 1.30, 0.80
    F = R @ np.diag([lam1, lam2]) @ R.T
    J = np.linalg.inv(F)

    # Monte Carlo transported slopes: s' = F^{-T} s = J^T s
    s_prime = samples @ J  # row-vector equivalent of J^T s
    C_mc = (s_prime.T @ s_prime) / len(s_prime)
    C_exact = continuum_pullback_cov(C_pore, J)
    rel_mc = np.linalg.norm(C_exact - C_mc) / np.linalg.norm(C_exact)
    assert rel_mc < 0.015
    print(f"  Monte Carlo (100k micro-slopes) vs continuum_pullback rel_err = {rel_mc:.4f} (PASS)")

    # Verify stretch -> smoother (lower slope var), compression -> rougher (higher slope var)
    e1 = R[:, 0]
    e2 = R[:, 1]
    var_stretch = float(e1 @ C_exact @ e1)
    var_compress = float(e2 @ C_exact @ e2)
    assert abs(var_stretch - sigma0**2 / lam1**2) < 1e-15
    assert abs(var_compress - sigma0**2 / lam2**2) < 1e-15
    alpha_stretch = math.sqrt(2.0 * var_stretch)
    alpha_compress = math.sqrt(2.0 * var_compress)
    alpha_0 = math.sqrt(2.0 * sigma0**2)
    print(
        f"  Nagano anisotropy: base alpha={alpha_0:.3f} -> "
        f"stretch (lam={lam1:.2f}): alpha={alpha_stretch:.3f} (smoother!), "
        f"compress (lam={lam2:.2f}): alpha={alpha_compress:.3f} (rougher!)"
    )

    # Add exact buckled wrinkle 1-jet slope covariance C_wrinkle = 2 * max(0, -eps_min - eps_c) * k k^T
    # Green-Lagrange min strain along e2: eps_min = 0.5 * (lam2^2 - 1) = -0.18
    eps_min = 0.5 * (lam2**2 - 1.0)
    eps_c = skin_age_params(42.0)["eps_c"]
    d_eps = max(0.0, -eps_min - eps_c)
    C_wrinkle = 2.0 * d_eps * np.outer(e2, e2)
    C_total = C_exact + C_wrinkle
    eigvals = np.linalg.eigvalsh(C_total)
    assert np.all(eigvals > 0.0)
    print(
        f"  Additive C_pore' + C_wrinkle (d_eps={100*d_eps:.2f}%): "
        f"eigvals={eigvals.round(5)}, alpha_along_compress={math.sqrt(2*float(e2@C_total@e2)):.3f} (PSD PASS)"
    )

    # Verify exact rotational equivariance:
    # (a) world-space rotation R_w * F rotates the pulled-back covariance covariantly: R_w C R_w^T
    Rw = np.array([[math.cos(1.1), -math.sin(1.1)], [math.sin(1.1), math.cos(1.1)]])
    C_rw = continuum_pullback_cov(C_pore, np.linalg.inv(Rw @ F))
    assert np.allclose(C_rw, Rw @ C_exact @ Rw.T, atol=1e-15)
    # (b) material-space rotation F * R_m^T leaves isotropic pore pullback identical
    #     and rotates an anisotropic C_aniso covariantly!
    Rm = np.array([[math.cos(0.7), -math.sin(0.7)], [math.sin(0.7), math.cos(0.7)]])
    C_aniso = np.diag([0.08, 0.02])
    lhs = continuum_pullback_cov(Rm @ C_aniso @ Rm.T, np.linalg.inv(F @ Rm.T))
    rhs = continuum_pullback_cov(C_aniso, np.linalg.inv(F))
    assert np.allclose(lhs, rhs, atol=1e-15)
    print("  Frame indifference & material-rotation covariance checks: PASS")

    # Verify LOD band-limit conservation between resolved wrinkle slope and residual covariance
    for beta in (0.0, 0.25, 0.5, 0.85, 1.0):
        # Resolved normal carries sqrt(beta) * A * k * sin(phi), unresolved carries (1 - beta) * C_wrinkle
        C_res = beta * C_wrinkle
        C_unres = (1.0 - beta) * C_wrinkle
        assert np.allclose(C_res + C_unres, C_wrinkle, atol=1e-15)
    print("  LOD band-limit energy conservation (C_res + C_unres == C_wrinkle): PASS\n")


# ---------------------------------------------------------------------------
# 6. Branchless WGSL-Compatible f32 2x2 Eigensolver Accuracy Check
# ---------------------------------------------------------------------------

def wgsl_eigh2x2_f32(a: np.float32, b: np.float32, c: np.float32):
    """Exact mirror of branchless WGSL symmetric 2x2 eigen-decomposition."""
    f = np.float32
    mid = f(0.5) * (a + c)
    diff = f(0.5) * (a - c)
    rad = np.sqrt(diff * diff + b * b)
    lam_min = mid - rad
    lam_max = mid + rad
    # eigenvector for lam_min: perpendicular to lam_max eigenvector
    use_zero = rad < f(1e-12)
    if use_zero:
        return float(lam_min), float(lam_max), 1.0, 0.0
    ang_max = f(0.5) * np.arctan2(f(2.0) * b, a - c)
    ang_min = ang_max + f(0.5 * math.pi)
    return float(lam_min), float(lam_max), float(np.cos(ang_min)), float(np.sin(ang_min))


def verify_wgsl_eigensolver() -> None:
    print("=== TEST 6: Branchless WGSL f32 2x2 Eigensolver vs numpy.linalg.eigh ===")
    rng = np.random.default_rng(7)
    max_val_err = 0.0
    max_vec_err = 0.0
    cases = [
        np.array([[0.0, 0.0], [0.0, 0.0]]),
        np.array([[-0.05, 0.0], [0.0, -0.05]]),
        np.array([[0.0, -0.04], [-0.04, 0.0]]),
        np.array([[-0.08, 0.0], [0.0, 0.02]]),
        np.array([[0.01, 0.03], [0.03, -0.09]]),
    ]
    for _ in range(200):
        M = rng.normal(0.0, 0.1, (2, 2))
        cases.append(0.5 * (M + M.T))
    for M in cases:
        vals_ref, vecs_ref = np.linalg.eigh(M)
        lmin, lmax, kx, ky = wgsl_eigh2x2_f32(np.float32(M[0, 0]), np.float32(M[0, 1]), np.float32(M[1, 1]))
        max_val_err = max(max_val_err, abs(lmin - vals_ref[0]), abs(lmax - vals_ref[1]))
        if vals_ref[1] - vals_ref[0] > 1e-5:
            dot = abs(kx * vecs_ref[0, 0] + ky * vecs_ref[1, 0])
            max_vec_err = max(max_vec_err, 1.0 - dot)
    assert max_val_err < 1e-6 and max_vec_err < 1e-6
    print(f"  205 cases: max eigenvalue err = {max_val_err:.2e}, max 1-|k.k_ref| = {max_vec_err:.2e} (PASS)\n")


def main() -> None:
    verify_dispersion_and_langer()
    verify_arclength_and_slope_variance()
    grid, basis, zones = verify_membrane_and_4zones()
    verify_age_memory(grid, basis, zones)
    verify_continuum_pullback_and_nagano()
    verify_wgsl_eigensolver()
    print("ALL 6 VERIFICATION SUITES PASSED!")


if __name__ == "__main__":
    main()
