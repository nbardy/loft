"""Bounded Modal driver for the two independent forks. No sampler or optimizer on the Mac."""

import json
import os
import sys
import time
from pathlib import Path

import modal

app = modal.App("loft-mini-hybrid")
base = modal.Volume.from_name("loft-mini-01-receipts")
artifacts = modal.Volume.from_name("loft-mini-01-hybrid", create_if_missing=True)
if modal.is_local():
    root = Path(os.environ["R"]).resolve()
    cloud = root / "cloud"
    backup = root / "backup"
    here = Path(__file__).resolve().parent
    sys.path[:0] = [str(cloud), str(cloud / "src")]
    from image_spec import build
    from inkling_vl_sft_run import load_tinker_env

    image = (
        build()
        .add_local_python_source("image_spec")
        .add_local_dir(cloud / "src", "/code")
        .add_local_file(here / "hybrid.py", "/fork/hybrid.py")
        .add_local_file(here / "mini_fork.py", "/fork/mini_fork.py")
        .add_local_file(backup / "training.tar.zst.age", "/training.age")
        .add_local_file(backup / "training.sha256", "/training.sha256")
    )
    secret = modal.Secret.from_dict(
        {
            "TINKER_API_KEY": load_tinker_env(),
            "JOB_READ_KEY": (
                Path.home() / ".cache/loft-mini-driver/transport-01"
            ).read_text(),
        }
    )
else:
    image = modal.Image.debian_slim(python_version="3.12")
    secret = modal.Secret.from_dict(
        {k: os.environ[k] for k in ("TINKER_API_KEY", "JOB_READ_KEY")}
    )


@app.function(
    image=image,
    volumes={"/base": base, "/results": artifacts},
    secrets=[secret],
    cpu=(0.5, 1.0),
    memory=(2048, 4096),
    timeout=10800,
    max_containers=1,
    min_containers=0,
    retries=0,
    scaledown_window=10,
    env={
        "OPENBLAS_NUM_THREADS": "1",
        "OMP_NUM_THREADS": "1",
        "MKL_NUM_THREADS": "1",
        "TOKENIZERS_PARALLELISM": "false",
    },
)
def train(deadline):
    import hashlib
    import subprocess
    import tempfile

    if deadline and (
        time.time() + 600 >= deadline or not Path("/base/complete.json").exists()
    ):
        raise ValueError("missing baseline or expired hold")
    with open("/training.age", "rb") as f:
        if (
            hashlib.file_digest(f, "sha256").hexdigest()
            != Path("/training.sha256").read_text().strip()
        ):
            raise ValueError("changed training archive")
    Path("/work").mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir="/dev/shm") as tmp:
        key = Path(tmp) / "identity"
        key.write_text(os.environ.pop("JOB_READ_KEY"))
        key.chmod(0o600)
        subprocess.run(
            [
                "bash",
                "-o",
                "pipefail",
                "-c",
                'age -d -i "$1" /training.age | zstd -qd | tar -xf - -C /work',
                "decrypt",
                str(key),
            ],
            env={"PATH": os.environ["PATH"]},
            check=True,
        )
    os.environ.update(R="/work/mini-conditioned-01", O="/work/quality-replay-01")
    sys.path.insert(0, "/code")
    import loft_quality

    loft_quality.__path__.insert(0, "/fork")
    from loft_quality.mini_fork import course, run

    if not deadline:
        os.environ.pop("TINKER_API_KEY", None)
        from collections import Counter

        from loft_quality.hybrid import MIX

        trainer, _ = course(json.loads(Path("/base/plan.json").read_text()))
        evidence = Counter()
        lengths = []
        for step in range(10):
            for arm in MIX:
                _rows, actions = trainer.batch(arm, step)
                for a in actions:
                    evidence[a.evidence] += 1
                    lengths.append(a.limit)
        return {
            "training": False,
            "projects": len(trainer.order),
            "evidence": dict(evidence),
            "actions": len(lengths),
            "min_action_limit": min(lengths),
        }

    report = run(Path("/base"), Path("/results"), artifacts.commit, deadline)
    Path("/results/comparison.json").write_text(
        json.dumps(report, allow_nan=False, indent=2)
    )
    artifacts.commit()
    return report


@app.local_entrypoint()
def main(execute: bool = False, export: bool = False):
    if export:
        import io
        import tarfile

        if execute:
            raise ValueError("export requires a completed trial")
        files = {
            name: b"".join(base.read_file(name))
            for name in ("plan.json", "state-00593.json", "complete.json")
        }
        files["comparison.json"] = b"".join(artifacts.read_file("comparison.json"))
        comparison = json.loads(files["comparison.json"])
        for policy, receipt in (
            ("midtrain", "state-00593.json"),
            ("baseline", "complete.json"),
        ):
            if comparison[policy]["path"] != json.loads(files[receipt])["path"]:
                raise ValueError("baseline has changed")
        bundle = root / "fork" / "rl-inputs.tar.gz"
        bundle.parent.mkdir(exist_ok=True)
        with tarfile.open(bundle, "x:gz") as archive:
            for name, data in files.items():
                entry = tarfile.TarInfo("mini/" + name)
                entry.size = len(data)
                archive.addfile(entry, io.BytesIO(data))
            for name in (
                "__init__.py",
                "mini_artist.py",
                "mini_data.py",
                "conditioning.py",
            ):
                archive.add(
                    cloud / "src" / "loft_quality" / name, "loft_quality/" + name
                )
            archive.add(here / "mini_online.py", "loft_quality/mini_online.py")
            archive.add(
                cloud / "src" / "inkling_vl_sft_run.py", "inkling_vl_sft_run.py"
            )
        print(bundle)
        return
    prior = json.loads((cloud / "hold.json").read_text())["upper"]
    # Allow two small CPU-only data checks within the cumulative reservation.
    checks = list(root.glob("fork-preflight-*.json"))
    if not execute:
        if len(checks) >= 2 or prior + 0.5 > 2700:
            raise ValueError("preflight allowance exhausted")
        with (root / f"fork-preflight-{len(checks)}.json").open("x") as f:
            json.dump({"usd": 0.25, "upper": prior + 0.25 * (1 + len(checks))}, f)
        print(json.dumps(train.remote(0)))
        return
    paths = {item.path.lstrip("/") for item in base.listdir("/")}
    if "complete.json" not in paths or "guard.json" in paths:
        raise ValueError("wait for the clean baseline and guard check")
    # No budget transfer from the held GPU pilot. Retain reservations across failed calls.
    prior += 0.50
    holder = root / "fork-hold.json"
    if holder.exists():
        hold = json.loads(holder.read_text())
    else:
        hold = {"usd": 3, "upper": prior + 3, "deadline": time.time() + 10800}
        with holder.open("x") as f:
            json.dump(hold, f)
    if (
        not prior + 3 == hold["upper"] <= 2700
        or not time.time() + 600 < hold["deadline"] <= time.time() + 10800
        or not (root / "RL_HOLD").exists()
        or (root / "online-hold.json").exists()
        or (root / "FORK_STOP").exists()
    ):
        raise ValueError("overlapping pilot, expired hold or insufficient budget")
    # A restart is explicit and can only reuse the same bounded time window.
    # Reserve a single active invocation even if this terminal disconnects.
    import fcntl

    lock = (root / "fork.lock").open("a")
    fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    pending = root / "fork-call.json"
    if pending.exists():
        previous = modal.FunctionCall.from_id(json.loads(pending.read_text())["id"])
        calls = previous.get_call_graph()
        if len(calls) != 1 or calls[0].status.name not in {
            "FAILURE",
            "INIT_FAILURE",
            "TERMINATED",
            "TIMEOUT",
        }:
            raise ValueError("previous fork is active, complete or unverified")
    call = train.spawn(hold["deadline"])
    pending.write_text(json.dumps({"id": call.object_id}))
    print("Cloud fork", call.object_id, flush=True)
    print(json.dumps(call.get(), indent=2))
