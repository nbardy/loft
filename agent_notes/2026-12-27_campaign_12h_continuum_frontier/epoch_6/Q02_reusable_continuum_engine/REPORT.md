# Q02 · One schedule for a portrait and a zero-mesh world

**Offline checks and CPU replay passed. Metal parity, timing and promotion remain OPEN.** No GPU jobs ran. The [proof plate](q02_reusable_engine_proof.webp) shows the moving portrait at 1.25 s and the world at 0 s. Both come from native-resolution CPU executions of the staged shaders. Pixel comparisons used the lossless buffers before WebP encoding.

| Scene | Resolution | Deterministic passes | Peak storage including live | Workgroup memory | Metal p95 target |
|---|---:|---:|---:|---:|---:|
| [Portrait](portrait.loft) | 1024 × 1024 | 15/15 | 6 | 0 B | ≤8 ms per subject |
| [World](world.loft) | 1536 × 1024 | 6/6 | 5 | 0 B | ≤12 ms |

## Shared contract

Both scenes call `continuum(geometry,visibility,g::screen,g::present,..inputs)`. The [engine](stdlib/engines/continuum_hero_engine.loft) adapts the geometry callback from `realtime_aaa` and the visibility and resolve sequence from `dual_tlas_engine`. It passes the current frame to both callbacks and owns the only swapchain write. [Shared WGSL](stdlib/engines/resolve.wgsl) keeps the nearer depth, retains the incumbent on a tie, combines linear lighting and applies the display response. Callers provide resources, transport and numeric material parameters.

| Shared file | SHA-256 |
|---|---|
| Schedule | `60592c970e08ae606e55f2541e4d23ad7c6cebba0243d07c4cc452856bd8b4e0` |
| Resolve | `d6ca11d9fd154f05fd511f2e8b32169d174a3da3f9686ad9ede2123e855649f8` |

The [six-module manifest](stdlib/continuum/README.md) and [caller matrix](consumer_matrix.json) show at least two CPU callers per file. [Import and asset pins](imports.json) cover 49,381 shared source bytes. The V04 and M09 token scans found zero matches in shared code with comments excluded. All six modules own zero bindings. No tracked or Rust files were edited by Q02.

| Authored bytes | Read-only assets | Generated tables | Intermediate targets | Transient upper bound |
|---|---:|---:|---:|---:|
| Portrait | 109,168,172 | 72,428,116 | 44,564,480 | 116,992,596 |
| World | 139,984 | 66,761,632 | 0 | 66,761,632 |

The bound sums generated tables and targets without aliasing. It excludes the live block, swapchain and driver allocations. Keep the checkout layout intact. Both scenes read archived Epoch 5 inputs directly.

## Replay evidence

- [Portrait](portrait_replay.json) uses the E07 carrier. Age, melanin, cord and bone seed from R05 v2 records 0 and 3 condition the rank-12 corrective. The two resting states match E07 RGB8 and f32 depth hashes. At 1.25 s, 7,534 vertices moved by up to 0.4662 mm and 211 pixels received film. All three repeats changed zero bytes.
- [World](world_replay.json) refits 4,520 analytic supports and rebuilds eye, mirror and sun lists. K02’s private membrane shader remains a caller dependency. The only triangle covers the display. The first RGB and visibility hashes match K02. A repeat changed zero bytes. From 0 to 2.5 s direct membrane coverage fell from 131,483 to 23,683 pixels. All 768 forced exhaustive probes agreed with the tiled path.
- [M09](checks/m09_replay.json) matched all 21 dry, wet and cut linear hashes across seven specimens. Seven, eight and nine raw events produced unbalanced winding, four spans and overflow respectively. [D06](checks/d06_replay.json) matched four views byte for byte, including decoded motion and visibility.
- [Offline checks](checks/wgsl.json) passed all ten WGSL roots with holes forbidden. [Eight additional callers](checks/witnesses.json) passed original and staged offline checks. M05, C05 and R04 preserve the input tables, shader ABI, body and static plan. Stale sockets, incorrect units, duplicate fields and a corrupt pin were rejected.

A separate [downstream snapshot](checks/downstream/sources.sha256) passed [WGSL validation](checks/downstream/wgsl.json) and offline checks. [F05](checks/downstream/f05.json) uses the same engine file through a symlink and directly imports section and resolve. [D08](checks/downstream/d08.json) uses byte-identical local copies of load, implicit, corrective and resolve. Neither snapshot counts toward the CPU replay minimum.

## Reproduction

Run these offline checks from the checkout root. [Compiled hashes](checks/compiled.json) cover the per-frame passes for each arm, excluding M05’s two load-only passes. The emitted shaders match the originals for all three migration arms. The scorer rejected a contended historical trace, a short block and repeated timestamps.

```bash
Q=out/campaign_12h_continuum_frontier/epoch_6/Q02_reusable_continuum_engine
bash "$Q/check.sh"
bash "$Q/cpu.sh" score.py --offline
bash "$Q/cpu.sh" verify.py
```

To regenerate the CPU evidence, run each script through the same light slot.

```bash
for job in witnesses.py replay_portrait.py replay_world.py replay_d06.py replay_m09.py plate.py verify.py
do
  bash "$Q/cpu.sh" "$job" || exit 1
done
```

## Metal commands for the orchestrator

Run capture first. The current host policy is `shared` with exclusive jobs paused. Run the two timing commands only in a window that admits `--zero-contention`. Warm the Apple M4 before the first load control, confirm two controls agree and retain all attempts. The [launcher](metal.sh) records exact argv, hashes, PNGs, raw timestamps and host receipts under unique Q02 `metal/` directories.

```bash
Q=out/campaign_12h_continuum_frontier/epoch_6/Q02_reusable_continuum_engine
bash "$Q/metal.sh" capture &&
bash "$Q/metal.sh" profile &&
bash "$Q/metal.sh" migration
```

| Arm | Overrides | Cap |
|---|---|---:|
| elba | `clay=0 light=0 speech=0 subject=0 yaw=28` | 8 ms |
| elder78 | `clay=0 light=.86 speech=0 subject=2 yaw=8` | 8 ms |
| k02_world | `clay=0 phase=.5 sun_angle=0 unfurl=1` | 12 ms |
| M05 / C05 / R04 | [Pinned migration settings](metal.sh) | 10 / 12 / 12 ms |

Capture compares lossless repeats plus original and staged migration PNGs at 1.25 s using explicit `--live` values. Share the two portrait timing receipts with Q01. Each timing command runs three interleaved blocks per arm through `tools/gpu_lock.sh --zero-contention --cpu-cores 1` using f32, det-only, immediate timestamps, 30 warmups and 300 moving frames at 60 Hz. Profiles use `--set` with no fixed time.

[Scoring](score.py) takes the median of three unrounded rank-285 frame envelopes per arm. Every arm must meet its own cap. Both controls must lie in (0, 1.10] ms with both contention flags false, no overlapping PIDs, complete distinct timestamps and matching ordered shader hashes. A missing or invalid block leaves the result open. Device-level module promotion still requires matching outputs from two independent callers.
