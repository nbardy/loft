"""One independently resumable segment of Mini midtraining or conditioned replay."""

import fcntl
import json
import math
import os
import random
import time
from pathlib import Path

import numpy as np
import tinker
from tinker_cookbook.renderers import TrainOnWhat

from .conditioning import encode, file_sha, read, require, sha
from .mini_artist import sample
from .mini_data import MODEL, windows

ROOT = Path(os.environ["R"])
PILOT = Path(os.environ["O"])
RANK = 32
JUDGE = (
    "Review this Loft still against the brief and taste. Return JSON with ratings for "
    "overall, brief, geometry, materials, lighting and composition (bad, okay, good or great), "
    "one visible strength and one visible weakness. Use keys ratings, strength, weakness."
)


def datum(prompt, last, active, mass):
    ids = [
        i
        for chunk in prompt.chunks
        for i in (chunk.tokens if chunk.type == "encoded_text" else [0] * chunk.length)
    ]
    weights = np.zeros(len(ids), dtype=np.float32)
    weights[active] = mass / len(active)
    require(
        abs(float(weights.sum()) - mass) < 1e-5 and len(ids) < 65536, "invalid datum"
    )
    return tinker.Datum(
        model_input=prompt,
        loss_fn_inputs={
            "target_tokens": ids[1:] + [last],
            "weights": tinker.TensorData.from_numpy(weights),
        },
    )


def load(row, total):
    raw = (ROOT / "windows" / row["file"]).read_bytes()
    require(sha(raw) == row["sha"], "changed training window")
    prompt, last, active = json.loads(raw)
    require(len(active) == row["k"], "bad training mask")
    return datum(
        tinker.ModelInput.model_validate(prompt), last, active, row["k"] / total
    )


def critic(renderer, card, label, mass):
    # A grade in the judge prompt would leak the answer. Only the artist receives a grade.
    messages = [
        {"role": "system", "content": JUDGE},
        {
            "role": "user",
            "content": [
                {"type": "text", "text": card["taste"] + "\n" + card["brief"]},
                {"type": "image", "image": str(PILOT / "review" / card["image"])},
            ],
        },
        {
            "role": "assistant",
            "content": encode(
                {k: label[k] for k in ("ratings", "strength", "weakness")}
            ),
        },
    ]
    inp, w = renderer.build_supervised_example(
        messages, train_on_what=TrainOnWhat.ALL_ASSISTANT_MESSAGES, effort=0.0
    )
    ((prompt, y, active),) = windows(inp, w.tolist())
    require(
        sum(c.type == "image" for c in prompt.chunks) == 1 and len(active) < 1024,
        "critic example",
    )
    return datum(prompt, y[-1], active, mass)


def reflections(phase):
    from inkling_vl_sft_run import build_tinker_vl_renderer

    from .batches import datum as artist
    from .batches import groups
    from .build import WEIGHTS
    from .prepare import candidates, evidence

    renderer, _, _ = build_tinker_vl_renderer(MODEL)
    families = groups(PILOT / "pilot-release", phase, "quality")
    require(
        file_sha(PILOT / "pilot.jsonl")
        == read(PILOT / "pilot-release/manifest.json")["review_sha256"],
        "reviews changed",
    )

    def by_id(path):
        with path.open() as f:
            return {r["image_id"]: r for r in map(json.loads, f)}

    cards = by_id(PILOT / "review/requests.jsonl")
    labels = by_id(PILOT / "pilot.jsonl")
    pairs = read(PILOT / "review/pairs.private.json")
    for row in candidates(Path(os.environ["T"])):
        env = row["source_group"]
        if env in families:
            for key, stage in zip(pairs[env], ("draft", "revised"), strict=True):
                ident, path = evidence(row, stage)
                require(
                    ident == key
                    and cards[key]["brief"] == row["prompt"]
                    and cards[key]["taste"] == row["taste"]
                    and file_sha(path)
                    == file_sha(PILOT / "review" / cards[key]["image"]),
                    "card mismatch",
                )
    order = sorted(families)
    random.Random(71).shuffle(order)
    for i in range(0, len(order), 3):
        batch = []
        for env in order[i : i + 3]:
            for kind, weight in WEIGHTS.items():
                batch.append((kind, artist(families[env][kind], 0.90 * weight / 3)))
            for stage, key in zip(
                ("judge_draft", "judge_revised"), pairs[env], strict=True
            ):
                batch.append(
                    (stage, critic(renderer, cards[key], labels[key], 0.05 / 3))
                )
        require(len(batch) == 21, "incomplete update")
        yield batch


def schedule(rows):
    rng = random.Random(71230)
    train = [r for r in rows if r["split"] == "train"]
    dev = [r for r in rows if r["split"] == "dev"]
    rng.shuffle(train)
    # Preserve the progression from general traces through visual and recent Loft examples.
    train.sort(
        key=lambda r: (
            0 if r["source"] == "v2" else 1 if r["source"].startswith("pass2") else 2
        )
    )
    batches, block, n = [], [], 0
    for row in train:
        if n + row["n"] > 262144 or len(block) >= 96:
            batches.append(block)
            block, n = [], 0
        block.append(row)
        n += row["n"]
    batches.append(block)
    panel = []
    for role in sorted({r["source"] for r in dev}):
        cases = [r for r in dev if r["source"] == role]
        panel.extend(sorted(cases, key=lambda r: abs(r["n"] - 10000))[:2])
    return batches, panel


def historical(batch):
    total = sum(x["k"] for x in batch)
    return [(x["source"], load(x, total)) for x in batch]


def perform(client, batch, lr=None):
    records = []
    require(
        abs(sum(sum(d.loss_fn_inputs["weights"].data) for _, d in batch) - 1) < 1e-5,
        "batch mass",
    )
    calls = []
    for role, d in batch:
        if (
            not calls
            or sum(x.model_input.length for _, x in calls[-1]) + d.model_input.length
            > 131072
        ):
            calls.append([])
        calls[-1].append((role, d))
    for part in calls:
        method = client.forward if lr is None else client.forward_backward
        r = method([x for _, x in part], loss_fn="cross_entropy").result(timeout=220)
        for (role, d), result in zip(part, r.loss_fn_outputs, strict=True):
            w = np.array(d.loss_fn_inputs["weights"].data)
            lp = np.array(result["logprobs"].data)
            keep = w > 0
            require(len(lp) == len(w) and np.isfinite(lp[keep]).all(), "bad logprobs")
            records.append(
                {
                    "role": role,
                    "n": len(lp),
                    "k": int(keep.sum()),
                    "nll": float(-lp[keep].mean()),
                    "mass": float(w.sum()),
                }
            )
    metrics = {
        "rows": records,
        "loss": sum(x["nll"] * x["mass"] for x in records),
        "time": time.time(),
    }
    if lr is not None:
        opt = client.optim_step(
            tinker.AdamParams(
                learning_rate=lr, beta1=0.9, beta2=0.95, eps=1e-8, grad_clip_norm=1.0
            )
        ).result(timeout=100)
        metrics.update(grad=float(opt.metrics["unclipped_grad_l2:mean"]), lr=lr)
        require(0 < metrics["grad"] < 50, "abnormal gradient")
    return metrics


def train():
    from funds import save, session

    start = time.monotonic()
    run = ROOT / "run"
    run.mkdir(exist_ok=True)
    manifest = read(ROOT / "manifest.json")
    require(manifest["model"] == MODEL and MODEL.endswith(":free"), "free model only")
    batches, dev = schedule(manifest["rows"])
    end = len(batches)
    plan = {
        "model": MODEL,
        "rank": RANK,
        "midtrain": end,
        "corrective": 10,
        "manifest": file_sha(ROOT / "manifest.json"),
        "pilot": file_sha(PILOT / "pilot-release/manifest.json"),
        "runner": file_sha(__file__),
        "data": file_sha(Path(__file__).with_name("mini_data.py")),
    }
    if not (run / "plan.json").exists():
        save(run / "plan.json", plan)
    require(read(run / "plan.json") == plan, "schedule changed")
    budget = read(ROOT / "reservation.json")
    require(
        budget["cap"] <= 12 and budget["model"] == MODEL and budget["ceiling"] <= 2700,
        "budget",
    )
    checkpoints = sorted(run.glob("state-*.json"))
    state = read(checkpoints[-1]) if checkpoints else None
    step = state["step"] if state else 0
    total = end + 10
    if (
        (ROOT / "STOP").exists()
        or (run / "guard.json").exists()
        or (run / "complete.json").exists()
    ):
        return
    job = run / f"from-{step}-{time.time_ns()}"
    job.mkdir()
    print("start", step, "of", total, "midtrain", end)

    def persist(c, i):
        # 112 GB upper storage allowance per rank-32 state, including optimizer moments.
        hours = 72 if i in (end, total) else 3
        spent = sum(read(p)["hours"] for p in run.glob("hold-*.json"))
        require(
            (spent + hours) * 112 * 0.1 / (28 * 24) < budget["cap"],
            "checkpoint lifetime cap",
        )
        save(run / f"hold-{time.time_ns()}.json", {"hours": hours, "step": i})
        path = (
            c.save_state(
                f"loft-mini-{i:05}",
                ttl_seconds=3600 * hours,
                user_metadata={"step": str(i), "manifest": plan["manifest"]},
            )
            .result(timeout=150)
            .path
        )
        save(
            run / f"state-{i:05}.json",
            {
                "step": i,
                "path": path,
                "hours": hours,
                "job": job.name,
                "time": time.time(),
            },
        )
        print("saved", i, path)
        if i == 1:
            info = (
                tinker.RestClient()
                .list_checkpoints(path.split("/weights/")[0][9:])
                .result(timeout=60)
            )
            ck = next(
                x.model_dump(mode="json")
                for x in info.checkpoints
                if x.tinker_path == path
            )
            save(run / "verified-first.json", ck)
            require(
                ck["base_model"] == MODEL
                and not ck["public"]
                and ck["expires_at"]
                and ck["size_bytes"] <= 112e9,
                "unexpected storage or training tier",
            )

    def evaluate(c, i):
        result = perform(c, historical(dev))
        if i >= end:
            result["reflection"] = perform(c, next(reflections("eval")))
        save(run / f"dev-{i}.json", result)
        print("dev", i, result["loss"])
        if i and result["loss"] > read(run / "dev-0.json")["loss"] * 1.15:
            save(
                run / "guard.json",
                {"step": i, "reason": "dev loss > 115% of fresh Mini"},
            )

    with session("mini-conditioned", job) as svc:
        if state:
            c = svc.create_training_client_from_state_with_optimizer(
                state["path"], base_model=MODEL
            ).result(timeout=200)
        else:
            c = svc.create_lora_training_client(
                base_model=MODEL, rank=RANK, seed=71230
            ).result(timeout=200)
        print("model", c.model_id)
        if step in (0, end, total) and not (run / f"dev-{step}.json").exists():
            evaluate(c, step)
        if step in (end, total) and not (run / "guard.json").exists():
            sample(c, Path(os.environ["T"]), PILOT, run / f"generation-{step}")
            if step == total:
                save(run / "complete.json", state)
            if step == total:
                return
        corrective = None
        while (
            step < total
            and not (ROOT / "STOP").exists()
            and not (run / "guard.json").exists()
        ):
            if time.monotonic() - start > 335:
                break
            if step < end:
                batch = historical(batches[step])
                lr = (
                    8e-5
                    * min((step + 1) / 12, 1)
                    * (0.25 + 0.75 * (1 + math.cos(math.pi * step / end)) / 2)
                )
            else:
                if corrective is None:
                    corrective = iter(reflections("train"))
                    for _ in range(step - end):
                        next(corrective)
                batch = next(corrective)
                lr = 2e-5
            result = perform(c, batch, lr)
            step += 1
            save(job / f"update-{step:05}.json", result)
            print(
                "update",
                step,
                "loss",
                round(result["loss"], 5),
                "grad",
                round(result["grad"], 5),
                "lr",
                lr,
            )
            if (
                step in (1, end, total)
                or step % 32 == 0
                or time.monotonic() - start > 310
                or (ROOT / "STOP").exists()
            ):
                persist(c, step)
                if step in (end, total):
                    return
                if step % 128 == 0:
                    evaluate(c, step)
                if time.monotonic() - start > 310:
                    break
        if step and not (run / f"state-{step:05}.json").exists():
            persist(c, step)


if __name__ == "__main__":
    with (ROOT / ".lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        train()
