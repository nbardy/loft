# Neon-H4 — Zero-Idle-Burn Spurt-Rental Vast.ai RTX + Local Apple M4 Head Render Runner

**Owner:** Neon-H4  
**Deliverable:** [spurt_rtx_runner.py](file:///Users/nicholasbardy/git/loft/out/expedition_8h_heads/spurt_rtx_runner.py)  
**Scope Compliance:** `0 LOC` touched in `crates/`, `stdlib/`, or `scenes/`. Pure Python 3 standard library (`urllib.request`, `subprocess`, `fcntl`, `hashlib`, `signal`, `argparse`, `json`). Zero `vastai` CLI or third-party package dependencies.

---

## 1. Architecture & Zero-Idle-Burn Guarantees

`spurt_rtx_runner.py` forks the battle-tested `fcntl.flock` JSONL ledger, deterministic tree-SHA caching, OpenSSH `ControlMaster` multiplexing, and Vast.ai REST API v0 patterns from [gcp_modal_swarm_fork.py](file:///Users/nicholasbardy/git/loft/out/expedition_4h_nature/gcp_modal_swarm_fork.py), [swarm_render_manager.py](file:///Users/nicholasbardy/git/loft/out/expedition_4h_nature/swarm_render_manager.py), and `~/git/gcp-modal`, streamlined specifically for **ephemeral burst ("spurt") head render batches** with **0 idle billing**:

1. **Unconditional `try: ... finally: destroy_instance_and_verify_zero()`**:
   - Captures `new_contract` immediately on `PUT /asks/{offer_id}/` and persists it to `out/expedition_8h_heads/.active_spurt_instances.json` (`0o600`, zero secrets).
   - Traps `SIGINT`, `SIGTERM`, and `SIGHUP` into `SpurtAbortSignal` (subclass of `KeyboardInterrupt`) plus an `atexit` safety hook so every failure mode (interrupt, timeout, budget hit, Vulkan guard failure, crash) routes through `destroy_instance_and_verify_zero()`.
   - Retries `DELETE /instances/{id}/` up to 5× with backoff, then polls `GET /instances/` up to 8× until **`0` active instances (`$0.00/hr`)** are confirmed; returns exit code `99` with a loud banner if any contract remains alive.
2. **Hard Cost & Time Ceiling (`--max-usd 1.50`)**:
   - Filters Vast.ai offers both server-side (`POST /bundles/`) and client-side: verified hosts only, regex `--gpu-filter "RTX 4080S|RTX 4090"`, `dph_total <= $0.25/hr`, `VRAM >= 16 GB` (with `990 MiB/GB` tolerance so `16376 MiB` RTX 4080S passes!), `disk >= 40 GB`, `reliability >= 0.97`, cheapest first.
   - Computes a live wall-clock deadline from `min(--max-minutes, 0.92 * max_usd / dph_total)` and checks accrued spend before every job; if approached, pulls completed artifacts and immediately tears down.
3. **Proven Headless NVIDIA Vulkan 1.4 Fix (Fail-Closed)**:
   - Rents with `NVIDIA_DRIVER_CAPABILITIES=all`.
   - Installs `libx11-6 libxext6 libxcb1 libgl1 libvulkan1 vulkan-tools pkg-config build-essential curl rsync webp ca-certificates`.
   - Writes **`/etc/vulkan/icd.d/nvidia_egl_icd.json`** (`{"file_format_version":"1.0.0","ICD":{"library_path":"libEGL_nvidia.so.0","api_version":"1.4.0"}}`) and exports `VK_ICD_FILENAMES`, `WGPU_BACKEND=vulkan`, `WGPU_POWER_PREF=high`.
   - Runs `vulkaninfo --summary` + post-profile adapter inspection and fails closed (exit `6`) on any `llvmpipe`/`lavapipe`/`swiftshader` fallback.
4. **Minimal Workspace + Binary Table Sync & Warm Binary Reuse**:
   - Syncs `Cargo.toml`, `Cargo.lock`, `rust-toolchain.toml`, `crates/`, `extras/`, Cargo-referenced `tools/loft-*` (skipping unrelated 300 MB `tools/cloudflare_tinker_runner/`), `stdlib/`, `scenes/`, PLUS manifest `table_dirs`, CLI `--table-dir`, and any `out/...` paths referenced by `--table NAME=FILE.bin` (e.g., `out/aaa_hero_unified/tables/`, `out/tier_pyramid_v1/`).
   - Builds `/root/loft/target/release/loft` using pinned Rust from `rust-toolchain.toml` (`1.99.1`), or reuses it immediately when `/root/loft/.loft_build_sha` matches (or `--no-build` on `--reuse-instance-id`).
5. **Dual-Backend Manifest Parity (`spurt` vs `local-m4`)**:
   - The **exact same JSON manifest** runs on Vast.ai RTX (`spurt`) and on Apple M4 Metal (`local-m4`, wrapped via `tools/gpu_lock.sh` + `target/lab/loft`, or `agent-build --zero-contention` for profiles).
   - Supports explicit `jobs` lists AND compact `subjects` × `angles` matrix expansion, 2× bitwise SHA-256 repeatability checks (`repeatability: true` or `kind: "repeat_render"`), paired `loft profile` p50/p95 telemetry (`also_profile: true` or `kind: "profile"`), and remote-vs-local SHA-256 transfer verification into `out/expedition_8h_heads/spurts/<tag>/`.

---

## 2. Subcommand Reference

| Subcommand | Purpose | Key Flags |
|---|---|---|
| `spurt` | Rent cheapest verified RTX 4080S/4090, bootstrap Vulkan 1.4, sync repo + `out/` tables, build/reuse `target/release/loft`, run full batch + repeatability + profiles, pull to `out/expedition_8h_heads/spurts/<tag>/`, destroy & verify `0` (`$0.00/hr`). | `--manifest PATH`, `--max-usd 1.50`, `--gpu-filter "RTX 4080S\|RTX 4090"`, `--max-dph 0.25`, `--min-vram-gb 16`, `--min-disk-gb 40`, `--table-dir PATH`, `--tag TAG`, `--reuse-instance-id ID`, `--dry-run`, `--json` |
| `local-m4` | Run the exact same manifest locally on Apple M4 Metal via `tools/gpu_lock.sh` + `target/lab/loft` for instant 5-second visual feedback (`$0.00`). | `--manifest PATH`, `--tag TAG`, `--loft-bin PATH`, `--zero-contention`, `--dry-run`, `--json` |
| `status` | List active Vast.ai instances, live `$/hr` burn rate, accrued USD, local active registry, `tools/gpu_lock.sh` + `target/lab/loft` readiness, and recent ledger entries. | `--offline`, `--json` |
| `teardown-all` | Destroy ALL active Vast.ai instances with 5× retries and poll `GET /instances/` until `0` active instances (`$0.00/hr`) are verified. | `--dry-run`, `--instance-id ID`, `--json` |
| `init-manifest` | Emit a ready-to-edit multi-subject × multi-angle JSON manifest template. | `--out PATH` |

---

## 3. Quickstart Examples

```bash
# 1. Generate a starter multi-subject x multi-angle manifest
python3 out/expedition_8h_heads/spurt_rtx_runner.py init-manifest \
  --out out/expedition_8h_heads/sample_manifest.json

# 2. Instant 5-second local Apple M4 Metal check ($0.00, uses tools/gpu_lock.sh + target/lab/loft)
python3 out/expedition_8h_heads/spurt_rtx_runner.py local-m4 \
  --manifest out/expedition_8h_heads/sample_manifest.json

# 3. Preview Vast.ai RTX spurt plan completely offline (0 API calls, 0 GPU rented)
python3 out/expedition_8h_heads/spurt_rtx_runner.py spurt \
  --manifest out/expedition_8h_heads/sample_manifest.json \
  --max-usd 1.50 --gpu-filter "RTX 4080S|RTX 4090" --dry-run

# 4. Run live RTX spurt (auto-destroys & verifies 0 active / $0.00/hr in finally:)
python3 out/expedition_8h_heads/spurt_rtx_runner.py spurt \
  --manifest out/expedition_8h_heads/sample_manifest.json \
  --max-usd 1.50 --gpu-filter "RTX 4080S|RTX 4090" \
  --table-dir out/aaa_hero_unified/tables --table-dir out/tier_pyramid_v1

# 5. Check live burn rate or emergency burn-down to 0 active ($0.00/hr)
python3 out/expedition_8h_heads/spurt_rtx_runner.py status
python3 out/expedition_8h_heads/spurt_rtx_runner.py teardown-all
```

---

## 4. Verification Receipts (Offline, 0 Cloud GPUs Rented)

All checks executed locally with zero network or GPU rentals:
- `python3 -m py_compile out/expedition_8h_heads/spurt_rtx_runner.py`
- `chmod +x out/expedition_8h_heads/spurt_rtx_runner.py`
- `--help` on top-level CLI and all 5 subcommands (`spurt`, `local-m4`, `status`, `teardown-all`, `init-manifest`)
- Offline `--dry-run` on `spurt`, `local-m4`, `teardown-all`, and `status --offline` using a generated multi-subject × multi-angle manifest
- In-process unit assertions verifying `filter_and_rank_offers` (16376 MiB RTX 4080S accepted, unverified/over-budget/wrong-GPU rejected) and `try/finally` teardown on simulated crash (`KeyboardInterrupt`) verifying `0` active instances.
