"""Neutral GNM, in millimetres. Every guide starts on one exterior triangle.
A group is (name, triangle-in-ext, barycentrics, points, radii, section-code).
The leading group is the only geometry promoted to dense interiors.
"""
from pathlib import Path
import numpy as np
from scipy.interpolate import CubicHermiteSpline
from scipy.optimize import nnls
from scipy.sparse import csr_matrix
from scipy.spatial import cKDTree

HEAD = Path(__file__).resolve().parents[2] / 'character-weights' / 'gnm_head.npz'
PI = np.pi


def unit(x):
    return x / np.maximum(np.linalg.norm(x, axis=-1, keepdims=True), 1.e-12)


def dot(a, b):
    return np.sum(a * b, axis=-1)


def smooth(lo, hi, x):
    t = np.clip((x - lo) / (hi - lo), 0., 1.)
    return t*t*(3.-2.*t)


class NeutralHead:
    def __init__(self):
        with np.load(HEAD, allow_pickle=False) as h:
            self.p = h['template_vertex_positions'].astype(float) * 1000
            self.eyes = h['template_joint_positions'].astype(float)[[2, 3]] * 1000
            self.faces = h['triangles'].astype(np.int32)
            self.g = g = {str(k): v > .5 for k, v in zip(h['vertex_group_names'], h['vertex_groups'])}
            exterior = g['skin_exterior'][self.faces].all(axis=1)
            self.ext = self.faces[exterior]
            self.uv = h['triangle_uvs'][exterior]
        a, b, c = self.p[self.faces].transpose(1, 0, 2)
        cross = np.cross(b-a, c-a)
        vn = np.zeros_like(self.p)
        for ids in self.faces.T:
            np.add.at(vn, ids, cross)
        self.sign = np.sign(vn[g['forehead_region'], 2].mean())
        self.vn = self.sign * unit(vn)
        self.norm = self.sign * unit(cross[exterior])
        self.area = np.linalg.norm(cross[exterior], axis=1)

    def lashes(self, side, rng):
        # Trace the two exterior mesh boundary arcs, medial to lateral. The
        # boundary itself is wet. Bind above/below it on front-facing dry skin.
        edges = np.sort(np.concatenate([self.ext[:, [i, (i+1) % 3]] for i in range(3)]), axis=1)
        e, n = np.unique(edges, axis=0, return_counts=True)
        eye = self.g['eye_sockets'] & self.g[side]
        e = e[(n == 1) & eye[e].all(axis=1)]
        assert len(e) == 40
        ids = np.unique(e)
        med, lat = ids[np.argsort(abs(self.p[ids, 0]))[[0, -1]]]
        arcs = []
        for v in e[(e == med).any(1)].ravel():
            if v == med:
                continue
            arc = [med, v]
            while arc[-1] != lat:
                adj = e[(e == arc[-1]).any(1)].ravel()
                arc.append(next(i for i in adj if i not in arc))
            assert len(arc) == 21
            arcs.append(self.p[arc])
        center = self.eyes[0 if side == 'left' else 1]
        sign = np.sign(center[0])
        candidates = np.flatnonzero((self.norm[:, 2] > .23) &
                                    self.g[side][self.ext].all(axis=1) &
                                    (np.linalg.norm(self.p[self.ext].mean(1)-center, axis=1) < 23))
        tris = self.p[self.ext[candidates]]
        a, b, c = tris.transpose(1, 0, 2)
        inv = np.linalg.pinv(np.stack((b-a, c-a), axis=-1))
        for arc, up, count in zip(sorted(arcs, key=lambda r: -r[:, 1].mean()), (1, -1), (128, 68)):
            length = np.r_[0, np.cumsum(np.linalg.norm(np.diff(arc, axis=0), axis=1))]
            s = .085 + .87 * (np.arange(count) + rng.uniform(.14, .86, count)) / count
            edge = np.array([np.interp(s*length[-1], length, col) for col in arc.T]).T
            target = edge + [0, up*.61, .5]
            target[:, 1] += rng.uniform(-.10, .10, count)
            uv = np.einsum('nij,knj->kni', inv, target[:, None]-a)
            bary = np.maximum(np.concatenate((1-uv.sum(2, keepdims=True), uv), axis=2), .015)
            bary /= bary.sum(2, keepdims=True)
            projected = np.einsum('knj,nji->kni', bary, tris)
            radial = unit(projected-center)
            good = (dot(radial, self.norm[candidates]) > .17) & ((projected[:, :, 1]-edge[:, None, 1])*up > .14)
            dist = np.linalg.norm(projected-target[:, None], axis=2)
            idx = np.argmin(np.where(good, dist, np.inf), axis=1)
            rows = np.arange(count)
            assert good[rows, idx].all()
            f, bc = candidates[idx], bary[rows, idx]
            root = projected[rows, idx]
            # Uneven clumps and length envelope; the upper row curls back
            # farther. Mirroring the lateral term preserves fan direction.
            fan = np.column_stack((sign*(.72*s-.18+.055*np.sin(43*s)),
                                   up*(.13+.08*np.sin(PI*s)), np.ones(count)))
            outward = unit(.48*self.norm[f]+.28*unit(root-center)+fan)
            length_mm = (2.45+(6.6 if up > 0 else 2.7)*np.sin(PI*s**1.25)**.75)
            length_mm *= rng.uniform(.85, 1.10, count)
            u = np.linspace(0, 1, 6)[None, :, None]
            curl = np.column_stack((sign*(.075+.061*np.sin(84*s)),
                                    up*rng.uniform(.36, .48, count), np.full(count, -.13)))
            curve = root[:, None]+length_mm[:, None, None]*(u*outward[:, None]+u*u*curl[:, None])
            yield f, bc, curve


def root_uv(head, groups):
    # UVs live on triangle corners. The same vertex can have multiple UVs at
    # a seam. Interpolate the bound face in the atlas coordinate system.
    return np.concatenate([np.einsum('ij,ijk->ik', bc.astype('<f4'), head.uv[fi])
                           for _, fi, bc, *_ in groups]).astype('<f4')


def hairline(x, y, z):
    """Return signed hairline rise and lateral part distance in head mm."""
    edge = (268 + 46*smooth(-13,16,z) - 41*smooth(28,46,z)
            + 64*smooth(48,75,z) + 32*smooth(74,99,z)
            + 7*smooth(27,45,abs(x))*smooth(87,103,z)
            - 3*np.exp(-((x-4)/8)**2)
            + 1.7*np.sin(.25*x+.07*z) + 1.2*np.sin(.49*z-.37*x))
    return y-edge, x+24-.085*(z-76) + 1.8*np.sin(.048*z)


def void_capacity(parting):
    """A 16 mm signed strip, 32 samples/mm and 32 half-mm root cells.

    Adapt Lane 6's Boolean capacity operator to a short 8-fibre fan. Average
    over opposite leans before fitting one intensity per cell. No joint
    clear probability ever becomes an alpha, it only positions follicles.
    """
    pitch = 1/32
    x = (np.arange(512)+.5)*pitch - 8.
    root = x.reshape(32,16)
    guard = .32
    legal = abs(root) >= guard if parting else root >= -5.0
    # Root region of a feather. Measure true set unions and their shifted
    # intersections on the strip. Eight centres, 70 um diameter, 6 mm long.
    u = np.linspace(0, 1, 192)[None, :]
    across = np.arange(-112,113)[:,None]*pitch
    lags = (0, 4, 8, 16, 32)
    design = np.zeros((len(lags), len(x), len(root)))
    for lean in (-.19, .19):
        stamp = np.zeros((len(across), u.size), bool)
        for i in range(8):
            drift = (6*lean*u + (.17*i-.595)*(.72+.28*u)
                     + .08*np.sin(3.7*u+2.3*i))
            stamp |= abs(across-drift) <= .035
        at = np.arange(len(x))[:,None] - np.arange(len(root))[None,:]*16 + 112
        for j,d in enumerate(lags):
            # Blank margins keep the shifted intersection nonperiodic.
            kernel = (stamp & np.roll(stamp,-d,axis=0)).mean(axis=1)
            for k in range(16):
                a = at-k
                design[j] += .5*kernel[np.clip(a,0,len(kernel)-1)]*legal[:,k]
    design /= np.maximum(1.,legal.sum(1))
    # Match a diffuse shoulder and a finite trough, asking for shared ray
    # load equal to the stamp autocorrelation on the uniform interior.
    target = (1.5-.93*np.exp(-(x/1.75)**2) if parting
              else 1.65*smooth(-5.,5.5,x))
    rows, values = [], []
    for j,d in enumerate(lags):
        a = design[j,:len(x)-d]
        shared = design[j].sum()/design[0].sum()
        w = .375 if j else 1.
        rows.append(w*a)
        values.append(w*shared*np.sqrt(target[:len(x)-d]*target[d:]))
    reg = np.diff(np.eye(len(root)),axis=0)
    A = np.vstack([*rows, .44*reg])
    b = np.concatenate([*values, np.zeros(len(reg))])
    use = legal.any(1)
    rates = np.zeros(len(root))
    rates[use] = nnls(A[:,use],b)[0]
    grad = A.T@(A@rates-b)
    kkt = float(abs(np.minimum(rates[use],grad[use])).max())
    assert kkt < 1e-7
    mae = float(np.mean(abs(np.exp(-design[0]@rates) - np.exp(-target))))
    return rates, dict(cell_mm=.5, x_min_mm=-8., lag_mm=[d*pitch for d in lags],
                       clear_mae=mae, max_kkt=kkt, rates=rates.tolist())


def subdivide(curves):
    """Cardinal Catmull–Rom with extrapolated ends, fixed root and tip."""
    s = np.arange(curves.shape[1],dtype=float)
    c = CubicHermiteSpline(s,curves,np.gradient(curves,axis=1),axis=1)
    return c(np.linspace(0,s[-1],16))


def shingles(root, normals, signed_rise, candidate, target, rng):
    """Choose low staggered locks by ellipse coverage on the actual skull.

    Score in 3D so the roots cannot encode a particular view. A point scores
    only inside an inset ellipse swept between adjacent knots. Padding the
    target band also includes the crown, sideburn and over-ear transitions.
    """
    p = root[candidate]
    n = normals
    x,y,z = p.T
    count = len(p)
    # Front to back at the hairline. Flow turns down towards the ear and
    # drops almost vertically over the narrow tip of the sideburn.
    upper = smooth(299,355,y)
    side = smooth(48,73,abs(x))
    phi = rng.uniform(-1.,1.,count)
    flow = np.c_[np.sign(x)*(.23+.7*upper)*(1-.6*side),
                 -1.+1.37*upper+.26*phi, -.24-.83*smooth(279,327,y)+.18*phi]
    t = unit(flow-n*dot(flow,n)[:,None])
    broad = unit(np.cross(t,n))
    length = (22+12*upper)*rng.uniform(.89,1.16,count)
    # A low interior with alternating lift and sweep leaves the silhouette
    # and individual curl tips to the overlying high, long primary locks.
    u = np.linspace(0,1,10)[None,:]
    R = (138.-46.*upper)[:,None]
    height = (1.34+.36*phi[:,None])*np.sin(.83*PI*u)
    angle = length[:,None]*u/R
    paths = (p[:,None] + t[:,None]*((R+height)*np.sin(angle))[...,None]
             + n[:,None]*((R+height)*np.cos(angle)-R)[...,None]
             + broad[:,None]*(phi[:,None]*u*(.94+.87*u))[...,None])
    paths = subdivide(paths)
    u = np.linspace(0,1,16)[None,:]
    width = (5.46+.20*phi[:,None])*(1-.23*(1-upper[:,None]))
    radius = .75 + (width-.75)*smooth(0.,.16,u)*(1.-smooth(.70,1.,u))
    # Reject low locks that would end in front of the sideburn boundary.
    # Inset the test to the scalp, since a lifted point changes z as well.
    run = paths - n[:,None]*np.sin(.83*PI*u)[...,None]
    h = hairline(*run.transpose(2,0,1))[0]
    legal = (h.min(1)>-2.) & (run[:,:,1].min(1)>271.)
    q = root[target]
    tree = cKDTree(q)
    # Sparse, conservative incidence. Work in blocks so memory scales with
    # the local footprint, independently of the total number of candidates.
    edges = []
    for first in range(0,count,128):
        block = paths[first:first+128]
        v = np.diff(block,axis=1)
        ctr = .5*(block[:,:-1]+block[:,1:])
        pairs = cKDTree(ctr.reshape(-1,3)).sparse_distance_matrix(
            tree, 5.3, output_type='coo_matrix')
        g,j = np.divmod(pairs.row,15)
        owner = g + first
        a = block[g,j]
        d = v[g,j]
        w = q[pairs.col]-a
        f = np.clip(dot(w,d)/dot(d,d),0.,1.)
        delta = w - d*f[:,None]
        rv = .84*((1.-f)*radius[owner,j]+f*radius[owner,j+1])
        # Third component is the transported narrow axis. The 8-sided
        # section's inscribed ellipse has factor cos(pi/8), reserve 3% more.
        normal = unit(np.cross(d,broad[owner]))
        dist2 = dot(delta,delta) + (1./.62**2-1.)*dot(delta,normal)**2
        hits = legal[owner] & (dist2 < (.89*rv)**2)
        edges.append(np.stack([owner[hits],pairs.col[hits]]))
    rows,cols = np.hstack(edges)
    cover = csr_matrix((np.ones(len(rows)),(rows,cols)), shape=(count,len(q)))
    cover.data[:] = 1.
    inner = ((signed_rise[target]>=8) & (q[:,2]>20) &
             (abs(q[:,0])>35) & (q[:,1]<370))
    weight = np.where(inner, 1., .17)
    picks = []
    for _ in range(84):
        scores = cover@weight
        scores[picks] = -1.
        idx = int(np.argmax(scores))
        assert scores[idx] > 0
        picks.append(idx)
        covered = cover.indices[cover.indptr[idx]:cover.indptr[idx+1]]
        weight[covered] *= .012
    # Keep a 10% overlap reserve on the submerged side panels. The
    # neutral-head cover alone leaves pinholes at the leading edge after
    # the Fair smile deforms the bound triangles. Outer curls stay inset.
    return candidate[picks], paths[picks], 1.10*radius[picks]


def groom():
    rng = np.random.default_rng(629131)
    head = NeutralHead()
    f = rng.choice(len(head.ext), 340000, p=head.area / head.area.sum())
    bc = rng.dirichlet([1, 1, 1], len(f))
    face = head.ext[f]
    root = np.einsum('ij,ijk->ik', bc, head.p[face])
    x, y, z = root.T
    ax = abs(x)
    clean = ~head.g['ears'][face].any(1)
    facial = clean & ~np.logical_or.reduce([head.g[k][face].any(1) for k in
                                            ('upper_lip', 'lower_lip', 'nose_region', 'eye_sockets')])
    # Receding corners, widows peak, over-ear notch, soft points ahead of
    # each ear. The offset part runs to the vertex, where it closes naturally.
    rise, part = hairline(x,y,z)
    near_part = (z>23.) & (y>350.)
    # A 0.64 mm legal root separation remains at the centre of the part.
    # Fibres from opposite sides are still free to overlap in the air.
    safe = ~near_part | (abs(part)>=.32)
    gap = abs(part) - .32
    scalp = clean & (rise > -1.8) & safe
    edge_rates, edge_stats = void_capacity(False)
    part_rates, part_stats = void_capacity(True)
    head.nnls = dict(hairline=edge_stats, part=part_stats)
    groups = []
    used = np.zeros(len(f), bool)

    def sample(prob, count):
        p = np.maximum(0., np.where(used, 0., prob))
        sel = rng.choice(len(f), count, replace=False, p=p/p.sum())
        used[sel] = True
        return sel

    def fringe_roots(split, count):
        # Average over area-uniform candidate positions inside each cell.
        # Balanced rounding preserves the exact guide budget of each layer.
        if split:
            rates, signed = part_rates, part
            allowed = scalp & near_part & (rise>.5)
        else:
            rates, signed = edge_rates, rise
            allowed = clean & (rise>=-5.) & safe & (z>22)
        cell = np.floor(2*(signed+8)).astype(int)
        num = np.diff(np.floor(np.r_[0., rates.cumsum()]*count/rates.sum()+rng.random())).astype(int)
        result = np.concatenate([sample(allowed*(cell==i),n)
                                 for i,n in enumerate(num) if n])
        stats = head.nnls['part' if split else 'hairline']
        stats.setdefault('realized',[]).append(num.tolist())
        assert len(result)==count and np.all(safe[result])
        return result

    def row(mask, a, b, targets, target_b, jitter):
        # Stratify the interior across the flow, rather than drawing primary
        # locks independently and leaving holes between adjacent root fans.
        pool = np.flatnonzero(mask & ~used)
        picks = []
        for at in targets:
            d2 = (a[pool]-at-rng.uniform(-jitter, jitter))**2 + (b[pool]-target_b-rng.uniform(-1., 1.))**2
            pos = np.argmin(np.where(used[pool], np.inf, d2))
            picks.append(pool[pos])
            used[pool[pos]] = True
        return np.asarray(picks)

    def surface(sel):
        return unit(np.einsum('ij,ijk->ik', bc[sel], head.vn[face[sel]]))

    # The front two staggered rows emerge close to the contour. Narrower
    # secondary locks and single fine hairs cross the exposed root area.
    front = scalp & (z > 68) & (gap > 2.6)
    top = scalp & (y > 356) & (gap > 2.6)
    cores = [
        row(front, x, rise, np.linspace(-61, 61, 23), 9.5, 1.2),
        row(front, x, rise, np.linspace(-52, 52, 17), 15., 1.),
        row(top, x, z, np.linspace(-52, 52, 12), 59., 1.),
        row(top, x, z, np.linspace(-47, 47, 11), 28., 1.),
    ]
    for side in (-1, 1):
        temple = scalp & (side*x > 59) & (rise > 7)
        cores.append(row(temple, y, z, np.linspace(304, 365, 6), 57., 1.5))
        cores.append(row(temple, y, z, np.linspace(329, 364, 4), 33., 1.5))
    cores.append(row(scalp & (y > 347), x, z, np.linspace(-61, 61, 13), -19., 1.5))
    core = np.concatenate(cores)
    # A pair of staggered, narrower rows faces back along the side part.
    # Turn alternate tips towards the neighbouring locks, not straight up.
    part_locks = np.concatenate([
        row(scalp & (rise>1.6) & near_part & (part*side>1.),
            z, part, np.linspace(98.,31.,12), side*3.95, 1.1)
        for side in (-1,1)])
    sides = smooth(49, 68, ax)*smooth(-24, 30, z)
    undercut = sides*(1-smooth(319, 371, y))
    interior = scalp*smooth(-1.8, 5., rise)
    side_layers = []
    for side in (-1,1):
        targets = np.flatnonzero(clean & (rise>5.5) & (z>=15) &
                                 (side*x>32) & (y<375.))
        pool = np.flatnonzero(scalp & (rise>1.) & (z>=8.) &
                              (side*x>31) & (y<382.) & ~used)
        candidates = rng.choice(pool,3400,replace=False)
        layer = shingles(root,surface(candidates),rise,candidates,targets,rng)
        used[layer[0]] = True
        side_layers.append(layer)
    bundle = np.concatenate([
        fringe_roots(False,96),
        fringe_roots(True,60),
        sample(interior*smooth(345, 382, y)*smooth(5, 58, z), 142),
        sample(interior*sides*smooth(1., 6., rise), 172),
        sample(interior*(1-smooth(-25, 21, z)), 58),
    ])
    single = np.concatenate([
        fringe_roots(False,151),
        fringe_roots(True,64),
        sample(scalp*undercut,96),
        sample(interior*smooth(349,395,y),57),
    ])

    def lock(sel, knots, lift_scale, scatter):
        # A coherent sweep shared by the whole section. The left panel is
        # shorter and combed away from the diagonal part. A slow wave varies
        # the lift between neighboring sections, a faster wave separates tips.
        n = len(sel)
        p, norm = root[sel], surface(sel)
        rx, ry, rz = p.T
        split_side = np.sign(part[sel])
        right = smooth(-2, 2, part[sel])
        quiff = smooth(332, 373, ry)*smooth(39, 91, rz)*right
        side = undercut[sel]
        nape = 1-smooth(-37, 23, rz)
        close = np.exp(-(part[sel]/12)**2)*smooth(31, 70, rz)
        section = .29*rx + .16*rz + .05*ry + .48*np.sin(.21*rz)
        wave = np.sin(section)
        phase = section + rng.normal(0, scatter*3, n)
        # Near the part the first stretch runs along it, so the exposed
        # stripe stays narrow. The tips diverge across the crown.
        flow = np.c_[split_side*(.81+.47*quiff+.24*wave)*(1-.49*close)*(1-.87*nape)*(1-.76*side),
                     .64+.40*quiff-1.88*side-1.73*nape+.17*wave,
                     -.92+.38*quiff+.44*nape+.16*np.cos(section)]
        # Real cross-part fibres soften the exposed line. Keep the dense
        # interior primary locks separating away from the part as before.
        if knots != 12:
            cross = (abs(part[sel])<4.7) & near_part[sel] & (rng.random(n)<.31)
            flow[cross,0] = -.36*split_side[cross]
        flow += rng.normal(0, scatter, (n, 3))
        tangent = unit(flow - norm*dot(norm, flow)[:, None])
        across = unit(np.cross(tangent, norm))
        length = (43+13*quiff+4*right-25*side-9*nape+4*np.cos(phase))*rng.uniform(.88, 1.13, n)
        length = np.maximum(length, 12.)
        if knots == 8:
            length *= rng.uniform(.35, 1.05, n)
        if knots == 11:
            length *= rng.uniform(.52, 1.07, n)
        lift = (.214+.120*quiff+.037*wave-.043*side)*lift_scale*rng.uniform(.88, 1.14, n)
        lift = np.clip(lift, .105, .39)*length
        u = np.linspace(0., 1., knots)[None, :]
        # Local osculating arc with radial lift. This gives positive emergence
        # without pushing isolated control points through the curve.
        R = (94.-15.*tangent[:, 0]**2)[:, None]
        angle = u*(length[:, None]/R)
        height = lift[:, None]*(np.sin(.91*PI*u)+.105*np.sin(2*PI*u))
        turn = dot(across, np.c_[split_side, np.zeros((n, 2))])
        lateral = length[:, None]*(u*u*(.24*close*turn+.095*wave)[:, None]
                                   + (.031+.091*scatter)*u*np.sin(5.2*u+phase[:, None])
                                   + .065*quiff[:,None]*np.sin(PI*u)*turn[:,None])
        return (p[:, None] + tangent[:, None]*((R+height)*np.sin(angle))[:, :, None]
                + norm[:, None]*((R+height)*np.cos(angle)-R)[:, :, None]
                + across[:, None]*lateral[:, :, None])

    def add(name, sel, curves, radii, code):
        groups.append((name, f[sel], bc[sel], curves, radii, code))

    u = np.linspace(0., 1., 16)
    width = rng.uniform(4.3, 5.69, (len(core), 1))*(1-.31*undercut[core, None])
    radius = .75 + (width-.75)*(1-smooth(.56, 1., u))*smooth(0., .24, u)
    high = core, subdivide(lock(core, 12, .73, .034)), radius
    # Part locks lean rearward and turn gently outwards. Neighbours cross
    # the edge at staggered distances, so the narrow part can close towards
    # the crown without creating a second straight ridge.
    n = surface(part_locks)
    sign = np.sign(part[part_locks])
    turn = rng.uniform(-.19,.23,len(sign))
    v = np.c_[sign*(.075+turn),np.full_like(sign,.38),-np.ones_like(sign)]
    t = unit(v-n*dot(v,n)[:,None])
    w = np.linspace(0.,1.,10)[None,:]
    angle = w*rng.uniform(.21,.36,(len(sign),1))
    H = 93.+rng.uniform(2.1,4.7,(len(sign),1))*np.sin(.86*PI*w)
    paths = (root[part_locks,None] + t[:,None]*(H*np.sin(angle))[...,None]
             + n[:,None]*(H*np.cos(angle)-93.)[...,None])
    radius = .75+rng.uniform(2.8,3.65,(len(sign),1))*smooth(0.,.19,u)*(1-smooth(.68,1.,u))
    parted = part_locks, subdivide(paths), radius
    sel,paths,radius = map(np.concatenate,zip(high,*side_layers,parted))
    add('core',sel,paths,radius,np.full(len(sel),-2))
    radius = rng.uniform(.87, 1.12, (len(bundle), 1))*(1-.85*smooth(.45, 1., u))*(.34+.66*smooth(0.,.18,u))
    add('crown_bundle', bundle, subdivide(lock(bundle, 10, 1.04, .099)), radius, rng.integers(0, 256, len(bundle)))
    u = np.linspace(0., 1., 8)
    radius = rng.uniform(.028, .042, (len(single), 1))*(1-.84*smooth(.54, 1., u))
    add('hairline', single, lock(single, 8, 1.27, .162), radius, np.full(len(single), -1))

    # Individual, short, non-opaque facial hairs. Keep separate root budgets
    # for the light cheek, denser jaw and chin, moustache and soul patch.
    field = facial & (z > 37) & (y > 179)
    trim = smooth(179, 190, y+.12*(112-z))
    cheek_top = 226+.55*ax+2.3*np.sin(.14*x+.05*y)
    cheek = field*trim*smooth(22, 36, ax)*(1-smooth(cheek_top-12, cheek_top+10, y))
    jawline = 185+.0068*ax*ax
    jaw = np.exp(-((y-jawline-8.)/11.5)**2)
    chin = field*trim*(1-smooth(23, 37, ax))*(1-smooth(203, 219, y))
    beard = sample(cheek*(1+3.5*jaw), 1790)
    goatee = sample(chin*(.65+.65*jaw), 1050)
    burn = sample(field*smooth(58, 67, ax)*smooth(229, 247, y)*(1-smooth(266, 291, y))
                  *smooth(35, 54, z)*(1-smooth(68, 84, z)), 184)
    lip = (field*smooth(112, 124, z)*(1-smooth(22, 30, ax))
           *smooth(236, 242, y+.24*ax)*(1-smooth(246, 252, y+.20*ax))*(.42+.58*smooth(1, 5, ax)))
    moustache = sample(lip, 660)
    soul = sample(field*smooth(117, 123, z)*(1-smooth(6, 12, ax))
                  *smooth(207, 214, y)*(1-smooth(217, 223, y)), 156)
    sel = np.concatenate([beard, goatee, burn, moustache, soul])
    p, norm = root[sel], surface(sel)
    side = np.sign(p[:, 0])
    # From cheek to jaw the grain turns toward the chin. Above the lip it
    # fans away from the philtrum and grows longer toward the corners.
    stache = np.isin(sel, moustache)
    heft = np.maximum(jaw[sel], chin[sel])
    lateral = np.where(stache, .34+.032*ax[sel], -.28*smooth(16, 56, ax[sel])+.10*np.sin(.23*y[sel]))
    flow = np.c_[side*lateral, -np.ones(len(sel)), -.22*heft]+rng.normal(0, .21, (len(sel), 3))
    tangent = unit(flow-norm*dot(norm, flow)[:, None])
    across = unit(np.cross(tangent, norm))
    length = (1.90+2.32*heft+2.96*stache+1.1*np.isin(sel, soul))*rng.uniform(.68, 1.30, len(sel))
    t = np.array([0., .5, 1.])[None, :, None]
    rise_mm = (.42*t-.17*t*t)*rng.uniform(.7, 1.24, (len(sel), 1, 1))
    curve = p[:, None]+length[:, None, None]*(
        t*tangent[:, None]+rise_mm*norm[:, None]+t*t*across[:, None]*rng.normal(0, .084, (len(sel), 1, 1)))
    radius = rng.uniform(.040, .050, (len(sel), 1))*np.array([1., .92, .49])
    add('beard', sel, curve, radius, np.full(len(sel), -1))

    # Short ascending medial head, denser arched body and a sparse, narrow
    # taper. Upper and lower rows converge, giving filaments distinct tips.
    arch = 315.7+5.4*smooth(11, 34, ax)-6.1*smooth(36, 54, ax)+.58*np.sin(x*.18)
    tail = smooth(31, 54, ax)
    weight = facial*(z > 95)*smooth(8, 14, ax)*(1-smooth(40, 54, ax))
    weight *= np.exp(-((y-arch)/(3.65-1.90*tail))**2)
    sel = sample(weight, 624)
    p, norm = root[sel], surface(sel)
    a = ax[sel]
    medial = 1-smooth(12, 24, a)
    flow = np.c_[np.sign(x[sel])*(1.-.71*medial),
                 .29+.96*medial-.91*tail[sel]+.135*(arch[sel]-y[sel]),
                 np.zeros(len(sel))]+rng.normal(0, .13, (len(sel), 3))
    tangent = unit(flow-norm*dot(norm, flow)[:, None])
    across = unit(np.cross(tangent, norm))
    length = rng.uniform(5.3, 8.7, (len(sel), 1, 1))*(1-.24*medial-.31*tail[sel])[:, None, None]
    t = np.linspace(0., 1., 5)[None, :, None]
    curl = (.15*medial+rng.normal(0, .066, len(sel)))[:, None, None]
    curve = p[:, None]+length*(t*tangent[:, None]+(.31*t-.21*t*t)*norm[:, None]
                                + t*t*curl*across[:, None]*np.sign(x[sel, None, None]))
    radius = rng.uniform(.029, .042, (len(sel), 1))*(1-.78*smooth(.56, 1., t[0, :, 0]))
    add('brow', sel, curve, radius, np.full(len(sel), -1))

    lashes = [group for side in ('left', 'right') for group in head.lashes(side, rng)]
    fi, weights, curve = map(np.concatenate, zip(*lashes))
    radius = .025*(1-.82*smooth(.52, 1., np.linspace(0., 1., 6)))
    groups.append(('lash', fi, weights, curve, np.tile(radius, (len(fi), 1)), np.full(len(fi), -1)))
    # Fine curtains over the root fans. Each section carries only eight
    # separated fibres, with its own sweep and a soft, irregular first row.
    # Populate this layer last so existing facial roots remain stable.
    loose = np.concatenate([
        fringe_roots(False,280),
        fringe_roots(True,129),
        sample(interior*sides,102),
        sample(interior*smooth(345,370,y)*smooth(35,67,z),65),
    ])
    u = np.linspace(0., 1., 16)
    thin = rng.uniform(.86,1.18,(len(loose),1))*(1.-.82*smooth(.58,1.,u))
    add('feather', loose, subdivide(lock(loose,11,1.12,.224)), thin, rng.integers(256,272,len(loose)))
    return head, groups
