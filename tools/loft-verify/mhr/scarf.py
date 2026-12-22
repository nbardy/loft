"""Bake a 9 x 21 pinned scarf panel. NeDO supplies proposals, not the dynamics.

Forward math adapted from zhojyu/nedo, nedo/nn/network.py, Apache-2.0.
See stdlib/THIRD_PARTY_LICENSES.md. Our energy, constraints and safeguarded
acceptance are independent of the upstream CUDA simulator.
"""

import argparse
import hashlib
import itertools
import json
import math
from pathlib import Path
from urllib.request import urlopen

import torch
import torch.nn.functional as F

VERSION = "7fdfb8c074c44d8257089f992e37cb431ed58933"
SHA = "2be06733c735120e89ad008b1a79e216290a3026db9b83d5cb6389e06b3c498f"


def checkpoint(folder):
    path = folder / "nedo.pt"
    if not path.exists():
        url = f"https://raw.githubusercontent.com/zhojyu/nedo/{VERSION}/checkpoints/2026-12-05.pt"
        with urlopen(url, timeout=60) as response:
            data = response.read()
        if hashlib.sha256(data).hexdigest() != SHA:
            raise ValueError("NeDO download checksum mismatch")
        path.write_bytes(data)
    if hashlib.sha256(path.read_bytes()).hexdigest() != SHA:
        raise ValueError("Unexpected NeDO checkpoint")
    return torch.load(path, weights_only=True, map_location="cpu")


def export_network(folder, w, graph):
    offsets = [
        0,
        864,
        960,
        10176,
        10272,
        10368,
        10464,
        19680,
        19776,
        19872,
        19968,
        56832,
        57216,
        94080,
        94176,
        94272,
        94368,
        103584,
        103680,
        103968,
        103971,
        113187,
        113283,
        113571,
        113574,
    ]
    params = [v.flatten() for v in w.values()]
    if [b - a for a, b in itertools.pairwise(offsets)] != [p.numel() for p in params]:
        raise ValueError("Weight layout differs from NeDO 96x1")
    torch.cat(params).numpy().astype("<f4").tofile(folder / "cloth-Weights.bin")
    rows = torch.zeros(len(graph), 9)
    for i, row in enumerate(graph):
        indices = row.nonzero().flatten()
        if len(indices) > 8:
            raise ValueError("Panel kernel accepts at most eight neighbors")
        rows[i, 0] = len(indices)
        rows[i, 1 : 1 + len(indices)] = indices
    rows.numpy().astype("<f4").tofile(folder / "cloth-Neighbors.bin")


def proposal(w, graph, free, grad, history, audit):
    """NeDO depth-one inference for one topology. Pins are zero in all features."""
    previous, delta, log_scale = history

    def dense(name, x):
        return F.linear(x, w[name + ".weight"], w[name + ".bias"])

    def norm(name, x):
        return F.layer_norm(x, (96,), w[name + ".weight"], w[name + ".bias"])

    def head(name, x):
        return dense(name + ".2", F.silu(dense(name + ".0", x)))

    rms = grad[free].square().mean().sqrt().clamp_min(torch.finfo(grad.dtype).tiny)
    features = torch.cat([grad / rms, previous / rms, delta / log_scale.exp()], -1)
    features = 10 * torch.tanh(features / 10)
    x = head("input_encoder", features)
    block = "blocks.0."
    x = x + dense(block + "projection", graph @ norm(block + "norm1", x))
    x = x + dense(
        block + "mlp.2", F.gelu(dense(block + "mlp.0", norm(block + "norm2", x)))
    )
    x = norm("output_norm", x)
    direction = torch.tanh(head("direction_head", x))
    control = 2 * torch.tanh(head("scale_head", x.mean(0)) / 2) - 1
    if audit:
        folder, tick = audit
        features.numpy().astype("<f4").tofile(folder / f"cloth-Features{tick}.bin")
        target = F.pad(torch.cat([direction, control[None, :]]), (0, 1), value=1.0)
        target.numpy().astype("<f4").tofile(folder / f"cloth-Reference{tick}.bin")
    scale = (log_scale + control).clamp_min(-20)
    return direction * scale.exp() * free[:, None], scale


def panel():
    v, u = torch.meshgrid(
        torch.linspace(0, 1, 21), torch.linspace(-1, 1, 9), indexing="ij"
    )
    p = torch.stack(
        [
            0.035 + 0.045 * u + 0.026 * v,
            1.43 - 0.272 * v + 0.007 * u,
            0.118 + 0.077 * (1 - torch.exp(-6 * v)) + 0.005 * torch.sin(5 * u),
        ],
        -1,
    )
    ids = torch.arange(189).reshape(21, 9)
    edges = []
    for dy, dx in [(0, 1), (1, 0), (1, 1), (1, -1), (2, 0), (0, 2)]:
        src = ids[: 21 - dy, max(0, -dx) : 9 - max(0, dx)]
        edges.append(torch.stack([src.flatten(), src.flatten() + dy * 9 + dx], 1))
    a, b = torch.cat(edges).T
    graph = torch.zeros(189, 189)
    near = (b - a != 2) & (b - a != 18)
    graph[a[near], b[near]] = 1
    graph = graph + graph.T
    graph /= graph.sum(1, keepdim=True)
    return p.reshape(-1, 3), v.flatten() > 0, a, b, graph


def contact(p):
    # Conservative front surface of the fitted coat in the seated pose, in metres.
    return torch.minimum(0.183 + 0 * p[:, 1], 0.112 + 0.68 * (1.43 - p[:, 1]))


@torch.inference_mode()
def bake(folder, neural):
    rest, free, a, b, graph = panel()
    ck = checkpoint(folder) if neural else None
    if neural:
        export_network(folder, ck["network"], graph)
    step = 1 / 60
    lengths = (rest[a] - rest[b]).norm(dim=1)
    stiffness = torch.where(((b - a) == 2) | ((b - a) == 18), 0.5, 16.0)
    # Diagonal upper estimate of the spring Hessian in the stretched state.
    diag = torch.ones(len(rest))
    for ids in (a, b):
        diag.index_add_(0, ids, stiffness)
    # The optimizer minimizes a soft objective. Finish with a separate local/global
    # projection. With fixed topology the free-vertex matrix factors only once.
    incidence = torch.zeros(len(a), len(rest))
    incidence[torch.arange(len(a)), a] = 1
    incidence[torch.arange(len(a)), b] = -1
    weights = torch.where(stiffness > 1, 110.0, 1.8)
    D = incidence[:, free]
    shift = incidence[:, ~free] @ rest[~free]
    weighted = D.T * weights
    factor = torch.linalg.cholesky(torch.eye(D.shape[1]) + weighted @ D)
    x, velocity = rest.clone(), torch.zeros_like(rest)
    stats = {
        "steps": 0,
        "neural_accepted": 0,
        "learned_lower": 0,
        "accepted_drop": 0.0,
        "classical_drop": 0.0,
        "max_strain": 0.0,
        "max_contact_m": 0.0,
    }
    frames = []
    for tick in range(192):
        t = tick * step
        gust = math.sin(5 * t) + 0.36 * math.sin(11 * t)
        force = torch.tensor([2.3 * gust, -9.81, 1.6 + 1.9 * gust])
        target = x + velocity * step + force * step**2
        last = x
        history = (
            torch.zeros_like(x),
            torch.zeros_like(x),
            torch.full((3,), math.log(1.0e-4)),
        )

        def evaluate(y, target=target):
            direction = y[a] - y[b]
            dist = direction.norm(dim=1).clamp_min(1e-9)
            e = dist - lengths
            grad = y - target
            grad[~free] = 0
            energy = 0.5 * (grad.square().sum() + (stiffness * e.square()).sum())
            tension = (stiffness * e / dist)[:, None] * direction
            grad.index_add_(0, a, tension)
            grad.index_add_(0, b, -tension)
            grad[~free] = 0
            return energy, grad

        def project(y):
            y[:, 2] = torch.maximum(y[:, 2], contact(y))
            y[~free] = rest[~free]
            return y

        for iteration in range(8):
            base, g = evaluate(x)
            plain = project(x - 0.9 * g / diag[:, None])
            conventional = evaluate(plain)[0]
            chosen, loss = (plain, conventional) if conventional < base else (x, base)
            stats["classical_drop"] += max(0.0, float(base - conventional))
            if neural:
                audit = (
                    (folder, tick) if tick in (0, 86, 191) and iteration == 4 else None
                )
                update, scale = proposal(ck["network"], graph, free, g, history, audit)
                learned = project(x + update)
                candidate = evaluate(learned)[0]
                if not torch.isfinite(candidate):
                    raise ArithmeticError("Nonfinite NeDO candidate")
                if candidate < conventional:
                    stats["learned_lower"] += 1
                if candidate < loss:
                    chosen, loss = learned, candidate
                    stats["neural_accepted"] += 1
                else:
                    # Rejected scale proposals must not grow the next search radius.
                    scale = history[2]
                history = (g, chosen - x, scale)
            stats["steps"] += 1
            stats["accepted_drop"] += float(base - loss)
            if loss > base or not torch.equal(chosen[~free], rest[~free]):
                raise ArithmeticError("Scarf acceptance invariant")
            x = chosen
        predicted = x[free]
        x = x.clone()
        for _ in range(12):
            directions = F.normalize(x[a] - x[b], dim=1)
            rhs = predicted + weighted @ (directions * lengths[:, None] - shift)
            x[free] = torch.cholesky_solve(rhs, factor)
            project(x)
        velocity = 0.84 * (x - last) / step
        stats["max_strain"] = max(
            stats["max_strain"],
            float(((x[a] - x[b]).norm(dim=1) / lengths - 1).abs().max()),
        )
        stats["max_contact_m"] = max(
            stats["max_contact_m"], float((contact(x) - x[:, 2]).max())
        )
        if tick % 2:
            frames.append(x)
    pose = torch.stack(frames)
    if (
        stats["max_strain"] > 0.08
        or not torch.isfinite(pose).all()
        or stats["max_contact_m"] > 1e-6
        or (neural and not stats["neural_accepted"])
    ):
        raise ArithmeticError(stats)
    name = "Scarf" if neural else "Classical"
    F.pad(pose * 100, (0, 1)).numpy().astype("<f4").tofile(folder / (name + ".bin"))
    stats["tip_span_cm"] = ((pose[:, -5].amax(0) - pose[:, -5].amin(0)) * 100).tolist()
    print(name, stats)
    return stats


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("folder", type=Path)
    args = parser.parse_args()
    torch.set_num_threads(1)
    args.folder.mkdir(parents=True, exist_ok=True)
    report = {
        name: bake(args.folder, flag)
        for name, flag in [("classical", False), ("hybrid", True)]
    }
    (args.folder / "scarf.json").write_text(json.dumps(report, indent=2))
