# Loft Private Cloudflare Tinker Runner

A 100% private **Cloudflare Worker + Container + R2** driver that runs long detached Tinker SFT, Persona Eval, and RL loops (`tools/inkling_sft_run.py`, `tools/inkling_persona_eval.py`, `tools/inkling_loft_rl.py`) in Cloudflare's cloud without keeping your Mac awake or relying on home network stability.

## Privacy & Security Guarantees

- **Zero public data exposure:** `prepared.jsonl` (~1.6 GB raw / ~350–450 MB gzipped) lives **exclusively in a private Cloudflare R2 bucket** (`loft-training-data`). Never enable `r2.dev` public access or custom public domains on this bucket, and never upload datasets to HuggingFace or public registries.
- **Zero secrets in code or Docker images:** `RUNNER_AUTH_TOKEN`, `TINKER_API_KEY`, `R2_ACCOUNT_ID`, `R2_ACCESS_KEY_ID`, and `R2_SECRET_ACCESS_KEY` are stored as encrypted Cloudflare Worker secrets and injected into the Container at runtime via `TinkerRunnerContainer` `envVars`.
- **Authenticated API only:** Every Worker route requires `Authorization: Bearer <RUNNER_AUTH_TOKEN>` verified in constant time (SHA-256 digest compare).
- **Mandatory spend guards:** The Container supervisor enforces explicit `execute: true` for live runs and explicit `allow_paid: true` + `budget_usd > 0` for paid models/presets, mirroring the pre-submission budget ledgers inside the Loft Tinker scripts.

---

## Architecture

```
Your Mac / CLI (curl)
  │  Authorization: Bearer <RUNNER_AUTH_TOKEN>
  ▼
Cloudflare Worker (src/index.ts)
  ├── Direct private R2 binding (LOFT_TRAINING_DATA)
  │     • Reads status/events directly from R2 when ?source=r2 or after container sleep
  │     • Writes runs/<job_id>/runner_meta.json on dispatch/stop
  └── Durable Object Container (TinkerRunnerContainer extends Container, standard-2)
        │  1 vCPU · 6 GiB RAM · 12 GB disk · auto-renew while active_jobs > 0
        ▼
      Python 3.12 Container Supervisor (container/server.py :8080)
        1. Streams datasets/loft-traces-v1/prepared.jsonl.gz from private R2 (S3 SigV4)
           → gunzips to /data/prepared.jsonl (ETag-cached across steps & resumes)
        2. Restores prior state.json / plan.json / budget.jsonl / events.jsonl on --resume
        3. Runs inkling_sft_run.py / inkling_persona_eval.py / inkling_loft_rl.py
           with TINKER_API_KEY against Tinker Cloud API
        4. Syncs events.jsonl, state.json, budget.jsonl, plan.json, summary.json,
           and logs back to private R2 (runs/<job_id>/*) every 15s + on exit
```

### Container Sizing (`standard-2`)

| Resource | `standard-2` Allocation | Why |
| --- | --- | --- |
| vCPU | 1 vCPU | Fast JSONL streaming, gzip decompression, and Tinker SDK pipelining |
| Memory | 6 GiB | Comfortable headroom for Python + CPU PyTorch + byte-offset index |
| Disk | 12 GB | Holds image (~2 GB) + compressed download (~0.4 GB) + cached `/data/prepared.jsonl` (~1.6 GB) |
| Idle billing | $0 when idle | `onActivityExpired()` keeps container awake while `active_jobs > 0`, then sleeps cleanly after 30m idle |

---

## Prerequisites

1. **Cloudflare account & Wrangler auth** (do not run until you are logged in):
   ```bash
   cd tools/cloudflare_tinker_runner
   pnpm install
   pnpm exec wrangler login
   pnpm exec wrangler whoami
   ```
2. **Container image build runtime (`linux/amd64`):**
   Cloudflare Containers builds the `Dockerfile` locally via a Docker-compatible daemon before pushing to Cloudflare's private registry. If Docker is not installed on your Mac yet, either:
   - Install **OrbStack** (`brew install --cask orbstack`) or **Colima** (`brew install colima docker && colima start --arch x86_64` or Rosetta), **or**
   - Deploy from **GitHub Actions** (`ubuntu-latest`, which ships with native `linux/amd64` Docker preinstalled) using `CLOUDFLARE_API_TOKEN` + `CLOUDFLARE_ACCOUNT_ID` repository secrets.

---

## Step 1: Create the Private R2 Bucket & Upload `prepared.jsonl`

1. Create the private R2 bucket (keep public `r2.dev` access **disabled**):
   ```bash
   pnpm exec wrangler r2 bucket create loft-training-data
   ```
2. In the Cloudflare Dashboard → **R2 Object Storage → Manage R2 API Tokens**, create an API token with **Object Read & Write** permission scoped **only** to `loft-training-data`. Save:
   - `R2_ACCOUNT_ID` (your 32-char Cloudflare Account ID)
   - `R2_ACCESS_KEY_ID`
   - `R2_SECRET_ACCESS_KEY`
3. Compress and upload `prepared.jsonl` using S3 multipart upload (64 MiB parts):
   > **Note on Wrangler's 300 MiB limit:** `wrangler r2 object put` rejects objects >= 300 MiB. Because `prepared.jsonl` (~1.6 GB) compresses to ~350–450 MB, `scripts/upload_dataset_r2.sh` defaults to S3 multipart via `uv run --with boto3`.
   ```bash
   # Dry run first (compresses to temp dir, reports compressed size & SHA-256 without uploading):
   DRY_RUN=1 bash tools/cloudflare_tinker_runner/scripts/upload_dataset_r2.sh

   # Real private upload:
   export R2_ACCOUNT_ID="<your-account-id>"
   export R2_ACCESS_KEY_ID="<your-r2-access-key-id>"
   export R2_SECRET_ACCESS_KEY="<your-r2-secret-access-key>"
   bash tools/cloudflare_tinker_runner/scripts/upload_dataset_r2.sh
   ```

---

## Step 2: Configure Worker Secrets

Generate a strong bearer token for authenticating API calls to your Worker, then store all 5 required secrets (never commit them):

```bash
cd tools/cloudflare_tinker_runner

# Generate a random 64-hex-char bearer token
openssl rand -hex 32

# Set each encrypted secret in Cloudflare (Wrangler prompts interactively via stdin):
pnpm exec wrangler secret put RUNNER_AUTH_TOKEN
pnpm exec wrangler secret put TINKER_API_KEY
pnpm exec wrangler secret put R2_ACCOUNT_ID
pnpm exec wrangler secret put R2_ACCESS_KEY_ID
pnpm exec wrangler secret put R2_SECRET_ACCESS_KEY
```

---

## Step 3: Stage Loft Scripts & Deploy

`Dockerfile` copies `container/loft_tools/`, which is staged from the repo root (excluding private datasets and secrets):

```bash
cd tools/cloudflare_tinker_runner

# Stage tools/inkling_*.py, tools/loft_rl_env.py, and training/{eval,rl,seeds}:
pnpm run stage

# Build linux/amd64 container image + deploy Worker + Durable Object Container:
pnpm run deploy
```

> **Note for `eval` (`inkling_persona_eval.py run`) and `rl` (`inkling_loft_rl.py train`):**
> - **SFT (`inkling_sft_run.py`)** is 100% pure Python + Tinker SDK and works out of the box with no Rust binary.
> - **Persona Eval (`run`)** and **RL (`train`)** invoke `loft check` locally on generated `.loft` scenes. To run those inside the container, pass a cross-compiled `linux/amd64` `loft` binary when staging:
>   `LOFT_LINUX_BIN=/path/to/linux-amd64/loft pnpm run stage`
>   (and pass `"loft_bin": "/app/loft_tools/bin/loft"` or set `LOFT_BIN`).

---

## Step 4: API Reference & Examples

Set your deployed Worker URL and bearer token:

```bash
export RUNNER_URL="https://loft-tinker-runner.<your-subdomain>.workers.dev"
export RUNNER_AUTH_TOKEN="<your-token>"
```

### 1. Health Check
```bash
# Worker + live Container health (wakes container if sleeping):
curl -sS -H "Authorization: Bearer ${RUNNER_AUTH_TOKEN}" "${RUNNER_URL}/health"

# Fast Worker-only check (does not wake container):
curl -sS -H "Authorization: Bearer ${RUNNER_AUTH_TOKEN}" "${RUNNER_URL}/health?container=false"
```

### 2. Zero-Cost SFT Dry-Run Plan (`subcommand: "plan"`)
```bash
curl -sS -X POST "${RUNNER_URL}/jobs/start" \
  -H "Authorization: Bearer ${RUNNER_AUTH_TOKEN}" \
  -H "Content-Type: application/json" \
  -d '{
    "job_id": "sft-pilot-plan-01",
    "job_type": "sft",
    "subcommand": "plan",
    "preset": "pilot"
  }'
```

### 3. Free Live Smoke Test (`smoke-free`)
```bash
curl -sS -X POST "${RUNNER_URL}/jobs/start" \
  -H "Authorization: Bearer ${RUNNER_AUTH_TOKEN}" \
  -H "Content-Type: application/json" \
  -d '{
    "job_id": "sft-smoke-01",
    "job_type": "sft",
    "subcommand": "train",
    "preset": "smoke-free",
    "execute": true
  }'
```

### 4. Detached Paid 2-Stage SFT Run (`pilot` / `loft-focused` / `full-clean`)
```bash
curl -sS -X POST "${RUNNER_URL}/jobs/start" \
  -H "Authorization: Bearer ${RUNNER_AUTH_TOKEN}" \
  -H "Content-Type: application/json" \
  -d '{
    "job_id": "sft-loft-focused-v1",
    "job_type": "sft",
    "subcommand": "train",
    "preset": "loft-focused",
    "two_stage": true,
    "rank": 64,
    "budget_usd": 120.0,
    "execute": true,
    "allow_paid": true
  }'
```

To **resume** after a manual stop or container recycle, send the exact same flags with `"resume": true` and the same `"job_id"`. The supervisor automatically restores `state.json`, `plan.json`, `budget.jsonl`, and `events.jsonl` from private R2 before launching `inkling_sft_run.py train --resume`.

### 5. Monitor Status & Stream Recent Events
```bash
# Live container status (automatically falls back to private R2 if container slept):
curl -sS -H "Authorization: Bearer ${RUNNER_AUTH_TOKEN}" \
  "${RUNNER_URL}/jobs/sft-loft-focused-v1/status"

# Force R2-only read (never wakes container):
curl -sS -H "Authorization: Bearer ${RUNNER_AUTH_TOKEN}" \
  "${RUNNER_URL}/jobs/sft-loft-focused-v1/status?source=r2"

# Tail last 50 training/checkpoint/validation events:
curl -sS -H "Authorization: Bearer ${RUNNER_AUTH_TOKEN}" \
  "${RUNNER_URL}/jobs/sft-loft-focused-v1/events?tail=50"

# List all runs stored in private R2:
curl -sS -H "Authorization: Bearer ${RUNNER_AUTH_TOKEN}" \
  "${RUNNER_URL}/jobs"
```

### 6. Gracefully Stop a Running Job
```bash
curl -sS -X POST "${RUNNER_URL}/jobs/sft-loft-focused-v1/stop" \
  -H "Authorization: Bearer ${RUNNER_AUTH_TOKEN}" \
  -H "Content-Type: application/json" \
  -d '{"grace_s": 10}'
```

### 7. Parallel Runners
All endpoints default to runner instance `"primary"` so `/data/prepared.jsonl` stays cached across jobs. To run a second concurrent job on a separate Container instance (up to `max_instances: 4`), pass `?runner=runner-2` or header `X-Runner-Id: runner-2`.

---

## Local Verification

```bash
# Run Python supervisor unit tests (zero external deps required):
python3 -m unittest -v tools/cloudflare_tinker_runner/tests/test_container_server.py

# Validate shell scripts:
bash -n tools/cloudflare_tinker_runner/scripts/stage_tools.sh
bash -n tools/cloudflare_tinker_runner/scripts/upload_dataset_r2.sh
```
