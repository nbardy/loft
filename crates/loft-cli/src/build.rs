//! CPU-only corpus build and bundle writing.
use crate::{budget::Failure, flag, sources};
use loft_cli::{artifact, write};
use loft_passes::BuildTarget;
use std::{collections::BTreeMap, path::Path};

pub(crate) fn run(args: &[String], set: &[(String, f64)]) -> Result<(), Failure> {
    let mut args = args.to_vec();
    let output = flag(&mut args, "-o")?;
    let manifest = flag(&mut args, "--manifest")?;
    let target = match flag(&mut args, "--target")? {
        None => BuildTarget::Portable,
        Some(raw) => BuildTarget::parse(&raw).ok_or_else(|| {
            Failure::Usage(format!(
                "unknown --target `{raw}`; expected portable, native, webgpu-baseline, metal-m4, or vulkan-rtx"
            ))
        })?,
    };
    let det_only = args.iter().any(|a| a == "--det-only");
    args.retain(|a| a != "--det-only");
    let size = super::model_size(&mut args)?;
    let [scene] = args.as_slice() else {
        return Err(Failure::Usage(
            "usage: loft build SCENE [-o OUT.loftb [--size WxH] [--target portable|native|webgpu-baseline|metal-m4|vulkan-rtx] [--det-only] [--manifest OUT.json]]".into(),
        ));
    };
    if manifest.is_some() && (output.is_none() || manifest == output) {
        return Err(Failure::Usage(
            "--manifest needs a separate bundle path with -o".into(),
        ));
    }
    let src = sources(Path::new(scene)).map_err(Failure::Usage)?;
    let (program, _, compiled) = loft_passes::compile_for_target(&src, set, target, det_only)
        .map_err(|d| Failure::Compile(d.render(&src)))?;
    if let Some(path) = output {
        let plan = artifact::prepare_with_target(&program, &compiled, size, target, det_only)
            .map_err(Failure::Compile)?;
        let bytes = loft_runner::bundle::encode(&plan.bundle);
        write(Path::new(&path), &bytes)?;
        if let Some(path) = manifest {
            // Get IDs from this exact lowering. Table order can change with the pass graph.
            let tables: BTreeMap<_, _> = plan.named_tables.iter().map(|(k, v)| (k, v.0)).collect();
            let passes: Vec<_> = plan
                .pass_waves
                .iter()
                .map(|(name, wave, _)| serde_json::json!({"name": name, "wave": wave}))
                .collect();
            let label_map: BTreeMap<u32, &str> =
                plan.pass_labels.iter().map(|(id, name)| (id.0, name.as_str())).collect();
            let exec = plan.execution().unwrap_or_default();
            let det_passes: Vec<_> = exec.determinism.iter().map(|d| {
                serde_json::json!({
                    "pass_id": d.pass.0,
                    "label": label_map.get(&d.pass.0).copied().unwrap_or(""),
                    "det": d.det,
                    "max_abs": d.max_abs,
                    "max_rel": d.max_rel,
                    "psnr_min": d.psnr_min,
                })
            }).collect();
            let all_det = exec.determinism.iter().all(|d| d.det);
            let variants: Vec<_> = exec.variant_groups.iter().map(|vg| {
                let choices: Vec<_> = vg.choices.iter().map(|c| {
                    serde_json::json!({
                        "required_features": format!("{:?}", c.required_features),
                        "required_features_bits": c.required_features.bits(),
                        "min_workgroup_storage": c.min_workgroup_storage,
                        "min_storage_binding": c.min_storage_binding,
                        "portable": c.is_portable(),
                        "passes": c.passes.iter().map(|p| p.0).collect::<Vec<_>>(),
                    })
                }).collect();
                serde_json::json!({ "group_id": vg.group_id, "choices": choices })
            }).collect();
            use sha2::Digest;
            let sha = format!("{:x}", sha2::Sha256::digest(&bytes));
            let mut description = serde_json::json!({
                "size": size,
                "sha256": sha,
                "target": target.name(),
                "det_only": det_only,
                "tables": tables,
                "passes": passes,
                "determinism": {
                    "all_deterministic": all_det,
                    "passes": det_passes,
                },
                "variants": variants,
            });
            // Authored schedules also reserve the stock planes, even when
            // they use a different lens and depth target. Only advertise a
            // standard camera if a draw actually fills both planes.
            if let (Some(frame), Some([visibility, depth])) = (&plan.bundle.resources.frame, plan.planes)
                && plan.bundle.passes.iter().any(|p| matches!(
                    &p.run,
                    loft_ir::PassRun::RenderBundle { color_targets, depth: Some(z), .. }
                        if z.write && z.table == depth && color_targets.iter().any(|c| c.table == visibility)
                ))
            {
                let frame_variants: std::collections::BTreeSet<_> =
                    frame.variants.iter().map(|(_, id)| id.0).collect();
                description["frame"] = serde_json::json!({
                    "main": frame.main.0, "variants": frame_variants, "target": program.camera.at,
                    "depth": depth.0, "visibility": visibility.0, "shadowSize": plan.shadow.map(|(_, _, side)| side)
                });
            }
            loft_cli::write_json(&path, &description)?;
        }
    }
    println!("built {} modules", program.modules.len());
    Ok(())
}
