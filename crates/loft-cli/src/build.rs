//! CPU-only corpus build and bundle writing.
use crate::{budget::Failure, flag, sources};
use loft_cli::{artifact, write};
use std::{collections::BTreeMap, path::Path};

pub(crate) fn run(args: &[String], set: &[(String, f64)]) -> Result<(), Failure> {
    let mut args = args.to_vec();
    let output = flag(&mut args, "-o")?;
    let manifest = flag(&mut args, "--manifest")?;
    let size = super::model_size(&mut args)?;
    let [scene] = args.as_slice() else {
        return Err(Failure::Usage(
            "usage: loft build SCENE [-o OUT.loftb [--size WxH] [--manifest OUT.json]]".into(),
        ));
    };
    if manifest.is_some() && (output.is_none() || manifest == output) {
        return Err(Failure::Usage(
            "--manifest needs a separate bundle path with -o".into(),
        ));
    }
    let src = sources(Path::new(scene)).map_err(Failure::Usage)?;
    let (program, _, compiled) =
        loft_passes::compile(&src, set).map_err(|d| Failure::Compile(d.render(&src)))?;
    if let Some(path) = output {
        let plan = artifact::prepare(&program, &compiled, size).map_err(Failure::Compile)?;
        let bytes = loft_runner::bundle::encode(&plan.bundle);
        write(Path::new(&path), &bytes)?;
        if let Some(path) = manifest {
            // Get IDs from this exact lowering. Table order can change with the pass graph.
            let tables: BTreeMap<_, _> = plan.named_tables.iter().map(|(k, v)| (k, v.0)).collect();
            let passes: Vec<_> = plan
                .pass_waves
                .iter()
                .map(|(name, wave, _)| serde_json::json!({"name":name, "wave":wave}))
                .collect();
            use sha2::Digest;
            let sha = format!("{:x}", sha2::Sha256::digest(&bytes));
            loft_cli::write_json(
                &path,
                &serde_json::json!({
                    "size":size, "sha256":sha, "tables":tables, "passes":passes
                }),
            )?;
        }
    }
    println!("built {} modules", program.modules.len());
    Ok(())
}
