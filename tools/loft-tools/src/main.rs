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
mod nan_blame;
mod probe;
mod render;
mod serve;
mod slice;
mod trail;

use dag::{PipelineGraph, Session, StepOutcome, StepSpec, run_graph};
use serde_json::{Value, json};
use std::{fs, path::{Path, PathBuf}, process::ExitCode};

fn dispatch(session: &mut Session, scene: &Path, step: &StepSpec) -> Result<StepOutcome, String> {
    match step.tool.as_str() {
        "inspect" => inspect::run(session, scene, step),
        "export" => export::run(session, scene, step),
        "slice" => slice::run(session, scene, step),
        "render" => render::run_render(session, scene, step),
        "clip" => render::run_clip(session, scene, step),
        "dump" => dump::run(session, scene, step),
        "probe" => probe::run(session, scene, step),
        "diff" => diff::run(session, scene, step),
        "trail" => trail::run(session, scene, step),
        other => Err(format!("unknown tool `{other}` (expected: inspect, slice, export, render, clip, dump, probe, diff, trail)")),
    }
}

fn cli_flag(args: &[String], name: &str) -> Option<String> {
    args.windows(2).find(|w| w[0] == name).map(|w| w[1].clone())
}

const USAGE: &str = "Usage:
  loft-tools run GRAPH.json
  loft-tools av-bake SCENE.loft --out MOVIE.mp4 [--size WxH] [--frames N] [--fps F] [--start S]
      [--audio-table AudioOutBlock] [--audio-rate 48000] [--audio-channels 2]
      [--trim-leading-samples N] [--postroll-frames N] [--signal-table NAME]
      [--export-table NAME=PATH] [--tables NAME=PATH] [--omit-audio-pass NAME]
      [--resume DIR] [--set K=V] [--live K=V]
  loft-tools inspect SCENE.loft|MODEL.glb [--t S] [--parts MANIFEST.json] [--almost-touch-mm 5.0] [--set K=V] [--json]
  loft-tools render SCENE.loft [--out OUT.png|.webp] [--preview [OUT.webp]] [--size WxH] [--t S] [--samples N] [--blame-nan] [--json]
  loft-tools probe <reciprocity|white_furnace|audio_qa> SCENE.loft|AUDIO.wav [--json]
  loft-tools slice SCENE.loft [--plane x=0] [--out OUT.webp] [--res N]
  loft-tools diff A.png B.png [--out DIFF.webp] [--gain N]
  loft-tools serve SCENE.loft [--port PORT] [--size WxH] [--out-dir DIR] [--idle-timeout S]
  loft-tools export SCENE.loft --out ASSET.glb [--tables TABLE.json] [--iso F] [--bounds x0,y0,z0,x1,y1,z1] [--t S] [--set K=V]
  loft-tools help | -h | --help

Graph steps: inspect, slice, render (still, preview, sheet, sweep, aov), export, clip, dump, probe, diff, trail.";

fn build_av_bake_graph(scene: &Path, options: &[String], overrides: &[(String, f64)]) -> Result<PipelineGraph, String> {
    let mut out_mp4 = PathBuf::from("out/av_bake/movie.mp4");
    let mut size = "1280x720".to_owned();
    let mut frames: u64 = 90;
    let mut fps: f64 = 24.0;
    let mut start: f64 = 0.0;
    let mut audio_table = "AudioOutBlock".to_owned();
    let mut audio_rate: u64 = 48000;
    let mut audio_channels: u64 = 2;
    let mut trim_leading_samples: u64 = 0;
    let mut postroll_frames: u64 = 0;
    let mut samples_per_frame: Option<u64> = None;
    let mut signal_tables: Vec<String> = Vec::new();
    let mut export_tables: Vec<(String, String)> = Vec::new();
    let mut init_tables: Vec<String> = Vec::new();
    let mut omit_audio_passes: Vec<String> = Vec::new();
    let mut resume_dir: Option<String> = None;
    let mut live = serde_json::Map::new();
    let mut phase_a_live = serde_json::Map::new();
    let mut phase_b_live = serde_json::Map::new();

    let mut i = 0;
    let next_val = |i: &mut usize, flag: &str| -> Result<&str, String> {
        let v = options
            .get(*i + 1)
            .filter(|a| !a.starts_with("--"))
            .ok_or_else(|| format!("{flag} requires a value"))?;
        *i += 2;
        Ok(v.as_str())
    };
    let parse_kv = |kv: &str, flag: &str| -> Result<(String, f64), String> {
        let (k, v) = kv.split_once('=').ok_or_else(|| format!("{flag} needs NAME=VALUE"))?;
        let n: f64 = v.parse().map_err(|_| format!("{flag} {k}: `{v}` is not a number"))?;
        if !n.is_finite() { return Err(format!("{flag} {k}: `{v}` must be finite")); }
        Ok((k.to_owned(), n))
    };
    while i < options.len() {
        let flag = options[i].as_str();
        match flag {
            "--out" => out_mp4 = PathBuf::from(next_val(&mut i, flag)?),
            "--size" => size = next_val(&mut i, flag)?.to_owned(),
            "--frames" => frames = next_val(&mut i, flag)?.parse().map_err(|_| "invalid --frames")?,
            "--fps" => fps = next_val(&mut i, flag)?.parse().map_err(|_| "invalid --fps")?,
            "--start" => start = next_val(&mut i, flag)?.parse().map_err(|_| "invalid --start")?,
            "--audio-table" => audio_table = next_val(&mut i, flag)?.to_owned(),
            "--audio-rate" => audio_rate = next_val(&mut i, flag)?.parse().map_err(|_| "invalid --audio-rate")?,
            "--audio-channels" => audio_channels = next_val(&mut i, flag)?.parse().map_err(|_| "invalid --audio-channels")?,
            "--trim-leading-samples" => trim_leading_samples = next_val(&mut i, flag)?.parse().map_err(|_| "invalid --trim-leading-samples")?,
            "--postroll-frames" => postroll_frames = next_val(&mut i, flag)?.parse().map_err(|_| "invalid --postroll-frames")?,
            "--samples-per-frame" => samples_per_frame = Some(next_val(&mut i, flag)?.parse().map_err(|_| "invalid --samples-per-frame")?),
            "--signal-table" => signal_tables.push(next_val(&mut i, flag)?.to_owned()),
            "--export-table" => {
                let kv = next_val(&mut i, flag)?;
                let (k, v) = kv.split_once('=').ok_or("--export-table needs NAME=PATH")?;
                export_tables.push((k.to_owned(), v.to_owned()));
            }
            "--tables" => init_tables.push(next_val(&mut i, flag)?.to_owned()),
            "--omit-audio-pass" | "--omit-pass" => omit_audio_passes.push(next_val(&mut i, flag)?.to_owned()),
            "--resume" => resume_dir = Some(next_val(&mut i, flag)?.to_owned()),
            "--live" => { let (k, v) = parse_kv(next_val(&mut i, flag)?, flag)?; live.insert(k, json!(v)); }
            "--phase-a-live" => { let (k, v) = parse_kv(next_val(&mut i, flag)?, flag)?; phase_a_live.insert(k, json!(v)); }
            "--phase-b-live" => { let (k, v) = parse_kv(next_val(&mut i, flag)?, flag)?; phase_b_live.insert(k, json!(v)); }
            other => return Err(format!("unknown av-bake option {other}")),
        }
    }

    let out_dir = out_mp4
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .map(Path::to_path_buf)
        .unwrap_or_else(|| PathBuf::from("."));
    let stem = out_mp4
        .file_stem()
        .and_then(|s| s.to_str())
        .unwrap_or("movie");
    let wav_name = format!("{stem}.wav");
    let mp4_name = out_mp4
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or("movie.mp4");
    let resume = resume_dir.unwrap_or_else(|| "frames".to_owned());

    let mut set_map = serde_json::Map::new();
    for (k, v) in overrides { set_map.insert(k.clone(), json!(v)); }

    let mut dump_table_map = serde_json::Map::new();
    dump_table_map.insert(audio_table, json!(wav_name));
    let mut phase_b_tables = init_tables.clone();
    for sig in &signal_tables {
        let sig_file = format!("{sig}.json");
        dump_table_map.insert(sig.clone(), json!(sig_file));
        phase_b_tables.push(format!("{sig}={sig_file}"));
    }
    for (name, path) in export_tables {
        dump_table_map.insert(name, json!(path));
    }

    let mut a_live = live.clone();
    a_live.extend(phase_a_live);
    let mut b_live = live;
    b_live.extend(phase_b_live);

    let mut phase_a_args = json!({
        "table": dump_table_map,
        "stream": true,
        "skip_render": true,
        "frames": frames,
        "postroll_frames": postroll_frames,
        "fps": fps,
        "start": start,
        "rate": audio_rate,
        "channels": audio_channels,
        "trim_leading_samples": trim_leading_samples,
    });
    if let Some(spf) = samples_per_frame { phase_a_args["samples_per_frame"] = json!(spf); }
    if !init_tables.is_empty() { phase_a_args["tables"] = json!(init_tables); }
    if !set_map.is_empty() { phase_a_args["set"] = Value::Object(set_map.clone()); }
    if !a_live.is_empty() { phase_a_args["live"] = serde_json::Value::Object(a_live); }

    let mut phase_b_args = json!({
        "out": mp4_name,
        "size": size,
        "frames": frames,
        "fps": fps,
        "start": start,
        "audio_wav": wav_name,
        "audio_rate": audio_rate,
        "resume": resume,
    });
    if !phase_b_tables.is_empty() { phase_b_args["tables"] = json!(phase_b_tables); }
    if !omit_audio_passes.is_empty() { phase_b_args["omit_pass"] = json!(omit_audio_passes); }
    if !set_map.is_empty() { phase_b_args["set"] = Value::Object(set_map); }
    if !b_live.is_empty() { phase_b_args["live"] = serde_json::Value::Object(b_live); }

    Ok(PipelineGraph {
        scene: scene.to_path_buf(),
        out_dir: Some(out_dir),
        steps: vec![
            StepSpec {
                id: "phase_a_audio".into(),
                tool: "dump".into(),
                scene: None,
                after: vec![],
                gate: false,
                cache: false,
                args: phase_a_args,
            },
            StepSpec {
                id: "phase_b_render".into(),
                tool: "clip".into(),
                scene: None,
                after: vec!["phase_a_audio".into()],
                gate: false,
                cache: false,
                args: phase_b_args,
            },
        ],
    })
}

fn av_bake_cli(args: &[String]) -> Result<bool, String> {
    let mut args = args.to_vec();
    let overrides = loft_cli::overrides(&mut args)?;
    let (scene, rest) = args.split_first().ok_or(USAGE)?;
    let graph = build_av_bake_graph(Path::new(scene), rest, &overrides)?;
    let (_, gate_failed) = run_graph(&graph, dispatch)?;
    Ok(gate_failed)
}

fn run_cli() -> Result<bool, String> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    match args.first().map(String::as_str).unwrap_or("help") {
        "help" | "-h" | "--help" => {
            println!(
                "{USAGE}\n\n{}\n\n{}\n\n{}\n\n{}\n\n{}",
                inspect::USAGE,
                render::RENDER_USAGE,
                dump::USAGE,
                render::CLIP_USAGE,
                probe::USAGE,
            );
            Ok(false)
        }
        "dump" => dump::cli(&args[1..]),
        "render" => render::cli(&args[1..]),
        "probe" => probe::cli(&args[1..]),
        "clip" => render::clip_cli(&args[1..]),
        "av-bake" => av_bake_cli(&args[1..]),
        "export" => export::cli(&args[1..]),
        "run" => {
            let path = args.get(1).ok_or("usage: loft-tools run GRAPH.json")?;
            let text = fs::read_to_string(path).map_err(|e| format!("{path}: {e}"))?;
            let graph: PipelineGraph = serde_json::from_str(&text).map_err(|e| format!("{path}: {e}"))?;
            let (_, gate_failed) = run_graph(&graph, dispatch)?;
            Ok(gate_failed)
        }
        "inspect" => inspect::cli(&args[1..]),
        "slice" => {
            let scene = PathBuf::from(args.get(1).ok_or("usage: loft-tools slice SCENE --plane x=0 --out OUT.png")?);
            let plane = cli_flag(&args, "--plane").unwrap_or_else(|| "x=0".into());
            let out_p = cli_flag(&args, "--out").unwrap_or_else(|| "slice.webp".into());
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
            let a = args.get(1).ok_or("usage: loft-tools diff A.png B.png [--out DIFF.webp] [--gain 4]")?;
            let b = args.get(2).ok_or("usage: loft-tools diff A.png B.png [--out DIFF.webp] [--gain 4]")?;
            let out_p = cli_flag(&args, "--out").unwrap_or_else(|| "diff.webp".into());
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
        other => Err(format!("unknown subcommand `{other}` (expected: run, av-bake, clip, dump, inspect, render, probe, slice, diff, export, serve)")),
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn av_bake_builds_canonical_two_phase_dag() {
        let opts: Vec<String> = [
            "--out", "out/emerge/movie.mp4",
            "--size", "1280x720",
            "--frames", "205",
            "--fps", "24",
            "--trim-leading-samples", "144",
            "--postroll-frames", "1",
            "--signal-table", "AudioSignals",
            "--omit-audio-pass", "step_fdtd",
            "--omit-audio-pass", "binaural_spatializer",
            "--resume", "frames",
            "--live", "path_count=16",
        ]
        .into_iter()
        .map(str::to_owned)
        .collect();
        let g = build_av_bake_graph(Path::new("scenes/emerge.loft"), &opts, &[]).unwrap();
        assert_eq!(g.out_dir, Some(PathBuf::from("out/emerge")));
        assert_eq!(g.steps.len(), 2);
        let a = &g.steps[0];
        let b = &g.steps[1];
        assert_eq!(a.tool, "dump");
        assert_eq!(a.args["stream"], json!(true));
        assert_eq!(a.args["skip_render"], json!(true));
        assert_eq!(a.args["trim_leading_samples"], json!(144));
        assert_eq!(a.args["postroll_frames"], json!(1));
        assert_eq!(a.args["table"]["AudioOutBlock"], json!("movie.wav"));
        assert_eq!(a.args["table"]["AudioSignals"], json!("AudioSignals.json"));
        assert_eq!(b.tool, "clip");
        assert_eq!(b.after, vec!["phase_a_audio"]);
        assert_eq!(b.args["audio_wav"], json!("movie.wav"));
        assert_eq!(b.args["tables"], json!(["AudioSignals=AudioSignals.json"]));
        assert_eq!(b.args["omit_pass"], json!(["step_fdtd", "binaural_spatializer"]));
        assert_eq!(b.args["resume"], json!("frames"));
    }
}
