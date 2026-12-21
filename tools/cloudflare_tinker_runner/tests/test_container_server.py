#!/usr/bin/env python3
"""Unit tests for tools/cloudflare_tinker_runner/container/server.py.

Covers:
- Job ID & R2 artifact key validation (path traversal & naming guards)
- Command construction & mandatory safety guards for SFT, Eval, and RL drivers
- Private R2 dataset download, streaming gunzip, and ETag caching
- Full subprocess lifecycle, periodic + exit R2 artifact sync, `--resume`
  restoration from R2, duplicate-job conflict guard, and graceful stop
- Live stdlib HTTP server endpoints (`/health`, `/jobs/start`,
  `/jobs/<id>/status`, `/jobs/<id>/events`, `/jobs/<id>/stop`)

Run with:
  python3 -m unittest -v tools/cloudflare_tinker_runner/tests/test_container_server.py
"""
from __future__ import annotations

import gzip
import hashlib
import json
from pathlib import Path
import sys
import tempfile
import threading
import time
import unittest
from urllib import error as urlerror
from urllib import request as urlrequest

RUNNER_DIR = Path(__file__).resolve().parents[1]
CONTAINER_DIR = RUNNER_DIR / "container"
if str(CONTAINER_DIR) not in sys.path:
    sys.path.insert(0, str(CONTAINER_DIR))

import server  # noqa: E402


class MockR2Store:
    """Thread-safe in-memory R2 store implementing `server.R2Store`."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self.objects: dict[str, bytes] = {}
        self.download_calls: list[str] = []
        self.upload_calls: list[str] = []

    def put_bytes(self, key: str, data: bytes) -> str:
        with self._lock:
            self.objects[key] = data
        return hashlib.md5(data).hexdigest()

    def head_object(self, key: str) -> dict[str, object] | None:
        with self._lock:
            data = self.objects.get(key)
        if data is None:
            return None
        return {
            "etag": hashlib.md5(data).hexdigest(),
            "content_length": len(data),
        }

    def download_file(self, key: str, dest: Path) -> None:
        with self._lock:
            if key not in self.objects:
                raise FileNotFoundError(key)
            data = self.objects[key]
            self.download_calls.append(key)
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(data)

    def download_if_exists(self, key: str, dest: Path) -> bool:
        with self._lock:
            data = self.objects.get(key)
            if data is None:
                return False
            self.download_calls.append(key)
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(data)
        return True

    def upload_file(self, src: Path, key: str, content_type: str | None = None) -> None:
        del content_type
        data = src.read_bytes()
        with self._lock:
            self.objects[key] = data
            self.upload_calls.append(key)


class TestValidationAndR2Keys(unittest.TestCase):
    def test_valid_job_ids_and_keys(self) -> None:
        self.assertEqual(server.validate_job_id("sft-pilot-01"), "sft-pilot-01")
        self.assertEqual(server.validate_job_id("run_2026.12.19"), "run_2026.12.19")
        self.assertEqual(
            server.r2_artifact_key("sft-pilot-01", "events.jsonl"),
            "runs/sft-pilot-01/events.jsonl",
        )
        self.assertEqual(
            server.r2_run_prefix("sft-pilot-01"),
            "runs/sft-pilot-01",
        )

    def test_rejects_traversal_and_bad_names(self) -> None:
        for bad_id in ("", "../escape", "a/b", ".hidden", "-dash", "x" * 129, "bad id"):
            with self.assertRaises(server.ValidationError):
                server.validate_job_id(bad_id)

        for bad_file in ("", "../state.json", "sub/state.json", "..", "."):
            with self.assertRaises(server.ValidationError):
                server.r2_artifact_key("ok-job", bad_file)


class TestCommandBuilderAndSafetyGuards(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.cfg = server.RunnerConfig(
            tools_dir=self.root / "loft_tools",
            data_dir=self.root / "data",
            runs_dir=self.root / "runs",
            python_bin="/opt/venv/bin/python",
        )
        self.run_dir = self.cfg.runs_dir / "job-1"

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def test_sft_plan_command(self) -> None:
        cmd, meta = server.build_job_command(
            {
                "job_type": "sft",
                "subcommand": "plan",
                "preset": "pilot",
                "two_stage": True,
                "max_steps": 50,
                "seed": 3407,
            },
            cfg=self.cfg,
            run_dir=self.run_dir,
        )
        self.assertEqual(meta["job_type"], "sft")
        self.assertEqual(meta["subcommand"], "plan")
        self.assertTrue(meta["needs_dataset"])
        self.assertEqual(cmd[:3], ["/opt/venv/bin/python", str(self.cfg.tools_dir / "tools/inkling_sft_run.py"), "plan"])
        self.assertIn("--two-stage", cmd)
        self.assertIn("--max-steps", cmd)
        self.assertNotIn("--execute", cmd)

    def test_sft_paid_train_requires_execute_allow_paid_and_budget(self) -> None:
        # Missing execute=True
        with self.assertRaises(server.ValidationError):
            server.build_job_command(
                {"job_type": "sft", "subcommand": "train", "preset": "pilot"},
                cfg=self.cfg,
                run_dir=self.run_dir,
            )

        # Missing allow_paid=True
        with self.assertRaises(server.ValidationError):
            server.build_job_command(
                {
                    "job_type": "sft",
                    "subcommand": "train",
                    "preset": "pilot",
                    "execute": True,
                    "budget_usd": 25.0,
                },
                cfg=self.cfg,
                run_dir=self.run_dir,
            )

        # Missing budget_usd > 0
        with self.assertRaises(server.ValidationError):
            server.build_job_command(
                {
                    "job_type": "sft",
                    "subcommand": "train",
                    "preset": "pilot",
                    "execute": True,
                    "allow_paid": True,
                    "budget_usd": 0.0,
                },
                cfg=self.cfg,
                run_dir=self.run_dir,
            )

        # Valid paid train with resume
        cmd, meta = server.build_job_command(
            {
                "job_type": "sft",
                "subcommand": "train",
                "preset": "pilot",
                "execute": True,
                "allow_paid": True,
                "budget_usd": 40.0,
                "resume": True,
                "rank": 64,
            },
            cfg=self.cfg,
            run_dir=self.run_dir,
        )
        self.assertTrue(meta["resume"])
        for flag in ("--execute", "--allow-paid", "--resume", "--budget-usd", "40.0", "--rank", "64"):
            self.assertIn(flag, cmd)

    def test_sft_smoke_free_does_not_require_allow_paid(self) -> None:
        cmd, _ = server.build_job_command(
            {
                "job_type": "sft",
                "subcommand": "train",
                "preset": "smoke-free",
                "execute": True,
            },
            cfg=self.cfg,
            run_dir=self.run_dir,
        )
        self.assertIn("--execute", cmd)
        self.assertNotIn("--allow-paid", cmd)

    def test_sft_eval_only_requires_tinker_uri(self) -> None:
        with self.assertRaises(server.ValidationError):
            server.build_job_command(
                {
                    "job_type": "sft",
                    "subcommand": "eval-only",
                    "preset": "smoke-free",
                    "execute": True,
                    "checkpoint_path": "/local/bad/path",
                },
                cfg=self.cfg,
                run_dir=self.run_dir,
            )

        cmd, _ = server.build_job_command(
            {
                "job_type": "sft",
                "subcommand": "eval-only",
                "preset": "smoke-free",
                "execute": True,
                "checkpoint_path": "tinker://run-123/weights/step_0010",
            },
            cfg=self.cfg,
            run_dir=self.run_dir,
        )
        self.assertIn("--checkpoint-path", cmd)
        self.assertIn("tinker://run-123/weights/step_0010", cmd)

    def test_eval_command_and_guards(self) -> None:
        # Rejects non-sampler checkpoint URI
        with self.assertRaises(server.ValidationError):
            server.build_job_command(
                {
                    "job_type": "eval",
                    "subcommand": "plan",
                    "checkpoint": "tinker://run-123/weights/step_0010",
                },
                cfg=self.cfg,
                run_dir=self.run_dir,
            )

        # Rejects unknown arm
        with self.assertRaises(server.ValidationError):
            server.build_job_command(
                {"job_type": "eval", "subcommand": "plan", "arms": ["neutral", "bogus_arm"]},
                cfg=self.cfg,
                run_dir=self.run_dir,
            )

        cmd, meta = server.build_job_command(
            {
                "job_type": "eval",
                "subcommand": "run",
                "model": "thinkingmachines/Inkling-2-Small",
                "checkpoint": "tinker://run-123/sampler_weights/step_0100",
                "arms": ["neutral", "composed_neon_astra"],
                "efforts": [0.0, 0.4],
                "budget_usd": 2.0,
                "execute": True,
                "allow_paid": True,
            },
            cfg=self.cfg,
            run_dir=self.run_dir,
        )
        self.assertFalse(meta["needs_dataset"])
        self.assertIn("neutral,composed_neon_astra", cmd)
        self.assertIn("0.0,0.4", cmd)
        self.assertIn("--allow-paid", cmd)

    def test_rl_command_and_guards(self) -> None:
        with self.assertRaises(server.ValidationError):
            server.build_job_command(
                {"job_type": "rl", "subcommand": "plan", "loss_fn": "not_a_loss"},
                cfg=self.cfg,
                run_dir=self.run_dir,
            )

        cmd, meta = server.build_job_command(
            {
                "job_type": "rl",
                "subcommand": "train",
                "preset": "pilot",
                "loss_fn": "cispo",
                "steps": 10,
                "init_checkpoint": "tinker://sft-run/weights/final",
                "budget_usd": 5.0,
                "execute": True,
                "allow_paid": True,
            },
            cfg=self.cfg,
            run_dir=self.run_dir,
        )
        self.assertFalse(meta["needs_dataset"])
        self.assertEqual(meta["preset"], "pilot")
        self.assertIn("--loss-fn", cmd)
        self.assertIn("cispo", cmd)
        self.assertIn("--init-checkpoint", cmd)


class TestDatasetCache(unittest.TestCase):
    def test_downloads_gunzips_and_caches_by_etag(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            cfg = server.RunnerConfig(
                tools_dir=root / "loft_tools",
                data_dir=root / "data",
                runs_dir=root / "runs",
                r2_dataset_key="datasets/loft-traces-v1/prepared.jsonl.gz",
            )
            store = MockR2Store()
            raw_jsonl = b'{"key":"row1","tokens":[1,2],"mask":[0,1]}\n'
            store.put_bytes(cfg.r2_dataset_key, gzip.compress(raw_jsonl))

            first = server.ensure_prepared_dataset(cfg, store)
            self.assertFalse(first["cache_hit"])
            self.assertEqual(cfg.prepared_local_path.read_bytes(), raw_jsonl)
            self.assertEqual(len(store.download_calls), 1)
            # Temp compressed file must be cleaned up
            self.assertFalse(cfg.prepared_local_path.with_suffix(".download.tmp").exists())

            # Second call hits local ETag cache with zero R2 downloads
            second = server.ensure_prepared_dataset(cfg, store)
            self.assertTrue(second["cache_hit"])
            self.assertEqual(len(store.download_calls), 1)

            # Updating R2 object changes ETag and triggers refresh
            updated_jsonl = raw_jsonl + b'{"key":"row2","tokens":[3,4],"mask":[0,1]}\n'
            store.put_bytes(cfg.r2_dataset_key, gzip.compress(updated_jsonl))
            third = server.ensure_prepared_dataset(cfg, store)
            self.assertFalse(third["cache_hit"])
            self.assertEqual(cfg.prepared_local_path.read_bytes(), updated_jsonl)
            self.assertEqual(len(store.download_calls), 2)


class TestJobLifecycleAndHttpApi(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        tools_dir = self.root / "loft_tools"
        (tools_dir / "tools").mkdir(parents=True, exist_ok=True)

        # Fake inkling_sft_run.py that writes all 5 standard SFT artifacts
        # and optionally sleeps so stop/sync behavior can be tested cleanly.
        fake_sft = tools_dir / "tools" / "inkling_sft_run.py"
        fake_sft.write_text(
            """#!/usr/bin/env python3
import argparse, json, os, signal, sys, time
from pathlib import Path

ap = argparse.ArgumentParser()
ap.add_argument("subcommand")
ap.add_argument("--prepared", required=True)
ap.add_argument("--out-dir", required=True)
ap.add_argument("--preset", default="smoke-free")
ap.add_argument("--max-steps", type=int, default=2)
ap.add_argument("--execute", action="store_true")
ap.add_argument("--allow-paid", action="store_true")
ap.add_argument("--budget-usd", type=float, default=0.0)
ap.add_argument("--resume", action="store_true")
args, _ = ap.parse_known_args()

out = Path(args.out_dir)
out.mkdir(parents=True, exist_ok=True)

assert Path(args.prepared).is_file(), "prepared.jsonl must exist"

if args.resume:
    assert (out / "state.json").is_file(), "state.json must be restored from R2 on resume"
    prev_state = json.loads((out / "state.json").read_text())
else:
    prev_state = {"stage_step": 0}

(out / "plan.json").write_text(json.dumps({"preset": args.preset, "max_steps": args.max_steps}) + "\\n")
(out / "budget.jsonl").open("a").write(json.dumps({"reserve_usd": 0.0, "step": 1}) + "\\n")

# If max_steps == 99, act as a long-running job to test stop_job()
if args.max_steps == 99:
    (out / "events.jsonl").open("a").write(json.dumps({"kind": "session_start", "step": 0}) + "\\n")
    sys.stdout.write("long job started\\n")
    sys.stdout.flush()
    def _term(_sig, _frm):
        (out / "state.json").write_text(json.dumps({"stage": "stopped", "stage_step": 1}) + "\\n")
        sys.exit(0)
    signal.signal(signal.SIGTERM, _term)
    for i in range(60):
        time.sleep(0.1)
    sys.exit(0)

start_step = int(prev_state.get("stage_step", 0))
for step in range(start_step + 1, start_step + args.max_steps + 1):
    ev = {"kind": "train", "global_step": step, "loss": round(2.5 / step, 4)}
    with (out / "events.jsonl").open("a") as fh:
        fh.write(json.dumps(ev) + "\\n")
    (out / "state.json").write_text(json.dumps({"stage": "stage_a", "stage_step": step}) + "\\n")
    print(json.dumps(ev), flush=True)
    time.sleep(0.05)

(out / "summary.json").write_text(json.dumps({"global_steps_completed": start_step + args.max_steps, "resumed": args.resume}) + "\\n")
""",
            encoding="utf-8",
        )

        self.cfg = server.RunnerConfig(
            tools_dir=tools_dir,
            data_dir=self.root / "data",
            runs_dir=self.root / "runs",
            python_bin=sys.executable,
            sync_interval_s=0.1,
            r2_dataset_key="datasets/loft-traces-v1/prepared.jsonl.gz",
        )
        self.store = MockR2Store()
        self.store.put_bytes(
            self.cfg.r2_dataset_key,
            gzip.compress(b'{"key":"k1","tokens":[1,2,3],"mask":[0,1,1]}\n'),
        )
        self.manager = server.JobManager(self.cfg, store=self.store)

    def tearDown(self) -> None:
        self.manager.stop_all_active(grace_s=2.0)
        self.tmp.cleanup()

    def _wait_terminal(self, job_id: str, timeout_s: float = 5.0) -> dict[str, object]:
        deadline = time.monotonic() + timeout_s
        while time.monotonic() < deadline:
            st = self.manager.get_status(job_id)
            if st["status"] in ("completed", "failed", "stopped"):
                return st
            time.sleep(0.05)
        self.fail(f"Job {job_id} did not finish within {timeout_s}s")

    def test_job_runs_and_syncs_all_core_artifacts_to_r2(self) -> None:
        started = self.manager.start_job(
            {
                "job_id": "sft-sync-test",
                "job_type": "sft",
                "subcommand": "train",
                "preset": "smoke-free",
                "max_steps": 2,
                "execute": True,
            }
        )
        self.assertEqual(started["job_id"], "sft-sync-test")

        final = self._wait_terminal("sft-sync-test")
        self.assertEqual(final["status"], "completed", msg=str(final))
        self.assertEqual(final["returncode"], 0)
        self.assertGreaterEqual(int(final["sync_count"]), 1)

        # Verify all 5 core SFT artifacts + supervisor files landed in private R2
        for fname in (
            "events.jsonl",
            "state.json",
            "budget.jsonl",
            "plan.json",
            "summary.json",
            "runner_status.json",
            "stdout.log",
        ):
            key = f"runs/sft-sync-test/{fname}"
            self.assertIn(key, self.store.objects, f"Missing synced R2 artifact: {key}")

        summary = json.loads(self.store.objects["runs/sft-sync-test/summary.json"])
        self.assertEqual(summary["global_steps_completed"], 2)

    def test_resume_restores_state_from_r2_into_fresh_run_dir(self) -> None:
        # Pre-populate R2 as if a previous container synced step 3 and recycled
        self.store.put_bytes(
            "runs/sft-resume-test/state.json",
            json.dumps({"stage": "stage_a", "stage_step": 3}).encode("utf-8"),
        )
        self.store.put_bytes(
            "runs/sft-resume-test/plan.json",
            json.dumps({"preset": "smoke-free"}).encode("utf-8"),
        )
        self.store.put_bytes(
            "runs/sft-resume-test/events.jsonl",
            (json.dumps({"kind": "train", "global_step": 3}) + "\n").encode("utf-8"),
        )

        self.manager.start_job(
            {
                "job_id": "sft-resume-test",
                "job_type": "sft",
                "subcommand": "train",
                "preset": "smoke-free",
                "max_steps": 2,
                "execute": True,
                "resume": True,
            }
        )
        final = self._wait_terminal("sft-resume-test")
        self.assertEqual(final["status"], "completed", msg=str(final))
        self.assertIn("state.json", final["restored_files"])
        summary = json.loads(self.store.objects["runs/sft-resume-test/summary.json"])
        self.assertTrue(summary["resumed"])
        self.assertEqual(summary["global_steps_completed"], 5)

    def test_http_endpoints_and_graceful_stop(self) -> None:
        httpd = server.make_http_server(self.manager, host="127.0.0.1", port=0)
        port = httpd.server_address[1]
        srv_thread = threading.Thread(target=httpd.serve_forever, daemon=True)
        srv_thread.start()

        def http_json(method: str, path: str, body: dict[str, object] | None = None) -> tuple[int, dict[str, object]]:
            data = json.dumps(body).encode("utf-8") if body is not None else None
            req = urlrequest.Request(
                f"http://127.0.0.1:{port}{path}",
                data=data,
                method=method,
                headers={"Content-Type": "application/json"} if data is not None else {},
            )
            try:
                with urlrequest.urlopen(req, timeout=5) as resp:
                    return resp.status, json.loads(resp.read().decode("utf-8"))
            except urlerror.HTTPError as err:
                with err:
                    return err.code, json.loads(err.read().decode("utf-8"))

        try:
            code, health = http_json("GET", "/health")
            self.assertEqual(code, 200)
            self.assertEqual(health["status"], "ok")
            self.assertEqual(health["active_jobs"], 0)

            # Start long-running job (max_steps=99)
            code, started = http_json(
                "POST",
                "/jobs/start",
                {
                    "job_id": "http-stop-test",
                    "job_type": "sft",
                    "subcommand": "train",
                    "preset": "smoke-free",
                    "max_steps": 99,
                    "execute": True,
                },
            )
            self.assertEqual(code, 202)
            self.assertEqual(started["job_id"], "http-stop-test")

            # Wait until subprocess is running
            deadline = time.monotonic() + 3.0
            while time.monotonic() < deadline:
                code, st = http_json("GET", "/jobs/http-stop-test/status")
                if code == 200 and st["status"] == "running":
                    break
                time.sleep(0.05)
            self.assertEqual(st["status"], "running")

            # Duplicate start while active returns 409 Conflict
            code, _ = http_json(
                "POST",
                "/jobs/start",
                {
                    "job_id": "http-stop-test",
                    "job_type": "sft",
                    "subcommand": "train",
                    "preset": "smoke-free",
                    "max_steps": 2,
                    "execute": True,
                },
            )
            self.assertEqual(code, 409)

            # Events endpoint returns parsed JSONL
            code, ev = http_json("GET", "/jobs/http-stop-test/events?tail=10")
            self.assertEqual(code, 200)
            self.assertGreaterEqual(int(ev["count"]), 1)

            # Stop endpoint terminates cleanly and flushes state.json to R2
            code, stopped = http_json("POST", "/jobs/http-stop-test/stop", {"grace_s": 3.0})
            self.assertEqual(code, 200)
            self.assertEqual(stopped["status"], "stopped")
            self.assertIn("runs/http-stop-test/state.json", self.store.objects)

            # Unknown job returns 404
            code, _ = http_json("GET", "/jobs/does-not-exist/status")
            self.assertEqual(code, 404)
        finally:
            httpd.shutdown()
            httpd.server_close()


if __name__ == "__main__":
    unittest.main()
