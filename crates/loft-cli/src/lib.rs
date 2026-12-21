//! Rendering and command support shared by the CLI and repository instruments.
#[path = "build/artifact.rs"]
pub mod artifact;
pub mod budget;
pub mod test_gpu;
pub mod wgsl_check;
pub use loft_native as native;

use budget::Failure;
use loft_ir::{Diag, Sources, Verdict};
use loft_passes::{program::Program, source::Graph};
use native::Gpu;
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::path::Path;

pub fn sources(scene: &Path) -> Result<Graph, String> { Graph::file(scene, "") }
pub fn render(d: &Diag, src: &Sources) -> String { d.render(src) }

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
        None | Some("fastest") => Ok(VariantPolicy::Fastest),
        Some("portable") => Ok(VariantPolicy::ForcePortable),
        Some("det-only" | "det_only") => Ok(VariantPolicy::StrictDetOnly),
        Some(other) => Err(Failure::Usage(format!("unknown --variant `{other}`; expected fastest, portable, or det-only"))),
    }
}

pub fn flag(args: &mut Vec<String>, name: &str) -> Result<Option<String>, Failure> {
    let Some(i) = args.iter().position(|a| a == name) else { return Ok(None); };
    let v = args.get(i + 1).filter(|a| !a.starts_with("--")).cloned()
        .ok_or_else(|| Failure::Usage(format!("{name} requires a value")))?;
    args.drain(i..i + 2);
    Ok(Some(v))
}

pub fn shader_hashes(program: &Program) -> Result<Vec<(String, String)>, String> {
    Ok(program.modules.iter().map(|m| (m.name.clone(), format!("{:x}", Sha256::digest(m.wgsl.as_bytes())))).collect())
}

pub fn write_json(path: &str, value: &impl Serialize) -> Result<(), Failure> {
    let data = serde_json::to_string_pretty(value).map_err(|e| Failure::Usage(e.to_string()))?;
    if path == "-" { println!("{data}"); Ok(()) }
    else { std::fs::write(path, data + "\n").map_err(|e| Failure::Usage(format!("{path}: {e}"))) }
}

pub fn write_png(path: &Path, size: (u32, u32), rgba: &[u8]) -> Result<(), String> {
    if let Some(dir) = path.parent() { std::fs::create_dir_all(dir).map_err(|e| e.to_string())?; }
    let f = std::fs::File::create(path).map_err(|e| format!("{}: {e}", path.display()))?;
    let mut e = png::Encoder::new(std::io::BufWriter::new(f), size.0, size.1);
    e.set_color(png::ColorType::Rgba);
    e.set_depth(png::BitDepth::Eight);
    e.write_header().and_then(|mut w| w.write_image_data(rgba)).map_err(|e| e.to_string())
}

/// Save a lossless measurement frame or a WebP review plate.
pub fn write_still(path: &Path, size: (u32, u32), rgba: &[u8]) -> Result<(), String> {
    use std::process::Command;
    if !path.extension().is_some_and(|x| x.eq_ignore_ascii_case("webp")) {
        return write_png(path, size, rgba);
    }
    let dir = path.parent().filter(|p| !p.as_os_str().is_empty()).unwrap_or(Path::new("."));
    std::fs::create_dir_all(dir).map_err(|e| format!("{}: {e}", dir.display()))?;
    // Stage beside the destination. A failed encoder must leave the previous plate intact.
    let temp = |e: std::io::Error| format!("{}: {e}", path.display());
    let source = tempfile::NamedTempFile::new().map_err(temp)?;
    write_png(source.path(), size, rgba)?;
    let encoded = tempfile::NamedTempFile::new_in(dir).map_err(temp)?;
    let encode = Command::new("cwebp").args(["-quiet", "-q", "95", "-m", "6"])
        .arg(source.path()).arg("-o").arg(encoded.path()).output();
    let (tool, out) = match encode {
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => ("ffmpeg", Command::new("ffmpeg")
            .args(["-y", "-nostdin", "-v", "error", "-i"]).arg(source.path())
            .args(["-c:v", "libwebp", "-quality", "95", "-f", "webp"]).arg(encoded.path()).output()),
        result => ("cwebp", result),
    };
    let out = out.map_err(|e| format!("{}: WebP requires cwebp or ffmpeg ({tool}: {e})", path.display()))?;
    if !out.status.success() {
        return Err(format!("{}: {tool} {}: {}", path.display(), out.status, String::from_utf8_lossy(&out.stderr).trim()));
    }
    encoded.persist(path).map_err(|e| format!("{}: {e}", path.display()))?;
    Ok(())
}

pub fn read_png(path: &Path) -> Result<((u32, u32), Vec<u8>), String> {
    let f = std::fs::File::open(path).map_err(|e| format!("{}: {e}", path.display()))?;
    let mut dec = png::Decoder::new(std::io::BufReader::new(f));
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
            let mut records = samples.iter().filter(|s| s.kind == kind)
                .flat_map(|s| &s.checks).filter(|(n, _)| n == name).map(|(_, v)| v);
            let values = records.next().filter(|v| records.next().is_none() && v.len() == rows as usize);
            for row in 0..rows as usize {
                results.push((format!("{kind}[{row}].{name}"), decode_verdict(values.map(|v| v[row]))));
            }
        }
    }
    results
}

pub fn authored_checks(g: &Gpu, p: &Program, t: f32) -> Result<Vec<(String, Verdict)>, String> {
    if p.dispatches.iter().all(|m| m.checks.is_empty()) { return Ok(vec![]); }
    native::sample_motion(g, p, t).map(|samples| check_records(p, &samples))
}

pub fn quantile(xs: &[f64], q: f64) -> f64 { let mut s = xs.to_vec(); s.sort_by(f64::total_cmp); percentile_nearest_rank(&s, q) }

pub fn percentile_nearest_rank(sorted: &[f64], p: f64) -> f64 {
    assert!(!sorted.is_empty() && (0.0..=1.0).contains(&p));
    sorted[((p * sorted.len() as f64).ceil() as usize).saturating_sub(1)]
}

pub fn write(path: &Path, bytes: &[u8]) -> Result<(), Failure> {
    use std::io::Write;
    let err = |e: std::io::Error| Failure::Usage(format!("{}: {e}", path.display()));
    let dir = path.parent().filter(|p| !p.as_os_str().is_empty()).unwrap_or(Path::new("."));
    let mut file = tempfile::NamedTempFile::new_in(dir).map_err(err)?;
    file.write_all(bytes).map_err(err)?;
    file.persist(path).map_err(|e| err(e.error))?;
    Ok(())
}

pub fn live_names<'a>(prog: &'a loft_passes::Prog<'_>) -> impl Iterator<Item = &'a str> {
    prog.continuous_params().map(|(name, _)| name)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn nearest_rank_uses_the_lower_median_and_exact_p95_boundary() {
        let s = std::array::from_fn::<_, 21, _>(|i| (i + 1) as f64);
        assert_eq!((percentile_nearest_rank(&s[..20], 0.5), percentile_nearest_rank(&s[..20], 0.95), percentile_nearest_rank(&s, 0.95)), (10.0, 19.0, 20.0));
        assert_eq!((percentile_nearest_rank(&s, 0.0), percentile_nearest_rank(&s, 1.0), percentile_nearest_rank(&s[..1], 0.95)), (1.0, 21.0, 1.0));
    }
    #[test]
    fn authored_verdicts_require_a_record_and_finite_evidence() {
        for r in [None, Some([0.0, 0.0]), Some([1.0, f32::NAN]), Some([3.0, 0.0])] { assert!(matches!(decode_verdict(r), Verdict::Unknown { .. })); }
        assert!(matches!(decode_verdict(Some([2.0, 1.0])), Verdict::Missed { .. }));
        assert!(matches!(decode_verdict(Some([1.0, 1.0])), Verdict::Held { .. }));
    }
}
