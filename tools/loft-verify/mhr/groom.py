import numpy as np


def roots(rest, faces):
    """Surface-area sampling. Store barycentrics so roots follow facial motion."""
    rng = np.random.default_rng(413)
    a, b, c = rest[faces].transpose(1, 0, 2)
    cross = np.cross(b - a, c - a)
    area = np.linalg.norm(cross, axis=1)
    x, y, z = ((a + b + c) / 3).T
    w = area * (y > 150) * (area > 0.003)
    idx = rng.choice(len(faces), size=280000, p=w / w.sum())
    uv = rng.uniform(size=(len(idx), 2))
    uv[uv.sum(axis=1) > 1] = 1 - uv[uv.sum(axis=1) > 1]
    p = a[idx] + (b - a)[idx] * uv[:, :1] + (c - a)[idx] * uv[:, 1:]
    x, y, z = p.T
    x = abs(x)
    skull = (y > 166.8 + 0.4 * x - 1.35 * np.maximum(10 - z, 0)) & (y > 154)
    jaw = (
        (y < 154.5 + 0.57 * x + rng.normal(0, 0.42, len(y)))
        & (z > 6)
        & (y > 150.3)
        & ((y < 153.1) | (x > 3.2))
    )
    moustache = (y > 155.7 - 0.22 * x) & (y < 157 - 0.16 * x) & (x < 3.6) & (z > 12.1)
    brow = (
        (x > 1.0)
        & (x < 5.85)
        & (y > 164.25 - 0.15 * (x - 3) ** 2)
        & (y < 165.0 - 0.15 * (x - 3) ** 2)
        & (z > 10.0)
    )

    def patch(mask, n, kind):
        k = rng.choice(np.flatnonzero(mask), size=n)
        return np.c_[idx[k], uv[k], np.full(n, kind)]

    return np.vstack(
        [
            patch(skull, 16000, 1),
            patch(jaw, 14500, 2),
            patch(moustache, 3200, 3),
            patch(brow, 2300, 4),
        ]
    )
