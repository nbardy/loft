"""Replay-controlled ablation on the frozen clean Mini optimizer. Cloud training only."""

import time
from pathlib import Path

import tinker
from inkling_vl_sft_run import build_tinker_vl_renderer

from . import mini
from .conditioning import file_sha, read, require, save
from .hybrid import MIX, Course, collect, update


def course(plan):
    require(
        plan["model"] == mini.MODEL
        and mini.MODEL.endswith(":free")
        and plan["rank"] == 32
        and plan["corrective"] == 10
        and plan["midtrain"] == 593,
        "wrong Mini experiment",
    )
    require(
        plan["runner"] == file_sha(mini.__file__)
        and plan["data"] == file_sha(Path(mini.__file__).with_name("mini_data.py"))
        and plan["manifest"] == file_sha(mini.ROOT / "manifest.json")
        and plan["pilot"] == file_sha(mini.PILOT / "pilot-release/manifest.json"),
        "changed baseline",
    )
    rows = read(mini.ROOT / "manifest.json")["rows"]
    batches, dev = mini.schedule(rows)
    require(len(batches) == 593, "changed schedule")
    renderer, _, _ = build_tinker_vl_renderer(mini.MODEL)
    return Course(renderer, rows), dev


def parent(base):
    plan = read(base / "plan.json")
    require(not (base / "guard.json").exists(), "baseline paused")
    final = read(base / "complete.json")
    seed = read(base / "state-00593.json")
    require(
        seed["step"] == 593
        and seed["path"].endswith("/weights/loft-mini-00593")
        and final == read(base / "state-00603.json")
        and final["step"] == 603
        and final["path"].endswith("/weights/loft-mini-00603")
        and final["path"] != seed["path"],
        "wrong lineage",
    )
    return plan, seed, final


def run(base, out, commit, deadline):
    import cloud_runner as frozen

    plan, seed, baseline = parent(base)
    training, dev = course(plan)
    initial = read(base / "dev-0.json")["loss"]
    require(read(base / "dev-603.json")["loss"] <= 1.15 * initial, "baseline guard")
    recipe = {
        "plan": plan,
        "parent": seed["path"],
        "baseline": baseline["path"],
        "code": [
            file_sha(Path(__file__).with_name(n)) for n in ("hybrid.py", "mini_fork.py")
        ],
    }
    if not (out / "recipe.json").exists():
        save(out / "recipe.json", recipe)
        commit()
    require(
        read(out / "recipe.json") == recipe and not (out / "guard.json").exists(),
        "blocked or changed fork",
    )
    for arm in MIX:
        branch = out / arm
        branch.mkdir(exist_ok=True)
        if (branch / "complete.json").exists():
            continue
        frozen.out = branch
        last = seed
        for k in range(1, 11):
            receipt = branch / f"step-{k:02d}.json"
            if not receipt.exists():
                break
            saved = read(receipt)
            require(
                saved["parent"] == last["path"]
                and saved["step"] == 593 + k
                and saved["arm"] == arm
                and saved["path"].endswith(f"/weights/loft-mini-{arm}-{k}"),
                "fork chain mismatch",
            )
            last = saved
        service = tinker.ServiceClient(display_name="loft-mini-" + arm)
        ok = False
        try:
            client = service.create_training_client_from_state_with_optimizer(
                last["path"], base_model=mini.MODEL
            ).result(timeout=360)
            info = client.get_info()
            model = getattr(info, "model_name", None) or getattr(
                getattr(info, "model_data", None), "model_name", None
            )
            require(model == mini.MODEL, "wrong model tier")
            for step in range(last["step"] - 593, 10):
                require(
                    time.time() + 600 < deadline and not (out / "STOP").exists(),
                    "duration or manual hold",
                )
                batch, actions = training.batch(arm, step)
                draws = collect(client, training.renderer, actions) if actions else []
                metrics = update(client, batch, draws)
                hours = 48 if step == 9 else 6
                # Reserve before saving. Failed/ambiguous remote saves still use the allowance.
                spent = sum(read(p)["hours"] for p in out.glob("storage-*.json"))
                require(spent + hours <= 240, "checkpoint cap")
                save(
                    out / f"storage-{time.time_ns()}.json",
                    {"hours": hours, "arm": arm, "step": step + 1},
                )
                commit()
                state = client.save_state(
                    f"loft-mini-{arm}-{step + 1}",
                    ttl_seconds=3600 * hours,
                    user_metadata={"manifest": plan["manifest"], "arm": arm},
                ).result(timeout=300)
                last = {
                    "path": state.path,
                    "parent": last["path"],
                    "arm": arm,
                    "step": 594 + step,
                    "time": time.time(),
                    "hours": hours,
                    "metrics": metrics,
                    "history": [r["sha"] for r in training.history[step]],
                }
                save(branch / f"step-{step + 1:02d}.json", last)
                commit()
                print(
                    arm,
                    step + 1,
                    "gradient",
                    metrics["grad"],
                    "action lengths",
                    [x["n"] for x in metrics["actions"]],
                    flush=True,
                )
            metrics = mini.perform(client, mini.historical(dev))
            metrics["reflection"] = mini.perform(
                client, next(frozen.corrective("eval", training.renderer))
            )
            frozen.save("dev-603.json", metrics)
            if metrics["loss"] > 1.15 * initial:
                save(out / "guard.json", {"arm": arm, "reason": "dev regression"})
                commit()
                raise ValueError("dev regression")
            frozen.probes(training.renderer, client, 603)
            save(branch / "complete.json", last)
            commit()
            ok = True
        finally:
            service.close("success" if ok else "errored", detail="Mini fork").result(
                timeout=180
            )
    return compare(base, out)


def compare(base, out):
    _, seed, baseline = parent(base)
    recipe = read(out / "recipe.json")
    require(
        recipe["parent"] == seed["path"] and recipe["baseline"] == baseline["path"],
        "unmatched forks",
    )
    results = {}
    keys = None
    for label, folder, step in [
        ("midtrain", base, 593),
        ("baseline", base, 603),
        ("replay", out / "replay", 603),
        ("hybrid", out / "hybrid", 603),
    ]:
        metrics = read(folder / f"dev-{step}.json")
        probes = read(folder / f"generation-{step}.json")
        identities = {
            (p["env"], p["grade"], p["seed"], p["prefix_sha"]) for p in probes
        }
        if keys is None:
            keys = identities
        require(
            len(identities) == len(probes) == 6 and keys == identities,
            "changed probe prompts",
        )
        checkpoint = seed if step == 593 else read(folder / "complete.json")
        results[label] = {
            "path": checkpoint["path"],
            "history_nll": metrics["loss"],
            "corrective_nll": metrics["reflection"]["loss"],
            "first_action": {
                grade: [
                    {
                        "env": p["env"],
                        "tools": p["tools"],
                        "n": p["n"],
                        "stop": p["stop"],
                    }
                    for p in probes
                    if p["grade"] == grade
                ]
                for grade in ("plain", "great")
            },
        }
    return results
