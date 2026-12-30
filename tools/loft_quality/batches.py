"""Normalized, grouped updates. No API keys, network connection or optimizer created here."""

import random
from collections import defaultdict
from math import isclose

from training.loft.learner import _ids
from training.loft.rollout_train import make_datum, read_examples

from .build import MODEL, WEIGHTS
from .conditioning import (
    END,
    MARK,
    MODES,
    USER_ID,
    encode,
    file_sha,
    read,
    require,
    save,
    sha,
    tokenizer,
)


def groups(folder, phase, mode):
    require(phase in ("train", "eval") and mode in MODES, "invalid partition")
    manifest = read(folder / "manifest.json")
    path = folder / f"{phase}-{mode}.jsonl.gz"
    require(
        manifest["weights"] == WEIGHTS and file_sha(path) == manifest["exports"][path.name]["sha256"],
        "training data or recipe changed",
    )
    families = defaultdict(dict)
    for e in read_examples(path, phase, 65536):
        root, env, kind = e.source.split("/")
        require(root == "quality" and kind in WEIGHTS and kind not in families[env], "unexpected row")
        require(e.model == MODEL and e.api_version == "v2.1" and e.teacher is None, "wrong training target")
        require((env in manifest["dev_candidates"]) == (phase == "eval"), "dev split error")
        families[env][kind] = e
    require(all(set(family) == set(WEIGHTS) for family in families.values()), "incomplete family")
    return families


def batches(folder, mode, projects_per_step, epoch=0):
    """Train only. Each project gets equal mass, including in the final partial batch."""
    require(type(projects_per_step) is int and projects_per_step > 0, "positive batch size required")
    families = groups(folder, "train", mode)
    order = sorted(families)
    random.Random(71 + epoch).shuffle(order)
    for i in range(0, len(order), projects_per_step):
        names = order[i : i + projects_per_step]
        yield names, [datum(families[n][k], w / len(names)) for n in names for k, w in WEIGHTS.items()]


def datum(example, mass):
    data = make_datum(example, mass / len(example.tokens))
    weights = data.loss_fn_inputs["weights"].data
    start = example.prefix.length - 1
    require(
        len(weights) == start + len(example.tokens)
        and not any(weights[:start])
        and isclose(sum(weights), mass, rel_tol=1e-5),
        "prompt loss or weight drift",
    )
    return data


def train_step(client, data, adam, timeout=600):
    """Only for a fresh fork in the existing budgeted runner. Never retry an ambiguous update."""
    result = client.forward_backward(data, loss_fn="cross_entropy").result(timeout=timeout)
    update = client.optim_step(adam).result(timeout=timeout)
    return result, update


def check_family(family, mode):
    fingerprint = []
    for kind, e in sorted(family.items()):
        datum(e, WEIGHTS[kind])
        ids = e.prefix.chunks[0].tokens
        system = tokenizer().decode(ids[2 : ids.index(END)])
        require(
            system.count(MARK) == int(mode != "plain")
            and system.count("Visual attributes: ") == int(mode == "axes"),
            "wrong conditioning",
        )
        images = [c for c in e.prefix.chunks if c.type == "image"]
        expected = {"correction": 2, "revision": 1}.get(kind, 0)
        require(len(images) == expected, "image leakage")
        if not expected:
            require(
                ids.count(USER_ID) == 1 and ids[-1] == END and len(e.prefix.chunks) == 1, "dirty Generate"
            )
        fingerprint.append(
            (kind, sha(encode(e.tokens).encode()), sha(encode(_ids(e.prefix)[ids.index(END) :]).encode()))
        )
    first, second = family["rough"], family["revision"]
    require(
        _ids(second.prefix)[: first.prefix.length + len(first.tokens)]
        == _ids(first.prefix) + list(first.tokens),
        "broken history",
    )
    require(
        first.tokens == family["draft"].tokens and second.tokens == family["correction"].tokens,
        "inconsistent trajectory",
    )
    return fingerprint


def check(folder):
    summary = {}
    train_keys = set()
    for phase in ("train", "eval"):
        baseline = None
        for mode in MODES:
            data = groups(folder, phase, mode)
            fingers = {}
            total = 0
            largest = 0
            for env, family in data.items():
                fingers[env] = check_family(family, mode)
                for e in family.values():
                    if phase == "train":
                        train_keys.update(e.split_keys)
                    else:
                        require(train_keys.isdisjoint(e.split_keys), "dev leakage")
                    size = e.prefix.length + len(e.tokens)
                    total += size
                    largest = max(largest, size)
            require(baseline is None or baseline == fingers, "unmatched arms")
            baseline = fingers
            summary[f"{phase}-{mode}"] = {
                "projects": len(data),
                "rows": len(data) * len(WEIGHTS),
                "positions_including_stop": total,
                "max_context": largest,
            }
            print(phase, mode, summary[f"{phase}-{mode}"], flush=True)
            del data
    # Exercise the provider boundary on actual data, including a partial final batch.
    seen = set()
    for names, data in batches(folder, "quality", 4):
        require(seen.isdisjoint(names), "project repeated in epoch")
        seen.update(names)
        require(
            isclose(sum(sum(d.loss_fn_inputs["weights"].data) for d in data), 1.0, rel_tol=1e-5),
            "incorrect optimizer batch normalization",
        )
    require(len(seen) == summary["train-quality"]["projects"], "missing training project")
    save(folder / "checked.json", summary)
