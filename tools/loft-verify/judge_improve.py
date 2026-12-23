"""Load hash-verified human Improve votes and isolate connected image families."""

import base64
import gzip
import hashlib
import io
import json
import subprocess as sp
import tarfile
from pathlib import Path

from judge_panel import components

git = ["git", "-C", str(Path.home() / "git/creative")]
root = "320d6f1f94:agent_notes/2026-11-30-sol-judge-screen/"


def read(f):
    return sp.check_output(git + ["show", root + f])


def load():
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

    edges = []
    for g in groups:
        keys = [k for [k] in g["scores"]["low"]]
        for i, j in g["preferred"]:
            a, b = keys[i], keys[j]
            assert pairs[a][0] == pairs[b][0]
            edges.append({"tags": set(pairs[a] + pairs[b]), "winner": a, "loser": b})
    # Hold out whole reference families including any reused candidate images.
    folds = components(edges)
    return assets, pairs, edges, folds
