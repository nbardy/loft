#!/usr/bin/env bash
# Stage Loft Tinker driver scripts and eval/RL task assets into
# `tools/cloudflare_tinker_runner/container/loft_tools/` before `wrangler deploy`.
#
# NEVER copies private datasets (`prepared.jsonl`) or `.env` secrets into the
# Docker build context.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUNNER_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
REPO_ROOT="$(cd "${RUNNER_DIR}/../.." && pwd)"
STAGE_DIR="${RUNNER_DIR}/container/loft_tools"

echo "==> Staging Loft Tinker tools into ${STAGE_DIR}"
rm -rf "${STAGE_DIR}"
mkdir -p "${STAGE_DIR}/tools" "${STAGE_DIR}/training"

REQUIRED_TOOLS=(
  "tools/inkling_sft_run.py"
  "tools/inkling_persona_eval.py"
  "tools/inkling_loft_rl.py"
  "tools/loft_rl_env.py"
)

for rel in "${REQUIRED_TOOLS[@]}"; do
  src="${REPO_ROOT}/${rel}"
  if [[ ! -f "${src}" ]]; then
    echo "ERROR: Missing required tool: ${src}" >&2
    exit 1
  fi
  cp -p "${src}" "${STAGE_DIR}/${rel}"
done

REQUIRED_DIRS=(
  "training/eval"
  "training/rl"
  "training/seeds"
)

for rel in "${REQUIRED_DIRS[@]}"; do
  src="${REPO_ROOT}/${rel}"
  if [[ ! -d "${src}" ]]; then
    echo "ERROR: Missing required training directory: ${src}" >&2
    exit 1
  fi
  cp -R "${src}" "${STAGE_DIR}/${rel}"
done

# Optional: stage stdlib/ + prebuilt linux/amd64 `loft` binary when running
# persona eval or RL (`loft check`) inside Cloudflare Containers.
if [[ -n "${LOFT_LINUX_BIN:-}" ]]; then
  if [[ ! -x "${LOFT_LINUX_BIN}" ]]; then
    echo "ERROR: LOFT_LINUX_BIN is not executable: ${LOFT_LINUX_BIN}" >&2
    exit 1
  fi
  mkdir -p "${STAGE_DIR}/bin"
  cp -p "${LOFT_LINUX_BIN}" "${STAGE_DIR}/bin/loft"
  cp -R "${REPO_ROOT}/stdlib" "${STAGE_DIR}/stdlib"
  echo "  + Staged optional Linux loft binary and stdlib/"
elif [[ "${INCLUDE_STDLIB:-0}" == "1" ]]; then
  cp -R "${REPO_ROOT}/stdlib" "${STAGE_DIR}/stdlib"
  echo "  + Staged optional stdlib/"
fi

echo "==> Staged files:"
find "${STAGE_DIR}" -maxdepth 3 -type f | sort | sed "s|^${RUNNER_DIR}/|  |"
du -sh "${STAGE_DIR}" | awk '{print "==> Total staged size: " $1}'
