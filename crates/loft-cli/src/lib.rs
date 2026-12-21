//! Rendering and command support shared by the CLI and repository instruments.
#[path = "build/artifact.rs"]
pub mod artifact;
pub mod budget;
pub mod test_gpu;
pub mod wgsl_check;
pub use loft_native as native;

use budget::Failure;
use loft_ir::{Diag, Sources, Verdict};
use loft_passes::{Compiled, program::Program, source::Graph};
use native::Gpu;
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::{fs, io, path::{Path, PathBuf}};

pub fn sources(scene: &Path) -> Result<Graph, String> { Graph::file(scene, "") }
pub fn render(d: &Diag, src: &Sources) -> String { d.render(src) }
pub fn round2(v: f64) -> f64 { (v * 100.0).round() / 100.0 }
pub fn vec3_dot(a: [f32; 3], b: [f32; 3]) -> f32 { a[0] * b[0] + a[1] * b[1] + a[2] * b[2] }
pub fn vec3_cross(a: [f32; 3], b: [f32; 3]) -> [f32; 3] { [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]] }
pub fn vec3_norm(a: [f32; 3]) -> [f32; 3] { let l = vec3_dot(a, a).sqrt().max(1e-6); a.map(|v| v / l) }

pub fn parse_pos_u32(opt: &str, s: &str) -> Result<u32, Failure> {
    s.parse::<u32>().ok().filter(|&v| v > 0).ok_or_else(|| Failure::Usage(format!("{opt} requires a positive integer")))
}
pub fn parse_size(raw: &str) -> Result<(u32, u32), Failure> {
    raw.split_once('x').and_then(|(w, h)| Some((parse_pos_u32("--size", w).ok()?, parse_pos_u32("--size", h).ok()?)))
        .ok_or_else(|| Failure::Usage("--size requires positive WxH dimensions".into()))
}
pub fn parse_finite(opt: &str, s: &str) -> Result<f64, Failure> {
    s.parse::<f64>().ok().filter(|x| x.is_finite() && *x >= 0.0).ok_or_else(|| Failure::Usage(format!("{opt} requires a nonnegative finite number")))
}
pub fn parse_live_args(args: &mut Vec<String>) -> Result<Vec<(String, f32)>, Failure> {
    let mut live = Vec::new();
    while let Some(pair) = flag(args, "--live")? {
        let (n, v) = pair.split_once('=').ok_or_else(|| Failure::Usage("--live requires PARAM=VALUE".into()))?;
        let v = v.parse::<f32>().ok().filter(|x| x.is_finite()).ok_or_else(|| Failure::Usage("--live requires a finite scalar".into()))?;
        live.push((n.to_owned(), v));
    }
    Ok(live)
}
pub fn resolve_live_params(compiled: &Compiled, src: &Sources, live: &[(String, f32)]) -> Result<Vec<(usize, f32)>, Failure> {
    let prog = compiled.prog();
    live.iter().map(|(name, value)| {
        let key = loft_passes::param_key(&compiled.modules, name).map_err(|d| Failure::Compile(d.render(src)))?;
        prog.param_word(&key).map(|w| (w, *value)).ok_or_else(|| Failure::Usage(format!("no live scalar param {name}")))
    }).collect()
}
pub fn collect_files_with_ext(dir: &Path, ext: &str, out: &mut Vec<PathBuf>) -> io::Result<()> {
    for entry in fs::read_dir(dir)? {
        let path = entry?.path();
        if path.is_dir() { collect_files_with_ext(&path, ext, out)?; }
        else if path.is_file() && path.extension().is_some_and(|e| e.eq_ignore_ascii_case(ext)) { out.push(path); }
    }
    Ok(())
}

/// `--set NAME=VALUE` pairs. Duplicate keys are rejected with `E602`.
pub fn overrides(args: &mut Vec<String>) -> Result<Vec<(String, f64)>, String> {
    let mut out: Vec<(String, f64)> = vec![];
    while let Some(i) = args.iter().position(|a| a == "--set") {
        let kv = args.get(i + 1).cloned().ok_or("--set needs NAME=VALUE")?;
        args.drain(i..i + 2);
        let (k, v) = kv.split_once('=').ok_or("--set needs NAME=VALUE")?;
        if out.iter().any(|(existing, _)| existing == k) { return Err(format!("error[E602]: duplicate --set {k}")); }
        out.push((k.to_string(), v.parse::<f64>().map_err(|_| format!("--set {k}: `{v}` is not a number"))?));
    }
    Ok(out)
}
pub fn variant_policy(args: &mut Vec<String>) -> Result<loft_ir::execution::VariantPolicy, Failure> {
    use loft_ir::execution::VariantPolicy;
    match flag(args, "--variant")?.as_deref() {
        None | Some("fastest") => Ok(VariantPolicy::Fastest), Some("portable") => Ok(VariantPolicy::ForcePortable),
        Some("det-only" | "det_only") => Ok(VariantPolicy::StrictDetOnly),
        Some(other) => Err(Failure::Usage(format!("unknown --variant `{other}`; expected fastest, portable, or det-only"))),
    }
}
pub fn flag(args: &mut Vec<String>, name: &str) -> Result<Option<String>, Failure> {
    let Some(i) = args.iter().position(|a| a == name) else { return Ok(None); };
    let v = args.get(i + 1).filter(|a| !a.starts_with("--")).cloned().ok_or_else(|| Failure::Usage(format!("{name} requires a value")))?;
    args.drain(i..i + 2);
    Ok(Some(v))
}
/// Strip a boolean CLI flag (e.g. `--no-fuse`), returning `true` if present.
pub fn bool_flag(args: &mut Vec<String>, name: &str) -> bool {
    let found = args.iter().any(|a| a == name);
    if found { args.retain(|a| a != name); }
    found
}
pub fn shader_hashes(program: &Program) -> Result<Vec<(String, String)>, String> {
    Ok(program.modules.iter().map(|m| (m.name.clone(), format!("{:x}", Sha256::digest(m.wgsl.as_bytes())))).collect())
}
pub fn write_json(path: &str, value: &impl Serialize) -> Result<(), Failure> {
    let data = serde_json::to_string_pretty(value).map_err(|e| Failure::Usage(e.to_string()))?;
    if path == "-" { println!("{data}"); Ok(()) } else { fs::write(path, data + "\n").map_err(|e| Failure::Usage(format!("{path}: {e}"))) }
}
pub fn write_png(path: &Path, size: (u32, u32), rgba: &[u8]) -> Result<(), String> {
    if let Some(dir) = path.parent() { fs::create_dir_all(dir).map_err(|e| e.to_string())?; }
    let mut e = png::Encoder::new(io::BufWriter::new(fs::File::create(path).map_err(|e| format!("{}: {e}", path.display()))?), size.0, size.1);
    e.set_color(png::ColorType::Rgba); e.set_depth(png::BitDepth::Eight);
    e.write_header().and_then(|mut w| w.write_image_data(rgba)).map_err(|e| e.to_string())
}

/// Save a lossless measurement frame or a WebP review plate.
pub fn write_still(path: &Path, size: (u32, u32), rgba: &[u8]) -> Result<(), String> {
    use std::process::Command;
    if !path.extension().is_some_and(|x| x.eq_ignore_ascii_case("webp")) { return write_png(path, size, rgba); }
    let dir = path.parent().filter(|p| !p.as_os_str().is_empty()).unwrap_or(Path::new("."));
    fs::create_dir_all(dir).map_err(|e| format!("{}: {e}", dir.display()))?;
    let temp = |e: io::Error| format!("{}: {e}", path.display());
    let (source, encoded) = (tempfile::NamedTempFile::new().map_err(temp)?, tempfile::NamedTempFile::new_in(dir).map_err(temp)?);
    write_png(source.path(), size, rgba)?;
    let encode = Command::new("cwebp").args(["-quiet", "-q", "95", "-m", "6"]).arg(source.path()).arg("-o").arg(encoded.path()).output();
    let (tool, out) = match encode {
        Err(e) if e.kind() == io::ErrorKind::NotFound => ("ffmpeg", Command::new("ffmpeg").args(["-y", "-nostdin", "-v", "error", "-i"]).arg(source.path()).args(["-c:v", "libwebp", "-quality", "95", "-f", "webp"]).arg(encoded.path()).output()),
        result => ("cwebp", result),
    };
    let out = out.map_err(|e| format!("{}: WebP requires cwebp or ffmpeg ({tool}: {e})", path.display()))?;
    if !out.status.success() { return Err(format!("{}: {tool} {}: {}", path.display(), out.status, String::from_utf8_lossy(&out.stderr).trim())); }
    encoded.persist(path).map_err(|e| format!("{}: {e}", path.display()))?;
    Ok(())
}
pub fn read_png(path: &Path) -> Result<((u32, u32), Vec<u8>), String> {
    let mut dec = png::Decoder::new(io::BufReader::new(fs::File::open(path).map_err(|e| format!("{}: {e}", path.display()))?));
    dec.set_transformations(png::Transformations::EXPAND | png::Transformations::STRIP_16);
    let mut reader = dec.read_info().map_err(|e| format!("{}: {e}", path.display()))?;
    let mut buf = vec![0u8; reader.output_buffer_size().ok_or("png buffer size overflow")?];
    let info = reader.next_frame(&mut buf).map_err(|e| format!("{}: {e}", path.display()))?;
    let bytes = &buf[..info.buffer_size()];
    let rgba = match info.color_type {
        png::ColorType::Rgba => bytes.to_vec(),
        png::ColorType::Rgb => bytes.as_chunks::<3>().0.iter().flat_map(|&[r, g, b]| [r, g, b, 255]).collect(),
        png::ColorType::Grayscale => bytes.iter().flat_map(|&v| [v, v, v, 255]).collect(),
        png::ColorType::GrayscaleAlpha => bytes.as_chunks::<2>().0.iter().flat_map(|&[v, a]| [v, v, v, a]).collect(),
        png::ColorType::Indexed => return Err(format!("{}: unexpected indexed png", path.display())),
    };
    Ok(((info.width, info.height), rgba))
}

fn decode_verdict(record: Option<[f32; 2]>) -> Verdict {
    match record {
        Some([1.0, value]) if value.is_finite() && value >= 0.0 => Verdict::Held { margin: value.into() },
        Some([2.0, value]) if value.is_finite() && value >= 0.0 => Verdict::Missed { by: value.into() },
        Some([3.0, _]) => Verdict::Unknown { reason: "authored check returned Unknown".into() },
        _ => Verdict::Unknown { reason: "missing or nonfinite check record".into() },
    }
}
pub fn check_records(p: &Program, samples: &[loft_passes::program::MotionSample]) -> Vec<(String, Verdict)> {
    let mut results = vec![];
    for step in &p.dispatches {
        let (kind, rows, _, _) = step.input.view(&p.kinds).expect("compiled dispatch input");
        for name in &step.checks {
            let mut records = samples.iter().filter(|s| s.kind == kind).flat_map(|s| &s.checks).filter(|(n, _)| n == name).map(|(_, v)| v);
            let values = records.next().filter(|v| records.next().is_none() && v.len() == rows as usize);
            for row in 0..rows as usize { results.push((format!("{kind}[{row}].{name}"), decode_verdict(values.map(|v| v[row])))); }
        }
    }
    results
}
pub fn authored_checks(g: &Gpu, p: &Program, t: f32) -> Result<Vec<(String, Verdict)>, String> {
    if p.dispatches.iter().all(|m| m.checks.is_empty()) { Ok(vec![]) } else { native::sample_motion(g, p, t).map(|s| check_records(p, &s)) }
}
pub fn quantile(xs: &[f64], q: f64) -> f64 { let mut s = xs.to_vec(); s.sort_by(f64::total_cmp); percentile_nearest_rank(&s, q) }
pub fn percentile_nearest_rank(sorted: &[f64], p: f64) -> f64 { assert!(!sorted.is_empty() && (0.0..=1.0).contains(&p)); sorted[((p * sorted.len() as f64).ceil() as usize).saturating_sub(1)] }
pub fn write(path: &Path, bytes: &[u8]) -> Result<(), Failure> {
    use io::Write;
    let err = |e: io::Error| Failure::Usage(format!("{}: {e}", path.display()));
    let mut file = tempfile::NamedTempFile::new_in(path.parent().filter(|p| !p.as_os_str().is_empty()).unwrap_or(Path::new("."))).map_err(err)?;
    file.write_all(bytes).map_err(err)?;
    file.persist(path).map_err(|e| err(e.error))?;
    Ok(())
}
pub fn live_names<'a>(prog: &'a loft_passes::Prog<'_>) -> impl Iterator<Item = &'a str> { prog.continuous_params().map(|(n, _)| n) }
