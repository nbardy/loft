#!/usr/bin/env python3
"""Stdlib-only verifier for the additive Loft v2.1 exemplar pack (`corpus/seeds_v2/`)."""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]


def run_cmd(cmd: list[str], label: str) -> subprocess.CompletedProcess[str]:
    proc = subprocess.run(cmd, cwd=REPO, capture_output=True, text=True)
    if proc.returncode != 0:
        print(f"FAIL [{label}]: {' '.join(cmd)}", file=sys.stderr)
        if proc.stdout.strip():
            print(proc.stdout.strip(), file=sys.stderr)
        if proc.stderr.strip():
            print(proc.stderr.strip(), file=sys.stderr)
        raise SystemExit(proc.returncode or 1)
    return proc


def check_json_diagnostics(data: dict, label: str) -> None:
    if not data.get("ok") or data.get("exit_code", 1) != 0:
        raise SystemExit(f"FAIL [{label}]: ok={data.get('ok')} exit_code={data.get('exit_code')}")
    l0_diags = data.get("l0_static", {}).get("diagnostics", [])
    l1_warns = data.get("l1_spatial", {}).get("warnings", [])
    if l0_diags:
        raise SystemExit(f"FAIL [{label}]: unexpected L0 diagnostics: {l0_diags}")
    if l1_warns:
        raise SystemExit(f"FAIL [{label}]: unexpected L1 warnings: {l1_warns}")


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description="Verify corpus/seeds_v2 exemplars.")
    parser.add_argument("--loft-bin", default="target/lab/loft", help="Path to loft CLI binary")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--cpu-only", action="store_true", help="Skip GPU test-gpu step")
    mode.add_argument("--gpu", action="store_true", help="Run Seed 09 via loft test-gpu")
    args = parser.parse_args(argv)

    manifest = json.loads((HERE / "manifest.json").read_text(encoding="utf-8"))
    seeds = manifest["seeds"]
    if len(seeds) != 10:
        raise SystemExit(f"FAIL [manifest]: expected 10 seeds, found {len(seeds)}")

    loft_entries: list[str] = []
    for seed in seeds:
        entry = HERE / seed["entry"]
        if not entry.is_file():
            raise SystemExit(f"FAIL [manifest]: missing entry {entry}")
        loft_entries.append(str(entry))
        for wgsl_name in seed["wgsl"]:
            wpath = HERE / wgsl_name
            if not wpath.is_file():
                raise SystemExit(f"FAIL [manifest]: missing wgsl {wpath}")
        if seed.get("gpu_test") and not (HERE / seed["gpu_test"]).is_file():
            raise SystemExit(f"FAIL [manifest]: missing gpu_test {seed['gpu_test']}")

    # 1. Strict static WGSL & @group(1/2/3) discipline lint (0 errors, 0 warnings).
    lint_proc = run_cmd(
        [sys.executable, "tools/wgsl_lint.py", "--forbid-holes", "--strict-groups", "--json", str(HERE)],
        "wgsl_lint",
    )
    lint_data = json.loads(lint_proc.stdout)
    if lint_data.get("error_count", 0) != 0 or lint_data.get("warning_count", 0) != 0:
        raise SystemExit(f"FAIL [wgsl_lint]: {lint_data}")
    print(f"PASS wgsl_lint ({lint_data['wgsl_files']} wgsl, 0 errors, 0 warnings)")

    loft_bin = str((REPO / args.loft_bin) if not Path(args.loft_bin).is_absolute() else Path(args.loft_bin))

    # 2. Naga IR check with --forbid-holes across all WGSL files in corpus/seeds_v2.
    wcheck_proc = run_cmd([loft_bin, "wgsl-check", "--forbid-holes", "--json", str(HERE)], "wgsl-check")
    wcheck_data = json.loads(wcheck_proc.stdout)
    if not wcheck_data.get("ok") or wcheck_data.get("failed", 0) != 0:
        raise SystemExit(f"FAIL [wgsl-check]: {wcheck_data}")
    print(f"PASS wgsl-check ({wcheck_data.get('checked', '?')} wgsl, 0 failed)")

    # 3. CPU check --json --offline across all 10 .loft files (+ --no-fuse for Seeds 02, 03, 10).
    for seed in seeds:
        entry = str(HERE / seed["entry"])
        proc = run_cmd([loft_bin, "check", "--json", "--offline", entry], f"check:{seed['id']}")
        check_json_diagnostics(json.loads(proc.stdout), f"check:{seed['id']}")
        if seed.get("test_no_fuse"):
            nf_proc = run_cmd(
                [loft_bin, "check", "--json", "--offline", "--no-fuse", entry],
                f"check-no-fuse:{seed['id']}",
            )
            check_json_diagnostics(json.loads(nf_proc.stdout), f"check-no-fuse:{seed['id']}")
    print("PASS loft check --json --offline (10/10 seeds, + --no-fuse on 02/03/10)")

    # 4. Strict token-density lint across all 10 .loft files.
    run_cmd([loft_bin, "lint", "--strict", *loft_entries], "loft-lint")
    print("PASS loft lint --strict (10/10 seeds)")

    # 5. Optional real-GPU Seam C test suite on Seed 09.
    if args.gpu:
        for seed in seeds:
            if not seed.get("gpu_test"):
                continue
            gpu_path = str(HERE / seed["gpu_test"])
            gpu_proc = run_cmd([loft_bin, "test-gpu", "--json", gpu_path], f"test-gpu:{seed['id']}")
            gpu_data = json.loads(gpu_proc.stdout)
            if not gpu_data.get("ok") or gpu_data.get("passed") != 3 or gpu_data.get("failed") != 0:
                raise SystemExit(f"FAIL [test-gpu:{seed['id']}]: {gpu_data}")
            print(f"PASS test-gpu {seed['gpu_test']} ({gpu_data['passed']}/3 passed)")

    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
