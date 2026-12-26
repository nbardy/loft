"""Fit chartwise P1 phases on the actual GNM skin. No masks enter the score.

The Lane C orientation forest and weights are frozen before refinement.
Each connected chart has a best exact 1-form in that weighted inner product.
A binary spatial cut can disconnect several components. A bottom-up pass
compares retaining a node to splitting it and paying for each new mm of seam.
"""
from pathlib import Path
import hashlib
import json
import sys

import numpy as np
from scipy.optimize import brentq
from scipy.sparse import coo_matrix, csgraph
from scipy.sparse.linalg import spsolve
from scipy.spatial.transform import Rotation
from scipy.special import ellipe

HERE = Path(__file__).resolve().parent
OUT = HERE.parents[1]
HEAD = OUT / "character-weights/gnm_head.npz"
sys.dont_write_bytecode = True
sys.path.insert(0, str(OUT / "aaa_hero_unified"))
from bake_unified_tables import vertex_normals, compute_langer_3d, smooth, unit3

F = np.float32
K = np.pi  # radians/mm for a 2 mm wavelength
BUDGET = .135  # fixed a priori, with 1.5 percentage points of headroom
REGIONS = ["remainder", "left eye", "right eye", "lips", "nose", "left cheek", "right cheek"]


def dot(x, y):
    return np.einsum("...i,...i->...", x, y)


def length(x):
    return np.sqrt(dot(x, x))


def geometry():
    with np.load(HEAD, allow_pickle=False) as data:
        p = data["template_vertex_positions"].astype(float) * 1000
        tri = data["triangles"].astype(int)
        groups = dict(zip(data["vertex_group_names"].astype(str), data["vertex_groups"].astype(bool)))
        f = tri[groups["skin"][tri].all(1)]
    axes = compute_langer_3d(p / 10, vertex_normals(p, tri), groups, tri).astype(float)
    lab = np.zeros(len(p), int)
    for k, mask in enumerate([
        groups["left_orbital_region"] | groups["left_infraorbital_region"],
        groups["right_orbital_region"] | groups["right_infraorbital_region"],
        groups["upper_lip"] | groups["lower_lip"], groups["nose_region"],
        groups["left_cheek_region"] | groups["left_zygomatic_region"],
        groups["right_cheek_region"] | groups["right_zygomatic_region"]]):
        lab[mask] = k + 1
    region = np.sort(lab[f], axis=1)[:, 1]
    assert np.array_equal(np.unique(f), np.arange(groups["skin"].sum()))
    p = p[:groups["skin"].sum()]
    x = p[f]
    cross = np.cross(x[:, 1] - x[:, 0], x[:, 2] - x[:, 0])
    area, normal = length(cross) / 2, unit3(cross)
    assert np.min(area) > 0
    grad = np.cross(normal[:, None], np.roll(x, 1, axis=1) - np.roll(x, -1, axis=1))
    grad /= 2 * area[:, None, None]

    # Lexicographic edge order and the first incident face match Lane C's sign gauge.
    side = np.stack([f, np.roll(f, -1, axis=1)], axis=2).reshape(-1, 2)
    edge, first, inv, count = np.unique(np.sort(side, axis=1), axis=0,
        return_index=True, return_inverse=True, return_counts=True)
    assert count.max() == 2
    last = np.zeros(len(edge), int)
    np.maximum.at(last, inv.ravel(), np.arange(len(side)))
    interior = count == 2
    i, j = first[interior] // 3, last[interior] // 3
    edge = edge[interior]

    axes = axes[f]
    axes *= np.where(dot(axes, axes[:, :1])[:, :, None] < 0, -1., 1.)
    d = np.cross(normal, axes.mean(1))
    coherence, d = length(d), unit3(d)
    align = dot(d[i], d[j])
    join = (region[i] == region[j]) & (abs(align) > .35)
    forest = csgraph.minimum_spanning_tree(coo_matrix(
        (1.01 - abs(align[join]), (i[join], j[join])), shape=(len(f),) * 2).tocsr())
    tree = (forest + forest.T).tocsr()
    _, patch = csgraph.connected_components(tree, directed=False)
    sign = np.zeros(len(f))
    for root in range(len(f)):
        if sign[root]:
            continue
        sign[root] = 1
        stack = [root]
        while stack:
            t = stack.pop()
            for s in tree.indices[tree.indptr[t]:tree.indptr[t + 1]]:
                if not sign[s]:
                    sign[s] = sign[t] * (1 if d[s] @ d[t] >= 0 else -1)
                    stack.append(s)
    forbid = (patch[i] != patch[j]) | (align * sign[i] * sign[j] < .35)
    weak = coherence < .72
    weak[i[forbid]] = weak[j[forbid]] = True
    w = area * np.where(weak, .08, 1.) * (.05 + .95 * smooth(.45, .98, coherence))
    return p, f, region, patch, area, grad, w, K*d*sign[:, None], edge, i, j, forbid


def project(f, chart, grad, w, target):
    # Duplicate corner degrees of freedom only at chart transitions. Pin one per component.
    keys, dof = np.unique(np.c_[np.repeat(chart, 3), f.ravel()], axis=0, return_inverse=True)
    dof = dof.reshape(f.shape)
    blocks = (grad @ grad.transpose(0, 2, 1)) * w[:, None, None]
    L = coo_matrix((blocks.ravel(), (np.repeat(dof, 3, axis=1).ravel(),
                    np.tile(dof, (1, 3)).ravel())), shape=(len(keys),)*2).tocsr()
    b = np.bincount(dof.ravel(), weights=(dot(grad, target[:, None])*w[:, None]).ravel())
    free = np.ones(len(keys), bool)
    free[np.unique(keys[:, 0], return_index=True)[1]] = False
    sol = np.zeros(len(keys))
    sol[free] = spsolve(L[free][:, free], b[free])
    normal_residual = float(length(L @ sol - b) / length(b))
    assert normal_residual < 1e-8
    phi = sol[dof]
    g = np.einsum("tij,ti->tj", grad, phi)
    return phi, g, length(g - target) / K, normal_residual


def subdivide(c, center, i, j, forbid):
    # Median along the longest principal axis guarantees logarithmic depth.
    n = np.bincount(c)
    def reduce(a):
        return np.bincount(c, a)/n
    x = center - np.stack([reduce(a) for a in center.T], axis=1)[c]
    covariance = np.array([[reduce(a*b) for b in x.T] for a in x.T]).transpose(2, 0, 1)
    axis = np.linalg.eigh(covariance)[1][:, :, -1]
    order = np.lexsort((np.arange(len(c)), dot(x, axis[c]), c))
    half = np.empty(len(c), bool)
    half[order] = np.arange(len(c)) < np.repeat(np.cumsum(n) - n//2, n)
    ok = (c[i] == c[j]) & (half[i] == half[j]) & ~forbid
    graph = coo_matrix((np.ones(ok.sum()), (i[ok], j[ok])), shape=(len(c),)*2)
    return csgraph.connected_components(graph, directed=False)[1]


def prune(levels, total_w, target_rms):
    # A shared seam disappears from descendants, so its physical length is charged once.
    def choose(price):
        error = cost = np.zeros(len(levels[-1][0]))
        decisions = []
        for _, local, must_cut, seam, parent in reversed(levels[:-1]):
            finer = np.bincount(parent, error)
            cost = np.bincount(parent, cost) + seam
            split = must_cut | (finer + price*cost < local)
            error = np.where(split, finer, local)
            cost *= split
            decisions.append(split)
        return np.sqrt(error.sum()/total_w), decisions[::-1]
    # Supported points of the tree's error/seam trade-off. This is a discrete staircase.
    # Above this price the first seam alone costs more than fitting any node.
    # The remaining splits separate incompatible, oppositely oriented faces.
    lo = 0.
    hi = 1 + max(np.max(local[seam>0]/seam[seam>0])
                 for _, local, _, seam, _ in levels[:-1])
    for _ in range(48):
        mid = .5*(lo+hi)
        if choose(mid)[0] <= target_rms:
            lo = mid
        else:
            hi = mid
    rms, decisions = choose(lo)
    c = levels[-1][0].astype(np.int64)
    for (label, *_), split in zip(reversed(levels[:-1]), reversed(decisions)):
        c = np.where(split[label], c+len(split), label)
    return np.unique(c, return_inverse=True)[1].ravel(), float(rms), float(lo)


def synchronize(f, chart, phi, target, edge, i, j, ell):
    # Integrate complex disagreement exactly along the linear edge. Reversing an
    # axial direction requires pi - phi to preserve both sin(phi) and its derivative.
    def endpoint(t):
        return (phi[t, None, :] * (f[t, None, :] == edge[:, :, None])).sum(2)
    rev = dot(target[i], target[j]) < 0
    delta = endpoint(i) - np.where(rev[:, None], K - endpoint(j), endpoint(j))
    coef = ell * np.sinc((delta[:, 1]-delta[:, 0])/(2*K)) * np.exp(-1j*delta.mean(1))
    a, b = chart[i], chart[j]
    n = chart.max()+1
    def matrix(sel):
        return coo_matrix((coef[sel], (a[sel], b[sel])), shape=(n, n)).tocsr()
    A, B = matrix(~rev), matrix(rev)
    A, B = A + A.conj().T, B + B.T
    degree = np.bincount(np.r_[a, b], np.tile(ell, 2), minlength=n)
    def chord(u):
        correlation = (np.conj(u[a])*coef*np.where(rev, np.conj(u[b]), u[b])).real.sum()
        return float(np.sqrt(max(0., 2-2*correlation/ell.sum())))
    u = np.ones(n, complex)
    before = chord(u)
    for _ in range(256):
        v = degree*u + A @ u + B @ u.conj()
        u = np.divide(v, abs(v), out=u, where=abs(v) > 0)
    after = chord(u)
    assert after <= before + 1e-10
    return phi + np.angle(u)[chart, None], dict(chord_rms_before=before, chord_rms_after=after)


def seam_window(f, edge, area):
    # In each barycentric subtriangle let r be affine with nodal values 0 on cut
    # vertices and cut edge midpoints and 1 elsewhere (including face centers).
    # smoothstep(0,h,r) is continuous even when all three corners touch cuts.
    h = .5
    v = np.isin(f, edge)
    side = np.sort(np.stack([f, np.roll(f, -1, axis=1)], axis=2), axis=2)
    def code(a):
        return a[..., 0]*(int(f.max())+1) + a[..., 1]
    e = np.isin(code(side), code(edge))
    assert e.sum() == 2*len(edge)
    # r has density 2r or 2(1-r) for one or two zero-valued nodes respectively.
    one_zero, two_zero = .3*h*h, h - .3*h*h
    loss = ((v.sum(1)-e.sum(1))*one_zero + e.sum(1)*two_zero)/3
    return v, e, float(100*np.average(loss, weights=area))


def lookup(excess, lut):
    x = np.sqrt(np.clip(np.array(excess, dtype=F)*4, 0, 1))*255
    i = np.minimum(x.astype(int), 254)
    q = lut[i] + (x-i.astype(F))*(lut[i+1]-lut[i])
    assert q.dtype == F
    return q


def arclength():
    def excess(q):
        return 2/np.pi*ellipe(-q*q)-1
    grid = .25*np.linspace(0, 1, 256)**2
    lut = np.array([brentq(lambda x: excess(x)-e, 0., 2., xtol=2e-15)
                    for e in grid], dtype="<f4")
    path = HERE/"ArclengthLUT.bin"
    lut.tofile(path)
    lut = np.fromfile(path, dtype="<f4")
    q = np.linspace(1e-5, float(lut[-1]), 200001)
    e = np.linspace(0, .25, 200001)
    inversion = abs(lookup(excess(q), lut)/q-1)
    recovered = abs(excess(lookup(e, lut).astype(float))-e)/(1+e)
    # Independent geometric check, including Lane C's large-strain probes.
    eps = np.r_[0, np.geomspace(1e-6, .25, 1000), .02, .05, .10, .25]
    x = np.linspace(0, 2, 8193)
    lengths = []
    for b in np.array_split(lookup(eps, lut), 20):
        # Keep q/k in float32, as in the incoming Lane C curve check.
        height = b[:, None]/K*np.sin(K*x)
        lengths.extend(np.hypot(np.diff(height), np.diff(x)).sum(1))
    stored = np.array(lengths)/2-1
    poly = abs(stored-eps)/(1+eps)
    # A full-length error and an excess-relative error differ by (1+e)/e.
    relative_excess = abs(stored[1:]/eps[1:]-1)
    return lut, dict(samples=len(e), segments=8192, polyline_samples=len(poly),
                     max_q_error_pct=float(100*inversion.max()), max_q=float(lut[-1]),
                     elliptic_error_pct=float(100*recovered.max()), polyline_error_pct=float(100*poly.max()),
                     polyline_excess_error_pct=float(100*relative_excess.max()),
                     max_length_error_pct=float(100*max(poly.max(), recovered.max())))


def rigid_test(p, f, phi, lut):
    # Barycentric dual vectors avoid a UV determinant. Test every face without any fade.
    def k(tri):
        x, y = (tri[:, 1:] - tri[:, :1]).transpose(1, 0, 2)
        n = np.cross(x, y)
        g = ((phi[:, 1:2]-phi[:, :1])*np.cross(y, n)
             + (phi[:, 2:3]-phi[:, :1])*np.cross(n, x))/dot(n, n)[:, None]
        assert g.dtype == F
        return length(g)
    x = p.astype(F)[f]
    k0 = k(x)
    assert np.all(k0 > 0)
    def response(ratio):
        return lookup(F(.08)*np.maximum(ratio-F(1.01), 0), lut)
    rotations = Rotation.random(32, random_state=np.random.default_rng(171)).as_matrix().astype(F)
    ratios = np.array([k(x @ r.T + np.array([17, -11, 32], dtype=F))/k0 for r in rotations])
    q = response(ratios)
    compressed = response(k(x*F(.92))/k0)
    return dict(triangles=len(f), rotations=len(rotations), seed=171, tests=q.size,
                min_k0_rad_mm=float(k0.min()), max_ratio_error=float(abs(ratios-1).max()),
                max_q=float(q.max()), nonzero_q=int(np.count_nonzero(q)),
                compressed_active=int(np.count_nonzero(compressed)), compression_q_min=float(compressed.min()))


def main():
    lut, arc = arclength()
    p, f, region, root, area, grad, w, target, edge, i, j, forbid = geometry()
    center = p[f].mean(1)
    ell = length(p[edge[:, 1]]-p[edge[:, 0]])
    def stats(c, g, rel, cuts, residual):
        count = np.bincount(c)
        degrees = np.degrees(np.arccos(np.clip(abs(dot(unit3(g), target))/K, 0, 1)))
        return dict(charts=len(count), cut_edges=int(cuts.sum()), cut_length_mm=float(ell[cuts].sum()),
                    cut_length_pct=float(100*ell[cuts].sum()/ell.sum()), singletons=int((count==1).sum()),
                    singleton_area_pct=float(100*area[count[c]==1].sum()/area.sum()),
                    weighted_rms_pct=float(100*np.sqrt(np.average(rel**2, weights=w))),
                    weighted_axial_rms_degrees=float(np.sqrt(np.average(degrees**2, weights=w))),
                    area_rms_pct=float(100*np.sqrt(np.average(rel**2, weights=area))),
                    normal_residual=residual)
    old_phi, old_g, old_rel, old_res = project(f, root, grad, w, target)
    base = stats(root, old_g, old_rel, forbid, old_res)
    assert abs(base["weighted_rms_pct"]-63.11818057910222) < .001
    print("Frozen Lane C objective", base, flush=True)
    levels, c, rel = [], root, old_rel
    while c.max()+1 < len(f):
        child = subdivide(c, center, i, j, forbid)
        n = c.max()+1
        internal = c[i] == c[j]
        must = np.bincount(c[i[internal & forbid]], minlength=n) > 0
        added = internal & (child[i] != child[j])
        seam = np.bincount(c[i[added]], ell[added], minlength=n)
        parent = c[np.unique(child, return_index=True)[1]]
        levels.append((c, np.bincount(c, w*rel**2), must, seam, parent))
        c = child
        if c.max()+1 < len(f):
            _, _, rel, _ = project(f, c, grad, w, target)
    levels.append((c,))
    sweep = []
    for budget in [.15, .14, .125, .10, .075, BUDGET]:
        chart, rms, price = prune(levels, w.sum(), budget)
        cuts = chart[i] != chart[j]
        sweep.append(dict(budget_pct=100*budget, weighted_rms_pct=100*rms, price_mm=price,
                          charts=int(chart.max()+1), cut_edges=int(cuts.sum()), cut_length_mm=float(ell[cuts].sum())))
    assert np.all(cuts[forbid])
    phi, g, new_rel, residual = project(f, chart, grad, w, target)
    result = stats(chart, g, new_rel, cuts, residual)
    assert abs(rms*100-result["weighted_rms_pct"]) < 1e-6
    phi, seams = synchronize(f, chart, phi, target, edge[cuts], i[cuts], j[cuts], ell[cuts])
    vertex_mask, edge_mask, loss = seam_window(f, edge[cuts], area)
    seams.update(window_mean_loss_pct=loss, touched_faces=int(edge_mask.any(1).sum()),
                 window_width=.5, original_internal_frustrations=int((forbid & (root[i]==root[j])).sum()))
    phi32 = phi.astype(F)
    g32 = np.einsum("tij,ti->tj", grad.astype(F), phi32)
    result["f32_weighted_rms_pct"] = float(100*np.sqrt(np.average((length(g32-target)/K)**2, weights=w)))
    regions = {}
    for idx, name in enumerate(REGIONS):
        sel = region == idx
        regions[name] = dict(faces=int(sel.sum()), before_pct=float(100*np.sqrt(np.average(old_rel[sel]**2, weights=w[sel]))),
                             after_pct=float(100*np.sqrt(np.average(new_rel[sel]**2, weights=w[sel]))))
    rigid = rigid_test(p, f, phi32, lut)
    metrics = dict(mesh=HEAD.name, mesh_sha256=hashlib.sha256(HEAD.read_bytes()).hexdigest(),
                   vertices=len(p), triangles=len(f), area_mm2=float(area.sum()), interior_edges=len(edge),
                   tree_depth=len(levels)-1, budget_pct=100*BUDGET, baseline=base, new=result,
                   seams=seams, tradeoff=sweep, regions=regions, arclength=arc, rigid=rigid)
    np.savez_compressed(HERE/"phase_charts.npz", p=p, f=f, area=area, w=w, region=region, target=target,
        grad=g, old_rel=old_rel, new_rel=new_rel, old_phi=old_phi, chart=chart, phi=phi32,
        cut_edges=edge[cuts], cut_vertex_mask=vertex_mask, cut_edge_mask=edge_mask)
    text = json.dumps(metrics, indent=2, allow_nan=False)
    (HERE/"phase_metrics.json").write_text(text+"\n")
    print(text)
    assert result["f32_weighted_rms_pct"] < 15 and arc["max_length_error_pct"] < .001
    assert arc["polyline_excess_error_pct"] < .001
    assert rigid["max_q"] == 0 and rigid["compressed_active"] == len(f)


if __name__ == "__main__":
    main()
