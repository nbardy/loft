//! Single-session GPU capture tools: `render` (`still` / `--preview` / `--blame-nan` / `aov` strip + Clay matcap / `sheet` / `sweep`) + `clip` (H.264 MP4) + automatic exposure & alarm audit.
use crate::{
    dag::{Session, StepOutcome, StepSpec, Warnings, parse_omit_passes, parse_overrides, resolve_omit_waves},
    dump::{StreamingWavWriter, WavEncoding, WavPushError, frame_audio_slice, upload_tables_value},
    nan_blame::{self, NanBlameReport},
};
use loft_cli::percentile_nearest_rank;
use loft_passes::emit::Aov;
use serde_json::{Value, json};
use std::{
    fs,
    io::{ErrorKind, Read},
    path::{Path, PathBuf},
    process::Command,
};

pub const RENDER_USAGE: &str = "loft-tools render SCENE.loft [--out OUT.png|.webp] [--preview [OUT.webp]]
  [--size WxH] [--t S] [--samples N] [--aov AOV] [--clay] [--tables NAME=PATH.json|MAP.json]
  [--omit-pass NAME] [--skip-render] [--live K=V] [--set K=V] [--max-blown-white-pct F]
  [--blame-nan] [--json]";

pub const CLIP_USAGE: &str = "loft-tools clip SCENE.loft --out MOVIE.mp4 [--size WxH] [--frames N] [--fps F] [--start S]
  [--tables NAME=PATH.json|MAP.json] [--audio-wav PATH.wav | --audio-table NAME [--audio-rate HZ] [--audio-channels C] [--trim-leading-samples N]]
  [--omit-pass NAME] [--resume FRAMES_DIR] [--set K=V] [--live K=V]";

pub(crate) fn is_webp(path: &Path) -> bool {
    path.extension().is_some_and(|ext| ext.eq_ignore_ascii_case("webp"))
}

pub(crate) fn preview_size((w, h): (u32, u32)) -> (u32, u32) {
    const LONG_EDGE: u32 = 400;
    let (w, h) = (w.max(1), h.max(1));
    if w >= h {
        let sh = ((f64::from(h) * f64::from(LONG_EDGE) / f64::from(w)).round() as u32).max(2);
        (LONG_EDGE, sh)
    } else {
        let sw = ((f64::from(w) * f64::from(LONG_EDGE) / f64::from(h)).round() as u32).max(2);
        (sw, LONG_EDGE)
    }
}

pub(crate) fn write_still(path: &Path, size: (u32, u32), rgba: &[u8]) -> Result<(), String> {
    if !is_webp(path) {
        return loft_cli::write_png(path, size, rgba);
    }
    let dir = path.parent().filter(|p| !p.as_os_str().is_empty()).unwrap_or(Path::new("."));
    std::fs::create_dir_all(dir).map_err(|e| format!("{}: {e}", dir.display()))?;
    let source = tempfile::NamedTempFile::new().map_err(|e| e.to_string())?;
    loft_cli::write_png(source.path(), size, rgba)?;
    // Stage beside the destination so a failed encode preserves the previous plate.
    let encoded = tempfile::NamedTempFile::new_in(dir).map_err(|e| e.to_string())?;
    match Command::new("cwebp")
        .args(["-quiet", "-q", "95", "-m", "6"])
        .arg(source.path())
        .arg("-o")
        .arg(encoded.path())
        .output()
    {
        Ok(output) if output.status.success() => {}
        Ok(output) => {
            return Err(format!(
                "{}: cwebp {}: {}",
                path.display(),
                output.status,
                String::from_utf8_lossy(&output.stderr).trim()
            ));
        }
        Err(e) if e.kind() == ErrorKind::NotFound => {
            let ff = Command::new("ffmpeg")
                .args(["-y", "-nostdin", "-v", "error", "-i"])
                .arg(source.path())
                .args(["-c:v", "libwebp", "-quality", "92", "-f", "webp"])
                .arg(encoded.path())
                .output()
                .map_err(|fe| {
                    format!(
                        "{}: WebP output requires cwebp or ffmpeg on PATH: {fe}",
                        path.display()
                    )
                })?;
            if !ff.status.success() {
                return Err(format!(
                    "{}: ffmpeg libwebp {}: {}",
                    path.display(),
                    ff.status,
                    String::from_utf8_lossy(&ff.stderr).trim()
                ));
            }
        }
        Err(e) => return Err(format!("{}: cwebp: {e}", path.display())),
    }
    encoded.persist(path).map_err(|e| format!("{}: {e}", path.display()))?;
    Ok(())
}

fn parse_size(v: Option<&Value>, default: (u32, u32)) -> Result<(u32, u32), String> {
    let Some(s) = v.and_then(Value::as_str) else { return Ok(default); };
    let (w, h) = s.split_once('x').ok_or_else(|| format!("size `{s}` must be WxH"))?;
    let w = w.parse::<u32>().map_err(|_| format!("invalid width `{w}`"))?;
    let h = h.parse::<u32>().map_err(|_| format!("invalid height `{h}`"))?;
    if w == 0 || h == 0 { return Err("size must be positive".into()); }
    Ok((w, h))
}

fn exposure_stats(rgba: &[u8]) -> (f64, f64, f64, f64) {
    let audit = audit_frame(rgba, None);
    (audit.p50_luma, audit.p95_luma, audit.blown_white_pct, audit.crushed_black_pct)
}

#[derive(Clone, Debug)]
pub(crate) struct FrameAudit {
    pub p05_luma: f64,
    pub p50_luma: f64,
    pub p95_luma: f64,
    pub mean_luma: f64,
    pub dynamic_range: f64,
    pub blown_white_pct: f64,
    pub crushed_black_pct: f64,
    pub foreground_pct: Option<f64>,
    pub alarms: Vec<String>,
    pub alarm_details: Vec<Value>,
}

pub(crate) fn audit_frame(rgba: &[u8], planes: Option<&(Vec<u8>, Vec<u8>)>) -> FrameAudit {
    let chunks = rgba.as_chunks::<4>().0;
    let n = chunks.len().max(1);
    let (mut blown, mut crushed) = (0usize, 0usize);
    let mut hist = [0u32; 256];
    let mut sum_luma = 0.0f64;
    let mut max_rgb = 0u8;
    let first_rgb = chunks.first().map(|p| [p[0], p[1], p[2]]).unwrap_or([0; 3]);
    let mut constant_frame = true;

    for px in chunks {
        let (r, g, b) = (px[0], px[1], px[2]);
        if [r, g, b] != first_rgb {
            constant_frame = false;
        }
        let max_c = r.max(g).max(b);
        max_rgb = max_rgb.max(max_c);
        let luma = ((77u32 * u32::from(r) + 150u32 * u32::from(g) + 29u32 * u32::from(b)) >> 8) as usize;
        hist[luma.min(255)] += 1;
        sum_luma += luma as f64 / 255.0;
        if max_c >= 252 {
            blown += 1;
        }
        if max_c <= 3 {
            crushed += 1;
        }
    }

    let percentile = |frac: f64| -> f64 {
        let target = (n as f64 * frac) as u32;
        let mut acc = 0u32;
        for (i, &c) in hist.iter().enumerate() {
            acc += c;
            if acc >= target {
                return (i as f64 / 255.0 * 1000.0).round() / 1000.0;
            }
        }
        1.0
    };
    let p05_luma = percentile(0.05);
    let p50_luma = percentile(0.50);
    let p95_luma = percentile(0.95);
    let mean_luma = (sum_luma / n as f64 * 1000.0).round() / 1000.0;
    let dynamic_range = ((p95_luma - p05_luma).max(0.0) * 1000.0).round() / 1000.0;
    let blown_white_pct = (blown as f64 * 100.0 / n as f64 * 100.0).round() / 100.0;
    let crushed_black_pct = (crushed as f64 * 100.0 / n as f64 * 100.0).round() / 100.0;

    let foreground_pct = planes.map(|(vis_bytes, depth_bytes)| {
        let vis_chunks = vis_bytes.as_chunks::<4>().0;
        let depth_chunks = depth_bytes.as_chunks::<4>().0;
        let total = vis_chunks.len().min(depth_chunks.len()).max(1);
        let hits = vis_chunks
            .iter()
            .zip(depth_chunks)
            .filter(|(v, d)| {
                let vis_id = u32::from_le_bytes(**v);
                let depth = f32::from_le_bytes(**d);
                vis_id != u32::MAX && depth.is_finite() && depth < 0.99999
            })
            .count();
        (hits as f64 * 100.0 / total as f64 * 100.0).round() / 100.0
    });

    let mut alarms = Vec::new();
    let mut alarm_details = Vec::new();
    let mut push_alarm = |code: &str, message: String, value: Value, threshold: Value| {
        alarms.push(code.to_owned());
        alarm_details.push(json!({
            "code": code,
            "message": message,
            "value": value,
            "threshold": threshold,
        }));
    };

    let pure_black = max_rgb <= 3 || (p95_luma <= 0.012 && crushed_black_pct >= 99.5);
    if pure_black {
        push_alarm(
            "pure_black",
            format!("frame is pure black (max_rgb={max_rgb}, crushed_black_pct={crushed_black_pct:.2}%)"),
            json!(crushed_black_pct),
            json!(99.5),
        );
    }

    let empty_frame = match foreground_pct {
        Some(fg) => fg <= 0.0,
        None => constant_frame,
    };
    if empty_frame {
        push_alarm(
            "empty_frame",
            if foreground_pct.is_some() {
                "zero foreground geometry hits in visibility plane".into()
            } else {
                format!("constant uniform frame rgb={first_rgb:?} with zero spatial variation")
            },
            json!(foreground_pct.unwrap_or(0.0)),
            json!(0.0),
        );
    }

    if blown_white_pct >= 15.0 || (p95_luma >= 0.99 && blown_white_pct >= 5.0) {
        push_alarm(
            "blown_out",
            format!("highlights clipped (blown_white_pct={blown_white_pct:.2}%, p95_luma={p95_luma:.3})"),
            json!(blown_white_pct),
            json!(15.0),
        );
    }

    if !pure_black && crushed_black_pct >= 50.0 {
        push_alarm(
            "crushed_shadows",
            format!("shadows heavily crushed (crushed_black_pct={crushed_black_pct:.2}%)"),
            json!(crushed_black_pct),
            json!(50.0),
        );
    }

    if !pure_black && !empty_frame && dynamic_range < 0.08 {
        push_alarm(
            "flat_contrast",
            format!("very low dynamic range (p95-p05={dynamic_range:.3} < 0.08)"),
            json!(dynamic_range),
            json!(0.08),
        );
    }

    FrameAudit {
        p05_luma,
        p50_luma,
        p95_luma,
        mean_luma,
        dynamic_range,
        blown_white_pct,
        crushed_black_pct,
        foreground_pct,
        alarms,
        alarm_details,
    }
}

/// Synthesizes a high-contrast ink-on-parchment concept-art Silhouette check directly from the Normal AOV.
/// Returns `(rgba, fill_pct)` where `fill_pct` is the percentage of foreground pixels.
fn silhouette_from_normal(normal_rgba: &[u8]) -> (Vec<u8>, f64) {
    let mut out = vec![0u8; normal_rgba.len()];
    let mut fg = 0usize;
    let total = (normal_rgba.len() / 4).max(1);
    for (src, dst) in normal_rgba.as_chunks::<4>().0.iter().zip(out.as_chunks_mut::<4>().0.iter_mut()) {
        if src[0] == 0 && src[1] == 0 && src[2] == 0 {
            dst.copy_from_slice(&[230, 223, 211, 255]); // warm drafting parchment
        } else {
            fg += 1;
            dst.copy_from_slice(&[12, 14, 20, 255]); // solid ink silhouette
        }
    }
    let fill_pct = (fg as f64 * 100.0 / total as f64 * 100.0).round() / 100.0;
    (out, fill_pct)
}

/// The perspective depth plane and normal AOV must come from the same submission.
#[cfg(test)]
fn clay_from_normal_depth(normal_rgba: &[u8], depth_bytes: &[u8], size: (u32, u32), fov: f32) -> Vec<u8> {
    clay_from_normal_depth_cam(normal_rgba, depth_bytes, size, fov, None)
}

fn clay_from_normal_depth_cam(
    normal_rgba: &[u8],
    depth_bytes: &[u8],
    (w, h): (u32, u32),
    fov: f32,
    camera: Option<(loft_passes::program::Orbit, f32)>,
) -> Vec<u8> {
    let pixels = normal_rgba.as_chunks::<4>().0;
    let depth: Vec<_> = pixels.iter().zip(depth_bytes.as_chunks::<4>().0).map(|(n, d)| {
        let d = f32::from_le_bytes(*d);
        if d.is_finite() && d < 0.99999 && n[..3] != [0; 3] {
            20.0 / (400.0 - d * 399.95)
        } else { f32::INFINITY }
    }).collect();
    let dot = |a: [f32; 3], b: [f32; 3]| a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
    let cross = |a: [f32; 3], b: [f32; 3]| [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
    let unit = |a: [f32; 3]| a.map(|v| v / dot(a, a).sqrt().max(1e-8));
    let (cam_r, cam_u, cam_b) = if let Some((cam, t)) = camera {
        let eye = cam.eye(t);
        let fwd = unit([cam.at[0] - eye[0], cam.at[1] - eye[1], cam.at[2] - eye[2]]);
        let up_ref = if fwd[1].abs() > 0.98 { [0.0, 0.0, 1.0] } else { [0.0, 1.0, 0.0] };
        let r = unit(cross(fwd, up_ref));
        let u = cross(r, fwd);
        (r, u, [-fwd[0], -fwd[1], -fwd[2]])
    } else {
        ([1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0])
    };
    let key = unit([0.48, 0.74, 0.48]);
    let fill = unit([-0.68, 0.30, 0.67]);
    let half = unit([key[0], key[1], key[2] + 1.0]);
    let pixel_angle = 2.0 * (0.5 * fov.max(0.1)).tan() / h as f32;
    // There are only eight jitter phases. Share the direction vectors across pixels.
    let directions: [[_; 8]; 8] = std::array::from_fn(|phase| std::array::from_fn(|i|
        ((8 * i + phase) as f32 * std::f32::consts::TAU / 64.0).sin_cos()));
    let sample_z = |sx: i32, sy: i32| -> f32 {
        if (0..w as i32).contains(&sx) && (0..h as i32).contains(&sy) {
            depth[sy as usize * w as usize + sx as usize]
        } else { f32::INFINITY }
    };
    let mut out = Vec::with_capacity(normal_rgba.len());
    for (i, (&z, normal)) in depth.iter().zip(pixels).enumerate() {
        let x = (i % w as usize) as i32;
        let y = (i / w as usize) as i32;
        if !z.is_finite() {
            let u = (x as f32 + 0.5) * 2.0 / w as f32 - 1.0;
            let v = (y as f32 + 0.5) * 2.0 / h as f32 - 1.0;
            let weight = (1.0 - 0.5 * (u * u + v * v)).clamp(0.0, 1.0);
            out.extend([20.0 + 18.0 * weight, 24.0 + 20.0 * weight, 32.0 + 24.0 * weight].map(|v| v.round() as u8));
        } else {
            let px_m = (z * pixel_angle).max(1e-5);
            let radius = (z * 0.055).clamp(0.012, 0.35);
            let rad_px = (radius / px_m).clamp(3.0, 22.0);
            // TVD minmod depth slope prevents false self-occlusion on tilted planes while keeping V-crevices crisp.
            let minmod_slope = |zl: f32, zr: f32| -> f32 {
                match (zl.is_finite(), zr.is_finite()) {
                    (true, true) => {
                        let dl = z - zl;
                        let dr = zr - z;
                        if dl * dr > 0.0 {
                            if dl.abs() < dr.abs() { dl } else { dr }
                        } else { 0.0 }
                    }
                    (true, false) => z - zl,
                    (false, true) => zr - z,
                    (false, false) => 0.0,
                }
            };
            let max_slope = 4.0 * px_m;
            let dz_dx = minmod_slope(sample_z(x - 1, y), sample_z(x + 1, y)).clamp(-max_slope, max_slope);
            let dz_dy = minmod_slope(sample_z(x, y - 1), sample_z(x, y + 1)).clamp(-max_slope, max_slope);
            let mut occ = 0.0;
            for &(dy, dx) in &directions[((x * 7 + y * 13) & 7) as usize] {
                let mut horizon = 0.0f32;
                for frac in [0.22, 0.55, 1.0] {
                    let step = rad_px * frac;
                    let sx = (x as f32 + dx * step).round() as i32;
                    let sy = (y as f32 + dy * step).round() as i32;
                    if (sx == x && sy == y) || !(0..w as i32).contains(&sx) || !(0..h as i32).contains(&sy) { continue; }
                    let dz = z - depth[sy as usize * w as usize + sx as usize];
                    if dz <= 0.0 || dz > 1.35 * radius { continue; }
                    let falloff = ((radius * 1.35 - dz) / (radius * 0.75)).clamp(0.0, 1.0);
                    let (ox, oy) = ((sx - x) as f32, (sy - y) as f32);
                    let xy = ox.hypot(oy) * px_m;
                    let tan_dz = -(dz_dx * ox + dz_dy * oy);
                    let sin_t = (tan_dz / (xy * xy + tan_dz * tan_dz).sqrt().max(1e-5)).clamp(0.0, 0.94);
                    let sin_s = dz / (xy * xy + dz * dz).sqrt().max(1e-5);
                    let excess = ((sin_s - (sin_t + 0.05)) / (1.0 - sin_t).max(0.25)).clamp(0.0, 1.0);
                    horizon = horizon.max(excess * falloff * falloff);
                }
                occ += horizon;
            }
            let ao = (1.0 - 1.15 * occ / 8.0).clamp(0.12, 1.0);
            let nw = unit(std::array::from_fn(|c| f32::from(normal[c]) / 127.5 - 1.0));
            let n = unit([dot(nw, cam_r), dot(nw, cam_u), dot(nw, cam_b)]);
            let diffuse = ((dot(n, key) + 0.10) / 1.10).clamp(0.0, 1.0) * (0.22 + 0.78 * ao);
            let sky = dot(n, fill).max(0.0) * ao;
            let ground = (-nw[1]).max(0.0) * ao;
            let spec = (0.14 * dot(n, half).max(0.0).powi(36) + 0.09 * (1.0 - n[2].abs()).max(0.0).powi(3)) * ao;
            for c in 0..3 {
                let light = 0.06 * ao + diffuse * [1.15, 1.06, 0.96][c] + sky * [0.18, 0.23, 0.32][c] + ground * [0.16, 0.11, 0.08][c];
                let l = [0.28, 0.255, 0.23][c] * light + spec;
                let aces = l * (2.51 * l + 0.03) / (l * (2.43 * l + 0.59) + 0.14);
                out.push((255.0 * aces.clamp(0.0, 1.0).powf(1.0 / 2.2)).round() as u8);
            }
        }
        out.push(255);
    }
    out
}

fn rec709(px: &[u8]) -> f64 {
    0.2126*f64::from(px[0])+0.7152*f64::from(px[1])+0.0722*f64::from(px[2])
}

fn focal_contrast(pixels: &[u8], (w,h): (u32,u32)) -> Value {
    let mut focal = Vec::new();
    let mut background = Vec::new();
    for (i, pixel) in pixels.as_chunks::<4>().0.iter().enumerate() {
        let u = ((i%w as usize) as f64+0.5)/f64::from(w);
        let v = ((i/w as usize) as f64+0.5)/f64::from(h);
        if (0.275..=0.725).contains(&u) && (0.275..=0.725).contains(&v) { focal.push(rec709(pixel)/255.0); }
        if !(0.15..=0.85).contains(&u) || !(0.15..=0.85).contains(&v) { background.push(rec709(pixel)/255.0); }
    }
    focal.sort_unstable_by(f64::total_cmp);
    background.sort_unstable_by(f64::total_cmp);
    let percentile = |v: &[f64], p: f64| v.get(((v.len() as f64*p).ceil() as usize).saturating_sub(1)).copied();
    let round = |x: f64| (1000.0*x).round()/1000.0;
    let lo = percentile(&focal,0.10);
    let mid = percentile(&focal,0.50);
    let hi = percentile(&focal,0.95);
    let bg = percentile(&background,0.50);
    json!({"focal_p10_luma":lo.map(round),"focal_p50_luma":mid.map(round),"focal_p95_luma":hi.map(round),
           "bg_p50_luma":bg.map(round),"focal_range":hi.zip(lo).map(|(a,b)|round(a-b)),
           "figure_ground_delta":mid.zip(bg).map(|(a,b)|round((a-b).abs()))})
}

fn gray_thumbnail(canvas: &[u8], (w,h): (u32,u32), (tw,th): (u32,u32)) -> Vec<u8> {
    let mut out = Vec::with_capacity(tw as usize*th as usize*4);
    let dx = f64::from(w)/f64::from(tw);
    let dy = f64::from(h)/f64::from(th);
    for y in 0..th {
        let (top,bottom) = (f64::from(y)*dy, f64::from(y+1)*dy);
        for x in 0..tw {
            let (left,right) = (f64::from(x)*dx, f64::from(x+1)*dx);
            let mut sum = 0.0;
            for sy in top.floor() as u32..(bottom.ceil() as u32).min(h) {
                let height = bottom.min(f64::from(sy+1))-top.max(f64::from(sy));
                for sx in left.floor() as u32..(right.ceil() as u32).min(w) {
                    let width = right.min(f64::from(sx+1))-left.max(f64::from(sx));
                    let i = (sy as usize*w as usize+sx as usize)*4;
                    sum += width*height*rec709(&canvas[i..i+4]);
                }
            }
            let gray = (sum/(dx*dy)).round() as u8;
            out.extend([gray,gray,gray,255]);
        }
    }
    out
}

fn plate_views(args: &Value, period: f32) -> Result<Vec<Value>,String> {
    let period = if period > 1e-4 { f64::from(period) } else { 12.0 };
    let mut times = [0.0,period*0.125,period*0.25];
    if let Some(v) = args.get("times") {
        let values = v.as_array().filter(|v| v.len()==3).ok_or("times must contain front, hero, and profile seconds")?;
        for (t,v) in times.iter_mut().zip(values) { *t = v.as_f64().ok_or("times must be numbers")?; }
    } else if let Some(v) = args.get("hero_t") { times[1] = v.as_f64().ok_or("hero_t must be seconds")?; }
    Ok(["FRONT","HERO 3/4","PROFILE 90","RESIN CLAY"].into_iter().zip([times[0],times[1],times[2],times[1]])
       .enumerate().map(|(i,(label,t))| json!({"label":label,"t":t,"clay":i==3})).collect())
}

fn blit_tile(canvas: &mut [u8], cw: u32, tile: &[u8], tw: u32, th: u32, ox: u32, oy: u32) {
    let row_bytes = (tw * 4) as usize;
    for y in 0..th {
        let src = (y * tw * 4) as usize;
        let dst = (((oy + y) * cw + ox) * 4) as usize;
        canvas[dst..dst + row_bytes].copy_from_slice(&tile[src..src + row_bytes]);
    }
}

fn parse_crop(value: &Value) -> Result<[f64; 4], String> {
    let err = "crop must be [u0, v0, u1, v1] with increasing coordinates in [0, 1]";
    let Some([u0, v0, u1, v1]) = value.as_array().map(Vec::as_slice) else {
        return Err(err.into());
    };
    let (u0, v0, u1, v1) = (
        u0.as_f64().ok_or(err)?, v0.as_f64().ok_or(err)?,
        u1.as_f64().ok_or(err)?, v1.as_f64().ok_or(err)?,
    );
    if !(0.0 <= u0 && u0 < u1 && u1 <= 1.0 && 0.0 <= v0 && v0 < v1 && v1 <= 1.0) {
        return Err(err.into());
    }
    Ok([u0, v0, u1, v1])
}

fn crop_render_size(dst: (u32, u32), [u0, v0, u1, v1]: [f64; 4]) -> (u32, u32) {
    let scale = |len: u32, span: f64| -> u32 {
        let raw = (f64::from(len) / span.max(1e-3)).ceil() as u32;
        (raw.clamp(len, 1536).div_ceil(16) * 16).min(1536)
    };
    (scale(dst.0, u1 - u0), scale(dst.1, v1 - v0))
}

fn crop_tile(tile: &[u8], src_size: (u32, u32), dst_size: (u32, u32), [u0, v0, u1, v1]: [f64; 4]) -> Vec<u8> {
    let src = tile.as_chunks::<4>().0;
    let (sw, sh) = (src_size.0 as usize, src_size.1 as usize);
    let (dw, dh) = (dst_size.0 as usize, dst_size.1 as usize);
    let axis = |src_len: usize, dst_len: usize, lo: f64, hi: f64| {
        (0..dst_len).map(|i| {
            // UVs mark pixel edges, so map destination pixel center to source pixel center.
            let u = lo + ((i as f64 + 0.5) / dst_len as f64) * (hi - lo);
            let p = (u * src_len as f64 - 0.5).clamp(0.0, (src_len - 1) as f64);
            let a = p.floor() as usize;
            (a, (a + 1).min(src_len - 1), p.fract())
        }).collect::<Vec<_>>()
    };
    let xs = axis(sw, dw, u0, u1);
    let ys = axis(sh, dh, v0, v1);
    let mut cropped = Vec::with_capacity(dw * dh * 4);
    for (y0, y1, fy) in ys {
        for &(x0, x1, fx) in &xs {
            let (tl, tr, bl, br) = (src[y0 * sw + x0], src[y0 * sw + x1], src[y1 * sw + x0], src[y1 * sw + x1]);
            for c in 0..4 {
                let top = f64::from(tl[c]) * (1.0 - fx) + f64::from(tr[c]) * fx;
                let bottom = f64::from(bl[c]) * (1.0 - fx) + f64::from(br[c]) * fx;
                cropped.push((top * (1.0 - fy) + bottom * fy).round() as u8);
            }
        }
    }
    cropped
}

/// Minimal 5x7 uppercase ASCII bitmap font for optional `"burn_labels": true` tile badges.
fn glyph_5x7(ch: char) -> [u8; 7] {
    match ch.to_ascii_uppercase() {
        'A' => [0x0E, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11],
        'B' => [0x1E, 0x11, 0x11, 0x1E, 0x11, 0x11, 0x1E],
        'C' => [0x0E, 0x11, 0x10, 0x10, 0x10, 0x11, 0x0E],
        'D' => [0x1C, 0x12, 0x11, 0x11, 0x11, 0x12, 0x1C],
        'E' => [0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x1F],
        'F' => [0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x10],
        'G' => [0x0E, 0x11, 0x10, 0x17, 0x11, 0x11, 0x0F],
        'H' => [0x11, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11],
        'I' => [0x0E, 0x04, 0x04, 0x04, 0x04, 0x04, 0x0E],
        'J' => [0x07, 0x02, 0x02, 0x02, 0x12, 0x12, 0x0C],
        'K' => [0x11, 0x12, 0x14, 0x18, 0x14, 0x12, 0x11],
        'L' => [0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x1F],
        'M' => [0x11, 0x1B, 0x15, 0x15, 0x11, 0x11, 0x11],
        'N' => [0x11, 0x19, 0x15, 0x13, 0x11, 0x11, 0x11],
        'O' => [0x0E, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E],
        'P' => [0x1E, 0x11, 0x11, 0x1E, 0x10, 0x10, 0x10],
        'Q' => [0x0E, 0x11, 0x11, 0x11, 0x15, 0x12, 0x0D],
        'R' => [0x1E, 0x11, 0x11, 0x1E, 0x14, 0x12, 0x11],
        'S' => [0x0F, 0x10, 0x10, 0x0E, 0x01, 0x01, 0x1E],
        'T' => [0x1F, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04],
        'U' => [0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E],
        'V' => [0x11, 0x11, 0x11, 0x11, 0x11, 0x0A, 0x04],
        'W' => [0x11, 0x11, 0x11, 0x15, 0x15, 0x1B, 0x11],
        'X' => [0x11, 0x11, 0x0A, 0x04, 0x0A, 0x11, 0x11],
        'Y' => [0x11, 0x11, 0x0A, 0x04, 0x04, 0x04, 0x04],
        'Z' => [0x1F, 0x01, 0x02, 0x04, 0x08, 0x10, 0x1F],
        '0' => [0x0E, 0x11, 0x13, 0x15, 0x19, 0x11, 0x0E],
        '1' => [0x04, 0x0C, 0x04, 0x04, 0x04, 0x04, 0x0E],
        '2' => [0x0E, 0x11, 0x01, 0x06, 0x08, 0x10, 0x1F],
        '3' => [0x1E, 0x01, 0x01, 0x0E, 0x01, 0x01, 0x1E],
        '4' => [0x02, 0x06, 0x0A, 0x12, 0x1F, 0x02, 0x02],
        '5' => [0x1F, 0x10, 0x1E, 0x01, 0x01, 0x11, 0x0E],
        '6' => [0x06, 0x08, 0x10, 0x1E, 0x11, 0x11, 0x0E],
        '7' => [0x1F, 0x01, 0x02, 0x04, 0x08, 0x08, 0x08],
        '8' => [0x0E, 0x11, 0x11, 0x0E, 0x11, 0x11, 0x0E],
        '9' => [0x0E, 0x11, 0x11, 0x0F, 0x01, 0x02, 0x0C],
        '.' => [0x00, 0x00, 0x00, 0x00, 0x00, 0x0C, 0x0C],
        ',' => [0x00, 0x00, 0x00, 0x00, 0x0C, 0x04, 0x08],
        ':' => [0x00, 0x0C, 0x0C, 0x00, 0x0C, 0x0C, 0x00],
        '-' => [0x00, 0x00, 0x00, 0x1F, 0x00, 0x00, 0x00],
        '_' => [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x1F],
        '+' => [0x00, 0x04, 0x04, 0x1F, 0x04, 0x04, 0x00],
        '=' => [0x00, 0x00, 0x1F, 0x00, 0x1F, 0x00, 0x00],
        '/' => [0x01, 0x02, 0x02, 0x04, 0x08, 0x08, 0x10],
        '(' => [0x02, 0x04, 0x08, 0x08, 0x08, 0x04, 0x02],
        ')' => [0x08, 0x04, 0x02, 0x02, 0x02, 0x04, 0x08],
        '#' => [0x0A, 0x1F, 0x0A, 0x0A, 0x1F, 0x0A, 0x00],
        _ => [0x00; 7],
    }
}

fn draw_label_badge(canvas: &mut [u8], cw: u32, ch: u32, ox: u32, oy: u32, tw: u32, text: &str) {
    let scale = if tw >= 480 { 2u32 } else { 1u32 };
    let chars: Vec<char> = text.chars().take(36).collect();
    if chars.is_empty() { return; }
    let pad_x = 5 * scale;
    let pad_y = 4 * scale;
    let bw = (chars.len() as u32 * 6 * scale + pad_x * 2).min(tw.saturating_sub(8));
    let bh = 7 * scale + pad_y * 2;
    let bx0 = ox + 6;
    let by0 = oy + 6;
    for y in by0..(by0 + bh).min(ch) {
        for x in bx0..(bx0 + bw).min(cw) {
            let i = ((y * cw + x) * 4) as usize;
            canvas[i] = ((u32::from(canvas[i]) * 2 + 12 * 8) / 10) as u8;
            canvas[i + 1] = ((u32::from(canvas[i + 1]) * 2 + 16 * 8) / 10) as u8;
            canvas[i + 2] = ((u32::from(canvas[i + 2]) * 2 + 24 * 8) / 10) as u8;
            canvas[i + 3] = 255;
        }
    }
    for (ci, c) in chars.iter().enumerate() {
        let g = glyph_5x7(*c);
        let gx0 = bx0 + pad_x + ci as u32 * 6 * scale;
        if gx0 + 5 * scale >= bx0 + bw { break; }
        for (row, &bits) in g.iter().enumerate() {
            for col in 0..5u32 {
                if (bits & (1 << (4 - col))) != 0 {
                    for sy in 0..scale {
                        for sx in 0..scale {
                            let x = gx0 + col * scale + sx;
                            let y = by0 + pad_y + row as u32 * scale + sy;
                            if x < cw && y < ch {
                                let i = ((y * cw + x) * 4) as usize;
                                canvas[i] = 245;
                                canvas[i + 1] = 248;
                                canvas[i + 2] = 255;
                                canvas[i + 3] = 255;
                            }
                        }
                    }
                }
            }
        }
    }
}

fn parse_live(v: Option<&Value>) -> Vec<(String, f32)> {
    let mut out = Vec::new();
    if let Some(obj) = v.and_then(Value::as_object) {
        for (k, val) in obj {
            if let Some(n) = val.as_f64() {
                out.push((k.clone(), n as f32));
            }
        }
    }
    out.sort_by(|a, b| a.0.cmp(&b.0));
    out
}

fn merge_live(base: &[(String, f32)], extra: &[(String, f32)]) -> Vec<(String, f32)> {
    let mut out = base.to_vec();
    for (k, v) in extra {
        out.retain(|(ek, _)| ek != k);
        out.push((k.clone(), *v));
    }
    out.sort_by(|a, b| a.0.cmp(&b.0));
    out
}

pub(crate) fn push_table_word(dst: &mut Vec<u8>, v: &Value) -> Result<(), String> {
    if let Some(f) = v.as_f64() {
        dst.extend_from_slice(&(f as f32).to_le_bytes());
        return Ok(());
    }
    if let Some(obj) = v.as_object() {
        if let Some(u) = obj.get("u32").and_then(Value::as_u64) {
            let n = u32::try_from(u).map_err(|_| format!("u32 out of range: {u}"))?;
            dst.extend_from_slice(&n.to_le_bytes());
            return Ok(());
        }
        if let Some(i) = obj.get("i32").and_then(Value::as_i64) {
            let n = i32::try_from(i).map_err(|_| format!("i32 out of range: {i}"))?;
            dst.extend_from_slice(&n.to_le_bytes());
            return Ok(());
        }
    }
    Err(format!("unsupported table word `{v}` (expected number, {{\"u32\": n}}, or {{\"i32\": n}})"))
}

pub(crate) fn pack_table_rows(v: &Value) -> Result<Vec<u8>, String> {
    let arr = v.as_array().ok_or("table rows must be an array")?;
    let mut bytes = Vec::new();
    for item in arr {
        if let Some(row) = item.as_array() {
            for w in row { push_table_word(&mut bytes, w)?; }
        } else {
            push_table_word(&mut bytes, item)?;
        }
    }
    Ok(bytes)
}

pub(crate) fn replace_table_bytes(
    session: &mut Session,
    scene: &Path,
    table: &str,
    mut bytes: Vec<u8>,
) -> Result<(usize, usize), String> {
    let entry = session.compile(scene, &[], Aov::Beauty)?;
    let compute = &entry.program.compute;
    let decl = compute.tables.get(table).and_then(|id| compute.bundle.tables.get(id.0 as usize))
        .filter(|decl| decl.stride_bytes > 0 && decl.capacity > 0)
        .ok_or_else(|| format!("table `{table}` has no fixed row capacity"))?;
    let stride = decl.stride_bytes as usize;
    let capacity = stride.checked_mul(decl.capacity as usize).ok_or("table byte capacity overflow")?;
    if bytes.len() > capacity || !bytes.len().is_multiple_of(stride) {
        return Err(format!("table `{table}` replacement requires whole {stride}-byte rows, up to {} rows", decl.capacity));
    }
    // Zero-pad the remaining tail so neither sculpt ops nor full-scan tables (like VolHairLocks) leak stale rows.
    bytes.resize(capacity, 0);
    let n_bytes = bytes.len();
    let instances = session.write_table_all(scene, table, 0, &bytes)?;
    Ok((n_bytes, instances))
}

fn apply_tile_tables(session: &mut Session, scene: &Path, tables_val: Option<&Value>) -> Result<(), String> {
    if let Some(obj) = tables_val.and_then(Value::as_object) {
        for (name, val) in obj {
            let bytes = pack_table_rows(val)?;
            let entry = session.compile(scene, &[], Aov::Beauty)?;
            let has_fixed_cap = entry.program.compute.tables.get(name.as_str())
                .and_then(|id| entry.program.compute.bundle.tables.get(id.0 as usize))
                .is_some_and(|d| d.stride_bytes > 0 && d.capacity > 0);
            if has_fixed_cap {
                replace_table_bytes(session, scene, name, bytes)?;
            } else {
                session.write_table_all(scene, name, 0, &bytes)?;
            }
        }
    }
    Ok(())
}

fn load_view(
    session: &mut Session,
    scene: &Path,
    overrides: &[(String, f64)],
    aov: Aov,
    size: (u32, u32),
    live: &[(String, f32)],
    warnings: &mut Warnings,
) -> Result<std::sync::Arc<loft_native::Loaded>, String> {
    let entry = session.compile(scene, overrides, aov)?;
    warnings.check_bound(entry.global_l_max);
    let words = warnings.live_words(&entry, live)?;
    let (_, loaded) = session.load(scene, overrides, aov, size)?;
    for (word, value) in words { loaded.set_param_word(word, value)?; }
    Ok(loaded)
}

type CaptureTiming = Option<(f64, Vec<f64>)>;

fn capture_samples(
    session: &mut Session,
    loaded: &loft_native::Loaded,
    t: f32,
    samples: u32,
    omit_waves: &[u16],
) -> Result<(Vec<u8>, CaptureTiming), String> {
    let gpu = session.gpu()?;
    let commands = if omit_waves.is_empty() {
        loaded.try_frame_samples(gpu, t, samples)?
    } else {
        loaded.try_frame_omitting(gpu, t, samples, omit_waves)?
    };
    let timing = if commands > 0 { loaded.gpu_ms(gpu)? } else { None };
    Ok((loaded.pixels(gpu)?, timing))
}

fn capture(
    session: &mut Session,
    loaded: &loft_native::Loaded,
    t: f32,
    omit_waves: &[u16],
) -> Result<(Vec<u8>, CaptureTiming), String> {
    capture_samples(session, loaded, t, 1, omit_waves)
}

struct RenderBlameCtx<'a> {
    overrides: &'a [(String, f64)],
    live: &'a [(String, f32)],
    tables: Option<&'a Value>,
    aov: Aov,
    size: (u32, u32),
    t: f32,
    samples: u32,
    pass_waves: &'a [(String, u16, bool)],
    base_omit_waves: &'a [u16],
    scan_specs: &'a [nan_blame::TableScanSpec],
}

fn blame_render_nan(
    session: &mut Session,
    scene: &Path,
    ctx: &RenderBlameCtx<'_>,
) -> Result<Option<NanBlameReport>, String> {
    let out_dir = session.out_dir.clone();
    nan_blame::bisect_wave_for_nan(ctx.pass_waves, ctx.base_omit_waves, 0, |_tick, omit| {
        let entry = session.compile(scene, ctx.overrides, ctx.aov)?;
        let mut quiet = Warnings::default();
        let words = quiet.live_words(&entry, ctx.live)?;
        let gpu = session.gpu()?;
        let fresh = loft_native::Loaded::with_aov(gpu, &entry.program, ctx.size, None, ctx.aov)?;
        for (word, value) in words {
            fresh.set_param_word(word, value)?;
        }
        if let Some(tables_val) = ctx.tables {
            upload_tables_value(&fresh, &entry.program, tables_val, |p| {
                let pb = PathBuf::from(p);
                if pb.is_absolute() || pb.exists() { pb } else { out_dir.join(pb) }
            })?;
        }
        if omit.is_empty() {
            fresh.try_frame_samples(gpu, ctx.t, ctx.samples)?;
        } else {
            fresh.try_frame_omitting(gpu, ctx.t, ctx.samples, omit)?;
        }
        Ok(nan_blame::scan_loaded_tables(gpu, &fresh, ctx.scan_specs, None)
            .into_iter()
            .next())
    })
}

fn with_timing(mut metrics: Value, timing: CaptureTiming) -> Value {
    metrics["gpu_ms"] = json!(timing.as_ref().map(|(ms, _)| *ms));
    if let Some((_, passes)) = timing.filter(|(_, passes)| !passes.is_empty()) {
        let rounded: Vec<_> = passes.into_iter().map(|ms| (ms * 100.0).round() / 100.0).collect();
        metrics["pass_ms"] = json!(rounded);
    }
    metrics
}

pub fn run_render(session: &mut Session, scene: &Path, step: &StepSpec) -> Result<StepOutcome, String> {
    let out_rel = step.args.get("out").and_then(Value::as_str).map(str::to_owned)
        .unwrap_or_else(|| format!("{}.png", step.id));
    let out_path = session.resolve_out(&out_rel);
    let overrides = step.args.get("set").map(parse_overrides).unwrap_or_default();
    let live_base = parse_live(step.args.get("live"));
    let t = step.args.get("t").and_then(Value::as_f64).unwrap_or(0.0) as f32;
    let max_blown = step.args.get("max_blown_white_pct").and_then(Value::as_f64);
    let skip_render_base = step.args.get("skip_render").and_then(Value::as_bool).unwrap_or(false);
    let omit_base = parse_omit_passes(step.args.get("omit_pass"))?;

    let mut warnings = Warnings::default();
    let plate = step.args.get("preset").and_then(Value::as_str) == Some("aaa_plate");
    let preset_views = if plate {
        let entry = session.compile(scene, &overrides, Aov::Beauty)?;
        Some(plate_views(&step.args, entry.program.camera.period)?)
    } else { None };
    let burn_labels = step.args.get("burn_labels").and_then(Value::as_bool).unwrap_or(plate);
    let mut render_one = |session: &mut Session, overrides: &[(String, f64)], aov, size, t, live: &[(String, f32)], tables, clay: bool, omit_passes: &[String], skip_render: bool| {
        let loaded = load_view(session, scene, overrides, aov, size, live, &mut warnings)?;
        apply_tile_tables(session, scene, tables)?;
        let omit_waves = resolve_omit_waves(loaded.pass_waves(), skip_render, omit_passes)?;
        let (px, ms) = capture(session, &loaded, t, &omit_waves)?;
        if clay {
            let cam = session.compile(scene, overrides, aov)?.program.camera;
            let (_, depth) = loaded.picture_planes(session.gpu()?)?;
            Ok::<_, String>((clay_from_normal_depth_cam(&px, &depth, size, cam.fov, Some((cam, t))), ms, Some(px)))
        } else { Ok((px, ms, None)) }
    };

    // Mode 1: AOV strip (`args.aov`: ["clay", "normal", "albedo", "beauty"])
    if !plate && let Some(channels) = step.args.get("aov").and_then(Value::as_array) {
        let size = parse_size(step.args.get("size"), (640, 360))?;
        let cols = channels.len() as u32;
        if cols == 0 { return Err("aov channel list must be non-empty".into()); }
        let cw = size.0 * cols;
        let mut canvas = vec![0u8; (cw * size.1 * 4) as usize];
        let mut ch_stats = Vec::new();
        let mut beauty_blown = 0.0f64;
        for (i, ch) in channels.iter().enumerate() {
            let name = ch.as_str().ok_or("aov channel name must be string")?;
            let (px, ms, fill_pct) = if name == "clay" {
                let (px, ms, _) = render_one(session, &overrides, Aov::Normal, size, t, &live_base, None, true, &omit_base, skip_render_base)?;
                (px, ms, None)
            } else if name == "silhouette" {
                let (n_px, ms, _) = render_one(session, &overrides, Aov::Normal, size, t, &live_base, None, false, &omit_base, skip_render_base)?;
                let (sil, fill) = silhouette_from_normal(&n_px);
                (sil, ms, Some(fill))
            } else {
                let aov: Aov = name.parse().map_err(|e: &str| e.to_owned())?;
                let (px, ms, _) = render_one(session, &overrides, aov, size, t, &live_base, None, false, &omit_base, skip_render_base)?;
                (px, ms, None)
            };
            let (p50, p95, blown, crushed) = exposure_stats(&px);
            if name == "beauty" { beauty_blown = blown; }
            ch_stats.push(with_timing(json!({ "channel": name, "p50_luma": p50, "p95_luma": p95, "blown_white_pct": blown, "crushed_black_pct": crushed, "silhouette_fill_pct": fill_pct }), ms));
            blit_tile(&mut canvas, cw, &px, size.0, size.1, i as u32 * size.0, 0);
        }
        write_still(&out_path, (cw, size.1), &canvas)?;
        let fail = max_blown.is_some_and(|cap| beauty_blown > cap);
        return Ok(StepOutcome {
            id: step.id.clone(), tool: step.tool.clone(),
            status: if fail { "fail" } else { "ok" }.into(), elapsed_ms: 0.0,
            artifacts: vec![out_path.display().to_string()],
            metrics: json!({ "warnings": warnings, "mode": "aov", "size": [cw, size.1], "channels": ch_stats }),
            message: fail.then(|| format!("beauty blown_white_pct {beauty_blown:.2}% > max {max_blown:?}%")),
        });
    }

    // Mode 2: Parameter sweep contact sheet (`args.sweep`: { "param_a": [...], "param_b": [...] })
    if !plate && let Some(sweep_obj) = step.args.get("sweep").and_then(Value::as_object) {
        let size = parse_size(step.args.get("size"), (480, 270))?;
        let mut axes: Vec<(String, Vec<f32>)> = Vec::new();
        for (k, v) in sweep_obj {
            let vals: Vec<f32> = v.as_array().ok_or_else(|| format!("sweep `{k}` must be an array"))?
                .iter().filter_map(|x| x.as_f64().map(|n| n as f32)).collect();
            if vals.is_empty() { return Err(format!("sweep `{k}` array is empty")); }
            axes.push((k.clone(), vals));
        }
        if axes.is_empty() || axes.len() > 2 {
            return Err("sweep expects 1 or 2 parameter axes".into());
        }
        let cols = axes[0].1.len() as u32;
        let rows = if axes.len() == 2 { axes[1].1.len() as u32 } else { 1 };
        let (cw, ch) = (size.0 * cols, size.1 * rows);
        let mut canvas = vec![0u8; (cw * ch * 4) as usize];
        let mut cells = Vec::new();
        for r in 0..rows {
            for c in 0..cols {
                let mut values = vec![(axes[0].0.clone(), axes[0].1[c as usize])];
                if axes.len() == 2 { values.push((axes[1].0.clone(), axes[1].1[r as usize])); }
                let live = merge_live(&live_base, &values);
                let (px, ms, _) = render_one(session, &overrides, Aov::Beauty, size, t, &live, None, false, &omit_base, skip_render_base)?;
                let (p50, p95, blown, crushed) = exposure_stats(&px);
                cells.push(with_timing(json!({ "row": r, "col": c, "params": live, "p50_luma": p50, "p95_luma": p95, "blown_white_pct": blown, "crushed_black_pct": crushed }), ms));
                let (ox, oy) = (c * size.0, r * size.1);
                blit_tile(&mut canvas, cw, &px, size.0, size.1, ox, oy);
                if burn_labels {
                    let label = values.iter().map(|(k, v)| format!("{k}={v}")).collect::<Vec<_>>().join(" ");
                    draw_label_badge(&mut canvas, cw, ch, ox, oy, size.0, &label);
                }
            }
        }
        write_still(&out_path, (cw, ch), &canvas)?;
        return Ok(StepOutcome {
            id: step.id.clone(), tool: step.tool.clone(), status: "ok".into(), elapsed_ms: 0.0,
            artifacts: vec![out_path.display().to_string()],
            metrics: json!({ "warnings": warnings, "mode": "sweep", "grid": [rows, cols], "size": [cw, ch], "cells": cells }),
            message: None,
        });
    }

    // Mode 3: Multi-view / Multi-variant contact sheet (`args.sheet`: [{ label?, t?, set?, live?, tables?, clay?, crop? }, ...])
    if let Some(views) = preset_views.as_ref().or_else(|| step.args.get("sheet").and_then(Value::as_array)) {
        let size = parse_size(step.args.get("size"), if plate { (512,512) } else { (640,360) })?;
        let n = views.len() as u32;
        if n == 0 { return Err("sheet view list must be non-empty".into()); }
        let default_cols = if n <= 2 { n } else if n == 4 { 2 } else if n <= 9 { 3 } else { 4 };
        let cols = step.args.get("cols").and_then(Value::as_u64).map(|c| (c as u32).clamp(1, n)).unwrap_or(default_cols);
        let rows = n.div_ceil(cols);
        let (cw, ch) = (size.0 * cols, size.1 * rows);
        let mut canvas = vec![0u8; (cw * ch * 4) as usize];
        let crops = views.iter().enumerate().map(|(i, view)| {
            view.get("crop").or_else(|| step.args.get("crop")).map(parse_crop).transpose().map_err(|err| format!("sheet view {i}: {err}"))
        }).collect::<Result<Vec<_>, _>>()?;
        let mut view_stats = Vec::new();
        let mut focal = Value::Null;
        let mut failed = false;
        for (i, (v, crop)) in views.iter().zip(crops).enumerate() {
            let vt = v.get("t").and_then(Value::as_f64).unwrap_or(f64::from(t)) as f32;
            let mut vov = overrides.clone();
            if let Some(s) = v.get("set") {
                for (k, val) in parse_overrides(s) {
                    vov.retain(|(ek, _)| ek != &k);
                    vov.push((k, val));
                }
                vov.sort_by(|a, b| a.0.cmp(&b.0));
            }
            let vlive = merge_live(&live_base, &parse_live(v.get("live")));
            let clay = v.get("clay").and_then(Value::as_bool).unwrap_or(false);
            let target_aov = if clay { Aov::Normal } else { Aov::Beauty };
            let render_size = crop.map_or(size, |rect| crop_render_size(size, rect));
            let tables = v.get("tables").or_else(|| step.args.get("tables"));
            let vomits = match v.get("omit_pass") {
                Some(ov) => parse_omit_passes(Some(ov))?,
                None => omit_base.clone(),
            };
            let vskip = v.get("skip_render").and_then(Value::as_bool).unwrap_or(skip_render_base);
            let (px, ms, normals) = render_one(session, &vov, target_aov, render_size, vt, &vlive, tables, clay, &vomits, vskip)?;
            if plate && let Some(normals) = normals {
                let normals = crop.map_or_else(|| std::borrow::Cow::Borrowed(normals.as_slice()), |r|
                    std::borrow::Cow::Owned(crop_tile(&normals, render_size, size, r)));
                let count = normals.as_chunks::<4>().0.iter().filter(|p| p[..3] != [0;3]).count();
                focal["silhouette_fill_pct"] = json!((count as f64*10000.0/(normals.len()/4) as f64).round()/100.0);
            }
            let px = match crop {
                Some(rect) => crop_tile(&px, render_size, size, rect),
                None => px,
            };
            let (p50, p95, blown, crushed) = exposure_stats(&px);
            if plate && i == 1 { focal = focal_contrast(&px, size); }
            failed |= plate && !clay && max_blown.is_some_and(|cap| blown > cap);
            let label = v.get("label").and_then(Value::as_str);
            view_stats.push(with_timing(json!({ "index": i, "label": label, "t": vt, "clay": clay, "p50_luma": p50, "p95_luma": p95, "blown_white_pct": blown, "crushed_black_pct": crushed }), ms));
            let (ox, oy) = ((i as u32 % cols) * size.0, (i as u32 / cols) * size.1);
            blit_tile(&mut canvas, cw, &px, size.0, size.1, ox, oy);
            if burn_labels {
                let fallback = format!("#{} t={:.2}", i, vt);
                draw_label_badge(&mut canvas, cw, ch, ox, oy, size.0, label.unwrap_or(&fallback));
            }
        }
        write_still(&out_path, (cw, ch), &canvas)?;
        let mut artifacts = vec![out_path.display().to_string()];
        let mut metrics = json!({ "warnings": warnings, "mode": "sheet", "grid": [rows, cols], "size": [cw, ch], "views": view_stats });
        if plate {
            let stem = out_path.file_stem().ok_or("plate output needs a filename")?.to_string_lossy();
            let ext = if is_webp(&out_path) { "webp" } else { "png" };
            let thumb = out_path.with_file_name(format!("{stem}_gray_thumb.{ext}"));
            let dims = (size.0.min(256)*cols, size.1.min(256)*rows);
            write_still(&thumb, dims, &gray_thumbnail(&canvas, (cw,ch), dims))?;
            artifacts.push(thumb.display().to_string());
            metrics["mode"] = json!("aaa_plate");
            metrics["gray_thumb"] = json!(thumb);
            metrics["focal_contrast"] = focal;
        }
        return Ok(StepOutcome {
            id: step.id.clone(), tool: step.tool.clone(), status: if failed { "fail" } else { "ok" }.into(), elapsed_ms: 0.0,
            artifacts, metrics, message: failed.then(|| format!("beauty exceeds max_blown_white_pct {max_blown:?}")),
        });
    }

    // Mode 4: Single still / fast `--preview` frame + exposure/dead-frame alarms + optional `--blame-nan`!
    let preview = step.args.get("preview").and_then(Value::as_bool).unwrap_or(false);
    let blame_nan = step.args.get("blame_nan").and_then(Value::as_bool).unwrap_or(false);
    let requested_size = parse_size(step.args.get("size"), (1280, 720))?;
    let size = if preview { preview_size(requested_size) } else { requested_size };
    let samples = if preview {
        1
    } else {
        step.args.get("samples").and_then(Value::as_u64).unwrap_or(1).max(1) as u32
    };
    let clay = step.args.get("clay").and_then(Value::as_bool).unwrap_or(false);
    let aov = if clay {
        Aov::Normal
    } else if let Some(ch) = step.args.get("aov").and_then(Value::as_str) {
        ch.parse().map_err(|e: &str| e.to_owned())?
    } else {
        Aov::Beauty
    };

    let entry = session.compile(scene, &overrides, aov)?;
    let loaded = load_view(session, scene, &overrides, aov, size, &live_base, &mut warnings)?;
    if let Some(tables_val) = step.args.get("tables") {
        if tables_val.is_object() {
            apply_tile_tables(session, scene, Some(tables_val))?;
        } else {
            let out_dir = session.out_dir.clone();
            upload_tables_value(&loaded, &entry.program, tables_val, |p| {
                let pb = PathBuf::from(p);
                if pb.is_absolute() || pb.exists() { pb } else { out_dir.join(pb) }
            })?;
        }
    }
    let pass_waves = loaded.pass_waves().to_vec();
    let omit_waves = resolve_omit_waves(&pass_waves, skip_render_base, &omit_base)?;
    let (raw_px, ms) = capture_samples(session, &loaded, t, samples, &omit_waves)?;
    let planes = loaded.picture_planes(session.gpu()?).ok();
    let px = if clay {
        let cam = entry.program.camera;
        let (_, depth) = planes
            .as_ref()
            .ok_or("clay render requires visibility/depth picture planes")?;
        clay_from_normal_depth_cam(&raw_px, depth, size, cam.fov, Some((cam, t)))
    } else {
        raw_px
    };

    let audit = audit_frame(&px, planes.as_ref());
    write_still(&out_path, size, &px)?;

    let mut non_finite_hits = Vec::new();
    let mut nan_blame_report: Option<NanBlameReport> = None;
    if preview || blame_nan {
        let scan_specs = nan_blame::float_table_specs(&entry);
        non_finite_hits = {
            let gpu = session.gpu()?;
            nan_blame::scan_loaded_tables(gpu, &loaded, &scan_specs, None)
        };
        if !non_finite_hits.is_empty() && blame_nan {
            nan_blame_report = blame_render_nan(
                session,
                scene,
                &RenderBlameCtx {
                    overrides: &overrides,
                    live: &live_base,
                    tables: step.args.get("tables"),
                    aov,
                    size,
                    t,
                    samples,
                    pass_waves: &pass_waves,
                    base_omit_waves: &omit_waves,
                    scan_specs: &scan_specs,
                },
            )?;
        }
    }

    let finite_ok = non_finite_hits.is_empty();
    let blown_fail = max_blown.is_some_and(|cap| audit.blown_white_pct > cap);
    let nan_fail = !finite_ok && blame_nan;
    let fail = blown_fail || nan_fail;
    let mut messages = Vec::new();
    if blown_fail {
        messages.push(format!(
            "blown_white_pct {:.2}% > max_blown_white_pct {max_blown:?}%",
            audit.blown_white_pct
        ));
    }
    if nan_fail {
        if let Some(blame) = &nan_blame_report {
            messages.push(format!("blame-nan: {}", blame.summary()));
        } else if let Some(hit) = non_finite_hits.first() {
            messages.push(format!(
                "non-finite value in table `{}` at idx {} ({})",
                hit.table,
                hit.first_idx,
                nan_blame::format_non_finite(hit.value)
            ));
        }
    }

    let hit_json: Vec<Value> = non_finite_hits.iter().map(nan_blame::NonFiniteHit::to_json).collect();
    let metrics = with_timing(
        json!({
            "warnings": warnings,
            "mode": if preview { "preview" } else { "still" },
            "preview": preview,
            "out": out_path.display().to_string(),
            "size": [size.0, size.1],
            "t": t,
            "samples": samples,
            "p05_luma": audit.p05_luma,
            "p50_luma": audit.p50_luma,
            "p95_luma": audit.p95_luma,
            "mean_luma": audit.mean_luma,
            "dynamic_range": audit.dynamic_range,
            "blown_white_pct": audit.blown_white_pct,
            "crushed_black_pct": audit.crushed_black_pct,
            "foreground_pct": audit.foreground_pct,
            "alarms": audit.alarms,
            "alarm_details": audit.alarm_details,
            "finite_ok": finite_ok,
            "non_finite_hits": hit_json,
            "nan_blame": nan_blame_report.as_ref().map(NanBlameReport::to_json),
        }),
        ms,
    );
    Ok(StepOutcome {
        id: step.id.clone(),
        tool: step.tool.clone(),
        status: if fail { "fail" } else { "ok" }.into(),
        elapsed_ms: 0.0,
        artifacts: vec![out_path.display().to_string()],
        metrics,
        message: (!messages.is_empty()).then(|| messages.join("; ")),
    })
}

fn looks_like_image_path(s: &str) -> bool {
    let lower = s.to_ascii_lowercase();
    lower.ends_with(".webp") || lower.ends_with(".png")
}

fn parse_render_cli_args(args: &[String]) -> Result<(PathBuf, Value, bool), String> {
    let mut owned = args.to_vec();
    let overrides = loft_cli::overrides(&mut owned)?;
    let mut scene: Option<PathBuf> = None;
    let mut out_path: Option<String> = None;
    let mut preview = false;
    let mut preview_out: Option<String> = None;
    let mut size: Option<String> = None;
    let mut t: f64 = 0.0;
    let mut samples: u64 = 1;
    let mut aov: Option<String> = None;
    let mut clay = false;
    let mut tables: Vec<String> = Vec::new();
    let mut omit_passes: Vec<String> = Vec::new();
    let mut skip_render = false;
    let mut max_blown: Option<f64> = None;
    let mut blame_nan = false;
    let mut as_json = false;
    let mut live = serde_json::Map::new();

    let mut i = 0usize;
    let next_val = |i: &mut usize, flag: &str, list: &[String]| -> Result<String, String> {
        let v = list
            .get(*i + 1)
            .filter(|a| !a.starts_with("--"))
            .ok_or_else(|| format!("{flag} requires a value"))?;
        *i += 2;
        Ok(v.clone())
    };
    while i < owned.len() {
        let tok = owned[i].as_str();
        match tok {
            "--preview" => {
                preview = true;
                if let Some(next) = owned.get(i + 1)
                    && !next.starts_with('-')
                    && !next.ends_with(".loft")
                    && (looks_like_image_path(next) || scene.is_some())
                {
                    preview_out = Some(next.clone());
                    i += 2;
                } else {
                    i += 1;
                }
            }
            "--blame-nan" => {
                blame_nan = true;
                i += 1;
            }
            "--json" => {
                as_json = true;
                i += 1;
            }
            "--clay" => {
                clay = true;
                i += 1;
            }
            "--skip-render" => {
                skip_render = true;
                i += 1;
            }
            "--out" => out_path = Some(next_val(&mut i, tok, &owned)?),
            "--size" => size = Some(next_val(&mut i, tok, &owned)?),
            "--t" | "--time" => {
                t = next_val(&mut i, tok, &owned)?
                    .parse()
                    .map_err(|_| "invalid --t")?;
            }
            "--samples" => {
                samples = next_val(&mut i, tok, &owned)?
                    .parse()
                    .map_err(|_| "invalid --samples")?;
            }
            "--aov" => aov = Some(next_val(&mut i, tok, &owned)?),
            "--tables" => tables.push(next_val(&mut i, tok, &owned)?),
            "--omit-pass" => omit_passes.push(next_val(&mut i, tok, &owned)?),
            "--max-blown-white-pct" => {
                max_blown = Some(
                    next_val(&mut i, tok, &owned)?
                        .parse()
                        .map_err(|_| "invalid --max-blown-white-pct")?,
                );
            }
            "--live" => {
                let kv = next_val(&mut i, tok, &owned)?;
                let (k, v) = kv.split_once('=').ok_or("--live needs NAME=VALUE")?;
                let n: f64 = v
                    .parse()
                    .map_err(|_| format!("--live {k}: `{v}` is not a number"))?;
                if !n.is_finite() {
                    return Err(format!("--live {k}: `{v}` must be finite"));
                }
                live.insert(k.to_owned(), json!(n));
            }
            other if other.starts_with('-') => {
                return Err(format!("unknown render option {other}\n{RENDER_USAGE}"));
            }
            pos => {
                if scene.replace(PathBuf::from(pos)).is_some() {
                    return Err(format!("unexpected extra positional argument `{pos}`\n{RENDER_USAGE}"));
                }
                i += 1;
            }
        }
    }

    let scene = scene.ok_or_else(|| format!("usage: {RENDER_USAGE}"))?;
    let stem = scene
        .file_stem()
        .and_then(|s| s.to_str())
        .unwrap_or("render");
    let resolved_out = preview_out.or(out_path).unwrap_or_else(|| {
        if preview {
            format!("out/loft_tools/{stem}_preview.webp")
        } else {
            format!("out/loft_tools/{stem}.png")
        }
    });

    let mut map = serde_json::Map::new();
    map.insert("out".into(), json!(resolved_out));
    map.insert("t".into(), json!(t));
    map.insert("samples".into(), json!(if preview { 1 } else { samples.max(1) }));
    if preview {
        map.insert("preview".into(), json!(true));
    }
    if blame_nan {
        map.insert("blame_nan".into(), json!(true));
    }
    if let Some(s) = size {
        map.insert("size".into(), json!(s));
    }
    if let Some(a) = aov {
        map.insert("aov".into(), json!(a));
    }
    if clay {
        map.insert("clay".into(), json!(true));
    }
    if skip_render {
        map.insert("skip_render".into(), json!(true));
    }
    if !tables.is_empty() {
        map.insert("tables".into(), json!(tables));
    }
    if !omit_passes.is_empty() {
        map.insert("omit_pass".into(), json!(omit_passes));
    }
    if let Some(b) = max_blown {
        map.insert("max_blown_white_pct".into(), json!(b));
    }
    if !live.is_empty() {
        map.insert("live".into(), Value::Object(live));
    }
    if !overrides.is_empty() {
        let mut set_map = serde_json::Map::new();
        for (k, v) in overrides {
            set_map.insert(k, json!(v));
        }
        map.insert("set".into(), Value::Object(set_map));
    }
    Ok((scene, Value::Object(map), as_json))
}

pub fn cli(args: &[String]) -> Result<bool, String> {
    let (scene, step_args, as_json) = parse_render_cli_args(args)?;
    let mut session = Session::new(PathBuf::from("."))?;
    let step = StepSpec {
        id: "render".into(),
        tool: "render".into(),
        scene: None,
        after: vec![],
        gate: false,
        cache: false,
        args: step_args,
    };
    let out = run_render(&mut session, &scene, &step)?;
    if as_json {
        println!(
            "{}",
            serde_json::to_string_pretty(&out).map_err(|e| e.to_string())?
        );
    } else {
        let alarms = out
            .metrics
            .get("alarms")
            .and_then(Value::as_array)
            .map(|a| {
                a.iter()
                    .filter_map(Value::as_str)
                    .collect::<Vec<_>>()
                    .join(",")
            })
            .unwrap_or_default();
        println!(
            "wrote {} ({}x{}, finite_ok={}, alarms=[{}])",
            out.artifacts.first().map(String::as_str).unwrap_or(""),
            out.metrics["size"][0],
            out.metrics["size"][1],
            out.metrics["finite_ok"],
            alarms,
        );
        if let Some(msg) = &out.message {
            eprintln!("render: {msg}");
        }
    }
    Ok(out.status == "fail")
}

pub(crate) fn validate_clip_audio_options(
    audio_wav: Option<&str>,
    audio_table: Option<&str>,
    resume: Option<&str>,
) -> Result<(), String> {
    if audio_table.is_some() && resume.is_some() {
        return Err(
            "--audio-table is single-pass preview only and cannot be combined with --resume (use 2-phase `dump --stream` -> `clip --audio-wav --resume` instead)"
                .into(),
        );
    }
    if audio_table.is_some() && audio_wav.is_some() {
        return Err("--audio-table and --audio-wav are mutually exclusive".into());
    }
    Ok(())
}

fn is_valid_cached_png(path: &Path, expected_size: (u32, u32)) -> bool {
    let Ok(mut f) = fs::File::open(path) else { return false };
    let Ok(meta) = f.metadata() else { return false };
    if meta.len() < 33 {
        return false;
    }
    let mut header = [0u8; 24];
    if f.read_exact(&mut header).is_err() {
        return false;
    }
    header[0..8] == [137, 80, 78, 71, 13, 10, 26, 10]
        && &header[12..16] == b"IHDR"
        && u32::from_be_bytes([header[16], header[17], header[18], header[19]]) == expected_size.0
        && u32::from_be_bytes([header[20], header[21], header[22], header[23]]) == expected_size.1
}

fn write_png_atomic(path: &Path, size: (u32, u32), rgba: &[u8]) -> Result<(), String> {
    let dir = path
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or(Path::new("."));
    fs::create_dir_all(dir).map_err(|e| format!("{}: {e}", dir.display()))?;
    let tmp = tempfile::NamedTempFile::new_in(dir).map_err(|e| e.to_string())?;
    loft_cli::write_png(tmp.path(), size, rgba)?;
    tmp.persist(path)
        .map_err(|e| format!("{}: {}", path.display(), e.error))?;
    Ok(())
}

fn downsample_tile(px: &[u8], size: (u32, u32), (tw, th): (u32, u32)) -> Vec<u8> {
    let mut tile = vec![0u8; (tw * th * 4) as usize];
    for y in 0..th {
        let sy = (y * size.1 / th).min(size.1 - 1);
        for x in 0..tw {
            let sx = (x * size.0 / tw).min(size.0 - 1);
            let si = ((sy * size.0 + sx) * 4) as usize;
            let di = ((y * tw + x) * 4) as usize;
            tile[di..di + 4].copy_from_slice(&px[si..si + 4]);
        }
    }
    tile
}

pub fn run_clip(session: &mut Session, scene: &Path, step: &StepSpec) -> Result<StepOutcome, String> {
    let out_rel = step.args.get("out").and_then(Value::as_str).map(str::to_owned)
        .unwrap_or_else(|| format!("{}.mp4", step.id));
    let out_path = session.resolve_out(&out_rel);
    let size = parse_size(step.args.get("size"), (1280, 720))?;
    let frames = step.args.get("frames").and_then(Value::as_u64).unwrap_or(90) as u32;
    let fps = step.args.get("fps").and_then(Value::as_f64).unwrap_or(30.0);
    let start = step.args.get("start").and_then(Value::as_f64).unwrap_or(0.0);
    if frames == 0 || !fps.is_finite() || fps <= 0.0 || !start.is_finite() {
        return Err("clip requires positive frames and fps and finite start".into());
    }
    let overrides = step.args.get("set").map(parse_overrides).unwrap_or_default();
    let live_base = parse_live(step.args.get("live"));
    let omit_passes = parse_omit_passes(step.args.get("omit_pass"))?;
    let audio_wav = step.args.get("audio_wav").and_then(Value::as_str);
    let audio_table = step.args.get("audio_table").and_then(Value::as_str);
    let audio_rate = step.args.get("audio_rate").and_then(Value::as_u64).unwrap_or(48000) as u32;
    let audio_channels = step.args.get("audio_channels").and_then(Value::as_u64).unwrap_or(2) as u16;
    let samples_per_frame = step.args.get("samples_per_frame").and_then(Value::as_u64).map(|n| n as usize);
    let trim_leading_samples = step.args.get("trim_leading_samples").and_then(Value::as_u64).unwrap_or(0) as usize;
    let resume = step.args.get("resume").and_then(Value::as_str);

    validate_clip_audio_options(audio_wav, audio_table, resume)?;

    let resolve_existing_or_out = |p: &str| {
        let pb = PathBuf::from(p);
        if pb.is_absolute() || pb.exists() { pb } else { session.resolve_out(p) }
    };
    let explicit_wav_path = match audio_wav {
        Some(p) => {
            let resolved = resolve_existing_or_out(p);
            if !resolved.is_file() {
                return Err(format!("--audio-wav file not found: {}", resolved.display()));
            }
            Some(resolved)
        }
        None => None,
    };

    let _temp_stage;
    let frames_dir = if let Some(dir) = resume {
        _temp_stage = None;
        let p = session.resolve_out(dir);
        fs::create_dir_all(&p).map_err(|e| format!("{}: {e}", p.display()))?;
        p
    } else {
        let td = tempfile::tempdir().map_err(|e| e.to_string())?;
        let p = td.path().to_path_buf();
        _temp_stage = Some(td);
        p
    };

    let mut warnings = Warnings::default();
    let (entry, loaded) = session.load_fresh_schedule(scene, &overrides, size)?;
    warnings.check_bound(entry.global_l_max);
    for (word, value) in warnings.live_words(&entry, &live_base)? {
        loaded.set_param_word(word, value)?;
    }
    if let Some(tables_val) = step.args.get("tables") {
        let out_dir = session.out_dir.clone();
        upload_tables_value(&loaded, &entry.program, tables_val, |p| {
            let pb = PathBuf::from(p);
            if pb.is_absolute() || pb.exists() { pb } else { out_dir.join(pb) }
        })?;
    }

    let render_omit_waves = resolve_omit_waves(loaded.pass_waves(), false, &omit_passes)?;
    let ff_omit_waves = resolve_omit_waves(loaded.pass_waves(), true, &omit_passes)?;
    let has_stateful_ff_waves = loaded
        .pass_waves()
        .iter()
        .any(|(_, w, _)| !ff_omit_waves.contains(w));

    let resume_from = if resume.is_some() {
        let mut k = 0u32;
        while k < frames && is_valid_cached_png(&frames_dir.join(format!("frame_{k:04}.png")), size) {
            k += 1;
        }
        k
    } else {
        0
    };

    let streamed_wav_path = audio_table.map(|_| out_path.with_extension("wav"));
    let mut audio_writer = match (audio_table, &streamed_wav_path) {
        (Some(tbl), Some(path)) => Some((
            tbl.to_owned(),
            StreamingWavWriter::create(
                path,
                audio_rate,
                audio_channels,
                WavEncoding::Pcm24,
                trim_leading_samples,
                None,
            )?,
        )),
        _ => None,
    };

    let mut times = Vec::with_capacity(frames.saturating_sub(resume_from) as usize);
    let (mut max_blown, mut sum_p50) = (0.0f64, 0.0f64);
    let mut sample_count = 0u32;

    // Auto-capture 8 evenly spaced frames into a mandatory 4x2 contact-sheet filmstrip PNG!
    let strip_slots = 8u32;
    let (tw, th) = ((size.0 / 2).max(160), (size.1 / 2).max(90));
    let (sw, sh) = (tw * 4, th * 2);
    let mut filmstrip = vec![0u8; (sw * sh * 4) as usize];
    let mut strip_idx = 0u32;
    let gpu = session.gpu()?;

    for i in 0..frames {
        let t = (start + f64::from(i) / fps) as f32;
        let frame_path = frames_dir.join(format!("frame_{i:04}.png"));
        let target_frame = if frames <= strip_slots { i } else { (strip_idx * (frames - 1)) / (strip_slots - 1) };
        let need_strip = strip_idx < strip_slots && i == target_frame;
        let need_sample = i == 0 || i == frames / 2 || i + 1 == frames;

        let px = if i < resume_from {
            if has_stateful_ff_waves {
                loaded.try_frame_omitting(gpu, t, 1, &ff_omit_waves)?;
            }
            if need_strip || need_sample {
                Some(loft_cli::read_png(&frame_path)?.1)
            } else {
                None
            }
        } else {
            let cmds = if render_omit_waves.is_empty() {
                loaded.try_frame_samples(gpu, t, 1)?
            } else {
                loaded.try_frame_omitting(gpu, t, 1, &render_omit_waves)?
            };
            if cmds > 0 && let Some(tm) = loaded.gpu_timing(gpu)? {
                times.push(tm.gpu_ms);
            }
            let px = loaded.pixels(gpu)?;
            if let Some((tbl, writer)) = audio_writer.as_mut() {
                let bytes = loaded.read_table_bytes(gpu, tbl)?;
                let slice = frame_audio_slice(&bytes, audio_rate, fps, audio_channels, samples_per_frame)?;
                writer
                    .push_f32_bytes_at(tbl, i, slice)
                    .map_err(WavPushError::into_message)?;
            }
            write_png_atomic(&frame_path, size, &px)?;
            Some(px)
        };

        if let Some(px) = px {
            if need_strip {
                let tile = downsample_tile(&px, size, (tw, th));
                blit_tile(&mut filmstrip, sw, &tile, tw, th, (strip_idx % 4) * tw, (strip_idx / 4) * th);
                strip_idx += 1;
            }
            if need_sample {
                let (p50, _, blown, _) = exposure_stats(&px);
                max_blown = max_blown.max(blown);
                sum_p50 += p50;
                sample_count += 1;
            }
        }
    }

    if let Some((_, writer)) = audio_writer {
        writer.finish()?;
    }

    if let Some(parent) = out_path.parent().filter(|p| !p.as_os_str().is_empty()) {
        fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    let strip_path = out_path.with_file_name(format!(
        "{}_filmstrip.png",
        out_path.file_stem().and_then(|s| s.to_str()).unwrap_or("clip")
    ));
    loft_cli::write_png(&strip_path, (sw, sh), &filmstrip)?;

    let mux_wav = explicit_wav_path.as_ref().or(streamed_wav_path.as_ref());
    let mut cmd = Command::new("ffmpeg");
    cmd.args(["-y", "-nostdin", "-v", "error", "-framerate", &fps.to_string(), "-i"])
        .arg(frames_dir.join("frame_%04d.png"));
    if let Some(wav_path) = mux_wav {
        cmd.arg("-i").arg(wav_path).args([
            "-map", "0:v:0", "-map", "1:a:0",
            "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "17",
            "-c:a", "aac", "-b:a", "256k", "-ar", &audio_rate.to_string(),
            "-shortest", "-movflags", "+faststart",
        ]);
    } else {
        cmd.args(["-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "17", "-movflags", "+faststart"]);
    }
    let status = cmd.arg(&out_path).status().map_err(|e| format!("ffmpeg: {e}"))?;
    if !status.success() { return Err(format!("ffmpeg failed: {status}")); }

    times.sort_by(f64::total_cmp);
    let p50_ms = (!times.is_empty()).then(|| percentile_nearest_rank(&times, 0.5));
    let p95_ms = (!times.is_empty()).then(|| percentile_nearest_rank(&times, 0.95));
    let audio_muxed = mux_wav.is_some();
    let mut artifacts = vec![out_path.display().to_string(), strip_path.display().to_string()];
    if let Some(wav) = streamed_wav_path {
        artifacts.push(wav.display().to_string());
    }
    let denom = f64::from(sample_count.max(1));
    Ok(StepOutcome {
        id: step.id.clone(), tool: step.tool.clone(), status: "ok".into(), elapsed_ms: 0.0,
        artifacts,
        metrics: json!({
            "warnings": warnings, "frames": frames, "resumed_frames": resume_from, "fps": fps, "size": [size.0, size.1],
            "p50_ms": p50_ms, "p95_ms": p95_ms,
            "omitted_waves": render_omit_waves,
            "audio_muxed": audio_muxed,
            "filmstrip": strip_path.display().to_string(),
            "sample_max_blown_white_pct": max_blown, "sample_avg_p50_luma": (sum_p50 / denom * 1000.0).round() / 1000.0,
        }),
        message: None,
    })
}

pub fn clip_cli(args: &[String]) -> Result<bool, String> {
    let mut args = args.to_vec();
    let overrides = loft_cli::overrides(&mut args)?;
    let (scene, rest) = args.split_first().ok_or(CLIP_USAGE)?;
    let step_args = parse_clip_cli_args(rest, &overrides)?;
    let mut session = Session::new(PathBuf::from("."))?;
    let step = StepSpec {
        id: "clip".into(),
        tool: "clip".into(),
        scene: None,
        after: vec![],
        gate: false,
        cache: false,
        args: step_args,
    };
    let out = run_clip(&mut session, Path::new(scene), &step)?;
    println!("{}", serde_json::to_string_pretty(&out).map_err(|e| e.to_string())?);
    Ok(false)
}

fn parse_clip_cli_args(options: &[String], overrides: &[(String, f64)]) -> Result<Value, String> {
    let mut out_path: Option<String> = None;
    let mut size: Option<String> = None;
    let mut frames: u64 = 90;
    let mut fps: f64 = 30.0;
    let mut start: f64 = 0.0;
    let mut tables: Vec<String> = Vec::new();
    let mut audio_wav: Option<String> = None;
    let mut audio_table: Option<String> = None;
    let mut audio_rate: u64 = 48000;
    let mut audio_channels: u64 = 2;
    let mut samples_per_frame: Option<u64> = None;
    let mut trim_leading_samples: u64 = 0;
    let mut omit_passes: Vec<String> = Vec::new();
    let mut resume: Option<String> = None;
    let mut live = serde_json::Map::new();

    let mut i = 0;
    let next_val = |i: &mut usize, flag: &str| -> Result<&str, String> {
        let v = options
            .get(*i + 1)
            .filter(|a| !a.starts_with("--"))
            .ok_or_else(|| format!("{flag} requires a value"))?;
        *i += 2;
        Ok(v.as_str())
    };
    while i < options.len() {
        let flag = options[i].as_str();
        match flag {
            "--out" => out_path = Some(next_val(&mut i, flag)?.to_owned()),
            "--size" => size = Some(next_val(&mut i, flag)?.to_owned()),
            "--frames" => frames = next_val(&mut i, flag)?.parse().map_err(|_| "invalid --frames")?,
            "--fps" => fps = next_val(&mut i, flag)?.parse().map_err(|_| "invalid --fps")?,
            "--start" => start = next_val(&mut i, flag)?.parse().map_err(|_| "invalid --start")?,
            "--tables" => tables.push(next_val(&mut i, flag)?.to_owned()),
            "--audio-wav" => audio_wav = Some(next_val(&mut i, flag)?.to_owned()),
            "--audio-table" => audio_table = Some(next_val(&mut i, flag)?.to_owned()),
            "--audio-rate" => audio_rate = next_val(&mut i, flag)?.parse().map_err(|_| "invalid --audio-rate")?,
            "--audio-channels" => audio_channels = next_val(&mut i, flag)?.parse().map_err(|_| "invalid --audio-channels")?,
            "--samples-per-frame" => samples_per_frame = Some(next_val(&mut i, flag)?.parse().map_err(|_| "invalid --samples-per-frame")?),
            "--trim-leading-samples" => trim_leading_samples = next_val(&mut i, flag)?.parse().map_err(|_| "invalid --trim-leading-samples")?,
            "--omit-pass" => omit_passes.push(next_val(&mut i, flag)?.to_owned()),
            "--resume" => resume = Some(next_val(&mut i, flag)?.to_owned()),
            "--live" => {
                let kv = next_val(&mut i, flag)?;
                let (k, v) = kv.split_once('=').ok_or("--live needs NAME=VALUE")?;
                let n: f64 = v.parse().map_err(|_| format!("--live {k}: `{v}` is not a number"))?;
                if !n.is_finite() { return Err(format!("--live {k}: `{v}` must be finite")); }
                live.insert(k.to_owned(), json!(n));
            }
            other => return Err(format!("unknown clip option {other}")),
        }
    }
    validate_clip_audio_options(audio_wav.as_deref(), audio_table.as_deref(), resume.as_deref())?;
    let mut map = serde_json::Map::new();
    if let Some(o) = out_path { map.insert("out".into(), json!(o)); }
    if let Some(s) = size { map.insert("size".into(), json!(s)); }
    map.insert("frames".into(), json!(frames));
    map.insert("fps".into(), json!(fps));
    map.insert("start".into(), json!(start));
    map.insert("audio_rate".into(), json!(audio_rate));
    map.insert("audio_channels".into(), json!(audio_channels));
    map.insert("trim_leading_samples".into(), json!(trim_leading_samples));
    if let Some(spf) = samples_per_frame { map.insert("samples_per_frame".into(), json!(spf)); }
    if !tables.is_empty() { map.insert("tables".into(), json!(tables)); }
    if let Some(w) = audio_wav { map.insert("audio_wav".into(), json!(w)); }
    if let Some(t) = audio_table { map.insert("audio_table".into(), json!(t)); }
    if !omit_passes.is_empty() { map.insert("omit_pass".into(), json!(omit_passes)); }
    if let Some(r) = resume { map.insert("resume".into(), json!(r)); }
    if !live.is_empty() { map.insert("live".into(), Value::Object(live)); }
    if !overrides.is_empty() {
        let mut set_map = serde_json::Map::new();
        for (k, v) in overrides { set_map.insert(k.clone(), json!(v)); }
        map.insert("set".into(), Value::Object(set_map));
    }
    Ok(Value::Object(map))
}

fn decode_vis(vis_id: u32) -> (&'static str, Option<(&'static str, u32)>) {
    match vis_id {
        0x7777_0001 => ("vol_field", None),
        0x7777_0008 => ("hair", None),
        0x7778_0000..=0x7778_FFFF => ("hair_lock", Some(("lock_id", vis_id & 0xFFFF))),
        0x7779_0000..=0x7779_FFFF => ("mesh_sweep", Some(("sweep_id", vis_id & 0xFFFF))),
        0x777A_0000..=0x777A_FFFF => ("mesh_sheet", Some(("sheet_id", vis_id & 0xFFFF))),
        v if (v & 0xFFFF_0000) == 0x7777_0000 => ("custom_pass", None),
        _ => ("analytic", Some(("row_id", vis_id))),
    }
}

/// Unproject image queries using the depth and normal from the same frame.
pub fn run_pick(
    session: &mut Session,
    scene: &Path,
    args: &Value,
    default_size: (u32, u32),
) -> Result<Value, String> {
    let size = parse_size(args.get("size"), default_size)?;
    let overrides = args.get("set").map(parse_overrides).unwrap_or_default();
    let live = parse_live(args.get("live"));
    let t = args.get("t").and_then(Value::as_f64).unwrap_or(0.0) as f32;
    let pts = args.get("points").and_then(Value::as_array)
        .ok_or("pick requires `points`: [[u, v], ...]")?;

    let mut warnings = Warnings::default();
    let loaded = load_view(session, scene, &overrides, Aov::Normal, size, &live, &mut warnings)?;
    apply_tile_tables(session, scene, args.get("tables"))?;
    let gpu = session.gpu()?;
    loaded.frame(gpu, t);
    let normals = loaded.pixels(gpu)?;
    let (vis_bytes, depth_bytes) = loaded.picture_planes(gpu)?;
    let (w, h) = loaded.size();

    let mut out = Vec::with_capacity(pts.len());
    for pt in pts {
        let pair = pt.as_array().ok_or("each point in `points` must be [u, v]")?;
        if pair.len() != 2 { return Err("each point in `points` must have 2 elements [u, v]".into()); }
        let raw_u = pair[0].as_f64().ok_or("point u must be a number")? as f32;
        let raw_v = pair[1].as_f64().ok_or("point v must be a number")? as f32;
        let u_norm = if raw_u > 1.0001 { raw_u / w as f32 } else { raw_u }.clamp(0.0, 1.0);
        let v_norm = if raw_v > 1.0001 { raw_v / h as f32 } else { raw_v }.clamp(0.0, 1.0);
        let px = ((u_norm * w as f32).floor() as i64).clamp(0, i64::from(w) - 1) as u32;
        let py = ((v_norm * h as f32).floor() as i64).clamp(0, i64::from(h) - 1) as u32;
        let idx = (py * w + px) as usize;
        let n_off = idx * 4;
        let d_off = idx * 4;
        let nr = normals[n_off];
        let ng = normals[n_off + 1];
        let nb = normals[n_off + 2];
        let depth = f32::from_le_bytes([
            depth_bytes[d_off], depth_bytes[d_off + 1], depth_bytes[d_off + 2], depth_bytes[d_off + 3],
        ]);
        let vis_id = vis_bytes.get(d_off..d_off + 4)
            .map_or(u32::MAX, |bytes| u32::from_le_bytes(bytes.try_into().expect("four visibility bytes")));
        let hit = depth.is_finite() && depth < 0.99999 && !(nr == 0 && ng == 0 && nb == 0);
        if hit && vis_id != u32::MAX {
            let (surface, id_field) = decode_vis(vis_id);
            let uc = (px as f32 + 0.5) / w as f32;
            let vc = (py as f32 + 0.5) / h as f32;
            let p = loaded.unproject(t, uc, vc, depth);
            let nx = f32::from(nr) / 127.5 - 1.0;
            let ny = f32::from(ng) / 127.5 - 1.0;
            let nz = f32::from(nb) / 127.5 - 1.0;
            let nl = (nx * nx + ny * ny + nz * nz).sqrt().max(1e-5);
            let r4 = |x: f32| (f64::from(x) * 1e4).round() / 1e4;
            let mut pick = json!({
                "u": r4(u_norm), "v": r4(v_norm), "px": [px, py], "hit": true,
                "p": [r4(p[0]), r4(p[1]), r4(p[2])],
                "n": [r4(nx / nl), r4(ny / nl), r4(nz / nl)],
                "depth": r4(depth),
                "vis_id": vis_id, "vis_hex": format!("0x{vis_id:08x}"), "surface": surface,
            });
            if let Some((field, id)) = id_field {
                pick[field] = json!(id);
            }
            out.push(pick);
        } else {
            out.push(json!({ "u": raw_u, "v": raw_v, "px": [px, py], "hit": false, "vis_id": vis_id, "surface": "sky" }));
        }
    }
    Ok(json!({ "t": t, "size": [w, h], "picks": out, "warnings": warnings }))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn clay_preserves_planes_and_rejects_distant_occluders() {
        let size = (65,65);
        let center = 32*65+32;
        let normals = [128,128,255,255].repeat(65*65);
        let shade = |neighbor_z: f32| {
            let mut depth = Vec::new();
            for i in 0..65*65 {
                let z = if i == center { 1.0 } else { neighbor_z };
                depth.extend(((400.0-20.0/z)/399.95).to_le_bytes());
            }
            clay_from_normal_depth(&normals,&depth,size,0.80)[center*4..center*4+3].to_vec()
        };
        let flat = shade(1.0);
        // The single flat normal and unit visibility give the same resin value at every pixel.
        let flat_depth = ((400.0f32-20.0)/399.95).to_le_bytes().repeat(65*65);
        let plane = clay_from_normal_depth(&normals,&flat_depth,size,0.80);
        assert!(plane.as_chunks::<4>().0.iter().all(|p| p[..3] == flat));
        assert_eq!(flat, shade(0.5));
        assert!(shade(0.975).iter().zip(flat.iter()).all(|(a, b)| a < b));
        // A 45-degree tilted flat plane must NOT suffer false self-occlusion!
        let px_m = 2.0 * (0.4f32).tan() / 65.0;
        let mut tilted_depth = Vec::with_capacity(65 * 65 * 4);
        for y in 0..65 {
            for x in 0..65 {
                let z = (1.0 + (x as f32 - 32.0) * px_m).max(0.1);
                tilted_depth.extend(((400.0 - 20.0 / z) / 399.95).to_le_bytes());
            }
            let _ = y;
        }
        let tilted_center = clay_from_normal_depth(&normals, &tilted_depth, size, 0.80)[center * 4..center * 4 + 3].to_vec();
        assert_eq!(tilted_center, flat);
    }

    #[test]
    fn procedural_mesh_picks_identify_table_rows() {
        assert_eq!(decode_vis(0x7779_0007),("mesh_sweep",Some(("sweep_id",7))));
        assert_eq!(decode_vis(0x777A_0003),("mesh_sheet",Some(("sheet_id",3))));
    }

    #[test]
    fn plate_uses_hero_time_for_clay_and_area_weights_for_value_check() {
        let views=plate_views(&json!({"times":[2,3,4]}),12.0).unwrap();
        assert_eq!(views[3]["t"],views[1]["t"]);
        let mut px=vec![0;3*4]; px[4..8].fill(255);
        assert_eq!(gray_thumbnail(&px,(3,1),(2,1)),[85,85,85,255,85,85,85,255]);
    }

    #[test]
    fn clip_rejects_audio_table_with_resume_and_validates_cached_png_header() {
        let err = parse_clip_cli_args(
            &[
                "--out".into(), "movie.mp4".into(),
                "--audio-table".into(), "AudioOutBlock".into(),
                "--resume".into(), "out/frames".into(),
            ],
            &[],
        )
        .unwrap_err();
        assert!(err.contains("--audio-table") && err.contains("--resume"));

        let err2 = validate_clip_audio_options(Some("a.wav"), Some("AudioOutBlock"), None).unwrap_err();
        assert!(err2.contains("mutually exclusive"));

        let dir = tempfile::tempdir().unwrap();
        let p = dir.path().join("frame_0000.png");
        write_png_atomic(&p, (4, 2), &[128u8; 4 * 2 * 4]).unwrap();
        assert!(is_valid_cached_png(&p, (4, 2)));
        assert!(!is_valid_cached_png(&p, (8, 2)));
    }

    #[test]
    fn preview_size_scales_long_edge_to_400_preserving_aspect() {
        assert_eq!(preview_size((1280, 720)), (400, 225));
        assert_eq!(preview_size((2400, 1040)), (400, 173));
        assert_eq!(preview_size((720, 1280)), (225, 400));
        assert_eq!(preview_size((512, 512)), (400, 400));
    }

    #[test]
    fn audit_frame_detects_all_five_dead_frame_and_exposure_alarms() {
        let black = vec![0u8; 64 * 4];
        let a_black = audit_frame(&black, None);
        assert!(a_black.alarms.iter().any(|a| a == "pure_black"));
        assert!(a_black.alarms.iter().any(|a| a == "empty_frame"));

        let mut blown = Vec::with_capacity(100 * 4);
        for i in 0..100 {
            let v = if i < 25 { 255u8 } else { 110u8 };
            blown.extend_from_slice(&[v, v, v, 255]);
        }
        let a_blown = audit_frame(&blown, None);
        assert!(a_blown.alarms.iter().any(|a| a == "blown_out"));

        let mut crushed = Vec::with_capacity(100 * 4);
        for i in 0..100 {
            let v = if i < 65 { 1u8 } else { 160u8 };
            crushed.extend_from_slice(&[v, v, v, 255]);
        }
        let a_crushed = audit_frame(&crushed, None);
        assert!(a_crushed.alarms.iter().any(|a| a == "crushed_shadows"));
        assert!(!a_crushed.alarms.iter().any(|a| a == "pure_black"));

        let mut flat = Vec::with_capacity(100 * 4);
        for i in 0..100 {
            let v = 120u8 + (i % 6) as u8;
            flat.extend_from_slice(&[v, v, v, 255]);
        }
        let a_flat = audit_frame(&flat, None);
        assert!(a_flat.alarms.iter().any(|a| a == "flat_contrast"));

        // Non-constant sky gradient with zero visibility hits -> empty_frame via picture_planes!
        let mut sky = Vec::with_capacity(100 * 4);
        let mut vis = Vec::with_capacity(100 * 4);
        let mut depth = Vec::with_capacity(100 * 4);
        for i in 0..100u8 {
            sky.extend_from_slice(&[30 + i, 50 + i, 90 + i, 255]);
            vis.extend_from_slice(&u32::MAX.to_le_bytes());
            depth.extend_from_slice(&1.0f32.to_le_bytes());
        }
        let a_empty = audit_frame(&sky, Some(&(vis, depth)));
        assert!(a_empty.alarms.iter().any(|a| a == "empty_frame"));
        assert_eq!(a_empty.foreground_pct, Some(0.0));

        // Healthy frame with wide dynamic range and foreground hits -> zero alarms.
        let mut good_vis = Vec::with_capacity(100 * 4);
        let mut good_depth = Vec::with_capacity(100 * 4);
        for _ in 0..100 {
            good_vis.extend_from_slice(&1u32.to_le_bytes());
            good_depth.extend_from_slice(&0.5f32.to_le_bytes());
        }
        let a_good = audit_frame(&sky, Some(&(good_vis, good_depth)));
        assert!(a_good.alarms.is_empty(), "unexpected alarms: {:?}", a_good.alarms);
    }

    #[test]
    fn parse_render_cli_handles_preview_variants_and_blame_nan() {
        let (s1, a1, j1) = parse_render_cli_args(&[
            "scenes/demo.loft".into(),
            "--preview".into(),
            "out/p.webp".into(),
            "--samples".into(),
            "8".into(),
            "--blame-nan".into(),
            "--json".into(),
        ])
        .unwrap();
        assert_eq!(s1, PathBuf::from("scenes/demo.loft"));
        assert_eq!(a1["preview"], json!(true));
        assert_eq!(a1["out"], json!("out/p.webp"));
        assert_eq!(a1["samples"], json!(1));
        assert_eq!(a1["blame_nan"], json!(true));
        assert!(j1);

        // `--preview` immediately before `SCENE.loft` must NOT consume `SCENE.loft` as OUT.webp!
        let (s2, a2, j2) = parse_render_cli_args(&[
            "--preview".into(),
            "scenes/demo.loft".into(),
            "--json".into(),
        ])
        .unwrap();
        assert_eq!(s2, PathBuf::from("scenes/demo.loft"));
        assert_eq!(a2["preview"], json!(true));
        assert_eq!(a2["out"], json!("out/loft_tools/demo_preview.webp"));
        assert!(j2);
    }
}
