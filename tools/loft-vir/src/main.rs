mod renderer;
mod track;

use renderer::{Camera, Renderer};
use std::{
    env, fs::File, io::Write, path::{Path, PathBuf}, process::{Command, Stdio},
};
use track::Track;

const USAGE: &str = "\
loft-vir [render] --assets DIR --out FILE.png|FILE.mp4\n\
  [--camera front_3q|chase|hood|trackside|oak_tree] [--station METRES]\n\
  [--wetness 0.35] [--size 1280x720] [--frames 4] [--fps 60]\n\
  [--track VIR_GRAND_V2.json] [--trace POSES.jsonl|POSES.csv]\n\
--vir-dir aliases --assets. PNG saves the final frame. MP4 uses FFmpeg.\n\
Trace rows contain x,y,z,yaw,pitch,roll,steer,wheel_spin (one pose per frame, angles in radians).\n\
For per-wheel poses (FL, FR, RL, RR), use JSONL arrays for steer and spin or 14 CSV columns.";

fn parse<T: std::str::FromStr>(value: &str, flag: &str) -> Result<T, String> {
    value.parse().map_err(|_| format!("invalid {flag}: {value}"))
}

fn run() -> Result<(), String> {
    let mut args = env::args().skip(1).peekable();
    if args.peek().is_some_and(|arg| arg == "render") { args.next(); }
    let (mut assets, mut out, mut trace, mut ribbon) = (None, None, None, None);
    let (mut camera, mut station, mut wetness) = (Camera::FrontThreeQuarter, None, 0.35_f32);
    let (mut size, mut frames, mut fps) = ([1280_u32, 720], 4_u32, 60_u32);
    while let Some(flag) = args.next() {
        if matches!(flag.as_str(), "--help" | "-h") { println!("{USAGE}"); return Ok(()); }
        let value = args.next().ok_or_else(|| format!("missing value for {flag}"))?;
        match flag.as_str() {
            "--assets" | "--vir-dir" => assets = Some(PathBuf::from(value)),
            "--out" => out = Some(PathBuf::from(value)),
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
    let out = out.ok_or("--out is required")?;
    let video = match out.extension().and_then(|s| s.to_str()) {
        Some("png") => false,
        Some("mp4") => true,
        Some(_) | None => return Err("--out expects a .png or .mp4 filename".into()),
    };
    if station.is_some_and(|s| !s.is_finite()) || !(0.0..=1.0).contains(&wetness)
        || size.contains(&0) || frames == 0 || fps == 0
    {
        return Err("provide a finite station, wetness in [0,1], and positive size, frames and fps".into());
    }

    let ribbon = ribbon.unwrap_or_else(|| assets.join("vir_grand_v2.json"));
    let track = Track::load(&assets, &ribbon)?;
    let station = station.unwrap_or(if matches!(camera, Camera::OakTree) { track.oak_station } else { 0. });
    let trace = trace.as_deref().map(|p| track.trace(p)).transpose()?;
    if trace.as_ref().is_some_and(|poses| poses.len() < frames as usize) {
        return Err("trace has fewer poses than --frames".into());
    }
    let pose = |i: u32| trace.as_ref().map_or_else(
        || track.sample_track(station + 40. * f64::from(i) / f64::from(fps)),
        |poses| poses[i as usize],
    );
    let mut renderer = Renderer::new(&assets, size)?;
    let anchor = pose(0);
    let draw = |renderer: &mut Renderer, i| renderer.frame(camera, anchor, pose(i), i, fps, wetness);
    if video {
        return clip(&out, size, frames, fps, |i| { draw(&mut renderer, i)?; renderer.pixels() });
    }
    for i in 0..frames { draw(&mut renderer, i)?; }
    let pixels = renderer.pixels()?;
    let file = File::create(&out).map_err(|e| format!("{}: {e}", out.display()))?;
    let mut png = png::Encoder::new(file, size[0], size[1]);
    png.set_color(png::ColorType::Rgba);
    png.set_depth(png::BitDepth::Eight);
    png.set_source_srgb(png::SrgbRenderingIntent::Perceptual);
    let mut writer = png.write_header().map_err(|e| e.to_string())?;
    writer.write_image_data(&pixels).map_err(|e| e.to_string())?;
    writer.finish().map_err(|e| e.to_string())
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
