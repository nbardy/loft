"""Bram's authored rest-space curves. Distances, including diameter, are cm."""

import numpy as np


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def unit(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-8)


def density(pos):
    x, y, z = pos.T
    x = abs(x)
    edge = (
        155
        + 9 * smooth(-3.6, -0.2, z)
        - 4.7 * smooth(3.35, 4.65, z)
        + 9 * smooth(5.7, 9.8, z)
        + 0.85 * smooth(1, 4, x)
    )
    skull = smooth(edge - 0.6, edge + 0.75, y)
    cheek = (
        smooth(149.9, 151, y)
        * smooth(3.85, 5.3, z)
        * (
            1
            - smooth(152.0 + 0.76 * x, 155.25 + 0.74 * x, y + 0.22 * np.sin(z * 3 + x))
        )
        * np.maximum(1 - smooth(152.5, 154.3, y), smooth(2.7, 3.65, x))
    )
    sideburn = (
        smooth(4.25, 4.85, z)
        * (1 - smooth(5.55, 6.55, z))
        * smooth(155, 157, y)
        * (1 - smooth(161, 162, y))
        * smooth(6, 7, x)
    )
    lip = (
        smooth(155.88, 156.25, y + 0.22 * x)
        * (1 - smooth(156.82, 157.2, y + 0.16 * x))
        * (1 - smooth(3, 3.65, x))
        * smooth(12, 12.5, z)
    )
    arch = 164.5 - 0.105 * (x - 3.1) ** 2
    brow = (
        smooth(0.9, 1.43, x)
        * (1 - smooth(4.8, 5.8, x))
        * smooth(10, 11, z)
        * (1 - smooth(0.11, 0.42 - 0.13 * smooth(3.7, 5.8, x), abs(y - arch)))
    )
    return skull, np.maximum(cheek, sideburn), lip, brow


def scalp(p, t, wave, length, scatter):
    x, y, z = p.T
    crown = smooth(164, 169, y) * (1 - smooth(5, 7.5, abs(x)))
    lift = 0.24 + 1.10 * crown + 0.42 * crown * smooth(5, 11, z)
    q = unit((p - (0, 164.5, 3.6)) / (8.0, 8.4, 9.7))
    comb = np.c_[
        0.47 * crown + 0.12 * wave,
        crown * q[:, 2] - (1 - crown) * 0.68,
        -crown * q[:, 1] - (1 - crown) * 0.78,
    ]
    tangent = unit(comb - (comb * q).sum(1, keepdims=True) * q)
    arc = (0.95 + 4.66 * crown) * length / 8.5
    angle = t * arc[:, None]
    # Rotate along the skull. A straight tangent extends past the occiput.
    d = (np.cos(angle) - 1)[..., None] * q[:, None] + np.sin(angle)[
        ..., None
    ] * tangent[:, None]
    volume = (lift * (1 + 0.12 * wave))[:, None] * (0.64 * np.sin(3.14 * t) + 0.52 * t)
    curl = (wave[:, None] * np.sin(t * 5) * 0.21 + scatter[:, None] * t) * t
    return (
        d * (8.0, 8.4, 9.7)
        + volume[..., None] * (d + q[:, None])
        + curl[..., None] * np.cross(tangent, q)[:, None]
    )


def beard(p, t, wave, length, scatter):
    x, y, z = p.T
    front = smooth(5, 13, z) * (1 - smooth(153, 157, y))
    fall = (0.78 + 2.84 * front + 0.42 * smooth(151, 154, y)) * length
    bow = (0.36 + 0.5 * front)[:, None] * (0.77 * np.sin(t * 2.8) + 0.46 * t)
    curl = (wave[:, None] * np.sin(t * 6) * 0.26 + scatter[:, None]) * t
    return np.stack(
        [
            (1 - front[:, None]) * bow * np.sign(x[:, None])
            + curl
            - 0.085 * x[:, None] * t**2,
            -fall[:, None] * t,
            bow * (0.46 + 0.54 * front[:, None]) + 0.65 * curl,
        ],
        axis=-1,
    )


def mustache(p, t, wave, length, scatter):
    x = p[:, 0]
    extension = (0.76 + 0.31 * smooth(0, 2.8, abs(x))) * length
    return np.stack(
        [
            np.sign(x[:, None]) * (extension[:, None] * t + 0.13 * np.sin(t * 2.7)),
            -(length + wave * 0.11)[:, None] * t**1.35,
            0.42 * np.sin(t * 2.2) + (scatter - 0.06 * abs(x))[:, None] * t,
        ],
        axis=-1,
    )


def eyebrows(p, t, wave, length, scatter):
    x = p[:, 0]
    sweep = 0.57 * t * length[:, None]
    return np.stack(
        [
            np.sign(x[:, None]) * sweep,
            (0.67 - 0.21 * abs(x) + 0.1 * wave)[:, None] * sweep + 0.09 * np.sin(4 * t),
            0.14 * np.sin(2.7 * t) - (0.087 * abs(x) + scatter)[:, None] * sweep,
        ],
        axis=-1,
    )


GROUPS = (
    (scalp, 29000, 0.0082),
    (beard, 15000, 0.011),
    (mustache, 2700, 0.0097),
    (eyebrows, 1300, 0.0074),
)


def roots(rest, faces):
    rng = np.random.default_rng(413)
    a, b, c = rest[faces].transpose(1, 0, 2)
    area = np.linalg.norm(np.cross(b - a, c - a), axis=1)
    weight = area * (a[:, 1] + b[:, 1] + c[:, 1] > 448) * (area > 0.003)
    if not weight.sum():
        raise ValueError("Expected Bram's neutral head in Y-up centimeters")
    idx = rng.choice(len(faces), size=850000, p=weight / weight.sum())
    uv = rng.random((len(idx), 2))
    uv = np.where(uv.sum(axis=1, keepdims=True) > 1, 1 - uv, uv)
    p = a[idx] + (b - a)[idx] * uv[:, :1] + (c - a)[idx] * uv[:, 1:]
    curves = []
    available = np.ones(len(idx), dtype=bool)
    t = np.arange(1, 8)[None, :] / 7
    for group, ((style, n, diameter), prob) in enumerate(zip(GROUPS, density(p)), 1):
        # One non-overlapping candidate set per group, no duplicate bristles.
        candidates = np.flatnonzero(available & (rng.random(len(idx)) < prob))
        if len(candidates) < n:
            raise ValueError(f"Insufficient {style.__name__} coverage, refit the groom")
        k = candidates[:n]
        available[k] = False
        x, y, z = p[k].T
        wave = np.sin(6.5 * x + 2.9 * z + 1.4 * y + np.sin(3 * z + 2 * y))
        length = 1 + 0.095 * wave + rng.uniform(-0.15, 0.15, n)
        scatter = rng.uniform(-0.19, 0.19, n)
        strands = np.empty((n, 8, 4), dtype="<f4")
        strands[:, 0] = np.c_[idx[k], uv[k], np.full(n, group)]
        strands[:, 1:, :3] = style(p[k], t, wave, length, scatter)
        strands[:, 1:, 3] = (
            diameter * rng.uniform(0.8, 1.15, (n, 1)) * (1 - 0.87 * t**2)
        )
        curves.append(strands)
    return np.concatenate(curves).reshape(-1, 4)
