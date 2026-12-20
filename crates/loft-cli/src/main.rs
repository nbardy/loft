//! `loft`: the meta engine's command line.
//!
//!   loft spec [TOPIC] [--json] [--tokens]     token-budgeted spec cards (core + 7 lazy topics)
//!   loft docs [TOPIC]                         alias for spec cards
//!   loft check SCENE [--json] [--offline] [--set NAME=VALUE]...   compile, L0/L1 audit, and scheduled checks
//!   loft show SCENE [MODULE] [--set ...]        print the generated WGSL (every module, or the one named)
//!   loft still SCENE OUT.png [--t SECONDS] [--size WxH] [--aov AOV] [--set ...]
//!   loft still MODEL.glb [OUT.png | --out OUT.png] [--size WxH]
//!   loft play SCENE.loft|MODEL.glb [--size WxH] [--frames N] [--headless] [--watch] [--orbit-speed RAD/S] [--fov DEG] [--set K=V]
//!   loft bench MODEL.glb [--size WxH] [--warmup N] [--frames N]
//!   loft still SCENE OUT.png --edit EDITED --kind K   recompile kind K from EDITED, swap it in live, check against a fresh load
//!   loft gate [--approve]                       the five gates on every scene in engines/gates.json
//!   loft diff REFERENCE.png FRAME.png          compare a Phase 5 frame with its reference
//!   loft load SCENE --nonce N [--set ...]       one load in this process with driver nonce N (cache experiments)
//!
//! A scene loads the core prelude and its reachable authored modules.

mod build;
mod glb;
pub mod play;
mod render;
mod clip;
mod profile;
mod fork;
mod context;
mod inspect;
mod lint;

use loft_cli::{artifact, authored_checks, budget, budget::Failure, flag, overrides, render, sources, write_json};
use std::path::{Path, PathBuf};
use std::process::ExitCode;
use std::time::Instant;

/// Per kind, the cold bound derivation `check` warns about. The shipped scenes derive each kind in well under
/// it; every slow case the Auncel authors measured was above it (2 to 9 min, and 7 to 125 s after restructuring).
const SLOW_DERIVE_S: f64 = 10.0;

fn model_path(path: &Path) -> bool {
    path.extension().and_then(|ext| ext.to_str())
        .is_some_and(|ext| ext.eq_ignore_ascii_case("glb") || ext.eq_ignore_ascii_case("gltf"))
}

fn model_size(args: &mut Vec<String>) -> Result<(u32, u32), Failure> {
    let Some(value) = flag(args, "--size")? else { return Ok((1280, 800)); };
    let positive = |n: &str| n.parse::<u32>().ok().filter(|v| *v > 0);
    value.split_once('x').and_then(|(w, h)| Some((positive(w)?, positive(h)?)))
        .ok_or_else(|| Failure::Usage("--size requires positive WxH dimensions".into()))
}

fn round2(v: f64) -> f64 { (v * 100.0).round() / 100.0 }

fn diag_code_label(d: &loft_ir::Diag) -> String {
    if d.msg.starts_with("E520_STRIDE_MISMATCH") {
        "E520_STRIDE_MISMATCH".into()
    } else if d.msg.starts_with("E520_UNUSED_HOLE") {
        "E520_UNUSED_HOLE".into()
    } else {
        d.code.to_string()
    }
}

fn collect_diag_json(d: &loft_ir::Diag, src: &loft_ir::Sources, out: &mut Vec<serde_json::Value>) {
    let location = (usize::from(d.span.file) < src.files.len()).then(|| {
        let (path, line, col, _, _) = src.locate(d.span);
        format!("{path}:{line}:{col}")
    });
    let notes: Vec<_> = d.notes.iter().map(|(sp, msg)| {
        let loc = (usize::from(sp.file) < src.files.len()).then(|| {
            let (path, line, col, _, _) = src.locate(*sp);
            format!("{path}:{line}:{col}")
        });
        serde_json::json!({ "location": loc, "span": sp, "message": msg })
    }).collect();
    out.push(serde_json::json!({
        "severity": if d.code.is_warning() { "warning" } else { "error" },
        "code": diag_code_label(d),
        "location": location,
        "span": d.span,
        "message": d.msg,
        "fix": d.fix,
        "notes": notes,
    }));
    for extra in &d.also {
        collect_diag_json(extra, src, out);
    }
}

fn emit_check_json(payload: &serde_json::Value) -> Result<(), Failure> {
    let line = serde_json::to_string(payload).map_err(|e| Failure::Usage(e.to_string()))?;
    println!("{line}");
    Ok(())
}

fn run_check_json(scene_path: &Path, set: &[(String, f64)], time: f32, offline: bool) -> Result<(), Failure> {
    let started = Instant::now();
    let elapsed_ms = || round2(started.elapsed().as_secs_f64() * 1000.0);
    let src = match sources(scene_path) {
        Ok(src) => src,
        Err(err) => {
            emit_check_json(&serde_json::json!({
                "ok": false,
                "elapsed_ms": elapsed_ms(),
                "exit_code": 5,
                "l0_static": {
                    "modules": 0, "passes": [], "vram_tables_mib": 0.0, "max_binding_mib": 0.0,
                    "max_storage_per_stage": 0, "max_workgroup_shmem_bytes": 0,
                    "diagnostics": [{ "severity": "error", "code": "E_USAGE", "message": err }],
                },
                "l1_spatial": serde_json::Value::Null,
            }))?;
            return Err(Failure::Usage(err));
        }
    };
    let (program, report, compiled) = match loft_passes::compile(&src, set) {
        Ok(ok) => ok,
        Err(d) => {
            let mut diags = Vec::new();
            collect_diag_json(&d, &src, &mut diags);
            emit_check_json(&serde_json::json!({
                "ok": false,
                "elapsed_ms": elapsed_ms(),
                "exit_code": 1,
                "l0_static": {
                    "modules": 0, "passes": [], "vram_tables_mib": 0.0, "max_binding_mib": 0.0,
                    "max_storage_per_stage": 0, "max_workgroup_shmem_bytes": 0,
                    "diagnostics": diags,
                },
                "l1_spatial": serde_json::Value::Null,
            }))?;
            return Err(Failure::Compile(render(&d, &src)));
        }
    };
    let plan = match artifact::prepare(&program, &compiled, (64, 64)) {
        Ok(plan) => plan,
        Err(err) => {
            emit_check_json(&serde_json::json!({
                "ok": false,
                "elapsed_ms": elapsed_ms(),
                "exit_code": 1,
                "l0_static": {
                    "modules": program.modules.len(), "passes": [], "vram_tables_mib": 0.0, "max_binding_mib": 0.0,
                    "max_storage_per_stage": 0, "max_workgroup_shmem_bytes": 0,
                    "diagnostics": [{ "severity": "error", "code": "E520", "message": err }],
                },
                "l1_spatial": serde_json::Value::Null,
            }))?;
            return Err(Failure::Compile(err));
        }
    };

    let budget = plan.audit();
    let prog = compiled.prog();
    let static_diags = loft_passes::diagnostics::analyze(&prog, Some(&src));

    let passes_json: Vec<_> = budget.passes.iter().map(|p| serde_json::json!({
        "label": p.label,
        "kind": p.kind,
        "trigger": p.trigger,
        "storage_buffers": p.storage_buffers,
        "shmem_bytes": p.workgroup_shmem_bytes,
        "det": p.det,
    })).collect();

    let mut diagnostics: Vec<serde_json::Value> = budget.diagnostics.iter().map(|d| serde_json::json!({
        "severity": d.severity,
        "code": d.code,
        "pass": d.pass,
        "message": d.message,
        "value": d.value,
        "limit": d.limit,
    })).collect();

    for w in &static_diags.warnings {
        diagnostics.push(serde_json::json!({
            "severity": "warning",
            "code": w.code,
            "location": w.location,
            "span": w.span,
            "message": w.message,
            "fix": w.fix,
        }));
    }

    for attr in &static_diags.lipschitz {
        let report_kind = report.kinds.iter().find(|k| k.name == attr.kind.symbol || k.name == attr.kind.name);
        let exceeds = attr.exceeds_threshold
            || report_kind.is_some_and(|k| k.l_max > loft_passes::diagnostics::LIPSCHITZ_WARN_THRESHOLD);
        if exceeds {
            diagnostics.push(serde_json::json!({
                "severity": "warning",
                "code": "W_HIGH_LIPSCHITZ",
                "kind": attr.kind,
                "derived_l_min": report_kind.map(|k| k.l_min),
                "derived_l_max": report_kind.map(|k| k.l_max),
                "estimated_l": attr.estimated_l,
                "contributors": attr.top_contributors,
                "message": format!(
                    "kind `{}` exceeds target Lipschitz bound {:.1}",
                    attr.kind.name, loft_passes::diagnostics::LIPSCHITZ_WARN_THRESHOLD
                ),
            }));
        }
    }

    for k in report.kinds.iter().filter(|k| k.derive_s > SLOW_DERIVE_S) {
        let id = prog.kind_identity(&k.name);
        diagnostics.push(serde_json::json!({
            "severity": "warning",
            "code": "W_SLOW_DERIVE",
            "kind": id,
            "derive_s": round2(k.derive_s),
            "evals": k.evals,
            "message": format!("kind `{}` took {:.1} s to derive bounds ({} evals)", id.name, k.derive_s, k.evals),
        }));
    }

    let l1_spatial = inspect::l1_spatial(&program, Some(&prog), time);

    let mut failed = false;
    let mut checks_json = Vec::new();
    if !offline && program.dispatches.iter().any(|m| !m.checks.is_empty()) {
        let g = loft_cli::native::gpu().map_err(Failure::Device)?;
        for (name, verdict) in authored_checks(&g, &program, time).map_err(Failure::Device)? {
            let held = matches!(verdict, loft_ir::Verdict::Held { .. });
            failed |= !held;
            checks_json.push(serde_json::json!({
                "name": name,
                "held": held,
                "verdict": verdict.to_string(),
            }));
        }
    }

    let exit_code: u8 = if failed { 2 } else if budget.has_errors { 1 } else { 0 };
    let mut payload = serde_json::json!({
        "ok": exit_code == 0,
        "elapsed_ms": elapsed_ms(),
        "exit_code": exit_code,
        "l0_static": {
            "modules": budget.modules,
            "passes": passes_json,
            "vram_tables_mib": round2(budget.vram_tables_mib),
            "max_binding_mib": round2(budget.max_binding_mib),
            "max_storage_per_stage": budget.max_storage_per_stage,
            "max_workgroup_shmem_bytes": budget.max_workgroup_shmem_bytes,
            "diagnostics": diagnostics,
        },
        "l1_spatial": l1_spatial,
    });
    if !checks_json.is_empty() {
        payload["checks"] = serde_json::Value::Array(checks_json);
    }
    emit_check_json(&payload)?;
    if failed {
        return Err(Failure::Truth("authored checks failed".into()));
    }
    if budget.has_errors {
        return Err(Failure::Compile("static resource budget limits exceeded".into()));
    }
    Ok(())
}

fn command(mut args: Vec<String>, set: &[(String, f64)]) -> Result<(), Failure> {
    let cmd = args.first().cloned().unwrap_or_default();
    let time = if matches!(cmd.as_str(), "check" | "still" | "inspect") {
        flag(&mut args, "--t")?.map_or(Ok(0.0), |v| {
            v.parse::<f32>().ok().filter(|x| x.is_finite() && *x >= 0.)
                .ok_or_else(|| Failure::Usage("--t takes nonnegative finite seconds".into()))
        })?
    } else { 0.0 };
    let max_frame = if cmd == "still" {
        flag(&mut args, "--max-frame-ms")?.map(|s| s.parse::<f64>().ok().filter(|x| x.is_finite() && *x >= 0.)
            .ok_or_else(|| Failure::Usage("--max-frame-ms takes a nonnegative finite budget".into()))).transpose()?
    } else { None };
    let scene = |args: &[String]| args.get(1).map(PathBuf::from)
        .ok_or_else(|| Failure::Usage(format!("usage: loft {cmd} SCENE")));
    let exact = |args: &[String], min: usize, max: usize| {
        if !(min..=max).contains(&args.len()) || args.iter().skip(1).any(|s| s.starts_with('-')) {
            return Err(Failure::Usage(format!("invalid arguments for loft {cmd}")));
        }
        Ok(())
    };
    match cmd.as_str() {
        "build" if let Some(path) = flag(&mut args, "--json")? => {
            exact(&args, 2, 2)?;
            let src = sources(&scene(&args)?).map_err(Failure::Usage)?;
            let (program, _, _) = loft_passes::compile(&src, set)
                .map_err(|d| Failure::Compile(render(&d, &src)))?;
            write_json(&path, &loft_passes::telemetry::collect(&program))
        }
        "build" => build::run(&args[1..], set),
        "render" => render::run(&args[1..], set),
        "clip" => clip::run(&args[1..], set),
        "profile" => profile::run(&args[1..], set),
        "lint" if set.is_empty() => lint::run(&args[1..]),
        "fmt" => Err(Failure::Usage("loft fmt is reserved for Phase 2 authoring".into())),
        "show" => {
            let kind = flag(&mut args, "--kind")?;
            let json = args.iter().any(|a| a == "--json");
            let plan = args.iter().any(|a| a == "--plan");
            args.retain(|a| a != "--json" && a != "--plan");
            exact(&args, 2, if kind.is_some() { 2 } else { 3 })?;
            let src = sources(&scene(&args)?).map_err(Failure::Usage)?;
            let (program, _, _) = loft_passes::compile(&src, set)
                .map_err(|d| Failure::Compile(render(&d, &src)))?;
            profile::show(&program, kind.as_deref().or_else(|| args.get(2).map(String::as_str)), plan, json)
        }
        "inspect" => {
            let json = args.iter().any(|a| a == "--json");
            args.retain(|a| a != "--json");
            exact(&args, 2, 2)?;
            let path = scene(&args)?;
            let src = sources(&path).map_err(Failure::Usage)?;
            let (program, _, compiled) = loft_passes::compile(&src, set).map_err(|d| Failure::Compile(render(&d, &src)))?;
            let prog = compiled.prog();
            inspect::run(&path, &program, Some(&prog), time, json)
        }
        "check" => {
            let offline = args.iter().any(|a| a == "--offline");
            let as_json = args.iter().any(|a| a == "--json");
            args.retain(|a| a != "--offline" && a != "--json");
            exact(&args, 2, 2)?;
            let path = scene(&args)?;
            if as_json {
                return run_check_json(&path, set, time, offline);
            }
            let src = sources(&path).map_err(Failure::Usage)?;
            let (program, report, compiled) = loft_passes::compile(&src, set).map_err(|d| Failure::Compile(render(&d, &src)))?;
            // Dry-run full GPU bundle lowering on CPU so table/attachment/WGSL wiring bugs never survive `loft check`!
            loft_passes::bundle::lower(&program, &compiled, (64, 64), |_, _| vec![0u8; 256]).map_err(Failure::Compile)?;
            let mut failed = false;
            if !offline && program.dispatches.iter().any(|m| !m.checks.is_empty()) {
                let g = loft_cli::native::gpu().map_err(Failure::Device)?;
                for (name, verdict) in authored_checks(&g, &program, time).map_err(Failure::Device)? {
                    println!("check {name} at t={time}: {verdict}");
                    failed |= !matches!(verdict, loft_ir::Verdict::Held { .. });
                }
            }
            if failed { return Err(Failure::Truth("authored checks failed".into())); }
            for k in &report.kinds {
                println!("kind {:<12} {:?}  rows {:>4}  shapes {:>3}  derived L {:.4}..{:.4}  bound evals {}  derive {:.2} s",
                    k.name, k.draw, k.rows, k.shapes, k.l_min, k.l_max, k.evals, k.derive_s);
            }
            for k in report.kinds.iter().filter(|k| k.derive_s > SLOW_DERIVE_S) {
                println!("warning: kind {} took {:.1} s to derive its bounds ({} evaluations). It is cached until the trace \
                    or a shape field changes, and every such edit pays it again. Slow in practice: rotation maths written \
                    out in the trace (use rot_x/rot_y/rot_z map stages), `unproved` blocks, long loops, a box as a reach \
                    bound (use an ellipsoid), and detail that belongs in `material`.", k.name, k.derive_s, k.evals);
            }
            println!("modules {}  passes {:?}", program.modules.len(), program.passes);
            Ok(())
        }
        "still" => {
            let edit = flag(&mut args, "--edit")?;
            let kind = flag(&mut args, "--kind")?;
            if edit.is_some() {
                return Err(Failure::Usage("still --edit was retired; render the edited scene directly".into()));
            }
            if kind.is_some() { return Err(Failure::Usage("still --kind needs --edit SOURCE".into())); }
            let size = model_size(&mut args)?;
            let path = scene(&args)?;
            if model_path(&path) {
                let out = flag(&mut args, "--out")?.map(PathBuf::from);
                exact(&args, 2, if out.is_some() { 2 } else { 3 })?;
                let out = out.or_else(|| args.get(2).map(PathBuf::from)).unwrap_or_else(|| path.with_extension("png"));
                if !out.extension().and_then(|s| s.to_str()).is_some_and(|s| s.eq_ignore_ascii_case("png")) {
                    return Err(Failure::Usage("still requires a .png output path".into()));
                }
                return glb::run_still(&path, &out, size, set, time, max_frame);
            }
            let aov = flag(&mut args, "--aov")?.map_or(Ok(loft_passes::emit::Aov::Beauty), |v| v.parse().map_err(|e: &str| Failure::Usage(e.into())))?;
            exact(&args, 3, 3)?;
            render::source_still(&path, set, time, Path::new(&args[2]), size, aov, max_frame)
        }
        "play" => play::run(args, set),
        "bench" => {
            let size = model_size(&mut args)?;
            let mut count = |name, default, min| flag(&mut args, name)?.map_or(Ok(default), |s| {
                s.parse::<u32>().ok().filter(|&v| v >= min)
                    .ok_or_else(|| Failure::Usage(format!("{name} requires an integer >= {min}")))
            });
            let warmup = count("--warmup", 8, 0)?;
            let frames = count("--frames", 60, 1)?;
            exact(&args, 2, 2)?;
            let path = scene(&args)?;
            if !model_path(&path) { return Err(Failure::Usage("usage: loft bench MODEL.glb|MODEL.gltf".into())); }
            glb::run_bench(&path, size, set, warmup, frames)
        }
        "load" => {
            let nonce: u32 = flag(&mut args, "--nonce")?.and_then(|s| s.parse().ok()).filter(|&n| n != 0)
                .ok_or_else(|| Failure::Usage("load needs --nonce N (a nonzero u32)".into()))?;
            exact(&args, 2, 2)?;
            let path = scene(&args)?;
            let g = loft_cli::native::gpu().map_err(Failure::Device)?;
            let src = sources(&path).map_err(Failure::Usage)?;
            // The Load gate's pair: a cold load (fresh derivation cache, new driver key), then the same load again.
            let cache = std::env::temp_dir().join(format!("loft_load_{nonce}"));
            std::fs::create_dir_all(&cache).map_err(|e| Failure::Usage(e.to_string()))?;
            for pass in ["cold", "warm"] {
                let t = std::time::Instant::now();
                let (p, report, _) = loft_passes::compile_cached(&src, set, &cache).map_err(|d| Failure::Compile(render(&d, &src)))?;
                let front = t.elapsed().as_secs_f64();
                let l = loft_cli::native::Loaded::new(&g, &p, (1280, 800), Some(nonce)).map_err(Failure::Device)?;
                println!("{pass} {:.3} s  front {front:.3} s  pipelines {:.1} ms ({}, slowest {:.0} ms)  ({}, precision {})",
                    t.elapsed().as_secs_f64(), l.stats.pipelines_ms, l.stats.pipeline_ms.len(),
                    l.stats.pipeline_ms.iter().map(|x| x.1).fold(0., f64::max), g.adapter, l.precision.name());
                println!("  front stages (ms): {}", report.ms.iter().map(|(n, ms)| format!("{n} {ms:.0}")).collect::<Vec<_>>().join("  "));
                if pass == "cold" {
                    let mut each = l.stats.pipeline_ms.clone();
                    each.sort_by(|a, b| b.1.total_cmp(&a.1));
                    for (name, ms) in each { println!("  {ms:9.1} ms  {name}"); }
                }
            }
            Ok(())
        }
        _ => Err(Failure::Usage(HELP.into())),
    }
}

fn exec_sibling(name: &str, subcommand: &str, args: &[String]) -> Result<ExitCode, Failure> {
    let exe = std::env::current_exe().map_err(|e| Failure::Device(e.to_string()))?;
    let sibling = exe.with_file_name(format!("{name}{}", std::env::consts::EXE_SUFFIX));
    let mut child = std::process::Command::new(&sibling);
    child.arg(subcommand).args(args);
    let launch_error = |e: std::io::Error| if e.kind() == std::io::ErrorKind::NotFound {
        Failure::Device(format!("{} is missing. Build it with tools/dev.sh build {name} using the same profile as loft.", sibling.display()))
    } else {
        Failure::Device(format!("{}: {e}", sibling.display()))
    };
    #[cfg(unix)]
    {
        use std::os::unix::process::CommandExt;
        Err(launch_error(child.exec()))
    }
    #[cfg(not(unix))]
    child.status().map(|status| status.code().map_or(ExitCode::FAILURE, |code| ExitCode::from(code as u8))).map_err(launch_error)
}

const HELP: &str = "usage: loft spec|build|check|inspect|show|still|play|bench|clip|gate|load|render|profile|controls|fmt|fork|docs|context|diff|lint
  loft spec [TOPIC] [--json] [--tokens]  Token-budgeted spec cards (core + 7 lazy topics).
  loft check SCENE [--json] [--offline]  Compile, L0/L1 static+spatial audit, and scheduled checks.
  loft build SCENE -o FILE.loftb [--size WxH] [--target portable|native|webgpu-baseline|metal-m4|vulkan-rtx] [--det-only] [--manifest FILE.json]
  loft render SCENE --out FRAME.webp [--size WxH] [--variant fastest|portable|det-only] [--table NAME=FILE.bin]... [--preroll PASS=COUNT]
              [--repeat FIRST..LAST=COUNT]  Repeat an inclusive range of waves within one frame.
  loft docs [TOPIC]    Alias for spec cards. See loft spec list.
  loft context         Authoring reference and public signatures. See loft context --help.";

fn dispatch(mut args: Vec<String>) -> Result<ExitCode, Failure> {
    match args.first().map(String::as_str) {
        Some("--help" | "-h" | "help") if args.len() == 1 => {
            println!("{HELP}");
            return Ok(ExitCode::SUCCESS);
        }
        Some("spec") => return context::run_spec(&args[1..]).map(|()| ExitCode::SUCCESS),
        Some("context" | "docs") => return context::run(&args).map(|()| ExitCode::SUCCESS),
        Some("fork") => return fork::run(&args[1..]).map(|()| ExitCode::SUCCESS),
        Some(_) | None => {}
    }
    // Route using the same argument view as the original commands, then forward overrides unchanged.
    let mut parsed = args.clone();
    let set = overrides(&mut parsed).map_err(Failure::Usage)?;
    // The one precision control: widths are decided by role unless the author forces f32 everywhere.
    if let Some(choice) = flag(&mut parsed, "--precision")? {
        if choice != "f32" {
            return Err(Failure::Usage("--precision takes f32, the only choice; without it each role gets the width it needs".into()));
        }
        loft_cli::native::set_precision(loft_ir::precision::Precision::F32);
    }
    let trace_requested = |tail: &[String]| tail.iter().any(|a| {
        matches!(a.as_str(), "--trace" | "--record" | "--replay" | "--format")
    });
    let subcommand = match parsed.as_slice() {
        [cmd, ..] if cmd == "diff" => return exec_sibling("loft-verify", cmd, &parsed[1..]),
        [cmd, ..] if matches!(cmd.as_str(), "controls" | "gate") => cmd.as_str(),
        [cmd, tail @ ..] if cmd == "check" && trace_requested(tail) => "trace-check",
        [cmd, tail @ ..] if cmd == "render" && trace_requested(tail) => "trace-render",
        [cmd, speed] if cmd == "profile" && speed == "--speed-gate" && set.is_empty() =>
            return exec_sibling("loft-verify", "gate", &parsed[1..]),
        _ => return command(parsed, &set).map(|()| ExitCode::SUCCESS),
    };
    // Overrides can precede the subcommand. Forward them in their original order.
    let i = args.chunks(2).take_while(|pair| pair[0] == "--set").count() * 2;
    args.remove(i);
    exec_sibling("loft-verify", subcommand, &args)
}

fn main() -> ExitCode {
    match dispatch(std::env::args().skip(1).collect()) {
        Ok(code) => code,
        Err(failure) => {
            let (code, message) = failure.exit();
            eprintln!("{message}");
            ExitCode::from(code)
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fake_foot_20mm() {
        let fixture = concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../../tests/fixtures/pin-drift.loft"
        );
        let check = |drift: &str| {
            dispatch(vec![
                "check".into(),
                fixture.into(),
                "--set".into(),
                format!("drift_m={drift}"),
            ])
        };
        check("0").unwrap();
        assert_eq!(check("0.020").unwrap_err().exit().0, 2);
    }
}
