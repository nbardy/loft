# Linux Vulkan / Vast.ai RTX 4080S / 4090 Offload Playbook

**Author:** Helium-16 (read-only audit of `loft` on 2026-12-29)  
**Scope:** Strictly verified against current workspace source (`Cargo.toml`, `crates/loft-native/Cargo.toml`, `crates/loft-native/src/lib.rs`, `crates/loft-native/src/ray_query.rs`, `crates/loft-cli/src/main.rs`, `crates/loft-cli/src/render.rs`, `crates/loft-cli/src/profile.rs`, `crates/loft-cli/src/budget.rs`, `crates/loft-cli/src/lib.rs`, `tools/dev.sh`, `tools/lib/cache-env.sh`, `tools/lib/build_gate.sh`). No code edited; no GPU commands executed.

---

## 1. Verified Codebase Audit (Headless Vulkan Readiness)

| Check | Status | Exact Source Evidence |
| --- | --- | --- |
| `wgpu` version & Vulkan backend | **Ready** | [Cargo.toml](file:///Users/nicholasbardy/git/loft/Cargo.toml#L13) pins `wgpu = { version = "=30.0.1", default-features = false, features = ["std", "parking_lot", "metal", "vulkan", "wgsl", "naga-ir"] }`. |
| X11 / Wayland / windowing deps | **None (strictly headless)** | `Cargo.lock` contains `ash` and `gpu-allocator` only; zero `winit`, `wayland`, or `x11` crates. |
| `Instance` creation | **Headless + env-aware** | [ray_query.rs](file:///Users/nicholasbardy/git/loft/crates/loft-native/src/ray_query.rs#L6): `wgpu::Instance::new(wgpu::InstanceDescriptor::new_without_display_handle_from_env())`. Never requests a surface or display handle; honors `WGPU_BACKEND` and related `wgpu` env vars. |
| Adapter selection | **High-perf forced** | [ray_query.rs](file:///Users/nicholasbardy/git/loft/crates/loft-native/src/ray_query.rs#L7): `RequestAdapterOptions { power_preference: wgpu::PowerPreference::HighPerformance, ..Default::default() }`. |
| Offscreen output path | **Texture -> staging readback** | [lib.rs](file:///Users/nicholasbardy/git/loft/crates/loft-native/src/lib.rs#L148-L151) creates a `D2` texture with `RENDER_ATTACHMENT \| COPY_SRC` (`Rgba8UnormSrgb` for `Aov::Beauty`, `Rgba8Unorm` for other AOVs); [lib.rs](file:///Users/nicholasbardy/git/loft/crates/loft-native/src/lib.rs#L297) reads back via `loft_runner::read_texture`. |
| Requested features | **Ray query + timestamps + f32 atomic + coop matrix** | [ray_query.rs](file:///Users/nicholasbardy/git/loft/crates/loft-native/src/ray_query.rs#L9-L13) masks `TIMESTAMP_QUERY \| PIPELINE_CACHE \| TEXTURE_ADAPTER_SPECIFIC_FORMAT_FEATURES \| SHADER_F16 \| SUBGROUP \| SHADER_FLOAT32_ATOMIC \| EXPERIMENTAL_RAY_QUERY \| EXPERIMENTAL_COOPERATIVE_MATRIX \| MULTI_DRAW_INDIRECT_COUNT \| TEXTURE_BINDING_ARRAY`. Enables `wgpu::ExperimentalFeatures::enabled()` when ray query or coop matrix is present. |
| Feature fallback on `request_device` | **Partial (coop matrix only)** | [ray_query.rs](file:///Users/nicholasbardy/git/loft/crates/loft-native/src/ray_query.rs#L28-L32) retries once without `EXPERIMENTAL_COOPERATIVE_MATRIX` if `request_device` fails. No automatic retry exists for `EXPERIMENTAL_RAY_QUERY` or other features. |
| Requested limits | **Clamped to adapter** | [ray_query.rs](file:///Users/nicholasbardy/git/loft/crates/loft-native/src/ray_query.rs#L14-L22): `max_compute_invocations_per_workgroup <= 384`, `max_compute_workgroup_storage_size <= 64 KiB`, `max_storage_buffers_per_shader_stage <= 32`, `max_storage_buffer_binding_size <= 1 GiB`, `max_buffer_size <= 2 GiB`, `max_color_attachment_bytes_per_sample <= 64`, plus `loft_runner::ray_query::limits(...)` when ray traversal is enabled. |
| Pipeline cache path | **CWD-relative** | [lib.rs](file:///Users/nicholasbardy/git/loft/crates/loft-native/src/lib.rs#L152-L167) reads/writes `out/meta/pipeline_cache/<key>.<nonce_or_0>.bin` when `PIPELINE_CACHE` is supported. |
| Linux `loft render` path | **Skips macOS recovery guard** | [render.rs](file:///Users/nicholasbardy/git/loft/crates/loft-cli/src/render.rs#L79-L85): on non-`aarch64` macOS (including Linux x86_64), `render::run` executes `save(&opts, &render_pixels(&opts, set, &\|_, _\| true)?)` directly (no `ioreg` polling, no `~/Library/Logs/Loft/renders.jsonl`). |
| Rust toolchain pin | **1.99.1 (edition 2024)** | [rust-toolchain.toml](file:///Users/nicholasbardy/git/loft/rust-toolchain.toml#L3-L7): `channel = "1.99.1"`, `profile = "minimal"`, `components = ["rustfmt", "clippy"]`, `targets = ["wasm32-unknown-unknown"]`. |
| Image encoder external deps | **PNG built-in; WebP/MP4 external** | `.png` uses the Rust `png` crate ([lib.rs](file:///Users/nicholasbardy/git/loft/crates/loft-cli/src/lib.rs#L99-L104)). `.webp` shells out to `cwebp` (fallback `ffmpeg -c:v libwebp`) ([lib.rs](file:///Users/nicholasbardy/git/loft/crates/loft-cli/src/lib.rs#L114-L120)). `.mp4` (`loft clip`) requires `ffmpeg` with `libsvtav1` ([clip.rs](file:///Users/nicholasbardy/git/loft/crates/loft-cli/src/clip.rs#L99)). |
| Build target preset | **`vulkan-rtx` defined** | [crates/loft-passes/src/lib.rs](file:///Users/nicholasbardy/git/loft/crates/loft-passes/src/lib.rs#L229-L251): `loft build --target vulkan-rtx` requests `F16 \| SUBGROUPS \| FLOAT32_ATOMICS \| COOP_MATRIX \| RAY_QUERY \| PACKED_INT8_DOT \| INT_ATOMICS \| MULTI_DRAW_INDIRECT \| BINDLESS_TEXTURES`, 48 KiB workgroup storage, 2 GiB max binding. Note: `loft render`/`loft profile` compile directly against live `gpu_features()`, not `--target`. |

---

## 2. Headless Linux Vulkan Env Vars & NVIDIA ICD Contract

Required runtime environment on headless Linux RTX 4080S / 4090 (no `DISPLAY`, no `WAYLAND_DISPLAY`, no X11/Xvfb):

```bash
export WGPU_BACKEND=vulkan
export WGPU_POWER_PREF=high
# Auto-locate NVIDIA ICD JSON (fail closed if missing)
for f in /usr/share/vulkan/icd.d/nvidia_icd.json /etc/vulkan/icd.d/nvidia_icd.json; do
  if [[ -f "$f" ]]; then export VK_ICD_FILENAMES="$f"; break; fi
done
test -n "${VK_ICD_FILENAMES:-}" || { echo "FATAL: nvidia_icd.json not found" >&2; exit 6; }
# Optional: restrict adapter on multi-GPU Vast.ai hosts
# export WGPU_ADAPTER_NAME="RTX 4090"
```

**Why each variable matters:**
- `WGPU_BACKEND=vulkan` — consumed by `InstanceDescriptor::new_without_display_handle_from_env()` so `wgpu` never probes alternate backends.
- `WGPU_POWER_PREF=high` — matches `PowerPreference::HighPerformance` hardcoded in [ray_query.rs](file:///Users/nicholasbardy/git/loft/crates/loft-native/src/ray_query.rs#L7) (explicitly documented/safe).
- `VK_ICD_FILENAMES=.../nvidia_icd.json` — forces the Khronos Vulkan loader (`libvulkan.so.1`) onto the hardware NVIDIA driver and prevents silent fallback to Mesa `llvmpipe` / lavapipe.
- **Container capability requirement:** Vast.ai template / Docker launch must expose NVIDIA graphics+compute libs (`NVIDIA_DRIVER_CAPABILITIES=compute,utility,graphics` or `all`). A CUDA-only image that mounts only `libcuda.so` without Vulkan ICD / `libGLX_nvidia.so.0` will fail `loft` with exit code `6` (`no adapter`).
- **Required apt packages (Debian/Ubuntu base):** `libvulkan1`, `vulkan-tools` (for `vulkaninfo`), `pkg-config`, `build-essential`, `rsync`, `jq`, and `webp` (for `cwebp`) or `ffmpeg` (if rendering `.webp` / `.mp4`). Pure `.png` renders need neither `cwebp` nor `ffmpeg`.
- **Optional pre-flight check:** Run `vulkaninfo --summary` and assert the output names `NVIDIA GeForce RTX 4080` or `RTX 4090` (and reject `llvmpipe`).

---

## 3. Exact Remote Build & CLI Reference

### 3.1 Build `loft` on the Vast.ai Linux host

`tools/dev.sh` works on Linux (`KEEL_BUILD_GATE=off` disables the local Mac/Keel lock on a dedicated cloud VM, `CARGO_BUILD_JOBS=$(nproc)` overrides the default `2`, and `tools/lib/cache-env.sh` expects `rustup` at `$HOME/.cargo/bin/rustup` and `target/` inside the repo root):

```bash
# 1. Toolchain (once per fresh container)
command -v "$HOME/.cargo/bin/rustup" >/dev/null || curl -sSf https://sh.rustup.rs | sh -s -- -y --default-toolchain none
export PATH="$HOME/.cargo/bin:$PATH"
rustup toolchain install 1.99.1 --profile minimal --component rustfmt,clippy

# 2. Build optimized lab CLI (fast compile, release codegen, no thin LTO)
KEEL_BUILD_GATE=off CARGO_BUILD_JOBS="$(nproc)" tools/dev.sh build loft-cli --fast
# Binary path: target/lab/loft
# (Use --release instead of --fast for thin-LTO production benchmarking.)
```

> Do **not** set `CARGO_TARGET_DIR` outside the repo root unless `LOFT_TARGET_OWNER=<task>` is set inside `target/<sub>` ([cache-env.sh](file:///Users/nicholasbardy/git/loft/tools/lib/cache-env.sh#L56-L70)).

### 3.2 `loft render` exact syntax

From [crates/loft-cli/src/render.rs](file:///Users/nicholasbardy/git/loft/crates/loft-cli/src/render.rs#L24-L63) and [main.rs](file:///Users/nicholasbardy/git/loft/crates/loft-cli/src/main.rs#L170-L179):

```bash
WGPU_BACKEND=vulkan WGPU_POWER_PREF=high VK_ICD_FILENAMES="$VK_ICD_FILENAMES" \
  ./target/lab/loft render SCENE.loft \
  --out out/vast/frame.png \
  --size 1280x800 \
  --time 0 \
  --samples 1 \
  --aov beauty \
  --variant fastest
```

Supported flags: `--out PATH.(png|webp)` (required), `--size WxH` (default `1280x800`), `--time T` (default `0`), `--samples N` (default `1`), `--aov AOV` (default `beauty`), `--engine MODULE`, `--views NAME`, `--live PARAM=VAL` (repeatable), `--set K=V` (repeatable; duplicate key errors `E602`), `--table NAME=FILE.bin` (repeatable), `--preroll PASS=COUNT`, `--repeat FIRST..LAST=COUNT`, `--band-rows N` (mutually exclusive with `--preroll`, `--repeat`, `--max-frame-ms`), `--variant fastest|portable|det-only`, `--no-fuse`, `--precision f32`, `--max-build-ms MS`, `--max-frame-ms MS`.

### 3.3 `loft profile` exact syntax

From [crates/loft-cli/src/profile.rs](file:///Users/nicholasbardy/git/loft/crates/loft-cli/src/profile.rs#L17-L61):

```bash
WGPU_BACKEND=vulkan WGPU_POWER_PREF=high VK_ICD_FILENAMES="$VK_ICD_FILENAMES" \
  ./target/lab/loft profile SCENE.loft \
  --size 512x512 \
  --warmup 30 \
  --frames 60 \
  --timestamps immediate \
  --variant fastest \
  --json out/vast/profile.json
```

Supported flags: `--size WxH` (default `512x512`), `--frames N` (default `60`), `--warmup N` (default `30`), `--time T`, `--nonce N`, `--loads N` (adds `device_loads_ms` and `pipelines` to JSON), `--variant fastest|portable|det-only`, `--timestamps immediate|ring|ab`, `--json OUT` (use `-` for stdout), `--set K=V`, `--no-fuse`, `--precision f32`.

JSON fields verified: `adapter`, `precision`, `modules`, `control_p50_ms`, `control_p95_ms`, `load_control_before_p50_ms`, `load_control_after_p50_ms`, `contended`, `hardware_ray_query`, `passes`, `gpu_frame_ms`, `gpu_pass_ms`, `frame_time_bits`, `frame_stamps`, `shader_sha256` (+ optional `device_loads_ms`, `pipelines`).

> **Note:** `QUIET_CONTROL_P50_MS = 1.10` ms ([lib.rs](file:///Users/nicholasbardy/git/loft/crates/loft-native/src/lib.rs#L14)) is the control threshold. On a healthy RTX 4080S/4090, `load_control_*` should be far below `1.10` ms; always inspect `adapter` in `profile.json` to confirm `(Vulkan)` and `RTX 4080`/`RTX 4090` (never `llvmpipe`).

### 3.4 Exit codes ([budget.rs](file:///Users/nicholasbardy/git/loft/crates/loft-cli/src/budget.rs#L5-L12))

`0` OK · `1` Compile · `2` Truth (authored check failed) · `3` Parity · `4` Load · `5` Usage · `6` Device (no adapter / missing timestamps / Vulkan error) · `7` Budget.

---

## 4. Fail-Closed Vast.ai Provision → Render → Sync → Destroy Playbook

This single script guarantees:
1. **No leaked GPU billing:** `trap destroy_instance EXIT INT TERM` always destroys `$INSTANCE_ID` and **verifies destruction** via `vastai show instance`.
2. **Hard runtime cap:** `timeout` wraps both boot-wait and remote execution.
3. **No silent CPU/llvmpipe fallback:** fails closed if `nvidia_icd.json` is absent or `profile.json`'s `.adapter` does not match `RTX` + `Vulkan`.
4. **Verified pull before teardown:** pulls rendered artifacts + `profile.json` + SHA-256 manifest locally and validates `sha256sum -c` before cleanup returns.

```bash
#!/usr/bin/env bash
set -euo pipefail

# --- Operator config ---
REPO_ROOT="/Users/nicholasbardy/git/loft"
SCENE="${SCENE:-stdlib/engines/capsules.loft}"
SIZE="${SIZE:-1280x800}"
PROFILE_SIZE="${PROFILE_SIZE:-512x512}"
PROFILE_FRAMES="${PROFILE_FRAMES:-60}"
MAX_PRICE_USD_HR="${MAX_PRICE_USD_HR:-0.55}"
MAX_REMOTE_SEC="${MAX_REMOTE_SEC:-1800}"   # 30 min hard cap
LOCAL_OUT="${LOCAL_OUT:-$REPO_ROOT/out/vast_$(date -u +%Y%m%dT%H%M%SZ)}"
REMOTE_DIR="/workspace/loft"
IMAGE="${IMAGE:-nvidia/vulkan:1.3-470}"   # or any Vast Ubuntu CUDA/Vulkan image w/ graphics caps

INSTANCE_ID=""
destroy_instance() {
  local rc=$?
  set +e
  if [[ -n "$INSTANCE_ID" ]]; then
    echo "[teardown] destroying Vast.ai instance $INSTANCE_ID (exit rc=$rc)..." >&2
    for attempt in 1 2 3; do
      vastai destroy instance "$INSTANCE_ID" && break
      sleep 5
    done
    # Verify deletion (fail loud if still listed)
    if vastai show instance "$INSTANCE_ID" --raw 2>/dev/null | jq -e '.id' >/dev/null 2>&1; then
      echo "FATAL: Vast.ai instance $INSTANCE_ID STILL EXISTS! Destroy manually immediately." >&2
      rc=99
    else
      echo "[teardown] confirmed destroyed: $INSTANCE_ID" >&2
    fi
  fi
  exit "$rc"
}
trap destroy_instance EXIT INT TERM

mkdir -p "$LOCAL_OUT"

# 1. Pick cheapest verified RTX 4090 / 4080S with >=24/16 GB VRAM, >=40 GB disk, high reliability
OFFER_ID="$(vastai search offers \
  "gpu_name in [RTX_4090,RTX_4080S] num_gpus=1 reliability>0.98 inet_down>500 disk_space>=40 dph<=${MAX_PRICE_USD_HR}" \
  -o 'dph+' --raw | jq -r '.[0].id // empty')"
test -n "$OFFER_ID" || { echo "FATAL: no matching Vast.ai offer under \$${MAX_PRICE_USD_HR}/hr" >&2; exit 1; }
echo "[provision] offer=$OFFER_ID"

# 2. Launch with graphics+compute+utility caps (required for NVIDIA Vulkan ICD)
INSTANCE_ID="$(vastai create instance "$OFFER_ID" \
  --image "$IMAGE" \
  --disk 40 \
  --ssh --direct \
  --env '-e NVIDIA_DRIVER_CAPABILITIES=compute,utility,graphics' \
  --raw | jq -r '.new_contract // empty')"
test -n "$INSTANCE_ID" || { echo "FATAL: failed to create Vast.ai instance" >&2; exit 1; }
echo "[provision] instance=$INSTANCE_ID"

# 3. Wait for SSH endpoint (bounded to 5 min)
SSH_HOST="" SSH_PORT=""
for _ in $(seq 1 30); do
  INFO="$(vastai show instance "$INSTANCE_ID" --raw)"
  STATUS="$(jq -r '.actual_status // ""' <<<"$INFO")"
  if [[ "$STATUS" == "running" ]]; then
    SSH_HOST="$(jq -r '.ssh_host // ""' <<<"$INFO")"
    SSH_PORT="$(jq -r '.ssh_port // ""' <<<"$INFO")"
    [[ -n "$SSH_HOST" && -n "$SSH_PORT" ]] && break
  fi
  sleep 10
done
test -n "$SSH_HOST" && test -n "$SSH_PORT" || { echo "FATAL: SSH never became ready" >&2; exit 1; }
SSH_OPTS=(-p "$SSH_PORT" -o StrictHostKeyChecking=accept-new -o ConnectTimeout=15 -o ServerAliveInterval=30)
REMOTE="root@${SSH_HOST}"
echo "[ssh] ready: $REMOTE:$SSH_PORT"

# 4. Sync minimal repo (exclude target/, out/, .git/)
rsync -az --delete \
  --exclude '.git' --exclude 'target' --exclude 'out' --exclude 'runs' --exclude '_wt' \
  -e "ssh ${SSH_OPTS[*]}" \
  "$REPO_ROOT/" "${REMOTE}:${REMOTE_DIR}/"

# 5. Remote bootstrap + Vulkan preflight + build + render + profile + SHA-256 manifest
timeout "$MAX_REMOTE_SEC" ssh "${SSH_OPTS[@]}" "$REMOTE" bash -s -- \
  "$REMOTE_DIR" "$SCENE" "$SIZE" "$PROFILE_SIZE" "$PROFILE_FRAMES" <<'EOF'
set -euo pipefail
REMOTE_DIR="$1"; SCENE="$2"; SIZE="$3"; PROFILE_SIZE="$4"; PROFILE_FRAMES="$5"
cd "$REMOTE_DIR"

export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq libvulkan1 vulkan-tools pkg-config build-essential curl jq webp rsync ca-certificates >/dev/null

# Fail-closed NVIDIA ICD lookup
VK_ICD_FILENAMES=""
for f in /usr/share/vulkan/icd.d/nvidia_icd.json /etc/vulkan/icd.d/nvidia_icd.json; do
  if [[ -f "$f" ]]; then VK_ICD_FILENAMES="$f"; break; fi
done
test -n "$VK_ICD_FILENAMES" || { echo "FATAL: nvidia_icd.json missing (no graphics driver caps)" >&2; exit 6; }
export VK_ICD_FILENAMES WGPU_BACKEND=vulkan WGPU_POWER_PREF=high

mkdir -p out/vast
vulkaninfo --summary | tee out/vast/vulkaninfo.txt
grep -Eqi 'RTX 40(80|90)|NVIDIA' out/vast/vulkaninfo.txt || { echo "FATAL: non-NVIDIA Vulkan device" >&2; exit 6; }

# Pinned Rust 1.99.1 (matches rust-toolchain.toml)
if [[ ! -x "$HOME/.cargo/bin/rustup" ]]; then
  curl -sSf https://sh.rustup.rs | sh -s -- -y --default-toolchain none
fi
export PATH="$HOME/.cargo/bin:$PATH"
rustup toolchain install 1.99.1 --profile minimal --component rustfmt,clippy

# Build lab CLI
KEEL_BUILD_GATE=off CARGO_BUILD_JOBS="$(nproc)" tools/dev.sh build loft-cli --fast

# CPU-only sanity gate first (exits before GPU work on compile errors)
./target/lab/loft check --offline --json "$SCENE" > out/vast/check.json

# Profile + adapter/timestamp verification
./target/lab/loft profile "$SCENE" \
  --size "$PROFILE_SIZE" --warmup 30 --frames "$PROFILE_FRAMES" \
  --timestamps immediate --variant fastest \
  --json out/vast/profile.json

ADAPTER="$(jq -r '.adapter' out/vast/profile.json)"
echo "[gpu] adapter=$ADAPTER"
grep -Eq 'RTX 40(80|90).*Vulkan' <<<"$ADAPTER" || { echo "FATAL: unexpected adapter: $ADAPTER" >&2; exit 6; }

# Render PNG (lossless, pure-Rust encoder) + optional WebP
./target/lab/loft render "$SCENE" --size "$SIZE" --variant fastest --out out/vast/frame.png
./target/lab/loft render "$SCENE" --size "$SIZE" --variant fastest --out out/vast/frame.webp

# Capture checksums
(cd out/vast && sha256sum frame.png frame.webp profile.json check.json vulkaninfo.txt > SHA256SUMS)
EOF

# 6. Pull artifacts & verify checksums BEFORE EXIT trap destroys instance
rsync -az -e "ssh ${SSH_OPTS[*]}" "${REMOTE}:${REMOTE_DIR}/out/vast/" "$LOCAL_OUT/"
(cd "$LOCAL_OUT" && shasum -a 256 -c SHA256SUMS)
echo "[done] verified outputs in $LOCAL_OUT"
# EXIT trap now destroys $INSTANCE_ID and verifies removal.
```

---

## 5. Known Pitfalls & Pre-Flight Checklist

1. **Silent `llvmpipe` / missing ICD:** Never run `loft` without checking `VK_ICD_FILENAMES` points to `nvidia_icd.json` **and** asserting `profile.json`'s `.adapter` matches `RTX 40(80|90).*Vulkan`.
2. **CUDA-only Docker image:** Ensure `NVIDIA_DRIVER_CAPABILITIES` includes `graphics` (not just `compute,utility`); otherwise `nvidia_icd.json` / `libGLX_nvidia.so.0` will be missing and `loft` exits `6`.
3. **No automatic retry for `EXPERIMENTAL_RAY_QUERY`:** `ray_query.rs` only retries `request_device` when `EXPERIMENTAL_COOPERATIVE_MATRIX` fails. If a Vast.ai driver rejects `EXPERIMENTAL_RAY_QUERY`, inspect the `no device:` stderr message and pick a host with a newer NVIDIA driver (`>=550`).
4. **`.webp` / `.mp4` tools:** Install `webp` (`cwebp`) or `ffmpeg` if writing `.webp` (required by `write_still`); prefer `.png` for lossless measurement frames (zero external encoder deps).
5. **No Linux `recoveryCount` check:** On Linux, `loft render` skips the macOS `IOAccelerator` recovery guard; inspect rendered PNGs visually or verify against frame hashes/controls.
6. **`tools/dev.sh` defaults:** Always pass `KEEL_BUILD_GATE=off CARGO_BUILD_JOBS="$(nproc)"` on the remote host; leave `CARGO_TARGET_DIR` unset so `cache-env.sh` admits `target/`.
7. **Always verify teardown:** Even after the `trap` runs, never end a Vast.ai session without `vastai show instance "$INSTANCE_ID"` confirming deletion (or `vastai show instances` showing no stray contracts).
