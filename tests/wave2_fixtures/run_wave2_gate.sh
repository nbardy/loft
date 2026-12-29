#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Wave 2 Offline Fixture & Regression Gate (CPU-only, zero GPU invocations).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
LOFT="$ROOT/target/lab/loft"

if [[ ! -x "$LOFT" ]]; then
  echo "ERROR: $LOFT not found or not executable" >&2
  exit 1
fi

TARGETS=(
  "tests/wave2_fixtures/check_continuum_nature.loft"
  "tests/wave2_fixtures/check_karst_solid.loft"
  "tests/wave2_fixtures/check_karst_mesh.loft"
  "tests/wave2_fixtures/check_compound_foliage.loft"
  "tests/wave2_fixtures/check_planar_mirror_gi.loft"
  "scenes/ravine_loft/ravine_loft.loft"
  "scenes/north_shore_v7/north_shore_v7.loft"
  "scenes/fern_bank/main.loft"
)

FAILED=0
for rel in "${TARGETS[@]}"; do
  full="$ROOT/$rel"
  set +e
  raw="$("$LOFT" check --offline --precision f32 --json "$full" 2>&1)"
  rc=$?
  set -e

  if [[ $rc -ne 0 ]]; then
    echo "FAIL [$rel]: loft check exited with $rc"
    echo "$raw"
    FAILED=1
    continue
  fi

  if ! python3 - "$rel" "$raw" <<'PY'
import json, sys

rel, raw = sys.argv[1], sys.argv[2]
try:
    data = json.loads(raw)
except Exception as exc:
    print(f"FAIL [{rel}]: invalid JSON output ({exc})")
    print(raw)
    sys.exit(1)

l0 = data.get("l0_static") or {}
passes = l0.get("passes") or []
diags = l0.get("diagnostics") or []
max_shmem = l0.get("max_workgroup_shmem_bytes", -1)
max_ssbo = l0.get("max_storage_per_stage", 999)

errors = []
if data.get("exit_code") != 0 or data.get("ok") is not True:
    errors.append(f"exit_code={data.get('exit_code')} ok={data.get('ok')}")
if len(diags) != 0:
    errors.append(f"diagnostics={len(diags)}: {diags}")
if len(passes) == 0:
    errors.append("no passes found")
non_det = [p.get("label") for p in passes if p.get("det") is not True]
if non_det:
    errors.append(f"non-deterministic passes: {non_det}")
bad_shmem = [(p.get("label"), p.get("shmem_bytes")) for p in passes if p.get("shmem_bytes", -1) != 0]
if max_shmem != 0 or bad_shmem:
    errors.append(f"shmem non-zero: max={max_shmem} passes={bad_shmem}")
bad_ssbo = [(p.get("label"), p.get("storage_buffers")) for p in passes if p.get("storage_buffers", 999) > 6]
if max_ssbo > 6 or bad_ssbo:
    errors.append(f"SSBO limit >6: max={max_ssbo} passes={bad_ssbo}")

if errors:
    print(f"FAIL [{rel}]: " + "; ".join(errors))
    sys.exit(1)

print(
    f"PASS [{rel}] passes={len(passes)} det=100% "
    f"shmem={max_shmem}B max_ssbo={max_ssbo} diags=0 "
    f"elapsed={data.get('elapsed_ms', 0):.0f}ms"
)
PY
  then
    FAILED=1
  fi
done

if [[ $FAILED -ne 0 ]]; then
  echo "WAVE 2 OFFLINE GATE: FAILED"
  exit 1
fi

echo "WAVE 2 OFFLINE GATE: 100% PASS (${#TARGETS[@]}/${#TARGETS[@]} targets)"
