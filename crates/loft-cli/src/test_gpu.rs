use crate::{budget::Failure, flag, native, round2};
use loft_runner::{RunnerError, gpu_test::{self, DEFAULT_TEST_OUT_WORDS, TestShader}};
use serde_json::{Value, json};
use std::{fs, path::Path, time::Instant};

pub fn run(args: &[String]) -> Result<(), Failure> {
    let mut args = args.to_vec();
    args.retain(|a| a != "--gpu");
    let as_json = args.iter().any(|a| a == "--json"); args.retain(|a| a != "--json");
    let entry_flag = flag(&mut args, "--entry")?;
    let words = flag(&mut args, "--words")?.map_or(Ok(DEFAULT_TEST_OUT_WORDS), |s| s.parse::<usize>().ok().filter(|&n| n >= 4).ok_or_else(|| Failure::Usage("--words takes an integer >= 4".into())))?;
    let workgroups = flag(&mut args, "--workgroups")?.map_or(Ok([1, 1, 1]), |s| parse_workgroups(&s))?;
    if args.len() != 1 || args[0].starts_with('-') { return Err(Failure::Usage("usage: loft test-gpu <file.wgsl> [--entry NAME] [--workgroups X[,Y[,Z]]] [--words N] [--json]".into())); }
    let (file_path, total_start) = (&args[0], Instant::now());
    let source = fs::read_to_string(Path::new(file_path)).map_err(|e| Failure::Usage(format!("{file_path}: {e}")))?;
    let gpu = native::gpu().map_err(Failure::Device)?;
    let entries = if let Some(entry) = entry_flag { vec![entry] } else {
        let all = gpu_test::discover_compute_entries(&source, gpu.device.features()).map_err(|e| runner_failure(file_path, e))?;
        if all.is_empty() { return Err(Failure::Compile(format!("{file_path}: no @compute entry points found"))); }
        let prefixed: Vec<_> = all.iter().filter(|n| n.starts_with("test_")).cloned().collect();
        if prefixed.is_empty() { all } else { prefixed }
    };
    let (mut passed, mut failed, mut results) = (0usize, 0usize, Vec::with_capacity(entries.len()));
    for ep in &entries {
        let started = Instant::now();
        let out = gpu_test::run_wgsl_compute_test_sized(&gpu.device, &gpu.queue, TestShader::Wgsl(&source), ep, &[], words, workgroups).map_err(|e| runner_failure(ep, e))?;
        let (ms, status, residual, actual, expected) = (started.elapsed().as_secs_f64() * 1000.0, out.first().copied().unwrap_or(f32::NAN), out.get(1).copied().unwrap_or(0.0), out.get(2).copied().unwrap_or(0.0), out.get(3).copied().unwrap_or(0.0));
        let ok = status.is_finite() && (status.to_bits() & 0x7fff_ffff) == 0;
        if ok { passed += 1; } else { failed += 1; }
        results.push(json!({ "entry": ep, "ok": ok, "status": finite_json(status), "residual": finite_json(residual), "actual": finite_json(actual), "expected": finite_json(expected), "elapsed_ms": round2(ms) }));
        if !as_json { if ok { println!("PASS {ep} ({ms:.2} ms, max_err={residual:.3e})"); } else { println!("FAIL {ep} (status={status}, residual={residual:.3e}, actual={actual}, expected={expected})"); } }
    }
    if as_json {
        let payload = json!({ "ok": failed == 0, "file": file_path, "adapter": gpu.adapter, "elapsed_ms": round2(total_start.elapsed().as_secs_f64() * 1000.0), "passed": passed, "failed": failed, "tests": results });
        println!("{}", serde_json::to_string(&payload).map_err(|e| Failure::Usage(e.to_string()))?);
    }
    if failed > 0 { Err(Failure::Truth(format!("{failed} of {} GPU test(s) failed in {file_path}", passed + failed))) } else { Ok(()) }
}

fn runner_failure(ctx: &str, err: RunnerError) -> Failure { if let RunnerError::InvalidShader(msg) = err { Failure::Compile(msg) } else { Failure::Device(format!("{ctx}: {err:?}")) } }
fn parse_workgroups(raw: &str) -> Result<[u32; 3], Failure> {
    let parts = raw.split(',').map(|s| s.parse::<u32>().ok().filter(|&n| n > 0)).collect::<Option<Vec<_>>>().ok_or_else(|| Failure::Usage("--workgroups takes X[,Y[,Z]] positive integers".into()))?;
    match parts.as_slice() { &[x] => Ok([x, 1, 1]), &[x, y] => Ok([x, y, 1]), &[x, y, z] => Ok([x, y, z]), _ => Err(Failure::Usage("--workgroups takes 1 to 3 comma-separated positive integers".into())) }
}
fn finite_json(v: f32) -> Value { if v.is_finite() { json!(v) } else { json!(format!("{v}")) } }
