#!/usr/bin/env bash
# Compress `prepared.jsonl` and upload it to a 100% PRIVATE Cloudflare R2 bucket.
#
# Why S3 multipart (boto3) instead of `wrangler r2 object put`?
#   - `wrangler r2 object put` enforces a 300 MiB single-PUT limit.
#   - `prepared.jsonl` (~1.6 GB raw) compresses to ~350-450 MB with gzip, which
#     exceeds Wrangler's 300 MiB CLI limit.
#   - This script uses S3-compatible multipart upload (64 MiB parts via `uv run --with boto3`)
#     against https://${R2_ACCOUNT_ID}.r2.cloudflarestorage.com, and only uses
#     `pnpm dlx wrangler r2 object put` if `--via-wrangler` is explicitly requested
#     AND the compressed file is strictly < 300 MiB.
#
# Usage:
#   export R2_ACCOUNT_ID=...
#   export R2_ACCESS_KEY_ID=...
#   export R2_SECRET_ACCESS_KEY=...
#   bash tools/cloudflare_tinker_runner/scripts/upload_dataset_r2.sh
#
# Options (env vars):
#   R2_BUCKET=loft-training-data
#   R2_KEY=datasets/loft-traces-v1/prepared.jsonl.gz
#   COMPRESS=gzip|zstd   (default: gzip)
#   DRY_RUN=1            (compress & report sizes/SHA-256 without uploading)
#   VIA_WRANGLER=1       (use `pnpm dlx wrangler r2 object put` only if < 300 MiB)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../../.." && pwd)"

SRC_PATH="${1:-${REPO_ROOT}/out/dataset/loft-traces-v1/train-v1-prepared/prepared.jsonl}"
R2_BUCKET="${R2_BUCKET:-loft-training-data}"
COMPRESS="${COMPRESS:-gzip}"
DRY_RUN="${DRY_RUN:-0}"
VIA_WRANGLER="${VIA_WRANGLER:-0}"

if [[ ! -f "${SRC_PATH}" ]]; then
  echo "ERROR: Dataset file not found: ${SRC_PATH}" >&2
  exit 1
fi

case "${COMPRESS}" in
  gzip)
    EXT=".gz"
    CONTENT_TYPE="application/gzip"
    DEFAULT_KEY="datasets/loft-traces-v1/prepared.jsonl.gz"
    ;;
  zstd)
    EXT=".zst"
    CONTENT_TYPE="application/zstd"
    DEFAULT_KEY="datasets/loft-traces-v1/prepared.jsonl.zst"
    ;;
  *)
    echo "ERROR: Unsupported COMPRESS=${COMPRESS} (expected 'gzip' or 'zstd')" >&2
    exit 1
    ;;
esac

R2_KEY="${R2_KEY:-${DEFAULT_KEY}}"
TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/loft-r2-upload.XXXXXX")"
trap 'rm -rf "${TMP_DIR}"' EXIT

ARCHIVE_PATH="${TMP_DIR}/prepared.jsonl${EXT}"
RAW_BYTES="$(wc -c < "${SRC_PATH}" | tr -d ' ')"

echo "==> Source: ${SRC_PATH} ($((RAW_BYTES / 1024 / 1024)) MiB raw)"
echo "==> Compressing with ${COMPRESS} -> ${ARCHIVE_PATH} (source is never modified)"

if [[ "${COMPRESS}" == "gzip" ]]; then
  if command -v pigz >/dev/null 2>&1; then
    pigz -6 -c "${SRC_PATH}" > "${ARCHIVE_PATH}"
  else
    gzip -6 -c "${SRC_PATH}" > "${ARCHIVE_PATH}"
  fi
else
  if ! command -v zstd >/dev/null 2>&1; then
    echo "ERROR: zstd not installed; set COMPRESS=gzip or install zstd" >&2
    exit 1
  fi
  zstd -T0 -6 -q -c "${SRC_PATH}" > "${ARCHIVE_PATH}"
fi

COMP_BYTES="$(wc -c < "${ARCHIVE_PATH}" | tr -d ' ')"
COMP_MIB="$((COMP_BYTES / 1024 / 1024))"
SHA256="$(shasum -a 256 "${ARCHIVE_PATH}" | awk '{print $1}')"
WRANGLER_LIMIT_BYTES=$((300 * 1024 * 1024))

echo "==> Compressed size: ${COMP_BYTES} bytes (${COMP_MIB} MiB)"
echo "==> SHA-256:         ${SHA256}"
echo "==> Target (PRIVATE): r2://${R2_BUCKET}/${R2_KEY}"

if [[ "${DRY_RUN}" == "1" ]]; then
  echo "==> DRY_RUN=1 set; skipping upload."
  exit 0
fi

if [[ "${VIA_WRANGLER}" == "1" ]]; then
  if (( COMP_BYTES >= WRANGLER_LIMIT_BYTES )); then
    echo "ERROR: Archive is ${COMP_MIB} MiB (>= Wrangler's 300 MiB single-PUT limit)." >&2
    echo "       Re-run without VIA_WRANGLER=1 to use S3 multipart upload via boto3." >&2
    exit 1
  fi
  echo "==> Uploading via Wrangler (< 300 MiB)..."
  pnpm dlx wrangler r2 object put "${R2_BUCKET}/${R2_KEY}" \
    --file "${ARCHIVE_PATH}" \
    --content-type "${CONTENT_TYPE}" \
    --remote
  echo "==> Upload complete (private R2 bucket '${R2_BUCKET}')."
  exit 0
fi

if [[ -z "${R2_ACCOUNT_ID:-}" || -z "${R2_ACCESS_KEY_ID:-}" || -z "${R2_SECRET_ACCESS_KEY:-}" ]]; then
  echo "ERROR: Multipart S3 upload requires R2_ACCOUNT_ID, R2_ACCESS_KEY_ID, and R2_SECRET_ACCESS_KEY." >&2
  echo "       Create an R2 API token (Object Read & Write, scoped ONLY to '${R2_BUCKET}') in Cloudflare Dashboard." >&2
  exit 1
fi

echo "==> Uploading via S3 multipart (64 MiB parts, 4 threads) to private R2..."
ARCHIVE_PATH="${ARCHIVE_PATH}" \
R2_BUCKET="${R2_BUCKET}" \
R2_KEY="${R2_KEY}" \
CONTENT_TYPE="${CONTENT_TYPE}" \
ARCHIVE_SHA256="${SHA256}" \
uv run --with boto3 python - <<'PY'
import os
import sys
import time
import boto3
from boto3.s3.transfer import TransferConfig
from botocore.config import Config

account_id = os.environ["R2_ACCOUNT_ID"].strip()
bucket = os.environ["R2_BUCKET"].strip()
key = os.environ["R2_KEY"].strip()
archive_path = os.environ["ARCHIVE_PATH"]
content_type = os.environ["CONTENT_TYPE"]
sha256 = os.environ["ARCHIVE_SHA256"]
total_bytes = os.path.getsize(archive_path)

client = boto3.client(
    "s3",
    endpoint_url=f"https://{account_id}.r2.cloudflarestorage.com",
    aws_access_key_id=os.environ["R2_ACCESS_KEY_ID"].strip(),
    aws_secret_access_key=os.environ["R2_SECRET_ACCESS_KEY"].strip(),
    region_name="auto",
    config=Config(signature_version="s3v4", retries={"max_attempts": 5, "mode": "standard"}),
)

transfer_cfg = TransferConfig(
    multipart_threshold=64 * 1024 * 1024,
    multipart_chunksize=64 * 1024 * 1024,
    max_concurrency=4,
    use_threads=True,
)

uploaded = 0
t0 = time.monotonic()

def progress(chunk_bytes: int) -> None:
    global uploaded
    uploaded += chunk_bytes
    pct = (uploaded / total_bytes * 100.0) if total_bytes else 100.0
    elapsed = max(0.01, time.monotonic() - t0)
    mb_s = uploaded / (1024 * 1024) / elapsed
    sys.stdout.write(
        f"\r  uploaded {uploaded / (1024*1024):.1f} / {total_bytes / (1024*1024):.1f} MiB "
        f"({pct:.1f}%, {mb_s:.1f} MiB/s)"
    )
    sys.stdout.flush()

client.upload_file(
    archive_path,
    bucket,
    key,
    ExtraArgs={
        "ContentType": content_type,
        "Metadata": {"sha256": sha256},
    },
    Config=transfer_cfg,
    Callback=progress,
)
sys.stdout.write("\n")

head = client.head_object(Bucket=bucket, Key=key)
remote_len = int(head.get("ContentLength", 0))
if remote_len != total_bytes:
    raise SystemExit(f"ERROR: Size mismatch after upload: local={total_bytes}, remote={remote_len}")
print(f"==> Verified private R2 object: s3://{bucket}/{key} ({remote_len} bytes, ETag={head.get('ETag')})")
print("==> Reminder: keep bucket public access (r2.dev / custom domains) DISABLED.")
PY
