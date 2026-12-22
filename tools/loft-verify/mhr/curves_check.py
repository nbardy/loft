"""Check rest-space attachment, taper and determinism with packed MHR data."""

import sys
from pathlib import Path

import numpy as np
from groom import roots


def check(folder):
    rest = np.fromfile(folder / "Rest.bin", "<f4").reshape(-1, 24)[:, :3]
    faces = np.fromfile(folder / "Faces.bin", "<f4").astype(int).reshape(-1, 3)
    table = roots(rest, faces)
    assert table.shape == (384000, 4) and table.nbytes == 6144000
    assert np.isfinite(table).all()
    assert np.array_equal(table, roots(rest, faces))
    curves = table.reshape(-1, 8, 4)
    header = curves[:, 0]
    assert len(np.unique(header[:, :3], axis=0)) == len(header)
    assert np.bincount(header[:, 3].astype(int)).tolist() == [
        0,
        29000,
        15000,
        2700,
        1300,
    ]
    a, b, c = rest[faces[header[:, 0].astype(int)]].transpose(1, 0, 2)
    uv = header[:, 1:3]
    assert uv.min() >= 0 and uv.sum(1).max() <= 1
    origin = a + (b - a) * uv[:, :1] + (c - a) * uv[:, 1:]
    segments = np.diff(
        curves[:, 1:, :3], axis=1, prepend=np.zeros_like(origin[:, None])
    )
    lengths = np.linalg.norm(segments, axis=2)
    assert lengths.min() > 0 and lengths.max() < 1.6
    assert (curves[:, 1:, 3] > 0).all() and (
        np.diff(curves[:, 1:, 3], axis=1) < 0
    ).all()
    for i in range(1, 5):
        group = header[:, 3] == i
        arc = lengths[group].sum(axis=1)
        print(
            i,
            len(arc),
            "length in cm, min median max",
            np.percentile(arc, [0, 50, 100]),
        )


if __name__ == "__main__":
    check(Path(sys.argv[1]))
