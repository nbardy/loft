"""Cook 01. Run from any directory with single-threaded BLAS and
uv run --with numpy --with scipy --with matplotlib python cook_01_cavity_operator.py
"""
from pathlib import Path
import json
import resource
import sys
from functools import lru_cache
from itertools import combinations

import numpy as np
from numpy.linalg import solve, norm, eigvalsh

OUT = Path(__file__).resolve().parent
CLASSES = ("Grooves", "Bowls", "Necks", "Connected")
SEED = 261226
LIMIT = 2.5
COLORS = ["#1469ae", "#00846e", "#d46420", "#8d49ad"]


def largest(x):
    return float(np.max(np.abs(x)))


def profile(c, j):
    """Fixed factorial design. Coordinates are (horizontal, positive depth)."""
    t = j / 24
    h = .4 + 4.1*t
    skew = .17*np.sin(2.37*j + .8)
    L = .52 + 1.21*((j*7 + c*5) % 25)/24 if j % 4 == 3 else 0.
    p = 2 if L else 4
    if c == 0:
        x = .51 + skew + .09*(-1)**j
        match j % 3:
            case 0:
                wall = [(0, 0), (x, 1), (1, 0)]
            case 1:
                wall = [(0, 0), (.11, .35), (.24, .35), (x+.12, 1),
                        (.87, .52), (.94, .52), (1, 0)]
            case 2:
                wall = [(0, 0), (.12, .28), (.21, .22), (.36, .74),
                        (.48, .57), (.63+.35*skew, 1), (.87, .31), (1, 0)]
        roof = [(1, 0)]
    elif c == 1:
        u = np.linspace(-1, 1, 17 if L else 33)
        match j % 4:
            case 0:
                z = 1-u**2
            case 1:
                z = 1-u**4
            case 2 | 3:
                u = np.sin(u*np.pi/2)
                z = np.sqrt(1-u*u)
        # Include a semicircle, as well as skewed half ellipses.
        if j == 2:
            h, skew = .5, 0.
        wall = list(zip(.5+.5*u+skew*(1-u*u), z))
        roof = [(1, 0)]
    elif c == 2:
        a = .42 + .025*np.cos(j)
        b = 1-a
        h = .88+2.45*t
        match j % 3:
            case 0:
                wall = [(a, 0), (a, .4), (.05, .4), (0, .83), (.21, 1),
                        (.84, 1), (1, .69), (.92, .4), (b, .4), (b, 0)]
            case 1:
                wall = [(a, 0), (a, .57), (.79, .57), (.79, 1), (1, 1),
                        (1, .35), (b, .35), (b, 0)]
            case 2:
                wall = [(a, 0), (a, .31), (.02, .47), (0, .79), (.32, 1),
                        (.76, .97), (1, .72), (.96, .42), (b, .31), (b, 0)]
        roof = [(b, 0)]
    else:
        h = .54+2.56*t
        match j % 3:
            case 0:
                wall = [(0, 0), (.08, .77), (.22, 1), (.53, .32+skew),
                        (.77, .92), (.95, .69), (1, 0)]
            case 1:
                wall = [(0, 0), (0, 1), (.24, 1), (.24, .48), (.4, .48),
                        (.4, .76), (.6, .76), (.6, .34), (.72, .34),
                        (.72, .93), (1, .93), (1, 0)]
            case 2:
                wall = [(.34, 0), (.34, .33), (0, .77), (.14, 1),
                        (.49, .54), (.83, .98), (1, .74), (.66, .32), (.66, 0)]
        roof = [wall[-1]] if j % 3 == 2 else [(1, 0), (.68, 0), (.32, 0)]
    # Subdivide walls and the opaque roof between the two mouths. Aperture
    # edges are last in the physical matrix (via a permutation below).
    vertices, ports = [], []
    m = max(1, int(np.ceil((17 if L else 35)/(len(wall)-1))))
    def edge(x, y, count, port=False):
        cuts = list(np.arange(count)/count)
        if L and min(x[1], y[1]) < .37 < max(x[1], y[1]):
            cut = (.37-x[1])/(y[1]-x[1])
            if min(abs(cut-np.array(cuts))) > 1e-12:
                cuts.append(cut)
        for u in sorted(cuts):
            if port:
                ports.append(len(vertices))
            vertices.append((1-u)*np.array(x)+u*np.array(y))
    for x, y in zip(wall, wall[1:]):
        edge(x, y, m)
    for i, (x, y) in enumerate(zip(roof, roof[1:]+[wall[0]])):
        edge(x, y, (p if len(roof) == 1 else p//2) if i != 1 else m, i != 1)
    return np.array(vertices)*[1, h], np.array(ports), L


@lru_cache(None)
def rule(n):
    return np.polynomial.legendre.leggauss(n)


def chords(v):
    """Enumerate visible edge pairs on open cells of unoriented line space.

    Between two vertex-pair directions the projected vertex order is fixed.
    Between successive offsets no ray can hit a vertex. Order ALL crossings
    at a cell midpoint and pair even/odd hits (a concave polygon may have
    several disjoint interior chords). Grazing lines have measure zero.
    """
    n = len(v)
    i, j = np.triu_indices(n, 1)
    dx, dy = (v[i]-v[j]).T
    angles = np.sort(np.r_[0., np.arctan2(dy, dx) % np.pi, np.pi])
    lo, hi = angles[:-1], angles[1:]
    ok = hi-lo > 2.e-14
    lo, hi = lo[ok], hi[ok]
    for start in range(0, len(lo), 80):
        l, r = lo[start:start+80], hi[start:start+80]
        mid = (l+r)/2
        d = np.column_stack((np.cos(mid), np.sin(mid)))
        proj = d[:, ::-1]*[-1, 1] @ v.T
        order = proj.argsort(axis=1)
        s = np.take_along_axis(proj, order, axis=1)
        # Intersect only the edges straddling each open strip. Sorting
        # dense arrays of mostly infinite distances wastes O(n^4) work.
        rank = order.argsort(axis=1)
        other = np.roll(rank, -1, axis=1)
        strips = np.arange(n-1)[None, :, None]
        hits = ((np.minimum(rank, other)[:, None, :] <= strips)
                & (np.maximum(rank, other)[:, None, :] > strips))
        count = hits.sum(2)
        # Machine-scale slivers can coincide after projection.
        good = np.diff(s, axis=1) > 1.e-14
        assert not np.any(count % 2)
        b, k, edge = np.nonzero(hits & good[:, :, None])
        next_edge = (edge+1) % n
        x = d @ v.T
        offset = .5*(s[b, k]+s[b, k+1])
        u = (offset-proj[b, edge])/(proj[b, next_edge]-proj[b, edge])
        along = x[b, edge]+u*(x[b, next_edge]-x[b, edge])
        indices = np.lexsort((along, b*n+k))
        i, j = edge[indices].reshape(-1, 2).T
        b, k = b[::2], k[::2]
        yield l[b], r[b], order[b, k], order[b, k+1], i, j


def planar(v):
    """ds dtheta / 2 equals cos_i cos_j dl_i dl_j / (2r).
    Check adaptive GL against the exact integrated strip width (crossed
    strings in convex cells). Never rescale the rows to force closure.
    """
    n = len(v)
    exact, quad = np.zeros((2, n*n))
    for l, r, a, b, i, j in chords(v):
        x, y = (v[b]-v[a]).T
        mid, half = (l+r)/2, (r-l)/2
        ref = np.sin(half)*(y*np.cos(mid)-x*np.sin(mid))
        for degree in (4, 8, 16, 32):
            nodes, weights = rule(degree)
            # Even GL pairs cancel the odd part of the rotated projection.
            val = (y*np.cos(mid)-x*np.sin(mid))*half*.5*(
                np.cos(half[:, None]*nodes) @ weights)
            if largest(val-ref) < 2e-16:
                break
        key = i*n+j
        exact += np.bincount(key, ref, n*n)
        quad += np.bincount(key, val, n*n)
    E, Q = exact.reshape(n, n), quad.reshape(n, n)
    return Q+Q.T, largest(Q+Q.T-E-E.T)


def average_F(a, b, length):
    """Mean of 2 L atan(L/r)/pi over a linear chord length r.

    This integrates the true 3D kernel r²/[pi (r²+dz²)²] over two
    longitudinal intervals of length L, relative to the planar kernel.
    """
    def integral(t):
        return t*np.arctan2(length, t) + .5*length*np.log1p((t/length)**2)
    d, m = b-a, (a+b)/2
    near = abs(d) < 1.e-3*length
    # Midpoint series avoids cancellation for almost parallel walls.
    local = np.arctan2(length, m)+length*m*d*d/(12*(length**2+m*m)**2)
    return (2*length/np.pi)*np.where(
        near, local, (integral(b)-integral(a))/np.where(near, 1., d))


def prism_cells(v, L, cells, depth=0):
    """Integrate each chord strip in offset analytically, in angle adaptively.
    Return the side/side weights and side/cap and cap/cap primitives.
    """
    l, r, a, b, i, j = cells
    cut = .37*v[:, 1].max()
    edges = np.roll(v, -1, axis=0)-v
    def evaluate(degree):
        nodes, weights = rule(degree)
        half = (r-l)[:, None]/2
        angle = l[:, None]+half*(1+nodes)
        co, si = np.cos(angle), np.sin(angle)
        def projection(points):
            return co*points[:, 1, None]-si*points[:, 0, None]
        width = projection(v[b]-v[a])
        measure = half*weights*width*.5
        def lengths(vertex):
            def offset(k):
                e = edges[k]
                rel = v[k]-v[vertex]
                return (e[:, 1]*rel[:, 0]-e[:, 0]*rel[:, 1])[:, None]/projection(e)
            start, end = offset(i), offset(j)
            # Split the two end plates at a fixed depth. Chords point
            # downwards, so the shallow portion always comes first.
            t = (cut-v[vertex, 1, None])/si
            return np.maximum(0, end-start), np.maximum(0, np.minimum(t, end)-start)
        ra, ua = lengths(a)
        rb, ub = lengths(b)
        ua, ub = np.minimum(ua, ra), np.minimum(ub, rb)
        def integrate(value):
            return (value*measure).sum(1)
        terms = [measure.sum(1), integrate((ra+rb)/2), integrate((ua+ub)/2)]
        for x, y in [(ra, rb), (ua, ub), (ra-ua, rb-ub)]:
            terms.extend(integrate(average_F(x, y, z)) for z in [L/2, L])
        return np.array(terms)
    low, high = evaluate(6), evaluate(12)
    bad = np.max(abs(low-high), axis=0) > 3.e-15
    if np.any(bad):
        assert depth < 22, "unresolved angular integral"
        sub = [k[bad] for k in cells]
        m = (sub[0]+sub[1])/2
        high[:, bad] = (prism_cells(v, L, [sub[0], m, *sub[2:]], depth+1)
                        + prism_cells(v, L, [m, sub[1], *sub[2:]], depth+1))
    return high


def prism(v, L):
    """Two longitudinal bands per side, two depth bands per end plate.
    Independent surface areas below. No closure fitting or balancing.
    """
    n = len(v)
    E = np.zeros((2*n+4, 2*n+4))
    for cells in chords(v):
        i, j = cells[-2:]
        w, r, u, f, F, g, G, h, H = prism_cells(v, L, cells)
        for z in range(2):
            left, right = i+z*n, j+z*n
            front, back = 2*n+2*z, 2*n+2*(1-z)
            np.add.at(E, (left, right), f)
            np.add.at(E, (left, j+(1-z)*n), F/2-f)
            # A side band sends (L/2 - f)/2 to its adjacent end.
            # Subtracting primitives isolates the part past the cut.
            for side, first, short, full in [(left, 0, g, G), (right, 1, h, H)]:
                for end, total, part in [(front, f, short), (back, F-f, full-short)]:
                    np.add.at(E, (side, end+first), (w*L/2-part)/2)
                    np.add.at(E, (side, end+1-first), (part-total)/2)
        # Opposite plates. The mixed second difference integrates the
        # cap kernel 2 |x-y| L² / [pi ((x-y)²+L²)²] along the chord.
        shallow, deep = 2*u/np.pi+G-L*w, 2*(r-u)/np.pi+H-L*w
        mixed = (F-G-H+L*w)/2
        E[-4:-2, -2:] += [[shallow.sum(), mixed.sum()], [mixed.sum(), deep.sum()]]
    E += E.T.copy()
    # The divided differences can leave tiny signed zeros on invisible pairs.
    assert E.min() > -1e-13
    return np.maximum(E, 0.)


def geometry(c, j):
    v, ports, L = profile(c, j)
    end = np.roll(v, -1, axis=0)
    area = norm(end-v, axis=1)
    xy = (v+end)/2
    if L:
        E = prism(v, L)
        ports = np.r_[ports, ports+len(v)]
        cut = .37*v[:, 1].max()
        # Horizontal clipping is exact because crossing edges were split.
        def area_moment(q):
            nxt = np.roll(q, -1, axis=0)
            cross = q[:, 0]*nxt[:, 1]-q[:, 1]*nxt[:, 0]
            # The profile runs clockwise in (horizontal, depth) coordinates.
            return -np.r_[cross.sum()/2, cross @ (q+nxt)/6]
        shallow = area_moment(np.minimum(v, [np.inf, cut]))
        caps = np.array([shallow, area_moment(v)-shallow])
        area = np.r_[area*L/2, area*L/2, caps[:, 0], caps[:, 0]]
        coords = np.vstack((xy, caps[:, 1:]/caps[:, :1]))
        xy = np.vstack((xy, xy, coords[-2:], coords[-2:]))
        xy = np.column_stack((xy, np.repeat([.25, .75, 0., 1.], [len(v), len(v), 2, 2])))
        check = None
    else:
        E, check = planar(v)
    wall = np.setdiff1d(np.arange(len(E)), ports)
    a, G, B = area[wall], E[np.ix_(wall, wall)], E[np.ix_(wall, ports)]
    info = dict(dimension=3 if L else 2, length=L, facets=len(a),
                conservation=largest(E.sum(1)-area), symmetry=largest(G-G.T),
                minimum=float(E.min()), crossed_check=check,
                aperture=largest(B.sum(0)-area[ports]), hidden=int(sum(B.sum(1) == 0)))
    assert np.all(area > 0)
    assert info["conservation"] < 1e-12 and info["aperture"] < 1e-12, info
    assert info["symmetry"] < 1e-13 and info["minimum"] >= 0
    assert check is None or check < 1.e-13
    assert c != 2 or info["hidden"] > 0
    return a, G, B, xy[wall], info, (v[wall[wall < len(v)]], end[wall[wall < len(v)]])



def pp(delta, w):
    return 100*largest(delta/w[:, None])


def pilots(search=False):
    B = .2*np.repeat(np.eye(2), 2, axis=0)
    values = []
    for wiring in [[1, 0, 3, 2], [2, 3, 0, 1]]:
        G = .8*np.eye(4)[wiring]
        S = B.T @ solve(np.eye(4)/.9-G, B)
        values.append(float(S[0, 1]/B[:, 0].sum()))
    assert values[0] == 0 and abs(values[1]-.18*.72/(1-.72**2)) < 1e-15

    # The source omits the biased cuts. Invert rounded pilot numbers only,
    # searching all mirror-symmetric pigment-preserving subdivisions.
    targets = np.array([[1.30, 1.03, 1.33], [2.55, 1.17, 1.64],
                        [4.64, 1.25, 2.44], [6.17, 1.59, 3.17]])
    candidates = ([x for x in combinations(range(1, 64), 3) if 32 in x]
                  if search else [(4, 16, 32)])
    def rows(depth, cuts):
        u = np.arange(65)/64
        segments = []
        for side in [0, 1]:
            q = np.column_stack((side+(.5-side)*u, depth*u))
            segments.append(np.stack([q[:-1], q[1:]], axis=1))
        q = np.column_stack((np.arange(5)/4, np.zeros(5)))
        segments.append(np.stack([q[:-1], q[1:]], axis=1))
        x, y = np.vstack(segments).transpose(1, 0, 2)
        def d(a, b):
            return norm(a[:, None]-b, axis=2)
        E = .5*abs(d(x, x)+d(y, y)-d(x, y)-d(y, x))
        E[:64, :64] = E[64:128, 64:128] = E[128:, 128:] = 0
        a = norm(x-y, axis=1)
        assert largest(E.sum(1)-a) < 1e-12
        B, G, a = E[:128, 128:], E[:128, :128], a[:128]
        rho = np.tile(np.where(u[:-1] < .5, .85, .25), 2)
        white = np.diag(a)-G
        H = np.diag(a/rho)-G
        S = B.T @ solve(H, B)
        W = solve(white, np.eye(128))
        def score(bounds):
            group = np.searchsorted(bounds, np.arange(64), side="right")
            P = np.eye(8)[np.r_[group, group+4]]
            Y = solve(P.T @ H @ P, P.T @ B)
            R = B-H @ P @ Y
            return [pp(S-B.T @ P @ Y, B.sum(0)), pp(R.T @ W @ R, B.sum(0))]
        return score((16, 32, 48))[0], np.array([score(x) for x in cuts])
    uniform, biased = zip(*(rows(h, candidates) for h in [.5, 1., 2., 4.]))
    diffs = abs(np.array(biased)-targets[:, None, 1:]).max(axis=(0, 2))
    best = int(diffs.argmin())
    scores = np.column_stack([uniform, np.array(biased)[:, best]])
    return dict(same=values[0], opposite=values[1], depths=[.5, 1, 2, 4],
                target=targets.tolist(), measured=scores.tolist(),
                inferred_cuts=candidates[best], candidates=len(candidates),
                rounded_matches=int(sum(diffs < .005)),
                reproduced=bool(largest(scores-targets) < .005))


def partition(a, G, B):
    """Area-weighted Ward merge, then best single moves on fixed probes."""
    n = len(a)
    w = B.sum(0)
    profiles = [B/a[:, None]]
    for rho in (.7, 1.):
        profiles.append(solve(np.diag(a/rho)-G, B))
    X = np.hstack([x/np.sqrt(w) for x in profiles])
    groups = np.arange(n)
    masses = a.copy()
    while len(X) > 8:
        i, j = np.triu_indices(len(X), 1)
        cost = ((X[i]-X[j])**2).sum(1)/(1/masses[i]+1/masses[j])
        k = cost.argmin()
        u, v = i[k], j[k]
        X[u] += (X[v]-X[u])*masses[v]/(masses[u]+masses[v])
        masses[u] += masses[v]
        X, masses = np.delete(X, v, 0), np.delete(masses, v)
        groups[groups == v] = u
        groups[groups > v] -= 1

    # Model selection uses only constant canonical probes. Penalize both
    # the worst port and the trace. Update the coarse blocks by rank two.
    probes = (.52, .86, 1.)
    refs = [np.diag(B.T @ solve(np.diag(a/rho)-G, B))/w for rho in probes]
    eye = np.eye(8)
    for _ in range(16):
        P = eye[groups]
        row, dest = np.nonzero((P == 0) & (P.sum(0)[groups, None] > 1))
        row, dest = np.r_[row, 0], np.r_[dest, groups[0]]
        change = eye[dest]-P[row]
        A = P.T @ a+change*a[row, None]
        Z = P.T @ B+change[:, :, None]*B[row, None, :]
        V = change[:, :, None]*(G @ P)[row, None, :]
        # Planar facets have zero self exchange, including end plates.
        assert not np.any(G.diagonal())
        Q = P.T @ G @ P+V+V.transpose(0, 2, 1)
        cost = np.zeros(len(row))
        for rho, ref in zip(probes, refs):
            Y = solve(A[:, :, None]/rho*eye-Q, Z)
            loss = ref-(Z*Y).sum(1)/w
            cost += loss.max(1)+loss.mean(1)
        best = cost.argmin()
        if cost[best] >= cost[-1]-1.e-14:
            break
        groups[row[best]] = dest[best]
    return eye[groups]


def paints(coords, a, P, seed):
    rng = np.random.default_rng(seed)
    xyz = (P.T @ (a[:, None]*coords))/(P.T @ a)[:, None]
    xyz = (xyz-xyz.min(0))/np.ptp(xyz, axis=0).clip(min=1e-12)
    x, y = xyz[:, :2].T
    edits = [np.full(8, r) for r in (1., .99, .96, .85, .65, .5, .25, .08, .02)]
    for u in (x, y):
        edits.extend([.03+.93*u, .96-.93*u])
        for lo, hi in [(.03, .96), (.02, .99)]:
            mask = np.argsort(np.argsort(u)) < 4
            edits.extend([np.where(mask, lo, hi), np.where(mask, hi, lo)])
    # Illustrative short/middle/long band reflectances, not measurements.
    for dark, bright in [([.06,.13,.29], [.23,.39,.63]),
                         ([.09,.19,.37], [.36,.57,.82]),
                         ([.055,.06,.065], [.59,.63,.65])]:
        blend = rng.random(8)
        edits.extend(d+(b-d)*blend for d, b in zip(dark, bright))
    for i in range(34):
        match i % 4:
            case 0:
                edits.append(.02+.97*rng.beta(.35, .35, 8))
            case 1:
                edits.append(.02+.97*rng.beta(2, 2, 8))
            case 2:
                edits.append(rng.dirichlet([.4, .6, .3], 8) @ [.02, .38, .99])
            case 3:
                edits.append(np.where(rng.permutation(8) < (i % 7+1), .02, .99))
    # A repeated binary mask is redrawn, never a repeated geometry.
    seen = set()
    for i, r in enumerate(edits):
        while tuple(r) in seen:
            r = np.where(rng.permutation(8) < rng.integers(1, 8), .02, .99)
        edits[i] = r
        seen.add(tuple(r))
    assert len(seen) == len(edits) == 64
    return edits


def continuous(coords):
    x, y = coords[:, :2].T
    y = y/y.max()
    z = coords[:, 2] if coords.shape[1] == 3 else 0.
    for u in [y, x, x+2*y+z, 3*x-y+2*z]:
        for phase in (0., np.pi/2):
            yield .505+.485*np.cos(2*np.pi*u+phase)


def quantize(A, Q, Z):
    i, j = np.triu_indices(8, 1)
    payload = np.r_[Q[i, j], Z.ravel(), A].astype("<f2").tobytes()
    assert len(payload) == 136
    raw = np.frombuffer(payload, dtype="<f2").astype(float)
    g = np.zeros_like(Q)
    g[i, j] = g[j, i] = raw[:28]
    z, a = raw[28:60].reshape(8, 4), raw[60:]
    # Do not clip small negative diagonals. That would break the furnace.
    np.fill_diagonal(g, a-g.sum(1)-z.sum(1))
    return a, g, z


def blind(a, b, B, rho, w):
    """Only one-point quantities enter the two connectivity-blind closures."""
    f = 1-b/a
    q = B.T @ f
    d = B.T @ (rho*f)
    one = B.T @ ((rho/a)[:, None]*B)
    # Sherman-Morrison for Gwm = (a-b)(a-b)^T / sum(a-b).
    wm = one+np.outer(d, d)/np.dot(a*f, 1-rho*f)
    # Diffuse Kulla-Conty analog. Missing white directional albedo q/w,
    # scalar mean reflectance, and area-averaged escape probability e.
    alpha, e = a @ rho/a.sum(), w.sum()/a.sum()
    shape = np.outer(q, q)/q.sum()
    kc = one+shape*(alpha**2*e/(1-alpha*(1-e)))
    return wm, kc, one, shape, q.sum()


FIELDS = ("error", "bound", "symmetric", "area", "f16_increment", "f16_total",
          "best", "wm", "kc", "kc_oracle_power", "single", "min_delta",
          "min_slack", "entry_excess", "residual_factor", "identity", "gram",
          "best_including_oracle")


def evaluate(c, j):
    a, G, B, coords, info, outline = geometry(c, j)
    P = partition(a, G, B)
    A, Q, Z = P.T @ a, P.T @ G @ P, P.T @ B
    aq, gq, zq = quantize(A, Q, Z)
    white = np.diag(a)-G
    D = np.column_stack((B, white @ P, a[:, None]*P))
    W = solve(white, np.eye(len(a)))
    K = D.T @ W @ D
    w, b = B.sum(0), B.sum(1)
    assert largest(w-w.mean()) < 1e-12 and len(w) == 4
    data = []
    for index, r in enumerate(paints(coords, a, P, SEED+25*c+j)):
        rho = P @ r
        H = np.diag(a/rho)-G
        exact = solve(H, B)
        S = B.T @ exact
        Y = solve(np.diag(A/r)-Q, Z)
        Sc = Z.T @ Y
        Sq = zq.T @ solve(np.diag(aq/r)-gq, zq)
        delta = S-Sc
        R = B-H @ (P @ Y)
        C = np.vstack((np.eye(4), -Y, -(1/r-1)[:, None]*Y))
        M = C.T @ K @ C
        diag = np.maximum(0., M.diagonal())
        upper = np.sqrt(np.outer(diag, diag))
        wm, kc, one, shape, power = blind(a, b, B, rho, w)
        ew, ek = pp(S-wm, w), pp(S-kc, w)
        # Total multibounce power depends on connectivity. Keep the
        # oracle-assisted comparison separate from the blind benchmark.
        ideal = one+shape*((S-one).sum()/power)
        eo = pp(S-ideal, w)
        def mineig(T):
            return eigvalsh(.5*(T+T.T))[0]
        data.append([pp(delta, w), pp(upper, w),
                     100*largest(delta/np.sqrt(np.outer(w, w))), 100*largest(delta)/w.sum(),
                     pp(Sq-Sc, w), pp(Sq-S, w), min(ew, ek), ew, ek, eo, pp(S-one, w),
                     mineig(delta), mineig(M-delta), (abs(delta)-upper).max(),
                     largest(R-D @ C), largest(delta-R.T @ (exact-P @ Y)),
                     largest(M-R.T @ W @ R), min(ew, ek, eo)])
        if index == 0:
            info.update(white=largest(S.sum(1)-w), coarse=largest(Sc.sum(1)-w),
                        half=largest(Sq.sum(1)-zq.sum(0)),
                        half_original=largest(Sq.sum(1)-w),
                        min_half_diag=float(gq.diagonal().min()),
                        neg_half_diag=int(sum(gq.diagonal() < 0)))
    stress = []
    for rho in continuous(coords):
        H = np.diag(a/rho)-G
        S = B.T @ solve(H, B)
        # P^T H P uses area-harmonic albedo. Also score arithmetic repaint.
        harm = Z.T @ solve(P.T @ H @ P, Z)
        arithmetic = Z.T @ solve(np.diag(A*A/(P.T @ (a*rho)))-Q, Z)
        stress.append([pp(S-harm, w), pp(S-arithmetic, w)])
    info.update(group=P.argmax(1).tolist(), seed=SEED+25*c+j, case=j,
                family=CLASSES[c], ports=w.tolist())
    return info, data, stress, (*outline, P.argmax(1)[:len(outline[0])])



def stats(v):
    return dict(median=float(np.median(v)), mean=float(v.mean()),
                p95=float(np.percentile(v, 95)), max=float(v.max()))


def summarize(data, stress, info):
    x = dict(zip(FIELDS, data.T))
    metrics = {key: stats(x[key]) for key in FIELDS[:11]}
    metrics["tightness"] = stats(x["bound"]/x["error"])
    metrics["reduction"] = {k: metrics["best"][k]/v for k, v in metrics["error"].items()}
    assisted = stats(x["best_including_oracle"])
    gains = {k: assisted[k]/v for k, v in metrics["error"].items()}
    metrics["oracle_challenge"] = dict(best=assisted, reduction=gains,
        verdict="PASS" if min(gains["mean"], gains["p95"]) >= 3 else "KILLED")
    metrics["stress"] = dict(harmonic=stats(stress[:, 0]), arithmetic=stats(stress[:, 1]),
                             passes=int(sum(stress[:, 0] <= LIMIT)), n=len(stress))
    for key in ("min_delta", "min_slack"):
        metrics[key] = float(x[key].min())
    for key in ("entry_excess", "residual_factor", "identity", "gram"):
        metrics[key] = float(x[key].max())
    for key in ("white", "coarse", "half", "half_original", "conservation",
                "symmetry", "aperture", "hidden"):
        metrics[key] = max(g[key] for g in info)
    metrics.update(min_half_diag=min(g["min_half_diag"] for g in info),
                   neg_half_diag=sum(g["neg_half_diag"] for g in info),
                   n3d=sum(g["dimension"] == 3 for g in info),
                   min_exchange=min(g["minimum"] for g in info),
                   crossed_check=max((g["crossed_check"] or 0) for g in info))
    counts = dict(psd_lower=int(sum(x["min_delta"] < -1e-10)),
                  psd_upper=int(sum(x["min_slack"] < -1e-10)),
                  entry=int(sum(x["entry_excess"] > 1e-10)))
    passed, certified = x["error"] <= LIMIT, x["bound"] <= LIMIT
    metrics.update(n=len(passed), passes=int(sum(passed)), fraction=float(passed.mean()),
                   certified=int(sum(certified)), false_safe=int(sum(certified & ~passed)),
                   violations=counts,
                   cavities_passing=int(sum(passed.reshape(-1, 64).mean(1) >= .95)))
    metrics["gates"] = dict(accuracy=metrics["fraction"] >= .95,
                            certificate=sum(counts.values()) == 0,
                            furnace=max(metrics["white"], metrics["coarse"]) < 1.e-11,
                            reduction_mean=metrics["reduction"]["mean"] >= 3,
                            reduction_p95=metrics["reduction"]["p95"] >= 3)
    return metrics


def plate(data, sections, summaries, verdict):
    import os
    # The sandbox's macOS font inventory can lack _items. Use bundled fonts.
    os.environ["MPL_IGNORE_SYSTEM_FONTS"] = "1"
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    from matplotlib.collections import LineCollection
    from matplotlib.lines import Line2D
    from matplotlib.ticker import FuncFormatter

    ink, grid = "#182c40", "#dae3e8"
    plt.rcParams.update({"font.size": 9.5, "text.color": ink, "axes.labelcolor": ink,
                         "xtick.color": ink, "ytick.color": ink, "axes.edgecolor": grid,
                         "axes.spines.top": False, "axes.spines.right": False,
                         "axes.titleweight": "bold", "axes.titlepad": 12})
    fig, ((a, b), (c, d)) = plt.subplots(2, 2, figsize=(14, 9.5))
    fig.subplots_adjust(left=.071, right=.968, bottom=.10, top=.85, wspace=.23, hspace=.50)
    fig.text(.053, .946, "Recolorable micro-cavity transport", fontsize=22, weight="bold")
    fig.text(.054, .906, "100 cavities    /    24 finite 3D pits    /    64 edits each    /    "
             "8 groups × 4 spatial ports    /    max incoming-normalized error in pp", size=11)
    fig.text(.963, .944, "POOLED " + verdict, ha="right", size=17, weight="bold",
             color="#aa3e2d" if verdict == "KILLED" else "#00846e")
    a.set_title("A    Geometry-only partitions", loc="left")
    a.set(xlim=(0, 4), ylim=(-.15, 2.05))
    a.axis("off")
    palette = np.array(["#006d77", "#e76f51", "#32469b", "#ecab2d",
                        "#9a469f", "#549843", "#45a8cf", "#893c31"])
    for i, (start, end, labels) in enumerate(sections):
        lines = np.stack((start, end), axis=1)
        lines[:, :, 0] = i+.08+.84*lines[:, :, 0]
        lines[:, :, 1] = 1.72-.84*lines[:, :, 1]
        a.add_collection(LineCollection(lines, colors=palette[labels], linewidths=4))
        a.text(i+.5, 1.9, CLASSES[i], ha="center", color=COLORS[i], weight="bold")
    a.text(.0, -.11, "Fixed section #9 in each family. Group colors are local to each cavity.", size=9)
    b.set_title("B    Can the certificate screen an edit?", loc="left")
    upper = max(data[:, :, 1].max()*1.3, 10)
    lower = min(data[:, :, 0].min()*.75, .01)
    b.set(xscale="log", yscale="log", xlim=(lower, upper), ylim=(lower, upper),
          xlabel="Actual error (pp)", ylabel="Certified upper bound (pp)")
    b.plot([lower, upper], [lower, upper], lw=1, c=ink)
    b.axvline(LIMIT, color=ink, lw=.9, ls="--")
    b.axhline(LIMIT, color=ink, lw=.9, ls="--")
    for arr, color in zip(data, COLORS):
        b.scatter(*arr[:, :2].T, s=6, color=color, linewidths=0, alpha=.42)
    b.text(.975, .065, "Dashed lines at 2.5 pp", ha="right", transform=b.transAxes)
    b.legend([Line2D([], [], marker="o", color=k, lw=0, ms=6) for k in COLORS],
             CLASSES, frameon=False, loc="upper left", ncol=4, fontsize=8.5, columnspacing=.55)
    c.set_title("C    Error distributions and 95th percentiles", loc="left")
    c.set(yscale="log", ylabel="Error (pp)", xlim=(-.52, 3.52))
    c.grid(axis="y", color=grid, lw=.6)
    c.axhline(LIMIT, color=ink, lw=.95, ls="--")
    c.set_xticks(range(4), CLASSES)
    for i, (k, color, label) in enumerate(zip([0, 6, 10], ["#007f77", "#d27227", "#758498"],
                                               ["8 groups", "Best blind", "Single bounce"])):
        pos = np.arange(4)+(i-1)*.23
        sample = data[:, :, k].T
        c.boxplot(sample, positions=pos, widths=.165, patch_artist=True, manage_ticks=False,
                  showfliers=False, whis=(5, 95), boxprops=dict(facecolor=color, edgecolor=color),
                  whiskerprops=dict(color=color), capprops=dict(color=color),
                  medianprops=dict(color="white", linewidth=1.5))
        c.scatter(pos, np.percentile(sample, 95, axis=0), s=17, color=color, label=label, zorder=5)
    c.legend(frameon=False, ncol=3, loc="lower center", bbox_to_anchor=(.5, -.245))
    c.yaxis.set_major_formatter(FuncFormatter(lambda value, _: f"{value:g}"))
    d.set_title("D    Half precision and certificate tightness", loc="left")
    d.axis("off")
    d.set(xlim=(0, 1), ylim=(0, 1))
    positions = [.01, .33, .48, .65, .80, .96]
    for x, title in zip(positions, ["Family", "p95", "max", "p50", "p95", "max"]):
        d.text(x, .795, title, ha="left" if x < .1 else "right", size=9)
    d.text(.35, .905, "136 B drift (pp)", ha="center", weight="bold")
    d.text(.77, .905, "Bound / error (×)", ha="center", weight="bold")
    for i, name in enumerate((*CLASSES, "All")):
        m = summaries[name]
        y = .688-i*.103
        d.axhline(y+.072, color=grid, lw=.8)
        d.text(.01, y, name, color=COLORS[i] if i < 4 else ink, weight="bold")
        values = [m["f16_increment"][k] for k in ("p95", "max")]
        values += [m["tightness"][k] for k in ("median", "p95", "max")]
        for j, (x, val) in enumerate(zip(positions[1:], values)):
            d.text(x, y, f"{val:.4f}" if j < 2 else f"{val:.2f}", ha="right")
    d.text(.01, .14, "Max white residual     full %.1e     coarse %.1e     f16 %.1e" %
           (m["white"], m["coarse"], m["half"]), size=9.5)
    d.text(.01, .03, "Mean gain %.2f×  /  p95 gain %.2f×  /  target 3×" %
           (m["reduction"]["mean"], m["reduction"]["p95"]), weight="bold")
    fig.text(.054, .013, "Whiskers span p05–p95. Dots mark p95. Half precision uses decoded port weights for the furnace check.", size=9)
    fig.savefig(OUT/"cook_01_cavity_plate.png", dpi=160, facecolor="white")
    plt.close(fig)


def main():
    pilot = pilots("--recover-cuts" in sys.argv)
    print("Pilots", pilot, flush=True)
    info, data, stress, sections = [], [], [], []
    for c in range(4):
        for j in range(25):
            meta, scores, extra, outline = evaluate(c, j)
            info.append(meta)
            data.append(scores)
            stress.append(extra)
            if j == 8:
                sections.append(outline)
            if j % 5 == 4:
                print(CLASSES[c], j+1, "of 25", flush=True)
        print(CLASSES[c], "complete", flush=True)
    data, stress = np.array(data), np.array(stress)
    assert data.shape == (100, 64, len(FIELDS)) and stress.shape == (100, 8, 2)
    assert np.isfinite(data).all() and np.all(data[:, :, 0] > 0)
    summaries = {}
    for name, mask in [("All", np.ones(100, bool)),
                       *((k, np.arange(100)//25 == i) for i, k in enumerate(CLASSES)),
                       *((f"{k}D", np.array([g["dimension"] == k for g in info])) for k in [2, 3])]:
        m = summarize(data[mask].reshape(-1, len(FIELDS)), stress[mask].reshape(-1, 2),
                      [x for x, take in zip(info, mask) if take])
        summaries[name] = m
        print(name, f'{m["passes"]}/{m["n"]} within {LIMIT} pp, {m["certified"]} certified',
              "\n  gates", m["gates"], "\n  violation counts", m["violations"],
              "\n  furnace", [m[k] for k in ("white", "coarse", "half")],
              "\n  error", m["error"], "\n  best blind", m["best"],
              "\n  gain", m["reduction"], "\n  tightness", m["tightness"],
              "\n  extra oracle challenge", m["oracle_challenge"])
    ok = all(summaries["All"]["gates"].values()) and all(
        summaries[name]["gates"]["accuracy"] for name in CLASSES)
    verdict = "PASS" if ok else "KILLED"
    print(verdict, flush=True)
    # Persist the complete numerical record independently of the plot backend.
    peak = resource.getrusage(resource.RUSAGE_SELF).ru_maxrss
    mb = peak*(1 if sys.platform == "darwin" else 1024)/1e6
    print("Peak RSS before serialization (MB)", mb)
    with (OUT/"cook_01_results.json").open("w") as out:
        json.dump(dict(verdict=verdict, pilots=pilot, summary=summaries,
                       setup=dict(seed=SEED, limit_pp=LIMIT, minimum_fraction=.95,
                                  min_reduction=3, certificate_tol=1e-10, white_tol=1e-11,
                                  groups=8, ports=4, payload_bytes=136, peak_before_json_MB=mb,
                                  python=sys.version.split()[0], numpy=np.__version__),
                       fields=FIELDS, stress_fields=["harmonic", "arithmetic"]),
                  out, indent=2, allow_nan=False)
        # Stream case arrays to avoid materializing a second full JSON tree.
        out.seek(out.tell()-1)
        out.write(', "geometries": [\n')
        for i, g in enumerate(info):
            if i:
                out.write(",\n")
            json.dump(dict(**g, scores=data[i].tolist(), stress=stress[i].tolist()), out,
                      allow_nan=False, separators=(",", ":"))
        out.write("\n]}\n")
    plate(data.reshape(4, 1600, -1), sections, summaries, verdict)
    peak = resource.getrusage(resource.RUSAGE_SELF).ru_maxrss
    print("Peak RSS including plate (MB)", peak*(1 if sys.platform == "darwin" else 1024)/1e6)


if __name__ == "__main__":
    main()
