"""Closed-gap test in f64. Read this before scoring, including the decision rule.

Prediction (seed 1404): 184/192 conic triples certified after <= 5 sweeps,
8 partial strips returned unknown, no bogus claims, 256/256 recovered by
each method. The certificate will cost more than continuation. Predict KILL.
Require all absolute gates and a strict paired median wall win without losing
successes. Setup belongs to the solver. Only generation and audits get truth.

Unit R. Two opaque masks with elliptical holes at z=0,1 are seen through
orthographic shear, giving horizontal centers x1,x2 and vertical separation
2b-theta-shift. Their facing branches have signed gap theta+profile(x).
The axis x1 is the reference. The same physical foreground strip at z=40
projects differently in all three views. Quartic slits use shear only in y.
The sensor returns the integrated bright gap per view. All modeled inputs
are f64 values treated as exact reals when enclosing a contour.
"""
import os
for key in ("OPENBLAS_NUM_THREADS", "OMP_NUM_THREADS", "VECLIB_MAXIMUM_THREADS", "MKL_NUM_THREADS"):
    os.environ[key] = "1"
from dataclasses import dataclass
import json
import platform
from pathlib import Path
from time import perf_counter_ns, process_time_ns
import numpy as np
import scipy
from scipy.special import ndtr, roots_legendre


N, CONICS, STEPS = 256, 192, 8
C, Q = slice(0, CONICS), slice(CONICS, N)
SEED = 1404
FAMILIES = ("circle", "ellipse", "occluder", "quartic")
THETA_MAX = .24
AREA_STOP = 1.e-6
CLEAR, COVERED, UNKNOWN = 0, 1, 2
GAUSS = roots_legendre(16)
ORACLE = roots_legendre(96)
SCALES = (.19, .044)  # effective std of difference of two Gaussian edge displacements
REPEATS, BATCHES = 15, 4


def down(x):
    return np.nextafter(x, -np.inf)


def up(x):
    return np.nextafter(x, np.inf)


@dataclass
class I:
    """Closed intervals. Endpoints are scalars or parallel vectors of doubles."""
    lo: object
    hi: object

    def __add__(self, other):
        return I(down(self.lo + other.lo), up(self.hi + other.hi))

    def __sub__(self, other):
        return I(down(self.lo - other.hi), up(self.hi - other.lo))

    def __mul__(self, other):
        a, b = self.lo * other.lo, self.lo * other.hi
        c, d = self.hi * other.lo, self.hi * other.hi
        return I(down(np.minimum(np.minimum(a, b), np.minimum(c, d))),
                 up(np.maximum(np.maximum(a, b), np.maximum(c, d))))

    def __truediv__(self, positive):
        assert np.all(positive.lo > 0.)
        return self * I(down(1. / positive.hi), up(1. / positive.lo))

    def square(self):
        return I(np.maximum(0., down(np.square(np.maximum(0., np.maximum(self.lo, -self.hi))))),
                 up(np.square(np.maximum(-self.lo, self.hi))))

    def sqrt(self):
        assert np.all(self.lo >= 0.)
        return I(np.maximum(0., down(np.sqrt(self.lo))), up(np.sqrt(self.hi)))

    def positive(self):
        return I(np.maximum(self.lo, 0.), np.maximum(self.hi, 0.))

    def inside(self, box):
        return (self.lo > box.lo) & (self.hi < box.hi)

    def intersect(self, box):
        out = I(np.maximum(self.lo, box.lo), np.minimum(self.hi, box.hi))
        assert np.all(out.lo <= out.hi)
        return out

    def mid(self):
        return (self.lo + self.hi) * .5

    def contains(self, x):
        return (self.lo <= x) & (x <= self.hi)


def pt(x):
    return I(x, x)


@dataclass
class Scene:
    a: np.ndarray
    b: np.ndarray
    c: np.ndarray
    x1: np.ndarray
    x2: np.ndarray
    shift: np.ndarray
    strip_x: np.ndarray
    strip_half: np.ndarray
    strip_z: np.ndarray
    has_strip: np.ndarray


def scenes():
    r = np.random.default_rng(SEED)
    def common(lo, hi):
        return np.repeat(r.uniform(lo, hi, (N, 1)), 3, axis=1)
    a, b = common(.72, 1.33), common(.80, 1.30)
    a[:64], b[:64] = 1., 1.
    c = common(.7, 1.55)
    x1 = common(-.45, .45)
    x2 = x1 + 2*a*r.uniform(.055, .085, (N, 3))*[0., 1., -1.]
    x2[Q] = x1[Q]
    shift = r.uniform(.017, .036, (N, 3))*[0., 1., -1.]
    has_strip = np.broadcast_to(((np.arange(N) >= 128) & (np.arange(N) < CONICS))[:, None], (N, 3))
    # Position one strip in world coordinates. The last eight left edges
    # cross the positive-shear aperture, so that full-patch claims must fail.
    strip_z = np.full_like(x1, 40.)
    half = .94*a
    world = .5*(x1[:, 1]+x2[:, 1])-40.*(x2[:, 1]-x1[:, 1])
    world[184:192] += half[184:192, 1] + r.uniform(-.001, .001, 8)
    sx = world[:, None]+strip_z*(x2-x1)
    start = -r.uniform(.055, .38, N)
    goal = np.exp(r.uniform(np.log(.002), np.log(.2), N))
    return Scene(a, b, c, x1, x2, shift, sx, half, strip_z, has_strip), start, goal


def patch(s):
    radius = .6875*s.a
    radius[Q] = 1.
    return radius


def classify(s):
    # Same sensor-validity test for both solvers. The 11/16 half-width
    # multiplication is itself enclosed, including when the edge grazes.
    r = patch(s)
    box = pt(s.x1) + I(-up(r), up(r))
    left, right = pt(s.strip_x)-pt(s.strip_half), pt(s.strip_x)+pt(s.strip_half)
    absent = ~s.has_strip | (right.hi < box.lo) | (left.lo > box.hi)
    cover = (left.hi < box.lo) & (right.lo > box.hi) & (s.strip_z > 1.)
    return box, np.where(absent, CLEAR, np.where(cover, COVERED, UNKNOWN))


def profile(s, x):
    """Signed vertical column length at theta=0. x has a node axis."""
    def u(center):
        return (x[C]-center[C, :, None])/s.a[C, :, None]
    sag = np.sqrt(1.-u(s.x1)**2) + np.sqrt(1.-u(s.x2)**2) - 2.
    return s.shift[..., None]+np.concatenate((
        s.b[C, :, None]*sag,
        -s.c[Q, :, None]*(x[Q]-s.x1[Q, :, None])**4))


def support(s, theta):
    """Independent geometric oracle. Disk chord projected onto x."""
    raw = theta[:, None]+s.shift
    dx = .5*(s.x2[C]-s.x1[C])/s.a[C]
    dy = 1.-raw[C]/(2.*s.b[C])
    distance = np.hypot(dx, dy)
    w = np.concatenate((s.a[C]*dy*np.sqrt(np.maximum(0., 1.-distance**2))/distance,
                        (np.maximum(raw[Q], 0.)/s.c[Q])**.25))
    h = .5*(s.x1+s.x2)
    return h-w, h+w


def oracle(s, theta):
    """Integrate two possible portions left and right of a foreground strip."""
    x, weights = ORACLE
    lo, hi = support(s, theta)
    def integral(l, h):
        half = np.maximum(h-l, 0.)*.5
        # Keep empty intervals on the aperture even when the strip is far away.
        nodes = np.minimum(hi, np.maximum(lo, l))[..., None]+half[..., None]*(1.+x)
        return half*np.sum(np.maximum(profile(s, nodes)+theta[:, None, None], 0.)*weights, axis=-1)
    whole = integral(lo, hi)
    partial = integral(lo, np.minimum(hi, s.strip_x-s.strip_half)) + integral(
        np.maximum(lo, s.strip_x+s.strip_half), hi)
    return whole, np.where(s.has_strip & (s.strip_z > 1.), partial, whole)


def hard(s, theta):
    """Analytic area and dA/dtheta, also the final continuation scale."""
    raw = theta[:, None]+s.shift
    y = 1.-.5*raw[C]/s.b[C]
    x = .5*(s.x2[C]-s.x1[C])/s.a[C]
    rho = np.sqrt(x*x+y*y)
    t = np.sqrt(np.maximum(0., 1.-rho*rho))
    ac = 2.*s.a[C]*s.b[C]*(np.arcsin(t)-rho*t)
    dc = 2.*s.a[C]*t*y/rho
    dq = np.maximum(0., raw[Q])
    half = (dq/s.c[Q])**.25
    return np.concatenate((ac, (8./5.)*dq*half)), np.concatenate((dc, 2.*half))


@dataclass
class Proof:
    status: np.ndarray
    threshold: I
    curvature: I
    kappa: I
    position: I
    contraction: np.ndarray
    regular_ok: np.ndarray
    quartic_ok: np.ndarray
    envelope: I


def conics(s, patch_box):
    a, b, shift = pt(s.a[C]), pt(s.b[C]), pt(s.shift[C])
    x1, x2 = pt(s.x1[C]), pt(s.x2[C])
    def branches(x):
        u, v = (x-x1)/a, (x-x2)/a
        return u, v, (pt(1.)-u.square()).sqrt(), (pt(1.)-v.square()).sqrt()
    def curvature(x):
        _, _, w, t = branches(x)
        return (b/a.square())*(pt(1.)/(w.square()*w)+pt(1.)/(t.square()*t))
    def event(x):
        _, _, w, t = branches(x)
        return b*(pt(2.)-w-t)-shift

    box = I(patch_box.lo[C], patch_box.hi[C])
    k = curvature(box)
    # The exact positive sqrt branch exists on the patch. Its slope
    # decreases strictly. Negative edge gaps at theta_max contain all light.
    valid = (k.lo > 0.) & (event(pt(box.lo)).lo > THETA_MAX) & (event(pt(box.hi)).lo > THETA_MAX)
    enclosed = np.zeros_like(valid)
    trace = [enclosed.copy()]
    X = box
    for sweep in range(5):
        mid = pt(X.mid())
        u, v, w, t = branches(mid)
        gx = (pt(0.)-b/a)*(u/w+v/t)
        newton = mid + gx/(k if sweep == 0 else curvature(X))
        enclosed |= newton.inside(X)
        X = newton.intersect(X)
        trace.append(enclosed & ((X.hi-X.lo) < 1.e-10))

    # At the isolated x*, solve F(u,w)=u²+w²−1=0 on the positive branch.
    # For F+z² the silhouette equation F_z=0 is linear and gives z=0.
    u, v, _, _ = branches(X)
    W = I(.90, 1.10)
    for r in (u, v):
        nw = pt(1.) - r.square()/(pt(2.)*W)
        valid &= nw.inside(W)
    # g(0,X) is affine in theta with slope 1. Newton image = -g(0,X).
    threshold = event(X)
    valid &= trace[-1] & threshold.inside(I(-.055, THETA_MAX))
    return X, threshold, k, curvature(X), np.stack(trace), valid


def quartics(s, box):
    # Deflate the triple stationary root: g'''=-24c(x-x1). The polynomial
    # simultaneously proves g'=g''=0 there. No positive m is claimed.
    center, c = pt(s.x1[Q]), pt(s.c[Q])
    X = I(box.lo[Q], box.hi[Q])
    mid = pt(X.mid())
    n = mid - (pt(24.)*c*(mid-center))/(pt(24.)*c)
    threshold = pt(0.)-pt(s.shift[Q])
    valid = n.inside(X) & threshold.inside(I(-.055, THETA_MAX))
    for endpoint in (X.lo, X.hi):
        valid &= (c*(pt(endpoint)-center).square().square()+threshold).lo > THETA_MAX
    return n, threshold, valid


def cat(a, b):
    return I(np.concatenate((a.lo, b.lo)), np.concatenate((a.hi, b.hi)))


def area_interval(s, theta, threshold, k):
    d = (pt(theta[:, None])-threshold).positive()
    reg = I(d.lo[C], d.hi[C])
    quart = I(d.lo[Q], d.hi[Q])
    # Integrate the two bounding parabolas. Use sqrt only, never a
    # non-correctly-rounded general pow() for a certificate.
    bounds = (pt(4.)/pt(3.))*(pt(2.)/k).sqrt()*reg*reg.sqrt()
    q = (pt(8.)/pt(5.))*quart*(quart/pt(s.c[Q])).positive().sqrt().sqrt()
    return cat(bounds.positive(), q.positive())


def certify(s, box, status):
    x, e, k, local, trace, ok = conics(s, box)
    xq, eq, qok = quartics(s, box)
    threshold = cat(e, eq)
    envelope = area_interval(s, np.full(N, THETA_MAX), threshold, k)
    return Proof(status, threshold, k, local, cat(x, xq), trace, ok, qok, envelope)


def event_guess(s, proof, obs, use):
    k = proof.kappa.mid()
    z = np.concatenate((((3./4.)*np.sqrt(.5*k)*obs[C])**(2./3.),
                        ((5./8.)*s.c[Q]**.25*obs[Q])**.8))
    threshold = proof.threshold.mid()
    active = use & (obs > 0.)
    signed_fit = np.sum(np.where(active, threshold+z, 0.), axis=1) / np.sum(active, axis=1)
    # A genuinely dark, valid aperture supplies an inequality, not a target at contact.
    limit = np.min(np.where(use & ~active, threshold, np.inf), axis=1)
    return np.minimum(signed_fit, limit)


def blur_setup(s):
    nodes, weights = GAUSS
    radius = patch(s)
    return profile(s, s.x1[..., None]+radius[..., None]*nodes), radius[..., None]*weights


def soft(table, theta, sigma):
    # Convolve each opposing binary half-mask in y by N(0,sigma²/2)
    # BEFORE multiplying. Tonelli gives E[(g+sigma Z)+] exactly per x.
    # Blurring the final all-black image would leave its gradient zero.
    g = table[0]+theta[:, None, None]
    t = g/sigma
    phi = np.exp(-.5*t*t)/np.sqrt(2.*np.pi)
    prob = ndtr(t)
    return (np.sum(table[1]*(g*prob+sigma*phi), axis=-1),
            np.sum(table[1]*prob, axis=-1))


def step_size(area, derivative, obs, use):
    j = np.where(use, derivative, 0.)
    denom = np.sum(j*j, axis=1)
    return np.divide(np.sum(j*(obs-area), axis=1), denom, out=np.zeros(N), where=denom>0.)


def solve(s, start, obs, method):
    begin = perf_counter_ns()
    box, status = classify(s)
    use = status == CLEAR
    if method == "event":
        proof = certify(s, box, status)
        use &= np.concatenate((proof.regular_ok, proof.quartic_ok))
        first = event_guess(s, proof, obs, use)
    elif method == "continuation":
        table = blur_setup(s)
        proof = None
    else:
        raise ValueError(method)
    setup = perf_counter_ns()-begin
    theta = start.copy()
    low, high = theta.copy(), np.full(N, THETA_MAX)
    history = [theta.copy()]
    frozen = np.zeros(N, dtype=bool)
    steps = np.zeros(N, dtype=int)
    for i in range(STEPS):
        if method == "event" and i == 0:
            proposal = first
        elif method == "continuation" and i < len(SCALES):
            proposal = theta+step_size(*soft(table, theta, SCALES[i]), obs, use)
        else:
            proposal = theta+step_size(area, derivative, obs, use)
        # If the softened objective would retreat from a still-closed hard
        # aperture or jump past known bounds, bisect the hard monotone bracket.
        safe = (proposal > low) & (proposal < high)
        theta = np.where(frozen, theta, np.where(safe, proposal, .5*(low+high)))
        area, derivative = hard(s, theta)
        residual = np.where(use, area-obs, 0.)
        above = residual.sum(axis=1) >= 0.
        low = np.where(above, low, theta)
        high = np.where(above, theta, high)
        steps += ~frozen
        frozen |= np.max(np.abs(residual), axis=1) < AREA_STOP
        history.append(theta.copy())
        if frozen.all():
            break
    history.extend([theta.copy() for _ in range(STEPS+1-len(history))])
    return np.stack(history), steps, proof, setup


def audit(s, goal, obs, proof, event_path):
    """Independent chord support, area quadrature, and pointwise witnesses."""
    k = proof.curvature
    mid = .5*(s.x1+s.x2)
    u = .5*(s.x2[C]-s.x1[C])/s.a[C]
    exact = -s.shift.copy()
    exact[C] += 2.*s.b[C]*u**2/(1.+np.sqrt(1.-u**2))
    exact_k = (2.*s.b[C]/s.a[C]**2)/(1.-u*u)**1.5
    applies = np.concatenate((proof.regular_ok, proof.quartic_ok)) & (proof.status != UNKNOWN)
    good = proof.position.contains(mid) & proof.threshold.contains(exact)
    good[C] &= k.contains(exact_k) & proof.kappa.contains(exact_k)
    # Check outer extrema independently, without the verifier's interval code.
    for x in (s.x1[C]-.6875*s.a[C], s.x1[C]+.6875*s.a[C]):
        point_k = sum((1.-((x-c[C])/s.a[C])**2)**(-1.5) for c in (s.x1, s.x2))*s.b[C]/s.a[C]**2
        good[C] &= k.contains(point_k)
    cap = np.full(N, THETA_MAX)
    left, right = support(s, cap)
    outside = ~s.has_strip | (s.strip_x+s.strip_half < left) | (s.strip_x-s.strip_half > right)
    inside = s.has_strip & (s.strip_x-s.strip_half < left) & (s.strip_x+s.strip_half > right)
    true_state = np.where(outside, CLEAR, np.where(inside, COVERED, UNKNOWN))
    good &= proof.status == true_state
    truth, _ = oracle(s, goal)
    good &= np.where(proof.status == CLEAR, truth == obs, obs == 0.)
    count = 0
    analytic_error = 0.
    for theta in [goal, *event_path, *(np.full(N, t) for t in np.linspace(-.055, THETA_MAX, 13))]:
        interval = area_interval(s, theta, proof.threshold, k)
        ref, _ = oracle(s, theta)
        formula, _ = hard(s, theta)
        analytic_error = max(analytic_error, float(np.max(np.abs(ref-formula))))
        # The conic enclosure is broad enough for independent quadrature.
        # Quartic enclosures are a few ulps wide, check the analytic value
        # and report independent quadrature discrepancy separately.
        good[C] &= interval.contains(ref)[C]
        good[Q] &= interval.contains(formula)[Q]
        count += int(applies.sum())
    return dict(
        false_certificates=int(np.sum(applies & ~good)),
        false_view_indices=np.argwhere(applies & ~good).tolist(),
        audited_views=int(applies.sum()), area_checks=count,
        max_quadrature_vs_analytic=analytic_error,
        ambiguous_unhandled=int(np.sum((true_state == UNKNOWN) & (proof.status != UNKNOWN))),
        ambiguous_ground_truth=int(np.sum(true_state == UNKNOWN)),
        covered_views=int(np.sum(proof.status == COVERED)),
        unknown_views=int(np.sum(proof.status == UNKNOWN)),
        quartic_certified=int(proof.quartic_ok.all(axis=1).sum()),
        max_event_bracket_width=float((proof.threshold.hi-proof.threshold.lo).max()),
        max_stationary_bracket_width=float((proof.position.hi-proof.position.lo).max()),
        m_min=float(k.lo.min()), M_max=float(k.hi.max()))


def timed(s, start, obs):
    names = ("event", "continuation")
    results, wall, cpu, setup = {}, {}, {}, {}
    for key in names:
        results[key] = solve(s, start, obs, key)
        wall[key], cpu[key], setup[key] = [], [], []
    for rep in range(REPEATS):
        for key in (names if rep % 2 == 0 else names[::-1]):
            stamp, cpu_stamp = perf_counter_ns(), process_time_ns()
            cost = 0
            for _ in range(BATCHES):
                sample = solve(s, start, obs, key)
                cost += sample[3]
            elapsed = perf_counter_ns()-stamp
            cpu[key].append((process_time_ns()-cpu_stamp)/1e6/BATCHES)
            wall[key].append(elapsed/1e6/BATCHES)
            setup[key].append(cost/1e6/BATCHES)
            assert np.array_equal(sample[0], results[key][0])
    return results, wall, cpu, setup


def summarize(errors, steps, wall, cpu, setup):
    return dict(success=int((errors[-1] < 1e-4).sum()),
                success_rate=float(np.mean(errors[-1] < 1e-4)),
                max_error_R=float(errors[-1].max()),
                median_steps=float(np.median(steps)), max_steps=int(steps.max()),
                success_by_step=np.mean(errors < 1e-4, axis=1).tolist(),
                p95_error_R_by_step=np.quantile(errors, .95, axis=1).tolist(),
                median_error_R_by_step=np.median(errors, axis=1).tolist(),
                max_error_R_by_step=np.max(errors, axis=1).tolist(),
                wall_ms=float(np.median(wall)), paired_ms=wall,
                cpu_ms=float(np.median(cpu)), setup_ms=float(np.median(setup)))


def main():
    s, start, goal = scenes()
    _, obs = oracle(s, goal)
    closed, jac = hard(s, start)
    dead = (closed == 0.).all(axis=1) & (jac == 0.).all(axis=1)
    assert dead.all() and (obs[:, 0] > 0.).all()
    results, wall, cpu, setup = timed(s, start, obs)
    path, _, proof, _ = results["event"]
    stats = audit(s, goal, obs, proof, path)
    complete = proof.regular_ok & (proof.status[C] != UNKNOWN)
    certified = int(complete.all(axis=1).sum())
    fraction = np.mean((proof.contraction & complete[None, ...]).all(axis=-1), axis=1)
    summary, errors = {}, {}
    for key, (history, steps, _, _) in results.items():
        errors[key] = np.abs(history-goal)
        summary[key] = summarize(errors[key], steps, wall[key], cpu[key], setup[key])
    paired = np.array(wall["continuation"])/np.array(wall["event"])
    event, cont = summary["event"], summary["continuation"]
    gates = dict(
        zero_false=stats["false_certificates"] == 0,
        regular_coverage=certified/CONICS >= .95,
        recovery_in_eight=event["max_error_R"] < 1e-4 and event["max_steps"] <= STEPS,
        zero_gradient_success=float(np.mean(errors["event"][-1, dead] < 1e-4)) >= .90,
        ambiguous_safe=stats["ambiguous_unhandled"] == 0,
        wall_win=bool(np.median(paired) > 1. and event["success"] >= cont["success"]))
    classes = {}
    cases = []
    for i in range(N):
        family = FAMILIES[i//64]
        idx = slice(64*(i//64), 64*(i//64+1))
        if family not in classes:
            classes[family] = {k:dict(success=int((e[-1, idx] < 1e-4).sum()),
                                      max_error_R=float(e[-1, idx].max())) for k, e in errors.items()}
        cases.append(dict(index=i, family=family, start=float(start[i]), target=float(goal[i]),
            observed_area=obs[i].tolist(), view_state=[("clear", "covered", "unknown")[j] for j in proof.status[i]],
            free_event_interval=np.stack((proof.threshold.lo[i], proof.threshold.hi[i]), axis=1).tolist(),
            visible_area_bounds_at_cap=[
                ([float(proof.envelope.lo[i,j]), float(proof.envelope.hi[i,j])], [0., 0.], None)[state]
                for j,state in enumerate(proof.status[i])],
            errors_R={key:val[:, i].tolist() for key,val in errors.items()},
            accepted_steps={key:int(val[1][i]) for key,val in results.items()}))
    data = dict(verdict="PASS" if all(gates.values()) else "KILL", gates=gates,
                prediction="184/192 conic triples, zero errors, 8 unknown strips, both 256/256, wall loss",
                n=N, seed=SEED, regular=CONICS, certified=certified,
                zero_gradient_cases=int(dead.sum()), certification_by_step=fraction.tolist(),
                speedup=float(np.median(paired)), paired_wins=int(np.sum(paired > 1.)),
                paired_speedups=paired.tolist(), batches_per_pair=BATCHES, area_stop=AREA_STOP,
                elapsed_protocol="--light --cpu-cores 1, nonexclusive. One warm-up each then alternating AB/BA. Includes setup and solver, excludes data generation and independent audits.",
                machine=platform.machine(), python=platform.python_version(), numpy=np.__version__, scipy=scipy.__version__,
                blur_scales=list(SCALES), classes=classes, **stats, **summary)
    print(json.dumps(data, indent=2, allow_nan=False))
    data["cases"] = cases
    Path(__file__).with_name("visibility_results.json").write_text(json.dumps(data, indent=2, allow_nan=False)+"\n")


if __name__ == "__main__":
    main()
