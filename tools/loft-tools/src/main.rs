//! `loft-tools`: Composable DAG pipeline runner for Loft inspection, CPU cross-section slicing,
//! single-session multi-shot look-dev (`aov`, `sheet`, `sweep`, `still`, `clip`), and HTML trails.
//!
//! Usage:
//!   loft-tools run GRAPH.json
//!   loft-tools inspect SCENE.loft [--t S] [--json]
//!   loft-tools slice SCENE.loft --plane x=0 --out slice.png [--res 384]

mod dag;
mod diff;
mod dump;
mod export;
mod inspect;
mod render;
mod serve;
mod slice;
mod trail;

use dag::{PipelineGraph, Session, StepOutcome, StepSpec, run_graph};
use serde_json::json;
use std::{fs, path::{Path, PathBuf}, process::ExitCode};

fn dispatch(session: &mut Session, scene: &Path, step: &StepSpec) -> Result<StepOutcome, String> {
    match step.tool.as_str() {
        "inspect" => inspect::run(session, scene, step),
        "export" => export::run(session, scene, step),
        "slice" => slice::run(session, scene, step),
        "render" => render::run_render(session, scene, step),
        "clip" => render::run_clip(session, scene, step),
        "diff" => diff::run(session, scene, step),
        "trail" => trail::run(session, scene, step),
        other => Err(format!("unknown tool `{other}` (expected: inspect, slice, export, render, clip, diff, trail)")),
    }
}

fn cli_flag(args: &[String], name: &str) -> Option<String> {
    args.windows(2).find(|w| w[0] == name).map(|w| w[1].clone())
}

const USAGE: &str = "Usage:
  loft-tools run GRAPH.json
  loft-tools inspect SCENE.loft [--t S] [--json]
  loft-tools slice SCENE.loft [--plane x=0] [--out OUT.png] [--res N]
  loft-tools diff A.png B.png [--out DIFF.png] [--gain N]
  loft-tools serve SCENE.loft [--port PORT] [--size WxH] [--out-dir DIR] [--idle-timeout S]
  loft-tools export SCENE.loft --out ASSET.glb [--tables TABLE.json] [--iso F] [--bounds x0,y0,z0,x1,y1,z1] [--t S] [--set K=V]
  loft-tools help | -h | --help

Graph steps: inspect, slice, render (still, sheet, sweep, aov), export, clip, diff, trail.";

fn run_cli() -> Result<bool, String> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    match args.first().map(String::as_str).unwrap_or("help") {
        "help" | "-h" | "--help" => {
            println!("{USAGE}\n\n{}", dump::USAGE);
            Ok(false)
        }
        "dump" => dump::cli(&args[1..]),
        "export" => export::cli(&args[1..]),
        "run" => {
            let path = args.get(1).ok_or("usage: loft-tools run GRAPH.json")?;
            let text = fs::read_to_string(path).map_err(|e| format!("{path}: {e}"))?;
            let graph: PipelineGraph = serde_json::from_str(&text).map_err(|e| format!("{path}: {e}"))?;
            let (_, gate_failed) = run_graph(&graph, dispatch)?;
            Ok(gate_failed)
        }
        "inspect" => {
            let scene = PathBuf::from(args.get(1).ok_or("usage: loft-tools inspect SCENE [--t S] [--json]")?);
            let t: f64 = cli_flag(&args, "--t").as_deref().unwrap_or("0").parse().map_err(|_| "invalid --t")?;
            let mut session = Session::new(PathBuf::from("out/loft_tools"))?;
            let step = StepSpec {
                id: "inspect".into(), tool: "inspect".into(), scene: None, after: vec![],
                gate: false, cache: false, args: json!({ "t": t }),
            };
            let out = inspect::run(&mut session, &scene, &step)?;
            println!("{}", serde_json::to_string_pretty(&out.metrics).map_err(|e| e.to_string())?);
            Ok(false)
        }
        "slice" => {
            let scene = PathBuf::from(args.get(1).ok_or("usage: loft-tools slice SCENE --plane x=0 --out OUT.png")?);
            let plane = cli_flag(&args, "--plane").unwrap_or_else(|| "x=0".into());
            let out_p = cli_flag(&args, "--out").unwrap_or_else(|| "slice.png".into());
            let res: u64 = cli_flag(&args, "--res").as_deref().unwrap_or("384").parse().map_err(|_| "invalid --res")?;
            let mut session = Session::new(PathBuf::from("out/loft_tools"))?;
            let step = StepSpec {
                id: "slice".into(), tool: "slice".into(), scene: None, after: vec![],
                gate: false, cache: false, args: json!({ "plane": plane, "out": out_p, "res": res }),
            };
            let out = slice::run(&mut session, &scene, &step)?;
            println!("{}", serde_json::to_string_pretty(&out).map_err(|e| e.to_string())?);
            Ok(false)
        }
        "diff" => {
            let a = args.get(1).ok_or("usage: loft-tools diff A.png B.png [--out DIFF.png] [--gain 4]")?;
            let b = args.get(2).ok_or("usage: loft-tools diff A.png B.png [--out DIFF.png] [--gain 4]")?;
            let out_p = cli_flag(&args, "--out").unwrap_or_else(|| "diff.png".into());
            let gain: f64 = cli_flag(&args, "--gain").as_deref().unwrap_or("4").parse().map_err(|_| "invalid --gain")?;
            let mut session = Session::new(PathBuf::from("out/loft_tools"))?;
            let step = StepSpec {
                id: "diff".into(), tool: "diff".into(), scene: None, after: vec![],
                gate: false, cache: false, args: json!({ "a": a, "b": b, "out": out_p, "gain": gain }),
            };
            let out = diff::run(&mut session, Path::new("."), &step)?;
            println!("{}", serde_json::to_string_pretty(&out).map_err(|e| e.to_string())?);
            Ok(false)
        }
        "serve" => {
            let scene = PathBuf::from(args.get(1).ok_or("usage: loft-tools serve SCENE [--port 7742] [--size 512x512] [--out-dir DIR] [--idle-timeout 180]")?);
            let port: u16 = cli_flag(&args, "--port").as_deref().unwrap_or("7742").parse().map_err(|_| "invalid --port")?;
            let size = cli_flag(&args, "--size").unwrap_or_else(|| "512x512".into());
            let out_dir = PathBuf::from(cli_flag(&args, "--out-dir").unwrap_or_else(|| "out/loft_tools".into()));
            let idle: u64 = cli_flag(&args, "--idle-timeout").as_deref().unwrap_or("180").parse().map_err(|_| "invalid --idle-timeout")?;
            serve::run(&scene, &out_dir, port, &size, idle)?;
            Ok(false)
        }
        other => Err(format!("unknown subcommand `{other}` (expected: run, inspect, slice, diff, dump, export, serve)")),
    }
}

fn main() -> ExitCode {
    match run_cli() {
        Ok(false) => ExitCode::SUCCESS,
        Ok(true) => ExitCode::from(2),
        Err(e) => {
            eprintln!("error: {e}");
            ExitCode::FAILURE
        }
    }
}
