//! Single-session GPU capture tools: `render` (`still` / `aov` strip + Clay matcap / `sheet` / `sweep`) + `clip` (H.264 MP4) + automatic exposure audit.
use crate::dag::{Session, StepOutcome, StepSpec, parse_overrides};
use loft_cli::percentile_nearest_rank;
use loft_passes::emit::Aov;
use serde_json::{Value, json};
use std::{path::Path, process::Command};

fn parse_size(v: Option<&Value>, default: (u32, u32)) -> Result<(u32, u32), String> {
    let Some(s) = v.and_then(Value::as_str) else { return Ok(default); };
    let (w, h) = s.split_once('x').ok_or_else(|| format!("size `{s}` must be WxH"))?;
    let w = w.parse::<u32>().map_err(|_| format!("invalid width `{w}`"))?;
    let h = h.parse::<u32>().map_err(|_| format!("invalid height `{h}`"))?;
    if w == 0 || h == 0 { return Err("size must be positive".into()); }
    Ok((w, h))
}

fn exposure_stats(rgba: &[u8]) -> (f64, f64, f64, f64) {
    let n = (rgba.len() / 4).max(1);
    let (mut blown, mut crushed) = (0usize, 0usize);
    let mut hist = [0u32; 256];
    for px in rgba.as_chunks::<4>().0 {
        let r = px[0];
        let g = px[1];
        let b = px[2];
        let max_c = r.max(g).max(b);
        let luma = ((77u32 * u32::from(r) + 150u32 * u32::from(g) + 29u32 * u32::from(b)) >> 8) as usize;
        hist[luma.min(255)] += 1;
        if max_c >= 252 { blown += 1; }
        if max_c <= 3 { crushed += 1; }
    }
    let percentile = |frac: f64| -> f64 {
        let target = (n as f64 * frac) as u32;
        let mut acc = 0u32;
        for (i, &c) in hist.iter().enumerate() {
            acc += c;
            if acc >= target { return (i as f64 / 255.0 * 1000.0).round() / 1000.0; }
        }
        1.0
    };
    let blown_pct = (blown as f64 * 100.0 / n as f64 * 100.0).round() / 100.0;
    let crushed_pct = (crushed as f64 * 100.0 / n as f64 * 100.0).round() / 100.0;
    (percentile(0.50), percentile(0.95), blown_pct, crushed_pct)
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

/// Synthesizes a neutral ZBrush/Blender studio Clay Matcap directly from the GPU Normal AOV buffer.
fn clay_from_normal(normal_rgba: &[u8]) -> Vec<u8> {
    let mut out = vec![0u8; normal_rgba.len()];
    let key = [0.48f32, 0.72, 0.50];
    let fill = [-0.65f32, 0.25, 0.72];
    let rim = [-0.20f32, 0.55, -0.81];
    for (src, dst) in normal_rgba.as_chunks::<4>().0.iter().zip(out.as_chunks_mut::<4>().0.iter_mut()) {
        if src[0] == 0 && src[1] == 0 && src[2] == 0 {
            dst.copy_from_slice(&[24, 28, 36, 255]);
            continue;
        }
        let nx = f32::from(src[0]) / 127.5 - 1.0;
        let ny = f32::from(src[1]) / 127.5 - 1.0;
        let nz = f32::from(src[2]) / 127.5 - 1.0;
        let l = (nx * nx + ny * ny + nz * nz).sqrt().max(1e-5);
        let (nx, ny, nz) = (nx / l, ny / l, nz / l);
        let dk = (nx * key[0] + ny * key[1] + nz * key[2]).max(0.0);
        let df = (nx * fill[0] + ny * fill[1] + nz * fill[2]).max(0.0);
        let dr = (nx * rim[0] + ny * rim[1] + nz * rim[2]).max(0.0);
        let v = (0.14 + 0.66 * dk + 0.18 * df + 0.24 * dr * dr).clamp(0.0, 1.0);
        let g = (v.powf(1.0 / 2.2) * 255.0).round() as u8;
        dst[0] = g;
        dst[1] = (f32::from(g) * 0.98) as u8;
        dst[2] = (f32::from(g) * 0.94) as u8;
        dst[3] = 255;
    }
    out
}

fn blit_tile(canvas: &mut [u8], cw: u32, tile: &[u8], tw: u32, th: u32, ox: u32, oy: u32) {
    let row_bytes = (tw * 4) as usize;
    for y in 0..th {
        let src = (y * tw * 4) as usize;
        let dst = (((oy + y) * cw + ox) * 4) as usize;
        canvas[dst..dst + row_bytes].copy_from_slice(&tile[src..src + row_bytes]);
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

fn render_one(
    session: &mut Session,
    scene: &Path,
    overrides: &[(String, f64)],
    aov: Aov,
    size: (u32, u32),
    t: f32,
    live: &[(String, f32)],
) -> Result<(Vec<u8>, Option<f64>), String> {
    let (entry, loaded) = session.load(scene, overrides, aov, size)?;
    for (name, val) in live {
        let key = loft_passes::param_key(&entry.compiled.modules, name)
            .map_err(|d| format!("live param `{name}`: {}", d.msg))?;
        let word = entry.compiled.prog().param_word(&key)
            .ok_or_else(|| format!("no live scalar param `{name}`"))?;
        loaded.set_param_word(word, *val)?;
    }
    let gpu = session.gpu()?;
    loaded.frame(gpu, t);
    let gpu_ms = loaded.gpu_timing(gpu)?.map(|tm| tm.gpu_ms);
    let pixels = loaded.pixels(gpu)?;
    Ok((pixels, gpu_ms))
}

pub fn run_render(session: &mut Session, scene: &Path, step: &StepSpec) -> Result<StepOutcome, String> {
    let out_rel = step.args.get("out").and_then(Value::as_str).map(str::to_owned)
        .unwrap_or_else(|| format!("{}.png", step.id));
    let out_path = session.resolve_out(&out_rel);
    let overrides = step.args.get("set").map(parse_overrides).unwrap_or_default();
    let live_base = parse_live(step.args.get("live"));
    let t = step.args.get("t").and_then(Value::as_f64).unwrap_or(0.0) as f32;
    let max_blown = step.args.get("max_blown_white_pct").and_then(Value::as_f64);

    // Mode 1: AOV strip (`args.aov`: ["clay", "normal", "albedo", "beauty"])
    if let Some(channels) = step.args.get("aov").and_then(Value::as_array) {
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
                let (n_px, ms) = render_one(session, scene, &overrides, Aov::Normal, size, t, &live_base)?;
                (clay_from_normal(&n_px), ms, None)
            } else if name == "silhouette" {
                let (n_px, ms) = render_one(session, scene, &overrides, Aov::Normal, size, t, &live_base)?;
                let (sil, fill) = silhouette_from_normal(&n_px);
                (sil, ms, Some(fill))
            } else {
                let aov: Aov = name.parse().map_err(|e: &str| e.to_owned())?;
                let (px, ms) = render_one(session, scene, &overrides, aov, size, t, &live_base)?;
                (px, ms, None)
            };
            let (p50, p95, blown, crushed) = exposure_stats(&px);
            if name == "beauty" { beauty_blown = blown; }
            ch_stats.push(json!({ "channel": name, "gpu_ms": ms, "p50_luma": p50, "p95_luma": p95, "blown_white_pct": blown, "crushed_black_pct": crushed, "silhouette_fill_pct": fill_pct }));
            blit_tile(&mut canvas, cw, &px, size.0, size.1, i as u32 * size.0, 0);
        }
        loft_cli::write_png(&out_path, (cw, size.1), &canvas)?;
        let fail = max_blown.is_some_and(|cap| beauty_blown > cap);
        return Ok(StepOutcome {
            id: step.id.clone(), tool: step.tool.clone(),
            status: if fail { "fail" } else { "ok" }.into(), elapsed_ms: 0.0,
            artifacts: vec![out_path.display().to_string()],
            metrics: json!({ "mode": "aov", "size": [cw, size.1], "channels": ch_stats }),
            message: fail.then(|| format!("beauty blown_white_pct {beauty_blown:.2}% > max {max_blown:?}%")),
        });
    }

    // Mode 2: Parameter sweep contact sheet (`args.sweep`: { "param_a": [...], "param_b": [...] })
    if let Some(sweep_obj) = step.args.get("sweep").and_then(Value::as_object) {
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
                let mut live = vec![(axes[0].0.clone(), axes[0].1[c as usize])];
                if axes.len() == 2 { live.push((axes[1].0.clone(), axes[1].1[r as usize])); }
                let (px, ms) = render_one(session, scene, &overrides, Aov::Beauty, size, t, &live)?;
                let (p50, p95, blown, crushed) = exposure_stats(&px);
                cells.push(json!({ "row": r, "col": c, "params": live, "gpu_ms": ms, "p50_luma": p50, "p95_luma": p95, "blown_white_pct": blown, "crushed_black_pct": crushed }));
                blit_tile(&mut canvas, cw, &px, size.0, size.1, c * size.0, r * size.1);
            }
        }
        loft_cli::write_png(&out_path, (cw, ch), &canvas)?;
        return Ok(StepOutcome {
            id: step.id.clone(), tool: step.tool.clone(), status: "ok".into(), elapsed_ms: 0.0,
            artifacts: vec![out_path.display().to_string()],
            metrics: json!({ "mode": "sweep", "grid": [rows, cols], "size": [cw, ch], "cells": cells }),
            message: None,
        });
    }

    // Mode 3: Multi-view contact sheet (`args.sheet`: [{ t, set, clay? }, ...])
    if let Some(views) = step.args.get("sheet").and_then(Value::as_array) {
        let size = parse_size(step.args.get("size"), (640, 360))?;
        let n = views.len() as u32;
        if n == 0 { return Err("sheet view list must be empty".into()); }
        let cols = if n <= 2 { n } else { 2 };
        let rows = n.div_ceil(cols);
        let (cw, ch) = (size.0 * cols, size.1 * rows);
        let mut canvas = vec![0u8; (cw * ch * 4) as usize];
        let mut view_stats = Vec::new();
        for (i, v) in views.iter().enumerate() {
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
            let (px, ms) = if clay {
                let (n_px, ms) = render_one(session, scene, &vov, Aov::Normal, size, vt, &vlive)?;
                (clay_from_normal(&n_px), ms)
            } else {
                render_one(session, scene, &vov, Aov::Beauty, size, vt, &vlive)?
            };
            let (p50, p95, blown, crushed) = exposure_stats(&px);
            view_stats.push(json!({ "index": i, "t": vt, "clay": clay, "gpu_ms": ms, "p50_luma": p50, "p95_luma": p95, "blown_white_pct": blown, "crushed_black_pct": crushed }));
            blit_tile(&mut canvas, cw, &px, size.0, size.1, (i as u32 % cols) * size.0, (i as u32 / cols) * size.1);
        }
        loft_cli::write_png(&out_path, (cw, ch), &canvas)?;
        return Ok(StepOutcome {
            id: step.id.clone(), tool: step.tool.clone(), status: "ok".into(), elapsed_ms: 0.0,
            artifacts: vec![out_path.display().to_string()],
            metrics: json!({ "mode": "sheet", "grid": [rows, cols], "size": [cw, ch], "views": view_stats }),
            message: None,
        });
    }

    // Mode 4: Single still frame + automatic exposure audit!
    let size = parse_size(step.args.get("size"), (1280, 720))?;
    let clay = step.args.get("clay").and_then(Value::as_bool).unwrap_or(false);
    let (px, ms) = if clay {
        let (n_px, ms) = render_one(session, scene, &overrides, Aov::Normal, size, t, &live_base)?;
        (clay_from_normal(&n_px), ms)
    } else {
        render_one(session, scene, &overrides, Aov::Beauty, size, t, &live_base)?
    };
    let (p50, p95, blown, crushed) = exposure_stats(&px);
    loft_cli::write_png(&out_path, size, &px)?;
    let fail = max_blown.is_some_and(|cap| blown > cap);
    Ok(StepOutcome {
        id: step.id.clone(), tool: step.tool.clone(),
        status: if fail { "fail" } else { "ok" }.into(), elapsed_ms: 0.0,
        artifacts: vec![out_path.display().to_string()],
        metrics: json!({ "mode": "still", "size": [size.0, size.1], "t": t, "gpu_ms": ms, "p50_luma": p50, "p95_luma": p95, "blown_white_pct": blown, "crushed_black_pct": crushed }),
        message: fail.then(|| format!("blown_white_pct {blown:.2}% > max_blown_white_pct {max_blown:?}%")),
    })
}

pub fn run_clip(session: &mut Session, scene: &Path, step: &StepSpec) -> Result<StepOutcome, String> {
    let out_rel = step.args.get("out").and_then(Value::as_str).map(str::to_owned)
        .unwrap_or_else(|| format!("{}.mp4", step.id));
    let out_path = session.resolve_out(&out_rel);
    let size = parse_size(step.args.get("size"), (1280, 720))?;
    let frames = step.args.get("frames").and_then(Value::as_u64).unwrap_or(90) as u32;
    let fps = step.args.get("fps").and_then(Value::as_f64).unwrap_or(30.0);
    let start = step.args.get("start").and_then(Value::as_f64).unwrap_or(0.0);
    let overrides = step.args.get("set").map(parse_overrides).unwrap_or_default();
    let live_base = parse_live(step.args.get("live"));

    let stage = tempfile::tempdir().map_err(|e| e.to_string())?;
    let mut times = Vec::with_capacity(frames as usize);
    let (mut max_blown, mut sum_p50) = (0.0f64, 0.0f64);

    let (entry, loaded) = session.load(scene, &overrides, Aov::Beauty, size)?;
    for (name, val) in &live_base {
        let key = loft_passes::param_key(&entry.compiled.modules, name)
            .map_err(|d| format!("live param `{name}`: {}", d.msg))?;
        let word = entry.compiled.prog().param_word(&key)
            .ok_or_else(|| format!("no live scalar param `{name}`"))?;
        loaded.set_param_word(word, *val)?;
    }
    // Auto-capture 8 evenly spaced frames into a mandatory 4x2 contact-sheet filmstrip PNG!
    let strip_slots = 8u32;
    let (tw, th) = ((size.0 / 2).max(160), (size.1 / 2).max(90));
    let (sw, sh) = (tw * 4, th * 2);
    let mut filmstrip = vec![0u8; (sw * sh * 4) as usize];
    let mut strip_idx = 0u32;
    for i in 0..frames {
        let t = (start + f64::from(i) / fps) as f32;
        let gpu = session.gpu()?;
        loaded.frame(gpu, t);
        if let Some(tm) = loaded.gpu_timing(gpu)? { times.push(tm.gpu_ms); }
        let px = loaded.pixels(gpu)?;
        let target_frame = if frames <= strip_slots { i } else { (strip_idx * (frames - 1)) / (strip_slots - 1) };
        if strip_idx < strip_slots && i == target_frame {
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
            blit_tile(&mut filmstrip, sw, &tile, tw, th, (strip_idx % 4) * tw, (strip_idx / 4) * th);
            strip_idx += 1;
        }
        if i == 0 || i == frames / 2 || i + 1 == frames {
            let (p50, _, blown, _) = exposure_stats(&px);
            max_blown = max_blown.max(blown);
            sum_p50 += p50;
        }
        loft_cli::write_png(&stage.path().join(format!("frame_{i:04}.png")), size, &px)?;
    }

    if let Some(parent) = out_path.parent() {
        std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    let strip_path = out_path.with_file_name(format!(
        "{}_filmstrip.png",
        out_path.file_stem().and_then(|s| s.to_str()).unwrap_or("clip")
    ));
    loft_cli::write_png(&strip_path, (sw, sh), &filmstrip)?;
    let status = Command::new("ffmpeg")
        .args(["-y", "-nostdin", "-v", "error", "-framerate", &fps.to_string(), "-i"])
        .arg(stage.path().join("frame_%04d.png"))
        .args(["-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "17", "-movflags", "+faststart"])
        .arg(&out_path)
        .status()
        .map_err(|e| format!("ffmpeg: {e}"))?;
    if !status.success() { return Err(format!("ffmpeg failed: {status}")); }

    times.sort_by(f64::total_cmp);
    let p50_ms = (!times.is_empty()).then(|| percentile_nearest_rank(&times, 0.5));
    let p95_ms = (!times.is_empty()).then(|| percentile_nearest_rank(&times, 0.95));
    Ok(StepOutcome {
        id: step.id.clone(), tool: step.tool.clone(), status: "ok".into(), elapsed_ms: 0.0,
        artifacts: vec![out_path.display().to_string(), strip_path.display().to_string()],
        metrics: json!({
            "frames": frames, "fps": fps, "size": [size.0, size.1],
            "p50_ms": p50_ms, "p95_ms": p95_ms,
            "filmstrip": strip_path.display().to_string(),
            "sample_max_blown_white_pct": max_blown, "sample_avg_p50_luma": (sum_p50 / 3.0 * 1000.0).round() / 1000.0,
        }),
        message: None,
    })
}

/// Click-to-3D Surface Picker: unprojects `(u, v)` image queries via the GPU `DepthBuf` + `Normal` AOV.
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

    let (entry, loaded) = session.load(scene, &overrides, Aov::Normal, size)?;
    for (name, val) in &live {
        let key = loft_passes::param_key(&entry.compiled.modules, name)
            .map_err(|d| format!("live param `{name}`: {}", d.msg))?;
        let word = entry.compiled.prog().param_word(&key)
            .ok_or_else(|| format!("no live scalar param `{name}`"))?;
        loaded.set_param_word(word, *val)?;
    }
    let gpu = session.gpu()?;
    loaded.frame(gpu, t);
    let normals = loaded.pixels(gpu)?;
    let (_, depth_bytes) = loaded.picture_planes(gpu)?;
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
        let hit = depth.is_finite() && depth < 0.99999 && !(nr == 0 && ng == 0 && nb == 0);
        if hit {
            let uc = (px as f32 + 0.5) / w as f32;
            let vc = (py as f32 + 0.5) / h as f32;
            let p = loaded.unproject(t, uc, vc, depth);
            let nx = f32::from(nr) / 127.5 - 1.0;
            let ny = f32::from(ng) / 127.5 - 1.0;
            let nz = f32::from(nb) / 127.5 - 1.0;
            let nl = (nx * nx + ny * ny + nz * nz).sqrt().max(1e-5);
            let r4 = |x: f32| (f64::from(x) * 1e4).round() / 1e4;
            out.push(json!({
                "u": r4(u_norm), "v": r4(v_norm), "px": [px, py], "hit": true,
                "p": [r4(p[0]), r4(p[1]), r4(p[2])],
                "n": [r4(nx / nl), r4(ny / nl), r4(nz / nl)],
                "depth": r4(depth),
            }));
        } else {
            out.push(json!({ "u": raw_u, "v": raw_v, "px": [px, py], "hit": false }));
        }
    }
    Ok(json!({ "t": t, "size": [w, h], "picks": out }))
}
