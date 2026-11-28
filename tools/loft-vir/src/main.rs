mod renderer;
mod track;

use renderer::{Camera, FrameTiming, Renderer};
use serde::Serialize;
use std::{
    env, fs::File, io::Write, path::{Path, PathBuf}, process::{Command, Stdio},
};
use track::Track;

const USAGE: &str = "\
loft-vir bench --assets DIR [--frames 120] [--warmup 15] [render options]\n\
loft-vir [render] --assets DIR --out FILE.png|FILE.mp4\n\
  [--camera front_3q|chase|hood|trackside|oak_tree] [--station METRES]\n\
  [--wetness 0.35] [--size 1280x720] [--frames 4] [--fps 60]\n\
  [--car-glb PATH] [--track VIR_GRAND_V2.json] [--trace POSES.jsonl|POSES.csv]\n\
--car-glb accepts glTF 2.0/GLB in metres, Y-up, nose +Z (default: <assets>/gt_car.glb).\n\
--vir-dir aliases --assets. PNG saves the final frame. MP4 uses FFmpeg.\n\
Trace rows contain x,y,z,yaw,pitch,roll,steer,wheel_spin (one pose per frame, angles in radians).\n\
For per-wheel poses (FL, FR, RL, RR), use JSONL arrays for steer and spin or 14 CSV columns.";

fn parse<T: std::str::FromStr>(value: &str, flag: &str) -> Result<T, String> {
    value.parse().map_err(|_| format!("invalid {flag}: {value}"))
}

#[derive(Clone, Copy)]
enum Mode { Render, Bench }

#[derive(Serialize)]
struct TimingStats {
    p50_ms: f64,
    p95_ms: f64,
    mean_ms: f64,
    min_ms: f64,
    fps_mean: f64,
    fps_p95: f64,
}
impl TimingStats {
    fn from_samples(mut samples: Vec<f64>) -> Self {
        samples.sort_by(f64::total_cmp);
        // Nearest-rank percentiles; FPS at p95 is 1000 / the slow-frame percentile.
        let rank = |percent: usize| samples[(samples.len() * percent).div_ceil(100) - 1];
        let mean_ms = samples.iter().sum::<f64>() / samples.len() as f64;
        let p95_ms = rank(95);
        Self { p50_ms: rank(50), p95_ms, mean_ms, min_ms: samples[0],
            fps_mean: 1000. / mean_ms, fps_p95: 1000. / p95_ms }
    }

    fn line(&self, name: &str) -> String {
        format!("{name}: p50 {:.3}, p95 {:.3}, mean {:.3}, min {:.3} ms/frame; mean {:.1}, p95 {:.1} FPS",
            self.p50_ms, self.p95_ms, self.mean_ms, self.min_ms, self.fps_mean, self.fps_p95)
    }
}

fn report(renderer: &Renderer, size: [u32; 2], warmup: u32, timings: &[FrameTiming], bench: bool) -> Result<(), String> {
    let wall = TimingStats::from_samples(timings.iter().map(|t| t.wall_ms).collect());
    let gpu = timings.iter().map(|t| t.gpu_ms).collect::<Option<Vec<_>>>().map(TimingStats::from_samples);
    let gpu_line = gpu.as_ref().map_or_else(|| "GPU timestamps unavailable".into(), |s| s.line("GPU"));
    let (triangles, draws, tlas) = renderer.counts();
    if bench {
        println!("{} | {}x{} | {triangles} triangles, {draws} draws, {tlas} TLAS instances | {warmup} warmup, {} timed frames",
            renderer.adapter, size[0], size[1], timings.len());
        println!("{}\n{gpu_line}", wall.line("Wall CPU+GPU"));
        println!("{}", serde_json::to_string(&serde_json::json!({
            "adapter": renderer.adapter, "resolution": size,
            "triangles": triangles, "draws": draws, "tlas_instances": tlas,
            "warmup_frames": warmup, "timed_frames": timings.len(),
            "wall": wall, "gpu": gpu, "percentile_method": "nearest_rank",
            "gpu_scope": "before_tlas_through_tonemap",
            "wall_scope": "cpu_encoding_upload_submission_gpu_and_timestamp_readback",
            "contention": "unverified; run under agent-build --gpu and tools/gpu_lock.sh"
        })).map_err(|e| e.to_string())?);
    } else {
        println!("Render {} frames at {}x{} | {} | {gpu_line}", timings.len(), size[0], size[1], wall.line("Wall CPU+GPU"));
    }
    Ok(())
}

fn run() -> Result<(), String> {
    let mut args = env::args().skip(1).peekable();
    let mode = match args.peek().map(String::as_str) {
        Some("bench") => { args.next(); Mode::Bench }
        Some("render") => { args.next(); Mode::Render }
        Some(_) | None => Mode::Render,
    };
    let bench = matches!(mode, Mode::Bench);
    let (mut assets, mut out, mut trace, mut ribbon) = (None, None, None, None);
    let (mut car_glb, mut warmup) = (None, if bench { 15_u32 } else { 0 });
    let (mut camera, mut station, mut wetness) = (Camera::FrontThreeQuarter, None, 0.35_f32);
    let (mut size, mut frames, mut fps) = ([1280_u32, 720], if bench { 120_u32 } else { 4 }, 60_u32);
    while let Some(flag) = args.next() {
        if matches!(flag.as_str(), "--help" | "-h") { println!("{USAGE}"); return Ok(()); }
        let value = args.next().ok_or_else(|| format!("missing value for {flag}"))?;
        match flag.as_str() {
            "--assets" | "--vir-dir" => assets = Some(PathBuf::from(value)),
            "--out" if !bench => out = Some(PathBuf::from(value)),
            "--warmup" if bench => warmup = parse(&value, &flag)?,
            "--car-glb" => car_glb = Some(PathBuf::from(value)),
            "--trace" => trace = Some(PathBuf::from(value)),
            "--track" => ribbon = Some(PathBuf::from(value)),
            "--camera" => camera = value.parse()?,
            "--station" => station = Some(parse::<f64>(&value, &flag)?),
            "--wetness" => wetness = parse(&value, &flag)?,
            "--frames" => frames = parse(&value, &flag)?,
            "--fps" => fps = parse(&value, &flag)?,
            "--size" => {
                let (w, h) = value.split_once('x').ok_or("--size expects WIDTHxHEIGHT")?;
                size = [parse(w, &flag)?, parse(h, &flag)?];
            }
            _ => return Err(format!("unknown argument {flag}")),
        }
    }
    let assets = assets.ok_or("--assets is required")?;
    if station.is_some_and(|s| !s.is_finite()) || !(0.0..=1.0).contains(&wetness)
        || size.contains(&0) || frames == 0 || fps == 0
    {
        return Err("provide a finite station, wetness in [0,1], and positive size, frames and fps".into());
    }

    let total = frames.checked_add(warmup).ok_or("warmup + frames overflows u32")?;
    let output = match mode {
        Mode::Bench => None,
        Mode::Render => {
            let path = out.ok_or("--out is required")?;
            let video = match path.extension().and_then(|s| s.to_str()) {
                Some("png") => false,
                Some("mp4") => true,
                Some(_) | None => return Err("--out expects a .png or .mp4 filename".into()),
            };
            Some((path, video))
        }
    };
    let car_glb = car_glb.unwrap_or_else(|| assets.join("gt_car.glb"));
    let ribbon = ribbon.unwrap_or_else(|| assets.join("vir_grand_v2.json"));
    let track = Track::load(&assets, &ribbon)?;
    let station = station.unwrap_or(if matches!(camera, Camera::OakTree) { track.oak_station } else { 0. });
    let trace = trace.as_deref().map(|p| track.trace(p)).transpose()?;
    if trace.as_ref().is_some_and(|poses| poses.len() < total as usize) {
        return Err("trace has fewer poses than warmup + frames".into());
    }
    let pose = |i: u32| trace.as_ref().map_or_else(
        || track.sample_track(station + 40. * f64::from(i) / f64::from(fps)),
        |poses| poses[i as usize],
    );
    let mut renderer = Renderer::new(&assets, &car_glb, size)?;
    let anchor = pose(0);
    let draw = |renderer: &mut Renderer, i| renderer.frame(camera, anchor, pose(i), i, fps, wetness);
    let mut timings = Vec::with_capacity(frames as usize);
    match mode {
        Mode::Bench => {
            for i in 0..warmup { draw(&mut renderer, i)?; }
            for i in warmup..total { timings.push(draw(&mut renderer, i)?); }
        }
        Mode::Render => {
            let (out, video) = output.as_ref().expect("validated render output");
            if *video {
                clip(out, size, frames, fps, |i| {
                    timings.push(draw(&mut renderer, i)?);
                    renderer.pixels()
                })?;
            } else {
                for i in 0..frames { timings.push(draw(&mut renderer, i)?); }
                let pixels = renderer.pixels()?;
                let file = File::create(out).map_err(|e| format!("{}: {e}", out.display()))?;
                let mut png = png::Encoder::new(file, size[0], size[1]);
                png.set_color(png::ColorType::Rgba);
                png.set_depth(png::BitDepth::Eight);
                png.set_source_srgb(png::SrgbRenderingIntent::Perceptual);
                let mut writer = png.write_header().map_err(|e| e.to_string())?;
                writer.write_image_data(&pixels).map_err(|e| e.to_string())?;
                writer.finish().map_err(|e| e.to_string())?;
            }
        }
    }
    report(&renderer, size, warmup, &timings, bench)
}

fn clip(
    out: &Path, [w, h]: [u32; 2], frames: u32, fps: u32,
    mut draw: impl FnMut(u32) -> Result<Vec<u8>, String>,
) -> Result<(), String> {
    let mut ffmpeg = Command::new("ffmpeg")
        .args(["-nostdin", "-v", "error", "-n", "-f", "rawvideo", "-pixel_format", "rgba",
            "-video_size", &format!("{w}x{h}"), "-framerate", &fps.to_string(), "-i", "-",
            "-vf", "pad=ceil(iw/2)*2:ceil(ih/2)*2", "-pix_fmt", "yuv420p",
            "-c:v", "libsvtav1", "-preset", "10", "-crf", "42"])
        .arg(out).stdin(Stdio::piped()).spawn().map_err(|e| format!("ffmpeg: {e}"))?;
    let mut input = ffmpeg.stdin.take().expect("piped stdin");
    let result = (0..frames).try_for_each(|i| input.write_all(&draw(i)?).map_err(|e| format!("ffmpeg: {e}")));
    drop(input);
    if result.is_err() { let _ = ffmpeg.kill(); }
    let status = ffmpeg.wait().map_err(|e| format!("ffmpeg: {e}"))?;
    result?;
    if !status.success() { return Err(format!("ffmpeg: {status}")); }
    Ok(())
}

fn main() {
    if let Err(error) = run() {
        eprintln!("loft-vir: {error}\n{USAGE}");
        std::process::exit(1);
    }
}
