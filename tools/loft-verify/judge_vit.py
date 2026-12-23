import base64
import gzip
import hashlib
import io
import json
import subprocess as sp
import tarfile
from pathlib import Path

git = ["git", "-C", str(Path.home() / "git/creative")]
root = "320d6f1f94:agent_notes/2026-11-30-sol-judge-screen/"


def read(f):
    return sp.check_output(git + ["show", root + f])


groups = [
    p for p in json.loads(read("panels.json")) if p["context"]["kind"] == "Improve"
]
want = {k for p in groups for [k] in p["scores"]["low"]}
lookup = {
    u["request_sha256"]: u["job"]
    for u in json.loads(read("usage.json"))
    if u["job"] in want
}
images = {}
for f in (
    sp.check_output(git + ["ls-tree", "--name-only", root + "raw"])
    .decode()
    .splitlines()
):
    if not f.endswith(".zst"):
        continue
    tar = sp.check_output(["zstd", "-dc"], input=read("raw/" + f))
    with tarfile.open(fileobj=io.BytesIO(tar)) as t:
        for m in t:
            if ".request." not in m.name:
                continue
            data = t.extractfile(m).read()
            if m.name.endswith(".gz"):
                data = gzip.decompress(data)
            k = lookup.get(hashlib.sha256(data).hexdigest())
            if k:
                images[k] = [
                    base64.b64decode(x["image_url"]["url"].split(",")[1])
                    for x in json.loads(data)["messages"][1]["content"]
                    if x["type"] == "image_url"
                ]
import sys

import numpy as np

from judge_panel import components, credit

out = Path(sys.argv[1])
jobs = json.loads(read("jobs.json"))
assets = {}
pairs = {}
for k in sorted(want):
    j = jobs[k]
    a, b = [r["file_sha256"] for r in [j["reference"], *j["sides"]["A"]["media"]]]
    pairs[k] = (a, b)
    for digest, data in zip((a, b), images[k], strict=True):
        if hashlib.sha256(data).hexdigest() != digest:
            raise ValueError(k)
        assets[digest] = data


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


edges = []
for g in groups:
    keys = [k for [k] in g["scores"]["low"]]
    for i, j in g["preferred"]:
        a, b = keys[i], keys[j]
        assert pairs[a][0] == pairs[b][0]
        edges.append({"tags": set(pairs[a] + pairs[b]), "winner": a, "loser": b})
# Hold out whole reference families including any reused candidate images.
folds = components(edges)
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
    "jobs": len(want),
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
