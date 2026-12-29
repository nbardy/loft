# Helium-20: Expedition Verification & Red-Line QA Audit Script

Reusable, zero-pip (stdlib + Pillow + NumPy only), CPU-only verification script:
- Script: [audit_expedition.py](file:///Users/nicholasbardy/git/loft/out/expedition_4h_nature/audit_expedition.py)

## What It Verifies

1. **Red-Line `crates/` Gate:** Runs `git diff --name-only HEAD -- crates/` and asserts strictly empty output (`0 LOC` modified in `crates/`). Also lists any untracked files under `crates/`.
2. **Static CLI Gates (`ravine_loft`, `north_shore_v7`, `fern_bank`):**
   - Runs `target/lab/loft wgsl-check --forbid-holes --json` across all `use wgsl` entries parsed from each scene's `.loft` file and asserts `ok: true`, `failed: 0`.
   - Runs `target/lab/loft check --offline --json --precision f32` on each scene and asserts:
     - `ok: true` and `exit_code == 0`
     - `100%` of passes have `det: true`
     - `0 B` workgroup shared memory (`max_workgroup_shmem_bytes == 0`)
     - `<= 6` storage buffers/stage (configurable via `--max-storage`)
3. **Transitive LOC Unions:** Walks `.loft` (`use wgsl`, `use`, `import`), WGSL (`//@import`), and `wgsl-check` import lists to report deduplicated `file_count`, `raw_loc`, `nonblank_loc`, `unique_raw_lines`, `unique_nonblank_lines`, and `scenes/` vs `stdlib/` buckets per scene and as a combined union across all scenes.
4. **Native-Resolution Image Diagnostics:** Uses the exact formulas from [build_scorecard.py](file:///Users/nicholasbardy/git/loft/out/ravine_north_shore_goal/build_scorecard.py) (zero resizing): `mean_luma`, `p05/p95`, `Black<3%`, `White>97%`, `Foliage%`, `Warm%`, `Emerald%`, `sharpness` (gradient RMS), `entropy_bits` (8×8×8 RGB Shannon entropy), and `file_sha256` / `pixel_sha256` repeatability against `--repeat-dir` or `--baseline-json`.

## Usage

```bash
# Static gates + crates/ red-line + transitive LOC union
python3 out/expedition_4h_nature/audit_expedition.py \
  --json-out out/expedition_4h_nature/logs/audit_static.json

# Include native-resolution image diagnostics and SHA-256 repeatability check
python3 out/expedition_4h_nature/audit_expedition.py \
  --images out/expedition_4h_nature/renders_a \
  --repeat-dir out/expedition_4h_nature/renders_b \
  --strict-images \
  --json-out out/expedition_4h_nature/logs/audit_full.json

# Compare against a prior run's SHA-256 hashes
python3 out/expedition_4h_nature/audit_expedition.py \
  --images out/expedition_4h_nature/renders \
  --baseline-json out/expedition_4h_nature/logs/audit_baseline.json
```

## Notes

- Exits `0` when all assertions pass, `1` if any red-line/static/repeatability check fails, `2` if the `loft` binary is missing.
- Pillow and NumPy are lazy-imported only when `--images` is passed, so static/red-line/LOC audits work with bare stdlib `python3`.
- No `.wgsl`, `.loft`, or `.rs` files are modified; no GPU commands are invoked.
