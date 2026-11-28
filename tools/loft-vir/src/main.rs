mod renderer;
mod track;

use loft_runner::frame::FrameOptions;
use renderer::Renderer;
use serde::Serialize;
use std::{
    collections::VecDeque, env, fs::File, io::Write, ops::Range, path::{Path, PathBuf}, process::{Command, Stdio}, time::Instant,
};
use track::{Camera, Pose, Shot, Track};

const USAGE: &str = "\
loft-vir bench [--assets DIR] [--frames 120] [--warmup 15] [render options]\n\
loft-vir [render|still|clip] [--assets DIR] --out FILE.png|FILE.mp4\n\
  [--camera front_3q|chase|hood|cockpit|trackside|oak_tree] [--station METRES]\n\
  [--wetness 0.12] [--size 1280x720] [--frames 4] [--fps 60]\n\
  [--shadow-size 2048] [--rt-reflections] [--no-jitter] [--frame N (still)]\n\
  [--car-glb PATH] [--track TRACK.glb|RIBBON.json] [--trace POSES.jsonl|POSES.csv]\n\
--car-glb accepts glTF 2.0/GLB in metres, Y-up, nose +Z (default: <assets>/gt_car.glb).\n\
--vir-dir aliases --assets (defaults to the track directory or current directory).\n\
--rt-reflections builds triangle BLAS/TLAS and runs RasterPbrRt hardware ray-queried reflections.\n\
--no-jitter disables 8-frame Halton subpixel TAA jitter.\n\
PNG saves the final frame. MP4 uses FFmpeg.\n\
Trace rows contain x,y,z,yaw,pitch,roll,steer,wheel_spin (one pose per frame, angles in radians).\n\
For per-wheel poses (FL, FR, RL, RR), use JSONL arrays for steer and spin or 14 CSV columns.";

fn parse<T: std::str::FromStr>(value: &str, flag: &str) -> Result<T, String> {
    value.parse().map_err(|_| format!("invalid {flag}: {value}"))
}

#[derive(Clone, Copy)]
enum Mode { Render, Still, Clip, Bench }

struct FrameTiming { wall_ms: f64, gpu_ms: Option<f64> }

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
        let rank = |percent: usize| samples[(samples.len().saturating_mul(percent)).div_ceil(100) - 1];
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

fn report(renderer: &Renderer, size: [u32; 2], shadow_side: u32, warmup: u32, timings: &[FrameTiming], bench: bool) -> Result<(), String> {
    let wall = TimingStats::from_samples(timings.iter().map(|t| t.wall_ms).collect());
    let gpu = timings.iter().map(|t| t.gpu_ms).collect::<Option<Vec<_>>>().map(TimingStats::from_samples);
    let gpu_line = gpu.as_ref().map_or_else(|| "GPU timestamps unavailable".into(), |s| s.line("GPU"));
    let (triangles, draws, tlas) = renderer.counts();
    if bench {
        let [shadow, geometry, glass] = renderer.submitted_triangles();
        println!("{} | {}x{} | {triangles} triangles, {draws} draws, {tlas} TLAS instances | {warmup} warmup, {} timed frames",
            renderer.gpu.adapter, size[0], size[1], timings.len());
        println!("{}\n{gpu_line}", wall.line("Wall retirement interval"));
        println!("{}", serde_json::to_string(&serde_json::json!({
            "adapter": renderer.gpu.adapter, "resolution": size, "shadow_size": shadow_side,
            "triangles": triangles, "draws": draws, "tlas_instances": tlas,
            "last_frame_submitted_triangles": { "shadow": shadow, "geometry": geometry, "glass": glass },
            "warmup_frames": warmup, "timed_frames": timings.len(),
            "wall": wall, "gpu": gpu, "percentile_method": "nearest_rank",
            "gpu_scope": "first_raster_pass_through_tonemap",
            "wall_scope": "ordered_frame_retirement_including_fill_and_drain_excluding_timestamp_readback",
            "contention": "unverified; run under agent-build --gpu and tools/gpu_lock.sh"
        })).map_err(|e| e.to_string())?);
    } else {
        println!("Render {} frames at {}x{} | {} | {gpu_line}", timings.len(), size[0], size[1], wall.line("Wall retirement interval"));
    }
    Ok(())
}

fn run() -> Result<(), String> {
    let mut args = env::args().skip(1).peekable();
    let mode = match args.peek().map(String::as_str) {
        Some("bench") => { args.next(); Mode::Bench }
        Some("still") => { args.next(); Mode::Still }
        Some("clip") => { args.next(); Mode::Clip }
        Some("render") => { args.next(); Mode::Render }
        Some(_) | None => Mode::Render,
    };
    let bench = matches!(mode, Mode::Bench);
    let (mut assets, mut out, mut trace, mut ribbon) = (None, None, None, None);
    let (mut car_glb, mut warmup) = (None, if bench { 15_u32 } else { 0 });
    let (mut camera, mut station, mut wetness) = (Camera::FrontThreeQuarter, None, 0.12_f32);
    let (mut size, mut frames, mut fps) = ([1280_u32, 720], if bench { 120_u32 } else { 4 }, 60_u32);
    let (mut shadow_side, mut rt, mut jitter, mut still_frame) = (2048_u32, false, true, None::<u32>);
    while let Some(flag) = args.next() {
        if matches!(flag.as_str(), "--help" | "-h") { println!("{USAGE}"); return Ok(()); }
        if flag == "--rt-reflections" { rt = true; continue; }
        if flag == "--no-jitter" { jitter = false; continue; }
        let value = args.next().ok_or_else(|| format!("missing value for {flag}"))?;
        match flag.as_str() {
            "--shadow-size" => shadow_side = parse(&value, &flag)?,
            "--frame" if matches!(mode, Mode::Still) => still_frame = Some(parse(&value, &flag)?),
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
    let assets = assets.unwrap_or_else(|| ribbon.as_deref().and_then(Path::parent)
        .unwrap_or(Path::new(".")).to_path_buf());
    if station.is_some_and(|s| !s.is_finite()) || !(0.0..=1.0).contains(&wetness)
        || size.contains(&0) || shadow_side == 0 || frames == 0 || fps == 0
    {
        return Err("provide a finite station, wetness in [0,1], and positive size, shadow size, frames and fps".into());
    }

    // A still uses up to --frames history samples ending at the selected trace pose.
    let total = match still_frame {
        Some(i) => i.checked_add(1).ok_or("--frame is too large")?,
        None => frames.checked_add(warmup).ok_or("warmup + frames overflows u32")?,
    };
    let first = if still_frame.is_some() { total.saturating_sub(frames) } else { 0 };
    let output = match mode {
        Mode::Bench => None,
        Mode::Render | Mode::Still | Mode::Clip => {
            let path = out.ok_or("--out is required")?;
            let video = match path.extension().and_then(|s| s.to_str()) {
                Some("png") => false,
                Some("mp4") => true,
                Some(_) | None => return Err("--out expects a .png or .mp4 filename".into()),
            };
            if matches!(mode, Mode::Still) && video { return Err("still requires a .png output".into()); }
            if matches!(mode, Mode::Clip) && !video { return Err("clip requires an .mp4 output".into()); }
            Some((path, video))
        }
    };
    let car_glb = car_glb.unwrap_or_else(|| assets.join("gt_car.glb"));
    let (mesh, ribbon) = match ribbon {
        Some(path) if matches!(path.extension().and_then(|e| e.to_str()), Some("glb" | "gltf")) =>
            (path, assets.join("vir_grand_v2.json")),
        Some(path) => (assets.join("vir_track.glb"), path),
        None => (assets.join("vir_track.glb"), assets.join("vir_grand_v2.json")),
    };
    let track = Track::load(&assets, &ribbon)?;
    let station = station.unwrap_or(if matches!(camera, Camera::OakTree) { track.oak_station } else { 0. });
    let trace = trace.as_deref().map(|p| track.trace(p)).transpose()?;
    if trace.as_ref().is_some_and(|poses| poses.len() < total as usize) {
        return Err("trace has fewer poses than the requested frame range".into());
    }
    let pose = |i: u32| trace.as_ref().map_or_else(
        || track.sample_track(station + 40. * f64::from(i) / f64::from(fps)),
        |poses| poses[i as usize],
    );
    let mut renderer = Renderer::new(&mesh, &car_glb, size, shadow_side, rt)?;
    let anchor = if matches!(mode, Mode::Still) { pose(total - 1) } else { pose(first) };
    let shot = Shot { camera, anchor, fps, wetness, jitter };
    let timings = match mode {
        Mode::Bench => {
            render_frames(&mut renderer, &shot, &pose, 0..warmup, false)?;
            render_frames(&mut renderer, &shot, &pose, warmup..total, true)?
        }
        Mode::Render | Mode::Still | Mode::Clip => {
            let (out, video) = output.as_ref().expect("validated render output");
            if *video {
                let clock = TimestampPool::new(&renderer, 1)?;
                let mut timings = Vec::with_capacity(frames as usize);
                clip(out, size, frames, fps, |i| {
                    timings.extend(render_frames_with_clock(&mut renderer, &shot, &pose, i..i + 1, true, clock.as_ref())?);
                    renderer.pixels()
                })?;
                timings
            } else {
                let timings = render_frames(&mut renderer, &shot, &pose, first..total, true)?;
                let pixels = renderer.pixels()?;
                let file = File::create(out).map_err(|e| format!("{}: {e}", out.display()))?;
                let mut png = png::Encoder::new(file, size[0], size[1]);
                png.set_color(png::ColorType::Rgba);
                png.set_depth(png::BitDepth::Eight);
                png.set_source_srgb(png::SrgbRenderingIntent::Perceptual);
                let mut writer = png.write_header().map_err(|e| e.to_string())?;
                writer.write_image_data(&pixels).map_err(|e| e.to_string())?;
                writer.finish().map_err(|e| e.to_string())?;
                timings
            }
        }
    };
    report(&renderer, size, shadow_side, warmup, &timings, bench)
}

struct TimestampPool {
    set: wgpu::QuerySet,
    buffer: wgpu::Buffer,
    stride: u32,
    batch_len: u32,
}

impl TimestampPool {
    fn new(renderer: &Renderer, batch_len: u32) -> Result<Option<Self>, String> {
        let stride = renderer.queries_per_frame;
        if stride == 0 || stride > wgpu::QUERY_SET_MAX_QUERIES {
            return Err("invalid raster_pbr query count".into());
        }
        if !renderer.gpu.timestamps || batch_len == 0 {
            return Ok(None);
        }
        let batch_len = (wgpu::QUERY_SET_MAX_QUERIES / stride).min(batch_len);
        let count = batch_len * stride;
        let set = renderer.gpu.device.create_query_set(&wgpu::QuerySetDescriptor {
            label: Some("VIR frame timestamps"), ty: wgpu::QueryType::Timestamp, count,
        });
        let buffer = renderer.gpu.device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("VIR timestamp resolve"), size: u64::from(count) * 8, mapped_at_creation: false,
            usage: wgpu::BufferUsages::QUERY_RESOLVE | wgpu::BufferUsages::COPY_SRC,
        });
        Ok(Some(Self { set, buffer, stride, batch_len }))
    }
}

// Resolve completed command buffers in batches. Metal can return stale timestamp
// ends when a resolve is encoded in the same submission as the render passes.
fn render_frames(renderer: &mut Renderer, shot: &Shot, pose: &impl Fn(u32) -> Pose,
    frames: Range<u32>, timed: bool) -> Result<Vec<FrameTiming>, String> {
    if frames.is_empty() { return Ok(Vec::new()); }
    let clock = if timed { TimestampPool::new(renderer, frames.end - frames.start)? } else { None };
    render_frames_with_clock(renderer, shot, pose, frames, timed, clock.as_ref())
}

fn render_frames_with_clock(renderer: &mut Renderer, shot: &Shot, pose: &impl Fn(u32) -> Pose,
    frames: Range<u32>, timed: bool, clock: Option<&TimestampPool>) -> Result<Vec<FrameTiming>, String> {
    if frames.is_empty() { return Ok(Vec::new()); }
    let stride = clock.map_or(renderer.queries_per_frame, |c| c.stride);
    if stride == 0 || stride > wgpu::QUERY_SET_MAX_QUERIES { return Err("invalid raster_pbr query count".into()); }
    let batch_len = clock.map_or(frames.end - frames.start, |c| c.batch_len).min(frames.end - frames.start);
    let mut timings = Vec::new();
    for start in (frames.start..frames.end).step_by(batch_len as usize) {
        let end = start.saturating_add(batch_len).min(frames.end);
        let mut pending = VecDeque::with_capacity(3);
        let mut coverage = Vec::new();
        let first = timings.len();
        let mut last = Instant::now();
        let mut retire = |device: &wgpu::Device, submission| -> Result<(), String> {
            device.poll(wgpu::PollType::Wait { submission_index: Some(submission), timeout: None })
                .map_err(|e| e.to_string())?;
            let now = Instant::now();
            if timed {
                timings.push(FrameTiming { wall_ms: (now - last).as_secs_f64() * 1000., gpu_ms: None });
            }
            last = now;
            Ok(())
        };
        for i in start..end {
            if pending.len() == 3 { retire(&renderer.gpu.device, pending.pop_front().expect("three in flight"))?; }
            let options = FrameOptions { timestamps: clock.map(|c| &c.set),
                timestamp_start: (i - start) * stride, ..Default::default() };
            let (submission, record) = renderer.frame(shot, pose(i), i, options)?;
            pending.push_back(submission);
            if clock.is_some() { coverage.push(record.timestamp_required); }
        }
        for submission in pending { retire(&renderer.gpu.device, submission)?; }
        if let Some(pool) = clock {
            let g = &renderer.gpu;
            let mut enc = g.device.create_command_encoder(&Default::default());
            enc.resolve_query_set(&pool.set, 0..(end - start) * stride, &pool.buffer, 0);
            g.queue.submit([enc.finish()]);
            let data = loft_runner::read_buffer(&g.device, &g.queue, &pool.buffer).map_err(|e| format!("timestamps: {e:?}"))?;
            let rows = data.chunks_exact(stride as usize * 8);
            for ((frame, required), row) in timings[first..].iter_mut().zip(coverage).zip(rows) {
                let (mut begin, mut finish) = (u64::MAX, 0);
                for (pair, needed) in row.as_chunks::<16>().0.iter().zip(required) {
                    if !needed { continue; }
                    let [a, b] = pair.as_chunks::<8>().0 else { return Err("invalid timestamp pair".into()); };
                    let (a, b) = (u64::from_le_bytes(*a), u64::from_le_bytes(*b));
                    if a == 0 || b < a { return Err("invalid GPU pass timestamps".into()); }
                    begin = begin.min(a);
                    finish = finish.max(b);
                }
                if finish <= begin { return Err("missing GPU frame interval".into()); }
                frame.gpu_ms = Some((finish - begin) as f64 * f64::from(g.queue.get_timestamp_period()) / 1e6);
            }
        }
    }
    Ok(timings)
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
