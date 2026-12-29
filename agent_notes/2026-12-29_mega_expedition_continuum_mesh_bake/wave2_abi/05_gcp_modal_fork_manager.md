# Wave 2 Infrastructure ABI: Bespoke `gcp-modal` Swarm Build-Queue Fork (`Neon-11`)

> **Deliverable:** [gcp_modal_swarm_fork.py](file:///Users/nicholasbardy/git/loft/out/expedition_4h_nature/gcp_modal_swarm_fork.py)  
> **Upstream Read-Only Reference:** `~/git/gcp-modal` (v0.2.1: `slotd.py`, `pool_client.py`, `packaging.py`, `ledger.py`, `runner.py`, `scripts.py`)  
> **Expedition Fleet Target:** Vast.ai RTX 4080S (`68661563`, `ssh4.vast.ai:28886`, `$0.1839/hr`, `16.0 GB` VRAM) + Local Apple M4 Metal (`tools/gpu_lock.sh` / `agent-build`) + Parallel Local CPU `loft check` Pool  
> **Red-Line Compliance:** `0 LOC` in `crates/` · Strictly read-only on `~/git/gcp-modal` · Zero pip dependencies (pure Python 3 stdlib) · Automatic JSON ledgering & SHA-256 repeatability receipts

---

## 1. Upstream `~/git/gcp-modal` Architecture Analysis

Reading `~/git/gcp-modal` revealed five load-bearing patterns designed for zero-idle, multi-agent GPU swarm execution:

| Upstream Module | Core Pattern | Why It Matters for the 4-Hour Loft Expedition |
|---|---|---|
| `gcp_modal/slotd.py` | Pure-stdlib on-VM daemon (`gm_slotd.py`) with atomic `tmp + fsync + os.replace` writes, `fcntl.flock` `control.lock`, `nvidia-smi` telemetry, strict FIFO head-of-line `can_admit()` (VRAM safety margin, CPU core caps, `exclusive`, `gpu_util_max`), `os.killpg` process-group cleanup, and `rc=42 (EXIT_POOL_DRAINING)`. | Prevents concurrent Wave 3–4 agents from OOMing the 16 GB RTX 4080S or thrashing frame timing benchmarks, while letting the exact same file deploy onto Vast.ai with zero pip installs. |
| `gcp_modal/pool_client.py` | Cross-agent `fcntl.flock` dispatch lock (released immediately after enqueue/budget commit), direct OpenSSH `ControlMaster=auto` (`ControlPersist=60s`, keepalives), 0-upload content-hashed code staging (`/mnt/nvme/code/<sha>/.gm_ready` under remote `flock -w 120`), transparent `rc=42` failover, and 1-screen `ps` table. | Cuts Vast.ai SSH RTT to milliseconds across dozens of camera renders and shader iterations, avoids re-uploading unchanged `stdlib/`+`scenes/` trees, and seamlessly handles drain/disconnect races. |
| `gcp_modal/packaging.py` | 64 KiB streaming SHA-256 over deterministic `tar` (`uid=0, gid=0, mtime=0`) compressed via `.tar.zst` (or `.tar.gz` fallback), excluding `.git/`, `target/`, `out/`, `runs/`. | Guarantees identical shader trees hash identically across agents and worktrees without loading large files into RAM. |
| `gcp_modal/ledger.py` | Append-only `flock`-guarded JSONL ledger recording `event="submit"` (worst-case budget commit) and `event="done"` (actual `wall_sec` & `estimated_usd`), reconciled per `job_id`, plus `BudgetExceededError` guardrails (`max_session_usd`, `max_daily_usd`). | Prevents runaway Vast.ai spend and gives `Neon-5` an immutable `L3` JSON receipt for every GPU bake, profile, repeatability check, and CPU gate. |
| `gcp_modal/runner.py` | Direct SSH fast path with keepalives, `BatchMode=yes`, and strict non-leaking termination semantics. | Cleanly replaced GCP `gcloud` calls with direct Vast.ai SSH (`root@ssh4.vast.ai -p 28886`) loaded from `out/expedition_4h_nature/vast_ssh.json`. |

---

## 2. Exact Fork Architecture & Loft Adaptations

```mermaid
flowchart TD
    CLI["Wave 2–4 Agents / Batch Manifest<br/>gcp_modal_swarm_fork.py"]
    LOCK["Cross-Agent fcntl.flock<br/>swarm_queue/locks/dispatch.lock"]
    LEDGER["SwarmLedger (flock JSONL + JSON)<br/>swarm_ledger.jsonl -> swarm_ledger_summary.json"]
    ROUTER{"Backend Router<br/>kind + backend_pref + can_admit()"}

    T1["Tier 1: Vast.ai RTX 4080S (68661563)<br/>Direct SSH ControlMaster + 0-upload shader bundle<br/>Fail-closed VK_ICD_FILENAMES + reject llvmpipe"]
    T2["Tier 2: Local Apple M4 Metal Fallback<br/>agent-build --gpu / --zero-contention<br/>or tools/gpu_lock.sh"]
    T3["Tier 3: Local CPU Check Pool<br/>ThreadPoolExecutor (--cpu-workers N)<br/>loft check --offline + loft wgsl-check ($0 GPU)"]

    CLI --> LOCK
    LOCK --> LEDGER
    LOCK --> ROUTER
    ROUTER -- "GPU job & Vast healthy & can_admit=OK" --> T1
    T1 -. "rc=42 draining / rc=6 Vulkan / SSH 255" .-> T2
    ROUTER -- "backend=local_m4 or Vast unavailable" --> T2
    ROUTER -- "kind in {check, wgsl_check} or backend=cpu" --> T3
    T1 --> LEDGER
    T2 --> LEDGER
    T3 --> LEDGER
```

### 2.1 Key Differences from Upstream `gcp-modal`

1. **Zero `gcloud` / GCS Dependency — Direct Vast.ai + Local Filesystem Control Plane**
   - Reads live Vast.ai coordinates automatically from [vast_ssh.json](file:///Users/nicholasbardy/git/loft/out/expedition_4h_nature/vast_ssh.json) (`id=68661563`, `host=ssh4.vast.ai`, `port=28886`, `gpu="RTX 4080S"`, `dph=0.1839`) and [vast_instance.json](file:///Users/nicholasbardy/git/loft/out/expedition_4h_nature/vast_instance.json) (`16.0 GB` VRAM, `10` effective CPU cores).
   - Pulls rendered PNGs, profiles, and check JSON directly over multiplexed SSH `rsync` into `out/expedition_4h_nature/swarm_artifacts/<job_id>/` and computes local SHA-256 digests immediately.
2. **Fail-Closed Headless Vulkan Guard (Matching `wave1_helium/16_vast_rtx_vulkan_playbook.md`)**
   - Every Vast.ai remote GPU command auto-discovers `/usr/share/vulkan/icd.d/nvidia_icd.json` (or `/etc/vulkan/icd.d/nvidia_icd.json`), exports `VK_ICD_FILENAMES`, `WGPU_BACKEND=vulkan`, and `WGPU_POWER_PREF=high`, and exits `6` if absent.
   - After `profile.json` is pulled, rejects `llvmpipe`/`lavapipe` software adapters with exit `6` (`EXIT_DEVICE_ERROR`) so silent CPU fallback is impossible.
3. **Shader-Only Fast Bundle Mode (`--bundle-scope shaders`) for `0 LOC in crates/`**
   - Because the expedition forbids editing `crates/`, `package_loft_bundle(..., scope="shaders")` packages only `stdlib/` + `scenes/` with deterministic tar headers and 64 KiB streaming SHA-256.
   - `stage_bundle_0upload()` checks `/root/loft_swarm/code/<sha20>/.gm_ready` (0-upload cache hit!) and overlays `stdlib/` + `scenes/` into `/root/loft/` via `rsync -a --delete` under remote `flock`, preserving the precompiled `/root/loft/target/release/loft` binary with **zero Rust recompilation**.
4. **Transparent Vast.ai RTX -> Local M4 Metal Failover**
   - Upstream `gcp-modal` handles `rc=42 (POOL_DRAINING)` by booting a fresh GCP Spot VM.
   - Our fork intercepts pre-flight unavailability (`draining`, SSH unreachable, `can_admit` denied) **and** runtime `rc in {42, 6, 255}` and transparently fails over to **Local Apple M4 Metal**, wrapped in `agent-build --zero-contention` (for `profile` / `--zero-contention`) or `agent-build --gpu` / `tools/gpu_lock.sh` (unless `--no-fallback` or `--backend vast` is explicitly specified).
   - Every fallback records `"fallback_from": "vast_rtx_68661563:<reason>"` in `swarm_ledger.jsonl`.
5. **Dedicated Parallel CPU `loft check` / `loft wgsl-check` Worker Pool**
   - `check-pool` (and Stage 1 of `batch`) fans out `loft check --offline --json --precision f32` and `loft wgsl-check --forbid-holes --json` across a bounded `ThreadPoolExecutor` (`--cpu-workers`, default `min(4, cores//2)`), capping `RAYON_NUM_THREADS` / `OMP_NUM_THREADS` per worker at `$0.00` GPU cost.
   - Automatically verifies red-line invariants on completion: `det_all_true == True` and `workgroup_shmem_bytes == 0` (failing the job if violated).
6. **First-Class Loft Job Kinds & Built-In 2x Repeatability Gate**
   - Supports `render`, `repeat_render` (runs `run1` + `run2` back-to-back and enforces `sha256(run1) == sha256(run2)`!), `profile`, `bake` (`check` + `profile` + `render` in one slot hold), `check`, `wgsl_check`, and `custom`.
7. **Automatic JSON Ledgering & `--resume` Checkpointing**
   - Append-only `out/expedition_4h_nature/swarm_queue/swarm_ledger.jsonl` (locked with `fcntl.flock`) + automatically refreshed reconciled snapshot `out/expedition_4h_nature/swarm_queue/swarm_ledger_summary.json`.
   - Records `job_id`, `run_id`, `lane`, `kind`, `scene`, `backend`, `adapter`, `contended`, `wall_sec`, `estimated_usd`, `artifacts` (`{path: sha256}`), `repeatability_ok`, `det_all_true`, `workgroup_shmem_bytes`, and `crates_clean`.
   - `--resume` skips any `(run_id, kind, scene)` already marked `OK` in the ledger **only if** every recorded artifact still exists on disk and matches its recorded SHA-256.

---

## 3. Operator & Agent Quick-Reference CLI

```bash
MGR="python3 out/expedition_4h_nature/gcp_modal_swarm_fork.py"

# 1. Probe fleet health (Vast.ai 68661563 GPU/Vulkan/loft + M4 Metal + CPU pool + crates/ red-line)
$MGR probe

# 2. Fast parallel CPU check pool across all 3 baseline scenes ($0 GPU)
$MGR check-pool

# 3. Submit a single render to Vast.ai RTX 68661563 (with automatic M4 Metal fallback)
$MGR submit --kind render --scene scenes/ravine_loft/ravine_loft.loft \
  --run-id w3-ravine-cam0 --size 1280x720 --variant det-only

# 4. Submit an uncontended M4 Metal canonical timing profile
$MGR submit --kind profile --backend local_m4 --zero-contention \
  --scene scenes/north_shore_v7/north_shore_v7.loft --run-id w3-ns-m4-prof --size 1280x720

# 5. Submit a 2x bitwise SHA-256 repeatability render gate
$MGR submit --kind repeat_render --scene scenes/fern_bank/main.loft --run-id w3-fb-rep

# 6. Run a mixed CPU+GPU Wave 3 batch manifest (single shared shader bundle + checkpoint resume)
$MGR batch out/expedition_4h_nature/wave3_manifest.json

# 7. Deploy & run on-node FIFO slot daemon directly on Vast.ai RTX 68661563
$MGR deploy-slotd

# 8. 1-screen status table, full JSON ledger summary, or remote drain (triggers rc=42 failover)
$MGR ps
$MGR ledger
$MGR drain --remote --reason "wave4_teardown"
```

### Example Batch Manifest (`wave3_manifest.json`)

```json
{
  "jobs": [
    {"run_id": "w3-ravine-check", "kind": "check", "scene": "scenes/ravine_loft/ravine_loft.loft"},
    {"run_id": "w3-ns-check", "kind": "check", "scene": "scenes/north_shore_v7/north_shore_v7.loft"},
    {"run_id": "w3-ravine-bake", "kind": "bake", "scene": "scenes/ravine_loft/ravine_loft.loft", "size": "1280x720"},
    {"run_id": "w3-ravine-rep", "kind": "repeat_render", "scene": "scenes/ravine_loft/ravine_loft.loft", "size": "1280x720", "backend_pref": "local_m4"}
  ]
}
```

---

## 4. Verification Receipt

- `python3 -m py_compile out/expedition_4h_nature/gcp_modal_swarm_fork.py` — **PASS**
- Offline functional smoke test (temporary state dir; zero cloud/GPU spend): verified `load_vast_config()` against `vast_ssh.json` (`68661563`), `can_admit()` FIFO/VRAM/exclusive/draining guards, `SwarmLedger` submit/done reconciliation + `BudgetExceededError` enforcement + SHA-256 checkpoint resume, and `slotd_enqueue` -> `rc=42` drain rejection — **PASS**
- Read-only integrity check on `~/git/gcp-modal` and `crates/` — **0 files modified**.
