# Bespoke Multi-Backend Swarm Render & Study Queue Manager (Vast.ai RTX 4080S + Local M4)

**Author:** Neon-9 (Wave 1B)  
**Deliverable:** [`out/expedition_4h_nature/swarm_render_manager.py`](../../../out/expedition_4h_nature/swarm_render_manager.py)  
**Status:** Implemented, `py_compile`-verified, dry-run & live read-only `status`-verified (`0` LOC touched in `crates/`, zero pip dependencies).

---

## 1. Lineage & Architectural Rationale (`~/git/gcp-modal` Fork)

An audit of `~/git/` confirmed the existing swarm build/job queue library at **`~/git/gcp-modal`** (`gcp_modal/slotd.py`, `ledger.py`, `spend.py`, `pool_client.py`, `runner.py`) plus Loft's Vast.ai / Vulkan playbooks ([`16_vast_rtx_vulkan_playbook.md`](../wave1_helium/16_vast_rtx_vulkan_playbook.md), [`17_granular_tier_matrix.md`](../wave1_helium/17_granular_tier_matrix.md), and [`2026-12-21_rtx_burst_architecture_and_handoffs.md`](../../2026-12-21_rtx_burst_architecture_and_handoffs.md)).

Rather than dragging GCP/GCS dependencies into Loft's nature expedition, **`swarm_render_manager.py`** forks `gcp-modal`'s proven primitives into a single self-contained stdlib-only manager tailored to **Vast.ai RTX 4080 Super (Vulkan)** + **Local Apple M4 (Metal)**:

| Primitive Borrowed from `~/git/gcp-modal` | Adapted Behavior in `swarm_render_manager.py` |
| --- | --- |
| `slotd.py` atomic JSON state + `fcntl.flock` | Cross-agent `swarm_state/rtx_queue.lock` serializes concurrent swarm syncs & RTX jobs; atomic temp+`fsync`+`os.replace` writes for every `job_receipt.json` & `batch_receipt.json`. |
| `ledger.py` append-only JSONL ledger | `swarm_state/ledger.jsonl` records `sync`, `job_submit`, `job_done`, and `teardown` events with wall time, estimated USD, GPU timings, and render SHA-256. |
| `spend.py` cost accounting & caps | Live Vast.ai accrued USD computation (`uptime_h × dph_total`) + pre-dispatch `--max-budget-usd` ceiling (`BudgetExceededError`). |
| `runner.py` SSH `ControlMaster` | Persistent `~/.cache/loft-swarm-render/ctrl-<host>-<port>` (`ControlPersist=120`) eliminates per-job SSH handshake overhead across `rsync` + `render` + `profile`. |
| `packaging.py` content-hashed tree digest | Deterministic SHA-256 tree digest of `stdlib/` + `scenes/` (`--if-changed` skips redundant syncs). |
| Fail-closed teardown & zero-secret leakage | Calls Vast.ai REST API v0 directly via `urllib.request` (no `vastai` CLI binary needed; `vastai` is not installed on this host). Reads `~/.config/vastai/vast_api_key` or `VAST_API_KEY` solely into the HTTPS `Authorization: Bearer` header—never printed, logged, or sent remotely. |

> [!IMPORTANT]
> **Live Vast Contract Drift Guard:** Because Vast.ai RTX hosts can be rotated mid-expedition (e.g., `68660089` -> `68661563` on `ssh4.vast.ai:28886`, label `loft-4h-nature-vulkan`, RTX 4080S, driver `595.71.05`, `$0.1839/hr`), `status` explicitly flags any mismatch between [`out/expedition_4h_nature/vast_ssh.json`](../../../out/expedition_4h_nature/vast_ssh.json) and live Vast.ai contracts, and `--auto-refresh` (or `--instance-id <ID>`) seamlessly resolves the live endpoint from the Vast REST API.

---

## 2. Subcommand Reference & Copy-Paste Workflows

All commands run from `/Users/nicholasbardy/git/loft` (Python 3 stdlib only, zero installs).

### 2.1 `status` — Live GPU Utilization, Accrued Spend & Active Contracts

Queries `GET https://console.vast.ai/api/v0/instances/`, computes accrued USD for every active contract, probes live `nvidia-smi` + `VK_ICD_FILENAMES` + `/root/loft/target/release/loft` over SSH, checks `vast_ssh.json` staleness, and summarizes local M4 `agent-build --status` + recent ledger events:

```bash
# Full live check (Vast REST API + SSH nvidia-smi + local M4 agent-build)
python3 out/expedition_4h_nature/swarm_render_manager.py status

# Fast REST-only check (skip SSH probe) or machine-readable JSON
python3 out/expedition_4h_nature/swarm_render_manager.py status --no-ssh --json
```

### 2.2 `sync` — Fast `rsync` of `stdlib/` + `scenes/` to Vast.ai RTX 4080S

Syncs `stdlib/` and `scenes/` (excluding `__pycache__`, `*.pyc`, `.DS_Store`) over `ControlMaster` SSH to `/root/loft/{stdlib,scenes}/`, computes a deterministic SHA-256 tree digest, and records `swarm_state/last_sync.json`:

```bash
# Dry-run preview
python3 out/expedition_4h_nature/swarm_render_manager.py --auto-refresh sync --dry-run

# Fast incremental sync (skip if unchanged since last sync on this instance)
python3 out/expedition_4h_nature/swarm_render_manager.py --auto-refresh sync --if-changed

# Force sync to an explicit instance ID (or vast_ssh.json default)
python3 out/expedition_4h_nature/swarm_render_manager.py sync --verbose
```

*(Note: `crates/` is excluded by default to preserve the `0 LOC` Rust red-line; pass `--include-crates` only if explicitly needed.)*

### 2.3 `init-queue` & `render-batch` — Multi-Backend Render + Profile + SHA-256 Repeatability

Supported built-in presets cover `ravine_loft`, `north_shore_v7`, and `fern_bank`:

| Preset | Jobs | What It Runs |
| --- | ---: | --- |
| `rtx-baseline` | 7 | `1280×720` baseline `render` (×2 for SHA-256 repeatability) + `profile` on all 3 scenes, plus `cam=1,2` stills for `ravine_loft` and `north_shore_v7` (zero new tier params required — runnable immediately). |
| `tier-matrix` | 9 | Full 3-scene × 3-tier `(0,0,0)` / `(1,1,1)` / `(2,2,2)` matrix (`--set mesh_tier=M --set mat_tier=T --set optics_tier=O`) at `1280×720` (T0/T1) and `2560×1440` (T2). |
| `dual-backend` | 9 | Same 3×3 matrix with `(0,0,0)` & `(1,1,1)` routed to **local Apple M4** (`tools/gpu_lock.sh`) and `(2,2,2)` routed to **Vast.ai RTX 4080S** (Vulkan). |

```bash
# 1. Inspect a dry-run batch plan (prints exact remote Vulkan scripts / M4 commands)
python3 out/expedition_4h_nature/swarm_render_manager.py --auto-refresh \
  render-batch --preset tier-matrix --dry-run

# 2. Emit an editable JSON queue file for custom sweeps
python3 out/expedition_4h_nature/swarm_render_manager.py init-queue \
  --preset tier-matrix --out out/expedition_4h_nature/queue_tiers.json

# 3. Sync + execute a JSON queue on RTX 4080S with spend cap & crash-resume
python3 out/expedition_4h_nature/swarm_render_manager.py --auto-refresh \
  render-batch --queue out/expedition_4h_nature/queue_tiers.json \
  --sync-first --resume --max-budget-usd 2.00

# 4. Run a dual-backend M4 + RTX 4080S study (auto-routes T0/T1 -> M4, T2 -> RTX)
python3 out/expedition_4h_nature/swarm_render_manager.py --auto-refresh \
  render-batch --preset dual-backend --sync-first --resume
```

#### Hardware, Repeatability & Transfer Verification Guarantees (Every Job)
1. **Fail-closed NVIDIA Vulkan ICD (`rtx` backend):** Remote script locates `/usr/share/vulkan/icd.d/nvidia_icd.json` or `/etc/vulkan/icd.d/nvidia_icd.json` (exits `6` if missing), exports `WGPU_BACKEND=vulkan WGPU_POWER_PREF=high VK_ICD_FILENAMES`, and fails the job if `profile.json`'s `.adapter` matches `llvmpipe|lavapipe|swiftshader|software|cpu|mesa` or lacks `NVIDIA`/`RTX` + `Vulkan`.
2. **Local M4 serialization (`m4` backend):** Wraps every `loft render` and `loft profile` invocation in `tools/gpu_lock.sh` (`agent-build --gpu`).
3. **Transfer integrity:** Remote script writes `SHA256SUMS` over all produced PNGs + `profile.json` + `check.json`; after `rsync` pull, every local file's SHA-256 is verified against `SHA256SUMS`.
4. **Bitwise SHA-256 repeatability:** When `repeat_check: true` (default), renders `<id>.png` and `<id>_repeat.png` back-to-back and asserts `render_sha256 == repeat_sha256` (`repeatability: "EXACT_MATCH"`). Fails closed (`status: "FAIL"`) on any single-bit divergence.

### 2.4 `teardown` — Fail-Closed Contract Destruction + Double-Check `0` Running

`teardown` is **dry-run by default** to prevent accidental GPU destruction mid-expedition. Passing `--execute`:
1. Closes active SSH `ControlMaster` sockets.
2. Calls `DELETE https://console.vast.ai/api/v0/instances/{id}/` (up to 3 retries with backoff) and logs final accrued USD to `swarm_state/ledger.jsonl`.
3. Polls `GET https://console.vast.ai/api/v0/instances/` up to 6× (every 3s) and **asserts `0` active/running instances remain**. Exits with code **`99`** and a `FATAL` banner if any contract survives.

```bash
# Preview contracts that would be destroyed (safe, read-only)
python3 out/expedition_4h_nature/swarm_render_manager.py teardown

# Actually destroy all active contracts and verify 0 running (RUN ONLY WHEN EXPEDITION ENDS!)
python3 out/expedition_4h_nature/swarm_render_manager.py teardown --all --execute
```

---

## 3. JSON Queue Schema

Each entry in `jobs` supports:

```json
{
  "id": "ravine_loft_t222_2560x1440",
  "scene": "ravine_loft",
  "scene_path": "scenes/ravine_loft/ravine_loft.loft",
  "backend": "rtx",
  "size": "2560x1440",
  "profile_size": "2560x1440",
  "tier": [2, 2, 2],
  "pass_tier_sets": true,
  "sets": {},
  "live": {"cam": 0},
  "time": 0.0,
  "samples": 1,
  "aov": "beauty",
  "variant": "fastest",
  "precision": "f32",
  "run_render": true,
  "run_profile": true,
  "profile_frames": 60,
  "profile_warmup": 30,
  "timestamps": "immediate",
  "repeat_check": true,
  "preflight_check": true,
  "timeout_s": 600
}
```

Outputs are written to `out/expedition_4h_nature/rtx_batches/<batch_id>/`:
- `<job_id>/<job_id>.png` — verified lossless PNG render
- `<job_id>/profile.json` & `<job_id>/check.json` — raw Loft CLI receipts
- `<job_id>/job_receipt.json` — parsed `p50/p95/p99` ms, `adapter`, `contended`, `render_sha256`, `repeat_sha256`, `repeatability`, `estimated_usd`
- `batch_receipt.json` — unified manifest across all jobs in the batch
- `out/expedition_4h_nature/swarm_state/ledger.jsonl` — append-only cross-batch spend & telemetry ledger
