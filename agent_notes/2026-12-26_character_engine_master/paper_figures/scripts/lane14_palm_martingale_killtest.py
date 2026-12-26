"""Reduced Palm transport. All distances use the transverse half-width R as unit."""
from functools import lru_cache
from itertools import combinations
from pathlib import Path
from time import perf_counter
import json
import math
import platform

import numpy as np
import scipy
from numpy.polynomial import legendre as leg
from scipy.interpolate import CubicSpline

M = (4, 8, 16, 32)
ANGLES = tuple(range(0, 91, 15))
FRAMES = range(4)
R = np.array([1., 2./3])
DENSITY = .12
FINE = (144, 240)
RADIUS = .035
SEED = 140526
OUT = Path(__file__).resolve().parent
RNG = np.random.default_rng(SEED)


def pilot():
    # Do not subtract nearly equal powers on a constant piece.
    def span(h, a, b, q):
        return h * math.fsum(a**j * b**(q-j) for j in range(q+1)) / (q+1)
    return (2*span(.2, .9, .8, 7) + span(1.6, .8, .8, 7))/2


def ray_angle(degrees):
    return math.radians(degrees - 45)


def patch(degrees, frame):
    # A receiver and a rectangular filter on a translating transverse plane.
    t = frame * .63
    loc = .68 * math.tan(ray_angle(degrees)) * np.array([.8, .6])
    loc += [.21*math.sin(t), .14*math.cos(1.3*t)]
    half = np.array([.18 / math.cos(ray_angle(degrees)), .105])
    return np.stack([loc-half, loc+half])


def union_terms(rects):
    terms = []
    for n in range(1, len(rects)+1):
        for sub in combinations(rects, n):
            lo, hi = np.max(np.array(sub)[:, 0], 0), np.min(np.array(sub)[:, 1], 0)
            if (lo < hi).all():
                terms.append((lo, hi, (-1)**(n+1)))
    return terms


def area(rects):
    return sum(s * np.prod(b-a) for a, b, s in union_terms(rects))


@lru_cache(None)
def gauss(n):
    return leg.leggauss(n)


def samples(knots, n):
    t, w = gauss(n)
    delta = np.diff(knots)[:, None] / 2
    return ((knots[:-1, None]+delta*(1+t)).ravel(), (delta*w).ravel())


def cuts(rects, box, axis):
    e = np.array(rects)[:, :, axis].ravel()
    a, b = box[:, axis]
    return np.unique(np.clip(np.r_[a, b, e-R[axis], e+R[axis]], a, b))


def survival(rects, x, y):
    # Signed intersections remove double-counted shared blockers.
    p = np.zeros((len(x), len(y)))
    for a, b, sign in union_terms(rects):
        u, v = [np.maximum(0, np.minimum(b[i], s+R[i])-np.maximum(a[i], s-R[i]))
                for i, s in enumerate([x, y])]
        p += sign * np.outer(u, v)
    return 1 - p / np.prod(2*R)


def continuous(rects, box, n=17):
    k = [cuts(rects, box, i) for i in (0, 1)]
    (x, u), (y, v) = [samples(a, n) for a in k]
    return survival(rects, x, y), np.outer(u, v), k


def posterior_operator(knots, radius, n, boundaries):
    # Each row integrates an interpolating polynomial over the new posterior
    # interval. The x-density cancels the posterior normalizer, even at the edges.
    # After a few observations a blocker edge can lie strictly inside every
    # candidate parent's box. Then it is absent from the shifted parent knots.
    edges = np.unique(np.clip(np.r_[knots-radius, knots+radius, boundaries],
                              knots[0]-radius, knots[-1]+radius))
    x, w = samples(edges, n)
    t, wg = gauss(n)
    basis = leg.legvander(t, n-1)
    lagrange = ((np.arange(n)+.5)[:, None]*basis.T)*wg
    primitive = leg.legint(lagrange, axis=0)
    half = np.diff(knots)/2
    mid = knots[:-1]+half

    def integ(shift):
        u = np.clip((x[:, None]+shift-mid)/half, -1, 1)
        return (leg.legvander(u, n) @ primitive) * half[None, :, None]
    return x, w, (integ(radius)-integ(-radius)).reshape(len(x), -1)


def planar_identity(rects, m):
    parent = RNG.uniform(-R, R)
    history = parent + RNG.uniform(-R, R, size=(m-1, 2))
    box = np.stack([-R, R])
    errors = []
    for k, observed in zip(range(m-1, 0, -1), history):
        n = k//2+1
        q, w, knots = continuous(rects, box, n)
        lhs = (w*q**k).sum()/np.prod(box[1]-box[0])
        (x, u, a), (y, v, b) = [posterior_operator(c, R[i], n, np.array(rects)[:, :, i].ravel())
                                 for i, c in enumerate(knots)]
        # Independent integration in daughter space, not a second power of q.
        inside = np.zeros((len(x), len(y)), dtype=bool)
        for lo, hi in rects:
            inside |= np.outer((lo[0] <= x) & (x <= hi[0]), (lo[1] <= y) & (y <= hi[1]))
        next_mass = a @ (q**(k-1)) @ b.T
        rhs = np.sum(next_mass * np.outer(u, v) * ~inside)
        rhs /= np.prod(box[1]-box[0]) * np.prod(2*R)
        errors.append(float(abs(lhs-rhs)))
        box[0] = np.maximum(box[0], observed-R)
        box[1] = np.minimum(box[1], observed+R)
    return errors


def bg(q, weight):
    return {m: math.exp(-DENSITY * float(np.sum((1-q**m)*weight))) for m in M}


def measure(q, h, weights, v, vh, beer_area):
    """Marginalize the revealed prefix exactly; keep the same physical prefix
    in the candidate and truth. Only the unresolved population changes."""
    stats = {}
    for m in M:
        n = m-1
        exact = v[m] * float(np.sum(weights * q**n))
        # Product of unconditioned per-ray Beer factors.
        beer = math.exp(-DENSITY*m*beer_area)
        if np.min(h) <= 0:
            raise ValueError("Zero proxy survival requires a separate endpoint branch")
        mass = weights * h**n
        ratio = q/h
        values = []
        for r in range(n+1):
            values.append(vh[m] * float(np.sum(mass)))
            mass *= ratio
        stats[m] = dict(exact=exact, predicted=values[0], beer=beer,
                        bg=v[m], proxy_bg=vh[m], lod=values)
    return stats


def planar_pair(rects):
    approx = np.rint(np.asarray(rects)*4096)/4096
    both = np.concatenate([rects, approx])
    box = np.stack([both[:, 0].min(0)-R, both[:, 1].max(0)+R])
    arrays = []
    for rs in [rects, approx]:
        q, w, _ = continuous(rs, box)
        arrays.append(bg(q, w))
    # The product q^r h^(n-r) is polynomial on the common refinement.
    (x, u), (y, v) = [samples(cuts(both, np.stack([-R, R]), i), 17) for i in (0, 1)]
    return measure(survival(rects, x, y), survival(approx, x, y),
                   np.outer(u, v)/np.prod(2*R), *arrays,
                   sum(area([rect]) for rect in rects))


def guide(kind, frame, stations):
    """Each record is (translation x,y, real/imag of complex scale).
    A varying similarity drives a bundle of non-planar capsule chains."""
    t = np.linspace(0., 1., 33)
    phase = .66*frame
    if kind == "wave":
        w = 2*math.pi*t
        gx = .42*(np.sin(w+.3*phase)-math.sin(.3*phase)) + .4*t*math.sin(phase)
        gy = .31*(np.cos(.8*w+phase)-math.cos(phase)) + .16*t
        roll = 2.1*t + .31*np.sin(w+phase)
        scale = 1 + .14*np.sin(w-phase)
    elif kind == "coil":
        w = 4.4*math.pi*t
        gx = .36*(np.sin(w+phase)-math.sin(phase)) + .18*t
        gy = .32*(np.cos(w+phase)-math.cos(phase)) - .26*t*math.sin(phase)
        roll = 4.5*t+.54*np.sin(.83*w-.6*phase)
        scale = 1 + .18*np.sin(w+.3*phase)
    else:
        raise ValueError(kind)
    g = np.stack([gx, gy, scale*np.cos(roll), scale*np.sin(roll)], axis=1)
    if stations == 33:
        return g
    if stations == 17:
        return CubicSpline(t[::2], g[::2])(t)
    raise ValueError(stations)


def projection(g, degrees):
    # z>=.12 R puts every possible line hit in front of the ray origin.
    angle = ray_angle(degrees)
    c = math.cos(angle)
    basis = np.array([[.8*c, .6*c], [-.6, .8]])
    z = np.linspace(.12, 2.82, len(g))
    centers = g[:, :2] @ basis.T
    centers[:, 0] -= z*math.sin(angle)
    mats = g[:, [2, 3, 3, 2]].reshape(-1, 2, 2).copy()
    mats[:, 0, 1] *= -1
    return centers, basis @ mats


def segments(g, degrees):
    centers, mats = projection(g, degrees)
    bounds = []
    for a, b, u, v in zip(centers, centers[1:], mats, mats[1:]):
        # Bound the swept inverse image, not just its two endpoint ellipses.
        # s_min of the conformal interpolation is min distance of its two
        # complex scales' chord to zero, times the projected foreshortening.
        mid = np.linalg.solve(u, -a)
        lower = np.linalg.svd(u, compute_uv=False)[-1] - np.linalg.norm(v-u, 2)
        if lower <= 0:
            # The interpolation is conformal before projection. Use the
            # second row, whose norm is the full, unprojected scale.
            d = v[1]-u[1]
            alpha = np.clip(-np.dot(u[1], d)/np.dot(d, d), 0, 1)
            lower = np.linalg.norm(u[1]+alpha*d)*math.cos(ray_angle(degrees))
        if lower <= 1e-8:
            raise ValueError("singular lock section")
        width = (RADIUS+np.linalg.norm(v@mid+b))/lower
        # Intersect with the global bound from the unprojected endpoints.
        d = v[1]-u[1]
        alpha = np.clip(-np.dot(u[1], d)/max(np.dot(d, d), 1e-30), 0., 1.)
        smin = np.linalg.norm(u[1]+alpha*d)*math.cos(ray_angle(degrees))
        rad = (RADIUS+max(np.linalg.norm(a), np.linalg.norm(b)))/smin
        bounds.append((np.maximum(mid-width, -rad), np.minimum(mid+width, rad), a, b, u, v))
    return bounds


def raster(g, degrees, pitch, extent):
    mask = np.zeros((2*extent+1, 2*extent+1), dtype=bool)
    for lo, hi, a, b, u, v in segments(g, degrees):
        x0, y0 = np.floor(pitch*lo).astype(int)-1
        x1, y1 = np.ceil(pitch*hi).astype(int)+2
        if max(-x0, -y0, x1-1, y1-1) > extent:
            raise ValueError("mask extent")
        x = np.arange(x0, x1)[None, :] / pitch
        y = np.arange(y0, y1)[:, None] / pitch
        ax = a[0] + u[0, 0]*x + u[0, 1]*y
        ay = a[1] + u[1, 0]*x + u[1, 1]*y
        dx = b[0] + v[0, 0]*x + v[0, 1]*y - ax
        dy = b[1] + v[1, 0]*x + v[1, 1]*y - ay
        t = np.clip(-(ax*dx + ay*dy)/np.maximum(dx*dx + dy*dy, 1e-30), 0., 1.)
        mask[y0+extent:y1+extent, x0+extent:x1+extent] |= (
            (ax+t*dx)**2 + (ay+t*dy)**2 <= RADIUS**2)
    return mask


def audit_ray(g, degrees, mask, pitch):
    # Independent 3D closest approach via cross products, including samples
    # selected from actual hits and an unconditioned cloud of rest roots.
    idx = RNG.integers(0, len(mask), (1000, 2))
    hits = np.argwhere(mask)
    idx = np.vstack([idx, hits[RNG.integers(len(hits), size=500)]])
    y, x = (idx.T - len(mask)//2)/pitch
    theta = ray_angle(degrees)
    ray = np.array([.8*math.sin(theta), .6*math.sin(theta), math.cos(theta)])
    verts = np.zeros((len(g), len(idx), 3))
    verts[:, :, 2] = np.linspace(.12, 2.82, len(g))[:, None]
    verts[:, :, 0] = g[:, 0, None] + g[:, 2, None]*x - g[:, 3, None]*y
    verts[:, :, 1] = g[:, 1, None] + g[:, 3, None]*x + g[:, 2, None]*y
    vec = np.cross(verts, ray)
    a = vec[:-1]
    d = np.diff(vec, axis=0)
    t = np.clip(-np.sum(a*d, 2)/np.maximum(np.sum(d*d, 2), 1e-30), 0., 1.)
    hit = np.any(np.linalg.norm(a+t[:, :, None]*d, axis=2) <= RADIUS, axis=0)
    return int(np.count_nonzero(hit != mask[idx[:, 0], idx[:, 1]]))


def window_sum(arr, ky, kx, dtype):
    # Full discrete convolution, zero beyond support. Avoid an FFT roundoff
    # audit of itself in the refinement test.
    x = np.pad(arr, ((ky, ky-1), (kx, kx-1))).cumsum(0, dtype=dtype)
    x = (x[ky:]-x[:-ky]).cumsum(1, dtype=dtype)
    return x[:, kx:]-x[:, :-kx]


def lattice(mask, pitch):
    # Parent (i+.5)h, daughter j*h. Given i, j ranges i-K/2+1..i+K/2.
    # Crop the empty exterior before convolving. The PPP contribution there
    # is exactly zero. Keep the whole tagged posterior even if it is empty of hits.
    ky, kx = (np.rint(2*R[::-1]*pitch)).astype(int)
    origin = len(mask)//2
    ys, xs = np.where(mask.any(axis=1))[0], np.where(mask.any(axis=0))[0]
    y0, x0 = min(ys[0], origin-ky), min(xs[0], origin-kx)
    y1, x1 = max(ys[-1]+1, origin+ky+1), max(xs[-1]+1, origin+kx+1)
    counts = window_sum(mask[y0:y1, x0:x1], ky, kx, np.int32)
    hist = np.bincount(counts.ravel())
    q = 1 - np.arange(len(hist))/(kx*ky)
    y, x = origin-y0, origin-x0
    tagged = 1 - counts[y:y+ky, x:x+kx] / (kx*ky)
    return tagged, bg(q, hist/pitch**2), int(counts.nbytes)


def lattice_identity(q, mask, m):
    # The daughter law conditional on the prefix is a mixture over all parents
    # in the intersected window. Sum separately over every next daughter.
    ky, kx = q.shape
    K = np.array([ky, kx])
    origin = len(mask)//2
    lo, hi = np.zeros(2, dtype=int), K.copy()
    parent = RNG.integers(K)
    err = []
    for k in range(m-1, 0, -1):
        p = q[lo[0]:hi[0], lo[1]:hi[1]]
        new = window_sum(p**(k-1), ky, kx, np.float64)
        y, x = origin + lo - K + 1
        inside = mask[y:y+new.shape[0], x:x+new.shape[1]]
        rhs = new[~inside].sum()/(p.size*ky*kx)
        err.append(float(abs((p**k).mean()-rhs)))
        daughter = parent + RNG.integers(K)-K+1
        lo = np.maximum(lo, daughter)
        hi = np.minimum(hi, daughter+K)
    return err


def curve_sweep(kind, pitch, records, check):
    recipes = [(33, pitch), (17, pitch), (17, 48)]
    guides = [[guide(kind, f, k) for k, _ in recipes] for f in FRAMES]
    bounds = [max(abs(lo).max(), abs(hi).max()) for frame in guides for g in frame
              for a in ANGLES for lo, hi, *_ in segments(g, a)]
    extent = max(3, math.ceil(max(bounds))) * pitch + 5
    factor = pitch//48
    coarse_axis = np.rint(np.arange(-extent, extent+1)/factor).astype(int)
    low_extent = int(coarse_axis[-1]+5)
    def ray(f, a):
        masks = []
        for (stations, p), g in zip(recipes, guides[f]):
            small = raster(g, a, p, extent if p == pitch else low_extent)
            check['ray_disagreements'] += audit_ray(g, a, small, p)
            check['ray_tests'] += 1500
            if p != pitch:
                ix = low_extent + coarse_axis
                small = small[np.ix_(ix, ix)]
            masks.append(small)
        return masks

    views = [ray(f, 0) for f in FRAMES]
    for ia, angle in enumerate(ANGLES):
        before = None
        for f in FRAMES:
            light = views[f] if angle == 0 else ray(f, angle)
            now = [a | b for a, b in zip(views[f], light)]
            sets = [('frame', now)] if f == 0 else [
                ('frame', now), ('pair', [a | b for a, b in zip(before, now)])]
            beer_area = (views[f][0].sum()+light[0].sum())/pitch**2
            for label, masks in sets:
                q, v, size = lattice(masks[0], pitch)
                check['largest_counts_bytes'] = max(check['largest_counts_bytes'], size)
                if f == ia%4 and label == 'frame':
                    for m in M:
                        check['lattice_errors'].extend(lattice_identity(q, masks[0], m))
                for name, mask in zip(('spline', 'spline48'), masks[1:]):
                    h, vh, size = lattice(mask, pitch)
                    check['largest_counts_bytes'] = max(check['largest_counts_bytes'], size)
                    values = measure(q, h, 1/q.size, v, vh, beer_area)
                    add(records, kind, pitch, name, angle, f, label, values)
            before = now
    check['mask_bytes'] = (2*extent+1)**2


def add(records, kind, pitch, method, angle, frame, label, values):
    for m, stat in values.items():
        key = (kind, pitch, method, m, angle, frame)
        if label == 'frame':
            records[key] = dict(geometry=kind, pitch=pitch, method=method, m=m,
                                angle=angle, frame=frame, **stat)
        else:
            prev = records[key[:-1]+(frame-1,)]
            curr = records[key]
            exact = stat['exact'] - curr['exact'] * prev['exact']
            approx = stat['predicted'] - curr['predicted'] * prev['predicted']
            if exact == 0.:
                raise ArithmeticError('zero covariance')
            trace = np.asarray(stat['lod']) - np.asarray(curr['lod']) * prev['lod']
            curr.update(pair_exact=stat['exact'], pair_predicted=stat['predicted'],
                        cov_trace=trace.tolist(), cov_all=float(np.max(np.abs(trace/exact-1))),
                        cov=exact, cov_hat=approx, cov_relative=abs((approx-exact)/exact))


def summary(rows):
    abs_err = np.array([abs(t['predicted']-t['exact']) for t in rows])
    beer_err = np.array([abs(t['beer']-t['exact']) for t in rows])
    drift = np.array([np.ptp(t['lod'])/t['exact'] for t in rows])
    bias = np.array([np.max(np.abs(np.asarray(t['lod'])-t['exact']))/t['exact'] for t in rows])
    cv = np.array([t.get('cov_relative', 0.) for t in rows])
    cv_all = max(t.get('cov_all', 0.) for t in rows)
    joint_all = max(float(np.max(np.abs(np.asarray(t['lod'])-t['exact']))) for t in rows)
    def worst(vals):
        t = rows[int(np.argmax(vals))]
        return [t['m'], t['angle'], t['frame']]
    return dict(count=len(rows), pairs=sum('cov' in t for t in rows),
                max_joint=float(abs_err.max()), max_drift=float(drift.max()),
                max_joint_all=joint_all, max_cov_all=cv_all,
                max_lod_bias=float(bias.max()), max_cov=float(cv.max()),
                worst_joint=worst(abs_err), worst_cov=worst(cv), worst_drift=worst(drift),
                mean_joint=float(abs_err.mean()), beer_mae=float(beer_err.mean()),
                gain=float(beer_err.sum()/abs_err.sum()),
                min_cov=min(abs(t['cov']) for t in rows if 'cov' in t),
                min_transmission=min(t['exact'] for t in rows),
                gates=dict(joint=bool(joint_all<.01), temporal=bool(cv_all<.05),
                           drift=bool(drift.max()<.01), beer=bool(beer_err.sum()>=4*abs_err.sum())))


def run():
    start = perf_counter()
    print('Palm pilot', pilot(), flush=True)
    records = {}
    identity = []
    for ia, angle in enumerate(ANGLES):
        prev = None
        for f in FRAMES:
            rects = [patch(a, f) for a in (0, angle)]
            for m in M:
                if f == (ia+M.index(m))%4:
                    identity.extend(planar_identity(rects, m))
            add(records, 'flat', 0, 'fixed', angle, f, 'frame', planar_pair(rects))
            if prev is not None:
                add(records, 'flat', 0, 'fixed', angle, f, 'pair', planar_pair(prev+rects))
            prev = rects
    print('Continuous identity max', max(identity), 'elapsed', perf_counter()-start, flush=True)
    checks = {}
    for pitch in FINE:
        for kind in ('wave', 'coil'):
            check = dict(lattice_errors=[], ray_disagreements=0, ray_tests=0, largest_counts_bytes=0)
            curve_sweep(kind, pitch, records, check)
            checks[f'{kind}_{pitch}'] = check
            print(kind, pitch, max(check['lattice_errors']), 'elapsed', perf_counter()-start, flush=True)
    grouped = {}
    for row in records.values():
        key = '{}_{}_{}'.format(row['geometry'], row['pitch'], row['method'])
        grouped.setdefault(key, []).append(row)
    scores = {}
    for key, rows in grouped.items():
        s = summary(rows)
        s['by_m'] = {m:summary([t for t in rows if t['m']==m]) for m in M}
        scores[key] = s
        print(key, *(f'{s[name]:.6g}' for name in ('max_joint','max_cov','max_drift','gain')))
    sensitivity = {}
    for kind in ['wave', 'coil']:
        a, b = [grouped[f'{kind}_{p}_spline'] for p in FINE]
        paired = list(zip(a, b, strict=True))
        sensitivity[kind] = dict(
            max_joint_change=max(abs(x['exact']-y['exact']) for x, y in paired),
            max_cov_relative_change=max(abs(x['cov']/y['cov']-1) for x, y in paired if 'cov' in x))
    costs = {m:dict(explicit=33*4*8+2*m*8, compressed=17*4*8+5*8+4*8,
                    shared_guide_explicit_offsets=m*16, shared_guide_stats=5*8+4*8) for m in M}
    max_id = max([max(identity)]+[max(c['lattice_errors']) for c in checks.values()])
    gates = dict(identity=max_id<1e-11, audit=all(c['ray_disagreements']==0 for c in checks.values()),
                 pilot=abs(pilot()-.2334459225)<1e-13,
                 storage=all(c['compressed'] < c['explicit'] for c in costs.values()))
    flat = scores['flat_0_fixed']
    gates.update({f'flat_{k}':v for k,v in flat['gates'].items()})
    passes = {}
    for method in ['spline', 'spline48']:
        passes[method] = all(all(scores[f'{kind}_{p}_{method}']['gates'].values())
                             for kind in ('wave', 'coil') for p in FINE)
    gates['curved'] = any(passes.values())
    answer = dict(verdict='PASS' if all(gates.values()) else 'KILL', gates=gates,
                  curves_pass=passes, pilot=pilot(), max_identity=max_id,
                  continuous_errors=identity, checks=checks, scores=scores,
                  costs_bytes=costs, reference_sensitivity=sensitivity, records=list(records.values()),
                  elapsed_seconds=perf_counter()-start, python=platform.python_version(),
                  scipy=scipy.__version__, numpy=np.__version__, seed=SEED,
                  cpu=platform.machine(), platform=platform.platform())
    (OUT/'palm_results.json').write_text(json.dumps(answer, allow_nan=False, indent=1)+'\n')
    print(answer['verdict'], gates, flush=True)


if __name__ == '__main__':
    run()
