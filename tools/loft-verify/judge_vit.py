import hashlib
import io
import json
import sys
from pathlib import Path

import numpy as np

from judge_improve import load
from judge_panel import credit

out = Path(sys.argv[1])
assets, pairs, edges, folds = load()


def embed():
    import timm
    import torch
    from PIL import Image

    torch.set_num_threads(1)
    model = out / "model.safetensors"
    if (
        hashlib.sha256(model.read_bytes()).hexdigest()
        != "fecf81b492bd13ee7a5297cb74d1d417aac8bf7e1b7d96aed89c4691984587ed"
    ):
        raise ValueError("unexpected ViT weights")
    net = timm.create_model(
        "vit_tiny_patch16_224.augreg_in21k_ft_in1k",
        pretrained=False,
        checkpoint_path=str(model),
    ).eval()
    transform = timm.data.create_transform(
        **timm.data.resolve_model_data_config(net), is_training=False
    )
    vec = {}
    with torch.inference_mode():
        for h, data in assets.items():
            x = transform(Image.open(io.BytesIO(data)).convert("RGB"))[None]
            z = net.forward_head(net.forward_features(x), pre_logits=True)
            vec[h] = torch.nn.functional.normalize(z).numpy()[0]
    np.savez(out / "embeddings.npz", **vec)
    return vec


vec = embed()


def feature(k):
    a, b = pairs[k]
    return np.concatenate(
        [vec[b], np.abs(vec[b] - vec[a]), vec[a] * vec[b] * np.sqrt(len(vec[b]))]
    )


X = np.array([feature(e["winner"]) - feature(e["loser"]) for e in edges])


def train(x):
    return x.T @ np.linalg.solve(x @ x.T + np.eye(len(x)), np.ones(len(x)))


if len(set(folds)) < 3:
    raise ValueError("too few independent references")
pred = np.zeros(len(edges))
for f in set(folds):
    pred[folds == f] = X[folds == f] @ train(X[folds != f])
np.save(out / "head.npy", train(X))
report = {
    "images": len(vec),
    "jobs": len(pairs),
    "edges": len(edges),
    "families": len(set(folds)),
    "accuracy": np.mean(list(map(credit, pred))),
    "predictions": [
        {"winner": e["winner"], "loser": e["loser"], "fold": int(f), "margin": float(v)}
        for e, f, v in zip(edges, folds, pred)
    ],
}
print({k: v for k, v in report.items() if k != "predictions"})
(out / "vit.json").write_text(json.dumps(report, indent=2))
