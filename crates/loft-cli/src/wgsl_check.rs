//! `loft wgsl-check`: validate standalone `.wgsl` modules and `//@import` graphs via `loft-passes`.
use crate::{budget::Failure, collect_files_with_ext};
use loft_ir::GpuFeatures;
use loft_passes::naga_link::{WgslCheckReport, check_wgsl_file};
use serde_json::json;
use std::{collections::BTreeSet, path::PathBuf};

const USAGE: &str = "usage: loft wgsl-check [--json] [--forbid-holes] [--features LIST] FILE_OR_DIR ...";

/// Validate standalone WGSL files or directories recursively.
pub fn run(args: &[String]) -> Result<(), Failure> {
    let (mut as_json, mut forbid_holes, mut features, mut inputs, mut i) = (false, false, GpuFeatures::empty(), Vec::new(), 0);
    while i < args.len() {
        let arg = &args[i];
        if arg == "--json" { as_json = true; }
        else if arg == "--forbid-holes" { forbid_holes = true; }
        else if arg == "--features" {
            let list = args.get(i + 1).filter(|v| !v.starts_with('-')).ok_or_else(|| Failure::Usage("--features requires a comma-separated feature list".into()))?;
            features |= parse_features(list)?; i += 1;
        } else if let Some(list) = arg.strip_prefix("--features=") { features |= parse_features(list)?; }
        else if arg.starts_with('-') { return Err(Failure::Usage(USAGE.into())); }
        else { inputs.push(PathBuf::from(arg)); }
        i += 1;
    }
    if inputs.is_empty() { return Err(Failure::Usage(USAGE.into())); }
    let mut files = BTreeSet::new();
    for input in &inputs {
        if input.is_dir() {
            let mut found = Vec::new();
            collect_files_with_ext(input, "wgsl", &mut found).map_err(|e| Failure::Usage(format!("{}: {e}", input.display())))?;
            files.extend(found);
        } else { files.insert(input.clone()); }
    }
    if files.is_empty() { return Err(Failure::Usage("no `.wgsl` files found in the specified path(s)".into())); }
    let (mut reports, mut failed) = (Vec::<WgslCheckReport>::with_capacity(files.len()), 0usize);
    for path in files { let r = check_wgsl_file(&path, features, forbid_holes); failed += usize::from(!r.ok); reports.push(r); }
    if as_json {
        let payload = json!({ "ok": failed == 0, "checked": reports.len(), "failed": failed, "files": &reports });
        println!("{}", serde_json::to_string_pretty(&payload).map_err(|e| Failure::Usage(e.to_string()))?);
    } else {
        for r in &reports {
            if r.ok { println!("OK {} (entries: [{}], abi: {})", r.path, r.entry_points.join(", "), r.abi_hash.get(..12).unwrap_or(&r.abi_hash)); }
            else { println!("FAIL {}\n{}", r.path, r.error.as_deref().unwrap_or("unknown validation error")); }
        }
    }
    if failed > 0 { Err(Failure::Compile(format!("{failed} of {} WGSL file(s) failed validation", reports.len()))) } else { Ok(()) }
}

fn parse_features(list: &str) -> Result<GpuFeatures, Failure> {
    let trimmed = list.trim();
    if trimmed.is_empty() { return Err(Failure::Usage("--features requires at least one feature name".into())); }
    let mut flags = GpuFeatures::empty();
    for raw in trimmed.split(',') {
        let tok = raw.trim();
        if tok.is_empty() { return Err(Failure::Usage(format!("empty entry in `--features {list}`"))); }
        match tok.to_ascii_lowercase().as_str() {
            "portable" | "none" => {} "all" => flags |= GpuFeatures::all(), "f16" => flags |= GpuFeatures::F16,
            "subgroups" | "subgroup" => flags |= GpuFeatures::SUBGROUPS,
            "float32_atomics" | "float32-atomics" | "f32_atomics" => flags |= GpuFeatures::FLOAT32_ATOMICS,
            "coop_matrix" | "coop-matrix" => flags |= GpuFeatures::COOP_MATRIX,
            "ray_query" | "ray-query" => flags |= GpuFeatures::RAY_QUERY,
            "bindless_textures" | "bindless-textures" => flags |= GpuFeatures::BINDLESS_TEXTURES,
            "int_atomics" | "int-atomics" => flags |= GpuFeatures::INT_ATOMICS, "timestamps" => flags |= GpuFeatures::TIMESTAMPS,
            "pipeline_cache" | "pipeline-cache" => flags |= GpuFeatures::PIPELINE_CACHE,
            "multi_draw_indirect" | "multi-draw-indirect" => flags |= GpuFeatures::MULTI_DRAW_INDIRECT,
            "packed_int8_dot" | "packed-int8-dot" => flags |= GpuFeatures::PACKED_INT8_DOT,
            other => return Err(Failure::Usage(format!("unknown WGSL feature `{other}`; expected f16, subgroups, float32_atomics, coop_matrix, ray_query, bindless_textures, all, or portable"))),
        }
    }
    Ok(flags)
}
