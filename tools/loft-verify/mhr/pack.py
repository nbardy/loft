"""Bake an MHR LOD1 performance to Loft tables. See scenes/bram/README.md."""

import argparse
import hashlib
import io
import urllib.request
import zipfile
from pathlib import Path

import numpy as np
from scipy.io.wavfile import read as wav_read
from scipy.optimize import least_squares
from scipy.sparse import csr_matrix
from scipy.spatial.transform import Rotation

N = 18439
FRAMES = 96
FPS = 30


def asset(folder, name, digest):
    path = folder / name
    if not path.exists():
        urllib.request.urlretrieve(
            "https://github.com/facebookresearch/MHR/releases/download/v1.2.2/mhr-assets-v1-"
            + name,
            path,
        )
    if hashlib.sha256(path.read_bytes()).hexdigest() != digest:
        raise ValueError(f"Unexpected MHR release or incomplete file: {path}")
    return zipfile.ZipFile(path)


def write(folder, name, data):
    np.asarray(data, dtype="<f4").tofile(folder / (name + ".bin"))


def speech(wav, model):
    import onnxruntime as ort

    rate, data = wav_read(wav)
    if rate != 16000 or data.dtype != np.int16 or data.ndim != 1:
        raise ValueError("Expected mono 16 kHz signed 16-bit PCM")
    opts = ort.SessionOptions()
    opts.intra_op_num_threads = 2
    session = ort.InferenceSession(str(model), opts, providers=["CPUExecutionProvider"])
    audio = np.zeros((1, 51200), np.float32)
    if data.size > audio.size:
        raise ValueError("Line exceeds 3.2 s")
    audio[0, : data.size] = data / 32768.0
    curves = session.run(None, {session.get_inputs()[0].name: audio})[0][0]
    assert curves.shape[1] == 52 and np.isfinite(curves).all()
    # Wav2ARKit's alphabetical channel ordering differs from MHR v1 face_expression.py.
    e = np.zeros((FRAMES, 72))
    changes = {
        24: [24],
        26: [48, 49, 50, 51],
        31: [34, 35, 36, 37],
        32: [54],
        33: [52],
        34: [53],
        35: [38],
        36: [39],
        37: [40, 41],
        38: [55],
        43: [32],
        44: [33],
        45: [42],
        46: [43],
        47: [70],
        48: [71],
    }
    for source, targets in changes.items():
        for j in targets:
            e[:, j] = np.interp(
                np.linspace(0, len(curves) - 1, FRAMES),
                np.arange(len(curves)),
                curves[:, source],
            )
    print("jaw range", e[:, 24].min(), e[:, 24].max())
    if np.ptp(e[:, 24]) < 0.01:
        raise ValueError("No speech detected")
    # This rig has a different jaw excursion from ARKit. Suppress the silence floor.
    e[:, 24] = np.clip((e[:, 24] - 0.016) * 1.85, 0, 0.66)
    return e


class Rig:
    def __init__(self, r):
        self.names = list(r["parameter_names"])
        self.transform = r["parameter_transform"][:, :204]
        self.offsets = r["joint_offsets"]
        self.parents = r["joint_parents"]
        self.pre = Rotation.from_quat(r["joint_prerotations"]).as_matrix()
        b = r["inverse_bind_pose"]
        self.inverse = np.tile(np.eye(4), (127, 1, 1))
        self.inverse[:, :3, :3] = (
            Rotation.from_quat(b[:, 3:7]).as_matrix() * b[:, 7, None, None]
        )
        self.inverse[:, :3, 3] = b[:, :3]
        self.lo = np.full(204, -np.pi)
        self.hi = -self.lo
        ix = r["limit_parameter_index"]
        self.lo[ix] = r["limit_min"]
        self.hi[ix] = r["limit_max"]
        self.encoder = csr_matrix(
            (r["0.sparse_weight"], tuple(r["0.sparse_indices"])), shape=(3000, 750)
        )
        self.encoder.sort_indices()

    def forward(self, p):
        j = (self.transform @ p).reshape(-1, 7)
        r = Rotation.from_euler("xyz", j[:, 3:6]).as_matrix()
        world = np.tile(np.eye(4), (127, 1, 1))
        world[:, :3, :3] = (self.pre @ r) * np.exp2(j[:, 6, None, None])
        world[:, :3, 3] = j[:, :3] + self.offsets
        for i in range(1, len(world)):
            world[i] = world[self.parents[i]] @ world[i]
        feat = (r[2:, :, :2] - np.eye(3)[:, :2]).transpose(0, 2, 1).flatten()
        return world, feat

    def seat(self):
        p = np.zeros(204)
        world, _ = self.forward(p)
        np.testing.assert_allclose(
            world @ self.inverse, np.broadcast_to(np.eye(4), world.shape), atol=0.001
        )

        # The right palm target is fixed in the boat frame. No world-space baked hand.
        def place(side, knee, ankle, wrist, knuckle, sign):
            def solve(names, goal):
                ix = [self.names.index(side + "_" + n) for n in names]

                def residual(x):
                    p[ix] = x
                    xyz = self.forward(p)[0][:, :3, 3]
                    return np.r_[goal(xyz), x * 0.15]

                result = least_squares(
                    residual, p[ix], bounds=(self.lo[ix], self.hi[ix])
                )
                if not result.success:
                    raise ValueError(result.message)
                p[ix] = result.x

            solve(
                ["upleg_ry", "upleg_rz", "upleg_twist", "knee_bend"],
                lambda v: np.r_[
                    v[knee] - [sign * 14, 92, 41], v[ankle] - [sign * 15, 50, 39]
                ],
            )
            dest = np.array([-32, 116, 30] if sign < 0 else [16, 101, 32])
            solve(
                [
                    "uparm_twist",
                    "uparm_ry",
                    "uparm_rz",
                    "elbow_bend",
                    "lowarm_twist",
                    "wrist_ry",
                    "wrist_rz",
                ],
                lambda v: np.r_[
                    (v[wrist] + v[knuckle]) * 0.5 - dest,
                    (v[knuckle] - v[wrist] - [0, -2, 8]) * 0.35,
                ],
            )

        place("r", 19, 20, 42, 52, -1)
        place("l", 3, 4, 78, 88, 1)
        return p


def sparse_projection(lod):
    # Read the 664 MB uncompressed weight array in hidden-unit strips.
    parts = []
    with zipfile.ZipFile(lod) as z, z.open("corrective_blendshapes.npy") as f:
        assert np.lib.format.read_magic(f) == (1, 0)
        shape, col, dtype = np.lib.format.read_array_header_1_0(f)
        assert shape == (3000, N, 3) and not col and dtype == "<f4"
        for start in range(0, 3000, 32):
            data = np.frombuffer(f.read(min(32, 3000 - start) * N * 12), dtype).reshape(
                -1, N, 3
            )
            i, v = np.nonzero((data != 0).any(axis=2))
            parts.append(
                (v.astype("i4"), np.column_stack([data[i, v], start + i]).astype("f4"))
            )
    v = np.concatenate([x[0] for x in parts])
    assert len(v) == 1483992
    return np.bincount(v, minlength=N), np.concatenate([x[1] for x in parts])[
        np.argsort(v, kind="stable")
    ]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("out", type=Path)
    ap.add_argument("--assets", type=Path)
    ap.add_argument("--wav", type=Path)
    ap.add_argument("--model", type=Path)
    ap.add_argument(
        "--identity", type=Path, help="45 float coefficients, whitespace separated"
    )
    args = ap.parse_args()
    out = args.out
    out.mkdir(parents=True, exist_ok=True)
    folder = args.assets or out
    with asset(
        folder,
        "common.zip",
        "e8fa874ccdaa12a87ee830d5aac84581c68bde6dceb919836d75c39671c05724",
    ) as z:
        rig = Rig(np.load(io.BytesIO(z.read("rig.npz"))))
        (out / "LICENSE.txt").write_bytes(z.read("LICENSE.txt"))
    lod = folder / "lod1.npz"
    with asset(
        folder,
        "lod1.zip",
        "2ce8cb91de90873ec80813a0c587344738496819ba3f09fefbc5393c40dc6e2e",
    ) as z:
        if not lod.exists():
            import shutil

            with z.open("lod1.npz") as src, lod.open("wb") as dst:
                shutil.copyfileobj(src, dst)
        if lod.stat().st_size != z.getinfo("lod1.npz").file_size:
            raise ValueError("Incomplete LOD")
    mesh = np.load(lod)
    faces = mesh["faces"].astype(int)
    vertices = mesh["base_shape"].copy()
    shapes = mesh["shape_vectors"].reshape(117, N, 3)
    ident = (
        np.zeros(45) if args.identity is None else np.loadtxt(args.identity).reshape(45)
    )
    vertices += np.einsum("i,ijk->jk", ident, shapes[:45])
    x, y, z = vertices.T
    # Broaden Bram's mandible. Keep the eye sockets and mouth centreline in place.
    x *= 1.0 + 0.17 * np.exp(-(((y - 154.0) / 4.5) ** 2)) * np.clip(abs(x) / 4, 0, 1)
    x *= 1.0 + 0.08 * np.exp(-(((y - 137.0) / 12.0) ** 2))
    count, proj = sparse_projection(lod)
    enc = rig.encoder
    write(out, "Encoder", np.column_stack([enc.data, enc.indices]))
    write(out, "Offsets", enc.indptr)
    write(out, "Basis", proj)
    write(out, "Expressions", np.moveaxis(shapes[45:], 0, 1))
    skin = mesh["skin_indices"]
    weights = mesh["skin_weights"]
    write(
        out,
        "Rest",
        np.column_stack(
            [vertices, np.cumsum(count) - count, skin, weights, count, np.zeros((N, 3))]
        ),
    )
    write(out, "Faces", faces)
    from groom import roots

    write(out, "Groom", roots(vertices, faces))
    corners = np.concatenate([np.roll(faces, j, axis=1) for j in range(3)])
    corners = corners[np.argsort(corners[:, 0])]
    write(out, "Ring", corners[:, 1:])
    write(out, "Stars", np.r_[0, np.cumsum(np.bincount(corners[:, 0], minlength=N))])
    if (args.wav is None) != (args.model is None):
        raise ValueError("Supply both --wav and --model")
    expr = speech(args.wav, args.model) if args.wav else np.zeros((FRAMES, 72))
    motion = np.zeros((FRAMES, 588, 4), np.float32)
    seat = rig.seat()
    errors = []
    rail_gaps = []
    for i in range(FRAMES):
        t = i / FPS
        p = seat.copy()
        turn = 0.43 * np.cos(np.pi * min(1, t / 1.65)) - 0.08
        p[rig.names.index("neck_twist")] = turn * 0.45
        p[rig.names.index("head_twist")] = turn * 0.55
        p[rig.names.index("head_bend")] = 0.06 * np.sin(t * 3.0)
        expr[i, 12:14] = np.exp(-(((t - 0.47) / 0.063) ** 2))
        expr[i, 22:24] = 0.18 * np.exp(-(((t - 1.35) / 0.55) ** 2))
        world, feat = rig.forward(p)
        errors.append(np.linalg.norm(world[[42, 52], :3, 3].mean(0) - [-32, 116, 30]))
        matrices = (world @ rig.inverse)[:, :3, :]
        motion[i, :188].flat[:750] = feat
        motion[i, 188:206] = expr[i].reshape(-1, 4)
        motion[i, 206:587] = matrices.reshape(-1, 4)
        if i in (0, 14, 38, 70):
            hidden = np.maximum(enc @ feat, 0.0)
            delta = np.add.reduceat(
                proj[:, :3] * hidden[proj[:, 3].astype(int), None],
                np.minimum(np.cumsum(count) - count, len(proj) - 1),
                axis=0,
            )
            delta[count == 0] = 0
            rest = vertices + delta + np.einsum("i,ijk->jk", expr[i], shapes[45:])
            posed = np.einsum(
                "ij,ijab,ib->ia", weights, matrices[skin], np.c_[rest, np.ones(N)]
            )
            span = posed[:, 2] < 24
            rail_gaps.append(
                np.linalg.norm(posed[span, :2] - [-32, 110.99], axis=1).min() - 3
            )
            write(out, f"Reference{i}", np.c_[posed, np.linalg.norm(delta, axis=1)])
            if i == 0:
                print(
                    "seated knees, wrists, head",
                    world[[3, 19, 42, 78, 113], :3, 3].round(2),
                )
    print("peak palm error cm", max(errors), "nearest vertex to rail cm", rail_gaps)
    if max(np.abs(rail_gaps)) > 0.1:
        raise ValueError("Forearm lost contact")
    if max(errors) > 1.0:
        raise ValueError("Palm missed rail")
    write(out, "Motion", motion)
    np.savetxt(out / "expression.csv", expr, fmt="%.6f", delimiter=",")


if __name__ == "__main__":
    main()
