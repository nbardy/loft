"""DINOv2-S/14 frozen MLX encoder and one human-only Bradley–Terry head."""

import argparse
import hashlib
import io
import json
from pathlib import Path

import mlx.core as mx
import numpy as np
from mlx import nn
from PIL import Image

from judge_improve import load
from judge_panel import credit


def positions(pos):
    # Bicubic with half-pixel centers and cubic coefficient -0.75, as in
    # interpolate(..., size=(16,16), mode="bicubic", align_corners=False).
    raw = np.arange(-1, 38)
    x = np.abs((np.arange(16)[:, None] + 0.5) * 37 / 16 - 0.5 - raw)
    a = -0.75
    filt = np.where(
        x < 1,
        (a + 2) * x**3 - (a + 3) * x**2 + 1,
        np.where(x < 2, a * (x**3 - 5 * x**2 + 8 * x - 4), 0),
    )
    weights = filt @ np.eye(37)[raw.clip(0, 36)]
    grid = np.asarray(pos[:, 1:]).reshape(37, 37, 384)
    resized = np.einsum("ia,jb,abc->ijc", weights, weights, grid, optimize=True)
    return mx.concatenate(
        [pos[:, :1], mx.array(resized.astype("float32").reshape(1, 256, 384))], axis=1
    )


def encoder(model):
    if (
        hashlib.sha256(model.read_bytes()).hexdigest()
        != "ae1e99fcefd534ed978cdeb8326f08030c96e28b7a81ffcbc98a857c84d14be1"
    ):
        raise ValueError("expected facebook/dinov2-small checkpoint")
    w = mx.load(str(model))
    pos = positions(w["embeddings.position_embeddings"])

    def linear(x, key):
        return x @ w[key + ".weight"].T + w[key + ".bias"]

    def norm(x, key):
        return mx.fast.layer_norm(x, w[key + ".weight"], w[key + ".bias"], 1e-6)

    def encode(data):
        im = Image.open(io.BytesIO(data)).convert("RGB")
        width, height = im.size
        im = im.resize(
            (256 * width // min(im.size), 256 * height // min(im.size)),
            Image.Resampling.BICUBIC,
        )
        x, y = (im.width - 224) // 2, (im.height - 224) // 2
        px = (
            mx.array(np.asarray(im.crop((x, y, x + 224, y + 224))), dtype=mx.float32)
            / 255
        )
        return np.array(forward(px))

    @mx.compile
    def forward(px):
        px = (px - mx.array([0.485, 0.456, 0.406])) / mx.array([0.229, 0.224, 0.225])
        p = "embeddings.patch_embeddings.projection"
        patches = (
            mx.conv2d(px[None], w[p + ".weight"].transpose(0, 2, 3, 1), stride=14)
            + w[p + ".bias"]
        )
        h = (
            mx.concatenate(
                [w["embeddings.cls_token"], patches.reshape(1, 256, 384)], axis=1
            )
            + pos
        )
        for i in range(12):
            k = f"encoder.layer.{i}."
            z = norm(h, k + "norm1")
            q, key, v = [
                linear(z, k + "attention.attention." + name)
                .reshape(1, 257, 6, 64)
                .transpose(0, 2, 1, 3)
                for name in ("query", "key", "value")
            ]
            att = (
                mx.fast.scaled_dot_product_attention(q, key, v, scale=0.125)
                .transpose(0, 2, 1, 3)
                .reshape(1, 257, 384)
            )
            h = (
                h
                + linear(att, k + "attention.output.dense")
                * w[k + "layer_scale1.lambda1"]
            )
            ff = nn.gelu(linear(norm(h, k + "norm2"), k + "mlp.fc1"))
            h = h + linear(ff, k + "mlp.fc2") * w[k + "layer_scale2.lambda1"]
        cls = norm(h[:, :1], "layernorm").reshape(384)
        return cls / mx.linalg.norm(cls)

    return encode


def fit(X, folds):
    # Independent heads in parallel, with the last row trained on every vote.
    # Zero intercept since a shared bias cancels between candidates.
    ids = np.unique(folds)
    if len(ids) < 3:
        raise ValueError("insufficient reference families")
    mask = np.vstack([ids[:, None] != folds, np.ones(len(X), bool)])
    m = mx.array(mask.astype("float32"))
    d = mx.array(X)
    w = mx.zeros((len(mask), 384))
    step = 1 / (1 + 0.25 * float((X**2).sum()))

    @mx.compile
    def update(w, d, m):
        grad = w - (mx.sigmoid(-(w @ d.T)) * m) @ d
        return w - step * grad

    for i in range(300):
        w = update(w, d, m)
        if i % 25 == 0:
            mx.eval(w)
    weights = np.array(w)
    residual = weights - (mask / (1 + np.exp(weights @ X.T))) @ X
    if not np.isfinite(weights).all() or np.max(abs(residual)) > 1e-4:
        raise ValueError("head did not converge")
    return (X * weights[np.searchsorted(ids, folds)]).sum(1), weights[-1]


def extract(out):
    assets, pairs, edges, folds = load()
    print(len(edges), "votes across", len(set(folds)), "families", flush=True)
    encode = encoder(out / "model.safetensors")
    vec = {k: encode(assets[k]) for k in sorted({b for a, b in pairs.values()})}
    if any(
        x.shape != (384,) or not np.isclose(np.linalg.norm(x), 1.0, atol=1e-5)
        for x in vec.values()
    ):
        raise ValueError("invalid CLS features")
    np.savez(out / "cls.npz", **vec)
    votes = [
        {
            "winner": e["winner"],
            "loser": e["loser"],
            "a": pairs[e["winner"]][1],
            "b": pairs[e["loser"]][1],
            "fold": int(f),
        }
        for e, f in zip(edges, folds, strict=True)
    ]
    (out / "votes.json").write_text(json.dumps(votes, indent=2))
    print(len(vec), "frozen DINOv2 features")


def train(out):
    edges = json.loads((out / "votes.json").read_text())
    folds = np.array([r["fold"] for r in edges])
    with np.load(out / "cls.npz") as vec:
        n = len(vec)
        X = np.stack([vec[r["a"]] - vec[r["b"]] for r in edges])
    pred, head = fit(X, folds)
    mx.save_safetensors(str(out / "head.safetensors"), {"weight": mx.array(head[None])})
    # Test the saved inference path on the same normalized vectors, separately
    # from the held-out margins used to measure generalization.
    saved = mx.load(str(out / "head.safetensors"))["weight"]
    x = mx.array(X)
    forward = np.array(pair_probability(x, mx.zeros_like(x), saved)).reshape(-1)
    reverse = np.array(pair_probability(mx.zeros_like(x), x, saved)).reshape(-1)
    if not np.allclose(forward + reverse, 1.0, atol=1e-6) or not np.allclose(
        forward, 1 / (1 + np.exp(-(X @ head))), atol=1e-6
    ):
        raise ValueError("Saved inference disagrees with the linear classifier")
    hits = np.array(list(map(credit, pred)))
    probabilities = 1 / (1 + np.exp(-pred.astype(float)))
    stats = {
        "brier": float(np.mean((1 - probabilities) ** 2)),
        "votes": len(edges),
        "renders": n,
        "families": len(set(folds)),
        "agreement": hits.mean(),
        "family_mean": np.mean([hits[folds == f].mean() for f in set(folds)]),
        "log_loss": float(np.logaddexp(0, -pred).mean()),
    }
    print(stats)
    stats["predictions"] = [
        {
            "winner": e["winner"],
            "loser": e["loser"],
            "fold": int(f),
            "margin": float(v),
            "p_winner": float(p),
        }
        for e, f, v, p in zip(edges, folds, pred, probabilities, strict=True)
    ]
    (out / "dino.json").write_text(json.dumps(stats, indent=2))


@mx.compile
def pair_probability(a, b, w):
    return mx.sigmoid((a - b) @ w.T)


def predict(out, paths):
    encode = encoder(out / "model.safetensors")
    w = mx.load(str(out / "head.safetensors"))["weight"]
    a, b = [mx.array(encode(path.read_bytes())) for path in paths]
    prob = pair_probability(a, b, w).item()
    print(json.dumps({"p_a": prob, "p_b": 1 - prob}))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", choices=["extract", "train", "compare"])
    parser.add_argument("out", type=Path)
    parser.add_argument("images", nargs="*", type=Path)
    args = parser.parse_args()
    if len(args.images) != (2 if args.stage == "compare" else 0):
        parser.error("compare requires two image files, other stages take none")
    if args.stage == "compare":
        predict(args.out, args.images)
    else:
        {"extract": extract, "train": train}[args.stage](args.out)
