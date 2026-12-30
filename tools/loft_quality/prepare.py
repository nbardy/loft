"""Select disjoint verified projects. Reviewers get the brief and one image without its rank."""

import gzip
import os
import random
import shutil
from dataclasses import asdict
from pathlib import Path

from .conditioning import (
    Profile,
    Review,
    encode,
    file_sha,
    loads,
    read,
    require,
    save,
    sha,
)

BANKS = ("bank", "authored01", "authored02", "authored03")


def candidates(trial):
    plan = read(trial / "schedule.json")
    allowed = {x["env"] for x in plan["ids"] if x["split"] == "train"}
    excluded = {x["env"] for x in plan["ids"] if x["split"] != "train"}
    protected = set(read(trial / "eval/confirmation.json")["ids"]) | excluded
    audit = read(trial / "teachers/audit.json")
    require(not any(audit["collisions"].values()), "teacher audit found overlapping data")
    schedules = read(trial / "selection-lock.json")["hashes"]
    for name in ("schedule.json", "extended/schedule.json", "eval/confirmation.json"):
        require(file_sha(trial / name) == schedules[name], "changed schedule " + name)
    protected_prompts = set()
    for name in ("Finals", "Holdout"):
        spec = read(trial / "comparisons" / name / "matched.json")["arms"][0]
        for panel in spec.split("=")[1].split("+"):
            for slot in read(trial / "panels" / panel / "manifest.json")["slots"]:
                protected.add(slot["env"])
                protected_prompts.add(" ".join(slot["prompt"].casefold().split()))
    seen = set()
    for name in BANKS:
        path = trial / "teachers" / (name + ".jsonl.gz")
        wanted = (
            plan["bank_sha"]
            if name == "bank"
            else read(trial / "extended/schedule.json")["origin_sha"][path.name]
        )
        require(file_sha(path) == wanted == audit["sets"][name]["sha256"], "changed bank " + name)
        with gzip.open(path) as f:
            for line in f:
                r = loads(line)
                env = r["source_group"]
                if name == "bank" and env in excluded:
                    continue
                require(name != "bank" or env in allowed, "unknown initial example")
                require(
                    env not in protected and env not in seen and r["phase"] == "train",
                    "split collision " + env,
                )
                require(" ".join(r["prompt"].casefold().split()) not in protected_prompts, "prompt leakage")
                require(r["loft"]["api_version"] == "v2.1", "wrong version")
                require(r["before_files"] != r["after_files"], "unchanged project")
                seen.add(env)
                yield r


def evidence(row, stage):
    files = row[{"draft": "before_files", "revised": "after_files"}[stage]]
    p = row["provenance"]
    image = Path(row[stage + "_path"])
    h = file_sha(image)
    require(h == p[stage + "_sha256"], "changed frame")
    receipt = read(p[{"draft": "draft_render", "revised": "render"}[stage]])
    require(
        receipt["source_commit"] == row["loft"]["source_commit"]
        and receipt["stdlib_tree"] == row["loft"]["stdlib_tree"],
        "wrong Loft version",
    )
    if "frames" in receipt:
        require(receipt["source_sha256"] == sha(files["scene.loft"].encode()), "entry differs from render")
        frame = receipt["frames"]["subject"][0]
    else:
        require(
            receipt["files"] == {k: sha(v.encode()) for k, v in files.items()}, "project differs from render"
        )
        frame = receipt["images"][0]
    require(frame["sha256"] == h and receipt["times"][0] == 0, "wrong review frame")
    ident = sha(encode([row["prompt"], row["taste"], h, sha(encode(files).encode())]).encode())
    return ident, image


def prepare(trial, dest):
    os.umask(0o077)
    dest.mkdir(parents=True, exist_ok=False)
    (dest / "frames").mkdir()
    cards = {}
    pairs = {}
    for row in candidates(trial):
        ids = []
        for stage in ("draft", "revised"):
            key, image = evidence(row, stage)
            require(key not in cards, "duplicate review card")
            filename = "frames/" + key + image.suffix
            shutil.copyfile(image, dest / filename)
            cards[key] = {"image_id": key, "brief": row["prompt"], "taste": row["taste"], "image": filename}
            ids.append(key)
        pairs[row["source_group"]] = ids
    keys = sorted(cards)
    random.Random(71).shuffle(keys)
    with (dest / "requests.jsonl").open("x") as out:
        for k in keys:
            out.write(encode(cards[k]) + "\n")
    save(dest / "pairs.private.json", pairs)
    save(
        dest / "response-example.json",
        {
            "image_id": "replace with image_id",
            "ratings": asdict(Profile.uniform("okay")),
            "reviewer": "actual reviewer name",
            "strength": "One observable strength",
            "weakness": "One observable limitation",
        },
    )
    print(len(pairs), "training pairs,", len(keys), "review cards")


def approved(path, keys):
    reviews = {}
    for line in path.read_text().splitlines():
        r = Review.parse(loads(line))
        require(r.image_id not in reviews, "duplicate review")
        reviews[r.image_id] = r
    require(set(reviews) == set(keys), "missing or foreign review")
    return reviews
