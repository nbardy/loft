"""Expand the five LFTD1 archives against the shared GNM v4 cage, in mm.

Run with uv run --offline --with numpy scenes/head_hero_v2/bake_bare_clay_5archetypes.py
or use generate_wave1_manifest.py to also produce the local/RTX job list.
--asset-root points to the checkout containing out/, independently of the
destination checkout. No model downloads or writes to the input tables.
"""

import argparse
import hashlib
import itertools
import json
from pathlib import Path
import struct
import sys

import numpy as np

from fit_groom import fit_groom


ROOT = Path(__file__).resolve().parents[2]
OUTPUT = ROOT / "out/expedition_8h_heads"
SUBJECTS = (("fair58", 58), ("dark46_elba", 46), ("silvan28_elf", 28),
            ("orc45", 45), ("elder74_female", 74))
ABI = 2
N = 17821
HEADER = struct.Struct("<8sBBHI3f4fI16s")
GNM_SHA = "89bfb586614cf9baf7afbbe552877d6e96ea9d1877117fb8d01ebca0b0a2fc44"
COMPONENTS = ("skin", "left_eye", "right_eye", "upper_teeth_and_gums",
              "lower_teeth_and_gums", "tongue")
# GNM equivalents of the six crease families in the 142-edge control mesh.
# Both sides of the tarsal shelf share sharpness. GNM has denser loops.
CREASES = ((1., .90, .65, .40, .35), (1., .92, .70, .46, .42),
           (.95, .92, .55, .34, .36), (1., .85, .78, .55, .30),
           (.96, .94, .52, .36, .28))


def digest(data):
    return hashlib.sha256(data).hexdigest()


def require(condition, message):
    if not condition:
        raise ValueError(message)


def decode(raw, subject):
    magic, version, ident, flags, count, *fields = HEADER.unpack_from(raw)
    require((magic, version, ident, flags, count, fields[-2]) ==
            (b"LFTD1\0\0\0", 1, subject, int(subject == 3), N, ABI),
            f"s{subject}: incorrect LFTD1 ABI, count or tusk flag")
    payload = raw[HEADER.size:]
    require(len(payload) == 3*N and hashlib.sha256(payload).digest()[:16] == fields[-1],
            f"s{subject}: corrupt LFTD1 payload")
    scale = np.array(fields[:3])
    require(np.all(np.isfinite(scale) & (scale > 0)), "invalid delta scale")
    return np.frombuffer(payload, np.int8).reshape(N, 3)*scale


def rms_matrix(meshes, mask, label):
    """Rigid Kabsch only. Do not fit scale, reflect, or change ROI by pair."""
    require(mask.sum() > 1000, f"insufficient support for {label}")
    centered = [p[mask] - p[mask].mean(axis=0) for p in meshes]
    matrix = np.zeros((5, 5))
    for a, b in itertools.combinations(range(5), 2):
        x, y = centered[a], centered[b]
        u, _, vt = np.linalg.svd(x.T @ y)
        u[:, -1] *= np.sign(np.linalg.det(u @ vt))
        rms = np.sqrt(np.mean(np.sum((x @ (u @ vt) - y)**2, axis=1)))
        require(np.isfinite(rms) and rms >= 3.5,
                f"H-G3 {label}: s{a}/s{b} frontal RMS {rms:.6f} mm below 3.5")
        matrix[a, b] = matrix[b, a] = rms
    return dict(vertices=int(mask.sum()), rms_mm=matrix.tolist(),
                minimum_mm=float(matrix[np.triu_indices(5, 1)].min()))


def unit(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


def triangles(quads):
    return np.concatenate((quads[:, [0, 1, 2]], quads[:, [2, 3, 0]]))


def cross_products(p, tri):
    a, b, c = p[tri.T]
    return np.cross(b-a, c-a)


def scatter(indices, rows, count):
    return np.column_stack([np.bincount(indices, col, minlength=count) for col in rows.T])


def normals(p, tri):
    area = cross_products(p, tri)
    return unit(scatter(tri.ravel(), area.repeat(3, axis=0), len(p)))


def neighbors(e, mask):
    result = np.zeros_like(mask)
    a, b = e.T
    result[a[mask[b]]] = True
    result[b[mask[a]]] = True
    return result


def subdivision(q, uv, p, g):
    """One Catmull-Clark step, face-varying UVs and welded geometry."""
    ends = np.stack((q, np.roll(q, -1, axis=1)), axis=2).reshape(-1, 2)
    e, ids, count = np.unique(np.sort(ends, axis=1), axis=0,
                              return_inverse=True, return_counts=True)
    require(len(e) == 35473 and count.max() == 2, "unexpected GNM connectivity")
    ids = ids.reshape(q.shape)
    center = np.broadcast_to((N+len(e)+np.arange(len(q)))[:, None], q.shape)
    children = np.stack((q, N+ids, center, N+np.roll(ids, 1, axis=1)), -1)
    mid = .5*(uv + np.roll(uv, -1, axis=1))
    child_uv = np.stack((uv, mid, np.broadcast_to(uv.mean(1, keepdims=True), uv.shape),
                         np.roll(mid, 1, axis=1)), axis=2)

    skin, socket, nose = g["skin_exterior"], g["eye_sockets"], g["nose_region"]
    lips = g["upper_lip"] | g["lower_lip"]
    wet = socket & ~skin
    anterior = socket & skin & neighbors(e, wet)
    posterior = wet & neighbors(e, skin)
    rings = wet
    for _ in range(4):
        inside = rings
        rings = rings | neighbors(e, rings)
    tarsal = rings & ~inside & skin & (p[:, 1] > 304)
    alar = nose & (p[:, 1] < 278) & neighbors(e, skin & ~nose)
    pocket = nose & (p[:, 1] < 269) & (normals(p, triangles(q))[:, 1] < -.70)
    nare = nose & ~pocket & neighbors(e, pocket)
    border = lips & neighbors(e, skin & ~lips & ~g["mouth_sock"])
    # Control order matches shpm_cc_sharpness. These weights are
    # constant within a loop, so lifting them to the welded topology
    # does not depend on vertex IDs or the two cages' sampling rates.
    families = (("anterior_lid", 36, anterior), ("posterior_lid", 36, posterior),
                ("upper_tarsal", 16, tarsal), ("vermilion", 32, border),
                ("alar_base", 6, alar), ("nostril_rim", 16, nare))
    loops = [mask[e].all(axis=1) for _, _, mask in families]
    control = {name: size for name, size, _ in families}
    welded = {name: int(loop.sum()) for name, loop in zip(control, loops)}
    require(sum(control.values()) == 142 and all(welded.values()), "missing CC crease family")
    a, b = e.T
    degree = np.bincount(e.ravel(), minlength=N)[:, None]

    def refine(values, sharpness):
        shelf, fold, base, rim, roll = sharpness
        sharp = (count == 1).astype(float)
        for loop, weight in zip(loops, (shelf, shelf, fold, roll, base, rim)):
            sharp[loop] = np.maximum(sharp[loop], weight)
        face = values[q].mean(axis=1)
        midpoint = (values[a]+values[b])*.5
        edge_sum = scatter(ids.ravel(), face.repeat(4, axis=0), len(e))
        edge = midpoint + .25*(1-sharp[:, None])*(edge_sum-2*midpoint)
        around = scatter(q.ravel(), face.repeat(4, axis=0), N)
        around += 2*scatter(e.ravel(), midpoint.repeat(2, axis=0), N)
        smooth = (1-3/degree)*values + around/(degree*degree)
        tagged = e[sharp > 0]
        owner = tagged.ravel()
        n = np.bincount(owner, minlength=N)[:, None]
        weight = np.bincount(owner, sharp[sharp > 0].repeat(2), minlength=N)[:, None]
        blend = np.where(n >= 2, weight/np.maximum(n, 1), 0)
        pair = scatter(owner, values[tagged[:, ::-1].ravel()], N)
        crease = np.where(n == 2, .75*values+.125*pair, values)
        return np.vstack((smooth + blend*(crease-smooth), edge, face))

    return children.reshape(-1, 4), child_uv.reshape(-1, 4, 2), refine, control, welded, anterior


def f32_table(path, columns):
    # A staged atlas can retain the source manifest but omit its table
    # symlinks. Follow the recorded source without modifying the asset root.
    if not path.is_file():
        manifest = path.parent.parent / "atlas_manifest.json"
        sources = json.loads(manifest.read_text())["static_tables"]
        require(path.name in sources, f"no recorded source for {path}")
        source = Path(sources[path.name])
        require(source.name == path.name and source.is_file(), f"missing {path} and source {source}")
        print(f"Using atlas source for {path.name}: {source}", file=sys.stderr)
        path = source
    values = np.frombuffer(path.read_bytes(), "<f4").reshape(-1, columns)
    require(np.isfinite(values).all(), f"non-finite {path.name}")
    return values


def archive(tables, raw, subject):
    """Ship only the projected 16-mode drape, never the entire training basis."""
    has_tusks = subject == 3
    name = "orc_snarl" if has_tusks else "human_smile"
    weights = f32_table(tables / f"Expr_{name}.bin", 384)
    pose = f32_table(tables / f"Pose_{name}_after.bin", 4)
    require(weights.shape == (1, 384) and pose.shape == (24, 4), "invalid pose table")
    sparse = b""
    if has_tusks:
        meta = f32_table(tables / "DrapeMeta.bin", 4)
        basis = f32_table(tables / "DrapeBasis.bin", 4).reshape(-1, 17, 4)
        ids = np.flatnonzero(meta[:, 0] >= 0)
        indices = meta[ids, 0].astype(int)
        require(len(meta) == N and len(ids) and indices.max() < len(basis)
                and np.all(pose[[13, 15], 3] > 0), "invalid orc drape/tusk metadata")
        coeff = np.r_[1., pose[19:23].ravel()]
        local = np.einsum("i,nij->nj", coeff, basis[indices, :, :3]) * (10*pose[18, 2])
        sparse = np.column_stack((ids, local)).astype("<f4").tobytes()
    # The LFTD1 header sizes the delta. Fixed 384 + 96 f32 controls follow,
    # then zero or more (vertex index, tangent-space xyz in mm) records.
    body = raw + weights.tobytes() + pose.tobytes() + sparse
    require(len(body) < 512000, f"s{subject}: oversized archive")
    return body


def smoothstep_np(lo, hi, x):
    t = np.clip((x-lo)/(hi-lo), 0, 1)
    return t*t*(3-2*t)


def laplacian_smooth_region(p, tri, weights, iters, lam):
    # Jacobi updates on a welded, undirected one-ring keep the two sides
    # symmetric. Only the selected vertices move, including at the boundary.
    src, dst = tri.ravel(), np.roll(tri, -1, axis=1).ravel()
    src, dst = np.r_[src, dst], np.r_[dst, src]
    keep = weights[src] > 0
    src, dst = src[keep], dst[keep]
    rows, inv, degree = np.unique(src, return_inverse=True, return_counts=True)
    for _ in range(iters):
        mean = scatter(inv, p[dst], len(rows))/degree[:, None]
        p[rows] += (lam*weights[rows, None])*(mean-p[rows])


def repair_archetype_neutral(p, template, subject, g, tri, mirror):
    """Repair the decoded cage before subdivision and drape frame construction."""
    tx, y, z = template.T
    x = abs(tx)
    exterior = g["skin_exterior"] & ~g["eye_sockets"]
    face = exterior & ~g["upper_lip"] & ~g["lower_lip"]
    ramp = smoothstep_np

    def relax(weights, iters, lam):
        # Relax only the decoded displacement. Smoothing absolute positions
        # flattens both the mentalis and the two sides of thin cartilage.
        delta = p-template
        laplacian_smooth_region(delta, tri, weights, iters, lam)
        # Pair across the seam after relaxation to cancel the one-ring's
        # diagonal bias. The symmetry mask is independent of step size.
        delta += .5*weights[:, None]*(delta[mirror]*[-1, 1, 1]-delta)
        p[weights > 0] = (template+delta)[weights > 0]

    if subject in (2, 4):
        neck = face*ramp(208, 188, y)*ramp(14, 2, x)
        # The lateral narrowing was encoded with a step at x=0. Relax the
        # displacement, preserving the template's spacing across the seam.
        p[:, 0] -= (p[:, 0]-tx)*neck*ramp(10, 0, x)
        relax(neck, 8, .50*.85)
        upper = (~g["eyes"])*ramp(18, 24, x)*ramp(44, 38, x)*ramp(303.2, 305.5, y)
        p[:, 1] += .8*upper*ramp(316, 310.5, y)*ramp(102, 109, z)
        glabella = exterior*ramp(14, 6, x)*np.exp(-.5*((y-314)/8)**2)*ramp(105, 118, z)
        laplacian_smooth_region(p, tri, glabella, 6, .45)
    if subject == 2:
        # Sweep along the superior helix. Opposite sides of the cartilage
        # get the same translation at a given (y,z), independent of normal.
        along = .66*(y-289)-.74*(z-24)
        across = .74*(y-289)+.66*(z-24)
        ears = g["ears"]
        reach = along[ears].max()
        tip = ears*ramp(.25*reach, reach, along)*ramp(285, 302, y)
        center = np.average(across[ears], weights=tip[ears]**2)
        taper = .28*(across-center)
        p[:, 0] -= 2.5*np.sign(tx)*tip
        p[:, 1] += tip*(.66*2.5-.74*taper)
        p[:, 2] += tip*(-.74*2.5-.66*taper)
        join = (face | ears)*ramp(236, 243, y)*ramp(256, 249, y)
        join *= ramp(66, 70, x)*ramp(78, 74, x)*ramp(24, 30, z)*ramp(42, 36, z)
        relax(join, 6, .40)
    if subject == 4:
        chin = face & ~g["mouth_sock"]
        pad = ramp(192, 202, y)*ramp(223, 213, y)*ramp(34, 20, x)*ramp(92, 108, z)
        relax(chin*pad, 10, .45)
        mouth = exterior | g["upper_lip"] | g["lower_lip"] | g["mouth_sock"]
        corner = np.exp(-.5*(((x-24.5)/9.5)**2+((y-231)/11.5)**2))
        p[:, 1] += .85*mouth*corner*ramp(8, 17, x)*ramp(98, 114, z)
    if subject == 3:
        puff = face*np.exp(-.5*(((x-54)/11)**2+((y-240)/15)**2))*ramp(58, 82, z)
        arch = face*np.exp(-.5*(((x-61)/11)**2+((y-272)/10)**2))*ramp(68, 88, z)
        jaw = face*np.exp(-.5*(((x-58)/10)**2+((y-216)/12)**2))*ramp(38, 56, z)*ramp(88, 72, z)
        p[:, 0] += np.sign(tx)*(-3.2*puff+1.4*arch+2.2*jaw)
        p[:, 2] -= 1.8*puff
        join = face*ramp(224, 232, y)*ramp(248, 240, y)*ramp(28, 35, z)*ramp(48, 41, z)
        relax(join*ramp(46, 59, x), 6, .40)

        # Remove the coarse diagonal ripple before subdivision. Mirroring
        # this correction would put a second scar on the opposite cheek.
        a, axis = np.array([20., 336.]), np.array([28., -78.])
        q = p[:, :2]-a
        u = np.clip((q @ axis)/(axis @ axis), 0, 1)
        distance = np.linalg.norm(q-u[:, None]*axis, axis=1)
        orbit = np.linalg.norm(p[:, :2]-GLOBE_CENTERS[1, :2], axis=1)
        corridor = face*ramp(7, 4, distance)*ramp(75, 102, z)*ramp(13.5, 19, orbit)
        delta = p-template
        laplacian_smooth_region(delta, tri, corridor, 8, .45)
        p[corridor > 0] = (template+delta)[corridor > 0]


def expand(body, subject, template, basis, g, tri, mirror):
    raw_size = HEADER.size + 3*N
    p = template + decode(body[:raw_size], subject)
    repair_archetype_neutral(p, template, subject, g, tri, mirror)
    controls = np.frombuffer(body[raw_size:], "<f4")
    pose = controls[384:480].reshape(24, 4)
    expr = (controls[:383] @ basis).reshape(N, 3).astype(float)*1000
    expr[g["eyes"] | g["upper_teeth_and_gums"]] = 0
    jaw = g["lower_teeth_and_gums"]
    expr[jaw] = p[jaw] @ pose[:3, :3].T + 10*pose[:3, 3] - p[jaw]
    # Preserve the central fissure during a grin. The local driver is not a blink.
    # The wet and dry sides share the lid edge. Clamping just one side
    # shears the first ring of the socket during a snarl.
    lid = g["eye_sockets"]
    expr[lid, 1] = np.clip(expr[lid, 1], -1.30, 1.30)
    residual = np.zeros_like(p)
    if subject == 3:
        records = controls[480:].reshape(-1, 4)
        ids = records[:, 0].astype(int)
        n = normals(p+expr, tri)[ids]
        axis = np.eye(3)[np.where(abs(n[:, 0]) > .9, 2, 0)]
        t = unit(axis - (axis*n).sum(1)[:, None]*n)
        residual[ids] = records[:, 1:2]*t + records[:, 2:3]*np.cross(n, t) + records[:, 3:4]*n
    else:
        require(len(controls) == 480, "unexpected non-orc residual")
    return p, expr, residual, pose


def canines(pose, has_tusks, skin, seal_y):
    # Reserve identical indices for both arches in HeadTopo. Non-orc vertices
    # are never rasterized. Each tusk has 8 bands of 16 quads around its axis.
    xyz = np.zeros((2, 9, 16, 3))
    uv = np.zeros((2, 9, 16, 2))
    # Dormant islands still need identical face-varying chart coordinates.
    uv[..., 0] = np.arange(16)/16
    uv[..., 1] = np.arange(9)[:, None]/8
    quads = []
    for side in range(2):
        start = side*144
        for j in range(8):
            for k in range(16):
                a = start + j*16 + k
                b = start + j*16 + (k+1) % 16
                quads.append((a, b, b+16, a+16))
        if not has_tusks:
            continue
        root, tip = pose[13+side*2:15+side*2]*10
        tip[1] = min(tip[1], seal_y+11.)
        axis = unit(tip[:3] - root[:3])
        tangent = unit(np.cross([0., 0., 1.], axis))
        other = np.cross(axis, tangent)
        angle = np.arange(16)[:, None]*(2*np.pi/16)
        ring = np.cos(angle)*tangent + np.sin(angle)*other
        for j in range(9):
            t = j/8
            radius = (root[3]*(1-t)+tip[3]*t)*np.sqrt(max(.001, 1-t*t))
            curve = root[:3]*(1-t) + tip[:3]*t + [0., 0., 3.2*t*(1-t)]
            # Translate whole rings. Clipping individual vertices would
            # flatten the circular section and can invert a snarl quad.
            near = skin[np.sum((skin[:, :2]-curve[:2])**2, axis=1) <= 36.]
            require(len(near) > 0, "missing skin envelope around tusk")
            curve[2] = min(curve[2], near[:, 2].min()-2.2-radius)
            xyz[side, j] = curve + radius*ring
    xyz = xyz.reshape(-1, 3)
    delta = xyz @ pose[:3, :3].T + 10*pose[:3, 3] - xyz if has_tusks else xyz
    return xyz, delta, triangles(np.asarray(quads)), uv.reshape(-1, 2)


def contours(p, g):
    """Sample both lip margins and both tooth edges in their own x intervals."""
    rows = []
    for upper, lower, count, radius in (
            (g["upper_lip"], g["lower_lip"], 33, 23.5),
            (g["upper_teeth_and_gums"] & g["teeth"],
             g["lower_teeth_and_gums"] & g["teeth"], 17, 23.5)):
        top, bottom = p[upper], p[lower]
        bounds = max(top[:, 0].min(), bottom[:, 0].min(), -radius), min(
            top[:, 0].max(), bottom[:, 0].max(), radius)
        rows.append(bounds)
        for x in np.linspace(*bounds, count):
            pair = []
            for sign, points in ((1, top), (-1, bottom)):
                # Suppress the lingual/back arch before finding the incisal edge.
                dx = abs(points[:, 0]-x)
                candidates = points[dx <= dx.min() + 1.5]
                front = candidates[candidates[:, 2] >= candidates[:, 2].max()-6]
                pair.append(front[np.argmin(sign*front[:, 1] + .25*abs(front[:, 0]-x))])
            a, b = pair
            rows.append((a[1], b[1], a[2], b[2]))
    return np.asarray([(*rows[0], *rows[34]), *rows[1:34], *rows[35:]])


GLOBE_CENTERS = np.array([[-30.867, 303.113, 99.006], [30.839, 303.164, 98.915]])


def lid_curves(posed, endpoint, rim):
    """Two poses x right/left. Local x always increases toward the temple."""
    rows = []
    for vertices in (posed, endpoint):
        for side, center in zip((-1, 1), GLOBE_CENTERS):
            points = vertices[rim & (side*vertices[:, 0] > 0)]-center
            x, y = side*points[:, 0], points[:, 1]
            a, b = x.argmin(), x.argmax()
            require(len(x) == 40 and x[b]-x[a] > 15, "incomplete tarsal margin")
            rows.extend([(*center, 14.600), (x[a], x[b], 0, 0)])
            t = (x-x[a])/(x[b]-x[a])
            # Both cubic arcs share their pinned endpoints. Partition on
            # the tilted chord so an oblique fissure retains its canthi.
            upper = y > (1-t)*y[a]+t*y[b]
            design = 3*(t*(1-t))[:, None]*np.column_stack((1-t, t))
            target = y-(1-t)**3*y[a]-t**3*y[b]
            for arc in (upper, ~upper):
                control, _, rank, _ = np.linalg.lstsq(design[arc], target[arc], rcond=None)
                require(rank == 2, "singular lid fit")
                rows.append((y[a], *control, y[b]))
            require(np.all(np.subtract(rows[-2], rows[-1])[1:3] > 0), "crossed eyelids")
    return rows


def skull_planes(vertices):
    """Support planes of both tiers and poses, excluding the pinnae.

    A point beyond any one of these planes clears every cranial triangle.
    The angular grid just accelerates selection of a nearby normal.
    """
    az, el = np.meshgrid(np.arange(32)*np.pi/16, np.arange(-8, 9)*np.pi/16)
    n = np.column_stack(((np.sin(az)*np.cos(el)).ravel(), np.sin(el).ravel(),
                         (np.cos(az)*np.cos(el)).ravel()))
    support = np.full(len(n), -np.inf)
    for points in vertices:
        for i in range(0, len(points), 1024):
            support = np.maximum(support, (points[i:i+1024] @ n.T).max(axis=0))
    return np.column_stack((n, support+.001))


def lid_clearance(p, end, lid):
    """Bound axial clearance over the whole segment inside HUY's cap."""
    ids = np.flatnonzero(lid > 0)
    q = np.stack((p[ids], end[ids])) - GLOBE_CENTERS[(p[ids, 0] > 0).astype(int)]
    xy = q[:, :, :2]
    d = xy[1]-xy[0]
    t = np.clip(-(xy[0]*d).sum(1)/np.maximum((d*d).sum(1), 1e-12), 0, 1)
    near = np.sum((xy[0]+t[:, None]*d)**2, axis=1) <= 42.001
    # Each sphere's front is concave in xy. Its tangent plane is an
    # upper bound, and distance to that plane is affine in expression.
    mid = xy[:, near].mean(0)
    mid *= np.minimum(1, 6/np.maximum(np.linalg.norm(mid, axis=1, keepdims=True), 1e-9))
    def plane(radius):
        return (radius**2-(xy[:, near]*mid).sum(2))/np.sqrt(radius**2-(mid*mid).sum(1))
    front = np.maximum(plane(14.600), 8.980+plane(7.242))
    return ids[near], q[:, near, 2]-front


def fit_lids(p, end, lid, skin):
    # Pointwise contact on fractional CC masks can push a rim past its
    # neighbour. Extend the required clearance through the skin with a
    # bounded slope, leaving the globe and all distant vertices fixed.
    ids, gap = lid_clearance(p, end, lid)
    lift = np.maximum(.15-gap, 0)
    for side in (-1, 1):
        active = (side*p[ids, 0] > 0) & (lift.max(0) > 0)
        if not active.any():
            continue
        rim = p[ids[active]]
        pad = lift[:, active].max() / .35
        region = skin & (p >= rim.min(0)-pad).all(1) & (p <= rim.max(0)+pad).all(1)
        distances = np.linalg.norm(p[region, None]-rim, axis=2)
        for vertices, height in zip((p, end), lift[:, active]):
            vertices[region, 2] += np.maximum(0, (height-.35*distances).max(1))


def protect_motion(p, end, tri):
    """Keep every active triangle oriented for the whole linear morph."""
    rest = cross_products(p, tri)
    area2 = (rest*rest).sum(1)
    require(np.all(area2 > 1e-16), "degenerate neutral triangle")
    axis = rest / area2[:, None]
    # Projected area is a quadratic Bezier with first coefficient 1.
    # Positive middle and end coefficients certify every t, not just
    # sampled poses. Correct only violating faces, then revisit neighbours.
    candidates = np.arange(len(tri))
    for _ in range(64):
        faces = tri[candidates]
        normal = axis[candidates]
        last = (cross_products(end, faces)*normal).sum(1)
        quad = (cross_products(end-p, faces)*normal).sum(1)
        middle = (1+last-quad)*.5
        low = np.minimum(middle, last)
        bad = low < .02
        if not bad.any():
            return
        faces = faces[bad]
        # Minimum-norm displacement along the area gradient. The middle
        # coefficient uses half the rest gradient, the end uses the live one.
        use_mid = (middle < last)[bad, None, None]
        x = np.where(use_mid, .5*p[faces], end[faces])
        grad = np.cross(x[:, [1,2,0]]-x[:, [2,0,1]], normal[bad, None])
        step = (.1-low[bad]) / np.maximum((grad*grad).sum((1,2)), 1e-16)
        ids, inv, count = np.unique(faces.ravel(), return_inverse=True, return_counts=True)
        delta = (step[:, None, None]*grad).reshape(-1, 3)
        end[ids] += scatter(inv, delta, len(ids))/count[:, None]
        touched = np.zeros(len(p), bool)
        touched[ids] = True
        candidates = np.flatnonzero(touched[tri].any(1))
    raise ValueError("unable to maintain positive swept triangle area")


def check_packed_motion(p, end, lid, tri):
    # Check the rounded table values again. With the initial area vector
    # as axis, the middle Bezier coefficient is the mixed edge product.
    a, b, c = p[tri.T]
    x, y, z = end[tri.T]
    axis = np.cross(b-a, c-a)
    mid = .5*(np.cross(b-a, z-x) + np.cross(y-x, c-a))
    last = np.cross(y-x, z-x)
    norm2 = (axis*axis).sum(1)
    require(norm2.min() > 1e-16, "degenerate packed triangle")
    lower = np.minimum((mid*axis).sum(1), (last*axis).sum(1))/norm2
    require(lower.min() > 0, "inverted packed triangle")
    _, gap = lid_clearance(p, end, lid)
    require(gap.min() > .14, f"swept lid clearance {gap.min():.6f} mm")
    return dict(active_triangles=len(tri), min_projected_area_ratio=float(min(1, lower.min())),
                swept_eye_clearance_mm=float(gap.min()))


def lip_feather(p, tri, masks):
    """Distance to the half-weight contour in rest mm, at either cage density."""
    lip = masks[:, 6]+masks[:, 7]
    inside = lip >= .5
    nxt = np.roll(tri, -1, axis=1)
    crossing = inside[tri] != inside[nxt]
    edges = crossing.any(axis=1)
    a = tri[crossing]
    b = nxt[crossing]
    t = (.5-lip[a])/(lip[b]-lip[a])
    points = p[a]+t[:, None]*(p[b]-p[a])
    require(len(points) == 2*edges.sum() > 0, "missing lip contour")
    start, stop = points.reshape(-1, 2, 3).transpose(1, 0, 2)
    axis = stop-start
    length2 = np.maximum((axis*axis).sum(1), 1e-12)
    # Store a correction to the raw mask in the spare drape component.
    # A zero correction preserves older tables and leaves teeth untouched.
    offset = np.zeros(len(p))
    region = ((masks[:, 0] > .5) & (p >= points.min(0)-4).all(1)
              & (p <= points.max(0)+4).all(1))
    vertices = np.flatnonzero(region)
    for i in range(0, len(vertices), 256):
        ids = vertices[i:i+256]
        q = p[ids, None]-start
        along = np.clip((q*axis).sum(2)/length2, 0, 1)
        d = np.linalg.norm(q-along[..., None]*axis, axis=2).min(1)
        # The shader's .04..95 transition covers 2.46 mm. Keep room on
        # either side so interpolation on a coarse edge preserves the slope.
        signed = np.where(inside[ids], d, -d)
        offset[ids] = .5+np.clip(signed, -4, 4)/2.7-lip[ids]
    return offset


def mesh_rows(p, expr, drape, masks, quads, uv, pose, has_tusks):
    tri = triangles(quads)
    charts = triangles(uv)
    comp = np.argmax(masks[:, :6], axis=1)
    material = comp[tri[:, 0]].copy()
    material[masks[tri, 12].mean(1) > .5] = 7  # oral lining
    material[(material == 0) & (masks[tri, 10].mean(1) > .5)
             & (masks[tri, 9].mean(1) < .5)] = 8  # inner socket
    skin = p[(masks[:, 9] > .5) & (p[:, 1] > 228) & (p[:, 1] < 276) & (p[:, 2] > 105)]
    seal_y = np.percentile(p[masks[:, 6] > .5, 1], 15)
    tooth, jaw, facets, st = canines(pose, has_tusks, skin, seal_y)
    # Topology, including the dormant tusk islands, must match for all five.
    tri = np.vstack((tri, facets+len(p)))
    charts = np.vstack((charts, st[facets]))
    material = np.r_[material, np.full(len(facets), 6)]
    topo = np.column_stack((tri.ravel(), charts.reshape(-1, 2), material.repeat(3)))
    p = np.vstack((p, tooth))
    expr = np.vstack((expr, jaw))
    drape = np.vstack((drape, np.zeros_like(tooth)))
    masks = np.vstack((masks, np.zeros((len(tooth), masks.shape[1]))))
    lid = masks[:, 9]*masks[:, 10]
    neutral = p.copy()
    endpoint = p+expr+drape
    fit_lids(neutral, endpoint, lid, masks[:, 0] > .5)
    active = tri if has_tusks else tri[:-len(facets)]
    require(np.all((cross_products(neutral, active)*cross_products(p, active)).sum(1) > 0),
            "lid fit inverted a neutral triangle")
    protect_motion(neutral, endpoint, active)
    # Drape stays separate so the runtime has_tusks guard remains effective.
    expr = endpoint-neutral-drape
    neutral = neutral.astype("<f4").astype(float)
    endpoint = (neutral.astype("<f4")+expr.astype("<f4")+drape.astype("<f4")).astype(float)
    safety = check_packed_motion(neutral, endpoint, lid, active)
    n = normals(neutral, tri)
    end = normals(endpoint, tri)
    if not has_tusks:
        n[-len(tooth):] = end[-len(tooth):] = (0, 0, 1)

    # One-ring normal rate (per mm) and signed concavity. Repeated edges
    # contribute once for each adjacent triangle, identically on all CPUs.
    a, b = tri.ravel(), np.roll(tri, -1, axis=1).ravel()
    edge = neutral[b]-neutral[a]
    length = np.maximum(.02, np.linalg.norm(edge, axis=1))
    degree = np.maximum(1, np.bincount(a, minlength=len(p)))
    curvature = np.bincount(a, np.linalg.norm(n[b]-n[a], axis=1)/length, minlength=len(p))/degree
    concave = np.bincount(a, np.sum(n[a]*edge, axis=1)/length, minlength=len(p))/degree
    ao = np.clip(1-1.8*concave, .35, 1)
    # The ear field distinguishes the convex helix from its hollow. The
    # film only needs the magnitude of the same one-ring normal rate.
    curvature[(masks[:, 8] > .5) & (concave < 0)] *= -1
    geom = np.column_stack((neutral, curvature, n, ao, masks[:, 6:10]))
    motion = np.column_stack((expr, lid, end, masks[:, 11], drape, lip_feather(neutral, tri, masks)))
    return (geom.reshape(-1, 4), motion.reshape(-1, 4), topo,
            neutral[:-len(tooth)], endpoint[:-len(tooth)], safety)


def pack(magic, tiers):
    rows = 4
    header = np.zeros((4, 4), dtype="<u4")
    chunks = []
    for i, (stride, subjects) in enumerate(tiers, 1):
        data = np.asarray(subjects, dtype="<f4")
        require(len(data) == len(tiers[0][1]) and data.shape[2] == 4
                and data.shape[1] % stride == 0 and np.isfinite(data).all(),
                f"invalid table rows for {magic:x}")
        header[i] = rows, data.shape[1], data.shape[1]//stride, stride
        chunks.append(data.tobytes())
        rows += data.size//4
    header[0] = magic, ABI, len(tiers[0][1]), rows
    return header.tobytes() + b"".join(chunks)


def proxy_order(template, tri):
    """Heap split on the longest axis, using the shared coarse cage.

    Balanced leaf ranges are floor(i*n/16384)..floor((i+1)*n/16384).
    CC retains these vertex IDs at both tiers. Only topology ships here,
    the actual triangles and bounds come from the GPU pose.
    """
    centers = template[tri].mean(1)
    order = np.arange(len(tri), dtype="<u4")
    for level in range(14):
        cuts = np.arange((1 << level)+1)*len(order)//(1 << level)
        for a, b in zip(cuts, cuts[1:]):
            points = centers[order[a:b]]
            axis = np.ptp(points, axis=0).argmax()
            order[a:b] = order[a:b][np.argsort(points[:, axis], kind="stable")]
    require(np.array_equal(np.sort(order), np.arange(35324)), "incomplete GI proxy")
    return order.tobytes()


def ear_cloud(p, g, s):
    # Rest-space RBF nodes cross UV cuts. Pack three UNORM8 channels as
    # a finite numerical integer, avoiding NaN canonicalization on upload.
    base = ((.022,.018,.72),(.265,.025,.70),(.012,.015,.78),
            (.145,.016,.58),(.015,.014,.68))[s]
    ear = p[g["ears"]]
    dist = np.full(len(ear), np.inf)
    nodes = []
    index = 0
    for _ in range(384):
        v = ear[index]
        nodes.append(v)
        dist = np.minimum(dist, ((ear-v)**2).sum(1))
        index = dist.argmax()
    xyz = np.asarray(nodes)
    red = np.clip((abs(xyz[:, 0])-68)/25, 0, 1)
    frac = np.column_stack((base[0]*(1-.12*red), base[1]*(1+.44*red)))
    uv = np.log(frac/[.002,.0005])/np.log([175,300])
    rgb = np.rint(np.column_stack((uv, np.full(384, base[2])))*255)
    return np.column_stack((xyz, rgb @ [1,256,65536]))


def bake(asset_root=ROOT):
    source = Path(asset_root) / "out"
    clay = source / "expedition_8h_heads/clay_meshes"
    manifest = json.loads((clay / "clay_manifest.json").read_text())
    gnm = source / "character-weights/gnm_head.npz"
    require(manifest["subject_abi_version"] == ABI and len(manifest["archetypes"]) == 5
            and digest(gnm.read_bytes()) == manifest["source_gnm_sha256"] == GNM_SHA,
            "expected the GNM v4 template paired with the five ABI v2 archives")
    with np.load(gnm, allow_pickle=False) as model:
        template = model["template_vertex_positions"].astype(float)*1000
        basis = model["expression_basis"].reshape(383, N*3)
        mirror = model["mirror_indices"].astype(int)
        require(np.array_equal(mirror[mirror], np.arange(N)), "invalid mirror pairing")
        q = model["quads"].astype(int)
        uv = model["quad_uvs"].astype(float)
        g = dict(zip(model["vertex_group_names"], model["vertex_groups"] > .5))
        require(np.array_equal(triangles(q), model["triangles"]), "GNM winding differs")
    tri = triangles(q)
    ref = cross_products(template, tri)
    require(g["hockey_mask"].sum() == 4592, "incorrect face ROI")
    child, child_uv, refine, control, welded, rim = subdivision(q, uv, template, g)
    channels = (*COMPONENTS, "upper_lip", "lower_lip", "ears", "skin_exterior",
                "eye_sockets", "teeth", "mouth_sock")
    masks = np.column_stack([g[key] for key in channels]).astype(float)
    # Classify the shared faces once. Subject crease weights only move points.
    refined_masks = refine(masks, CREASES[0])
    base, smooth, optics, archives = [], [], [], []
    lids, planes = [], []
    geom, motion, topo = [[], []], [[], []], [[], []]
    for s, (name, age) in enumerate(SUBJECTS):
        record = manifest["archetypes"][s]
        entry = record["archive"]
        delta = clay / f"{name}.delta_i8.bin"
        if delta.is_file():
            raw = delta.read_bytes()
            body = archive(source / "aaa_hero_unified/tables", raw, s)
        else:
            # Packaged roots may omit the loose deltas and training tables.
            # Verify both the complete payload and its original LFTD1 prefix
            # before rebuilding the geometry, lids and support planes.
            package = clay.parent / "archives" / f"s{s}.bin"
            body = package.read_bytes()
            report = json.loads((clay.parent / "bare_clay_h_g3_manifest.json").read_text())
            hero = report["heroes"][s]
            require(report["source_gnm_sha256"] == GNM_SHA and report["subject_abi_version"] == ABI
                    and hero["subject"] == s and hero["name"] == name and digest(body) == hero["sha256"]
                    and len(body) == hero["archive_bytes"] < 512000, f"s{s}: invalid package {package}")
            print(f"Using verified hero archive {package}", file=sys.stderr)
            raw = body[:HEADER.size + 3*N]
        has_tusks = s == 3
        require(record["subject_id"] == s and record["name"] == name
                and record["has_tusks"] is has_tusks and digest(raw) == entry["raw_sha256"],
                f"s{s}: identity, tusks or archive digest mismatch")
        p, expr, drape, pose = expand(body, s, template, basis, g, tri, mirror)
        require(np.all((cross_products(p, tri)*ref).sum(1) > 0), f"s{s}: flipped base mesh")
        base.append(p)
        refined = refine(np.column_stack((p, expr, drape)), CREASES[s])
        require(refined.shape == (70956, 9), "incorrect subdivided vertex count")
        tiers, skull = [], []
        for tier, args in enumerate(((p, expr, drape, masks, q, uv),
                                     (*np.hsplit(refined, 3), refined_masks, child, child_uv))):
            a, b, c, posed, endpoint, safety = mesh_rows(*args, pose, has_tusks)
            tiers.append(safety)
            mask = args[3]
            scalp = (mask[:, 9] > .5) & (mask[:, 8] < .5) & (posed[:, 1] >= 205)
            skull.extend((posed[scalp], endpoint[scalp]))
            if tier == 0:
                neutral = contours(posed, g)
                # A closed outer vermilion blocks even multiply scattered light.
                neutral[1:34, :2] = neutral[1:34, :2].mean(axis=1, keepdims=True)
                optics.append(np.vstack((neutral, contours(endpoint, g))))
            else:
                smooth.append(posed)
                # Subdivision retains the cage IDs before edge and face points.
                lids.append(lid_curves(posed[:N], endpoint[:N], rim))
            require(c.shape == ((107508, 425424)[tier], 4), "draw count differs from main.loft")
            require(a.shape == b.shape and len(a)//3 <= 72000, "rig capacity exceeded")
            if s == 0:
                topo[tier].append(c)
            else:
                require(np.array_equal(topo[tier][0], c), "subject-dependent topology")
            geom[tier].append(a)
            motion[tier].append(b)
        planes.append(skull_planes(skull))
        peak = float(np.linalg.norm(drape, axis=1).max())
        require((peak > 0) == has_tusks, f"s{s}: incorrect drape activation")
        archives.append((body, peak, tiers))

    # Frozen, common neutral masks. Alignment removes translation and rotation
    # separately for each pair. Neither neck length nor ear tips buy a pass.
    roi = g["hockey_mask"]
    rest = refine(template, CREASES[0])
    anterior = (refined_masks[:, 9] > .5) & (rest[:, 1] > 178) & (rest[:, 2] > -10)
    frontal = anterior & (refined_masks[:, 8] < .5) & (rest[:, 2] > 30)
    report = dict(subject_abi_version=ABI, source_gnm_sha256=GNM_SHA, threshold_mm=3.5,
                  hockey_mask=rms_matrix(base, roi, "decoded"),
                  face_and_pinna=rms_matrix(smooth, anterior, "Tier 1 with ears"),
                  frontal_no_ears=rms_matrix(smooth, frontal, "Tier 1 without ears"),
                  heroes=[], tables={})
    packed = {
        "HeadGeom": pack(0x4847454D, [(3, rows) for rows in geom]),
        "MacroAgeExprBuf": pack(0x48524947, [(3, rows) for rows in motion]),
        "HeadTopo": pack(0x48544F50, [(1, rows) for rows in topo]+[(544, [np.vstack(planes)])]),
    }
    packed["GiOrder"] = proxy_order(template, tri)
    packed["SceneOpticalBuf"] = pack(0x484F5054, [
        (1, optics), (1, [ear_cloud(p, g, s) for s, p in enumerate(base)]), (4, lids)])
    report["cc_control_edges"] = control
    report["cc_welded_edges"] = welded
    for directory in ("tables", "archives"):
        (OUTPUT / directory).mkdir(parents=True, exist_ok=True)
    for s, (body, peak, tiers) in enumerate(archives):
        path = OUTPUT / "archives" / f"s{s}.bin"
        path.write_bytes(body)
        report["heroes"].append(dict(subject=s, name=SUBJECTS[s][0], age=SUBJECTS[s][1],
                                     has_tusks=s == 3, drape_max_mm=peak, tiers=tiers,
                                     archive_bytes=len(body), sha256=digest(body)))
    packed["GroomRoots"] = fit_groom(geom, topo, report["heroes"])
    for name, data in packed.items():
        (OUTPUT / "tables" / f"{name}.bin").write_bytes(data)
        report["tables"][name] = dict(bytes=len(data), sha256=digest(data))
    (OUTPUT / "bare_clay_h_g3_manifest.json").write_text(json.dumps(report, indent=2, allow_nan=False)+"\n")
    return report


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--asset-root", type=Path, default=ROOT)
    print(json.dumps(bake(parser.parse_args().asset_root), indent=2))
