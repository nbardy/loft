# syntax=docker/dockerfile:1
# Private Cloudflare Container image for detached Loft Tinker SFT / Eval / RL runs.
#
# IMPORTANT:
# 1. Cloudflare Containers runs linux/amd64 images.
# 2. Before `wrangler deploy` or `docker build`, stage the Loft Python driver scripts
#    and training task assets into `container/loft_tools/` by running:
#      bash scripts/stage_tools.sh
# 3. NEVER bake secrets (TINKER_API_KEY, R2 keys, RUNNER_AUTH_TOKEN) or prepared.jsonl
#    into this image. Secrets are passed at runtime by the Worker Durable Object, and
#    prepared.jsonl.gz is downloaded privately from R2 into /data/prepared.jsonl.

FROM --platform=linux/amd64 python:3.12-slim

ENV DEBIAN_FRONTEND=noninteractive \
    PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    UV_LINK_MODE=copy \
    VIRTUAL_ENV=/opt/venv \
    PATH="/opt/venv/bin:/usr/local/bin:$PATH" \
    TOOLS_DIR=/app/loft_tools \
    DATA_DIR=/data \
    RUNS_DIR=/runs \
    PORT=8080

# Minimal OS utilities (CA certs for HTTPS to Tinker & R2, gzip/zstd for dataset decompression)
RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates \
      gzip \
      zstd \
    && rm -rf /var/lib/apt/lists/*

# Install uv (fast, reproducible Python package installer)
COPY --from=ghcr.io/astral-sh/uv:0.7.12 /uv /usr/local/bin/uv

# Create isolated venv and install CPU-only PyTorch wheel first so we never pull multi-GB CUDA libs,
# followed by the Tinker SDK stack and boto3 for Cloudflare R2 S3-compatible private access.
RUN uv venv /opt/venv \
    && uv pip install --python /opt/venv/bin/python --no-cache \
      --index-url https://download.pytorch.org/whl/cpu \
      torch \
    && uv pip install --python /opt/venv/bin/python --no-cache \
      tinker \
      tinker-cookbook \
      tml-renderers \
      boto3 \
      python-dotenv

WORKDIR /app

# Copy the stdlib-only HTTP job supervisor
COPY container/server.py /app/server.py

# Copy staged Loft training/eval/RL scripts and training/{eval,rl,seeds} assets.
# Populated via `bash scripts/stage_tools.sh` prior to `wrangler deploy`.
COPY container/loft_tools/ /app/loft_tools/

# Runtime directories:
#   /data -> cached decompressed prepared.jsonl downloaded from private R2
#   /runs -> per-job output directories continuously synced back to private R2
RUN mkdir -p /data /runs

EXPOSE 8080

CMD ["python", "/app/server.py"]
