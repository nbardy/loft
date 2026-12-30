"""Prepare a three-update, conditioned artist pilot for the pinned Linux Loft worker."""

import argparse
import asyncio
import gzip
import json
from pathlib import Path

from training.loft import config, learner
from training.loft.tinker import ceiling

from .conditioning import MARK, read, require
from .mini_artist import ConditionedArtist
from .mini_data import MODEL


def spec(template, midtrain, corrected, replay, directory):
    require(
        midtrain != corrected
        and all(
            p.startswith("tinker://") and "/weights/loft-mini-" in p
            for p in (midtrain, corrected)
        ),
        "expected two clean Mini checkpoints",
    )
    cfg = read(template)
    cfg["model"].update(name=MODEL, rank=32)
    cfg.update(
        init_weights=corrected,
        rounds=3,
        check_rounds=[0, 1, 2],
        output=str(directory),
        budget_usd=8.0,
        max_seconds=6600,
    )
    cfg["curriculum"].update(
        groups=6,
        kinds={"generate": 0.5, "improve": 0.5},
        learning_rate=[[0.0, 4e-5], [1.0, 4e-5]],
    )
    cfg["mixed"].update(controls={"parent": midtrain}, replay=str(replay), eval_every=0)
    # Ledger accepts only positive rates. A conservative floor keeps its free token counters active.
    cfg["prices"].update(input=1e-12, output=1e-12, train=1e-12, judge=0.025)
    cfg["judge_ensemble"] = [j for j in cfg["judge_ensemble"] if j["model"] != MODEL]
    total = sum(j["weight"] for j in cfg["judge_ensemble"])
    require(len(cfg["judge_ensemble"]) == 2, "unexpected external judges")
    for j in cfg["judge_ensemble"]:
        j["weight"] /= total
    ids = list(dict.fromkeys(g["task"]["environment"] for g in cfg["eval_groups"]))[:4]
    cfg["eval_groups"] = [
        g for g in cfg["eval_groups"] if g["task"]["environment"] in ids
    ]
    require(len(cfg["eval_groups"]) == 8, "expected four paired environments")
    return cfg


class ExpiringClient:
    def __init__(self, client):
        self.client = client

    def __getattr__(self, name):
        return getattr(self.client, name)

    def save_state(self, name, **kwargs):
        return self.client.save_state(name, ttl_seconds=86400, **kwargs)


class Pilot(ConditionedArtist):
    async def update(self, groups, learning_rate, *, snapshot=None):
        if not isinstance(self.client, ExpiringClient):
            self.client = ExpiringClient(self.client)
        return await super().update(groups, learning_rate, snapshot=snapshot)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("bundle", type=Path)
    parser.add_argument("--execute", action="store_true")
    a = parser.parse_args()
    folder = a.bundle.resolve()
    p = read(folder / "plan.json")
    require(
        p["model"] == MODEL and p["rank"] == 32 and p["corrective"] == 10,
        "wrong Mini lineage",
    )
    mid = read(folder / (f"state-{p['midtrain']:05d}.json"))
    last = read(folder / "complete.json")
    require(
        last["step"] == p["midtrain"] + 10 and mid["step"] == p["midtrain"],
        "incomplete training",
    )
    out = Path("/workspace/transfer/mini-conditioned")
    replay = folder / "replay-mini.jsonl.gz"
    with (
        gzip.open("configs/loft/mixed/train-replay.jsonl.gz", "rt") as src,
        gzip.open(replay, "wt") as dst,
    ):
        # Frozen H200k token IDs are shared, these targets are plain historical source.
        for row in map(json.loads, src):
            require(
                row["model"] == "thinkingmachines/Inkling-2-Small"
                and row["role"] == "replay",
                "unexpected replay origin",
            )
            row["model"] = MODEL
            dst.write(json.dumps(row) + "\n")
    path = folder / "mini.jsonc"
    path.write_text(
        json.dumps(spec("trial/panel.jsonc", mid["path"], last["path"], replay, out))
    )
    cfg = config.load_config(path)
    adapter = Pilot(cfg)
    groups = [g for i in range(cfg.rounds) for g in learner.plan(cfg, i)[1]]
    evals = learner.fixed(cfg.eval_groups, cfg.seed)
    require(
        not {g.task.environment.id for g in groups}
        & {g.task.environment.id for g in evals},
        "training crossed evaluation",
    )
    for g in [*groups, *evals]:
        require(
            adapter.messages(g)[0]["content"].endswith(MARK + "great"), "missing grade"
        )
    cap = ceiling(
        cfg,
        len(groups),
        len(groups),
        max(adapter.prefix(g).length for g in [*groups, *evals]),
    )
    require(
        cap <= cfg.budget_usd and cfg.loss == "cispo" and cfg.advantage == "gdpo",
        "online cap or loss",
    )
    print(
        "preflight",
        len(groups),
        "groups",
        len(evals),
        "eval groups",
        cap,
        "USD",
        flush=True,
    )
    if a.execute:
        require(
            not out.exists()
            and read(folder / "online-hold.json")["usd"] >= cfg.budget_usd + 1.25,
            "missing reserve or previous launch",
        )
        out.mkdir(parents=True)
        print(asyncio.run(learner.train(cfg, adapter)))


if __name__ == "__main__":
    main()
