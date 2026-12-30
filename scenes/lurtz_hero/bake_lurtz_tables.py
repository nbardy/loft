"""Pack the GNM cage, incident quads and fitted apertures for the still portrait.

The source checkout is read-only. All outputs belong to this checkout.
"""
import json
from pathlib import Path
import sys
import zlib

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
TABLES = ROOT / "out/lurtz_hero/tables"
sys.dont_write_bytecode = True
sys.path.insert(0, str(ROOT / "scenes/head_hero_v2"))
import bake_bare_clay_5archetypes as gnm

require = gnm.require


def dental_frames(p, groups, edges):
    """Find the independent crowns in each arch, keeping the gum roots fixed."""
    data = np.zeros((len(p), 4), dtype=np.uint8)
    remaining = groups["teeth"].copy()
    count = 0
    while remaining.any():
        region = np.zeros_like(remaining)
        region[np.flatnonzero(remaining)[0]] = True
        while True:
            grow = remaining & gnm.neighbors(edges, region) & ~region
            if not grow.any():
                break
            region |= grow
        remaining[region] = False
        upper = groups["upper_teeth_and_gums"][region]
        require(upper.all() or not upper.any(), "tooth bridges arches")
        v = p[region]
        center = (v.min(0) + v.max(0)) / 2
        away = (v[:, [0, 2]] - center[[0, 2]]) * 16
        height = (v[:, 1] - v[:, 1].min()) / np.ptp(v[:, 1])
        if upper.all():
            height = 1 - height
        canine = (108 < center[2] < 117 if upper.all() else 114 < center[2] < 119)
        require(abs(away).max() < 127, "crown frame exceeds 8 mm")
        data[region, :2] = np.rint(away + 128)
        data[region, 2] = np.rint(255 * height)
        data[region, 3] = (1 if canine else 0) + 2 * count
        count += 1
    require(count == 32 and len(np.unique(data[(data[:, 3] & 1) != 0, 3])) == 4,
            "expected 32 crowns including four canines")
    return data.view("<u4").ravel()


def jaw_field(p, g, tri):
    # Two lips overlap in Y at the seal. Diffuse on connectivity, so the
    # inner wall follows its own lip even where its neighbour is 0.1 mm away.
    x, y, z = p.T
    upper = g["upper_lip"] | (g["mouth_sock"] & (y > 232))
    lower = g["lower_lip"] | (g["mouth_sock"] & (y <= 232))
    value = gnm.smoothstep_np(239, 224, y)
    value[upper] = 0
    value[lower] = 1
    mobile = g["skin"] & (abs(x) < 58) & (z > 85) & (y > 207) & (y < 253)
    mobile &= ~(upper | lower)
    gnm.laplacian_smooth_region(value[:, None], tri, mobile.astype(float), 14, .68)
    return np.rint(value * 65535).astype("<u4")


def lip_rings(g, edges):
    """Mark the five vermilion loops from dry border (1) to wet seal (5)."""
    lip = g["upper_lip"] | g["lower_lip"]
    inside = g["mouth_sock"].copy()
    index = 6 * inside.astype("<u4")
    for ring in range(5, 0, -1):
        band = lip & ~inside & gnm.neighbors(edges, inside)
        require(all((band & g[part]).sum() == 29 for part in ("upper_lip", "lower_lip")),
                f"broken vermilion loop {ring}")
        index[band] = ring
        inside |= band
    require(inside[lip].all() and
            np.array_equal(index == 1, lip & gnm.neighbors(edges, g["skin_exterior"] & ~lip)),
            "lip chart does not reach the dry border")
    return index


def alar_rim(p, exterior, side):
    """Trace the high side of the cut against the original exterior, in rest mm."""
    # More stations at the septum, matching the welded boundary below.
    theta = np.deg2rad(np.interp(np.arange(48),
        [0, 4, 9, 12, 14, 15, 18, 23, 26, 28, 31, 33, 35, 38, 42, 45, 48],
        [171, 198, 215, 232, 255, 290, 315, 337, 349, 361, 384, 418, 451, 477, 501, 514, 531]))
    u, v = np.cos(theta), np.sin(theta)
    # Inverse alar lift at .74 snarl with subtle organic asymmetry across rims.
    x = side*(11.54 + 2.15*v + (3.85 + .24*side)*u + .38*u*v - .22*v*v)
    y = 264.74 + .78*side + (6.35 + .27*side)*v + 1.68*v*v + .63*u - .62*u*v
    a, b, c = p[exterior.T]
    d, e = b-a, c-a
    det = d[:, 0]*e[:, 1]-e[:, 0]*d[:, 1]
    dx, dy = x[:, None]-a[:, 0], y[:, None]-a[:, 1]
    require(np.all(abs(det) > 1e-10), "degenerate alar projection")
    s = (dx*e[:, 1]-dy*e[:, 0])/det
    t = (dy*d[:, 0]-dx*d[:, 1])/det
    z = np.where((s >= 0) & (t >= 0) & (s+t <= 1),
                 a[:, 2]+s*d[:, 2]+t*e[:, 2], -np.inf).max(1)
    hit = np.isfinite(z)
    require(hit.sum() >= 30 and np.all(v[~hit] < 0), "missing upper alar surface")
    # The old downward-facing hole has no exterior hit. Bridge its banks
    # with a dipped sill instead of sampling the mucosa behind the hole.
    z = np.interp(theta, theta[hit], z[hit], period=2*np.pi)
    z -= 4.2*gnm.smoothstep_np(.61, 1., -v)
    z = (np.roll(z, 1)+2*z+np.roll(z, -1))*.25
    # Planing in rest space leaves a second lobe in the 45-degree
    # silhouette after the lift. Fit the cut *after* uruk_nose's Z push,
    # then store the correction in the neutral cage. Leave the trace's
    # small local variations and the exterior seam intact.
    r = np.sqrt(x*x+.4)
    lifted = (z + 9.6*np.exp(-(r/15.6)**2-((y-268)/16)**2)
              + 10.6*np.exp(-((r-19)/12)**2-((y-265)/12)**2)
              + 4.4*np.exp(-(r/15.5)**2-((y-287)/15.5)**2)
              + 2.4*np.exp(-(r/11)**2-((y-301)/8)**2))
    plane = np.column_stack((np.ones_like(u), u, v))
    fit = plane @ np.linalg.lstsq(plane, lifted, rcond=None)[0]
    z += .96*(fit-lifted)
    return np.column_stack((x, y, z)), np.column_stack((side*u, v, np.zeros_like(v)))


def replace_nares(p, quads, flags, driver, mirror):
    """Excise both GNM nasal sacs, including the down-facing return."""
    # GNM v4 edge loop. A spatial cut also catches the roof of the mouth.
    border = np.array([3968, 3969, 3970, 438, 439, 3324, 3325, 5235, 5165, 1936, 1934, 1935,
                       4010, 4091, 4088, 4092, 4093, 3350, 3351, 4009, 4008, 469, 470, 3635,
                       3632, 3631, 3629, 1980, 1983, 1986, 1989, 1992, 3642, 1996, 1995, 1994,
                       1998, 3946, 3948, 3945, 1712, 1711, 3924, 3925, 3928, 3926, 3927, 3967])
    edges = np.column_stack((quads.ravel(), np.roll(quads, -1, axis=1).ravel()))
    cut = np.zeros(len(p), bool)
    cut[[446, mirror[446]]] = True
    while True:
        add = gnm.neighbors(edges, cut) & ~cut
        add[border] = add[mirror[border]] = False
        if not add.any():
            break
        cut |= add
    remove = cut[quads].any(1)
    require(cut.sum() == 388 and remove.sum() == 434, "unexpected nasal boundary")
    tri = gnm.triangles(quads[remove])
    exterior = tri[((flags[tri] & 64) != 0).all(1)]
    # The last two posed rows are live saliva anchors on wet ring four.
    anchors = [10765, 10787]
    require(np.array_equal((flags[anchors] >> 3) & 3, [1, 2]) and
            np.all(flags[anchors] >> 9 == 4), "lost wet lip anchors")
    keep = ~cut
    keep[anchors] = False
    index = np.empty(len(p), int)
    index[keep] = np.arange(keep.sum())
    positions, tags = [p[keep]], [flags[keep]]
    faces = []
    start = int(keep.sum())
    for side, seam in ((1, border), (-1, mirror[border])):
        rim, outward = alar_rim(p, exterior, side)
        center = rim.mean(0)
        axis = gnm.unit(np.array([-.08*side, .31, -1.]))
        u_dir = outward[:, 0] * side
        v_dir = outward[:, 1]
        width = 1.95 + .48*u_dir - .32*v_dir
        flare = rim + width[:, None]*outward
        # Bits 12..15 label the raised crest, rim and wall depth. There
        # is just one enclosing surface in both the clay and beauty draws.
        rings = [(.45*p[seam]+.55*flare, 0), (flare, 1),
                 (rim+.64*outward+[0, 0, .72], 1), (rim, 2)]
        for t, code in ((.12, 4), (.34, 7), (.66, 11), (1., 15)):
            scale = 1-.36*gnm.smoothstep_np(.1, 1., t)
            rings.append((center + 16*t*axis + scale*(rim-center), code))
        last = index[seam]
        patch = []
        for loop, code in rings:
            cur = start+np.arange(len(loop))
            patch.append(np.column_stack((last, np.roll(last, -1), np.roll(cur, -1), cur)))
            positions.append(loop)
            tags.append(np.full(len(loop), (64 if code <= 2 else 0) | (code << 12), "<u4"))
            last = cur
            start += len(loop)
        # Two consecutive edges per quad, with the diagonal to the pole.
        patch.append(np.column_stack((last[1::2], np.roll(last, -2)[::2],
                                      np.full(len(last)//2, start), last[::2])))
        positions.append((center+17.5*axis)[None, :])
        tags.append(np.array([15 << 12], "<u4"))
        start += 1
        for strip in patch:
            faces.append(strip if side > 0 else strip[:, [0, 3, 2, 1]])
    index[anchors] = [start, start+1]
    topo = np.vstack([index[quads[~remove]], *faces])
    # Every new edge, including the welded boundary, needs one reverse.
    directed = np.column_stack((topo.ravel(), np.roll(topo, -1, axis=1).ravel()))
    local = directed[(directed >= keep.sum()).any(1) |
                     np.isin(directed, index[np.r_[border, mirror[border]]]).all(1)]
    keys = (local[:, 0] << 16) | local[:, 1]
    require(len(np.unique(keys)) == len(keys) and
            np.isin((local[:, 1] << 16) | local[:, 0], keys).all(), "open or folded nasal seam")
    return (np.vstack([*positions, p[anchors]]), topo, np.concatenate([*tags, flags[anchors]]),
            np.r_[driver[keep], np.zeros(start-keep.sum(), "<u4"), driver[anchors]])


def pack_cage(p, g, quads, rim, mirror):
    x, y, z = p.T
    # Compress the palpebral fissure around its seam and cant the canthi.
    # Fit both the wet wall and the dry rim before fitting optical curves.
    d = np.hypot(abs(x) - 31, y - 302)
    socket = g["skin"] * gnm.smoothstep_np(25, 12, d) * gnm.smoothstep_np(90, 103, z)
    # Keep both predator eyes fierce, open, and readable with subtle asymmetry.
    # Fit the optics after the cant so aperture and corneal visibility agree.
    y += socket * ((302 - y) * np.where(x > 0, .14, .23) + .22 * (abs(x) - 31))
    lids = g["eye_sockets"] & g["skin_exterior"]
    gnm.fit_lids(p, p.copy(), lids, g["skin"])
    # Fixed point avoids half-float loss at 300 mm. Snap *before* measuring
    # clearance and fitting the two cubic curves used by corneal optics.
    origin = np.array([256, 0, 256])
    grid = np.rint((p + origin) * 128)
    require(np.all((grid >= 0) & (grid <= 65535)), "position outside packed range")
    p = grid / 128 - origin
    _, gap = gnm.lid_clearance(p, p, lids)
    require(gap.min() > .14, "lid contacts the cornea")
    curves = np.asarray(gnm.lid_curves(p, p, rim)[:8], dtype="<f4")

    groups = np.column_stack([g[k] for k in gnm.COMPONENTS])
    require(np.all(groups.sum(1) == 1), "ambiguous GNM component")
    kind = groups.argmax(1)
    require(np.all(kind[quads] == kind[quads[:, :1]]), "mixed component quad")
    flags = kind.astype("<u4")
    for bit, name in enumerate(("upper_lip", "lower_lip", "teeth", "skin_exterior",
                                "mouth_sock", "eye_sockets"), start=3):
        flags |= g[name].astype("<u4") << bit

    edge = np.column_stack((quads.ravel(), np.roll(quads, -1, axis=1).ravel()))
    flags |= lip_rings(g, edge) << 9
    teeth = dental_frames(p, g, edge)
    driver = np.where(g["teeth"], teeth, jaw_field(p, g, gnm.triangles(quads)))
    p, quads, flags, driver = replace_nares(p, quads, flags, driver, mirror)

    # Cluster neighboring faces and number vertices at first use. This
    # shortens repeats in both the index stream and the incident-face
    # lists without reducing position precision. Keep the two wet anchors
    # last for ur_thread, independent of the triangle traversal.
    quads = quads[np.argsort(quads.min(1), kind="stable")]
    _, first = np.unique(quads, return_index=True)
    require(len(first) == len(p), "unreferenced cage vertex")
    order = np.r_[np.argsort(first[:-2]), len(p)-2, len(p)-1]
    quads = np.argsort(order)[quads]
    p, flags, driver = p[order], flags[order], driver[order]
    grid = np.rint((p + origin) * 128)
    require(np.all((grid >= 0) & (grid <= 65535)), "nasal patch outside packed range")
    p = grid / 128 - origin
    # A CSR list of incident quad IDs fits in u16. No duplicated edge
    # positions and no floating-point atomics when recomputing posed normals.
    ids = quads.ravel()
    order = np.argsort(ids, kind="stable")
    ring = order // 4
    degree = np.bincount(ids, minlength=len(p))
    require((len(p), len(quads)) == (18203, 18044) and len(ring) < 2**24 and 0 < degree.min()
            and degree.max() < 256, "incompatible GNM connectivity")
    offsets = (degree.cumsum() - degree) | (degree << 24)
    xyz = grid.astype("<u4")
    vertices = np.column_stack((xyz[:, 0] | (xyz[:, 1] << 16), xyz[:, 2] | (flags << 16),
                                offsets, driver)).astype("<u4")
    require(np.all(np.linalg.norm(gnm.cross_products(p, gnm.triangles(quads)), axis=1) > 1e-7),
            "collapsed packed face")
    return dict(HeadGeom=vertices, HeadTopo=quads.astype("<u2"), HeadRing=ring.astype("<u2"),
                LidCurves=curves), float(gap.min())


def bake(asset_root):
    source = Path(asset_root) / "out"
    clay = source / "expedition_8h_heads/clay_meshes"
    manifest = json.loads((clay / "clay_manifest.json").read_text())
    model = source / "character-weights/gnm_head.npz"
    entry = manifest["archetypes"][3]
    raw_path = clay / "orc45.delta_i8.bin"
    if raw_path.is_file():
        raw = raw_path.read_bytes()
    else:
        archive = (clay / "orc45.delta_i8.zlib").read_bytes()
        require(gnm.digest(archive) == entry["archive"]["zlib_sha256"], "damaged orc45 archive")
        raw = zlib.decompress(archive)
    require(manifest["subject_abi_version"] == gnm.ABI and
            gnm.digest(model.read_bytes()) == manifest["source_gnm_sha256"] == gnm.GNM_SHA and
            entry["name"] == "orc45" and entry["archive"]["raw_sha256"] == gnm.digest(raw),
            "expected GNM v4 and matching orc45 archive")
    with np.load(model, allow_pickle=False) as m:
        template = m["template_vertex_positions"].astype(float) * 1000
        q = m["quads"].astype(int)
        g = dict(zip(m["vertex_group_names"], m["vertex_groups"] > .5))
        p = template + gnm.decode(raw, 3)
        mirror = m["mirror_indices"].astype(int)
        gnm.repair_archetype_neutral(p, template, 3, g, gnm.triangles(q), mirror)
        _, _, refine, _, _, rim = gnm.subdivision(q, m["quad_uvs"].astype(float), template, g)
    # Retain the welded vertex stencil of the creased Catmull-Clark step.
    # The shader creates the edge samples from live positions and normals.
    tables, clearance = pack_cage(refine(p, gnm.CREASES[3])[:gnm.N], g, q, rim, mirror)
    report = dict(source_gnm_sha256=gnm.GNM_SHA, source_delta_sha256=gnm.digest(raw),
                  vertices=len(tables["HeadGeom"]), quads=len(tables["HeadTopo"]),
                  lid_clearance_mm=clearance, tables={})
    for name, table in tables.items():
        data = table.tobytes()
        report["tables"][name] = dict(sha256=gnm.digest(data), bytes=len(data),
                                      zlib_bytes=len(zlib.compress(data, 9)))
    size = sum(t["zlib_bytes"] for t in report["tables"].values())
    require(size < 500 * 1024, f"compressed tables occupy {size} bytes")
    report["compressed_bytes"] = size
    TABLES.mkdir(parents=True, exist_ok=True)
    for name, table in tables.items():
        (TABLES / f"{name}.bin").write_bytes(table.tobytes())
    return report
