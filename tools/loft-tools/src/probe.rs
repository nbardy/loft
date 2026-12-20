//! Layer 3 Domain Invariant Probe Runner (`loft-tools probe <reciprocity|white_furnace|audio_qa> SCENE.loft [--json]`).
//! Runs physical invariant checks matching `stdlib/probes/{reciprocity,white_furnace,audio_qa}.loft`
//! directly from GPU table dumps, rendered frames, or audio streams with pass/fail verdicts and JSON output.

use crate::{
    dag::{Session, StepOutcome, StepSpec, Warnings, parse_overrides, resolve_omit_waves},
    dump::frame_audio_slice,
    nan_blame,
};
use serde_json::{Value, json};
use std::{
    f64::consts::PI,
    fs,
    path::{Path, PathBuf},
};

pub const USAGE: &str = "loft-tools probe <reciprocity|white_furnace|audio_qa> SCENE.loft|AUDIO.wav [--json]
  reciprocity options:   [--table NAME] [--param swap_pq] [--idx-p N] [--idx-q N] [--mode F] [--tol 1e-4]
  white_furnace options: [--table NAME] [--size 256x256] [--t S] [--min-e 0.90] [--max-e 1.01]
  audio_qa options:      [--audio-table NAME] [--frames 24] [--fps 24] [--rate 48000] [--channels 2]
                         [--max-true-peak-db -0.3] [--max-dc-db -40.0] [--min-lufs -24.0] [--max-lufs -12.0]
                         [--max-tick-spur-db 12.0]
  common options:        [--set K=V] [--live K=V]";

// Canonical Layer 3 thresholds aligned verbatim with `stdlib/probes/{reciprocity,white_furnace,audio_qa}.loft`.
pub const DEFAULT_RECIPROCITY_TOL: f64 = 1.0e-4;
pub const WHITE_FURNACE_MIN: f64 = 0.90;
pub const WHITE_FURNACE_MAX: f64 = 1.01;
pub const AUDIO_TRUE_PEAK_MAX_DB: f64 = -0.3;
pub const AUDIO_DC_MAX_DB: f64 = -40.0;
pub const AUDIO_LUFS_TARGET_LO: f64 = -24.0;
pub const AUDIO_LUFS_TARGET_HI: f64 = -12.0;
pub const AUDIO_TICK_SPUR_MAX_DB: f64 = 12.0;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ProbeKind {
    Reciprocity,
    WhiteFurnace,
    AudioQa,
}

impl ProbeKind {
    pub fn parse(s: &str) -> Result<Self, String> {
        match s {
            "reciprocity" => Ok(Self::Reciprocity),
            "white_furnace" | "white-furnace" => Ok(Self::WhiteFurnace),
            "audio_qa" | "audio-qa" => Ok(Self::AudioQa),
            other => Err(format!(
                "unknown probe `{other}` (expected: reciprocity, white_furnace, audio_qa)"
            )),
        }
    }

    pub fn name(self) -> &'static str {
        match self {
            Self::Reciprocity => "reciprocity",
            Self::WhiteFurnace => "white_furnace",
            Self::AudioQa => "audio_qa",
        }
    }
}

fn r4(v: f64) -> f64 {
    (v * 1e4).round() / 1e4
}
fn r6(v: f64) -> f64 {
    (v * 1e6).round() / 1e6
}

fn parse_size_str(s: &str) -> Result<(u32, u32), String> {
    let (w, h) = s
        .split_once('x')
        .ok_or_else(|| format!("size `{s}` must be WxH"))?;
    let w = w.parse::<u32>().map_err(|_| format!("invalid width `{w}`"))?;
    let h = h
        .parse::<u32>()
        .map_err(|_| format!("invalid height `{h}`"))?;
    if w == 0 || h == 0 {
        return Err("size must be positive".into());
    }
    Ok((w, h))
}

fn parse_live_map(v: Option<&Value>) -> Vec<(String, f32)> {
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

fn has_live_param(entry: &crate::dag::CompiledEntry, name: &str) -> Option<usize> {
    let prog = entry.compiled.prog();
    let key = loft_passes::param_key(&entry.compiled.modules, name).ok()?;
    prog.param_word(&key)
}

// ---- Probe 1: Optical & Volumetric Reciprocity ----

#[derive(Clone, Debug)]
pub struct ReciprocityMetrics {
    pub pass: bool,
    pub finite: bool,
    pub non_zero: bool,
    pub max_rel_asym: f64,
    pub max_abs_asym: f64,
    pub tol: f64,
    pub pairs_checked: usize,
    pub f_pq: Vec<f64>,
    pub f_qp: Vec<f64>,
    pub detail: String,
}

pub fn evaluate_reciprocity_vectors(f_pq: &[f32], f_qp: &[f32], tol: f64) -> ReciprocityMetrics {
    let n = f_pq.len().min(f_qp.len());
    if n == 0 {
        return ReciprocityMetrics {
            pass: false,
            finite: true,
            non_zero: false,
            max_rel_asym: f64::INFINITY,
            max_abs_asym: f64::INFINITY,
            tol,
            pairs_checked: 0,
            f_pq: vec![],
            f_qp: vec![],
            detail: "no reciprocity probe channels available".into(),
        };
    }
    let finite = f_pq[..n].iter().chain(&f_qp[..n]).all(|v| v.is_finite());
    if !finite {
        return ReciprocityMetrics {
            pass: false,
            finite: false,
            non_zero: false,
            max_rel_asym: 0.0,
            max_abs_asym: 0.0,
            tol,
            pairs_checked: n,
            f_pq: vec![],
            f_qp: vec![],
            detail: "non-finite fluence sample encountered in reciprocity probe".into(),
        };
    }
    let mut max_abs = 0.0f64;
    let mut max_rel = 0.0f64;
    let mut peak_mag = 0.0f64;
    let mut pq_out = Vec::with_capacity(n);
    let mut qp_out = Vec::with_capacity(n);
    for i in 0..n {
        let a = f64::from(f_pq[i]);
        let b = f64::from(f_qp[i]);
        pq_out.push(r6(a));
        qp_out.push(r6(b));
        let mag = a.abs().max(b.abs());
        peak_mag = peak_mag.max(mag);
        let abs_d = (a - b).abs();
        let rel_d = abs_d / mag.max(1.0e-6);
        max_abs = max_abs.max(abs_d);
        max_rel = max_rel.max(rel_d);
    }
    let non_zero = peak_mag > 1.0e-6;
    let pass = finite && non_zero && max_rel <= tol;
    let detail = if !non_zero {
        "zero transport energy between probe points p and q".into()
    } else if pass {
        format!("reciprocity holds: max_rel_asym={max_rel:.3e} <= tol={tol:.3e}")
    } else {
        format!("reciprocity violated: max_rel_asym={max_rel:.3e} > tol={tol:.3e}")
    };
    ReciprocityMetrics {
        pass,
        finite,
        non_zero,
        max_rel_asym: max_rel,
        max_abs_asym: max_abs,
        tol,
        pairs_checked: n,
        f_pq: pq_out,
        f_qp: qp_out,
        detail,
    }
}

fn evaluate_reciprocity_table_pairs(vals: &[f32], stride_words: usize, tol: f64) -> ReciprocityMetrics {
    if vals.iter().any(|v| !v.is_finite()) {
        return ReciprocityMetrics {
            pass: false,
            finite: false,
            non_zero: false,
            max_rel_asym: 0.0,
            max_abs_asym: 0.0,
            tol,
            pairs_checked: 0,
            f_pq: vec![],
            f_qp: vec![],
            detail: "non-finite value in reciprocity probe table".into(),
        };
    }
    // Check square N x N scalar transport matrix when stride_words == 1.
    if stride_words == 1 {
        let n = (vals.len() as f64).sqrt().round() as usize;
        if n >= 2 && n * n == vals.len() {
            let (mut max_abs, mut max_rel, mut peak_mag, mut checked) = (0.0f64, 0.0f64, 0.0f64, 0usize);
            for i in 0..n {
                for j in (i + 1)..n {
                    let a = f64::from(vals[i * n + j]);
                    let b = f64::from(vals[j * n + i]);
                    let mag = a.abs().max(b.abs());
                    if mag <= 1.0e-9 {
                        continue;
                    }
                    checked += 1;
                    peak_mag = peak_mag.max(mag);
                    let abs_d = (a - b).abs();
                    max_abs = max_abs.max(abs_d);
                    max_rel = max_rel.max(abs_d / mag.max(1.0e-6));
                }
            }
            let non_zero = checked > 0 && peak_mag > 1.0e-6;
            let pass = non_zero && max_rel <= tol;
            return ReciprocityMetrics {
                pass,
                finite: true,
                non_zero,
                max_rel_asym: max_rel,
                max_abs_asym: max_abs,
                tol,
                pairs_checked: checked,
                f_pq: vec![],
                f_qp: vec![],
                detail: format!("matrix {n}x{n}: checked {checked} pairs, max_rel_asym={max_rel:.3e}"),
            };
        }
    }
    // Check `ReciprocityReport { asym, tol, passed }` (stride 3) or `(f_pq, f_qp, ...)` pair rows.
    if stride_words == 3 && vals.len() >= 3 {
        let asym = f64::from(vals[0]);
        let row_tol = if vals[1] > 0.0 { f64::from(vals[1]) } else { tol };
        let pass = asym <= row_tol && vals[2] >= 0.5;
        return ReciprocityMetrics {
            pass,
            finite: true,
            non_zero: true,
            max_rel_asym: asym,
            max_abs_asym: asym,
            tol: row_tol,
            pairs_checked: 1,
            f_pq: vec![],
            f_qp: vec![],
            detail: format!("ReciprocityReport: asym={asym:.3e}, tol={row_tol:.3e}"),
        };
    }
    if stride_words >= 2 {
        let mut f_pq = Vec::new();
        let mut f_qp = Vec::new();
        for row in vals.chunks_exact(stride_words) {
            if row[0].abs().max(row[1].abs()) > 1.0e-9 {
                f_pq.push(row[0]);
                f_qp.push(row[1]);
            }
        }
        return evaluate_reciprocity_vectors(&f_pq, &f_qp, tol);
    }
    evaluate_reciprocity_vectors(&[], &[], tol)
}

fn find_brightest_row(vals: &[f32], stride: usize) -> Option<usize> {
    if stride == 0 || vals.len() < stride {
        return None;
    }
    let ch = stride.min(3);
    vals.chunks_exact(stride)
        .enumerate()
        .max_by(|(_, a), (_, b)| {
            let sa: f32 = a[..ch].iter().map(|v| v.abs()).sum();
            let sb: f32 = b[..ch].iter().map(|v| v.abs()).sum();
            sa.total_cmp(&sb)
        })
        .map(|(idx, _)| idx)
}

fn run_reciprocity(
    session: &mut Session,
    scene: &Path,
    args: &Value,
    overrides: &[(String, f64)],
    live_base: &[(String, f32)],
) -> Result<(bool, Value, Option<String>), String> {
    let tol = args
        .get("tol")
        .and_then(Value::as_f64)
        .unwrap_or(DEFAULT_RECIPROCITY_TOL);
    let swap_param = args
        .get("param")
        .and_then(Value::as_str)
        .unwrap_or("swap_pq");
    let explicit_table = args.get("table").and_then(Value::as_str);
    let explicit_idx_p = args.get("idx_p").and_then(Value::as_u64).map(|n| n as usize);
    let explicit_idx_q = args.get("idx_q").and_then(Value::as_u64).map(|n| n as usize);
    let explicit_mode = args.get("mode").and_then(Value::as_f64).map(|v| v as f32);
    let t = args.get("t").and_then(Value::as_f64).unwrap_or(0.0) as f32;

    let (entry, loaded) = session.load_fresh_schedule(scene, overrides, (64, 64))?;
    let mut warnings = Warnings::default();
    let base_words = warnings.live_words(&entry, live_base)?;
    let table_names = loaded.table_names();
    let target_table = explicit_table
        .map(str::to_owned)
        .or_else(|| {
            [
                "RhrcFluence",
                "ReciprocityReport",
                "ReciprocityOut",
                "Reciprocity",
                "ProbeOut",
                "TransportMatrix",
                "Fluence",
            ]
            .into_iter()
            .find(|cand| table_names.iter().any(|t| t == cand))
            .map(str::to_owned)
        })
        .ok_or_else(|| {
            format!(
                "reciprocity probe found no candidate table (available: {}); pass --table NAME",
                table_names.join(", ")
            )
        })?;
    let stride_words = entry
        .program
        .compute
        .tables
        .get(&target_table)
        .and_then(|id| entry.program.compute.bundle.tables.iter().find(|t| t.id == *id))
        .map_or(1usize, |d| (d.stride_bytes / 4).max(1) as usize);

    let swap_word = has_live_param(&entry, swap_param)
        .or_else(|| (swap_param == "swap_pq").then(|| has_live_param(&entry, "swap")).flatten());

    if let Some(sw) = swap_word {
        let mode_word = if explicit_mode.is_some()
            || (target_table == "RhrcFluence" && !live_base.iter().any(|(k, _)| k == "mode"))
        {
            has_live_param(&entry, "mode")
        } else {
            None
        };
        let mode_val = explicit_mode.unwrap_or(3.0);

        // Pass A: swap = 0.0
        for &(w, v) in &base_words {
            loaded.set_param_word(w, v)?;
        }
        if let Some(mw) = mode_word {
            loaded.set_param_word(mw, mode_val)?;
        }
        loaded.set_param_word(sw, 0.0)?;
        let (buf0, emit0) = {
            let gpu = session.gpu()?;
            loaded.try_frame_samples(gpu, t, 1)?;
            let b0 = loaded.read_table_f32(gpu, &target_table)?;
            let e0 = loaded
                .read_table_f32(gpu, "RhrcEmit")
                .or_else(|_| loaded.read_table_f32(gpu, "RhrcScene"))
                .ok();
            (b0, e0)
        };

        // Pass B: fresh schedule instance with swap = 1.0
        let (_, loaded_b) = session.load_fresh_schedule(scene, overrides, (64, 64))?;
        for &(w, v) in &base_words {
            loaded_b.set_param_word(w, v)?;
        }
        if let Some(mw) = mode_word {
            loaded_b.set_param_word(mw, mode_val)?;
        }
        loaded_b.set_param_word(sw, 1.0)?;
        let (buf1, emit1) = {
            let gpu = session.gpu()?;
            loaded_b.try_frame_samples(gpu, t, 1)?;
            let b1 = loaded_b.read_table_f32(gpu, &target_table)?;
            let e1 = loaded_b
                .read_table_f32(gpu, "RhrcEmit")
                .or_else(|_| loaded_b.read_table_f32(gpu, "RhrcScene"))
                .ok();
            (b1, e1)
        };

        let n_rows = buf0.len() / stride_words;
        let (idx_p, idx_q) = if let (Some(p), Some(q)) = (explicit_idx_p, explicit_idx_q) {
            (p, q)
        } else if target_table == "RhrcFluence" && n_rows == 65536 {
            // Canonical R-HRC N=256 mode=3 probe points p=(64,96) and q=(192,160).
            (24640usize, 41152usize)
        } else if let (Some(e0), Some(e1)) = (emit0.as_deref(), emit1.as_deref()) {
            let p = find_brightest_row(e0, stride_words).unwrap_or(0);
            let q = find_brightest_row(e1, stride_words).unwrap_or(1.min(n_rows.saturating_sub(1)));
            (p, q)
        } else {
            (0usize, 1.min(n_rows.saturating_sub(1)))
        };

        if idx_p >= n_rows || idx_q >= n_rows {
            return Err(format!(
                "reciprocity probe indices ({idx_p}, {idx_q}) exceed table `{target_table}` rows ({n_rows})"
            ));
        }
        let ch = stride_words.min(3);
        let f_pq = &buf0[idx_q * stride_words..idx_q * stride_words + ch];
        let f_qp = &buf1[idx_p * stride_words..idx_p * stride_words + ch];
        let res = evaluate_reciprocity_vectors(f_pq, f_qp, tol);
        let metrics = json!({
            "probe": "reciprocity",
            "mode": "swap_param",
            "pass": res.pass,
            "finite": res.finite,
            "non_zero": res.non_zero,
            "table": target_table,
            "swap_param": swap_param,
            "idx_p": idx_p,
            "idx_q": idx_q,
            "f_pq": res.f_pq,
            "f_qp": res.f_qp,
            "max_abs_asym": res.max_abs_asym,
            "max_rel_asym": res.max_rel_asym,
            "tol": res.tol,
            "detail": res.detail,
        });
        let msg = (!res.pass).then_some(res.detail);
        return Ok((res.pass, metrics, msg));
    }

    // Direct single-run probe table mode (e.g., `ReciprocityReport`, pair table, or transport matrix).
    for &(w, v) in &base_words {
        loaded.set_param_word(w, v)?;
    }
    let vals = {
        let gpu = session.gpu()?;
        loaded.try_frame_samples(gpu, t, 1)?;
        loaded.read_table_f32(gpu, &target_table)?
    };
    let res = evaluate_reciprocity_table_pairs(&vals, stride_words, tol);
    let metrics = json!({
        "probe": "reciprocity",
        "mode": "table",
        "pass": res.pass,
        "finite": res.finite,
        "non_zero": res.non_zero,
        "table": target_table,
        "pairs_checked": res.pairs_checked,
        "max_abs_asym": res.max_abs_asym,
        "max_rel_asym": res.max_rel_asym,
        "tol": res.tol,
        "detail": res.detail,
    });
    let msg = (!res.pass).then_some(res.detail);
    Ok((res.pass, metrics, msg))
}

// ---- Probe 2: White-Furnace Energy Conservation ----

fn srgb_to_linear(u: u8) -> f64 {
    let x = f64::from(u) / 255.0;
    if x <= 0.04045 {
        x / 12.92
    } else {
        ((x + 0.055) / 1.055).powf(2.4)
    }
}

#[derive(Clone, Debug)]
pub struct WhiteFurnaceMetrics {
    pub pass: bool,
    pub finite: bool,
    pub samples: usize,
    pub e_min: f64,
    pub e_mean: f64,
    pub e_max: f64,
    pub min_e: f64,
    pub max_e: f64,
    pub detail: String,
}

pub fn evaluate_white_furnace_samples(samples: &[f64], min_e: f64, max_e: f64) -> WhiteFurnaceMetrics {
    if samples.is_empty() {
        return WhiteFurnaceMetrics {
            pass: false,
            finite: true,
            samples: 0,
            e_min: 0.0,
            e_mean: 0.0,
            e_max: 0.0,
            min_e,
            max_e,
            detail: "no white-furnace samples measured".into(),
        };
    }
    if samples.iter().any(|v| !v.is_finite()) {
        return WhiteFurnaceMetrics {
            pass: false,
            finite: false,
            samples: samples.len(),
            e_min: 0.0,
            e_mean: 0.0,
            e_max: 0.0,
            min_e,
            max_e,
            detail: "non-finite energy sample in white-furnace probe".into(),
        };
    }
    let mut e_min = f64::INFINITY;
    let mut e_max = f64::NEG_INFINITY;
    let mut sum = 0.0f64;
    for &e in samples {
        e_min = e_min.min(e);
        e_max = e_max.max(e);
        sum += e;
    }
    let e_mean = sum / samples.len() as f64;
    let pass = e_min >= min_e && e_max <= max_e;
    let detail = if pass {
        format!(
            "white-furnace energy conserved: E in [{e_min:.4}, {e_max:.4}] (mean {e_mean:.4}) within [{min_e:.2}, {max_e:.2}]"
        )
    } else if e_max > max_e {
        format!("white-furnace energy GAIN violation: max E={e_max:.4} > {max_e:.2}")
    } else {
        format!("white-furnace energy LOSS violation: min E={e_min:.4} < {min_e:.2}")
    };
    WhiteFurnaceMetrics {
        pass,
        finite: true,
        samples: samples.len(),
        e_min,
        e_mean,
        e_max,
        min_e,
        max_e,
        detail,
    }
}

fn run_white_furnace(
    session: &mut Session,
    scene: &Path,
    args: &Value,
    overrides: &[(String, f64)],
    live_base: &[(String, f32)],
) -> Result<(bool, Value, Option<String>), String> {
    let min_e = args
        .get("min_e")
        .and_then(Value::as_f64)
        .unwrap_or(WHITE_FURNACE_MIN);
    let max_e = args
        .get("max_e")
        .and_then(Value::as_f64)
        .unwrap_or(WHITE_FURNACE_MAX);
    let size = match args.get("size").and_then(Value::as_str) {
        Some(s) => parse_size_str(s)?,
        None => (256, 256),
    };
    let t = args.get("t").and_then(Value::as_f64).unwrap_or(0.0) as f32;
    let explicit_table = args.get("table").and_then(Value::as_str);

    let (entry, loaded) = session.load_fresh_schedule(scene, overrides, size)?;
    let mut warnings = Warnings::default();
    for (word, val) in warnings.live_words(&entry, live_base)? {
        loaded.set_param_word(word, val)?;
    }

    let table_names = loaded.table_names();
    let probe_table = explicit_table.map(str::to_owned).or_else(|| {
        [
            "WhiteFurnaceReport",
            "WhiteFurnaceOut",
            "FurnaceOut",
            "EnergyOut",
            "AlbedoIntegral",
            "ProbeOut",
        ]
        .into_iter()
        .find(|cand| table_names.iter().any(|n| n == cand))
        .map(str::to_owned)
    });

    if let Some(tbl) = probe_table {
        let stride_words = entry
            .program
            .compute
            .tables
            .get(&tbl)
            .and_then(|id| entry.program.compute.bundle.tables.iter().find(|t| t.id == *id))
            .map_or(1usize, |d| (d.stride_bytes / 4).max(1) as usize);
        let vals = {
            let gpu = session.gpu()?;
            loaded.try_frame_samples(gpu, t, 1)?;
            loaded.read_table_f32(gpu, &tbl)?
        };
        let energies: Vec<f64> = if tbl == "WhiteFurnaceReport" && stride_words == 3 {
            vals.as_chunks::<3>()
                .0
                .iter()
                .filter(|r| r[0].abs() > 0.0 || r[1] > 0.0 || r[2] > 0.0)
                .map(|r| f64::from(r[0]))
                .collect()
        } else if stride_words >= 3 {
            vals.chunks_exact(stride_words)
                .filter(|r| r[0].abs() + r[1].abs() + r[2].abs() > 1e-9)
                .map(|r| (f64::from(r[0]) + f64::from(r[1]) + f64::from(r[2])) / 3.0)
                .collect()
        } else {
            vals.iter()
                .copied()
                .filter(|v| !v.is_finite() || v.abs() > 1e-9)
                .map(f64::from)
                .collect()
        };
        let res = evaluate_white_furnace_samples(&energies, min_e, max_e);
        let metrics = json!({
            "probe": "white_furnace",
            "mode": "table",
            "table": tbl,
            "pass": res.pass,
            "finite": res.finite,
            "samples": res.samples,
            "e_min": r4(res.e_min),
            "e_mean": r4(res.e_mean),
            "e_max": r4(res.e_max),
            "bounds": [res.min_e, res.max_e],
            "detail": res.detail,
        });
        return Ok((res.pass, metrics, (!res.pass).then_some(res.detail)));
    }

    // Rendered image white-furnace mode: linearize foreground pixels and check reflectance energy.
    let (px, planes) = {
        let gpu = session.gpu()?;
        loaded.try_frame_samples(gpu, t, 1)?;
        let px = loaded.pixels(gpu)?;
        let pl = loaded.picture_planes(gpu).ok();
        (px, pl)
    };
    let mut energies = Vec::new();
    let chunks = px.as_chunks::<4>().0;
    if let Some((vis_bytes, depth_bytes)) = planes.as_ref() {
        let vis_c = vis_bytes.as_chunks::<4>().0;
        let dep_c = depth_bytes.as_chunks::<4>().0;
        for ((p, v), d) in chunks.iter().zip(vis_c).zip(dep_c) {
            let vis_id = u32::from_le_bytes(*v);
            let depth = f32::from_le_bytes(*d);
            if vis_id != u32::MAX && depth.is_finite() && depth < 0.99999 {
                let e = (srgb_to_linear(p[0]) + srgb_to_linear(p[1]) + srgb_to_linear(p[2])) / 3.0;
                energies.push(e);
            }
        }
    }
    if energies.is_empty() {
        for p in chunks {
            let e = (srgb_to_linear(p[0]) + srgb_to_linear(p[1]) + srgb_to_linear(p[2])) / 3.0;
            energies.push(e);
        }
    }
    // For rendered frames, check mean and p95/p05 energy so single-pixel anti-aliased silhouettes
    // don't false-fail the integral.
    energies.sort_by(f64::total_cmp);
    let n = energies.len().max(1);
    let p05 = energies[((n as f64 * 0.05) as usize).min(n - 1)];
    let p50 = energies[n / 2];
    let p95 = energies[((n as f64 * 0.95) as usize).min(n - 1)];
    let mean = energies.iter().sum::<f64>() / n as f64;
    let pass = mean >= min_e && mean <= max_e && p95 <= max_e;
    let detail = if pass {
        format!("rendered white-furnace mean={mean:.4} (p05={p05:.4}, p95={p95:.4}) within [{min_e:.2}, {max_e:.2}]")
    } else {
        format!("rendered white-furnace out of bounds: mean={mean:.4}, p95={p95:.4}, target=[{min_e:.2}, {max_e:.2}]")
    };
    let metrics = json!({
        "probe": "white_furnace",
        "mode": "frame",
        "size": [size.0, size.1],
        "pass": pass,
        "finite": true,
        "samples": energies.len(),
        "e_p05": r4(p05),
        "e_p50": r4(p50),
        "e_mean": r4(mean),
        "e_p95": r4(p95),
        "bounds": [min_e, max_e],
        "detail": detail,
    });
    Ok((pass, metrics, (!pass).then_some(detail)))
}

// ---- Probe 3: Audio QA (Pure-Rust True Peak, BS.1770 LUFS, DC Offset F44, Tick Spur F45) ----

#[derive(Clone, Debug)]
pub struct AudioQaThresholds {
    pub max_true_peak_db: f64,
    pub max_dc_db: f64,
    pub min_lufs: f64,
    pub max_lufs: f64,
    pub max_tick_spur_db: f64,
}

impl Default for AudioQaThresholds {
    fn default() -> Self {
        Self {
            max_true_peak_db: AUDIO_TRUE_PEAK_MAX_DB,
            max_dc_db: AUDIO_DC_MAX_DB,
            min_lufs: AUDIO_LUFS_TARGET_LO,
            max_lufs: AUDIO_LUFS_TARGET_HI,
            max_tick_spur_db: AUDIO_TICK_SPUR_MAX_DB,
        }
    }
}

#[derive(Clone, Debug)]
pub struct AudioQaMetrics {
    pub pass: bool,
    pub finite: bool,
    pub frames: usize,
    pub channels: u16,
    pub rate: u32,
    pub true_peak: f64,
    pub true_peak_dbtp: f64,
    pub sample_peak: f64,
    pub rms_dbfs: f64,
    pub lufs: Option<f64>,
    pub dc_offset: Vec<f64>,
    pub dc_db: f64,
    pub tick_spur_db: f64,
    pub max_step: f64,
    pub flat_top_clip_pct: f64,
    pub checks: Value,
    pub defects: Vec<String>,
}

fn db20(x: f64) -> f64 {
    20.0 * x.max(1.0e-12).log10()
}

struct Biquad {
    b0: f64,
    b1: f64,
    b2: f64,
    a1: f64,
    a2: f64,
    z1: f64,
    z2: f64,
}

impl Biquad {
    fn new(b0: f64, b1: f64, b2: f64, a1: f64, a2: f64) -> Self {
        Self { b0, b1, b2, a1, a2, z1: 0.0, z2: 0.0 }
    }

    fn process(&mut self, x: f64) -> f64 {
        let y = self.b0 * x + self.z1;
        self.z1 = self.b1 * x - self.a1 * y + self.z2;
        self.z2 = self.b2 * x - self.a2 * y;
        y
    }
}

fn k_weight_filters(rate: u32) -> (Biquad, Biquad) {
    if rate == 48000 {
        let shelf = Biquad::new(
            1.53512485958697,
            -2.69169618940638,
            1.19839281085285,
            -1.69065929318241,
            0.73248077421585,
        );
        let hp = Biquad::new(1.0, -2.0, 1.0, -1.99004745483398, 0.99007225036621);
        return (shelf, hp);
    }
    // General bilinear-transform BS.1770 K-weighting for arbitrary sample rates.
    let fs = f64::from(rate);
    let db_gain = 3.999843853973347_f64;
    let f0_s = 1681.974450955533_f64;
    let q_s = 0.7071752369554196_f64;
    let k_s = (PI * f0_s / fs).tan();
    let vh = 10.0_f64.powf(db_gain / 20.0);
    let vb = vh.powf(0.4996667741545416);
    let a0_s = 1.0 + k_s / q_s + k_s * k_s;
    let shelf = Biquad::new(
        (vh + vb * k_s / q_s + k_s * k_s) / a0_s,
        2.0 * (k_s * k_s - vh) / a0_s,
        (vh - vb * k_s / q_s + k_s * k_s) / a0_s,
        2.0 * (k_s * k_s - 1.0) / a0_s,
        (1.0 - k_s / q_s + k_s * k_s) / a0_s,
    );

    let f0_h = 38.13547087602444_f64;
    let q_h = 0.5003270373238773_f64;
    let k_h = (PI * f0_h / fs).tan();
    let a0_h = 1.0 + k_h / q_h + k_h * k_h;
    let hp = Biquad::new(
        1.0 / a0_h,
        -2.0 / a0_h,
        1.0 / a0_h,
        2.0 * (k_h * k_h - 1.0) / a0_h,
        (1.0 - k_h / q_h + k_h * k_h) / a0_h,
    );
    (shelf, hp)
}

/// 4x oversampled polyphase Blackman-windowed sinc true-peak estimator.
fn compute_true_peak(channels: &[Vec<f64>]) -> (f64, f64) {
    const TAPS: usize = 12;
    const HALF: i32 = 5;
    let kernels: [[f64; TAPS]; 3] = std::array::from_fn(|p_idx| {
        let frac = (p_idx + 1) as f64 * 0.25;
        let mut h = [0.0f64; TAPS];
        let mut sum = 0.0f64;
        for (i, slot) in h.iter_mut().enumerate() {
            let x = (i as i32 - HALF) as f64 - frac;
            let sinc = if x.abs() < 1e-12 {
                1.0
            } else {
                (PI * x).sin() / (PI * x)
            };
            let w_pos = (i as f64 + 0.5) / TAPS as f64;
            let win = 0.42 - 0.5 * (2.0 * PI * w_pos).cos() + 0.08 * (4.0 * PI * w_pos).cos();
            *slot = sinc * win;
            sum += *slot;
        }
        for slot in &mut h {
            *slot /= sum;
        }
        h
    });

    let mut sample_peak = 0.0f64;
    let mut true_peak = 0.0f64;
    for ch in channels {
        let n = ch.len();
        for (i, &s) in ch.iter().enumerate() {
            let a = s.abs();
            sample_peak = sample_peak.max(a);
            true_peak = true_peak.max(a);
            for kernel in &kernels {
                let mut acc = 0.0f64;
                for (k, &coef) in kernel.iter().enumerate() {
                    let idx = i as isize + (k as isize - HALF as isize);
                    if idx >= 0 && (idx as usize) < n {
                        acc += ch[idx as usize] * coef;
                    }
                }
                true_peak = true_peak.max(acc.abs());
            }
        }
    }
    (sample_peak, true_peak)
}

/// ITU-R BS.1770-4 gated integrated loudness in LUFS.
fn compute_integrated_lufs(channels: &[Vec<f64>], rate: u32) -> Option<f64> {
    let n = channels.first().map_or(0, Vec::len);
    if n == 0 || rate == 0 {
        return None;
    }
    let filtered: Vec<Vec<f64>> = channels
        .iter()
        .map(|ch| {
            let (mut shelf, mut hp) = k_weight_filters(rate);
            ch.iter().map(|&x| hp.process(shelf.process(x))).collect()
        })
        .collect();

    let block_len = ((u64::from(rate) * 4) / 10).max(1) as usize;
    let hop = (rate / 10).max(1) as usize;
    if n < block_len {
        let power: f64 = filtered
            .iter()
            .map(|ch| ch.iter().map(|x| x * x).sum::<f64>() / n as f64)
            .sum();
        if power <= 1e-18 {
            return None;
        }
        let lufs = -0.691 + 10.0 * power.log10();
        return (lufs > -70.0).then_some(lufs);
    }

    let mut block_powers = Vec::new();
    let mut start = 0usize;
    while start + block_len <= n {
        let power: f64 = filtered
            .iter()
            .map(|ch| ch[start..start + block_len].iter().map(|x| x * x).sum::<f64>() / block_len as f64)
            .sum();
        let l = -0.691 + 10.0 * power.max(1e-18).log10();
        if l > -70.0 {
            block_powers.push((power, l));
        }
        start += hop;
    }
    if block_powers.is_empty() {
        return None;
    }
    let abs_mean: f64 = block_powers.iter().map(|(p, _)| *p).sum::<f64>() / block_powers.len() as f64;
    let rel_thresh = -0.691 + 10.0 * abs_mean.max(1e-18).log10() - 10.0;
    let rel_powers: Vec<f64> = block_powers
        .iter()
        .filter(|(_, l)| *l > rel_thresh)
        .map(|(p, _)| *p)
        .collect();
    if rel_powers.is_empty() {
        return None;
    }
    let final_mean = rel_powers.iter().sum::<f64>() / rel_powers.len() as f64;
    Some(-0.691 + 10.0 * final_mean.max(1e-18).log10())
}

/// Frame-boundary discontinuity / tick-spur ratio in dB (`F45`): compares 2nd-difference curvature
/// straddling frame boundaries `k * block_frames` against the interior waveform curvature RMS.
fn compute_tick_spur_db(channels: &[Vec<f64>], block_frames: usize) -> f64 {
    let n = channels.first().map_or(0, Vec::len);
    if block_frames < 8 || n < block_frames * 2 {
        return 0.0;
    }
    let mut boundary_sq = 0.0f64;
    let mut boundary_cnt = 0usize;
    let mut interior_sq = 0.0f64;
    let mut interior_cnt = 0usize;

    for ch in channels {
        for i in 2..n {
            let d2 = ch[i] - 2.0 * ch[i - 1] + ch[i - 2];
            let sq = d2 * d2;
            let phase = i % block_frames;
            if phase == 0 || phase == 1 {
                boundary_sq += sq;
                boundary_cnt += 1;
            } else if phase >= 3 && phase + 2 < block_frames {
                interior_sq += sq;
                interior_cnt += 1;
            }
        }
    }
    if boundary_cnt == 0 || interior_cnt == 0 {
        return 0.0;
    }
    let b_rms = (boundary_sq / boundary_cnt as f64).sqrt();
    let i_rms = (interior_sq / interior_cnt as f64).sqrt();
    if b_rms <= 1.0e-7 {
        return 0.0;
    }
    db20(b_rms / i_rms.max(1.0e-7)).max(0.0)
}

pub fn analyze_audio_qa(
    interleaved: &[f32],
    rate: u32,
    channels: u16,
    block_frames: usize,
    thresholds: &AudioQaThresholds,
) -> AudioQaMetrics {
    let ch_count = usize::from(channels.max(1));
    let frames = interleaved.len() / ch_count;
    if frames == 0 || interleaved.iter().any(|v| !v.is_finite()) {
        let finite = interleaved.iter().all(|v| v.is_finite());
        let defect = if !finite {
            "NONFINITE_SAMPLES"
        } else {
            "EMPTY_AUDIO"
        };
        return AudioQaMetrics {
            pass: false,
            finite,
            frames,
            channels,
            rate,
            true_peak: 0.0,
            true_peak_dbtp: -240.0,
            sample_peak: 0.0,
            rms_dbfs: -240.0,
            lufs: None,
            dc_offset: vec![0.0; ch_count],
            dc_db: -240.0,
            tick_spur_db: 0.0,
            max_step: 0.0,
            flat_top_clip_pct: 0.0,
            checks: json!({ "finite": finite, "non_silent": false }),
            defects: vec![defect.into()],
        };
    }

    let mut per_ch = vec![Vec::with_capacity(frames); ch_count];
    for frame in interleaved.chunks_exact(ch_count) {
        for (c, &v) in frame.iter().enumerate() {
            per_ch[c].push(f64::from(v));
        }
    }

    let (sample_peak, true_peak) = compute_true_peak(&per_ch);
    let true_peak_dbtp = db20(true_peak);

    let mut sum_sq = 0.0f64;
    let mut dc_offset = Vec::with_capacity(ch_count);
    let mut max_dc = 0.0f64;
    let mut max_step = 0.0f64;
    let mut flat_top_max_pct = 0.0f64;
    for ch in &per_ch {
        let mean = ch.iter().sum::<f64>() / frames as f64;
        dc_offset.push(r6(mean));
        max_dc = max_dc.max(mean.abs());
        sum_sq += ch.iter().map(|x| x * x).sum::<f64>();
        for w in ch.windows(2) {
            max_step = max_step.max((w[1] - w[0]).abs());
        }
        if frames >= 3 && sample_peak > 0.975 {
            let mut clipped = vec![false; frames];
            for i in 0..frames - 2 {
                let (a, b, c) = (ch[i], ch[i + 1], ch[i + 2]);
                if a.abs() >= 0.975
                    && b.abs() >= 0.975
                    && c.abs() >= 0.975
                    && a.is_sign_negative() == b.is_sign_negative()
                    && b.is_sign_negative() == c.is_sign_negative()
                    && (a.max(b).max(c) - a.min(b).min(c)) < 1.0e-4
                {
                    clipped[i] = true;
                    clipped[i + 1] = true;
                    clipped[i + 2] = true;
                }
            }
            let pct = clipped.iter().filter(|&&f| f).count() as f64 * 100.0 / frames as f64;
            flat_top_max_pct = flat_top_max_pct.max(pct);
        }
    }

    let rms = (sum_sq / (frames * ch_count) as f64).sqrt();
    let rms_dbfs = db20(rms);
    let dc_db = db20(max_dc);
    let lufs = compute_integrated_lufs(&per_ch, rate);
    let tick_spur_db = compute_tick_spur_db(&per_ch, block_frames);

    let non_silent = rms > 1.0e-6;
    let peak_ok = true_peak_dbtp <= thresholds.max_true_peak_db;
    let dc_ok = dc_db <= thresholds.max_dc_db;
    let lufs_ok = lufs.is_some_and(|l| (thresholds.min_lufs..=thresholds.max_lufs).contains(&l));
    let tick_ok = tick_spur_db <= thresholds.max_tick_spur_db;
    let clip_ok = flat_top_max_pct <= 0.0;

    let mut defects = Vec::new();
    if !non_silent {
        defects.push("SILENT_AUDIO".into());
    }
    if !peak_ok {
        defects.push("TRUE_PEAK_OVER".into());
    }
    if !dc_ok {
        defects.push("DC_OFFSET".into());
    }
    if !lufs_ok {
        defects.push("LUFS_OUT_OF_RANGE".into());
    }
    if !tick_ok {
        defects.push("FRAME_TICK_SPUR".into());
    }
    if !clip_ok {
        defects.push("FLAT_TOP_CLIPPING".into());
    }

    let pass = defects.is_empty();
    let checks = json!({
        "finite": true,
        "non_silent": non_silent,
        "true_peak": peak_ok,
        "dc": dc_ok,
        "lufs": lufs_ok,
        "tick_spur": tick_ok,
        "clipping": clip_ok,
    });

    AudioQaMetrics {
        pass,
        finite: true,
        frames,
        channels,
        rate,
        true_peak,
        true_peak_dbtp,
        sample_peak,
        rms_dbfs,
        lufs,
        dc_offset,
        dc_db,
        tick_spur_db,
        max_step,
        flat_top_clip_pct: flat_top_max_pct,
        checks,
        defects,
    }
}

/// Pure-Rust RIFF WAV decoder (PCM16, PCM24, PCM32, IEEE Float32) for direct `.wav` audio QA.
pub fn read_wav_f32(path: &Path) -> Result<(u32, u16, Vec<f32>), String> {
    let raw = fs::read(path).map_err(|e| format!("{}: {e}", path.display()))?;
    if raw.len() < 12 || &raw[0..4] != b"RIFF" || &raw[8..12] != b"WAVE" {
        return Err(format!("{}: not a RIFF WAVE file", path.display()));
    }
    let mut pos = 12usize;
    let mut fmt_tag = 0u16;
    let mut channels = 0u16;
    let mut rate = 0u32;
    let mut bits = 0u16;
    let mut data_slice: Option<&[u8]> = None;

    while pos + 8 <= raw.len() {
        let tag = &raw[pos..pos + 4];
        let size = u32::from_le_bytes(raw[pos + 4..pos + 8].try_into().expect("chunk size")) as usize;
        let start = pos + 8;
        let end = start.saturating_add(size).min(raw.len());
        if tag == b"fmt " && end - start >= 16 {
            fmt_tag = u16::from_le_bytes([raw[start], raw[start + 1]]);
            channels = u16::from_le_bytes([raw[start + 2], raw[start + 3]]);
            rate = u32::from_le_bytes(raw[start + 4..start + 8].try_into().expect("rate"));
            bits = u16::from_le_bytes([raw[start + 14], raw[start + 15]]);
        } else if tag == b"data" {
            data_slice = Some(&raw[start..end]);
        }
        pos = start + size + (size & 1);
    }

    let data = data_slice.ok_or_else(|| format!("{}: missing WAV data chunk", path.display()))?;
    if rate == 0 || channels == 0 {
        return Err(format!("{}: missing or invalid WAV fmt chunk", path.display()));
    }
    let samples = match (fmt_tag, bits) {
        (1, 16) => data
            .as_chunks::<2>()
            .0
            .iter()
            .map(|c| f32::from(i16::from_le_bytes(*c)) / 32768.0)
            .collect(),
        (1, 24) => data
            .as_chunks::<3>()
            .0
            .iter()
            .map(|c| {
                let sign = if c[2] & 0x80 != 0 { 0xFF } else { 0x00 };
                i32::from_le_bytes([c[0], c[1], c[2], sign]) as f32 / 8_388_608.0
            })
            .collect(),
        (1, 32) => data
            .as_chunks::<4>()
            .0
            .iter()
            .map(|c| i32::from_le_bytes(*c) as f32 / 2_147_483_648.0)
            .collect(),
        (3, 32) => data
            .as_chunks::<4>()
            .0
            .iter()
            .map(|c| f32::from_le_bytes(*c))
            .collect(),
        _ => {
            return Err(format!(
                "{}: unsupported WAV encoding (format={fmt_tag}, bits={bits})",
                path.display()
            ));
        }
    };
    Ok((rate, channels, samples))
}

fn is_wav_path(path: &Path) -> bool {
    path.extension()
        .and_then(|e| e.to_str())
        .is_some_and(|e| e.eq_ignore_ascii_case("wav"))
}

fn run_audio_qa(
    session: &mut Session,
    scene: &Path,
    args: &Value,
    overrides: &[(String, f64)],
    live_base: &[(String, f32)],
) -> Result<(bool, Value, Option<String>), String> {
    let thresholds = AudioQaThresholds {
        max_true_peak_db: args
            .get("max_true_peak_db")
            .and_then(Value::as_f64)
            .unwrap_or(AUDIO_TRUE_PEAK_MAX_DB),
        max_dc_db: args
            .get("max_dc_db")
            .and_then(Value::as_f64)
            .unwrap_or(AUDIO_DC_MAX_DB),
        min_lufs: args
            .get("min_lufs")
            .and_then(Value::as_f64)
            .unwrap_or(AUDIO_LUFS_TARGET_LO),
        max_lufs: args
            .get("max_lufs")
            .and_then(Value::as_f64)
            .unwrap_or(AUDIO_LUFS_TARGET_HI),
        max_tick_spur_db: args
            .get("max_tick_spur_db")
            .and_then(Value::as_f64)
            .unwrap_or(AUDIO_TICK_SPUR_MAX_DB),
    };
    let fps = args.get("fps").and_then(Value::as_f64).unwrap_or(24.0);
    if !fps.is_finite() || fps <= 0.0 {
        return Err("audio_qa requires positive finite --fps".into());
    }

    let (source_label, rate, channels, block_frames, samples) = if is_wav_path(scene) {
        let (sr, ch, samples) = read_wav_f32(scene)?;
        let blk = ((f64::from(sr) / fps).round() as usize).max(1);
        (scene.display().to_string(), sr, ch, blk, samples)
    } else {
        let frames = args.get("frames").and_then(Value::as_u64).unwrap_or(24) as u32;
        let start = args.get("start").and_then(Value::as_f64).unwrap_or(0.0);
        let rate = args.get("rate").and_then(Value::as_u64).unwrap_or(48000) as u32;
        let channels = args.get("channels").and_then(Value::as_u64).unwrap_or(2) as u16;
        if frames == 0 || rate == 0 || channels == 0 || !start.is_finite() {
            return Err("audio_qa requires positive --frames, --rate, --channels and finite --start".into());
        }
        let explicit_spf = args
            .get("samples_per_frame")
            .and_then(Value::as_u64)
            .map(|n| n as usize);
        let explicit_tbl = args.get("audio_table").or_else(|| args.get("table")).and_then(Value::as_str);

        let (entry, loaded) = session.load_fresh_schedule(scene, overrides, (64, 64))?;
        let mut warnings = Warnings::default();
        for (word, val) in warnings.live_words(&entry, live_base)? {
            loaded.set_param_word(word, val)?;
        }
        let table_names = loaded.table_names();
        let audio_table = explicit_tbl
            .map(str::to_owned)
            .or_else(|| {
                [
                    "AudioOutBlock",
                    "AudioOut",
                    "AudioQaReport",
                    "ProbeAudio",
                    "AudioSamples",
                    "ProbeOut",
                ]
                .into_iter()
                .find(|cand| table_names.iter().any(|t| t == cand))
                .map(str::to_owned)
            })
            .ok_or_else(|| {
                format!(
                    "audio_qa probe found no audio table (available: {}); pass --audio-table NAME",
                    table_names.join(", ")
                )
            })?;

        // Fast-path: scene writes a direct 4-float `AudioQaReport { peak_db, dc_db, lufs, tick_spur_db }`.
        if audio_table == "AudioQaReport" {
            let vals = {
                let gpu = session.gpu()?;
                loaded.try_frame_samples(gpu, start as f32, 1)?;
                loaded.read_table_f32(gpu, &audio_table)?
            };
            if vals.len() >= 4 && vals[..4].iter().all(|v| v.is_finite()) {
                let (peak_db, dc_db, lufs, spur_db) = (
                    f64::from(vals[0]),
                    f64::from(vals[1]),
                    f64::from(vals[2]),
                    f64::from(vals[3]),
                );
                let peak_ok = peak_db <= thresholds.max_true_peak_db;
                let dc_ok = dc_db <= thresholds.max_dc_db;
                let lufs_ok = (thresholds.min_lufs..=thresholds.max_lufs).contains(&lufs);
                let tick_ok = spur_db <= thresholds.max_tick_spur_db;
                let pass = peak_ok && dc_ok && lufs_ok && tick_ok;
                let metrics = json!({
                    "probe": "audio_qa",
                    "mode": "report_table",
                    "table": audio_table,
                    "pass": pass,
                    "true_peak_dbtp": r4(peak_db),
                    "dc_db": r4(dc_db),
                    "lufs": r4(lufs),
                    "tick_spur_db": r4(spur_db),
                    "checks": { "true_peak": peak_ok, "dc": dc_ok, "lufs": lufs_ok, "tick_spur": tick_ok },
                });
                let msg = (!pass).then(|| {
                    format!(
                        "AudioQaReport failed: peak={peak_db:.2} dB, dc={dc_db:.2} dB, lufs={lufs:.2}, spur={spur_db:.2} dB"
                    )
                });
                return Ok((pass, metrics, msg));
            }
        }

        let pass_waves = loaded.pass_waves().to_vec();
        let omit_waves = resolve_omit_waves(&pass_waves, true, &[])?;
        let gpu = session.gpu()?;
        let mut all_samples: Vec<f32> = Vec::new();
        let mut block_frames = 0usize;

        for tick in 0..frames {
            let t = (start + f64::from(tick) / fps) as f32;
            if omit_waves.is_empty() {
                loaded.try_frame_samples(gpu, t, 1)?;
            } else {
                loaded.try_frame_omitting(gpu, t, 1, &omit_waves)?;
            }
            let bytes = loaded.read_table_bytes(gpu, &audio_table)?;
            let slice = frame_audio_slice(&bytes, rate, fps, channels, explicit_spf)?;
            if block_frames == 0 {
                block_frames = slice.len() / (usize::from(channels) * 4);
            }
            for (word_i, chunk) in slice.as_chunks::<4>().0.iter().enumerate() {
                let x = f32::from_le_bytes(*chunk);
                if !x.is_finite() {
                    let sample_offset = (all_samples.len() / usize::from(channels)) as u64;
                    let msg = format!(
                        "audio_qa non-finite sample: tick={tick}, sample_offset={sample_offset}, table={audio_table}, value={} (table_idx={word_i})",
                        nan_blame::format_non_finite(x),
                    );
                    let metrics = json!({
                        "probe": "audio_qa",
                        "pass": false,
                        "finite": false,
                        "table": audio_table,
                        "tick": tick,
                        "sample_offset": sample_offset,
                        "value": nan_blame::format_non_finite(x),
                        "defects": ["NONFINITE_SAMPLES"],
                    });
                    return Ok((false, metrics, Some(msg)));
                }
                all_samples.push(x);
            }
        }
        (audio_table, rate, channels, block_frames, all_samples)
    };

    let qa = analyze_audio_qa(&samples, rate, channels, block_frames, &thresholds);
    let metrics = json!({
        "probe": "audio_qa",
        "source": source_label,
        "pass": qa.pass,
        "finite": qa.finite,
        "rate_hz": qa.rate,
        "channels": qa.channels,
        "frames": qa.frames,
        "duration_s": r4(qa.frames as f64 / f64::from(qa.rate.max(1))),
        "sample_peak": r6(qa.sample_peak),
        "true_peak": r6(qa.true_peak),
        "true_peak_dbtp": r4(qa.true_peak_dbtp),
        "rms_dbfs": r4(qa.rms_dbfs),
        "lufs": qa.lufs.map(r4),
        "dc_offset": qa.dc_offset,
        "dc_db": r4(qa.dc_db),
        "tick_spur_db": r4(qa.tick_spur_db),
        "max_step": r6(qa.max_step),
        "flat_top_clip_pct": r4(qa.flat_top_clip_pct),
        "thresholds": {
            "max_true_peak_db": thresholds.max_true_peak_db,
            "max_dc_db": thresholds.max_dc_db,
            "lufs_range": [thresholds.min_lufs, thresholds.max_lufs],
            "max_tick_spur_db": thresholds.max_tick_spur_db,
        },
        "checks": qa.checks,
        "defects": qa.defects,
    });
    let msg = (!qa.pass).then(|| format!("audio_qa failed: {}", qa.defects.join(", ")));
    Ok((qa.pass, metrics, msg))
}

pub fn run(session: &mut Session, scene: &Path, step: &StepSpec) -> Result<StepOutcome, String> {
    let kind_str = step
        .args
        .get("probe")
        .or_else(|| step.args.get("kind"))
        .and_then(Value::as_str)
        .ok_or("probe step requires `probe`: reciprocity | white_furnace | audio_qa")?;
    let kind = ProbeKind::parse(kind_str)?;
    let overrides = step
        .args
        .get("set")
        .map(parse_overrides)
        .unwrap_or_default();
    let live = parse_live_map(step.args.get("live"));

    let (pass, metrics, message) = match kind {
        ProbeKind::Reciprocity => run_reciprocity(session, scene, &step.args, &overrides, &live)?,
        ProbeKind::WhiteFurnace => run_white_furnace(session, scene, &step.args, &overrides, &live)?,
        ProbeKind::AudioQa => run_audio_qa(session, scene, &step.args, &overrides, &live)?,
    };

    Ok(StepOutcome {
        id: step.id.clone(),
        tool: step.tool.clone(),
        status: if pass { "ok" } else { "fail" }.into(),
        elapsed_ms: 0.0,
        artifacts: vec![],
        metrics,
        message,
    })
}

fn parse_cli_args(args: &[String]) -> Result<(ProbeKind, PathBuf, Value, bool), String> {
    let mut owned = args.to_vec();
    let overrides = loft_cli::overrides(&mut owned)?;
    let mut kind: Option<ProbeKind> = None;
    let mut scene: Option<PathBuf> = None;
    let mut as_json = false;
    let mut map = serde_json::Map::new();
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
            "--json" => {
                as_json = true;
                i += 1;
            }
            "--table" => {
                map.insert("table".into(), json!(next_val(&mut i, tok, &owned)?));
            }
            "--audio-table" => {
                map.insert("audio_table".into(), json!(next_val(&mut i, tok, &owned)?));
            }
            "--param" => {
                map.insert("param".into(), json!(next_val(&mut i, tok, &owned)?));
            }
            "--size" => {
                map.insert("size".into(), json!(next_val(&mut i, tok, &owned)?));
            }
            "--idx-p" => {
                let n: u64 = next_val(&mut i, tok, &owned)?
                    .parse()
                    .map_err(|_| "invalid --idx-p")?;
                map.insert("idx_p".into(), json!(n));
            }
            "--idx-q" => {
                let n: u64 = next_val(&mut i, tok, &owned)?
                    .parse()
                    .map_err(|_| "invalid --idx-q")?;
                map.insert("idx_q".into(), json!(n));
            }
            "--mode" => {
                let v: f64 = next_val(&mut i, tok, &owned)?
                    .parse()
                    .map_err(|_| "invalid --mode")?;
                map.insert("mode".into(), json!(v));
            }
            "--tol" | "--max-rel-asym" => {
                let v: f64 = next_val(&mut i, tok, &owned)?
                    .parse()
                    .map_err(|_| "invalid --tol")?;
                map.insert("tol".into(), json!(v));
            }
            "--t" | "--time" => {
                let v: f64 = next_val(&mut i, tok, &owned)?
                    .parse()
                    .map_err(|_| "invalid --t")?;
                map.insert("t".into(), json!(v));
            }
            "--min-e" => {
                let v: f64 = next_val(&mut i, tok, &owned)?
                    .parse()
                    .map_err(|_| "invalid --min-e")?;
                map.insert("min_e".into(), json!(v));
            }
            "--max-e" => {
                let v: f64 = next_val(&mut i, tok, &owned)?
                    .parse()
                    .map_err(|_| "invalid --max-e")?;
                map.insert("max_e".into(), json!(v));
            }
            "--frames" => {
                let n: u64 = next_val(&mut i, tok, &owned)?
                    .parse()
                    .map_err(|_| "invalid --frames")?;
                map.insert("frames".into(), json!(n));
            }
            "--fps" => {
                let v: f64 = next_val(&mut i, tok, &owned)?
                    .parse()
                    .map_err(|_| "invalid --fps")?;
                map.insert("fps".into(), json!(v));
            }
            "--start" => {
                let v: f64 = next_val(&mut i, tok, &owned)?
                    .parse()
                    .map_err(|_| "invalid --start")?;
                map.insert("start".into(), json!(v));
            }
            "--rate" => {
                let n: u64 = next_val(&mut i, tok, &owned)?
                    .parse()
                    .map_err(|_| "invalid --rate")?;
                map.insert("rate".into(), json!(n));
            }
            "--channels" => {
                let n: u64 = next_val(&mut i, tok, &owned)?
                    .parse()
                    .map_err(|_| "invalid --channels")?;
                map.insert("channels".into(), json!(n));
            }
            "--samples-per-frame" => {
                let n: u64 = next_val(&mut i, tok, &owned)?
                    .parse()
                    .map_err(|_| "invalid --samples-per-frame")?;
                map.insert("samples_per_frame".into(), json!(n));
            }
            "--max-true-peak-db" => {
                let v: f64 = next_val(&mut i, tok, &owned)?
                    .parse()
                    .map_err(|_| "invalid --max-true-peak-db")?;
                map.insert("max_true_peak_db".into(), json!(v));
            }
            "--max-dc-db" => {
                let v: f64 = next_val(&mut i, tok, &owned)?
                    .parse()
                    .map_err(|_| "invalid --max-dc-db")?;
                map.insert("max_dc_db".into(), json!(v));
            }
            "--min-lufs" => {
                let v: f64 = next_val(&mut i, tok, &owned)?
                    .parse()
                    .map_err(|_| "invalid --min-lufs")?;
                map.insert("min_lufs".into(), json!(v));
            }
            "--max-lufs" => {
                let v: f64 = next_val(&mut i, tok, &owned)?
                    .parse()
                    .map_err(|_| "invalid --max-lufs")?;
                map.insert("max_lufs".into(), json!(v));
            }
            "--max-tick-spur-db" => {
                let v: f64 = next_val(&mut i, tok, &owned)?
                    .parse()
                    .map_err(|_| "invalid --max-tick-spur-db")?;
                map.insert("max_tick_spur_db".into(), json!(v));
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
                return Err(format!("unknown probe option {other}\n{USAGE}"));
            }
            pos => {
                if kind.is_none() {
                    kind = Some(ProbeKind::parse(pos)?);
                } else if scene.is_none() {
                    scene = Some(PathBuf::from(pos));
                } else {
                    return Err(format!("unexpected extra argument `{pos}`\n{USAGE}"));
                }
                i += 1;
            }
        }
    }

    let kind = kind.ok_or_else(|| format!("usage: {USAGE}"))?;
    let scene = scene.ok_or_else(|| format!("usage: {USAGE}"))?;
    map.insert("probe".into(), json!(kind.name()));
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
    Ok((kind, scene, Value::Object(map), as_json))
}

pub fn cli(args: &[String]) -> Result<bool, String> {
    let (kind, scene, step_args, as_json) = parse_cli_args(args)?;
    let mut session = Session::new(PathBuf::from("out/loft_tools"))?;
    let step = StepSpec {
        id: format!("probe_{}", kind.name()),
        tool: "probe".into(),
        scene: None,
        after: vec![],
        gate: true,
        cache: false,
        args: step_args,
    };
    let out = run(&mut session, &scene, &step)?;
    if as_json {
        println!(
            "{}",
            serde_json::to_string_pretty(&out.metrics).map_err(|e| e.to_string())?
        );
    } else {
        let verdict = if out.status == "ok" { "PASS" } else { "FAIL" };
        println!(
            "probe {} ({}) -> {verdict}{}",
            kind.name(),
            scene.display(),
            out.message
                .as_deref()
                .map(|m| format!(": {m}"))
                .unwrap_or_default()
        );
    }
    Ok(out.status == "fail")
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::dump::{StreamingWavWriter, WavEncoding};

    #[test]
    fn reciprocity_evaluator_checks_symmetry_zero_and_nan() {
        let ok = evaluate_reciprocity_vectors(&[0.42, 0.31, 0.19], &[0.42001, 0.30999, 0.19], 1e-4);
        assert!(ok.pass && ok.finite && ok.non_zero);

        let asym = evaluate_reciprocity_vectors(&[0.50, 0.50, 0.50], &[0.45, 0.50, 0.50], 1e-4);
        assert!(!asym.pass && asym.max_rel_asym > 0.05);

        let zero = evaluate_reciprocity_vectors(&[0.0, 0.0, 0.0], &[0.0, 0.0, 0.0], 1e-4);
        assert!(!zero.pass && !zero.non_zero);

        let nan = evaluate_reciprocity_vectors(&[f32::NAN, 0.2], &[0.2, 0.2], 1e-4);
        assert!(!nan.pass && !nan.finite);
    }

    #[test]
    fn white_furnace_evaluator_enforces_energy_conservation_window() {
        let ok = evaluate_white_furnace_samples(&[0.95, 0.98, 1.00, 0.92], 0.90, 1.01);
        assert!(ok.pass && ok.finite);

        let loss = evaluate_white_furnace_samples(&[0.95, 0.82, 0.96], 0.90, 1.01);
        assert!(!loss.pass);

        let gain = evaluate_white_furnace_samples(&[0.98, 1.04], 0.90, 1.01);
        assert!(!gain.pass);
    }

    #[test]
    fn audio_qa_detects_clean_signal_dc_offset_tick_spur_peak_and_wav_roundtrip() {
        let rate = 48000u32;
        let ch = 2u16;
        let block = 2000usize;
        let total_frames = block * 24; // 1.0 s @ 48 kHz
        let amp = 0.20f64; // ~-14 dBFS / -14 LUFS stereo
        let mut clean = Vec::with_capacity(total_frames * 2);
        for i in 0..total_frames {
            let s = (amp * (2.0 * PI * 440.0 * i as f64 / f64::from(rate)).sin()) as f32;
            clean.push(s);
            clean.push(s);
        }
        let thresholds = AudioQaThresholds::default();
        let qa = analyze_audio_qa(&clean, rate, ch, block, &thresholds);
        assert!(qa.pass, "clean sine should pass all QA gates, got defects {:?}", qa.defects);
        assert!(qa.true_peak_dbtp < -13.0 && qa.true_peak_dbtp > -15.0);
        assert!(qa.dc_db < -60.0);
        assert!(qa.tick_spur_db < 3.0);

        // F44: inject +0.05 DC offset -> must fail `dc` gate.
        let dc_bad: Vec<f32> = clean.iter().map(|&x| x + 0.05).collect();
        let qa_dc = analyze_audio_qa(&dc_bad, rate, ch, block, &thresholds);
        assert!(!qa_dc.pass && qa_dc.defects.iter().any(|d| d == "DC_OFFSET"));

        // F45: inject frame-boundary phase-reset click every `block` samples -> must fail `tick_spur`.
        let mut tick_bad = clean.clone();
        for b in 1..24 {
            let idx = (b * block) * 2;
            tick_bad[idx] += 0.25;
            tick_bad[idx + 1] += 0.25;
        }
        let qa_tick = analyze_audio_qa(&tick_bad, rate, ch, block, &thresholds);
        assert!(
            !qa_tick.pass && qa_tick.defects.iter().any(|d| d == "FRAME_TICK_SPUR"),
            "expected FRAME_TICK_SPUR, got tick_spur_db={} defects={:?}",
            qa_tick.tick_spur_db,
            qa_tick.defects
        );

        // WAV roundtrip via StreamingWavWriter (PCM24) + read_wav_f32.
        let dir = tempfile::tempdir().unwrap();
        let wav_path = dir.path().join("clean.wav");
        let mut w =
            StreamingWavWriter::create(&wav_path, rate, ch, WavEncoding::Pcm24, 0, None).unwrap();
        let raw_bytes: Vec<u8> = clean.iter().flat_map(|f| f.to_le_bytes()).collect();
        w.push_f32_bytes_at("AudioOutBlock", 0, &raw_bytes).unwrap();
        w.finish().unwrap();
        let (r_sr, r_ch, decoded) = read_wav_f32(&wav_path).unwrap();
        assert_eq!((r_sr, r_ch, decoded.len()), (rate, ch, clean.len()));
        let qa_wav = analyze_audio_qa(&decoded, r_sr, r_ch, block, &thresholds);
        assert!(qa_wav.pass, "decoded PCM24 WAV should pass QA: {:?}", qa_wav.defects);
    }

    #[test]
    fn parse_cli_args_parses_all_three_probe_kinds() {
        let (k1, s1, a1, j1) = parse_cli_args(&[
            "reciprocity".into(),
            "scenes/smoke_reciprocal_hrc.loft".into(),
            "--json".into(),
            "--tol".into(),
            "1e-4".into(),
        ])
        .unwrap();
        assert_eq!(k1, ProbeKind::Reciprocity);
        assert_eq!(s1, PathBuf::from("scenes/smoke_reciprocal_hrc.loft"));
        assert_eq!(a1["tol"], json!(1e-4));
        assert!(j1);

        let (k2, _, _, _) =
            parse_cli_args(&["white_furnace".into(), "scene.loft".into()]).unwrap();
        assert_eq!(k2, ProbeKind::WhiteFurnace);

        let (k3, _, a3, _) = parse_cli_args(&[
            "audio_qa".into(),
            "out.wav".into(),
            "--max-true-peak-db".into(),
            "-1.0".into(),
            "--max-dc-db".into(),
            "-45.0".into(),
            "--min-lufs".into(),
            "-30.0".into(),
            "--max-lufs".into(),
            "-10.0".into(),
        ])
        .unwrap();
        assert_eq!(k3, ProbeKind::AudioQa);
        assert_eq!(a3["max_true_peak_db"], json!(-1.0));
        assert_eq!(a3["max_dc_db"], json!(-45.0));
        assert_eq!(a3["min_lufs"], json!(-30.0));
        assert_eq!(a3["max_lufs"], json!(-10.0));
    }
}
