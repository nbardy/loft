//! `loft wgsl-check`: validate standalone `.wgsl` modules and `//@import` graphs via `loft-passes`.
use crate::budget::Failure;
use loft_ir::GpuFeatures;
use loft_passes::naga_link::{WgslCheckReport, check_wgsl_file};
use serde_json::json;
use std::{collections::BTreeSet, fs, path::{Path, PathBuf}};

const USAGE: &str = "usage: loft wgsl-check [--json] [--forbid-holes] [--features LIST] FILE_OR_DIR ...";

/// Validate standalone WGSL files or directories recursively.
pub fn run(args: &[String]) -> Result<(), Failure> {
    let (mut as_json, mut forbid_holes, mut features) = (false, false, GpuFeatures::empty());
    let mut inputs: Vec<PathBuf> = Vec::new();
    let mut i = 0;
    while i < args.len() {
        let arg = &args[i];
        if arg == "--json" {
            as_json = true;
            i += 1;
        } else if arg == "--forbid-holes" {
            forbid_holes = true;
            i += 1;
        } else if arg == "--features" {
            let list = args
                .get(i + 1)
                .filter(|v| !v.starts_with('-'))
                .ok_or_else(|| Failure::Usage("--features requires a comma-separated feature list".into()))?;
            features |= parse_features(list)?;
            i += 2;
        } else if let Some(list) = arg.strip_prefix("--features=") {
            features |= parse_features(list)?;
            i += 1;
        } else if arg.starts_with('-') {
            return Err(Failure::Usage(USAGE.into()));
        } else {
            inputs.push(PathBuf::from(arg));
            i += 1;
        }
    }
    if inputs.is_empty() {
        return Err(Failure::Usage(USAGE.into()));
    }

    let mut files = BTreeSet::new();
    for input in &inputs {
        if input.is_dir() {
            collect_wgsl_files(input, &mut files)
                .map_err(|e| Failure::Usage(format!("{}: {e}", input.display())))?;
        } else {
            files.insert(input.clone());
        }
    }
    if files.is_empty() {
        return Err(Failure::Usage("no `.wgsl` files found in the specified path(s)".into()));
    }

    let mut reports: Vec<WgslCheckReport> = Vec::with_capacity(files.len());
    let mut failed = 0usize;
    for path in files {
        let report = check_wgsl_file(&path, features, forbid_holes);
        if !report.ok {
            failed += 1;
        }
        reports.push(report);
    }

    if as_json {
        let payload = json!({
            "ok": failed == 0,
            "checked": reports.len(),
            "failed": failed,
            "files": &reports,
        });
        let text = serde_json::to_string_pretty(&payload).map_err(|e| Failure::Usage(e.to_string()))?;
        println!("{text}");
    } else {
        for r in &reports {
            if r.ok {
                let abi_short = r.abi_hash.get(..12).unwrap_or(&r.abi_hash);
                println!("OK {} (entries: [{}], abi: {abi_short})", r.path, r.entry_points.join(", "));
            } else {
                println!("FAIL {}\n{}", r.path, r.error.as_deref().unwrap_or("unknown validation error"));
            }
        }
    }

    if failed > 0 {
        return Err(Failure::Compile(format!("{failed} of {} WGSL file(s) failed validation", reports.len())));
    }
    Ok(())
}

fn parse_features(list: &str) -> Result<GpuFeatures, Failure> {
    let trimmed = list.trim();
    if trimmed.is_empty() {
        return Err(Failure::Usage("--features requires at least one feature name".into()));
    }
    let mut flags = GpuFeatures::empty();
    for raw in trimmed.split(',') {
        let token = raw.trim();
        if token.is_empty() {
            return Err(Failure::Usage(format!("empty entry in `--features {list}`")));
        }
        match token.to_ascii_lowercase().as_str() {
            "portable" | "none" => {}
            "all" => flags |= GpuFeatures::all(),
            "f16" => flags |= GpuFeatures::F16,
            "subgroups" | "subgroup" => flags |= GpuFeatures::SUBGROUPS,
            "float32_atomics" | "float32-atomics" | "f32_atomics" => flags |= GpuFeatures::FLOAT32_ATOMICS,
            "coop_matrix" | "coop-matrix" => flags |= GpuFeatures::COOP_MATRIX,
            "ray_query" | "ray-query" => flags |= GpuFeatures::RAY_QUERY,
            "bindless_textures" | "bindless-textures" => flags |= GpuFeatures::BINDLESS_TEXTURES,
            "int_atomics" | "int-atomics" => flags |= GpuFeatures::INT_ATOMICS,
            "timestamps" => flags |= GpuFeatures::TIMESTAMPS,
            "pipeline_cache" | "pipeline-cache" => flags |= GpuFeatures::PIPELINE_CACHE,
            "multi_draw_indirect" | "multi-draw-indirect" => flags |= GpuFeatures::MULTI_DRAW_INDIRECT,
            "packed_int8_dot" | "packed-int8-dot" => flags |= GpuFeatures::PACKED_INT8_DOT,
            other => {
                return Err(Failure::Usage(format!(
                    "unknown WGSL feature `{other}`; expected f16, subgroups, float32_atomics, coop_matrix, ray_query, bindless_textures, all, or portable"
                )));
            }
        }
    }
    Ok(flags)
}

fn collect_wgsl_files(dir: &Path, out: &mut BTreeSet<PathBuf>) -> std::io::Result<()> {
    for entry in fs::read_dir(dir)? {
        let path = entry?.path();
        if path.is_dir() {
            collect_wgsl_files(&path, out)?;
        } else if path.is_file() && path.extension().is_some_and(|e| e.eq_ignore_ascii_case("wgsl")) {
            out.insert(path);
        }
    }
    Ok(())
}
