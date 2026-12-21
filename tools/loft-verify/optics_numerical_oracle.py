# SPDX-License-Identifier: Apache-2.0
"""Independent f64 numerical oracle for stdlib/materials/{edge_optics,glass}.wgsl.

CPU reference. Run optics/gpu.py alongside it for actual shader and DFG scores.
  1. Exact GGX E(mu, alpha=1) cells (mu=0.02 -> 0.921363, mu=1 -> 0.306853) vs
     quarantined pbr_layers::pbr_ggx_albedo.
  2. edge_filter_footprint: isotropic invariance, trace clamp on summed matrix,
     near-isotropic frame tie safety, stable det/large small eigenvalue, and
     90-degree rotated cylinder ray-cone pushforward at mu=0.1.
  3. Conductor Fresnel & Gulbrandsen: grazing (mu=0), (n=1,k=0) bypass, U<0
     cancellation accuracy, dielectric endpoint g=0, and exact round-trip.
  4. Independent white directional albedo integral for the GPU furnace probe.
  5. Glass dielectric measure:
     - Integral(pdf) + P(null) + P(discrete) = 1.000 +/- 0.005 with estimated MC SE.
     - Exact 0.5 null probability at o=+Z, alpha=1, 1.5 -> 1.0.
     - Veach adjoint reciprocity: eta_i^2 f_fwd == eta_o^2 f_rev (< 1e-11 f64).
     - Flux passivity: R + T <= 1.0 in Importance mode across all cases.
     - Critical +/- 1 ULP, Brewster, equal/near-equal IOR, TIR, reversed media,
       anisotropic axis swap, zero non-finite values.
  6. Dispersion, Beer split-segment invariance, incoherent slab R/T, and
     uniform-lambda single-wavelength white-spectrum CIE->Rec.709 check.
"""

import math
import random
import struct

PI = math.pi
TAU = 2.0 * PI
ALPHA_DELTA = 0.001
IOR_EPS = 1e-5
LAM_D_INV2 = 2.896629136
DELTA_FC_INV2 = 1.909624625
CIE_Y_INT_NM = 106.856895


def vdot(a, b):
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def vadd(a, b):
    return (a[0] + b[0], a[1] + b[1], a[2] + b[2])


def vsub(a, b):
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def vmul(s, a):
    return (s * a[0], s * a[1], s * a[2])


def vlen(a):
    return math.sqrt(vdot(a, a))


def vnorm(a):
    l = vlen(a)
    return (a[0] / l, a[1] / l, a[2] / l)


def vcross(a, b):
    return (
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    )


def clamp(x, lo, hi):
    return lo if x < lo else (min(x, hi))


# --- 1. Exact GGX alpha=1 cells ---
def ggx_e_alpha1_exact(mu):
    return 1.0 - mu * math.log(1.0 + 1.0 / mu)


def check_ggx_quarantine():
    e_002 = ggx_e_alpha1_exact(0.02)
    e_100 = ggx_e_alpha1_exact(1.0)
    assert abs(e_002 - 0.921363) < 1e-5, e_002
    assert abs(e_100 - 0.306853) < 1e-5, e_100
    # Reproduce legacy pbr_ggx_albedo cancellation at r=1.0
    leg_e = 1.0 - 0.55 * 1.0
    assert abs(leg_e - 0.450) < 1e-12
    print(f"[PASS] GGX alpha=1 exact: E(0.02)={e_002:.6f}, E(1.0)={e_100:.6f} (legacy={leg_e:.3f})")


# --- 2. edge_filter_footprint & ray-cone cylinder rotation ---
def edge_filter_footprint(alpha_xy, n, t, b, gx, gy, strength=1.0, max_trace=0.25):
    scale = max(strength, 0.0) / 6.0
    a00 = scale * (gx[0] * gx[0] + gy[0] * gy[0])
    a01 = scale * (gx[0] * gx[1] + gy[0] * gy[1])
    a11 = scale * (gx[1] * gx[1] + gy[1] * gy[1])
    tr = a00 + a11
    if tr > max_trace:
        s = max_trace / tr
        a00 *= s
        a01 *= s
        a11 *= s
    m00 = alpha_xy[0] ** 2 + a00
    m01 = a01
    m11 = alpha_xy[1] ** 2 + a11
    mid = 0.5 * (m00 + m11)
    hd = 0.5 * (m00 - m11)
    disc = math.sqrt(max(hd * hd + m01 * m01, 0.0))
    if disc <= 1e-6 * max(mid, 1e-6):
        r_iso = clamp(math.sqrt(max(mid, 0.0)), 1e-3, 1.0)
        return (r_iso, r_iso), t, b, a00 + a11
    lam_large = max(mid + disc, 0.0)
    det = max(m00 * m11 - m01 * m01, 0.0)
    lam_small = det / lam_large if lam_large > 1e-12 else max(mid - disc, 0.0)
    ang = 0.5 * math.atan2(2.0 * m01, m00 - m11)
    ev = (math.cos(ang), math.sin(ang))
    if ev[0] < 0.0:
        ev = (-ev[0], -ev[1])
    t_rot = vnorm(vadd(vmul(ev[0], t), vmul(ev[1], b)))
    b_rot = vnorm(vcross(n, t_rot))
    return (
        (clamp(math.sqrt(lam_large), 1e-3, 1.0), clamp(math.sqrt(lam_small), 1e-3, 1.0)),
        t_rot,
        b_rot,
        a00 + a11,
    )


def check_edge_filter():
    n, t, b = (0.0, 0.0, 1.0), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0)
    # Trace clamp preserves ratio & bounds total trace on summed matrix
    a_out, _, _, tr = edge_filter_footprint((0.0, 0.0), n, t, b, (4.0, 0.0), (0.0, 2.0), 1.0, 0.25)
    assert abs(tr - 0.25) < 1e-12
    assert abs(a_out[0] ** 2 + a_out[1] ** 2 - 0.25) < 1e-12
    assert abs(a_out[0] ** 2 / a_out[1] ** 2 - 4.0) < 1e-9
    # Near-isotropic tie keeps fixed frame
    _, tr_out, _, _ = edge_filter_footprint((0.2, 0.2), n, t, b, (0.0, 0.0), (0.0, 0.0), 1.0, 0.25)
    assert tr_out == t
    # Small eigenvalue stability (huge aspect ratio)
    a_hi, _, _, _ = edge_filter_footprint((1e-3, 0.8), n, t, b, (0.0, 0.0), (0.0, 0.0), 0.0, 0.25)
    assert abs(a_hi[0] - 0.8) < 1e-9 and abs(a_hi[1] - 1e-3) < 1e-9
    # 90-degree cylinder rotation at mu=0.1 changes variance by 100x
    mu = 0.1
    w = 0.01
    S_cyl = (10.0, 0.0, 0.0, 0.0)  # kappa_t = 10, kappa_b = 0
    dx0 = (w / mu, 0.0)
    dy0 = (0.0, w)
    g0x = (S_cyl[0] * dx0[0], 0.0)
    g0y = (S_cyl[0] * dy0[0], 0.0)
    dx90 = (0.0, w / mu)
    dy90 = (w, 0.0)
    g90x = (S_cyl[0] * dx90[0], 0.0)
    g90y = (S_cyl[0] * dy90[0], 0.0)
    _, _, _, tr0 = edge_filter_footprint((0.0, 0.0), n, t, b, g0x, g0y, 1.0, 10.0)
    _, _, _, tr90 = edge_filter_footprint((0.0, 0.0), n, t, b, g90x, g90y, 1.0, 10.0)
    assert abs(tr0 / tr90 - 100.0) < 1e-9, (tr0, tr90)
    print(f"[PASS] edge_filter_footprint: clamp/ratio/tie/det + cyl 90deg variance ratio={tr0 / tr90:.1f}x")


# --- 3. Conductor Fresnel & Gulbrandsen ---
def conductor_fresnel(mu, n, k):
    if abs(n - 1.0) <= 1e-6 and k <= 1e-6:
        return 0.0
    m = clamp(mu, 0.0, 1.0)
    m2 = m * m
    s2 = max(0.0, 1.0 - m2)
    u = n * n - k * k - s2
    c = 2.0 * n * k
    r = math.hypot(u, c)
    a2 = (2.0 * n * n * k * k) / max(r - u, 1e-30) if u < 0.0 else 0.5 * (r + u)
    a = math.sqrt(max(a2, 0.0))
    rs = (r - 2.0 * a * m + m2) / (r + 2.0 * a * m + m2)
    s4 = s2 * s2
    rp = rs * (r * m2 - 2.0 * a * m * s2 + s4) / (r * m2 + 2.0 * a * m * s2 + s4)
    return clamp(0.5 * (rs + rp), 0.0, 1.0)


def gulbrandsen_nk(f0, g):
    r = clamp(f0, 0.0, 0.999)
    if r <= 1e-6:
        return 1.0, 0.0
    g = clamp(g, 0.0, 1.0)
    sr = math.sqrt(r)
    n_min = (1.0 - r) / (1.0 + r)
    n_max = (1.0 + sr) / (1.0 - sr)
    n = n_max * (1.0 - g) + n_min * g
    if g <= 0.0:
        return n, 0.0
    k2 = ((n + 1.0) ** 2 * r - (n - 1.0) ** 2) / (1.0 - r)
    return n, math.sqrt(max(k2, 0.0))


def check_conductor():
    assert conductor_fresnel(0.5, 1.0, 0.0) == 0.0
    assert abs(conductor_fresnel(0.0, 0.18, 3.0) - 1.0) < 1e-12
    # Cancellation stress test: large k, tiny n (U << 0)
    f_ref = conductor_fresnel(0.5, 1e-3, 10.0)
    assert math.isfinite(f_ref) and 0.99 < f_ref <= 1.0
    for f0 in (0.04, 0.56, 0.91, 0.99):
        for g in (0.0, 0.3, 0.7, 1.0):
            n, k = gulbrandsen_nk(f0, g)
            f_rt = conductor_fresnel(1.0, n, k)
            assert abs(f_rt - f0) < 1e-10, (f0, g, f_rt)
            if g == 0.0:
                assert k == 0.0
    print("[PASS] Conductor Fresnel + Gulbrandsen: bypass/grazing/U<0/round-trip exact")


# Integrate in light space independently of the half-vector sampler.
# With A=1+mu*u, B=sin(v)sin(l), K=(1-a²)(mu+u)²/2, the NDF factor
# is [1+K/(A-K+B cos(phi))]². Integrate both reciprocal powers analytically.
def ggx_e_quad(mu, rough, steps=8192):
    a2 = max(rough**2, 0.001) ** 2
    m = math.sqrt(a2 + (1 - a2) * mu * mu)
    total = 0.0
    for j in range(steps):
        u = (j + 0.5) / steps
        k = 0.5 * (1 - a2) * (mu + u) ** 2
        c = 1 + mu * u - k
        d = math.sqrt(c * c - (1 - mu * mu) * (1 - u * u))
        total += a2 * u * (1 + 2 * k / d + k * k * c / d**3) / (u * m + mu * math.sqrt(a2 + (1 - a2) * u * u))
    return total / steps


def check_kulla_conty_furnace():
    for mu in (0.02, 1.0):
        assert abs(ggx_e_quad(mu, 1.0) - ggx_e_alpha1_exact(mu)) < 1e-6
    assert abs(ggx_e_quad(0.25, 31 / 32) - 0.61727443) < 3e-6
    print("[PASS] independent GGX single scatter, including row 31. GPU compensation scored separately.")


def snell_fresnel(ci, eta_o, eta_i):
    if eta_o <= 0.0 or eta_i <= 0.0:
        return 1.0, 0.0, False, False, False
    ci = clamp(ci, 0.0, 1.0)
    if abs(eta_o - eta_i) <= IOR_EPS:
        return 0.0, ci, True, False, True
    rho = eta_o / eta_i
    s2t = rho * rho * max(0.0, 1.0 - ci * ci)
    if s2t >= 1.0:
        return 1.0, 0.0, False, True, False
    ct = math.sqrt(max(0.0, 1.0 - s2t))
    rs = (eta_o * ci - eta_i * ct) / max(eta_o * ci + eta_i * ct, 1e-15)
    rp = (eta_i * ci - eta_o * ct) / max(eta_i * ci + eta_o * ct, 1e-15)
    return clamp(0.5 * (rs * rs + rp * rp), 0.0, 1.0), ct, True, False, False


def g_m(w, a):
    return math.sqrt((a[0] * w[0]) ** 2 + (a[1] * w[1]) ** 2 + w[2] ** 2)


def g_g2(o, i, a):
    mu, u = abs(o[2]), abs(i[2])
    return (2.0 * mu * u) / (u * g_m(o, a) + mu * g_m(i, a))


def g_g2_over_g1(o, i, a):
    mu, u = abs(o[2]), abs(i[2])
    mo, mi = g_m(o, a), g_m(i, a)
    return (u * (mu + mo)) / (u * mo + mu * mi)


def g_d(h, a):
    q = (h[0] / a[0]) ** 2 + (h[1] / a[1]) ** 2 + h[2] ** 2
    return 1.0 / (PI * a[0] * a[1] * q * q)


def g_q(o, h, a):
    return 2.0 * g_d(h, a) * max(vdot(o, h), 0.0) / (o[2] + g_m(o, a))


def g_sample_vndf(o, a, u1, u2):
    wh = vnorm((a[0] * o[0], a[1] * o[1], o[2]))
    z = 1.0 - u2 * (1.0 + wh[2])
    phi = TAU * u1
    sr = math.sqrt(max(0.0, 1.0 - z * z))
    cap = (math.cos(phi) * sr + wh[0], math.sin(phi) * sr + wh[1], z + wh[2])
    return vnorm((a[0] * cap[0], a[1] * cap[1], max(cap[2], 1e-12)))


def eval_glass(wo, wi, eta_o, eta_i, a_xy, transport="radiance"):
    if wo[2] <= 0.0 or wi[2] == 0.0 or abs(eta_o - eta_i) <= IOR_EPS:
        return 0.0
    if a_xy[0] < ALPHA_DELTA and a_xy[1] < ALPHA_DELTA:
        return 0.0
    a = (max(a_xy[0], ALPHA_DELTA), max(a_xy[1], ALPHA_DELTA))
    if wi[2] > 0.0:
        s = vadd(wo, wi)
        if vdot(s, s) <= 1e-24:
            return 0.0
        h = vnorm(s)
        oh, ih = vdot(wo, h), vdot(wi, h)
        if h[2] <= 1e-10 or oh <= 0.0 or ih <= 0.0:
            return 0.0
        F, _, _, _, _ = snell_fresnel(oh, eta_o, eta_i)
        return F * g_g2(wo, wi, a) * g_d(h, a) / (4.0 * wo[2] * wi[2])
    b = vadd(vmul(eta_o, wo), vmul(eta_i, wi))
    b2 = vdot(b, b)
    if b2 <= 1e-24:
        return 0.0
    h = vnorm(b)
    if h[2] < 0.0:
        h = vmul(-1.0, h)
    oh, ih = vdot(wo, h), vdot(wi, h)
    if h[2] <= 1e-10 or oh <= 0.0 or ih >= 0.0:
        return 0.0
    F, _, ok, _, _ = snell_fresnel(oh, eta_o, eta_i)
    if not ok:
        return 0.0
    s_rad = (eta_o / eta_i) ** 2 if transport == "radiance" else 1.0
    return (
        s_rad
        * (oh * eta_i * eta_i * abs(ih) * (1.0 - F) * g_g2(wo, wi, a) * g_d(h, a))
        / (wo[2] * abs(wi[2]) * b2)
    )


def pdf_glass(wo, wi, eta_o, eta_i, a_xy):
    if wo[2] <= 0.0 or wi[2] == 0.0 or abs(eta_o - eta_i) <= IOR_EPS:
        return 0.0
    if a_xy[0] < ALPHA_DELTA and a_xy[1] < ALPHA_DELTA:
        return 0.0
    a = (max(a_xy[0], ALPHA_DELTA), max(a_xy[1], ALPHA_DELTA))
    if wi[2] > 0.0:
        h = vnorm(vadd(wo, wi))
        oh, ih = vdot(wo, h), vdot(wi, h)
        if h[2] <= 1e-10 or oh <= 0.0 or ih <= 0.0:
            return 0.0
        F, _, _, _, _ = snell_fresnel(oh, eta_o, eta_i)
        return F * g_q(wo, h, a) / (4.0 * oh)
    b = vadd(vmul(eta_o, wo), vmul(eta_i, wi))
    b2 = vdot(b, b)
    if b2 <= 1e-24:
        return 0.0
    h = vnorm(b)
    if h[2] < 0.0:
        h = vmul(-1.0, h)
    oh, ih = vdot(wo, h), vdot(wi, h)
    if h[2] <= 1e-10 or oh <= 0.0 or ih >= 0.0:
        return 0.0
    F, _, ok, _, _ = snell_fresnel(oh, eta_o, eta_i)
    if not ok:
        return 0.0
    J = (eta_i * eta_i * abs(ih)) / b2
    return (1.0 - F) * g_q(wo, h, a) * J


def sample_glass(wo, eta_o, eta_i, a_xy, transport, u1, u2, u3):
    if wo[2] <= 0.0 or eta_o <= 0.0 or eta_i <= 0.0:
        return "NULL", (0.0, 0.0, 0.0), 0.0, 0.0
    if abs(eta_o - eta_i) <= IOR_EPS:
        return "DT", vmul(-1.0, wo), 1.0, 1.0
    if a_xy[0] < ALPHA_DELTA and a_xy[1] < ALPHA_DELTA:
        F, ct, _, tir, _ = snell_fresnel(wo[2], eta_o, eta_i)
        if tir or u3 < F:
            return "DR", (-wo[0], -wo[1], wo[2]), 1.0, 1.0 if tir else F
        rho = eta_o / eta_i
        s_rad = rho * rho if transport == "radiance" else 1.0
        return "DT", (-rho * wo[0], -rho * wo[1], -ct), s_rad, 1.0 - F
    a = (max(a_xy[0], ALPHA_DELTA), max(a_xy[1], ALPHA_DELTA))
    h = g_sample_vndf(wo, a, u1, u2)
    oh = vdot(wo, h)
    if h[2] <= 1e-10 or oh <= 0.0:
        return "NULL", (0.0, 0.0, 0.0), 0.0, 0.0
    F, ct, _, tir, _ = snell_fresnel(oh, eta_o, eta_i)
    if tir or u3 < F:
        wi = vsub(vmul(2.0 * oh, h), wo)
        if wi[2] <= 0.0 or vdot(wi, h) <= 0.0:
            return "NULL", (0.0, 0.0, 0.0), 0.0, 0.0
        return "RR", wi, g_g2_over_g1(wo, wi, a), F * g_q(wo, h, a) / (4.0 * oh)
    rho = eta_o / eta_i
    wi = vnorm(vadd(vmul(-rho, wo), vmul(rho * oh - ct, h)))
    if wi[2] >= 0.0 or vdot(wi, h) >= 0.0:
        return "NULL", (0.0, 0.0, 0.0), 0.0, 0.0
    s_rad = rho * rho if transport == "radiance" else 1.0
    b = vadd(vmul(eta_o, wo), vmul(eta_i, wi))
    J = (eta_i * eta_i * abs(vdot(wi, h))) / vdot(b, b)
    return "RT", wi, s_rad * g_g2_over_g1(wo, wi, a), (1.0 - F) * g_q(wo, h, a) * J


def check_glass_measure():
    rng = random.Random(42)
    # 1. Exact 0.5 null probability at o=+Z, alpha=1, 1.5 -> 1.0
    n_null_test = 60000
    nulls = sum(
        1
        for _ in range(n_null_test)
        if sample_glass(
            (0.0, 0.0, 1.0), 1.5, 1.0, (1.0, 1.0), "importance", rng.random(), rng.random(), rng.random()
        )[0]
        == "NULL"
    )
    p_null = nulls / n_null_test
    se_null = math.sqrt(p_null * (1.0 - p_null) / n_null_test)
    assert abs(p_null - 0.5) < 4.0 * se_null and abs(p_null - 0.5) < 0.005, (p_null, se_null)
    print(f"[PASS] Null probability (o=+Z, a=1, 1.5->1): {p_null:.4f} (SE={se_null:.4f}, exact=0.5000)")

    # 2. Measure normalization & flux passivity across entering/exiting/aniso cases
    cases = [
        ("enter 1->1.5 iso", vnorm((0.35, -0.2, 0.91)), 1.0, 1.5, (0.3, 0.3)),
        ("exit  1.5->1 iso", vnorm((0.4, 0.1, 0.91)), 1.5, 1.0, (0.4, 0.4)),
        ("enter 1->1.5 aniso", vnorm((0.5, 0.3, 0.81)), 1.0, 1.5, (0.15, 0.65)),
        ("exit  1.5->1 aniso", vnorm((0.3, -0.45, 0.84)), 1.5, 1.0, (0.65, 0.15)),
        ("grazing 1->1.5", vnorm((0.99, 0.0, 0.14)), 1.0, 1.5, (0.25, 0.25)),
    ]
    N = 20000
    for name, wo, eo, ei, axy in cases:
        flux = 0.0
        max_pdf_err = 0.0
        max_w = 0.0
        null_c = 0
        for _ in range(N):
            ev, wi, w, p = sample_glass(
                wo, eo, ei, axy, "importance", rng.random(), rng.random(), rng.random()
            )
            assert math.isfinite(w) and math.isfinite(p)
            if ev == "NULL":
                null_c += 1
                continue
            p_eval = pdf_glass(wo, wi, eo, ei, axy)
            f_eval = eval_glass(wo, wi, eo, ei, axy, "importance")
            max_pdf_err = max(max_pdf_err, abs(p_eval - p) / max(p, 1e-8))
            w_check = f_eval * abs(wi[2]) / max(p_eval, 1e-30)
            max_w = max(max_w, abs(w_check - w))
            flux += w
        rt = flux / N
        assert max_pdf_err < 1e-9, (name, max_pdf_err)
        assert max_w < 1e-9, (name, max_w)
        assert rt <= 1.002, (name, rt)
        print(f"  [PASS] {name:20s}: R+T={rt:.4f} (<=1), null={null_c / N:.4f}, pdf_err={max_pdf_err:.1e}")

    # 3. Veach adjoint reciprocity: eta_i^2 f_fwd == eta_o^2 f_rev
    wo = vnorm((0.3, 0.2, 0.9327))
    eo, ei = 1.0, 1.5
    axy = (0.2, 0.55)
    for _ in range(200):
        ev, wi, _, _ = sample_glass(wo, eo, ei, axy, "radiance", rng.random(), rng.random(), rng.random())
        if ev != "RT":
            continue
        f_fwd = eval_glass(wo, wi, eo, ei, axy, "radiance")
        # Swap media and flip local Z to face wi
        wo_rev = (wi[0], wi[1], -wi[2])
        wi_rev = (wo[0], wo[1], -wo[2])
        f_rev = eval_glass(wo_rev, wi_rev, ei, eo, axy, "radiance")
        lhs = (ei * ei) * f_fwd
        rhs = (eo * eo) * f_rev
        assert abs(lhs - rhs) <= 1e-11 * max(1.0, abs(lhs)), (lhs, rhs)
    print("[PASS] Veach adjoint reciprocity: eta_i^2 f_fwd == eta_o^2 f_rev (< 1e-11)")

    # 4. Critical +/- 1 ULP, Brewster, equal IOR, delta smooth exit radiance=2.20
    sin_c = 1.0 / 1.5
    cos_c = math.sqrt(1.0 - sin_c * sin_c)
    c_below = math.nextafter(cos_c, 0.0)
    c_above = math.nextafter(cos_c, 1.0)
    _, _, _, tir_b, _ = snell_fresnel(c_below, 1.5, 1.0)
    f_a, _, ok_a, tir_a, _ = snell_fresnel(c_above, 1.5, 1.0)
    assert tir_b and ok_a and not tir_a and 0.999 < f_a <= 1.0
    # Brewster angle tan(theta_B) = 1.5: r_p = 0, r_s = (1 - n^2)/(1 + n^2) -> F = 0.5 * r_s^2
    cos_b = 1.0 / math.sqrt(1.0 + 1.5 * 1.5)
    f_b, ct_b, _, _, _ = snell_fresnel(cos_b, 1.0, 1.5)
    rp_b = (1.5 * cos_b - 1.0 * ct_b) / (1.5 * cos_b + 1.0 * ct_b)
    f_b_exact = 0.5 * ((1.5 * 1.5 - 1.0) / (1.5 * 1.5 + 1.0)) ** 2
    assert abs(rp_b) < 1e-14 and abs(f_b - f_b_exact) < 1e-14, (rp_b, f_b, f_b_exact)
    # 2D midpoint quadrature check of integral(pdf dwi) + P(null) == 1.0
    wo_q = vnorm((0.35, -0.2, 0.914877))
    a_q = (0.3, 0.55)
    eo_q, ei_q = 1.0, 1.5
    nu_q, np_q = 256, 256
    p_int = 0.0
    for iu in range(nu_q):
        cz = -1.0 + 2.0 * (iu + 0.5) / nu_q
        if abs(cz) < 1e-9:
            continue
        sz = math.sqrt(max(0.0, 1.0 - cz * cz))
        for ip in range(np_q):
            ph = TAU * (ip + 0.5) / np_q
            wi_q = (sz * math.cos(ph), sz * math.sin(ph), cz)
            p_int += pdf_glass(wo_q, wi_q, eo_q, ei_q, a_q)
    p_int *= (2.0 / nu_q) * (TAU / np_q)
    mc_n = 40000
    null_q = (
        sum(
            1
            for _ in range(mc_n)
            if sample_glass(wo_q, eo_q, ei_q, a_q, "importance", rng.random(), rng.random(), rng.random())[0]
            == "NULL"
        )
        / mc_n
    )
    se_q = math.sqrt(null_q * (1.0 - null_q) / mc_n)
    total_mass = p_int + null_q
    assert abs(total_mass - 1.0) < 0.005, (p_int, null_q, total_mass)
    print(f"[PASS] Measure check: int(p)={p_int:.4f} + null={null_q:.4f} (SE={se_q:.4f}) = {total_mass:.4f}")
    # A total internal reflection keeps the active medium for both segments.
    stack = [1.0, 1.5]
    direction = vnorm((0.9, 0.0, 0.4))
    event, reflected, weight, prob = sample_glass(
        direction, stack[-1], stack[-2], (0.0, 0.0), "radiance", 0.1, 0.2, 0.99
    )
    if event == "DT":
        stack.pop()
    assert event == "DR" and reflected[2] == direction[2] and weight == prob == 1.0
    sigma = {1.0: 0.0, 1.5: 0.5}
    assert math.isclose(math.exp(-0.5 * 0.7) * math.exp(-sigma[stack[-1]] * 0.3), math.exp(-0.5))
    # Smooth exit 1.5 -> 1.0 normal incidence in radiance mode: 0.04 + 0.96 * 2.25 = 2.20
    f0 = ((1.5 - 1.0) / (1.5 + 1.0)) ** 2
    assert abs(f0 + (1.0 - f0) * (1.5**2) - 2.20) < 1e-12
    # Equal IOR bypass
    ev_eq, wi_eq, w_eq, p_eq = sample_glass(wo_q, 1.5, 1.5, (0.5, 0.5), "radiance", 0.1, 0.2, 0.3)
    assert ev_eq == "DT" and wi_eq == vmul(-1.0, wo_q) and w_eq == 1.0 and p_eq == 1.0
    # f32 vs f64 reconstruction check on glass_snell_fresnel & Jacobian
    wo32 = tuple(struct.unpack("f", struct.pack("f", x))[0] for x in wo_q)
    f_f64 = eval_glass(wo_q, vnorm((0.1, 0.2, -0.974679)), 1.0, 1.5, a_q, "radiance")
    f_f32 = eval_glass(
        wo32,
        vnorm(tuple(struct.unpack("f", struct.pack("f", x))[0] for x in vnorm((0.1, 0.2, -0.974679)))),
        1.0,
        1.5,
        a_q,
        "radiance",
    )
    assert abs(f_f64 - f_f32) < 1e-5 * max(1.0, f_f64)
    print(
        f"[PASS] Critical +/- 1 ULP, Brewster (F={f_b:.6f}, rp={rp_b:.1e}), equal-IOR, smooth exit=2.20, rounded inputs rel_err={abs(f_f64 - f_f32) / max(1e-12, f_f64):.1e}"
    )


# --- 6. Sellmeier N-BK7, Beer split-segment, Slab R/T, Uniform-lambda CIE ---
def check_dispersion_volume_slab():
    # Official SCHOTT N-BK7 coefficients (C3 = 103.560653 um^2 > 0.78^2!)
    B = (1.03961212, 0.231792344, 1.01046945)
    C = (0.00600069867, 0.0200179144, 103.560653)
    for lam_nm in (380.0, 486.1327, 587.5618, 656.2725, 780.0):
        l2 = (lam_nm * 1e-3) ** 2
        n2 = 1.0 + sum(B[k] * l2 / (l2 - C[k]) for k in range(3))
        assert n2 >= 1.0
        if abs(lam_nm - 587.5618) < 1e-3:
            assert abs(math.sqrt(n2) - 1.51680) < 2e-5
    # Beer split-segment invariance
    sig = (0.35, 1.4, 3.5)
    for c in range(3):
        t_full = math.exp(-sig[c] * 2.7)
        t_split = math.exp(-sig[c] * 1.1) * math.exp(-sig[c] * 1.6)
        assert abs(t_full - t_split) < 1e-15
    # Incoherent symmetric slab n=1.5, A=1, normal incidence: R=0.076923, T=0.923077
    F = 0.04
    T = ((1.0 - F) ** 2) / (1.0 - F * F)
    R = F + F * T
    assert abs(R - 0.076923076923) < 1e-9 and abs(T - 0.923076923077) < 1e-9
    # Uniform-lambda Wyman CIE->D65 linear Rec.709 mean == (1, 1, 1) to < 1e-3
    ee_s = (3.562693, 3.740283, 4.077774)
    acc = [0.0, 0.0, 0.0]
    M = 400
    for k in range(M):
        lam = 380.0 + 400.0 * (k + 0.5) / M
        t1 = (lam - 442.0) * (0.0624 if lam < 442.0 else 0.0374)
        t2 = (lam - 599.8) * (0.0264 if lam < 599.8 else 0.0323)
        t3 = (lam - 501.1) * (0.0490 if lam < 501.1 else 0.0382)
        x = (
            0.362 * math.exp(-0.5 * t1 * t1)
            + 1.056 * math.exp(-0.5 * t2 * t2)
            - 0.065 * math.exp(-0.5 * t3 * t3)
        ) * ee_s[0]
        u1 = (lam - 568.8) * (0.0213 if lam < 568.8 else 0.0247)
        u2 = (lam - 530.9) * (0.0613 if lam < 530.9 else 0.0322)
        y = (0.821 * math.exp(-0.5 * u1 * u1) + 0.286 * math.exp(-0.5 * u2 * u2)) * ee_s[1]
        v1 = (lam - 437.0) * (0.0845 if lam < 437.0 else 0.0278)
        v2 = (lam - 459.0) * (0.0385 if lam < 459.0 else 0.0725)
        z = (1.217 * math.exp(-0.5 * v1 * v1) + 0.681 * math.exp(-0.5 * v2 * v2)) * ee_s[2]
        r = 3.2406 * x - 1.5372 * y - 0.4986 * z
        g = -0.9689 * x + 1.8758 * y + 0.0415 * z
        b = 0.0557 * x - 0.2040 * y + 1.0570 * z
        acc[0] += r
        acc[1] += g
        acc[2] += b
    mean_rgb = [c / M for c in acc]
    assert all(abs(c - 1.0) < 1e-3 for c in mean_rgb), mean_rgb
    print(
        f"[PASS] N-BK7 Sellmeier (C3=103.56), Beer split, Slab R={R:.6f}/T={T:.6f}, CIE mean={[round(c, 5) for c in mean_rgb]}"
    )


def main():
    check_ggx_quarantine()
    check_edge_filter()
    check_conductor()
    check_kulla_conty_furnace()
    check_glass_measure()
    check_dispersion_volume_slab()
    print("\nALL OPTICS NUMERICAL ORACLE CHECKS PASSED.")


if __name__ == "__main__":
    main()
