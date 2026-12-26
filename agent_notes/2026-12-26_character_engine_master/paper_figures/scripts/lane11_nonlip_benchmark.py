"""Two synthetic, quasistatic indentation fixtures in millimetres.

The obstacle stays in its final position. Each solver starts from the same
strict interior map. This selects the downward branch for the cantilever.
Only the base or root is clamped. All free tethers pull towards *rest*.
"""
from itertools import permutations
from types import SimpleNamespace

import numpy as np
from scipy import sparse as sp


def _mesh(cells, lengths, origin, patch_axis, shape):
    # Freudenthal subdivision gives the same face diagonal from either cell.
    cells = np.array(cells)
    ijk = np.indices(cells + 1).reshape(3, -1).T
    coords = shape(ijk / cells * lengths + origin)
    strides = np.array([(cells[1] + 1) * (cells[2] + 1), cells[2] + 1, 1])
    lo = ijk[(ijk < cells).all(axis=1)]
    steps = np.cumsum(list(permutations(strides)), axis=1)
    offsets = np.column_stack([np.zeros(6, dtype=int), steps])
    t = ((lo @ strides)[:, None, None] + offsets).reshape(-1, 4)
    patch = np.repeat(lo[:, patch_axis] * 5 // cells[patch_axis], 6)
    neg = np.linalg.det(coords[t[:, 1:]] - coords[t[:, :1]]) < 0
    t[neg] = t[neg][:, [0, 2, 1, 3]]
    faces = t[:, [[1, 2, 3], [0, 3, 2], [0, 1, 3], [0, 2, 1]]].reshape(-1, 3)
    _, first, count = np.unique(np.sort(faces, axis=1), axis=0,
                                return_index=True, return_counts=True)
    assert count.max() == 2 and (count == 1).sum() == 4 * (cells @ np.roll(cells, 1))
    faces = faces[first[count == 1]]
    skin, inv = np.unique(faces.ravel(), return_inverse=True)
    tri = inv.reshape(-1, 3)
    B = sp.eye(len(coords), format="csr")[skin]
    I = sp.eye(len(skin), format="csr")
    C = sp.vstack([I, (I[tri[:, 0]] + I[tri[:, 1]] + I[tri[:, 2]]) / 3],
                  format="csr")
    return SimpleNamespace(t=t, ids=np.arange(len(coords)), O=coords,
                           skin=skin, tri=tri, patch=patch, B=B, C=C, H=C @ B,
                           pairs=np.empty((0, 2), dtype=int),
                           S=sp.csr_matrix((0, len(coords))))


def _cross(a, b):
    return a[..., 0] * b[..., 1] - a[..., 1] * b[..., 0]


class _Cylinder:
    """Distance to an infinite circular cylinder along z."""

    def __init__(self, key, b, center, radius, fixed, seed, stiffness):
        self.key, self.b = key, b
        self.center = np.asarray(center, float)
        self.radius = radius
        self.r = b.O
        self.pin = self.goal = self.r
        self.p = self.r[b.skin]
        self.shift = np.zeros_like(self.p)
        self.aperture = self.physical = np.empty((0, 3))
        self.fixed = self.held = fixed
        self.free = ~fixed
        self.seed = seed
        self.strict = seed.copy()
        self.extra = []
        self.max_affine = 0.
        t = b.t
        edge = (self.r[t[:, 1:]] - self.r[t[:, :1]]).transpose(0, 2, 1)
        self.ref6 = np.linalg.det(edge)
        assert self.ref6.min() > 0
        self.v = self.ref6 / 6
        self.vol = np.bincount(b.patch, self.v)
        g = np.linalg.inv(edge)
        self.g = np.concatenate([-g.sum(1, keepdims=True), g], axis=1)
        self.M = np.broadcast_to(np.eye(3), (len(t), 3, 3))
        n = len(self.r)
        self.mass = np.bincount(t.ravel(), np.repeat(self.v / 4, 4), minlength=n)
        self.w = stiffness * self.mass
        K = self.v[:, None, None] * (self.g @ self.g.transpose(0, 2, 1))
        self.K = sp.coo_matrix((K.ravel(), (np.repeat(t, 4, axis=1).ravel(),
                                            np.tile(t, (1, 4)).ravel())),
                               shape=(n, n)).tocsc()
        self.metric = np.maximum(self.w + self.K.diagonal(), .01)
        assert np.array_equal(seed[fixed], self.r[fixed])
        assert np.linalg.det(seed[t[:, 1:]] - seed[t[:, :1]]).min() > 0
        assert self._surface_gap(seed) > 0 and self._surface_gap(self.r) < 0

    def surface(self, x):
        return x[self.b.skin]

    def gaps(self, s, band):
        radial = s[:, :2] - self.center
        distance = np.linalg.norm(radial, axis=1)
        # On the cylinder axis the outward direction is nonunique. Choose
        # the downward branch, consistent with both prescribed loading paths.
        normals = np.zeros_like(s)
        normals[:, 1] = -1.
        np.divide(radial, distance[:, None], out=normals[:, :2],
                  where=distance[:, None] > 0)
        return distance - self.radius, normals

    def cap(self, s, ds):
        """First entering root along all sample segments, including grazing."""
        u = s[:, :2] - self.center
        v = ds[:, :2]
        a = np.einsum("ij,ij->i", v, v)
        b = -np.einsum("ij,ij->i", u, v)
        c = np.einsum("ij,ij->i", u, u) - self.radius ** 2
        if np.any(c <= 0):
            return 0.
        disc = b * b - a * c
        hit = (b > 0) & (disc >= 0)
        # Rationalized small root avoids cancellation close to contact.
        first = np.min(c[hit] / (b[hit] + np.sqrt(disc[hit])), initial=np.inf)
        return float(min(1., .99 * first))

    def _surface_gap(self, x):
        """Exact min signed gap over all triangles, independent of sampling.

        Orthogonal projection onto xy commutes with barycentric interpolation.
        The closest point is the axis itself or a segment projection, including
        endpoints. Edge distances also handle triangles seen edge-on.
        """
        a = self.surface(x)[self.b.tri, :2] - self.center
        e = np.roll(a, -1, axis=1) - a
        area = _cross(e[:, 0], e[:, 1])
        side = _cross(e, -a)
        if np.any(((area > 0) & (side >= 0).all(1)) |
                  ((area < 0) & (side <= 0).all(1))):
            return -self.radius
        ee = (e * e).sum(2)
        t = np.divide(-(a * e).sum(2), ee, out=np.zeros_like(ee), where=ee > 0)
        feet = a + np.clip(t, 0., 1.)[..., None] * e
        return float(np.linalg.norm(feet, axis=2).min() - self.radius)

    def figure(self):
        return dict(center=np.r_[self.center, 0.], radius=self.radius,
                    fixed=self.fixed, faces=self.b.skin[self.b.tri], rest=self.r)

    def measure(self, x):
        return dict(min_gap_mm=self._surface_gap(x),
                    seed_min_gap_mm=self._surface_gap(self.seed),
                    max_from_seed_mm=np.linalg.norm(x - self.seed, axis=1).max(),
                    **self._deformation(x))


class _Finger(_Cylinder):
    def __init__(self):
        def dome(x):
            u, h, z = (x / [8., 8., 6.]).T
            taper = 1 - .1 * h ** 2
            return np.c_[8 * u * taper, h * (8 - 1.2 * u ** 2 - .75 * z ** 2),
                         6 * z * taper]

        b = _mesh((10, 7, 10), (16., 8., 12.), (-8., 0., -6.), 2, dome)
        r = b.O
        seed = r.copy()
        # 2.8 mm nominal indentation. Only y changes, leaving the lateral
        # expansion and all five volume corrections to the solvers.
        seed[:, 1] *= 1 - (2.95 / 8) * np.exp(-(r[:, 0] / 6) ** 2)
        super().__init__("finger", b, (0., 11.), 5.8, r[:, 1] == 0, seed, .01)

    def _deformation(self, x):
        i = self.r[:, 1].argmax()
        width, depth = np.ptp(x[:, [0, 2]], axis=0) - np.ptp(self.r[:, [0, 2]], axis=0)
        outward = np.linalg.norm(x[:, [0, 2]], axis=1) - np.linalg.norm(self.r[:, [0, 2]], axis=1)
        return dict(center_indent_mm=self.r[i, 1] - x[i, 1], width_gain_mm=width,
                    depth_gain_mm=depth, lateral_gain_mm=max(width, depth),
                    max_outward_mm=outward.max())


class _Beam(_Cylinder):
    def __init__(self):
        b = _mesh((24, 5, 6), (36., 6., 8.), (0., -3., -4.), 0, lambda x: x)
        r = b.O
        # Initial curved beam around (0,-23). The cylinder axis lies at
        # distance sqrt(24²+23²) > 26+7, so the whole convex hull is clear.
        theta = r[:, 0] / 23
        radius = 23 + r[:, 1]
        seed = np.c_[radius * np.sin(theta), radius * np.cos(theta) - 23, r[:, 2]]
        fixed = r[:, 0] == 0
        seed[fixed] = r[fixed]
        super().__init__("beam", b, (24., 0.), 7., fixed, seed, .001)

    def _deformation(self, x):
        tip = self.r[:, 0] == 36
        below = self.r[:, 0] == 24
        retreat, drop, _ = (self.r[tip] - x[tip]).mean(0)
        # Fit the end-section's material y axis. A clockwise turn tips it right.
        axis = self.r[tip, 1] @ x[tip]
        return dict(tip_drop_mm=drop, tip_retreat_mm=retreat,
                    under_tool_drop_mm=(self.r[below, 1] - x[below, 1]).mean(),
                    end_rotation_deg=np.degrees(np.arctan2(axis[0], axis[1])))


_FIXTURES = {"finger": _Finger, "beam": _Beam}
KEYS = tuple(_FIXTURES)


def problem(key):
    return _FIXTURES[key]()


if __name__ == "__main__":
    from benchmark import run_nonlip
    run_nonlip()
