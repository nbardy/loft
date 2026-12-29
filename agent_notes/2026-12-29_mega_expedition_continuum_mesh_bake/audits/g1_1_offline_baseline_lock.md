# Gate G1.1 Offline Baseline Lock

- **Timestamp (UTC):** `2026-12-29T02:12:45Z`
- **Role:** Helium-31 — Gate G1.1 Offline Baseline Auditor (CPU-only, read-only on source code)
- **HEAD Commit:** `72e1bb98` (`Merge branch 'study/fern-bank-1229'`)
- **Binary:** `/Users/nicholasbardy/git/loft/target/lab/loft` (built Dec 21 23:35, 17,385,904 B)
- **Command:** `python3 out/expedition_4h_nature/audit_expedition.py --scenes ravine_loft north_shore_v7 fern_bank --json-out agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/audits/g1_1_offline_baseline_lock.json`
- **Full Raw JSON:** [g1_1_offline_baseline_lock.json](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/audits/g1_1_offline_baseline_lock.json)
- **Exit Code:** `1` (**OVERALL: FAIL**)

## 1. Red-Line Gate: `git diff --stat crates/`

Status: **FAIL** (2 tracked files modified vs `HEAD`, 0 untracked files under `crates/`).

```text
 crates/loft-passes/src/cache.rs | 355 +++++++++++++++++++++++++++++++++++++---
 crates/loft-passes/src/lib.rs   |   2 +-
 2 files changed, 334 insertions(+), 23 deletions(-)
```

> These modifications were already present in the working tree before this read-only audit; no source files were edited.

## 2. Offline Static Gates & Exact Transitive LOC

| Scene | Status | `wgsl-check --forbid-holes` | Modules | Passes | `det: true` | `shmem_bytes` | Max Storage / Stage (limit 6) | VRAM Tables (MiB) | Max Binding (MiB) | Diags | Files | Raw LOC | Nonblank LOC | Unique Nonblank | Buckets (files / nonblank) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| `ravine_loft` (`scenes/ravine_loft/ravine_loft.loft`) | **PASS** | **PASS** (3/3, rc=0) | 18 | 18 | **18/18** (100.0%) | `0` B | `2` | 2.48 | 2.25 | 0 | 20 | 5,116 | 4,728 | 4,063 | `scenes`: 7f/1,344nb · `stdlib`: 13f/3,384nb |
| `north_shore_v7` (`scenes/north_shore_v7/north_shore_v7.loft`) | **PASS** | **PASS** (3/3, rc=0) | 18 | 18 | **18/18** (100.0%) | `0` B | `2` | 4.35 | 3.87 | 0 | 18 | 4,920 | 4,585 | 3,939 | `scenes`: 5f/1,792nb · `stdlib`: 13f/2,793nb |
| `fern_bank` (`scenes/fern_bank/main.loft`) | **FAIL** | **PASS** (4/4, rc=0) | 34 | 38 | **38/38** (100.0%) | `0` B | **`7`** (`photograph` > 6) | 296.62 | 127.92 | 0 | 43 | 9,559 | 9,149 | 7,992 | `scenes`: 19f/4,082nb · `stdlib`: 24f/5,067nb |
| **Combined Union (all 3)** | INFO | 10/10 entries OK | — | — | 74/74 (100.0%) | `0` B | `7` | — | — | 0 | **67** | **16,069** | **15,285** | **13,210** | `scenes`: 31f/7,218nb · `stdlib`: 36f/8,067nb |

### Gate Findings / Blockers

1. **`crates/` red-line gate FAIL:** 2 files modified vs `HEAD` (`crates/loft-passes/src/cache.rs`, `crates/loft-passes/src/lib.rs`, `+334/-23`).
2. **`fern_bank` storage-buffer cap FAIL:** `loft check --offline --json --precision f32` itself returned `cli_ok=true`, `exit_code=0`, 0 diagnostics, but pass `photograph` binds **7** storage buffers per stage (exceeds `--max-storage 6` by 1).
3. **`wgsl-check --forbid-holes`:** **PASS** on all 3 scenes (0 holes / 0 failures across 10 entry files; 0 missing transitive refs).
4. **Determinism & shared memory:** All **74/74** passes report `det: true` and `0` B workgroup shared memory.
5. **Images:** Not audited in this offline CPU-only pass (`images.count = 0`).

### `wgsl-check` Entry Files

- **`ravine_loft` (3/3):** `stdlib/materials/habitat_bake.wgsl`, `stdlib/lighting/canopy_bake.wgsl`, `scenes/ravine_loft/ravine_loft.wgsl`
- **`north_shore_v7` (3/3):** `stdlib/materials/habitat_bake.wgsl`, `stdlib/lighting/canopy_bake.wgsl`, `scenes/north_shore_v7/world_passes.wgsl`
- **`fern_bank` (4/4):** `scenes/fern_bank/grow.wgsl`, `scenes/fern_bank/transport.wgsl`, `scenes/fern_bank/surface.wgsl`, `scenes/fern_bank/water.wgsl`

## 3. Baseline Lock JSON Summary

Per-file LOC lists are stored in [g1_1_offline_baseline_lock.json](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/audits/g1_1_offline_baseline_lock.json).

```json
{
  "gate": "G1.1_offline_baseline_lock",
  "timestamp_utc": "2026-12-29T02:12:45Z",
  "head": "72e1bb98",
  "loft_bin": "target/lab/loft",
  "max_storage_limit": 6,
  "ok": false,
  "red_line_crates": {
    "ok": false,
    "changed_count": 2,
    "untracked_count": 0,
    "changed_files": [
      "crates/loft-passes/src/cache.rs",
      "crates/loft-passes/src/lib.rs"
    ],
    "diff_stat": "2 files changed, 334 insertions(+), 23 deletions(-)"
  },
  "scenes": [
    {
      "scene": "ravine_loft",
      "loft_path": "scenes/ravine_loft/ravine_loft.loft",
      "ok": true,
      "wgsl_check": { "ok": true, "checked": 3, "failed": 0, "rc": 0 },
      "loft_check": {
        "cli_ok": true,
        "modules": 18,
        "passes": 18,
        "det_passes": 18,
        "det_pct": 100.0,
        "max_workgroup_shmem_bytes": 0,
        "max_storage_per_stage": 2,
        "over_storage_passes": [],
        "vram_tables_mib": 2.48,
        "max_binding_mib": 2.25,
        "diagnostics_count": 0,
        "elapsed_ms": 375.59
      },
      "loc": {
        "file_count": 20,
        "raw_loc": 5116,
        "nonblank_loc": 4728,
        "unique_raw_lines": 4086,
        "unique_nonblank_lines": 4063,
        "missing_refs": []
      }
    },
    {
      "scene": "north_shore_v7",
      "loft_path": "scenes/north_shore_v7/north_shore_v7.loft",
      "ok": true,
      "wgsl_check": { "ok": true, "checked": 3, "failed": 0, "rc": 0 },
      "loft_check": {
        "cli_ok": true,
        "modules": 18,
        "passes": 18,
        "det_passes": 18,
        "det_pct": 100.0,
        "max_workgroup_shmem_bytes": 0,
        "max_storage_per_stage": 2,
        "over_storage_passes": [],
        "vram_tables_mib": 4.35,
        "max_binding_mib": 3.87,
        "diagnostics_count": 0,
        "elapsed_ms": 309.85
      },
      "loc": {
        "file_count": 18,
        "raw_loc": 4920,
        "nonblank_loc": 4585,
        "unique_raw_lines": 3958,
        "unique_nonblank_lines": 3939,
        "missing_refs": []
      }
    },
    {
      "scene": "fern_bank",
      "loft_path": "scenes/fern_bank/main.loft",
      "ok": false,
      "failures": ["storage buffers/stage 7 > limit 6"],
      "wgsl_check": { "ok": true, "checked": 4, "failed": 0, "rc": 0 },
      "loft_check": {
        "cli_ok": true,
        "modules": 34,
        "passes": 38,
        "det_passes": 38,
        "det_pct": 100.0,
        "max_workgroup_shmem_bytes": 0,
        "max_storage_per_stage": 7,
        "over_storage_passes": [{ "label": "photograph", "storage_buffers": 7 }],
        "vram_tables_mib": 296.62,
        "max_binding_mib": 127.92,
        "diagnostics_count": 0,
        "elapsed_ms": 848.84
      },
      "loc": {
        "file_count": 43,
        "raw_loc": 9559,
        "nonblank_loc": 9149,
        "unique_raw_lines": 8027,
        "unique_nonblank_lines": 7992,
        "missing_refs": []
      }
    }
  ],
  "combined_loc_union": {
    "file_count": 67,
    "raw_loc": 16069,
    "nonblank_loc": 15285,
    "unique_raw_lines": 13273,
    "unique_nonblank_lines": 13210,
    "by_bucket": {
      "scenes": { "files": 31, "raw_loc": 7359, "nonblank_loc": 7218 },
      "stdlib": { "files": 36, "raw_loc": 8710, "nonblank_loc": 8067 }
    }
  }
}
```
