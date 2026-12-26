"""Cook 03. Run with uv run --with numpy --with scipy python cook_03_kac_rice_check.py."""
import json
import math
import os
import sys
import warnings
from pathlib import Path

import numpy as np
import scipy
from scipy.integrate import IntegrationWarning, quad
from scipy.special import erfcx, k0

SEED = 2026122603
N_DIRECT = 2_000_000
N_TAIL = 5_000_000
BLOCK = 100_000
Q = np.array([[0, 0, 0.5], [0, -1, 0], [0.5, 0, 0]])
ISO_S = 1 / math.sqrt(12)  # m22 for H4 = 1
FREQUENCIES = np.array([-50, -5, -1, -0.1, 0, 0.1, 1, 5, 50])
THREADS = ("OPENBLAS_NUM_THREADS", "OMP_NUM_THREADS", "VECLIB_MAXIMUM_THREADS")


def check(condition, detail):
    if not condition:
        raise AssertionError(detail)


def integrate(f):
    return quad(f, 0, np.inf, epsabs=3e-14, epsrel=3e-14, limit=300)


def curvature(eta):
    b = 2 * math.sqrt(eta / 27)

    def integrand(u):
        root = (1 + u*u * (1 + 1j*b*u)) ** 0.5
        # Rationalize before taking the real part to avoid cancellation at u = 0.
        return (2 / math.pi) * ((1 + 1j*b*u) / (root * (1 + root))).real

    return integrate(integrand)


def slope(eta):
    scale = math.sqrt(27 * eta)

    def integrand(u):
        a, b = 1 + u*u, 2 * scale * u**3 / 27
        return u * math.sin(1.5 * math.atan2(b, a)) / (
            math.pi * scale * math.hypot(a, b)**1.5)

    return integrate(integrand)


def check_curve():
    rows = []
    for eta in [0, 1e-4, 1e-3, *(j / 100 for j in range(1, 100)), 0.999, 0.9999, 1]:
        value, error = curvature(eta)
        row = dict(eta=eta, c=value, quad_error_estimate=error)
        if rows:
            check(value > rows[-1]["c"], row)
        if 0 < eta < 1:
            h = min(0.001, 0.002 * eta, (1 - eta) / 3)
            left2, left, right, right2 = (curvature(eta + j*h)[0] for j in (-2, -1, 1, 2))
            fd = (8 * (right - left) - (right2 - left2)) / (12*h)
            derivative, err = slope(eta)
            row.update(h=h, finite_difference=fd, derivative=derivative,
                       derivative_error_estimate=err, difference=abs(fd - derivative))
            check(min(fd, derivative) > 0 and row["difference"] < 1e-7, row)
        else:
            exact = 2 / math.pi if eta == 0 else 2 / 3
            row.update(exact=exact, absolute_error=abs(value - exact))
            check(row["absolute_error"] < 1e-12, row)
        rows.append(row)
    return rows


def rotation(angle):
    c, s = math.cos(angle), math.sin(angle)
    return np.array([[c, -s], [s, c]])


def spectra(rng):
    # Each component is (total mass, covariance, center). Split equally over ±center.
    eye, zero = np.eye(2), np.zeros(2)
    iso = [(ISO_S, eye, zero)]
    axes = [(1/3, np.diag(v), zero) for v in ([1., 0.], [0., 1.])]
    yield "isotropic", iso
    yield "separable", axes
    yield "near_separable", axes + [(0.001, eye, zero)]
    yield "stretched_isotropic", [(ISO_S, np.diag([16., 1/16]), zero)]
    brush = [(0.94, np.diag([10., 0.15]), zero), (0.06, eye, zero)]
    yield "strongly_anisotropic", brush
    r = rotation(0.61)
    yield "rotated", [(w, r @ cov @ r.T, r @ mu) for w, cov, mu in brush]
    yield "bimodal", [(1., np.diag([0.18, 0.4]), np.array([2., 1.]))]
    for j in range(24):
        components = []
        for w in rng.dirichlet(np.ones(3)):
            r = rotation(rng.uniform(0, math.pi))
            cov = r @ np.diag(np.exp(rng.uniform(-2, 2, 2))) @ r.T
            components.append((w, cov, rng.normal(size=2)))
        yield f"random_{j:02}", components


def moments(components):
    gradient, m = np.zeros((2, 2)), np.zeros(5)
    for w, cov, mu in components:
        check(w > 0 and np.linalg.eigvalsh(cov)[0] >= 0, components)
        gradient += w * (cov + np.outer(mu, mu))
        a, b, c = cov[0, 0], cov[0, 1], cov[1, 1]
        x, y = mu
        m += w * np.array([
            x**4 + 6*x*x*a + 3*a*a,
            x**3*y + 3*x*y*a + 3*(x*x+a)*b,
            x*x*y*y + x*x*c + y*y*a + 4*x*y*b + a*c + 2*b*b,
            x*y**3 + 3*x*y*c + 3*(y*y+c)*b,
            y**4 + 6*y*y*c + 3*c*c])
    return gradient, m


def estimate(total, squares, n, exact):
    mean = total / n
    se = math.sqrt((squares / n - mean**2) / (n - 1))
    z = (mean - exact) / se
    row = dict(mean=mean, se=se, target=exact, z=z)
    check(abs(z) < 5, row)
    return row


def check_spectrum(name, components, rng):
    gradient, m = moments(components)
    a, b, c, d, e = m
    sigma = np.array([m[:3], m[1:4], m[2:]])
    h4 = a*e - 4*b*d + 3*c*c
    delta = a*c*e + 2*b*c*d - a*d*d - b*b*e - c**3
    eta = 27 * delta**2 / h4**3
    matrix = sigma @ Q
    trace = np.trace(matrix)
    variance = 2 * np.trace(matrix @ matrix)
    eig, vec = np.linalg.eigh(sigma)
    check(np.linalg.det(gradient) > 0 and min(eig) >= 0 and h4 > 0, name)
    check(trace == 0 and delta >= 0 and 0 <= eta <= 1 + 1e-12, (name, eta))
    check(abs(variance/h4 - 1) < 1e-12 and
          abs(np.linalg.det(sigma) - delta) < 1e-12 * h4**1.5, name)
    factor = vec * np.sqrt(eig)
    lam = np.linalg.eigvalsh(factor.T @ Q @ factor)
    t = FREQUENCIES / math.sqrt(h4)
    polynomial = 1 + h4*t**2 + 2j*delta*t**3
    det = np.linalg.det(np.eye(3) - 2j*t[:, None, None]*matrix)
    product = np.prod((1 - 2j*t[:, None]*lam)**(-0.5), axis=1)
    det_err = np.max(np.abs(det / polynomial - 1))
    cf_err = np.max(np.abs(product - polynomial**(-0.5)))
    check(max(det_err, cf_err) < 1e-10, (name, det_err, cf_err))
    value, quad_err = curvature(eta)
    total = squares = 0.
    for _ in range(N_DIRECT // BLOCK):
        xx, xy, yy = factor @ rng.standard_normal((3, BLOCK))
        sample = np.abs(xx*yy - xy*xy) / math.sqrt(h4)
        total += sample.sum()
        squares += np.square(sample).sum()
    return dict(name=name, spectrum=[[w, cov.tolist(), mu.tolist()] for w, cov, mu in components],
                gradient_covariance=gradient.tolist(), moments=m.tolist(), trace=trace,
                H4=h4, variance=variance, Delta4=delta, det_sigma=np.linalg.det(sigma),
                eta=eta, eigenvalues=lam.tolist(), max_det_relative_error=det_err,
                max_cf_absolute_error=cf_err, quad_error_estimate=quad_err,
                c_mc=estimate(total, squares, N_DIRECT, value))


def iso_pdf(d):
    # erfcx keeps the positive branch finite even when exp(d/(2s)) overflows.
    x = d / ISO_S
    factor = math.exp(x/2) if x <= 0 else math.exp(-x/4)*erfcx(math.sqrt(0.75*x))
    return factor / (2 * ISO_S * math.sqrt(3))


def check_densities():
    rows = {}
    for name, pdf, mean in [("separable", lambda d: k0(abs(d))/math.pi, 2/math.pi),
                            ("isotropic", iso_pdf, 2/3)]:
        def folded(d):
            return pdf(d) + pdf(-d)

        rows[name] = {}
        for key, f, exact in [
            ("D_mass", folded, 1.),
            ("D_abs_mean", lambda d: d * folded(d), mean),
            ("Y_mass", lambda y: folded(1/y) / (mean*y**3), 1.)]:
            value, error = integrate(f)
            rows[name][key] = dict(value=value, target=exact, quad_error_estimate=error)
            check(abs(value - exact) < 1e-12, (name, key, value))
    return rows


def check_tails(rng):
    # Conditional density MC evaluates both Palm signs at a point, without histogram bias.
    ys = np.array([1., 3., 10., 100., 1e3, 1e4, 1e5, 1e6])
    totals = np.zeros((len(ys), 2))
    squares = np.zeros_like(totals)
    for _ in range(N_TAIL // BLOCK):
        z, g = rng.standard_normal((2, BLOCK))
        w = np.exp(-g*g) / (2 * ISO_S * (2/3))
        for j, y in enumerate(ys):
            d = 1/y
            width = 1 + math.log(y)/4
            # |X''| = sqrt(d) exp(width*z). Integrate out Y'' and divide by proposal.
            # Both signs of X'' give the same density, so the log integral spans all R.
            sep = width * math.sqrt(2*math.pi) * np.exp(0.5*z*z - d*np.cosh(2*width*z))
            # Integrate out chi²(2) at fixed normal g. Both signs contribute.
            r = d / (2 * ISO_S)
            iso = w * (math.exp(-r) + math.exp(r)*(g*g >= r))
            for k, sample in enumerate((sep, iso)):
                totals[j, k] += sample.sum()
                squares[j, k] += np.square(sample).sum()
    rows = []
    for j, y in enumerate(ys):
        d = 1/y
        sep, iso = k0(d), (iso_pdf(d) + iso_pdf(-d)) / (2/3)
        asym = math.log(2*y) - np.euler_gamma
        rows.append(dict(y=y, d=d, sep_pdf_D=k0(d)/math.pi, sep_pdf_Y=sep/y**3,
                         iso_pdf_D_positive=iso_pdf(d), iso_pdf_D_negative=iso_pdf(-d),
                         iso_pdf_Y=iso/y**3, sep_asymptote=asym, iso_asymptote=3.,
                         sep_ratio=estimate(totals[j, 0], squares[j, 0], N_TAIL, sep),
                         iso_ratio=estimate(totals[j, 1], squares[j, 1], N_TAIL, iso),
                         iso_unit_mean_ratio=iso*(2/3)**2,
                         iso_unit_mean_y=y*(2/3)))
    check(all(a["sep_ratio"]["mean"] < b["sep_ratio"]["mean"]
              for a, b in zip(rows, rows[1:])), rows)
    last = rows[-1]
    check(abs(last["sep_ratio"]["target"] - last["sep_asymptote"]) < 1e-10 and
          abs(last["iso_ratio"]["target"] - 3) < 0.005 and
          abs(last["iso_unit_mean_ratio"] - 4/3) < 0.002, last)
    return rows


def main():
    warnings.simplefilter("error", IntegrationWarning)
    check(all(os.environ.get(key) == "1" for key in THREADS), THREADS)
    check(N_DIRECT % BLOCK == N_TAIL % BLOCK == 0, BLOCK)
    design, direct, tails = map(np.random.default_rng, np.random.SeedSequence(SEED).spawn(3))
    curve = check_curve()
    densities = check_densities()
    tests = {name: check_spectrum(name, spec, direct) for name, spec in spectra(design)}
    check(tests["separable"]["eta"] == 0, "separable endpoint")
    for name in ("isotropic", "stretched_isotropic"):
        check(abs(tests[name]["eta"] - 1) < 1e-12, name)
    for name in ("isotropic", "separable"):
        check(abs(tests[name]["H4"] - 1) < 1e-12, name)
    for key in ("H4", "Delta4", "eta"):
        check(math.isclose(tests["strongly_anisotropic"][key], tests["rotated"][key],
                           rel_tol=1e-11), key)
    tail = check_tails(tails)
    summary = dict(spectra=len(tests), random_spectra=sum(n.startswith("random_") for n in tests),
                   max_abs_trace=max(abs(t["trace"]) for t in tests.values()),
                   max_det_relative_error=max(t["max_det_relative_error"] for t in tests.values()),
                   max_cf_absolute_error=max(t["max_cf_absolute_error"] for t in tests.values()),
                   max_direct_abs_z=max(abs(t["c_mc"]["z"]) for t in tests.values()),
                   max_tail_abs_z=max(abs(t[k]["z"]) for t in tail for k in ("sep_ratio", "iso_ratio")),
                   max_derivative_difference=max(r["difference"] for r in curve[1:-1]),
                   min_derivative=min(r["derivative"] for r in curve[1:-1]),
                   min_finite_difference=min(r["finite_difference"] for r in curve[1:-1]))
    check(summary["random_spectra"] >= 20, summary)
    result = dict(passed=True, summary=summary, seed=SEED, direct_per_spectrum=N_DIRECT,
                  tail_per_law_per_y=N_TAIL, block=BLOCK, normalized_frequencies=FREQUENCIES.tolist(),
                  versions=dict(python=sys.version.split()[0], numpy=np.__version__, scipy=scipy.__version__),
                  threads={key: os.environ[key] for key in THREADS}, spectra=tests, curve=curve,
                  density_integrals=densities, tail_H4_one=tail)
    Path(__file__).with_name("cook_03_results.json").write_text(
        json.dumps(result, indent=2, allow_nan=False) + "\n", encoding="utf-8")
    print("PASS", json.dumps(summary, indent=2))


if __name__ == "__main__":
    main()
